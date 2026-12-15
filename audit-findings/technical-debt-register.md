# Bro App — Technical Debt Register

**Date:** 2026-12-14
**Baseline:** Commit 7de3b08 (post-revert)

---

## Active Debt Items

| ID | Component | Description | Severity | Effort | Owner | Target |
|----|-----------|-------------|----------|--------|-------|--------|
| TD-001 | `status_viewer.dart` | `StatusPalette` undefined — blocks tests | 🔴 Critical | 30 min | — | Phase 0 |
| TD-002 | Supabase migration | `20261222000000_forward_messages.sql` not deployed | 🔴 Critical | 1 hr | — | Phase 0 |
| TD-003 | E2EE incomplete | Double Ratchet not implemented for any message type | 🔴 Critical | 4 weeks | — | Phase 1 |
| TD-004 | TURN not provisioned | Calls fail on symmetric NAT / corporate networks | 🔴 Critical | 3 days | — | Phase 1 |
| TD-005 | Group calls missing | 1:1 only; circles need group calls | 🟠 High | 4 weeks | — | Phase 2 |
| TD-006 | iOS not supported | Android + Web only; 50%+ market excluded | 🟠 High | 8 weeks | — | Phase 4 |
| TD-007 | Multi-device sync incomplete | Linked devices UI exists but message sync broken | 🟠 High | 4 weeks | — | Phase 3 |
| TD-008 | Web push VAPID disabled | `FIREBASE_WEB_VAPID_KEY` unset | 🟡 Medium | 1 day | — | Phase 1 |
| TD-009 | Desktop workspace duplicate sidebar | `NavSidebar` renders twice in wide layout | 🟡 Medium | 2 days | — | Phase 5 |
| TD-010 | Circle completeness | Avatars, search, role labels, unread counts partial | 🟡 Medium | 1 week | — | Phase 5 |
| TD-011 | In-chat search untested | Local search works but no widget tests | 🟡 Medium | 2 days | — | Phase 5 |
| TD-012 | Peer photos in chat bubbles | "Shipped" per docs but unverified | 🟡 Medium | 1 day | — | Phase 5 |
| TD-013 | Flutter markdown discontinued | Package replaced by `flutter_markdown_plus` | 🟡 Medium | 2 days | — | Phase 6 |
| TD-014 | 63 deps have newer versions | Gradual upgrade needed | 🟢 Low | Ongoing | — | Phase 6 |
| TD-015 | Services flat structure | 47 files in `lib/services/` — consider domain grouping | 🟢 Low | 1 week | — | Phase 6 |
| TD-016 | Import depth inconsistency | Some `../` vs `../../` after revert | 🟢 Low | 1 day | — | Phase 0 |
| TD-017 | Unused imports in main.dart | 3 unused imports, 4 unused elements | 🟢 Low | 30 min | — | Phase 0 |
| TD-018 | Deprecated Radio API | `groupValue`/`onChanged` in appearance settings | 🟢 Low | 1 day | — | Phase 6 |
| TD-019 | BuildContext async gaps | `status_composer.dart:114` | 🟢 Low | 30 min | — | Phase 6 |
| TD-020 | Missing key params | `ui/states.dart` constructors | 🟢 Low | 30 min | — | Phase 6 |

---

## Resolved Debt (This Audit)

| ID | Component | Description | Resolution |
|----|-----------|-------------|------------|
| RD-001 | Refactor commit 3176ccb | 1,143 analyze errors from bad import rewrites | Reverted via `git revert 3176ccb` |
| RD-002 | NavSidebar null safety | `GoRouter.maybeOf` chain could return null | Added `?.` to `routerDelegate?.currentConfiguration?.uri?.path` |

---

## Debt by Category

### Security (Must Fix)
- TD-003: E2EE incomplete
- TD-004: TURN not provisioned
- TD-008: Web push VAPID disabled

### Reliability (Must Fix)
- TD-002: Migration not deployed
- TD-005: Group calls missing
- TD-007: Multi-device sync incomplete

### Platform (Strategic)
- TD-006: iOS not supported

### UX Polish (Should Fix)
- TD-009: Desktop duplicate sidebar
- TD-010: Circle completeness
- TD-011: In-chat search untested
- TD-012: Peer photos unverified

### Maintenance (Nice to Fix)
- TD-013: Discontinued package
- TD-014: Dependency updates
- TD-015: Services structure
- TD-016: Import inconsistency
- TD-017: Unused code
- TD-018: Deprecated API
- TD-019: BuildContext gaps
- TD-020: Missing keys

---

## Debt Velocity Target

| Sprint | Target Debt Reduction | Focus |
|--------|----------------------|-------|
| Sprint 1 | TD-001, TD-002, TD-016, TD-017 | Phase 0 immediate |
| Sprint 2-5 | TD-003, TD-004, TD-008 | Phase 1 security |
| Sprint 6-9 | TD-005 | Phase 2 calls |
| Sprint 10-13 | TD-007 | Phase 3 multi-device |
| Sprint 14-21 | TD-006 | Phase 4 iOS |
| Sprint 22+ | TD-009 through TD-020 | Phase 5-6 polish |

---

## Debt Prevention Rules (Going Forward)

1. **No commit without `flutter analyze` clean** — CI gate
2. **No commit without `flutter test` pass** — CI gate
3. **No DB schema change without migration deploy plan** — Issue template
4. **No feature flag without removal date** — Max 3 months
5. **No new dependency without security review** — `flutter pub outdated` monthly
6. **No UI change without responsive test** — 360/768/1024/1440px
7. **No animation without reduced-motion respect** — Design system token

---

*Register updated per audit. Review weekly in sprint planning.*