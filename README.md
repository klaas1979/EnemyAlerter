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

The build scripts currently contain machine-specific paths. Review and adapt them for your local Jupiter Hell installation and Steamworks SDK before use. `build/publish_workshop.sh` expects the ignored `steamcredentials.sh`; do not commit credentials. The Workshop VDF also contains local content and preview paths that may need adjustment.

No automated game-runtime test suite is present in this repository. The LLP corpus can be checked with:

```sh
./ref-check
```

The pure Lua regression checks can be run with a Lua 5.1-compatible interpreter:

```sh
lua tests/test_analyzer.lua
lua tests/test_info_alert.lua
lua tests/test_ui_layer_model.lua
```

The UI-layer model is not an in-game test; see its header and LLP 0001 for its evidence limits.

Changes that affect runtime behavior should also be smoke-tested in Jupiter Hell before claiming compatibility.
