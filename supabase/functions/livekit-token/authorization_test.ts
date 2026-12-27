import {
  authorizeCallParticipant,
  type CallSessionAuthorizationRow,
  deriveCallGrant,
  parseTokenRequest,
} from "./authorization.ts";

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function assertEquals(actual: unknown, expected: unknown, message: string) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `${message}: expected ${JSON.stringify(expected)}, got ${
        JSON.stringify(actual)
      }`,
    );
  }
}

const now = Date.parse("2026-12-25T12:00:00Z");
const callId = "10000000-0000-4000-8000-000000000100";
const caller = "10000000-0000-4000-8000-000000000001";
const callee = "10000000-0000-4000-8000-000000000002";
const stranger = "10000000-0000-4000-8000-000000000003";

function call(
  overrides: Partial<CallSessionAuthorizationRow> = {},
): CallSessionAuthorizationRow {
  return {
    id: callId,
    conversation_id: "20000000-0000-4000-8000-000000000010",
    caller_id: caller,
    callee_id: callee,
    video: true,
    status: "ringing",
    expires_at: "2026-12-25T12:01:00Z",
    ended_at: null,
    ...overrides,
  };
}

Deno.test("token requests require a UUID callId and ignore legacy fields", () => {
  assertEquals(parseTokenRequest({ callId }), { callId }, "accepts callId");
  assertEquals(
    parseTokenRequest({ callId, conversationId: "ignored", roomAdmin: true }),
    { callId },
    "derives only callId",
  );
  assertEquals(
    parseTokenRequest({ conversationId: "missing-call-id" }),
    null,
    "rejects missing callId",
  );
  assertEquals(
    parseTokenRequest({ callId: "not-a-uuid" }),
    null,
    "rejects non-UUID callId",
  );
  assertEquals(parseTokenRequest(null), null, "rejects null body");
});

Deno.test("caller may join while ringing, callee only after acceptance", () => {
  assertEquals(
    authorizeCallParticipant(call(), caller, now),
    { allowed: true, role: "caller" },
    "caller can join ringing call",
  );
  assertEquals(
    authorizeCallParticipant(call(), callee, now),
    { allowed: false, reason: "not_accepted" },
    "callee cannot join before accepting",
  );
  assertEquals(
    authorizeCallParticipant(call({ status: "accepted" }), callee, now),
    { allowed: true, role: "callee" },
    "callee can join accepted call",
  );
  assertEquals(
    authorizeCallParticipant(call({ status: "accepted" }), caller, now),
    { allowed: true, role: "caller" },
    "caller can join accepted call",
  );
});

Deno.test("strangers, ended calls, expired calls and terminal states are refused", () => {
  assertEquals(
    authorizeCallParticipant(call(), stranger, now),
    { allowed: false, reason: "forbidden" },
    "stranger refused",
  );
  assertEquals(
    authorizeCallParticipant(
      call({ ended_at: "2026-12-25T11:59:00Z" }),
      caller,
      now,
    ),
    { allowed: false, reason: "inactive" },
    "ended call refused",
  );
  assertEquals(
    authorizeCallParticipant(
      call({ expires_at: "2026-12-25T12:00:00Z" }),
      caller,
      now,
    ),
    { allowed: false, reason: "inactive" },
    "expired call refused",
  );
  for (
    const status of [
      "completed",
      "missed",
      "rejected",
      "cancelled",
      "busy",
      "failed",
    ]
  ) {
    assertEquals(
      authorizeCallParticipant(call({ status }), caller, now),
      { allowed: false, reason: "inactive" },
      `${status} call refused`,
    );
  }
});

Deno.test("grant is scoped to the call room, never admin, and respects media mode", () => {
  const videoGrant = deriveCallGrant(call());
  assertEquals(
    videoGrant.room,
    `call_${callId}`,
    "room is derived from call id",
  );
  assertEquals(videoGrant.roomAdmin, false, "client cannot become room admin");
  assertEquals(
    videoGrant.canPublishSources,
    ["camera", "microphone"],
    "video call sources",
  );
  assertEquals(
    deriveCallGrant(call({ video: false })).canPublishSources,
    ["microphone"],
    "audio call cannot publish camera",
  );
});
