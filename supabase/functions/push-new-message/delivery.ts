export type Delivery = {
  id: string;
  attempts: number;
  token: string;
  platform: string;
  device_id: string;
  recipient_id: string;
  conversation_id: string;
  source_id: string;
  sender_id?: string | null;
  kind: "message" | "incoming_call" | "missed_call" | "friendship_reminder";
  expires_at: string;
  content?: string;
};

// Per-delivery push hints from public.bro_delivery_hints(category, priority,
// mention, muted). Used to route channel/priority and to honour mute.
export type DeliveryHints = {
  category: string;
  priority: number;
  mention: boolean;
  muted: boolean;
};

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

const isCall = (kind: Delivery["kind"]) =>
  kind === "incoming_call" || kind === "missed_call";

/**
 * Map delivery hints + kind to the notification channel and FCM priority.
 * Category wins (calls -> bro_calls, mentions -> bro_mentions, everything
 * else -> bro_messages); calls are always HIGH priority.
 */
export function deliveryPolicy(hints: DeliveryHints, call: boolean) {
  let channelId = "bro_messages";
  if (call) channelId = "bro_calls";
  else if (hints.category === "mention") channelId = "bro_mentions";
  return { channelId, priority: call || hints.category === "mention" ? "HIGH" : "NORMAL" };
}

export function payload(
  job: Delivery,
  hints: DeliveryHints = { category: "dm", priority: 300, mention: false, muted: false },
  now: number = Date.now(),
) {
  const call = isCall(job.kind);
  const eventTag = `${job.kind}-${job.source_id}`;
  const body = messages[job.kind];
  const ttl = Math.max(0, Math.ceil((Date.parse(job.expires_at) - now) / 1000));
  const { channelId, priority } = deliveryPolicy(hints, call);
  // Category/priority are routing metadata only — never include the sender or
  // message content in the push payload (content is sent separately/derived).
  const data = {
    kind: job.kind,
    conversation_id: job.conversation_id,
    recipient_user_id: job.recipient_id,
    event_id: eventTag,
    category: hints.category,
    priority_hint: String(hints.priority),
    ...(call ? { call_id: job.source_id, actions: "answer,decline" } : { message_id: job.source_id }),
    expires_at: job.expires_at,
  } as Record<string, string | undefined> & {
    kind: Delivery["kind"];
    conversation_id: string;
    recipient_user_id: string;
    event_id: string;
    category: string;
    priority_hint: string;
    expires_at: string;
    call_id?: string;
    message_id?: string;
    actions?: string;
  };
  return {
    token: job.token,
    data,
    ...(job.platform === "web"
      ? { webpush: { headers: { TTL: String(ttl) } } }
      : {
        notification: { title: "BRO", body },
        android: {
          priority,
          ttl: `${ttl}s`,
          notification: {
            tag: eventTag,
            visibility: "PRIVATE",
            channel_id: channelId,
            // Collapse messages per conversation while keeping calls distinct.
            ...(call
              ? { sound: "default" }
              : {
                group: job.conversation_id,
                groupSummary: "New messages",
              }),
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
