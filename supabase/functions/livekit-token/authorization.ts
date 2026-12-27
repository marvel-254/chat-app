export interface TokenRequest {
  callId: string;
}

export interface CallSessionAuthorizationRow {
  id: string;
  conversation_id: string;
  caller_id: string;
  callee_id: string;
  video: boolean;
  status: string;
  expires_at: string;
  ended_at: string | null;
}

const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function parseTokenRequest(value: unknown): TokenRequest | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return null;
  }
  const callId = (value as Record<string, unknown>).callId;
  if (typeof callId !== "string" || !UUID_PATTERN.test(callId)) return null;
  return { callId };
}

export type AuthorizationDecision =
  | { allowed: true; role: "caller" | "callee" }
  | { allowed: false; reason: "forbidden" | "inactive" | "not_accepted" };

export function authorizeCallParticipant(
  call: CallSessionAuthorizationRow,
  userId: string,
  nowMs: number,
): AuthorizationDecision {
  if (!call.id || call.ended_at !== null) {
    return { allowed: false, reason: "inactive" };
  }
  const expiresAt = Date.parse(call.expires_at);
  if (!Number.isFinite(expiresAt) || expiresAt <= nowMs) {
    return { allowed: false, reason: "inactive" };
  }
  if (userId === call.caller_id) {
    return ["ringing", "accepted", "connected"].includes(call.status)
      ? { allowed: true, role: "caller" }
      : { allowed: false, reason: "inactive" };
  }
  if (userId === call.callee_id) {
    if (call.status === "ringing") {
      return { allowed: false, reason: "not_accepted" };
    }
    return ["accepted", "connected"].includes(call.status)
      ? { allowed: true, role: "callee" }
      : { allowed: false, reason: "inactive" };
  }
  return { allowed: false, reason: "forbidden" };
}

export function deriveCallGrant(
  call: Pick<CallSessionAuthorizationRow, "id" | "video">,
) {
  return {
    room: `call_${call.id}`,
    roomJoin: true,
    roomAdmin: false,
    canPublish: true,
    canSubscribe: true,
    canPublishSources: call.video ? ["camera", "microphone"] : ["microphone"],
  };
}
