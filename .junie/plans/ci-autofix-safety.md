---
sessionId: session-261215-094448-19wo
---

# Requirements

### Goal
Resolve the currently failing GitHub checks described in the incident history by verifying the exact run and commit, applying only necessary scoped fixes, and independently validating the result. This task is incident repair, not implementation of a future autofix system or documentation work.

### Scope and acceptance criteria
- Pin every diagnosis and repair to the exact failing workflow run and commit SHA; record the failed job and relevant sanitized evidence.
- Inspect the current checkout and any agent PR before editing; do not apply a fix to a different or stale revision.
- Fix only verified causes in the affected source, tests, or workflow configuration. Unknown failures and Supabase credentials/deployment state remain operator diagnostics.
- Independently inspect the complete resulting diff and run relevant local gates; require the applicable GitHub checks and branch protections to pass before any merge.
- Work in this single integrator-owned tree; do not start parallel agents or use destructive Git commands. Keep edits scoped and avoid unrelated changes.
- Do not write project documentation or implement the proposed future autofix router/workflow in this incident task.
- Do not change secrets, apply production migrations, deploy, publish releases, or claim schema-dependent work shipped without explicit migration confirmation.

### Out of scope
- Implementing the future CI autofix framework or its runbook/documentation.
- Changing repository/environment secrets, applying production migrations, deploying, publishing releases, or bypassing branch protections.

# Technical Design

### Current Implementation
- `.github/workflows/ci.yml` runs Flutter `analyze`, `test`, `web`, and `android` matrix checks with Flutter `3.47.7`; it captures per-check output in a runner temp file and emits log annotations. CI has read-only repository permissions.
- `.github/workflows/pages.yml` builds and deploys the landing page plus PWA by invoking `./scripts/build.sh web`; `scripts/build.sh` owns the `/app/` packaging and generated web configuration.
- `.github/workflows/supabase.yml` runs backend tests and has a `migration-gate` that already errors when it finds pending migrations while `SUPABASE_PRODUCTION_DEPLOY_ENABLED` is not `true`. However, `supabase migration list` stderr is suppressed and its pipeline is not checked with `pipefail`, so CLI/query failure can be mistaken for an empty migration list. Production deploy runs only on `main` when enabled and requires the `supabase-production` environment credentials.
- `.github/workflows/build-apk.yml` verifies signing and public client config, creates signed APKs, and publishes GitHub Releases for version-matching `v*` tags (or builds on manual dispatch); the job has `contents: write`.
- `AGENTS.md` requires isolated worktrees, non-overlapping ownership, independent integrator verification, structured reports, bounded test runs, small verified waves, and confirmed production migration before schema-dependent work is considered shipped. The previous CI report also showed a run SHA differing from the checkout, so triage and fixes must stay pinned to the exact run SHA.

### Key Decisions
 - Use the identified failing run and SHA as the source of truth; if the SHA cannot be verified against available evidence, stop before editing.
- Make the smallest source-level or workflow correction that addresses a reproduced failure; leave unrelated cleanup and future automation out of scope.
- A merge is conditional on reviewing the complete diff, passing applicable checks, and confirming that authenticated GitHub access permits the requested operation without bypassing protections. If those conditions cannot be established, leave the PR unmerged and report the blocker.
- Keep Supabase credentials, production migrations/deployments, and signed release publication outside this repair task.

### Architecture Diagram
```mermaid
graph LR
 CI[Failing run and exact SHA] --> I[Incident and PR inspection]
 I --> F[Scoped repair, if reproduced]
 F --> V[Local verification and diff review]
 V --> G[Applicable GitHub checks and protections]
 G --> M[Merge only if authorized and green]
 I --> S[Supabase operator diagnosis]
```

### File Structure
- No planned file changes before the exact run, SHA, current checkout, and candidate PR have been inspected.
- Edit only files directly responsible for a confirmed failing check; do not add documentation or a general autofix workflow.
- Do not alter release workflows, credentials, or production deployment controls as part of this repair.

### Risks and mitigations
- **Wrong source revision:** verify run SHA against the checked-out or PR revision before editing; do not port changes blindly across revisions.
- **Unrelated or destructive changes:** avoid parallel agents, inspect the initial working tree, keep the patch scoped, and never use destructive Git recovery commands.
- **False-safe repair or weakened tests:** preserve test intent, independently inspect the diff, and do not merge on an agent claim or a green check alone.
- **Suppressed Supabase CLI failure mistaken for clean schema:** preserve the existing disabled-gate error and make migration query errors fail distinctly; never treat an empty parse result after a command failure as clean.
- **Client code shipped without schema:** keep schema-dependent work open/client-side-only until an authorized maintainer verifies the production migration is applied.
- **Unavailable remote authority:** if authenticated GitHub permissions, required checks, or branch protections cannot be verified, do not merge or claim the PR is integrated.

# Testing

### Validation Approach
- Reproduce or corroborate each failure against the exact run logs and commit before making code changes.
- Run the narrow relevant test/check first; then run `/home/marvel/flutter_sdk/bin/flutter analyze`, `/home/marvel/flutter_sdk/bin/flutter test`, `./scripts/build.sh web`, and Android build only as relevant and feasible.
- Inspect `git diff` and changed paths; confirm no unrelated or documentation changes.
- Before merging, verify the PR head includes the repair, all configured required checks are green, branch protections are satisfied, and the available authenticated identity can perform the requested merge. Do not deploy or publish a release.

# Delivery Steps

### ✓ Step 1: Pin the failing runs, SHA, checkout, and PR state
Establish whether the reported failures still apply to the current branch and any agent PR.
- Inspect the working-tree state without disturbing existing changes.
- Verify failing run IDs, exact commit SHA, failed jobs/log evidence, current checkout, and open candidate PRs.
- Report remote access limitations before attempting any write operation.

### * Step 2: Apply minimal fixes for confirmed code failures
Only reproduced, in-scope failures receive source, test, or workflow changes.
- Fix the confirmed unsupported Dart operator and any other verified analyzer/build issue at the correct revision.
- Update the failing widget test only if current behavior and intended expectations are independently established.
- Treat missing Supabase credentials or production state as diagnostics; do not change secrets, migrations, or deploy settings to force green.

###   Step 3: Independently verify the repair and review the diff
The repair is ready for integration only after relevant local gates and complete diff review.
- Run the relevant Flutter tests/analyze/build checks once, expanding to the acceptance gates where applicable.
- Ensure test expectations are not weakened and the patch contains no unrelated files.
- Confirm applicable GitHub workflows and required checks on the exact candidate revision.

###   Step 4: Merge only after all integration gates are satisfied
Merge the repaired PR only if the requested operation is available and safe under repository protections.
- Confirm the candidate contains the verified fix, required checks pass, and no unresolved scope or schema concern remains.
- Use only the normal protected merge path; if access or checks are missing, leave it unmerged and state exactly what is blocked.
- Do not publish a release or perform production deployment as part of this task.