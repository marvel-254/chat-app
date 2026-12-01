# BRO Operator Console Deployment

Deploy the console as a separate Vercel project so its build and domain remain independent of the consumer app. The GitHub Actions workflow deploys it through the Vercel CLI; the Vercel Git integration is not required.

1. Create a separate Vercel project for this repository and set its Root Directory to `admin-console/`.
2. Keep **Include source files outside of the Root Directory in the Build Step** enabled; the Flutter entrypoint and shared build script are in the repository root.
3. Use the `Other` framework preset. `admin-console/vercel.json` builds the console into `admin-console/dist` and rewrites browser routes to the Flutter entrypoint. The admin build removes consumer-only metadata and service-worker registration from its generated HTML.
4. Configure `SUPABASE_URL` and `SUPABASE_ANON_KEY` for the project. The anon/publishable key is public client configuration; never add `SUPABASE_SERVICE_ROLE_KEY` or a provider key to this project.
5. In GitHub Actions, set the `VERCEL_TOKEN` repository secret and `VERCEL_PROJECT_ID` repository variable. Prefer a project-scoped token. `.github/workflows/deploy-admin-console.yml` deploys on relevant pushes to `main` and can be run manually.
6. Assign a dedicated domain such as `admin.<your-domain>` to this project. Optional Vercel access protection is an extra perimeter, not authorization.
7. Provision operators directly in the private database allowlist and ensure each operator account has a TOTP factor enrolled. Key rotation requires a server-verified AAL2 session.

The console calls the `ai-admin` Edge Function with the signed-in Supabase session. Operator membership is checked on every request, and the database independently checks operator membership and AAL2 before rotating the Vault secret. The static console can be publicly reachable without granting admin access.

Provider connectivity is intentionally shown as **Not checked** in this first console version. The status UI does not claim that the upstream inference service is healthy until a provider-safe health check is added.