# Bro App — Prioritized Action Plan

**Date:** 2026-12-14
**Baseline:** Post-revert (commit 7de3b08), analyze clean, tests ~99% pass

---

## Phase 0: Immediate Fixes (This Week) 🔴

| # | Task | File(s) | Effort | Status |
|---|------|---------|--------|--------|
| 0.1 | Fix `StatusPalette` undefined | `lib/theme/app_colors.dart`, `lib/screens/status_viewer.dart` | 30 min | ⬜ |
| 0.2 | Verify all tests pass | `flutter test` | 10 min | ⬜ |
| 0.3 | Fix NavSidebar null safety | `lib/screens/navigation/nav_sidebar.dart` | ✅ Done | ✅ |
| 0.4 | Deploy forward-messages migration OR gate feature | Supabase dashboard / config flag | 1 hr | ⬜ |
| 0.5 | Document DB-dependent features as "awaiting deploy" | Issue tracker / docs | 30 min | ⬜ |

---

## Phase 1: Security Foundation (Weeks 1-4) 🔴

| # | Task | Description | Effort | Dependencies |
|---|------|-------------|--------|--------------|
| 1.1 | Double Ratchet implementation | Encrypt/decrypt for text, replies, edits, reactions, scheduled, voice notes, attachments | 2 weeks | libsignal dart bindings |
| 1.2 | Session establishment (X3DH) | Complete key agreement, pre-key bundles, signed pre-keys | 1 week | 1.1 |
| 1.3 | Session recovery | Offline recipients, device revocation, re-keying | 1 week | 1.2 |
| 1.4 | Multi-device E2EE | Sender keys, device list sync, key transparency | 1 week | 1.3 |
| 1.5 | TURN deployment | Coturn on Cloud Run / VM, credential API, relay-only switch | 3 days | Infra access |
| 1.6 | Call signalling auth | JWT validation, replay protection, rate limiting | 2 days | 1.5 |
| 1.7 | ICE/DTLS lifecycle hardening | State machine, timeout handling, reconnection | 2 days | 1.6 |

**Exit Criteria:** All message types E2EE by default; calls connect >95% on restrictive NATs.

---

## Phase 2: Call Parity (Weeks 5-8) 🟠

| # | Task | Description | Effort | Dependencies |
|---|------|-------------|--------|--------------|
| 2.1 | Group call architecture | SFU (mediasoup) or MCU design decision | 1 week | 1.5 |
| 2.2 | Group call signaling | Mesh vs SFU signaling, participant management | 1 week | 2.1 |
| 2.3 | Group call UI | Grid layout, speaker view, participant list | 1 week | 2.2 |
| 2.4 | Screen share | WebRTC getDisplayMedia, bandwidth adaptation | 1 week | 2.1 |
| 2.5 | Call recording (optional) | Server-side recording, consent UI | 1 week | 2.1 |

**Exit Criteria:** 8-person group calls, screen share, stable on mobile networks.

---

## Phase 3: Multi-Device Sync (Weeks 9-12) 🟠

| # | Task | Description | Effort | Dependencies |
|---|------|-------------|--------|--------------|
| 3.1 | Device registration UX | QR pairing, device naming, trust levels | 1 week | 1.4 |
| 3.2 | Message sync across devices | E2EE sender keys, history sync, read receipts | 2 weeks | 1.4 |
| 3.3 | Call handoff | Transfer active call between devices | 1 week | 2.3 |
| 3.4 | Session management | Revoke device, remote logout, security alerts | 1 week | 3.1 |

**Exit Criteria:** Seamless phone + desktop + tablet usage; message history sync.

---

## Phase 4: iOS Platform (Weeks 13-20) 🟠

| # | Task | Description | Effort | Dependencies |
|---|------|-------------|--------|--------------|
| 4.1 | iOS build config | Xcode project, signing, capabilities | 1 week | Mac access |
| 4.2 | APNs push setup | Firebase/APNs, VoIP push for calls | 1 week | Apple Dev account |
| 4.3 | iOS-specific UI | Cupertino adaptations, safe areas, gestures | 2 weeks | 4.1 |
| 4.4 | TestFlight beta | Internal testing, crash fixing | 2 weeks | 4.2 |
| 4.5 | App Store submission | Review, compliance, metadata | 2 weeks | 4.4 |
| 4.6 | CallKit integration | Native call UI, VoIP background | 2 weeks | 4.2 |

**Exit Criteria:** Bro on App Store, feature parity with Android/Web.

---

## Phase 5: UX Polish & Differentiation (Ongoing) 🟡

| # | Task | Description | Effort | Priority |
|---|------|-------------|--------|----------|
| 5.1 | Swipe to reply | Right swipe gesture, reply preview | 3 days | High |
| 5.2 | Swipe actions | Left swipe: star, forward, delete, pin | 3 days | High |
| 5.3 | Chat folders/filters | All, Unread, Groups, Circles, Favorites | 1 week | Medium |
| 5.4 | Topics in Circles | Threaded discussions, topic list UI | 2 weeks | Medium |
| 5.5 | Status Insights Pro | Creator analytics, audience retention, export | 2 weeks | High (differentiator) |
| 5.6 | Bestie in Groups | @bestie mentions, group context, shared quota | 2 weeks | High (differentiator) |
| 5.7 | Music Social | Collaborative playlists, listening parties | 2 weeks | Medium |
| 5.8 | Low data mode | Config, image compression, call bitrate cap | 1 week | Low |
| 5.9 | Incognito keyboard | FLAG_SECURE on composer, sensitive screens | 2 days | Low |

---

## Phase 6: Platform Hardening (Continuous) 🟢

| # | Task | Description | Cadence |
|---|------|-------------|---------|
| 6.1 | Dependency updates | Monthly `flutter pub upgrade --major-versions` | Monthly |
| 6.2 | Performance profiling | DevTools, frame timing, memory leaks | Per release |
| 6.3 | Security audit | Sentry, dependencies, Supabase RLS | Quarterly |
| 6.4 | Accessibility audit | Screen reader, contrast, tap targets | Per major release |
| 6.5 | Reduced motion verification | All animations respect OS setting | Per release |

---

## Risk Mitigation

| Risk | Probability | Impact | Mitigation |
|------|-------------|--------|------------|
| E2EE breaks existing chat | Medium | High | Feature flag, canary rollout, extensive test vectors |
| TURN deploy fails | Low | High | Test on staging, fallback to mesh, monitor ICE stats |
| iOS rejection | Medium | High | Pre-submission checklist, TestFlight external beta |
| Multi-device sync conflicts | Medium | Medium | CRDT/operational transform, server-authoritative ordering |
| Group call scale issues | Medium | Medium | Load test SFU, autoscaling, participant caps |

---

## Resource Requirements

| Role | Phase 0 | Phase 1 | Phase 2 | Phase 3 | Phase 4 | Phase 5 |
|------|---------|---------|---------|---------|---------|---------|
| Flutter Engineer | 1 | 2 | 2 | 2 | 2 | 1 |
| Backend/Infra | 0.5 | 1 | 1 | 0.5 | 0.5 | 0.5 |
| iOS Engineer | 0 | 0 | 0 | 0 | 1 | 0.5 |
| Security Review | 0 | 1 (audit) | 0 | 1 (audit) | 0 | 0 |
| QA/Testing | 0.5 | 1 | 1 | 1 | 1 | 0.5 |

---

## Success Metrics (6-Month Horizon)

| Metric | Baseline | 3-Month Target | 6-Month Target |
|--------|----------|----------------|----------------|
| Analyze errors | 0 | 0 | 0 |
| Test pass rate | 99% | 100% | 100% |
| Call connection rate | ~60% | >90% | >98% |
| E2EE coverage | 0% | 100% (text) | 100% (all types) |
| Multi-device users | 0% | 10% | 30% |
| iOS users | 0% | 0% (beta) | 40% |
| Crash-free sessions | Unknown | >99% | >99.5% |
| Push delivery (bg) | Unknown | >95% | >98% |
| App Store rating | N/A | 4.0+ | 4.3+ |

---

## Decision Log

| Date | Decision | Rationale |
|------|----------|-----------|
| 2026-12-14 | Revert 3176ccb refactor | 1,143 analyze errors; parent commit clean |
| 2026-12-14 | Fix-forward vs re-org | Fix imports incrementally after security foundation |
| 2026-12-14 | E2EE before features | Security credibility prerequisite for growth |
| 2026-12-14 | TURN before group calls | Group calls unreliable without relay |
| 2026-12-14 | iOS after multi-device | Shared E2EE foundation reduces duplicate work |

---

*This plan is living — update as phases complete and risks evolve.*