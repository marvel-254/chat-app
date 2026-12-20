import { deepStrictEqual, strictEqual } from "node:assert";
import { classify, payload, retryDelay, deliveryPolicy, type DeliveryHints } from "./delivery.ts";

Deno.test("retry classification and capped attempt schedule", () => {
  deepStrictEqual(
    [200, 400, 403, 408, 429, 500, 503].map((status) => classify(status, null)),
    ["sent", "discarded", "discarded", "retry", "retry", "retry", "retry"],
  );
  strictEqual(
    classify(404, { error: { details: [{ errorCode: "UNREGISTERED" }] } }),
    "invalid",
  );
  strictEqual(classify(404, {}), "discarded");
  strictEqual(retryDelay(1, null, 0, 0), 30000);
  strictEqual(retryDelay(2, "120", 0, 0), 120000);
});

Deno.test("deliveryPolicy maps priority scores to channel and FCM priority", () => {
  const callHints: DeliveryHints = { category: "call", priority: 500, mention: false, muted: false };
  const mentionHints: DeliveryHints = { category: "mention", priority: 450, mention: true, muted: false };
  const dmHints: DeliveryHints = { category: "dm", priority: 300, mention: false, muted: false };
  strictEqual(deliveryPolicy(callHints, true).channelId, "bro_calls");
  strictEqual(deliveryPolicy(callHints, true).priority, "HIGH");
  strictEqual(deliveryPolicy(mentionHints, false).channelId, "bro_mentions");
  strictEqual(deliveryPolicy(mentionHints, false).priority, "HIGH");
  strictEqual(deliveryPolicy(dmHints, false).channelId, "bro_messages");
  strictEqual(deliveryPolicy(dmHints, false).priority, "NORMAL");
});

Deno.test("generic native alert and data-only browser alert have no content or sender", () => {
  const job = {
    id: "1",
    attempts: 1,
    token: "opaque",
    platform: "web",
    device_id: "device",
    recipient_id: "owner",
    conversation_id: "dm",
    source_id: "call",
    kind: "missed_call" as const,
    expires_at: "2030-01-01T00:00:10.000Z",
    content: "should never reach FCM",
    sender_id: "peer",
  };
  const time = Date.parse("2030-01-01T00:00:00.000Z");
  const web = payload(job, { category: "call", priority: 500, mention: false, muted: false }, time);
  strictEqual("notification" in web, false);
  strictEqual("webpush" in web && web.webpush.headers.TTL, "10");
  strictEqual("call_id" in web.data && web.data.call_id, "call");
  strictEqual(web.data.event_id, "missed_call-call");
  strictEqual(web.data.category, "call");
  strictEqual(web.data.priority_hint, "500");
  strictEqual(web.data.actions, "answer,decline");
  strictEqual(JSON.stringify(web).includes(job.content), false);
  strictEqual(JSON.stringify(web).includes("sender_id"), false);
  const android = payload({ ...job, platform: "android" }, { category: "call", priority: 500, mention: false, muted: false }, time);
  strictEqual(
    "notification" in android && android.notification.body,
    "You missed a call.",
  );
});

Deno.test("message and call pushes route to the correct Android channel", () => {
  const base = {
    id: "1",
    attempts: 1,
    token: "opaque",
    platform: "android" as const,
    device_id: "device",
    recipient_id: "owner",
    conversation_id: "dm",
    source_id: "m1",
    expires_at: "2030-01-01T00:00:10.000Z",
  };
  const time = Date.parse("2030-01-01T00:00:00.000Z");
  const message = payload({ ...base, kind: "message" as const }, { category: "dm", priority: 300, mention: false, muted: false }, time);
  const call = payload({ ...base, source_id: "c1", kind: "incoming_call" as const }, { category: "call", priority: 500, mention: false, muted: false }, time);
  const mention = payload({ ...base, source_id: "m2", kind: "message" as const }, { category: "mention", priority: 400, mention: true, muted: false }, time);
  type AndroidEnvelope = { android?: { notification?: { channel_id?: string; sound?: string; group?: string; groupSummary?: string }; priority?: string } };
  const android = (message as unknown as AndroidEnvelope).android;
  const callAndroid = (call as unknown as AndroidEnvelope).android;
const mentionAndroid = (mention as unknown as AndroidEnvelope).android;
  // Category-based channels (notifications v3): DMs -> bro_messages,
  // mentions -> bro_mentions, calls -> bro_calls.
  strictEqual(android?.notification?.channel_id, "bro_messages");
  strictEqual(android?.notification?.group, "dm");
  strictEqual(android?.notification?.groupSummary, "New messages");
  strictEqual(android?.priority, "NORMAL");
  strictEqual(callAndroid?.notification?.channel_id, "bro_calls");
  strictEqual(callAndroid?.priority, "HIGH");
  strictEqual(callAndroid?.notification?.group, undefined);
  strictEqual(callAndroid?.notification?.sound, "default");
  strictEqual("sound" in (android?.notification ?? {}), false);
  strictEqual(mentionAndroid?.notification?.channel_id, "bro_mentions");
  strictEqual(mentionAndroid?.priority, "HIGH");
});
