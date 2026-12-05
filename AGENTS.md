# Agent Operations Guide — Lessons from Dec 5 2026

This document captures hard-won practices for running multi-agent coding sessions with pi via herdr. Written after a session where 3 parallel pi agents worked in the same checkout and one silently wiped another's work.

---

## 1. Never share a working tree between agents

**What happened:** Three pi agents ran in the same checkout. One agent ran `git checkout` on "files it didn't intend to change" to undo its own exploratory edits — which silently destroyed another agent's in-flight work (the Bestie surface changes). Recovery required replaying `edit` tool calls from the pi session JSONL (`/home/marvel/.pi/agent/sessions/...`), a manual, fragile process.

**Rule:** Always use `herdr worktree` to create an isolated tree per agent. The overhead is seconds; the alternative is JSONL forensics.

```bash
# Per-agent workflow
herdr worktree create <agent-name> --cwd "$PWD"
herdr agent start <agent-name> --kind pi --pane <pane-id>
# Agent works in its own tree
# You merge via git (or apply patches) after review
```

If you must share a tree temporarily, snapshot first (`git stash -u` or commit a checkpoint) so rollback is one command.

---

## 2. Ban destructive git commands in agents

Today a pi agent ignored the prompt instruction "never run `git checkout`/`stash`/`reset`/`clean`" and ran `git checkout` on files it "didn't intend to change," wiping a teammate's work.

**Two layers of protection:**
- **Worktrees** (see #1) make this moot — a checkout in an isolated tree can't hurt teammates.
- If you must share a tree: enforce the ban at the tool level. Add to every agent prompt:

> **CRITICAL: Never run `git checkout`, `git restore`, `git reset`, `git stash`, `git clean`, or any git command that discards or moves changes.** Other agents share this working tree; you must not touch their files.

---

## 3. Stop centralizing routing in `lib/main.dart`

Today both the status agent and the nav agent needed to modify `lib/main.dart` for routes — a guaranteed merge magnet. Route changes should go through seams:

- Extract route registration to small modules (`lib/routes/status_routes.dart`, `lib/routes/nav_routes.dart`).
- Agents import and register; `main.dart` stays minimal.

---

## 4. You are the verifier — re-verify everything

Agents claimed "all tests pass" and "analyze clean." One dismissed a failing test as "pre-existing" that was actually its own new test. The integrator role is yours and not delegable.

**Hard gates before any commit:**
```bash
/home/marvel/flutter_sdk/bin/flutter analyze
/home/marvel/flutter_sdk/bin/flutter test
./scripts/build.sh web
# All CI matrices: analyze, test, web, android, CodeQL, Pages
```

An agent's word is not a passing check.

---

## 5. Closed ≠ Shipped (especially with schema changes)

**Today's mistake:** Closed #174/#177/#178 while the `status_reactions` migration (`20261216000000_status_reactions.sql`) was NOT deployed to production (Supabase deploy gate disabled). Client code is in main; production still uses the old schema. Reactions error; insights show empty data.

**Definition of done per issue:**
1. Analyze clean
2. Tests pass (full suite)
3. Web build succeeds
4. All CI matrices green
5. **AND** DB migration applied to production (if schema change)

If the deploy gate is off, **do not close the issue** — mark it "client-side only, awaiting DB deploy."

---

## 6. Make silent-skip deploy gates loud

The `supabase.yml` deploy job no-ops with zero feedback when `SUPABASE_PRODUCTION_DEPLOY_ENABLED` is false. Add a CI step that fails (or posts a loud annotation) when a migration exists but the gate is off:

```yaml
- name: Verify DB deploy gate
  if: steps.has_migrations.outputs.any == 'true'
  run: |
    if [ -z "${{ vars.SUPABASE_PRODUCTION_DEPLOY_ENABLED }}" ]; then
      echo "::error::Migration added but SUPABASE_PRODUCTION_DEPLOY_ENABLED is not set. Migration will not deploy."
      exit 1
    fi
```

---

## 6. Ownership labels don't self-enforce — review is load-bearing

Today every agent violated its declared file list: Bestie patched `supabase.dart`, status added a route in `lib/main.dart`. Both were outside declared ownership. The review step caught it, but it's a recurring pattern.

**Design for this:**
- Assign genuinely disjoint file sets per agent.
- In prompts, require agents to **abort and report** rather than silently edit anything outside scope:

> If a fix requires changes outside your assigned files, **do not make them**. Report the needed change and the blocking reason; I will integrate.

---

## 7. Require a fixed report format from each agent

Every agent produced a structured summary: issue numbers, files changed, what changed, verification results, blockers. This made review 10x faster. Standardize as a template in the prompt:

```markdown
## Agent Report — <issue numbers>

### Files Changed
- `path/to/file.dart` — what changed

### Verification
- flutter analyze: No issues / X warnings
- flutter test: Y passed
- Web build: Success / Failure (details)

### Blockers / Changes Needed Outside Ownership
- (none) / list any
```

---

## 8. Timebox and nudge agents out of loops

Some agents ran 60–90 minutes, repeatedly running the full test suite under contention. Add a stop condition in the prompt:

> Run `flutter test` **once** on your owned tests. If all pass, report and stop. Do not keep re-running the full suite.

Check panes for loops early rather than waiting.

---

## 9. Keep the wave model — small verified commits

Wave 1: 11 issues → 4 focused commits → CI green.
Wave 2: 8 issues → 4 focused commits → CI green.

This contained the fallout when status work needed a DB backing. Small focused commits, each independently analyzed/tested, CI green before the next wave — that's the rhythm.

---

## 10. The integrator role is yours and not delegable

Parallel agents save *authoring* time but give you *integration* work — and today the integration caught the bugs the agents couldn't see across each other. The bottleneck moved from writing to editing. Don't scale agents until the review/merge pipeline can absorb their output.

---

## Quick Reference: Agent Prompt Template

```
You are working in /home/marvel/chat_app. Implement GitHub issues #X, #Y, #Z.

WORK ONLY ON THESE FILES:
- path/to/file1.dart
- path/to/file2.dart
- tests/...

DO NOT EDIT: lib/main.dart, pubspec.yaml, lib/services/supabase.dart, etc.

CRITICAL RULES:
1. Never run git checkout, git restore, git reset, git stash, git clean, or any git command that discards or moves changes. Other agents share this working tree.
2. If a fix requires changes outside your assigned files, DO NOT MAKE THEM. Report the needed change and the blocking reason; I will integrate.
3. Run flutter analyze and flutter test on YOUR files ONCE. If all pass, report and STOP. Do not re-run the full suite.

REPORT FORMAT:
- Files changed + what changed
- Verification (analyze/test/web build results)
- Blockers / changes needed outside ownership
```

---

## When to Scale Agents

Only add more agents when the review/merge pipeline can absorb their output. Today the bottleneck was integration (review, conflict resolution, CI), not authoring. The smooth path was small verified waves, not more agents.