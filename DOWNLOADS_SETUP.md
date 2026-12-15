# Public Android downloads (Cloudflare R2)

APK hosting is deliberately separate from the private `chat-app-storage` bucket used for authenticated chat attachments. The release workflow will keep publishing GitHub Releases regardless; R2-backed `/downloads/...` links stay disabled until the infrastructure below is provisioned.

## One-time setup

1. In Cloudflare R2, create a **private** bucket named `bro-public-releases`. Do not enable public bucket access; downloads are served through the allow-listed Worker endpoints.
2. Create a Cloudflare API token with Worker edit and R2 object read/write permissions for the account. In GitHub repository Actions secrets, add `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.
3. Deploy `cloudflare/storage/wrangler.jsonc` so the Worker has the separate `PUBLIC_DOWNLOADS` binding. Preserve its existing `CHAT_STORAGE` binding and existing Supabase/URL-signing secrets. The Worker exposes only fixed APK names and `latest.json` under `/downloads/`; it does not expose arbitrary R2 keys. Note the deployed `bro-chat-storage` Worker origin, for example `https://bro-chat-storage.<account-subdomain>.workers.dev`.
4. In Vercel, deploy this project with the `api/downloads/[...path].js` function. Set the project environment variable `DOWNLOADS_ORIGIN` to the Worker origin (no trailing path). Keep it server-side; it does not belong in browser code.
5. In the GitHub repository Actions variables, set `PUBLIC_DOWNLOAD_BASE_URL` to `https://bro.omixsystems.store/downloads`. Set the same build environment variable in Vercel. If GitHub Pages is used as a fallback, its Actions workflow also reads this variable. This is the public URL rewritten by Vercel to its server-side Worker proxy.
6. Run a tagged APK release. The workflow creates SHA-256 checksums, uploads the three ABI APKs and `latest.json` to R2, then deploys the Worker. Confirm the public endpoints (`/downloads/arm64.apk`, `/downloads/armv7.apk`, `/downloads/x86_64.apk`, and `/downloads/latest.json`) before announcing the mirror.

Until Cloudflare credentials/bucket and the Vercel environment are configured, the workflow emits a notice and skips R2 uploads. The generated landing metadata then retains the GitHub Releases asset URLs as a safe fallback rather than pointing visitors at a non-working mirror. Avoid setting `PUBLIC_DOWNLOAD_BASE_URL` before setup is complete.
