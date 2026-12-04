const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Cache-Control": "no-store",
};

const maxBodyBytes = 64 * 1024;

export interface AdminIdentity {
  id: string;
  email: string | null;
}

export interface ProviderInput {
  provider: string;
  name: string;
  endpointUrl: string;
  modelName: string;
  apiKey: string;
  enabled?: boolean;
  quotaLimit?: number;
  priority?: number;
  config?: Record<string, unknown>;
}

export interface AiAdminDependencies {
  authenticate(token: string): Promise<AdminIdentity | null>;
  isAuthorizedAdmin(email: string | null): Promise<boolean>;
  listProviders(token: string): Promise<unknown>;
  createProvider(token: string, input: ProviderInput): Promise<unknown>;
  updateProvider(
    token: string,
    providerId: string,
    input: Partial<ProviderInput>,
  ): Promise<unknown>;
  deleteProvider(token: string, providerId: string): Promise<unknown>;
  resetQuota(token: string, providerId: string): Promise<unknown>;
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

type Action =
  | { kind: "providers" }
  | { kind: "create" }
  | { kind: "update"; providerId: string }
  | { kind: "delete"; providerId: string }
  | { kind: "reset_quota"; providerId: string };

function resolveAction(method: string, pathname: string, body: Record<string, unknown>): Action | null {
  const path = pathname.replace(/\/+$/, "");

  if (method === "GET" && path.endsWith("/providers")) {
    return { kind: "providers" };
  }

  if (method === "POST") {
    if (path.endsWith("/providers/create")) return { kind: "create" };
    if (path.endsWith("/providers/update")) {
      const providerId = body.providerId;
      if (typeof providerId !== "string" || !providerId) return null;
      return { kind: "update", providerId };
    }
    if (path.endsWith("/providers/delete")) {
      const providerId = body.providerId;
      if (typeof providerId !== "string" || !providerId) return null;
      return { kind: "delete", providerId };
    }
    if (path.endsWith("/providers/reset-quota")) {
      const providerId = body.providerId;
      if (typeof providerId !== "string" || !providerId) return null;
      return { kind: "reset_quota", providerId };
    }
  }

  return null;
}

function parseProviderInput(body: Record<string, unknown>): ProviderInput | null {
  const provider = body.provider;
  const name = body.name;
  const endpointUrl = body.endpointUrl;
  const modelName = body.modelName;
  const apiKey = body.apiKey;

  if (
    typeof provider !== "string" || !provider ||
    typeof name !== "string" || !name ||
    typeof endpointUrl !== "string" || !/^https?:\/\//i.test(endpointUrl) ||
    typeof modelName !== "string" || !modelName ||
    typeof apiKey !== "string" || apiKey.length < 16
  ) return null;

  const enabled = body.enabled;
  const quotaLimit = body.quotaLimit;
  const priority = body.priority;
  const config = body.config;

  return {
    provider,
    name,
    endpointUrl,
    modelName,
    apiKey,
    enabled: typeof enabled === "boolean" ? enabled : undefined,
    quotaLimit: Number.isSafeInteger(quotaLimit) && (quotaLimit as number) >= 0
      ? quotaLimit as number
      : undefined,
    priority: Number.isSafeInteger(priority)
      ? priority as number
      : undefined,
    config: isRecord(config) ? config : undefined,
  };
}

function parseProviderUpdate(body: Record<string, unknown>): Partial<ProviderInput> {
  const update: Partial<ProviderInput> = {};

  if (typeof body.name === "string" && body.name) update.name = body.name;
  if (typeof body.endpointUrl === "string" && /^https?:\/\//i.test(body.endpointUrl)) {
    update.endpointUrl = body.endpointUrl;
  }
  if (typeof body.modelName === "string" && body.modelName) update.modelName = body.modelName;
  if (typeof body.apiKey === "string" && body.apiKey.length >= 16) update.apiKey = body.apiKey;
  if (typeof body.enabled === "boolean") update.enabled = body.enabled;
  if (Number.isSafeInteger(body.quotaLimit) && (body.quotaLimit as number) >= 0) {
    update.quotaLimit = body.quotaLimit as number;
  }
  if (Number.isSafeInteger(body.priority)) update.priority = body.priority as number;
  if (isRecord(body.config)) update.config = body.config;

  return update;
}

export function createAiAdminHandler(deps: AiAdminDependencies) {
  return async (request: Request): Promise<Response> => {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders });
    }

    const pathname = new URL(request.url).pathname;
    let body: Record<string, unknown> = {};

    if (request.method === "POST") {
      try {
        body = await readJson(request);
      } catch (_) {
        return reply(400, { error: "Invalid request body" });
      }
    }

    const action = resolveAction(request.method, pathname, body);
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

    let allowed: boolean;
    try {
      allowed = await deps.isAuthorizedAdmin(identity.email);
    } catch (_) {
      return reply(503, { error: "Admin service is temporarily unavailable" });
    }
    if (!allowed) return reply(403, { error: "Admin access is required" });

    try {
      switch (action.kind) {
        case "providers": {
          const result = await deps.listProviders(token);
          return reply(200, result);
        }
        case "create": {
          const input = parseProviderInput(body);
          if (!input) return reply(400, { error: "Provider details are invalid" });
          const result = await deps.createProvider(token, input);
          return reply(200, result);
        }
        case "update": {
          const update = parseProviderUpdate(body);
          if (Object.keys(update).length === 0) {
            return reply(400, { error: "No changes provided" });
          }
          const result = await deps.updateProvider(token, action.providerId, update);
          return reply(200, result);
        }
        case "delete": {
          const result = await deps.deleteProvider(token, action.providerId);
          return reply(200, result);
        }
        case "reset_quota": {
          const result = await deps.resetQuota(token, action.providerId);
          return reply(200, result);
        }
      }
    } catch (_) {
      return reply(503, { error: "Admin operation could not be completed" });
    }
  };
}
