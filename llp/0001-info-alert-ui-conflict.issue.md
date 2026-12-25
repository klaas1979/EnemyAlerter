# LLP 0001: Info-alert UI conflict

**Type:** Issue
**Status:** Resolved
**Systems:** Enemy Alerter, Jupiter Hell UI callbacks
**Author:** Klaas Reineke
**Date:** 2026-12-25
**Related:** LLP 0000, LLP 0002

## Summary

A player report on the Enemy Alerter Workshop page describes the game becoming unresponsive when the automatic “enemies visible” info window appears on the same turn as another menu, especially a terminal or level-up UI. The report distinguishes this from the modal rushing alert and says the game must be force-quit. Turning off the enemy-info feature avoids the report but is an annoying per-run workaround.

The maintainer considers the freeze fixed: it has not recurred since the `ui:terminal`/`ui:confirm` guard was added. If it happens again, the maintainer will reopen this issue. This records the maintainer's experience, not a controlled or independent test.

## Evidence

- **[observed]** The maintainer supplied the Workshop report on 2026-12-25. It specifically attributes the freeze to the non-modal visible-enemy info window colliding with a terminal or level-up menu, not to the rushing warning.
- **[observed]** `EnemyAlerter/main.lua` invokes `INFO_ALERT:show()` from the player's `on_action` callback. `EnemyAlerter/info_alert.lua` creates a `ui:alert` with `modal = false`.
- **[observed]** Before the mitigation, `EnemyAlerter/main.lua` only cleared the info alert for selected `COMMAND_USE` / `COMMAND_ACTIVATE` commands and in station/terminal callbacks; it did not track a general “another UI is opening” state.
- **[observed]** The Enemy Alerter's current `on_action` path suppresses its info alert when `ANALYZER:will_level_up()` predicts a level-up. The supplied report indicates the current protection is not sufficient in all cases.
- **[observed]** The locally installed game's `data/lua/jh/data/env/terminal.lua` invokes `on_terminal_activate` before `ui:activate_terminal`. The installed `jh_mac` binary logs `Jupiter Hell 1.9d`; the Steam manifest for App 811320 reports public build ID `24355450`, last updated 2026-09-29 (earlier notes called the build `1.9c` from Steam metadata, not the binary's own banner).
- **[observed]** A source-level attempt now clears the visible info alert and suppresses its next `on_action` display after selected use/activate commands, terminal/station callbacks, or the first-level configuration terminal path. A Lua test checks the suppression helper in isolation; it does not exercise the game's callback order.
- **[observed]** Static inspection of the installed symbol-bearing `jh_mac` (1.9d) binary shows the native UI layer behaviour: `ui:alert` pushes an `alert_view` layer onto the interface's ordered layer vector; `ui:alert_clear(id)` removes matching layers; `interface_base::update()` drops finished layers and then calls `update(dt)` on all remaining layers; `handle_io_event()` offers each IO event from the top layer downwards to `handle_event()`, whose base implementation returns `is_modal()`.
- **[observed]** A non-modal `alert_view` never sets its finished flag (only modal alerts finish on a dismiss key). `term_interface::update()` returns early unless the terminal layer is the top layer, while `term_interface::is_modal()` is true while in-game with a non-empty terminal option list. A non-modal alert placed above an active terminal therefore leaves the terminal unable to update yet still consuming every IO event; no game command (and thus no `on_pre_command`/`on_action`) runs, so mod Lua never reaches `ui:alert_clear()`.
- **[observed]** Installed game Lua calls `ui:terminal()` from handlers that neither come from `COMMAND_USE`/`COMMAND_ACTIVATE` nor emit `on_terminal_activate`/`on_station_activate`: `halls_cathedral.lua` level blueprint `on_move` (frozen-heart wish), `elevator.lua` `elevator_01_royal.on_enter` (used by the `trial_royal` world) and `challenges.lua` `runtime_hubris.on_enter_level`. These bypass the current one-shot suppression.
- **[observed]** `tests/test_ui_layer_model.lua` models the layer behaviour above and drives the repository's `EnemyAlerter/info_alert.lua`: it reaches the deadlock state for an uncovered terminal open on a move followed by `on_action` with visible enemies, while the covered terminal path and an ordinary safe action stay responsive. This is a standalone Lua model, not an in-game test.
- **[observed]** `INFO_ALERT:install_ui_guard()` (`EnemyAlerter/info_alert.lua`, called from `EnemyAlerter/main.lua`) wraps Lua's `ui.terminal` and `ui.confirm` so every terminal or confirmation UI opening first clears and suppresses the info alert and then calls the native binding unchanged. This covers Lua callback paths including terminal entities, stations, configuration, `on_move`, `on_enter`, and `on_enter_level` handlers. Model scenarios 4–6 in `tests/test_ui_layer_model.lua` exercise clearing, suppression, argument pass-through, and modeled responsiveness. The earlier one-shot suppression call sites were removed as redundant.
- **[confirmed] (Klaas Reineke, 2026-12-25)** The earlier one-shot suppression attempt did not reliably resolve the freeze. Since the shared `ui.terminal`/`ui.confirm` guard was added, the freeze has not recurred in the maintainer's use and is considered fixed. If it recurs, the maintainer will reopen this issue. This is not a controlled test result.

## Desired outcome

- Keep enemy threat information available by default; requiring players to disable it every run is not an acceptable final workaround.
- Do not issue an Enemy Alerter info-window operation while a terminal, level-up, or other conflicting game UI is being opened or shown.
- Retain the separate rushing alert and the independently configurable hazard warnings.
- Internal model scenarios must cover terminal and confirmation opens, guard idempotence, argument pass-through, suppression, and ordinary info-alert availability.

## If the freeze recurs

1. Reopen this issue and record the exact action/menu sequence, game build, active mod list, and Enemy Alerter settings; keep enemy information enabled.
2. Add internal model scenarios for the newly observed path and callback order before changing the guard.
3. Preserve the local Steam installation's `enemy_data.lua` when syncing any diagnostic build.

## Reopen trigger

Reopen this issue if the freeze occurs again. Capture the sequence and add an internal regression model for that path; no separate game-runtime test suite is planned.

## Current status

**Resolved per maintainer report.** The freeze has not recurred since the shared UI guard was added, so it is considered fixed. The guard is covered by repository-internal model scenarios; these are not game-runtime tests. If the freeze returns, reopen this issue and record the failing sequence.
