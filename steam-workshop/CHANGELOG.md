# Enemy Alerter Workshop changelog

## Unreleased

- Threat estimates now use conservative assumptions for uncertain geometry: shotguns assume the player is targeted in the cone, beams/rails use their damage without overkill, and explosive attacks assume a direct hit at the blast centre. Scripted explosion evasion halving and splash modifiers are included, watcher/fanatic self-destruct damage is included as an approximation, deployed adjacent boss stomp is included as an extra approximate attack, missing weapon range data falls back sensibly (archreaver fireball 2/9), and secondary effects are excluded from the estimate.
- The enemy threat display now supports Off/Auto/Compact/Detailed modes, shows true cumulative damage-category and death probabilities, adds current-health HP ranges in detailed mode, uses a two-line compact view with relevance filtering, marks approximate contributions per band, uses compact status names, and labels the below-10% remainder `<1/10`.

<!-- Add user-facing changes here before the next release. -->

## 0.18

- Fixed the PDA map appearing before it was downloaded: the download state now resets at the start of each episode, persists across save/load in the player's Enemy Alerter config entity, and defaults safely when no terminal state is available. Downloading the map also removes the download option from all terminals on the level.
- Enemy damage odds now account for effective game attributes, damage types, criticals, armor, resistances, rounding, and sequential armor depletion across shots.
- Shotgun/spread, cover penetration, and scripted enemy attacks are handled as clearly marked approximations (`~`); unknown scripted attacks are reported as unsupported instead of exact.
- Scripted attacks are state-aware for tank/cboss auto fire versus bulwarked mortar volleys and boss visibility/setup ticks; mortar firing uses stored telegraph targets with positive-radius explosion splash/falloff where available.
- Friendly/pet entities and disabled/stunned enemies are excluded from visible-enemy threat contributions.
- Added a default-on status warning line for active damage-over-time/control statuses and a separate line for newly possible status risks; it can be toggled independently and appears even without visible enemies.

## 0.17

- Fixed a freeze when the enemy info alert appeared on the same turn as another game window such as a terminal, station, configuration or confirmation dialog; the info alert is now cleared and suppressed before those windows open.
- The enemy info alert now also refreshes after shooting or using items when no other UI opens.

## 0.16

Fixed movement onto tiles after refactoring and saved downloaded maps without requiring the skill.
