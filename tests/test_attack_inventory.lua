-- Run with: lua tests/test_attack_inventory.lua
-- @ref LLP 0002#validation-approach — systematic attack inventory fixture validation.
-- @ref LLP 0002.000#required-attack-input-record — verify required inventory fields and explicit status labels.
-- @ref LLP 0002.000#attack-pattern-inventory — validate complete local-Lua enemy/weapon/pattern inventory.

local inventory = dofile("tests/attack_inventory.lua")

local valid_status = { supported = true, approximate = true, unsupported = true }
local required_pattern_fields = {
    "status", "target", "selector", "range", "attacks", "hit", "damage", "effects", "randomness",
}
local function nonempty(value)
    return type(value) == "string" and #value > 0
end
local function approx(actual, expected, message)
    assert(math.abs(actual - expected) < 0.000001,
        (message or "value mismatch") .. ": expected " .. expected .. ", got " .. actual)
end

-- Versioned metadata identifies the local game-data snapshot.
assert(inventory.meta and nonempty(inventory.meta.game_build), "inventory needs a game build")
assert(inventory.meta.game_version == "1.9d", "inventory records installed Jupiter Hell version")
assert(nonempty(inventory.meta.source_root), "inventory records source root")
assert(#inventory.meta.source_scope >= 3, "inventory records Lua source scope")

-- Every attack pattern row records target/range/attacks/hit/damage/effects/randomness and status.
local pattern_count = 0
for name, row in pairs(inventory.patterns) do
    pattern_count = pattern_count + 1
    assert(valid_status[row.status], "invalid pattern status for " .. name)
    for _, field in ipairs(required_pattern_fields) do
        if field ~= "status" then
            assert(nonempty(row[field]), "pattern " .. name .. " missing field " .. field)
        end
    end
end
assert(pattern_count >= 15, "inventory should cover normal, scripted, self-destruct, and death patterns")
assert(inventory.patterns.normal_melee.status == "supported", "normal melee is modeled")
assert(inventory.patterns.normal_spread.status == "supported", "spread uses conservative target-in-cone assumption")
assert(inventory.patterns.normal_explosive.status == "supported", "normal explosive projectile assumes direct hit")
assert(inventory.patterns.death_explosion.status == "unsupported", "death-triggered explosions are out of horizon")
assert(inventory.patterns.watcher_self_destruct.status == "approximate", "watcher self-destruct is modeled approximately")
assert(inventory.patterns.fanatic_self_destruct.status == "approximate", "fanatic self-destruct is modeled approximately")
assert(inventory.patterns.boss_extra_stomp.status == "approximate", "boss stomp extra attack is modeled approximately")

-- Every enemy blueprint is listed with at least one identified weapon/effect and only defined weapons.
local seen_enemies = {}
local enemy_count = 0
local used_weapons = {}
for _, enemy in ipairs(inventory.enemies) do
    enemy_count = enemy_count + 1
    assert(nonempty(enemy.blueprint), "enemy blueprint required")
    assert(not seen_enemies[enemy.blueprint], "duplicate enemy blueprint " .. enemy.blueprint)
    seen_enemies[enemy.blueprint] = true
    assert(nonempty(enemy.name), "enemy name required for " .. enemy.blueprint)
    assert(nonempty(enemy.source), "enemy source path required for " .. enemy.blueprint)
    assert(valid_status[enemy.status], "invalid enemy status for " .. enemy.blueprint)
    assert(type(enemy.weapons) == "table" and #enemy.weapons > 0,
        "enemy " .. enemy.blueprint .. " must list its attack weapon(s) or effect payload")
    for _, weapon_name in ipairs(enemy.weapons) do
        local weapon = inventory.weapons[weapon_name]
        assert(weapon, "enemy " .. enemy.blueprint .. " references undefined weapon " .. tostring(weapon_name))
        used_weapons[weapon_name] = true
    end
    if enemy.status == "unsupported" then
        local has_unsupported = false
        for _, weapon_name in ipairs(enemy.weapons) do
            if inventory.weapons[weapon_name].status == "unsupported" then
                has_unsupported = true
                break
            end
        end
        assert(has_unsupported, "unsupported enemy " .. enemy.blueprint .. " must reference an unsupported pattern/weapon")
    end
end
assert(enemy_count >= 90, "inventory should cover all named installed enemy blueprints")
assert(seen_enemies.watcher and seen_enemies.fanatic1 and seen_enemies.boss,
    "special self-destruct and boss blueprints are recorded")
assert(seen_enemies.boss_cryomancer and seen_enemies.boss_tank_mech and seen_enemies.cboss,
    "scripted boss blueprints are recorded")
assert(inventory.enemies[1] ~= nil, "enemy list is not empty")

-- Every weapon row records range/attacks/damage/effects/randomness and a coverage label.
local weapon_count = 0
for name, weapon in pairs(inventory.weapons) do
    weapon_count = weapon_count + 1
    assert(nonempty(name), "weapon name required")
    assert(nonempty(weapon.source), "source path required for weapon " .. name)
    assert(valid_status[weapon.status], "invalid weapon status for " .. name)
    local pattern = inventory.patterns[weapon.pattern]
    assert(pattern, "weapon " .. name .. " references unknown pattern " .. tostring(weapon.pattern))
    assert(type(weapon.damage) == "number", "weapon " .. name .. " needs numeric damage")
    assert(type(weapon.shots) == "number" and weapon.shots >= 1, "weapon " .. name .. " needs attack count")
    assert(type(weapon.min_distance) == "number", "weapon " .. name .. " needs minimum range")
    assert(weapon.opt_distance == nil or type(weapon.opt_distance) == "number",
        "weapon " .. name .. " optional optimal range must be numeric")
    assert(weapon.max_distance == nil or type(weapon.max_distance) == "number",
        "weapon " .. name .. " optional maximum range must be numeric")
    assert(type(weapon.effects) == "table", "weapon " .. name .. " needs effects list")
    assert(type(weapon.randomness) == "table" and #weapon.randomness > 0,
        "weapon " .. name .. " needs randomness record")
    if weapon.status == "unsupported" then
        assert(nonempty(weapon.notes), "unsupported weapon " .. name .. " needs a reason note")
    end
end
assert(weapon_count >= 110, "inventory should cover all installed enemy attack weapon blueprints")
assert(inventory.weapons.fiend_claws.pattern == "normal_melee" and inventory.weapons.fiend_claws.status == "supported",
    "fiend_claws is a supported normal melee attack")
assert(inventory.weapons.archreaver_fireball.opt_distance == 2
    and inventory.weapons.archreaver_fireball.max_distance == 9,
    "archreaver_fireball uses sensible assumed 2/9 range instead of 1/1")
assert(inventory.weapons.exalted_fiend_weapon_iceball.status == "supported",
    "iceball slevel cold is conservatively included despite missing apply_cold callback")
assert(inventory.weapons.shotgun.pattern == "normal_spread" and inventory.weapons.shotgun.status == "supported",
    "shotgun uses the conservative direct-target cone assumption")
assert(inventory.weapons.boss_mortar.pattern == "scripted_boss"
    and inventory.weapons.boss_mortar.status == "approximate", "boss_mortar is the approximate boss scripted mortar")
assert(inventory.weapons.boss_stomp.pattern == "boss_extra_stomp"
    and inventory.weapons.boss_stomp.status == "approximate", "boss_stomp is a modeled approximate extra action")
for _, weapon_name in ipairs({ "exo_ancient_gun", "exo_ancient_sword", "knife", "katana", "uni_sword" }) do
    assert(inventory.weapons[weapon_name] == nil, "stash-only item " .. weapon_name .. " is not an enemy attack")
end
assert(inventory.weapons.exalted_fiend_weapon_hfireball and inventory.weapons.exalted_ravager_fire
    and inventory.weapons.exalted_kerberos_toxi_launcher_left and inventory.weapons.exalted_reaver_iceball,
    "exalted trait weapon variants are included")

-- All installed scripted callbacks are catalogued and mapped to model patterns in EnemyAlerter/enemy.lua.
local installed_callbacks = {
    boss_s2_attack = "scripted_boss",
    cboss_do_attack = "scripted_cboss",
    do_charged_attack = "scripted_charged",
    do_cryomancer_mortar_attack = "scripted_cryomancer_mortar",
    do_dual_mortar_attack = "scripted_dual_mortar",
    do_mortar_attack = "scripted_mortar",
    sentry_attack = "scripted_sentry",
    sentry_launcher_attack = "scripted_sentry_launcher",
    tank_mech_do_attack = "scripted_tank_mech",
}
local callback_seen = {}
for _, enemy in ipairs(inventory.enemies) do
    for _, callback in ipairs(enemy.callbacks or {}) do
        assert(installed_callbacks[callback], "unexpected installed callback " .. tostring(callback))
        callback_seen[callback] = true
    end
    for _, callback in ipairs(enemy.runtime_callbacks or {}) do
        assert(installed_callbacks[callback], "unexpected runtime callback " .. tostring(callback))
        callback_seen[callback] = true
    end
end
for callback, pattern_name in pairs(installed_callbacks) do
    assert(callback_seen[callback], "installed callback missing from enemy inventory: " .. callback)
    assert(inventory.patterns[pattern_name], "callback pattern missing from fixture: " .. pattern_name)
end
local enemy_source = assert(io.open("EnemyAlerter/enemy.lua", "r")):read("*a")
for callback in pairs(installed_callbacks) do
    assert(enemy_source:find(callback, 1, true),
        "EnemyAlerter/enemy.lua does not mention installed callback " .. callback)
end
assert(enemy_source:find("watcher_self_destruct", 1, true),
    "model explicitly includes watcher self-destruct")
assert(enemy_source:find("fanatic_self_destruct", 1, true),
    "model explicitly includes fanatic self-destruct")

-- Newly decoded explosion factor behavior is registered in the inventory record.
assert(inventory.patterns.scripted_mortar.randomness:find("explosion evasion", 1, true),
    "scripted mortar record mentions modeled explosion evasion")
assert(inventory.weapons.fiend_claws.randomness[1] == "hit_roll",
    "weapon randomness records native hit roll")
approx(inventory.weapons.fiend_claws.damage, 6, "fiend_claws damage matches installed blueprint")

print(string.format("attack inventory fixture tests: ok (%d enemies, %d weapons, %d patterns)",
    enemy_count, weapon_count, pattern_count))
