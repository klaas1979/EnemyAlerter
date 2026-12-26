# Description

Enemy Alerter is a small mod for Jupiter Hell that shows an Alert about number of visible enemies and spawns a modal alert to prevent movement when a lot of enemies are encountered. Mostly useful on a SteamDeck where the enemies even with outlines can be missed.

## Thanks to

Many thanks to <https://github.com/cpiod/JH-JoviSec-PDA> for the Map and action log, that is fully integrated to use only a single trait slot from the player.

## Repository layout

- `EnemyAlerter/` — mod Lua source, including enemy analysis, alerts, settings, map/log integration and callbacks.
- `build/` — local mod-copy and Steam Workshop publishing scripts.
- `steam-workshop/` — Workshop item definition and preview image.
- `llp/` — Linked Literate Programming (LLP) design context. Start with [LLP 0000](llp/0000-enemy-alerter.explainer.md).
- `.opencode/skills/` — project-local LLP workflow skills installed from upstream LLP `v0.5.2`; the verified install receipt is [`.llp/skills-receipt.json`](.llp/skills-receipt.json).

## Development notes

`build/cp_mod.sh` syncs repository Lua files into the local Steam test installation's `mods/EnemyAlerter/` directory and leaves its local-only `enemy_data.lua` untouched. For Workshop releases, edit the `Unreleased` section in `steam-workshop/CHANGELOG.md`, then preview with `build/publish_workshop.sh --version <next-version>`; this stages repository Lua files and creates a local VDF without uploading. After reviewing the staged mod and generated VDF under ignored `.release/`, explicitly upload with `STEAM_ACCOUNT=your-account build/publish_workshop.sh --version <next-version> --publish`. SteamCMD prompts for the password and Steam Guard code; no credentials file or password command-line argument is used. Successful uploads promote the notes into the changelog, update `changenote` in the tracked VDF, and update the tracked `EnemyAlerter/meta.lua` version shown in the configuration terminal. See [LLP 0000.001](llp/0000.001-workshop-release.spec.md) for safeguards and limitations. A release upload is not an in-game compatibility test.

No automated game-runtime test suite is present in this repository. The LLP corpus can be checked with:

```sh
./ref-check
```

The pure Lua regression checks can be run with a Lua 5.1-compatible interpreter:

```sh
lua tests/test_analyzer.lua
lua tests/test_enemy.lua
lua tests/test_attack_inventory.lua
lua tests/test_status.lua
lua tests/test_performance.lua
lua tests/test_info_alert.lua
lua tests/test_map_download.lua
lua tests/test_ui_layer_model.lua
lua tests/test_config_terminal.lua
python3 tests/test_release_workshop.py
```

The UI-layer model and the other Lua regression fixtures are repository-internal tests, not in-game tests. The project will not maintain a separate external or game-runtime test suite; see LLP 0001 and LLP 0002 for the limits of those tests.

Threat/status calculations, the attack inventory fixture (`tests/attack_inventory.lua`), and performance checks are Lua-model/static-analysis tests only. They do not establish Jupiter Hell runtime compatibility; unsupported scripted attacks and approximate geometry are marked accordingly in the UI/LLP documents.

Do not describe runtime behavior as tested or verified unless it was actually observed in Jupiter Hell. The planned project test suite is internal-only.
