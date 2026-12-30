# Blood Language Experiment — Research & Migration Plan

Branch: `experiment/blood-language`
Parent: `main` @ `17dee58` (branch was in sync: clean, up to date with origin/main)
Status: **EXPERIMENT ONLY. Never merge to main.** This branch may not be pushed to `main`.
Goal: test whether the Blood programming language can *swap in* for parts of this
Flutter/Dart app (`bro_chat` v2.0.7+1, Flutter 3.47.x, 243 Dart files, ~88k LOC,
448 tests in `test/`) and deliver real performance, usability and app-size gains.

---

## 1. What Blood actually is (verified 2026-12-30)

Source of truth: `jkindrix/blood` (repo `jkindrix/blood`, ~203 stars at time of
research). Separate from unrelated languages named "Blood".

Design thesis: combine algebraic effects (Koka) + generational references (Vale)
+ linear/affine types + multiple dispatch (Julia) + content addressing (Unison) in
one systems language.

Status per README (checked directly):

- **Pre-release research compiler. No version tag. Not suitable for production.**
- Written in Blood, self-compiling, 103K lines Blood source, three-generation
  byte-identical bootstrap.
- Targets LLVM 18 IR; needs LLVM 18 (`llc-18`, `clang-18`, etc.) on the host.
- Runtime is Blood-native (no Rust runtime dependency).
- Passes 736/736 golden tests; 27/30 corpus programs compile.
- **No async/await, no generators, no scheduler, no mutexes/channels/atomics.**
  Concurrency is raw `pthread_create`/`join` only.
- Effects are partial: no multi-shot/deferred `resume`; >8-byte values can't cross
  `resume`; builtin I/O not tracked as an effect.
- Memory safety is runtime generation tracking (partial), not borrow checking.
- No package manager, formatter, or doc generator. Stdlib is 81 `.blood` files.
- macOS/LLVM 19 support not verified; Windows partial.
- **Caveat from its own CI:** parallel codegen drives peak RSS ~13 GB on a 16 GB
  runner; must run `--no-parallel` and needs swap.

Key doc files fetched during research (not vendored into the app yet):
`docs/spec/GRAMMAR.md`, `docs/KNOWN_LIMITATIONS.md`, `CONTRIBUTING.md`,
`build_first_gen_blood.sh`, `.github/workflows/ci.yml`.

### Honest read for THIS app

Blood is a research compiler for systems-style programs, not a mobile-app language.
This app is a Flutter UI + Dart services app. A literal full rewrite of the app in
Blood is **not viable**: no Flutter/WASM/mobile target, no async, no package manager,
pre-release. The only meaningful experiment is a **narrow, honest FFI/Dyn-Loaded
kernel swap** where Blood compiles a small pure-compute hot path to a native library
that the Dart app calls back into.

Because Blood needs LLVM 18 and this machine only has LLVM 23, and its bootstrap
needs ~13 GB peak RSS while this box has 7.7 GB / 2 cores, **building the Blood
compiler here is not possible today.** That constrains the experiment to
"prepared, reproducible, harness-ready" rather than "end-to-end replaced and
benchmarked in this session". Plan below makes that explicit and testable.

---

## 2. Replacement candidates (audited 2026-12-30)

Files are chosen because they are **pure Dart with no Flutter/IO/async I/O** — the
kind of code a compiled kernel can replace without touching platform channels.
Each has an existing test file, so "remove the Dart, keep the behaviour" is verifiable.

| # | Dart file | What it does | Test | Why it's a candidate |
|---|-----------|--------------|------|---------------------|
| 1 | `lib/services/media_format.dart` (193 LOC) | Content-sniff media type from magic bytes (JPEG/PNG/WebP/GIF/WAV/OGG/Opus/AAC/WebM/Matroska/MP4/M4A/HEIC/HEIF/MOV) | media format tests | Pure byte scanning, no allocation-heavy logic; good hot path for uploads |
| 2 | `lib/services/hibp_password_check.dart` | SHA-1 password hashing + k-anonymity suffix parse | crypto/codec tests | Pure crypto + small parse; SHA-1 is exactly what a native kernel is best at |
| 3 | `lib/services/legacy_message_codec.dart` | HKDF + AES-GCM decrypt of legacy messages | crypto tests | PointyCastle-heavy; a native AES-GCM/HKDF path is the classic FFI win. **Note:** `message_preview.dart` imports its format constants, so the codec must move first or together |
| 4 | `lib/services/encrypted_store.dart` | AES-256-GCM blob cipher (BRO1 magic + IV + ciphertext) | local_cache test | **Audit correction:** NOT pure — uses Flutter secure storage + async key custody. Port only the pure cipher part (`encrypted_crypto`-style), keep key storage in Dart. Move last |
| 5 | `lib/services/chat_mime_type.dart` | MIME/extension mapping | mime tests | Tiny pure mapping (low impact, included for completeness) |
| 6 | `lib/services/voice_note_codec.dart` | Voice-note envelope encode/decode + limits | voice note tests | Pure envelope logic, trivial but cheap to port |
| 7 | `lib/services/keyed_stream_cache.dart` | Dedupe/stream controller cache | keyed cache tests | Pure container logic; small, low-risk |
| 8 | `lib/services/cache/cache_core.dart` + `bro_cache.dart` | TTL/key/single-flight cache facade | cache tests | **Audit correction:** `bro_cache.dart` has NO production importers (server-side/test-only), so porting it has zero app benefit. Only `cache_core.dart` (243) is worth considering; it is already pure Dart |
| 9 | `lib/services/status_framing.dart`, `message_preview.dart`, `poll_message.dart` | Pure framing/preview/poll shaping | respective tests | Small pure transforms; batch as a "misc" group |

Not candidates (require Flutter/async/platform/UI): `call_*`, `supabase.dart`,
`push_notifications.dart`, all `lib/screens/**`, `lib/widgets/**`, `lib/ui/**`.

### Impact expectation (to be measured, not assumed)

- **Performance:** candidates 2–3 are crypto; native AES-GCM/HKDF is typically the
  largest real-world win (often 2–10x for bulk ops vs. Dart implementations), but
  small payload sizes may not amortize the FFI call — measure with the existing
  benchmarks/tests plus a microbenchmark harness.
- **App size:** replacing Dart helpers with a native lib does **not** reduce app size
  on its own (native .so/.a adds bytes). The honest size win comes from removing
  Dart codegen + avoiding duplicate implementations, and from `flutter build`
  output deltas. This experiment will *measure* size deltas rather than claim a
  guaranteed reduction.
- **Usability:** unaffected by design (no UI changes). Any usability gain would come
  from faster crypto/first-render, to be evidenced by timings, not claims.
- **Netlist of actual candidates after audit (from clover):** 12 files, 1,117 LOC;
  `media_format` (193), `hibp` (69), `legacy_message_codec` (56), `chat_mime_type`
  (50), `voice_note_codec` (57), `keyed_stream_cache` (40), `cache_core` (243),
  `bro_cache` (253, server-only), `status_framing` (58), `message_preview` (68),
  `poll_message` (39), plus `encrypted_store` (143, partial). 12 test files
  (953 LOC).

**Step 2 outcome (2026-12-30): Blood compiler is NOT obtainable on this machine.**
The Blood repo has **no prebuilt releases** (releases API returns zero). Its
compiler needs LLVM 18; the host only has LLVM 23.1.5 and installing LLVM 18 via
AUR (`clang18`/`llvm18`) requires a 59 MB tarball that downloaded at ~30 KB/s
(and the build afterward needs >1h on 2 cores). Even with a compiler, the
self-host bootstrap needs ~13 GB peak RSS vs. this host's 7.7 GB. **Therefore no
real Blood kernel can be built in this environment.** Everything below that
assumes a real kernel is prepared-and-gated in CI (the `blood-kernel` job)
and/or on a capable machine. We do NOT ship a fake Blood implementation.

The experiment delivers, today, on this branch:
- `docs/blood-experiment/PLAN.md` (this plan) with research + audit + honest scope.
- `lib/blood/experiment/blood_kernel.dart` — FFI-bridge interface + pure-Dart
  fallback (analyzes clean, `flutter test` green).
- `test/blood_differential_test.dart` — differential harness (green today;
  activates parity checks when a kernel is linked).
- `scripts/build_blood_kernel.sh` — fails loudly, never fakes a build.
- `.github/workflows/ci.yml` — opt-in `blood-kernel` job (LLVM 18 + build +
  differential + corpus checks) ready for a capable runner.

**Remaining work when a Blood toolchain is available** (Step 3–7): port each
candidate to real `*.blood`, compile via the script, run differential/fuzz tests,
delete the replaced Dart file, measure size/perf, run the full CI matrix on the
branch, then report go/no-go. The harness and CI are already in place.

---

## 3. Step-by-step switch plan (the actual work)

**Step 0 — Baseline (done).**
Record: commit SHA, Dart/Flutter versions, test count (448), clean tree, build sizes
for each platform before/after. No changes to `main`.

**Step 1 — Scaffold the experiment (branch only).**
- Create branch `experiment/blood-language` (done).
- Add `docs/blood-experiment/` with: this plan, candidate table, and a measurement
  harness (see Step 5).
- Add a `BloodBridge` Dart interface: one abstract class per candidate, with a
  `dart:ffi` implementation and a pure-Dart fallback. The app selects impl at
  runtime so behaviour is identical either way.

**Step 2 — Prove the build story before writing app code.**
- Confirm Blood compiler toolchain requirement (LLVM 18) and whether a usable
  compiler can be obtained on this box (download prebuilt / container / install).
- If not obtainable: stop here and document the blocker + a CI job (GitHub
  runner with LLVM 18, or a container) that builds the kernel and runs the
  differential tests. **Do not ship a fake "Blood" implementation.**

**Step 3 — Port candidates to Blood, one at a time, smallest first.**
Order: `#5 chat_mime_type` → `#6 voice_note_codec` → `#1 media_format` →
`#2 hibp_sha1` → `#3/#4 encrypted_store/legacy_codec` → `#8 cache_core`.
Each port: write `*.blood`, compile to native lib, wire FFI, keep the Dart test
suite green.

**Step 4 — Replace + remove Dart.**
- After each candidate passes differential tests (Blood output == Dart output on
  the full existing test corpus + fuzz cases), **delete the replaced Dart file**.
- Keep a `lib/services/_compat/` shim only if the call sites need to stay stable;
  prefer direct call-site updates so no dead Dart remains (per your instruction:
  "do not retain any replaced dart").
- Update imports/route registries so nothing references deleted files.

**Step 5 — Substantial testing.**
- `flutter analyze` (no new infos/errors).
- `flutter test` full suite (448 tests) — all must pass.
- Differential/fuzz harness: compare Blood kernel vs. original Dart algorithm on
  edge inputs (empty, truncated, wrong magic, huge files, invalid base64, UTF-8
  boundaries).
- Build checks: web + android debug (`./scripts/build.sh web`, `flutter build apk
  --debug`), mirroring CI matrix.
- Benchmarks: microbench the ported hot paths (crypto throughput, media sniff
  throughput) vs. the Dart baseline, recorded in `docs/blood-experiment/results.md`.

**Step 6 — GitHub Actions CI (build + checks).**
- Extend/keep `.github/workflows/ci.yml` (matrix: analyze, test, web, web-test,
  android) so every push on the branch runs the same checks.
- Add a `blood-kernel` job that installs LLVM 18 (apt.llvm.org, as Blood's own CI
  does) and builds/link-tests the Blood kernel and runs differential tests.
- **No merge to `main`; no `release`/`build-apk` on `main` triggered by this branch
  unless you explicitly ask.** Branch is experimental.

**Step 7 — Report.**
- Overview of every file replaced, every file removed, test/build/CI results,
  measured perf/size deltas, and a go/no-go recommendation on whether Blood is
  worth pursuing for this app.

---

## 4. Constraints discovered (blockers to watch)

1. **No LLVM 18 here** (only 23.1.5) and **no Blood binary/buildable source** in
   this environment (deep clone failed on network; prebuilt download not
   confirmed). Blood compiler build needs ~13 GB RSS / this box has 7.7 GB.
2. Blood is pre-release, no stable API/SDK, no mobile/WASM target.
3. `dart:ffi` on web is not available — any FFI kernel is native-only (Android/
   iOS/desktop), so web must keep the Dart fallback. This is a real usability/
   consistency constraint.
4. Removing Dart files invalidates any call sites; must update all imports in the
   same change set.

## 5. Definition of done

- Branch only; `main` untouched (verified by `git log`/`git diff main..HEAD`).
- Every replaced Dart file removed; build passes; full test suite passes.
- CI green on the branch (analyze/test/web/web-test/android + blood-kernel job).
- Measured numbers for perf and size, not adjectives.
- Clear go/no-go and remaining risks documented.

---

## 6. Results as of 2026-12-30 (commit 9e064bc, PR #373)

**Status: scaffold ready; real Blood kernel NOT buildable on this host.**

- Branch `experiment/blood-language`, PR #373 opened (experiment, not for merge).
- `main` untouched: 0 commits ahead; working tree clean apart from the branch.
- Delivered: `PLAN.md` (research/audit/plan), `lib/blood/experiment/blood_kernel.dart`
  (FFI bridge + pure-Dart fallback), `test/blood_differential_test.dart`
  (differential harness; green, skips parity without a kernel),
  `scripts/build_blood_kernel.sh` (fails loudly, exit 2, no fake build), and an
  opt-in `blood-kernel` job in `ci.yml`.
- CI on PR #373: all passing — flutter analyze/test/web/web-test/android, CodeQL,
  CodeRabbit, site-nav, calls-push, migration gate; `blood-kernel` skipped by
  design (opt-in, needs LLVM18/build kernel).
- `flutter analyze` on new files: clean. Candidate baseline tests: 15/15 pass.
- Blocker: Blood compiler not obtainable — no prebuilt releases; needs LLVM 18
  (host has LLVM 23; AUR llvm18 install still building from source on 2 cores);
  and the self-host bootstrap needs ~13 GB peak RSS vs 7.7 GB host RAM.
- No Dart files replaced or removed yet (blocked). No perf/size measurements
  possible without a real kernel.

**Go/no-go so far: NO-GO for a full Blood swap in this environment.** The harness
and CI job are in place so that, on a capable runner (LLVM 18 + ≥16 GB RAM,
or a self-hosted runner), Step 3 can proceed port-by-port. Revisit the LLVM 18
install status if you want to attempt the compiler build here anyway.

**Next concrete actions when you decide:** (1) either give me a machine/runner with
LLVM 18 and >16 GB RAM to build the Blood compiler + kernel, or (2) accept the
prepared harness/CI and re-run Step 3 later. I will not replace/remove any Dart
file or merge to `main` until a real kernel passes differential tests and you
confirm.

---

## 7. Verified empirical findings (2026-12-30, updated)

**Status: the BUILD PIPELINE IS PROVEN WORKING. A full string/pointer kernel is
blocked by a seed-compiler codegen gap, not by the approach.**

### What was actually achieved (empirical, this host)

Discovered a **prebuilt bootstrap seed compiler** in the Blood repo
(`bootstrap/seed`, Blood Compiler 0.1.0) that runs here — no compiler build is
needed to *use* it. With LLVM 23's `llc` aliased to `llc-18` and the repo's
`libblood_runtime_blood.a`, the full pipeline is proven end to end:

1. `blood_seed build x.blood --emit obj` -> LLVM IR -> object
2. `cc -shared x.o libblood_runtime_blood.a -o libblood_kernel.so`
   (`--allow-multiple-definition`)
3. a C-ABI function exports as `defNN_<name>` and is callable via `dlopen`
   (verified: `def20_blood_add(1,2)` returned `3` via Python ctypes)

### The blocker (precise)

The **0.1.0 seed compiler has a codegen bug for pointer reassignment/increment**:
code that *type-checks* produces malformed LLVM IR
(`store ptr 1, ptr %_27`, an integer stored where a pointer is expected) and
fails at `llc`. The MIME kernel is correctly written (type-checks + codegens) but
the seed cannot produce a working object for it. Read-only deref (`*p`) works;
the failing construct is `q = q + 1` pointer walking.

The newer self-host compiler (which supports pointer walking) needs the ~13GB
self-host bootstrap build — this 7.7GB/2-core host cannot run it, and its own
CI uses `--no-parallel` for exactly that RAM reason.

### What was delivered (this session)

- `lib/blood/experiment/kernel/mime.blood` — prepared MIME port (correct mapping,
  integer-return ABI that matches the Dart impl), annotated as pending.
- `scripts/build_blood_kernel.sh` — rewritten to the VERIFIED pipeline
  (seed -> obj -> .so with runtime) with fail-loud behaviour and status output.
- `test/blood_differential_test.dart` — corpus-based parity harness (mirrors the
  app's media fixtures; green today; kernel mode enforces equality when present).

### Test / CI status

- `flutter analyze` on new files: clean. Differential harness: pass (skips
  kernel-mode without a library).
- Candidate baseline tests: 15/15 pass.
- PR #373 CI: all green (`analyze/test/web/web-test/android` + CodeQL/Coderabbit;
  `blood-kernel` skipped as opt-in).
- `main` untouched (0 commits ahead).

### Go/no-go

- **Mechanism: GO** — Blood can compile, link, and expose C-ABI functions to Dart
  via FFI on this host (proven with an integer kernel).
- **Full string/pointer kernel on THIS host: NO-GO** — blocked by the 0.1.0 seed
  pointer-walking codegen gap (and the 13GB bootstrap needed for the compiler
  that would fix it).

### Next steps

1. Build the newer self-host compiler on a runner with >16GB RAM, or obtain a
   Blood release/seed that fixes the pointer-walking IR bug, then compile
   `mime.blood` and run the differential harness (kernel == Dart on the corpus).
2. Then replace/remove the Dart file, measure perf/size, and only merge on
   explicit approval.
