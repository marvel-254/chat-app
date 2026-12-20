export type Delivery = {
  id: string;
  attempts: number;
  token: string;
  platform: string;
  device_id: string;
  recipient_id: string;
  conversation_id: string;
  source_id: string;
  kind: "message" | "incoming_call" | "missed_call" | "friendship_reminder";
  expires_at: string;
  sender_id?: string | null;
};

/**
 * Deterministic delivery hints produced by `bro_delivery_hints` (server-side).
 * These are routing/priority metadata ONLY — never message content.
 */
export type DeliveryHints = {
  category: string;    // 'call' | 'mention' | 'dm' | 'group' | 'social'
  priority: number;    // 0 (suppressed) ... 500 (call)
  mention: boolean;
  muted: boolean;
};

/**
 * Maps a deterministic priority score to an FCM Android priority and the
 * Android notification channel used for the alert.
 *
 * 0          => suppressed (should never reach FCM; guarded upstream)
 * 350+       => urgent (calls, high-priority mentions/favourites) => HIGH
 * otherwise  => normal => DEFAULT priority
 *
 * Channel selection is category aware: mentions get their own channel so a
 * user can control mention sound/vibration separately from DM chatter.
 */
export function deliveryPolicy(
  hints: DeliveryHints,
  isCall: boolean,
): { priority: "HIGH" | "NORMAL"; channelId: string } {
  if (isCall) return { priority: "HIGH", channelId: "bro_calls" };
  const urgent = hints.priority >= 350;
  const channelId = hints.category === "mention" ? "bro_mentions" : "bro_messages";
  return { priority: urgent ? "HIGH" : "NORMAL", channelId };
}

export function classify(
  status: number,
  body: unknown,
): "sent" | "retry" | "invalid" | "discarded" {
  if (status >= 200 && status < 300) return "sent";
  const error =
    (body as { error?: { details?: { errorCode?: string }[] } } | null)?.error;
  if (
    Array.isArray(error?.details) &&
    error.details.some((d) => d?.errorCode === "UNREGISTERED")
  ) return "invalid";
  if ([401, 408, 429].includes(status) || status >= 500) return "retry";
  return "discarded";
}
export function retryDelay(
  attempt: number,
  retryAfter: string | null,
  now = Date.now(),
  jitter = Math.random(),
): number {
  const seconds = retryAfter !== null && /^\d+$/.test(retryAfter)
    ? Number(retryAfter) * 1000
    : retryAfter
    ? Date.parse(retryAfter) - now
    : 0;
  return Math.max(
    Math.min(900_000, 30_000 * 2 ** (attempt - 1)) + Math.floor(5000 * jitter),
    seconds || 0,
  );
}
const messages = {
  message: "You have a new message.",
  incoming_call: "You have an incoming call.",
  missed_call: "You missed a call.",
  friendship_reminder: "A friendship anniversary is today.",
};
export function payload(job: Delivery, hints: DeliveryHints = {
  category: "dm",
  priority: 300,
  mention: false,
  muted: false,
}, now = Date.now()) {
  const call = job.kind === "incoming_call" || job.kind === "missed_call";
  const eventTag = `${job.kind}-${job.source_id}`;
  const body = messages[job.kind];
  const ttl = Math.max(0, Math.ceil((Date.parse(job.expires_at) - now) / 1000));
  const policy = deliveryPolicy(hints, call);
  return {
    token: job.token,
    data: {
      kind: job.kind,
      conversation_id: job.conversation_id,
      recipient_user_id: job.recipient_id,
      event_id: eventTag,
      category: hints.category,      // routing hint only
      priority_hint: String(hints.priority), // routing hint only
      // Action affordance hints for the client (no content).
      actions: call ? "answer,decline" : "open,mark_read",
      ...(call ? { call_id: job.source_id } : { message_id: job.source_id }),
      expires_at: job.expires_at,
    },
    ...(job.platform === "web"
      ? { webpush: { headers: { TTL: String(ttl) } } }
      : {
        notification: { title: "BRO", body },
        android: {
          priority: policy.priority,
          ttl: `${ttl}s`,
          notification: {
            tag: eventTag,
            visibility: "PRIVATE",
            // Category-based channels (notifications v3): calls get the
            // high-priority bro_calls channel, mentions their own controllable
            // bro_mentions channel, DMs fall back to bro_messages. Deterministic
            // per deliveryPolicy — routing metadata only, never content.
            channel_id: policy.channelId,
            // Collapse messages per conversation while keeping calls distinct.
            ...(call
              ? {}
              : {
                  group: job.conversation_id,
                  groupSummary: "New messages",
                }),
            ...(call ? { sound: "default" } : {}),
          },
        },
        apns: {
          headers: {
            "apns-expiration": String(
              Math.floor(Date.parse(job.expires_at) / 1000),
            ),
            "apns-collapse-id": eventTag,
          },
          payload: {
            aps: {
              "thread-id": job.conversation_id,
            },
          },
        },
      }),
  };
}
