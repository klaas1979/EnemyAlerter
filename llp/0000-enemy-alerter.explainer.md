# LLP 0000: Enemy Alerter

**Type:** Explainer
**Status:** Draft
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
- **[confirmed] (Klaas Reineke, 2026-12-25)** The rushing warning and the warnings for movement into flames and toxic clouds remain independently configurable. The current implementation has separate configuration values for these behaviors.
- **[confirmed] (Klaas Reineke, 2026-12-25)** Do not leave an Enemy Alerter alert open while opening or activating other relevant game UI (including terminal, station, or item-use UI); this is intended to avoid the reported game freeze. The current source attempts cleanup/suppression, but LLP 0001 records that the bug still occurs, so this is not a verified fix.
- **[confirmed] (Klaas Reineke, 2026-12-25)** The intended compatibility target is the current Jupiter Hell version. This is a moving target, not a verified version range: document and test a concrete game version before making a release compatibility claim.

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

The intended target is Jupiter Hell 1.9d (public build `24355450`): the installed `jh_mac` binary logs `Jupiter Hell 1.9d`, and the Steam public branch metadata reports build `24355450`. The available source identifies an Enemy Alerter/HellOS v0.18 UI string; the published Workshop metadata records version 0.17 and the repository has a staged 0.18 dry-run. Those are mod-version observations, not the game compatibility version. This repository has no automated in-game test suite; smoke-test a release against the target build before asserting compatibility.

- **[observed]** The locally installed Steam manifest for App 811320 reports public build ID `24355450`, last updated 2026-09-29; Steam's current public branch metadata also reports build `24355450`. The installed `jh_mac` binary logs version `1.9d` (earlier notes derived `1.9c` from a patch announcement rather than from the binary). Readable Lua game data is present in the local installation. This is the available investigation baseline.

The enemy information is intended to become accurate. Until calculations are checked against game behavior, preserve an honest distinction between that goal and measured correctness; the Workshop copy currently says there is no guarantee. Runtime-affecting changes should be smoke-tested in Jupiter Hell when available. `./ref-check` validates LLP metadata, overlays, and document references, not Lua behavior.

## User documentation

- [Project README](../README.md) — repository contents and local development cautions.
- [Jupiter Hell Workshop item](https://steamcommunity.com/sharedfiles/filedetails/?id=3354490087) — user-facing description and current published feature summary.
- [JoviSec PDA source project](https://github.com/cpiod/JH-JoviSec-PDA) — integrated map/action-log project.
- [Info-alert UI conflict investigation](0001-info-alert-ui-conflict.issue.md) — user-reported freeze when enemy-info UI and another menu coincide.
- [Threat calculation source review](0002-threat-calculation-source-review.research.md) — comparison of the current mod model with locally installed JH Lua data.
- [Main feature contracts](0000.000-main-feature-contracts.spec.md) — behavior that must not regress while implementing those investigations.
- [Threat model specification](0002.000-threat-model.spec.md) — detailed inputs, assumptions, scope, and test expectations for calculation work.

## Code reference map

Current code annotations link the main implementation paths to their feature contracts. Keep references specific and update them when the relevant code or contract changes.

- `EnemyAlerter/main.lua`, `info_alert.lua`, and UI-opening paths in `config.lua` → LLP 0000.000 [alert lifecycle](0000.000-main-feature-contracts.spec.md#callback-and-alert-lifecycle); the unresolved freeze remains tracked in LLP 0001.
- `EnemyAlerter/stop_alert.lua` and `config.lua` → LLP 0000.000 [action warnings](0000.000-main-feature-contracts.spec.md#action-warnings).
- `EnemyAlerter/levelmap.lua` and `runlog.lua` → LLP 0000.000 [JoviSec PDA integration](0000.000-main-feature-contracts.spec.md#jovisec-pda-integration).
- `EnemyAlerter/enemy.lua`, `analyzer.lua`, and the analyzer/attack-fixture tests → LLP 0002.000 [threat model](0002.000-threat-model.spec.md).

## Open questions

- Which exact Jupiter Hell release is the first verified compatibility target?
- What repeatable in-game cases or reference calculations will establish that enemy hit/damage estimates are sufficiently accurate?
- Are the local installation and Workshop publishing scripts intended to become portable, or should they remain maintainer-local helpers?

## Adoption status

The root explainer and two subsystem specifications are working drafts. The specifications distinguish confirmed requirements from observed implementation details that still need maintainer confirmation. `foundation/` remains empty. Review the contracts and open questions before treating them as stable constraints; add code references only when a change concretely implements or tests a section.
