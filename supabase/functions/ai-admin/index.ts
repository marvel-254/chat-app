import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import {
  createAiAdminHandler,
  type AiAdminDependencies,
  type ProviderInput,
} from "./handler.ts";

function callerClient(token: string) {
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !anonKey) throw new Error("Supabase is not configured");
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

const dependencies: AiAdminDependencies = {
  async authenticate(token) {
    const { data, error } = await callerClient(token).auth.getUser(token);
    if (error || !data.user) return null;
    return { id: data.user.id, email: data.user.email ?? null };
  },
  async isAuthorizedAdmin(email: string | null): Promise<boolean> {
    return email === "kipkiruigideon890@gmail.com";
  },
  async listProviders(token) {
    const { data, error } = await callerClient(token).rpc("ai_admin_list_providers");
    if (error) throw new Error("Provider list is unavailable");
    return data;
  },
  async createProvider(token, input: ProviderInput) {
    const { data, error } = await callerClient(token).rpc("ai_admin_create_provider", {
      p_provider: input.provider,
      p_name: input.name,
      p_endpoint_url: input.endpointUrl,
      p_model_name: input.modelName,
      p_api_key: input.apiKey,
      p_enabled: input.enabled ?? true,
      p_quota_limit: input.quotaLimit ?? 10000,
      p_priority: input.priority ?? 100,
      p_config: input.config ?? {},
    });
    if (error) throw new Error("Provider creation failed");
    return data;
  },
  async updateProvider(token, providerId, input: Partial<ProviderInput>) {
    const { data, error } = await callerClient(token).rpc("ai_admin_update_provider", {
      p_provider_id: providerId,
      p_name: input.name ?? null,
      p_endpoint_url: input.endpointUrl ?? null,
      p_model_name: input.modelName ?? null,
      p_api_key: input.apiKey ?? null,
      p_enabled: input.enabled ?? null,
      p_quota_limit: input.quotaLimit ?? null,
      p_priority: input.priority ?? null,
      p_config: input.config ?? null,
    });
    if (error) throw new Error("Provider update failed");
    return data;
  },
  async deleteProvider(token, providerId) {
    const { data, error } = await callerClient(token).rpc("ai_admin_delete_provider", {
      p_provider_id: providerId,
    });
    if (error) throw new Error("Provider deletion failed");
    return data;
  },
  async resetQuota(token, providerId) {
    const { data, error } = await callerClient(token).rpc("ai_admin_reset_provider_quota", {
      p_provider_id: providerId,
    });
    if (error) throw new Error("Quota reset failed");
    return data;
  },
};

Deno.serve(createAiAdminHandler(dependencies));
