# LLP 0002: Threat calculation source review

**Type:** Research
**Status:** Draft
**Systems:** Enemy Alerter, Jupiter Hell enemy attacks
**Author:** Klaas Reineke
**Date:** 2026-12-25
**Related:** LLP 0000, LLP 0001

## Summary

The Enemy Alerter threat estimate was last changed in 2024. A local Jupiter Hell Steam installation is available for checking current Lua weapon/enemy data. The local manifest and current public branch metadata report App 811320 build `24355450`; the installed `jh_mac` binary logs Jupiter Hell 1.9d. The local manifest was last updated 2026-09-29. Its unpacked `data/lua/jh/` sources are available outside this repository.

This review distinguishes Lua-exposed game data from calculations performed by the native engine. Do not describe an estimate as a faithful reproduction until the native/runtime behavior has been checked.

## Findings

- **[observed]** Current Enemy Alerter reads one `enemy:get_weapon()` and derives damage, shot count, distance range, weapon accuracy, enemy accuracy, damage multiplier, cover, and player evasion in `EnemyAlerter/enemy.lua`.
- **[observed]** The installed game's Lua weapon definitions contain per-blueprint fields including damage, shot count, critical values, damage type, accuracy, and min/optimal/max range. Enemy definitions and callbacks can set attributes or alter weapon data at runtime. Relevant installed source areas include `data/lua/jh/data/weapons/`, `data/lua/jh/data/entities/`, and shared game data.
- **[observed]** The existing mod approximates range falloff, cover, hunker/cover modification, evasion, enemy accuracy, and weapon accuracy in `EnemyAlerter/enemy.lua`. The game-facing native attack/damage implementation is not present as readable Lua in the checked-in project; Lua blueprint data alone does not prove the native formula.
- **[observed]** The former level-up guard selected fixed XP thresholds from `DIFFICULTY`. JH's player Lua sets `progression.multiplier`, and challenge Lua can modify it; the Haste description says the required experience is halved. The JH Lua data therefore exposes run-specific progression multipliers relevant to XP requirements.
- **[observed]** The current guard derives the base per-level thresholds from the former table and scales them with the player's runtime `progression.multiplier`. Lua tests cover 0.5x and 1.5x boundaries. This interpretation of player-level thresholds remains unverified in a live level-up test.
- **[observed]** Before this source review, `EnemyAlerter/analyzer.lua` generated every subset of shots and multiplied hit probabilities for members of a subset without including miss probabilities for shots outside the subset. That was not a complete distribution and grew exponentially with total shot count.
- **[observed]** The current implementation replaces subset enumeration with an incremental hit/miss distribution, clamps hit chances to `[0, 100]`, aggregates equal total-damage outcomes, and has Lua test vectors for two independent 50% shots, impossible/certain shots, and no attacks.
- **[observed]** The current estimate does not apply a complete player damage-resolution path after a hit. Existing comments list armor, resistance, and round status effects as omitted; the game data also exposes damage types and critical fields that the current `enemy.lua` model does not read.
- **[observed]** The local JH installation contains readable Lua data but no `.c`, `.cc`, `.cpp`, `.h`, or `.hpp` engine source files under the installed application. Local inspection therefore does not provide the native attack-resolution implementation.
- **[observed]** The installed Lua enemy data includes scripted attack entry points such as mortar, dual-mortar, charged, and boss-specific attacks. These demonstrate that a single `enemy:get_weapon()` snapshot is not a complete inventory of attack patterns.
- **[inferred]** Replacing the subset calculation with a hit/miss probability distribution should correct the mathematical probability accounting and avoid enumerating the full power set, but it will not by itself make per-weapon hit or damage inputs match the game.

## Source boundary

The readable Lua files in the installed game are useful for current weapon/enemy blueprint data and scripted modifiers. The local application inspection found no native C/C++ source, and external search did not establish that an authorized engine source release is available. Native engine behavior must therefore be established from an authorized source/API if one is supplied, or otherwise from controlled in-game measurements. Keep installed game files local; do not copy proprietary game source into this repository.

## Validation approach

1. Record the exact tested Steam build and a local hash manifest for any source snapshot used in calculations.
2. Inventory enemy attack patterns: ordinary weapon attacks, multiple shots, shotguns, melee, scripted attacks, and attacks that apply secondary effects.
3. For each supported attack, compare displayed input values and predicted hit/damage outcomes against controlled in-game cases. Include range boundaries, cover/hunker, evasion, weapon accuracy, critical effects, player armor/resistance, and relevant status effects.
4. Use an exact probability distribution over independent hit/miss outcomes for supported shots, with explicit clamping and aggregation of equal total damage. Add deterministic tests for the probability layer.
5. State unsupported attacks and effects in the UI/documentation instead of silently presenting them as accurate.

## TODO and recommended implementation sequence

The maintainer wants ongoing code development to be AI-assisted. Treat AI-generated code as a proposal that must pass the evidence and acceptance gates below; do not replace the whole analyzer in one unvalidated rewrite. Keep the freeze work (LLP 0001) separate from the attack-model work so a UI regression is not obscured by calculation changes.

The companion [Threat model specification](0002.000-threat-model.spec.md) is the proposed contract for inputs, output semantics, scope, performance evidence, and calculation tests. This research document remains the evidence ledger: update the specification only when assumptions have an identified source or are explicitly accepted as approximations.

### P0 — Make the freeze fix reliable

- [ ] Record the remaining reproducer, exact JH build, active mod list, Enemy Alerter settings, action sequence, and menu that hangs. The maintainer confirms the bug remains, but this occurrence's exact trigger is not yet captured.
- [ ] Locate an authorized Jupiter Hell C++ engine source tree, if one is available. The installed `jh_mac` binary has been statically inspected with local authorization for the UI-layer model, but this does not provide recoverable original source. Before further analysis/decompilation, verify the applicable license/terms and authorization; then trace remaining native UI/alert/terminal/level-up paths alongside Lua callbacks. Keep proprietary source and decompiler output out of this repository.
- [ ] Trace callback order and UI calls around `on_pre_command`, `on_action`, `on_terminal_activate`, `on_station_activate`, level-up, `INFO_ALERT`, and the rushing alert for each failing scenario.
- [ ] Choose a lifecycle fix from observed ordering; explicitly cover UI paths that do not invoke the currently handled callbacks. Avoid relying on an unverified one-shot flag or requiring the player to disable enemy information each run.
- [ ] Add callback/state regression tests, then test terminal, station, first-level configuration, use/activate, level-up, and overlapping alerts in-game with the info setting enabled.
- [ ] Acceptance: no freeze or blocked input in the reproduced cases; enemy information still appears on ordinary safe actions; rushing and hazard warnings retain their independent settings.

P0 progress (2026-12-25):

- The installed `jh_mac` binary logs Jupiter Hell `1.9d` (Steam manifest build `24355450`, last updated 2026-09-29); no C++ source tree was found locally. The symbol-bearing binary was inspected with local authorization; only functional observations are recorded in this repository and disassembly stayed outside it.
- The exact maintainer reproducer is still not captured. The binary/Lua layer reconstruction in LLP 0001 identifies uncovered terminal-open paths (`on_move`/`on_enter`/`on_enter_level` handlers calling `ui:terminal()`) as candidate deterministic reproducers; in-game confirmation is still pending.
- `--console` (ASCII interface) starts from a shadow copy of the installation. A direct launch currently fails in dyld because the installed `SDL3.framework` lacks the `Versions/A` layout the binary references; do not modify the Steam installation for this, stage a test copy instead.
- A standalone layer-model test was added at `tests/test_ui_layer_model.lua`; it is model-only and does not replace the in-game regression.
- Fix candidate for the terminal-order deadlock: `INFO_ALERT:install_ui_guard()` wraps `ui.terminal`/`ui.confirm` to clear/suppress the info alert before those UIs open (see LLP 0001 evidence); redundant old suppression call sites were removed, model scenarios pass, in-game verification still pending.

### P1 — Establish attack and game-data coverage

- [ ] Inventory weapon-backed and scripted enemy attacks from the installed Lua data, including multiple weapons, mortar/area attacks, melee, charged/boss attacks, secondary effects, and runtime weapon/attribute changes.
- [ ] For every supported attack, record how the mod obtains target, range, attack count, accuracy inputs, damage type, critical/effect data, and any randomness. Mark unsupported or uncertain patterns explicitly.
- [ ] Audit the documented mod API for methods/attributes exposing effective weapon, armor, resistance, attack state, and attack resolution; do not assume blueprint fields equal runtime-resolved values.
- [ ] Confirm whether authorized native engine source is actually available. The installed application has no readable C/C++ source; if source is supplied or found, verify its license/scope and use only the relevant calculation path. Otherwise use reproducible in-game measurements rather than claiming native parity.

### P2 — Specify and implement the damage model

- [ ] Write a calculation spec for hit chance and shot patterns from observed game behavior before changing formulas. Include range falloff, cover/hunker, evasion, enemy/weapon accuracy, shotgun behavior, and rounding order.
- [ ] Model base damage, damage type, criticals, armor value/depletion, typed resistances, damage modifiers, and player status effects in the order the game applies them.
- [ ] Decide how to represent damage-over-time, status application, area/secondary effects, and scripted attacks; provide distributions or clearly labeled bounds where exact resolution is not supportable.
- [ ] Compare each supported path against controlled game cases on the recorded build. Keep estimates labeled as unverified until the cases agree within an explicit tolerance.

### P3 — Keep the computation fast and testable

- [ ] Preserve a sparse dynamic-programming/convolution approach that merges equal damage states; do not return to full hit/miss subset enumeration. The current incremental recurrence avoids the power set, but its state count can still grow with distinct damage totals.
- [ ] Profile realistic and worst-case visible-enemy/shot sets in the game. Add benchmarks before adding caching or approximations; optimize only measured hot paths.
- [ ] Add deterministic tests for zero/one/many shots, mixed damages, repeated shot profiles, 0%/100% and clamped chances, fractional/rounded damage, zero-damage outcomes, and probability conservation including the no-damage outcome.
- [ ] Add model tests for armor/resist/critical/status combinations and attack-pattern fixtures. Keep unit tests independent of the game engine and add in-game integration cases for native behavior.
- [ ] Acceptance: probability mass is conserved, outputs match the spec/reference vectors, unsupported states are explicit, and measured update cost remains within a documented gameplay budget.

### P4 — Integrate and release safely

- [ ] Preserve JoviSec PDA integration and its single trait-slot constraint; preserve independently configurable rushing, flame, and toxic warnings.
- [ ] Test the default configuration and all relevant UI/settings combinations in Jupiter Hell 1.9d / public build `24355450`; record actual tested build and results rather than inferring compatibility from Lua syntax.
- [ ] Stage to a separate test mod directory. Never overwrite the existing installed `mods/EnemyAlerter/` copy with its extra `enemy_data.lua` unless the maintainer explicitly chooses that target after comparing contents.
- [ ] Update user-facing accuracy limitations, version metadata, and Workshop description only after tests support the claims; perform a final `./ref-check` and test pass before release.

## Recommended next step

Start with P0, because the freeze is still user-reported and blocks trust in the default UI. First capture one exact failing sequence and add callback/UI tracing; do not make another speculative suppression change before that evidence exists. In parallel, locate an authorized engine source tree or determine whether permitted native-binary analysis is possible, so the Lua and native UI paths can be compared. Then prepare the P1 attack inventory, define fixed expected-value fixtures, and implement the attack/damage work in small AI-assisted increments, with a separate test and review gate per increment.

## Open questions

- Does the game's native attack/damage behavior in Jupiter Hell 1.9d / public build `24355450` match the observed Lua blueprint inputs?
- Which parts of native attack calculation can be observed through the mod API or controlled tests?
- How should uncertain attacks and secondary effects be represented without implying false precision?
- Should armor/resistance be represented as a damage distribution or only as a separate expected-damage adjustment?

## Confidence

High confidence in the current probability recurrence as implemented and covered by its pure Lua test vectors. Medium confidence in the game-data field inventory from the locally installed Lua source. Low confidence in the completeness of attack inputs and equivalence to actual hit/damage resolution until attack patterns and in-game measurements are covered.
