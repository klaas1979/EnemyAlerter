# LLP 0001: Info-alert UI conflict

**Type:** Issue
**Status:** Draft
**Systems:** Enemy Alerter, Jupiter Hell UI callbacks
**Author:** Klaas Reineke
**Date:** 2026-12-25
**Related:** LLP 0000, LLP 0002

## Summary

A player report on the Enemy Alerter Workshop page describes the game becoming unresponsive when the automatic “enemies visible” info window appears on the same turn as another menu, especially a terminal or level-up UI. The report distinguishes this from the modal rushing alert and says the game must be force-quit. Turning off the enemy-info feature avoids the report but is an annoying per-run workaround.

The maintainer now reports that the freeze still occurs after the source-level mitigation described below. The exact triggering sequence and build for this latest occurrence have not yet been recorded, and the agent has not independently reproduced it in-game. Keep those evidence levels distinct.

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
- **[observed]** Fix candidate: `INFO_ALERT:install_ui_guard()` (`EnemyAlerter/info_alert.lua`, called from `EnemyAlerter/main.lua`) wraps Lua's `ui.terminal` and `ui.confirm` so every terminal or confirmation UI opening first clears and suppresses the info alert and then calls the native binding unchanged. This covers every Lua callback path (terminal entities, stations, configuration, `on_move`/`on_enter`/`on_enter_level` handlers) without enumerating call sites. Model scenarios 4–6 in `tests/test_ui_layer_model.lua` show the guard prevents the deadlock, keeps the terminal layer responsive and clears the alert before a confirm dialog; the guard is idempotent and passes arguments through unchanged. The earlier one-shot suppression call sites (use/activate pre-command check, terminal/station callback bodies, configuration-terminal helper) were removed as redundant; only the shared `suppress_next_show` flag/reset and the separate `will_level_up()` guard remain. In-game verification is still pending.
- **[confirmed] (Klaas Reineke, 2026-12-25)** The freeze still occurs after that attempt; the mitigation did not fix the issue reliably or does not cover every trigger. The current report does not specify which case remains affected.
- **[inferred]** The suppression flag may be set or consumed at the wrong point in some callback sequences; the layer model now identifies concrete uncovered UI entry points as well. Confirm in-game with a trace before choosing a different lifecycle strategy.

## Desired outcome

- Keep enemy threat information available by default; requiring players to disable it every run is not an acceptable final workaround.
- Do not issue an Enemy Alerter info-window operation while a terminal, level-up, or other conflicting game UI is being opened or shown.
- Retain the separate rushing alert and the independently configurable hazard warnings.
- A reproduced terminal and level-up case must leave the game responsive and accept input. Verify the info feature remains enabled across the test.

## Investigation plan

1. Capture a reliable failing sequence for the still-present bug: exact game build, mod set, settings, preceding action, menu type, and whether the freeze is deterministic. Keep the enemy-info setting enabled.
2. Add a temporary, low-risk callback/UI trace around `on_pre_command`, `on_action`, station/terminal callbacks, level-up, `INFO_ALERT:show/clear`, and every mod-owned `ui:alert` call. Use the trace to establish order for each failing path.
3. Inventory all conflicting UI entry points and decide whether the safe mechanism is deferred display, cancellation until a known-safe callback, or another API-supported approach. Do not treat one-shot suppression as proven merely because its isolated unit test passes.
4. Add regression coverage for terminal, station, first-level configuration, use/activate, level-up, and competing-alert cases; then verify the default-on feature remains responsive in Jupiter Hell.
5. Verify the local mod staging/copy process without overwriting the separate mod directory already present in the game installation.

## Open questions

- Does `on_action` run after a terminal or level-up menu has begun opening on this game build?
- Which other UI paths can conflict with `ui:alert`?
- Can the mod safely detect or defer until the game UI is idle, or should the info presentation use a non-window mechanism?
- If Steam updates past build `24355450`, does the UI regression still reproduce?

## Current status

**Open; user reports the bug persists after the attempted mitigation.** The source contains a suppression attempt, and a reconstructed layer model now reproduces the deadlock for uncovered terminal-open paths (see Evidence). A `ui:terminal` guard fix candidate is implemented and covered by the standalone model tests, but it has not yet been verified in-game. Do not mark fixed until a game trigger is reproduced in-game, the guard passes the in-game regression cases, and the default-on info feature remains usable.
