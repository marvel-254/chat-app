const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Cache-Control": "no-store",
};

const maxBodyBytes = 16 * 1024;

export interface AdminIdentity {
  id: string;
}

export interface RotationMetadata {
  version: number;
  rotatedAt: string;
}

export interface AiAdminDependencies {
  authenticate(token: string): Promise<AdminIdentity | null>;
  authorize(token: string, userId: string, requireAal2: boolean): Promise<boolean>;
  getStatus(token: string, userId: string): Promise<unknown>;
  rotateKey(
    token: string,
    userId: string,
    providerKey: string,
  ): Promise<unknown>;
}

function reply(status: number, body: unknown): Response {
  return Response.json(body, { status, headers: corsHeaders });
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

async function readJson(request: Request): Promise<Record<string, unknown>> {
  const declaredLength = Number(request.headers.get("Content-Length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > maxBodyBytes) {
    throw new Error("Request body is too large");
  }

  const reader = request.body?.getReader();
  if (!reader) throw new Error("Request body is required");

  const chunks: Uint8Array[] = [];
  let length = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    length += value.byteLength;
    if (length > maxBodyBytes) {
      await reader.cancel();
      throw new Error("Request body is too large");
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }

  const value: unknown = JSON.parse(new TextDecoder().decode(bytes));
  if (!isRecord(value)) throw new Error("Invalid request body");
  return value;
}

function statusResponse(value: unknown): Record<string, unknown> | null {
  if (
    !isRecord(value) || !isRecord(value.provider) || !isRecord(value.metrics)
  ) return null;
  const provider = value.provider;
  if (typeof provider.configured !== "boolean") return null;
  const metrics = value.metrics;
  const metricFields = ["requests", "successes", "errors", "limitHits"] as const;
  if (
    !Number.isSafeInteger(metrics.periodDays) ||
    (metrics.periodDays as number) < 1 ||
    metricFields.some((field) =>
      !Number.isSafeInteger(metrics[field]) || (metrics[field] as number) < 0
    )
  ) return null;

  const activeVersion = provider.activeVersion;
  const rotatedAt = provider.rotatedAt;
  const history = Array.isArray(value.rotationHistory)
    ? value.rotationHistory.slice(0, 10).flatMap((entry) => {
      if (
        !isRecord(entry) || !Number.isSafeInteger(entry.version) ||
        typeof entry.rotatedAt !== "string"
      ) return [];
      return [{ version: entry.version, rotatedAt: entry.rotatedAt }];
    })
    : [];

  return {
    provider: {
      name: "inference.dahl.global",
      configured: provider.configured,
      activeVersion: Number.isSafeInteger(activeVersion) ? activeVersion : null,
      rotatedAt: typeof rotatedAt === "string" ? rotatedAt : null,
      connectivity: "not_checked",
    },
    rotationHistory: history,
    metrics: {
      periodDays: metrics.periodDays,
      requests: metrics.requests,
      successes: metrics.successes,
      errors: metrics.errors,
      limitHits: metrics.limitHits,
    },
  };
}

function rotationResponse(value: unknown): Record<string, unknown> | null {
  if (
    !isRecord(value) || !Number.isSafeInteger(value.version) ||
    typeof value.rotatedAt !== "string"
  ) return null;
  return { rotated: true, version: value.version, rotatedAt: value.rotatedAt };
}

export function createAiAdminHandler(deps: AiAdminDependencies) {
  return async (request: Request): Promise<Response> => {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders });
    }

    const pathname = new URL(request.url).pathname.replace(/\/+$/, "");
    let action: "status" | "rotate" | null = null;
    let body: Record<string, unknown> = {};

    if (request.method === "GET" && pathname.endsWith("/status")) {
      action = "status";
    } else if (request.method === "POST") {
      try {
        body = await readJson(request);
      } catch (_) {
        return reply(400, { error: "Invalid request body" });
      }

      if (pathname.endsWith("/keys/rotate")) action = "rotate";
      else if (pathname.endsWith("/status")) action = "status";
      else if (pathname.endsWith("/ai-admin")) {
        if (body.action === "status") action = "status";
        if (body.action === "rotate") action = "rotate";
      }
    }

    if (!action) {
      return reply(
        request.method === "GET" || request.method === "POST" ? 404 : 405,
        { error: "Unsupported admin operation" },
      );
    }

    const authorization = request.headers.get("Authorization");
    if (!authorization?.startsWith("Bearer ")) {
      return reply(401, { error: "Sign in to continue" });
    }
    const token = authorization.slice(7).trim();
    if (!token) return reply(401, { error: "Sign in to continue" });

    let identity: AdminIdentity | null;
    try {
      identity = await deps.authenticate(token);
    } catch (_) {
      return reply(503, { error: "Admin service is temporarily unavailable" });
    }
    if (!identity) return reply(401, { error: "Your session is invalid" });

    const requiresAal2 = action === "rotate";
    let allowed: boolean;
    try {
      allowed = await deps.authorize(token, identity.id, requiresAal2);
    } catch (_) {
      return reply(503, { error: "Admin service is temporarily unavailable" });
    }
    if (!allowed) {
      return reply(403, {
        error: requiresAal2
          ? "Operator access with MFA is required"
          : "Operator access is required",
      });
    }

    if (action === "status") {
      try {
        const status = statusResponse(await deps.getStatus(token, identity.id));
        if (!status) throw new Error("Invalid status response");
        return reply(200, status);
      } catch (_) {
        return reply(503, { error: "System status is temporarily unavailable" });
      }
    }

    const providerKey = body.providerKey;
    if (
      typeof providerKey !== "string" || providerKey.trim().length === 0 ||
      providerKey.length < 16 || providerKey.length > 4096
    ) {
      return reply(400, { error: "Enter a valid provider key" });
    }

    try {
      const metadata = rotationResponse(
        await deps.rotateKey(token, identity.id, providerKey),
      );
      if (!metadata) throw new Error("Invalid rotation response");
      return reply(200, metadata);
    } catch (_) {
      return reply(503, { error: "Key rotation could not be completed" });
    }
  };
}