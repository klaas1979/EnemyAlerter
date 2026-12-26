# LLP 0000: Enemy Alerter

**Type:** Explainer
**Status:** Active
**Systems:** Enemy Alerter, Jupiter Hell mod
**Role:** Root
**Author:** Klaas Reineke
**Date:** 2026-12-25

## Summary

Enemy Alerter is a Jupiter Hell mod that analyzes visible enemies, presents player-facing threat information, and can interrupt or confirm selected actions. Its source is under `EnemyAlerter/`; local install and Workshop publishing helpers are under `build/`, with upload metadata and a preview image under `steam-workshop/`.

This is the project entry point. It records confirmed constraints and maps the main code areas; it does not claim that the current calculations or game compatibility have been runtime-verified.

## Confirmed constraints

- **[confirmed] (Klaas Reineke, 2026-12-25)** The JoviSec PDA map and action-log integration, sharing a single player trait slot, is a project requirement and must not be removed as a simplification. The repository README and Workshop description identify this integration.
- **[confirmed] (Klaas Reineke, 2026-12-25)** The enemy-information calculation should aim for correctness. Treat accuracy as an objective to validate, not as a claim that the current implementation is exact; the existing Workshop description disclaims guaranteed correctness and the source lists calculation gaps.
- **[confirmed] (Klaas Reineke, 2026-12-26)** Enemy information is an advisory estimate derived from known enemy data, not a complete cheat or a promise of exact knowledge. In particular, the plugin must not pretend to know hidden enemy-action order; unresolved order and model assumptions remain explicit.
- **[confirmed] (Klaas Reineke, 2026-12-25)** The rushing warning and the warnings for movement into flames and toxic clouds remain independently configurable. The current implementation has separate configuration values for these behaviors.
- **[confirmed] (Klaas Reineke, 2026-12-25)** Do not leave an Enemy Alerter alert open while opening or activating other relevant game UI (including terminal, station, or item-use UI). The `ui.terminal`/`ui.confirm` guard is considered to have fixed the reported freeze because it has not recurred; if it returns, the maintainer will reopen the issue. This is maintainer-reported experience, not a test result.
- **[confirmed] (Klaas Reineke, 2026-12-25)** The intended compatibility target is the current Jupiter Hell version. This is a moving target; distinguish the target version from actual evidence and do not claim game-runtime behavior was tested based only on repository tests.
- **[confirmed] (Klaas Reineke, 2026-12-26)** Workshop update 0.19 has been published. Keep the tracked changelog, VDF, and `meta.lua` synchronized with the published version.

## Code map

- `EnemyAlerter/main.lua` — loads modules, attaches player callbacks, handles pre-command checks, and clears alerts around selected UI callbacks.
- `EnemyAlerter/analyzer.lua`, `EnemyAlerter/enemy.lua`, and `EnemyAlerter/status.lua` — gather visible enemy data, calculate/display threat estimates, and estimate active/new status effects. Accuracy gaps and assumptions belong with this analysis path.
- `EnemyAlerter/info_alert.lua` — presents enemy information to the player.
- `EnemyAlerter/stop_alert.lua` — detects rushing and movement hazards, then interrupts or requests confirmation.
- `EnemyAlerter/config.lua` — settings, configuration terminal, and map-download state.
- `EnemyAlerter/levelmap.lua` and `EnemyAlerter/runlog.lua` — map and action-log support integrated with the PDA.
- `EnemyAlerter/logger.lua` and `EnemyAlerter/meta.lua` — logging and mod metadata.
- [Main feature contracts](0000.000-main-feature-contracts.spec.md) — cross-feature behavior and non-regression checks for AI-assisted changes.
- [Threat model specification](0002.000-threat-model.spec.md) — model boundary and validation contract for the enemy threat estimate.
- `build/` and `steam-workshop/` — local installation and Workshop release workflow, governed by [Workshop release spec](0000.001-workshop-release.spec.md). Release uploads require explicit opt-in; never commit credentials.

## Compatibility and validation

The project uses repository-internal tests only and does not plan a game-runtime test suite. The locally installed game build recorded below is a dated static-investigation baseline, not a verified compatibility target; internal tests do not establish game-runtime correctness.

- **[observed]** The locally installed Steam manifest for App 811320 reports public build ID `24355450`, last updated 2026-09-29; Steam's current public branch metadata also reports build `24355450`. The installed `jh_mac` binary logs version `1.9d` (earlier notes derived `1.9c` from a patch announcement rather than from the binary). Readable Lua game data is present in the local installation. This is the available investigation baseline.

The enemy information is intended to become accurate. The internal Lua/model tests and static analysis do not establish game-runtime correctness; preserve that distinction and the Workshop copy's no-guarantee language. `./ref-check` validates LLP metadata, overlays, and document references, not Lua or game behavior.

## User documentation

- [Project README](../README.md) — repository contents and local development cautions.
- [Jupiter Hell Workshop item](https://steamcommunity.com/sharedfiles/filedetails/?id=3354490087) — user-facing description and current published feature summary.
- [JoviSec PDA source project](https://github.com/cpiod/JH-JoviSec-PDA) — integrated map/action-log project.
- [Info-alert UI conflict investigation](0001-info-alert-ui-conflict.issue.md) — user-reported freeze when enemy-info UI and another menu coincide.
- [Threat calculation source review](0002-threat-calculation-source-review.research.md) — comparison of the current mod model with locally installed JH Lua data.
- [Main feature contracts](0000.000-main-feature-contracts.spec.md) — behavior that must not regress while implementing those investigations.
- [Threat model specification](0002.000-threat-model.spec.md) — detailed inputs, assumptions, scope, and test expectations for calculation work.
- [Threat display specification](0000.002-threat-display.spec.md) — implemented damage-probability/status alert modes, aggregation, compact/detailed rendering, and display decisions.

## Code reference map

Current code annotations link the main implementation paths to their feature contracts. Keep references specific and update them when the relevant code or contract changes.

- `EnemyAlerter/main.lua`, `info_alert.lua`, and UI-opening paths in `config.lua` → LLP 0000.000 [alert lifecycle](0000.000-main-feature-contracts.spec.md#callback-and-alert-lifecycle); LLP 0001 records the maintainer's fixed status and the reopen-if-recurrent policy.
- `EnemyAlerter/stop_alert.lua` and `config.lua` → LLP 0000.000 [action warnings](0000.000-main-feature-contracts.spec.md#action-warnings).
- `EnemyAlerter/levelmap.lua` and `runlog.lua` → LLP 0000.000 [JoviSec PDA integration](0000.000-main-feature-contracts.spec.md#jovisec-pda-integration).
- `EnemyAlerter/enemy.lua`, `analyzer.lua`, and the analyzer/attack-fixture tests → LLP 0002.000 [threat model](0002.000-threat-model.spec.md).
- `EnemyAlerter/info_alert.lua` damage/status rendering and display tests → LLP 0000.002 [current display contract](0000.002-threat-display.spec.md#current-display-contract); LLP 0000.000 retains the cross-feature alert lifecycle contract.

## Open questions

- Which additional repository-internal fixtures or reference vectors would most improve confidence in the enemy hit/damage estimates?
- Are the local installation and Workshop publishing scripts intended to become portable, or should they remain maintainer-local helpers?

## Adoption status

The root explainer, main feature contracts, and Workshop release workflow are Active and linked from `foundation/`. Threat calculation research, the detailed threat-model specification, and the threat display specification remain Drafts in `current/` while assumptions and display designs continue to evolve. `current/` excludes resolved issues; LLP 0001 remains in the permanent corpus and is linked above so it can be reopened if the freeze recurs.
