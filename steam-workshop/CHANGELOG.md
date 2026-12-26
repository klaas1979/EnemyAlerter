# Enemy Alerter Workshop changelog

## Unreleased

<!-- Add user-facing changes here before the next release. -->

## 0.19

- Added selectable threat display modes: Off, Auto, Compact and Detailed.
- Reworked the threat display: DIE now shows the total death probability, damage categories sum all matching outcomes, and Detailed adds current-health ranges such as `3/4 28% (75-99 HP)`.
- Compact mode uses two short lines with DIE in the title and only appears while relevant risk exists: any positive death chance, or at least a 1% chance of losing at least 10% of current health.
- Approximate marking now follows each damage band: `~` before a probability only appears when positive damage from an approximate attack contributes, rather than marking exact categories too. The below-10% remainder is now labelled `<1/10`.
- Status names are shorter (`Bleed`, `Poison`, `Burn`, `Acid`, `Freeze`, `Disrupt`, `Disable`); status warnings remain independently toggleable. Active damage-over-time estimates now match the game's tick rates over the next normal action: Poison, Acid and Burn tick once per second, and Bleed every 3 seconds.
- Threat estimates now make conservative assumptions for uncertain geometry: shotguns assume the player is in the cone, beams/rails use direct damage without overkill, and explosive attacks assume a direct hit. Scripted explosion evasion halving and splash modifiers are included, watcher/fanatic self-destruct damage and deployed adjacent boss stomp are included as approximations, missing weapon range data falls back sensibly, and secondary smoke/flame/curse/aura effects are excluded from the estimate.
- Watcher self-destruct damage is only estimated when adjacent, and fanatic self-destruct damage only when adjacent or their attack countdown is about to trigger.
- Active Burning now removes Bleed and Freeze from the status estimate and tick damage.
- Unsupported enemy attack counts are hidden when the enemy threat display is Off or otherwise not shown.
- Display and warning settings persist across save/load in the player config entity, and the configuration terminal title shows the installed Enemy Alerter version.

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
