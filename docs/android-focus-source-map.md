# Android Focus source map

This map records the existing Pomodoist focus boundaries and the independent
Android integration plan. It was prepared before the Android foreground-timer
implementation.

## Existing Pomodoist sources

| Area | Source | Role |
| --- | --- | --- |
| Task and subtask model | `apps/flutter/lib/domain/models/tasks/task_models.dart` (`TaskItem`) | Stores task title, description, project, `parentId`, scheduling, priority, focus estimate, `completedFocusIntervals`, and `totalFocusSeconds`. |
| Task persistence | `apps/flutter/lib/data/services/local/database/` and task repositories | Owns the local task tables and task mutation transactions. `parentId` forms the subtask tree. |
| Focus model | `apps/flutter/lib/domain/models/focus/focus_models.dart` | Defines `FocusRunItem`, `FocusIntervalItem`, `FocusPresetItem`, start input, and stop reasons. |
| Focus state | `apps/flutter/lib/ui/focus/view_models/focus_view_model.dart` and `apps/flutter/lib/config/focus_dependencies.dart` | Watches the active run, active interval, presets, interval history, and authoritative remaining-time provider. UI actions delegate to `FocusRepository`. |
| Focus persistence and accounting | `apps/flutter/lib/data/repositories/focus/focus_repository_impl.dart` and `apps/flutter/lib/data/services/local/focus_local_service.dart` | Creates runs and intervals, persists pause/resume timestamps, completes or stops intervals, and updates task focus totals. The persisted timestamps are the recovery source. |
| Existing completion notification | `apps/flutter/lib/data/services/notifications/notification_scheduler.dart` and `apps/flutter/lib/config/shared_focus_effects.dart` | Schedules an interval-end notification. This is separate from the new ongoing foreground notification. |
| Android host | `apps/flutter/android/app/src/main/kotlin/com/finchforge/pomodoist/MainActivity.kt` | Existing Flutter activity and MethodChannel host for app icon, voice settings, and future focus bridge registration. |
| Android manifest | `apps/flutter/android/app/src/main/AndroidManifest.xml` plus flavor manifests | Declares the Flutter activity and scheduled-notification receivers. It currently has notification, alarm, boot, and microphone permissions, but no focus foreground service. |
| Windows companion | `apps/flutter/lib/config/pomo_dependencies.dart`, `apps/flutter/lib/ui/pomo/view_models/pomo_controller.dart`, and `apps/flutter/lib/ui/pomo/view_models/pomo_window_host.dart` | `PomoRuntime` observes the shared Focus state and sends it to the desktop Pomo companion. |
| Windows native boundary | `apps/flutter/windows/runner/pomo_window_bridge.h` | Owns the native companion window bounds, movement, and input-region channel. It does not own timer state. |

## Android behavior reference

The read-only reference copy is `F:/solar-todo/refrence/lumen-focus`.

| Reference source | Behavior to reproduce independently |
| --- | --- |
| `android/app/src/main/AndroidManifest.xml` | Foreground-service declaration, notification permission, overlay permission, and service lifecycle flags. |
| `packages/lumen_timer_guard/android/src/main/java/app/lumenfocus/timer_guard/LumenTimerGuardPlugin.java` | Narrow Flutter/native channel boundary and display-control callbacks. |
| `packages/lumen_timer_guard/android/src/main/java/app/lumenfocus/timer_guard/TimerDisplayController.java` | Activity lifecycle awareness, overlay permission flow, hiding the overlay on locked or inactive screens, and returning to the focus route. |
| `packages/lumen_timer_guard/lib/lumen_timer_guard.dart` | Flutter-side platform boundary pattern and serialized native operations. |
| `README.md` and `LICENSE` | Documents the behavior reference and GPL-3.0 license. |

Lumen is GPL-3.0. Pomodoist is AGPL-3.0-only. No Lumen source is copied into
Pomodoist. The implementation below uses the documented behavior and a fresh
Pomodoist-specific contract. Any future reuse of Lumen source would require a
separate license and attribution decision.

## Smallest bridge and migration plan

1. Add a Flutter-only `AndroidFocusTimerBridge` behind a single MethodChannel.
   It sends `start`, `pause`, `resume`, `stop`, and `sync` commands and listens
   for native `pause`, `resume`, `stop`, and `open` actions.
2. Serialize the active session as `runId`, `taskId`, `taskTitle`, `phase`,
   `targetEndAt`, `paused`, `remainingSeconds`, `plannedSeconds`, `cycle`,
   `style`, and `overlayEnabled`. Android renders this snapshot and does not
   create a second timer model.
3. Add a native foreground service that persists the latest snapshot in app
   preferences, renders an ongoing notification, and recovers from activity or
   process recreation by reading the persisted target timestamp.
4. Let the existing Flutter Focus repository remain authoritative for task
   association, interval accounting, pause/resume semantics, and completion.
   Native notification actions return through the bridge and invoke those same
   repository operations in Flutter when an engine is attached.
5. The Android overlay is implemented in
   `apps/flutter/android/app/src/main/kotlin/com/finchforge/pomodoist/FocusOverlay.kt`.
   It keeps the foreground service and Flutter repository authoritative while
   rendering a compact capsule or radial overlay, a 34dp edge dock, edge snap,
   tap-to-expand, and the existing pause, resume, and stop actions.

The overlay maps the existing Flutter Focus timer preference `bar` to the
capsule presentation and `circle` to the radial presentation. It adds no
second timer model and does not change the Windows companion or Flutter Focus
screen visuals.
