# Enemy Alerter Workshop changelog

## Unreleased

- Fixed the PDA map appearing before it was downloaded: the download state now resets at the start of each episode, persists across save/load in the player's Enemy Alerter config entity, and defaults safely when no terminal state is available. Downloading the map also removes the download option from all terminals on the level.
- Enemy damage odds now account for effective game attributes, damage types, criticals, armor, resistances, rounding, and sequential armor depletion across shots.
- Shotgun/spread, cover penetration, and scripted enemy attacks are handled as clearly marked approximations (`~`); unknown scripted attacks are reported as unsupported instead of exact.
- Scripted attacks are state-aware for tank/cboss auto fire versus bulwarked mortar volleys and boss visibility/setup ticks; mortar firing uses stored telegraph targets with positive-radius explosion splash/falloff where available.
- Friendly/pet entities and disabled/stunned enemies are excluded from visible-enemy threat contributions.
- Added a default-on status warning line for active damage-over-time/control statuses and a separate line for newly possible status risks; it can be toggled independently and appears even without visible enemies.
- Threat/status behavior was verified with Lua-model tests only; runtime smoke testing is still required before claiming in-game compatibility.

## 0.17

- Fixed a freeze when the enemy info alert appeared on the same turn as another game window such as a terminal, station, configuration or confirmation dialog; the info alert is now cleared and suppressed before those windows open.
- The enemy info alert now also refreshes after shooting or using items when no other UI opens.

## 0.16

Fixed movement onto tiles after refactoring and saved downloaded maps without requiring the skill.
