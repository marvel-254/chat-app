# BRO Bug Hunt — UI / Calls / Music / Discover / Lifecycle

Read-only investigation. Each finding verified against actual source.

---

## 1. AiChatController::sendTurn — notifyListeners() after dispose (HIGH)

- **File:** `lib/screens/chat/ai_chat_controller.dart`, `sendTurn()` (lines 66–104), `finally` block lines 100–104.
- **What:** `AiChatScreen.dispose()` (ai_chat_screen.dart:62–68) calls `_controller.dispose()` unconditionally. If a `sendTurn()` HTTP round-trip is in flight when the user navigates away (Bestie is a tab in `ResponsiveAppShell`), the `finally { notifyListeners(); }` fires on a disposed `ChangeNotifier`.
- **Why it's a bug:** `ChangeNotifier.dispose()` sets `_debugDisposed = true`; the subsequent `notifyListeners()` hits `assert(ChangeNotifier.debugAssertNotDisposed(this))` — a debug crash, and in release builds a no-op/silent failure. Same latent pattern in `loadSavedConversations`, `openSavedConversation`, `deleteSavedConversation`. The controller has no cancel/generation guard and `AiChatScreen` doesn't defer disposal.
- **Severity:** High — deterministic crash whenever a message is sent and the user leaves the AI tab before the (edge-function) reply returns.

## 2. CallScreen::dispose — untracked `_feedback.dispose()` Timer (MEDIUM)

- **File:** `lib/screens/call_screen.dart`, `dispose()` lines 1464–1468: `Timer(const Duration(milliseconds: 1200), () { unawaited(_feedback.dispose()); });`
- **What:** The 1.2 s timer that finally releases the `CallFeedback` audio player is never stored in a field or cancelled.
- **Why it's a bug:** The audio cue player (`_feedback`) is only disposed 1.2 s after the widget unmounts — well after `dispose()` returns. In a rapid session the timer can fire after the `AudioPlayer` was disposed elsewhere, and multiple dispose cycles (rebuilds/re-entry) stack timers. No guard against double-dispose of the audioplayers instance.
- **Severity:** Medium — dangling async work / possible audioplayers double-dispose after route pops.

## 3. main.dart::_pollIncoming — dialog shown despite app lock mid-flight (MEDIUM)

- **File:** `lib/main.dart`, `_pollIncoming()`. Initial guards lines 190–202; peer fetch + `Calls.get` complete over a network round-trip (lines 205–225); the "re-check" at lines 232–240 tests `_appLocked` only after that await.
- **What:** An incoming `DialogRoute` is pushed only after several awaited calls. If the user backgrounds the app (or app-lock auto-locks) during the fetch, `_foreground`/`_appLocked` aren't re-verified at the instant of `navigator.push(dialog)` at line ~287 — the `LockGate` full-screen layer in `build()` (lines 762–773) renders on top, so the dialog is invisible yet pushes a non-dismissible blocking route (`barrierDismissible: false`, `PopScope(canPop: false)`) over the lock screen.
- **Why it's a bug:** A lock screen with a hidden, un-dismissible incoming-call dialog underneath; user can't unlock-visible state cleanly. The ringtimer keeps calling `_feedback.play` while `_appLocked` may flip.
- **Severity:** Medium — lock-screen deadlock-ish UI state; low crash likelihood.

## 4. MusicPlayerController::_start — no concurrency guard, double-play window (MEDIUM)

- **File:** `lib/services/music_player_controller.dart`, `_start()` lines 89–110 (and `_resume()` lines 112–130).
- **What:** `play()` can be invoked concurrently (tapping a track row + auto `onPlayerComplete -> next()`, or a mid-`_start` `play()` for a different track). `_start` awaits `_streamProxy.getStreamUrl(...)` (network) then `_player.play(...)` without any in-flight token. Two rapid `play()` calls interleave: the later call's `player.play` can clobber the earlier one, or both `AudioPlayer.play` callbacks race; `current.value` is overwritten while the earlier `_start` still awaits its stream URL, so a stale URL can start playing after the newer track.
- **Why it's a bug:** Wrong track plays behind the state the UI thinks is current, or playback briefly double-triggers (state.ValueNotifiers overwritten mid-flight).
- **Severity:** Medium — audible wrong-track / flicker in the queue use case.

## 5. CallScreen::_finish — peer connection close path can be invoked twice (LOW/MEDIUM)

- **File:** `lib/screens/call_screen.dart`, `_finish()` lines ~1020–1100.
- **What:** `_finish()` closes `_peerConnection` and streams via `_release(await pc.close(); await pc.dispose())`. `dispose()` (line 1463) calls `_finish(action:'end', navigate:false)` even when `_finish` already ran from a network error / remote hangup. The early-guard `_finished` covers `_finish` itself, but `_finish` sets `_machine.transition(...)` synchronously — the guard is a race window: an `onConnectionState` callback (still mounted during teardown) can enter `_finish` concurrently before `_state` flips.
- **Why it's a bug:** `pc.dispose()` double-invoke inside `_release` swallows the error but the stream cleanup `_releaseStream(local)` runs twice — a `MediaStream.dispose()` on an already-disposed object in release mode is silently ignored; on web this leaks/drops tracks.
- **Severity:** Low–Medium — mostly swallowed by `_release`, intermittent web track leaks.

## 6. CallScreen `_cameraOperation`/`_replaceCamera` — stream leaked when `_finished` flips mid-switch (LOW)

- **File:** `lib/screens/call_screen.dart`, `_replaceCamera()` lines ~770–830, `finally { if (!installed) await _releaseStream(stream); }`.
- **What:** `stream = await getUserMedia(...)` runs after `if (_finished) return;` at the top, so the media stream can be acquired *after* hangup. In the `finally`, `_releaseStream(stream)` is skipped when `!installed` is false only along the happy path; if `_finished` became true *inside* the try after the `if (_finished) return;` at line ~780, the `stream` is neither `_cameraStream` nor installed and is dropped without `stop()`.
- **Why it's a bug:** Camera/mic stays hot (LED on / track leak) after the call UI has gone away.
- **Severity:** Low — privacy-adjacent resource leak on the native camera path.

## 7. bro_discover_screen — lifecycle pause resumes a player whose video changed (LOW)

- **File:** `lib/screens/bro_discover_screen.dart`, `didChangeAppLifecycleState` lines 52–65 and `_syncPlayer` lines 99–123.
- **What:** `_resumeOnForeground = true; player.pauseVideo()` on background; on resume `player.playVideo()`. But `_selectTopic`/`_onPageChanged` advance the page and call `player.loadVideoById` while backgrounded; the flag then blindly calls `playVideo()` on the *new* video, and unmuting state isn't re-applied after `loadVideoById` (mute was applied pre-load but `loadVideoById` resets it in some YouTube embedding states).
- **Why it's a bug:** After tab-switch, the resumed video can auto-play with a stale mute setting / not respect the current selection.
- **Severity:** Low — media-position/audio UX glitch.

## 8. Main.dart `_periodicUpdateCheck` — infinite loop across app restart (LOW)

- **File:** `lib/main.dart`, `_periodicUpdateCheck()` lines ~420–440 and `_startBackgroundUpdateChecks` line 431.
- **What:** The `while (mounted)` loop `await Future.delayed(AppUpdate.checkInterval)` — a 6-hour interval — keeps the timer alive across route changes. It is never cancelled in `dispose()`; `dispose()` cancels `_incomingTimer`, `_ringTimer`, but not this loop's `Future.delayed`.
- **Why it's a bug:** Whether `mounted` flips on the root `BroApp` is the only terminator; in practice the loop lives for the app's lifetime and only dies on unmount — OK. Real issue: `dispose()` doesn't null-check, and if `_BroAppState` is disposed (Sentry restart path `_restartApp` calls `runApp(BroApp())`), the old loop's `while(mounted)` keeps awaiting in a detached zone and calls `AppUpdate.backgroundCheck`/`promptIfNeeded` every 6h with a stale context.
- **Severity:** Low — only hit on the (rare) full-app restart; stale dialog prompts.

---

## Most impactful bug

**#1 — `AiChatController.sendTurn()` calls `notifyListeners()` after `dispose()`** (`lib/screens/chat/ai_chat_controller.dart` `finally` block, lines 100–104).

It is a guaranteed debug assert-crash (and silent state loss in release) every time a user taps "Bestie" send and then leaves the AI tab (switching bottom-nav tab pops the screen via `ResponsiveAppShell`) before the edge function responds. The controller (and `openSavedConversation`/`loadSavedConversations`, same pattern) needs a `_disposed` guard or the screen must stop disposing the still-active controller while a request is in flight.
