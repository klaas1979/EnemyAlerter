# Agent instructions

This project uses **Linked Literate Programming (LLP)** to keep durable design context linked to implementation. Read [LLP 0000](llp/0000-enemy-alerter.explainer.md) before substantial changes, then follow any relevant references from the code you change.

<!-- BEGIN LLP SKILLS MANAGED BLOCK -->
The LLP core workflow skills are installed project-locally under `.opencode/skills/` from upstream release `v0.5.2`: `llp-adopt`, `llp-create`, `llp-maintain`, `llp-orient`, and `llp-review`. Their verified install receipt is `.llp/skills-receipt.json`. Use `llp-orient` before non-trivial work in a documented subsystem, `llp-create` for new design documents, `llp-review` for formal review, and `llp-maintain` for drift checks. Update installed skills only through the approved `llp-adopt update` workflow.
<!-- END LLP SKILLS MANAGED BLOCK -->

## LLP workflow

- Start with `llp/foundation/`, then `llp/current/`, then follow relevant `@ref` annotations. An empty `foundation/` means no document has been ratified yet.
- LLP documents live flat in `llp/` with permanent, never-reused numbers and the standard metadata header. `current/` and `foundation/` contain relative links only.
- Keep claims honest with `[observed]`, `[confirmed]` and `[inferred]` provenance. Documents containing `[inferred]` claims stay `Draft`.
- When code implements, enforces or tests a documented decision, add a specific `@ref LLP NNNN#section — gloss` in the same change. Do not add broad or speculative references.
- Update governing LLPs when implementation or design decisions change. Mark stale documents `Superseded` or `Tombstoned` instead of silently leaving them wrong.
- Run `./ref-check` after changing `llp/`, adding references, and before finishing a change.
- Never create a commit without explicit user approval.

## Project guidance

- Keep the local Steam test installation's `mods/EnemyAlerter/` copy in sync with repository changes using `build/cp_mod.sh`. Its local-only `enemy_data.lua` is ignored and must not be committed or deleted.
- Keep local game files, credentials, and machine-specific data out of commits. Workshop publishing authenticates interactively through SteamCMD; never store or expose credentials.
- Verification is limited to repository-internal Lua/model tests; no separate external or game-runtime test suite is planned. Do not claim behavior was game-tested unless the maintainer actually observed it in Jupiter Hell; internal test passes do not establish runtime compatibility.
- The compatibility target and behavior constraints are documented in LLP 0000. Treat any unverified compatibility claim as unconfirmed.
