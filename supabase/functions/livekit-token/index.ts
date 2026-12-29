import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import { AccessToken, TrackSource } from "npm:livekit-server-sdk@2.20.2";

import {
  authorizeCallParticipant,
  type CallSessionAuthorizationRow,
  deriveCallGrant,
  parseTokenRequest,
} from "./authorization.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

const RESERVATION_ESTIMATE_MINUTES = 30;

Deno.serve(async (request) => {
  const reply = (status: number, data: unknown) =>
    Response.json(data, { status, headers: cors });

  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: cors });
  }
  if (request.method !== "POST") return reply(405, {});

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply(401, {});

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !anonKey || !serviceRoleKey) {
      return reply(503, { error: "Supabase not configured" });
    }

    let rawBody: unknown;
    try {
      rawBody = await request.json();
    } catch (_) {
      return reply(400, { error: "Invalid JSON body" });
    }
    const body = parseTokenRequest(rawBody);
    if (!body) return reply(400, { error: "callId required" });

    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser(
      authorization.slice(7),
    );
    if (userError || !userData.user) return reply(401, {});

    // Use the service role only after authenticating the caller. Its reads and
    // RPCs are constrained by the server-side call record, never client input.
    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: callData, error: callError } = await admin
      .from("call_sessions")
      .select(
        "id, conversation_id, caller_id, callee_id, video, status, expires_at, ended_at",
      )
      .eq("id", body.callId)
      .maybeSingle();
    if (callError) return reply(500, { error: "Could not verify call" });
    // Do not distinguish "no such call" from "blocked": both return the same
    // generic response so a guessed callId cannot be used to probe whether a
    // call exists.
    if (!callData) return reply(403, { error: "Call unavailable" });
    const call = callData as CallSessionAuthorizationRow;

    const [callerBlocked, calleeBlocked] = await Promise.all([
      admin.from("blocked_users").select("blocker_id")
        .eq("blocker_id", call.caller_id).eq("blocked_id", call.callee_id)
        .limit(1),
      admin.from("blocked_users").select("blocker_id")
        .eq("blocker_id", call.callee_id).eq("blocked_id", call.caller_id)
        .limit(1),
    ]);
    if (callerBlocked.error || calleeBlocked.error) {
      return reply(500, { error: "Could not verify call" });
    }
    if (
      (callerBlocked.data?.length ?? 0) > 0 ||
      (calleeBlocked.data?.length ?? 0) > 0
    ) {
      // Same generic response as "no such call": no existence signal.
      return reply(403, { error: "Call unavailable" });
    }

    // A call id is not a capability by itself. Re-check the authoritative
    // conversation shape and request state immediately before issuing media
    // credentials, including for calls created before this migration.
    const [directResult, requestResult, participantResult] = await Promise.all([
      admin.rpc("is_direct_message_conversation", {
        p_conversation_id: call.conversation_id,
      }),
      admin.from("dm_message_requests").select("status")
        .eq("conversation_id", call.conversation_id)
        .maybeSingle(),
      admin.from("conversation_participants").select("user_id")
        .eq("conversation_id", call.conversation_id)
        .in("user_id", [call.caller_id, call.callee_id]),
    ]);
    if (directResult.error || requestResult.error || participantResult.error) {
      return reply(500, { error: "Could not verify call" });
    }
    const participantIds = (participantResult.data ?? []).map((row) =>
      row.user_id
    );
    if (
      directResult.data !== true ||
      (requestResult.data != null && requestResult.data.status !== "accepted") ||
      participantIds.length !== 2 ||
      !participantIds.includes(call.caller_id) ||
      !participantIds.includes(call.callee_id)
    ) {
      return reply(403, { error: "Call unavailable" });
    }

    const authorizationDecision = authorizeCallParticipant(
      call,
      userData.user.id,
      Date.now(),
    );
    if (!authorizationDecision.allowed) {
      // Non-participants get the same generic response as blocked/non-existent
      // calls. Specific reasons are logged server-side only, never returned, so
      // the endpoint cannot be used to enumerate calls.
      const reason: string =
        authorizationDecision.allowed ? "" : authorizationDecision.reason;
      console.warn("livekit-token rejected caller", {
        reason,
        userId: userData.user.id,
      });
      return reply(403, { error: "Call unavailable" });
    }

    const apiKey = Deno.env.get("LIVEKIT_API_KEY");
    const apiSecret = Deno.env.get("LIVEKIT_API_SECRET");
    const livekitUrl = Deno.env.get("LIVEKIT_URL");
    // Validate configuration before reserving quota. A missing LiveKit setting
    // must not consume minutes for a token that can never be issued.
    if (!apiKey || !apiSecret || !livekitUrl) {
      return reply(503, { error: "LiveKit not configured" });
    }

    const { data: reservation, error: reservationError } = await admin.rpc(
      "reserve_livekit_call",
      { p_call_id: call.id, p_minutes: RESERVATION_ESTIMATE_MINUTES },
    );
    if (reservationError) {
      return reply(500, { error: "Could not verify LiveKit quota" });
    }
    if (reservation === "quota_exhausted") {
      return reply(429, { error: "LiveKit monthly quota exhausted" });
    }
    if (reservation === "unavailable") {
      return reply(409, { error: "Call is no longer active" });
    }
    if (reservation !== "reserved" && reservation !== "existing") {
      return reply(500, { error: "Could not reserve LiveKit quota" });
    }

    const grant = deriveCallGrant(call);
    const at = new AccessToken(apiKey, apiSecret, {
      identity: userData.user.id,
      ttl: "10m",
    });
    at.addGrant({
      ...grant,
      canPublishSources: grant.canPublishSources.map((source) =>
        source === "camera" ? TrackSource.CAMERA : TrackSource.MICROPHONE
      ),
    });
    const token = await at.toJwt();

    return reply(200, { token, serverUrl: livekitUrl, roomName: grant.room });
  } catch (_) {
    return reply(500, { error: "token generation failed" });
  }
});
