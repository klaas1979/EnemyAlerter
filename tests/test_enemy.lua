-- Run with: lua tests/test_enemy.lua
-- @ref LLP 0002#findings — multi-weapon selection, default shot count, and min-range inputs.
-- @ref LLP 0002.000#required-attack-input-record — fixtures cover weapon-backed attack inputs.
-- @ref LLP 0002.000#native-attack-information — native damage/shot composition fixtures.
-- @ref LLP 0002.000#native-damage-and-protection-pipeline — armor/resist/damage-mod/rounding fixtures.
-- @ref LLP 0002.000#native-critical-resolution — crit-tier and post-mitigation outcome fixtures.
-- @ref LLP 0002.000#armor-depletion-across-shots — sequential armor-health state and burst fixtures.
-- @ref LLP 0002.000#native-hit-chance — cover fraction, hunker, and shotgun scaling fixtures.
-- @ref LLP 0002.000#scripted-attack-approximations — eligibility, state-aware scripted, mortar, and explosion splash fixtures.
-- @ref LLP 0002.000#status-effect-estimation — new attack-applied status risk fixtures.

LOGGER = {
    debug = function() end,
    trace = function() end,
}

local positions = {}
local level = {}
local current_cover = 0

local function stored_add(entity, name, group)
    local value = entity.attributes and entity.attributes[name]
    local total = 0
    if type(value) == "table" then
        total = value[1] or value.base or 0
        if group ~= nil and value[group] ~= nil then
            total = total + value[group]
        end
    elseif type(value) == "number" then
        total = value
    end
    if entity.extra_attributes and entity.extra_attributes[name] then
        total = total + entity.extra_attributes[name]
    end
    return total
end

local player = {
    attributes = {},
    extra_attributes = {},
    extra_muls = {},
    extra_muls_group = {},
    last_groups = {},
    last_mul_groups = {},
}
player.attribute = function(self, name, group)
    self.last_groups[name] = group
    return stored_add(self, name, group)
end

world = {
    hash = function(_, value) return value end,
    get_level = function() return level end,
    get_player = function() return player end,
    get_position = function(_, entity) return positions[entity] end,
    get_attribute_mul = function(_, entity, name, group)
        entity.last_mul_groups = entity.last_mul_groups or {}
        entity.last_mul_groups[name] = group
        local result = 1
        local own = entity.attributes and entity.attributes[name]
        if type(own) == "number" then result = result * own end
        if entity.extra_muls and entity.extra_muls[name] then
            result = result * entity.extra_muls[name]
        end
        if group ~= nil and entity.extra_muls_group and entity.extra_muls_group[name] and entity.extra_muls_group[name][group] then
            result = result * entity.extra_muls_group[name][group]
        end
        for _, weapon in ipairs(entity.weapons or {}) do
            local value = weapon.attributes and weapon.attributes[name]
            if type(value) == "number" then
                result = result * value
            end
        end
        return result
    end,
}

dofile("EnemyAlerter/enemy.lua")
dofile("EnemyAlerter/analyzer.lua")

local function approx(actual, expected, message)
    assert(math.abs(actual - expected) < 0.000001,
        (message or "value mismatch") .. ": expected " .. expected .. ", got " .. actual)
end

local function reset_player()
    player.attributes = {}
    player.extra_attributes = {}
    player.extra_muls = {}
    player.extra_muls_group = {}
    player.last_groups = {}
    player.last_mul_groups = {}
end

local function make_weapon(marker, weapon_type, attributes, group, damage_type)
    local weapon = {
        marker = marker,
        weapon = {
            group = group or (weapon_type == "melee" and "melee" or "ranged"),
            type = weapon_type,
            damage_type = damage_type,
        },
        attributes = attributes or {},
    }
    weapon.attribute = function(self, name, attribute_group)
        self.last_groups = self.last_groups or {}
        self.last_groups[name] = attribute_group
        local value = self.attributes[name]
        if type(value) == "table" then
            return value[attribute_group] or value[1] or 0
        end
        if value ~= nil then return value end
        return 0
    end
    return weapon
end

local function make_enemy(x, weapons, attributes, ai)
    local entity = {
        position = { x = x, y = 0 },
        weapons = weapons,
        attributes = attributes or {},
        extra_attributes = {},
        extra_muls = {},
        extra_muls_group = {},
        last_groups = {},
        last_mul_groups = {},
        data = { ai = ai or { group = "demon", melee = 2 } },
    }
    entity.children = {}
    entity.child = function(self, id)
        return self.children[id]
    end
    entity.get_weapon = function(self, index)
        return self.weapons[(index or 0) + 1]
    end
    entity.attribute = function(self, name, group)
        self.last_groups[name] = group
        local total = self.attributes[name] or 0
        total = total + (self.extra_attributes[name] or 0)
        for _, weapon in ipairs(self.weapons) do
            total = total + weapon:attribute(name, group)
        end
        return total
    end
    positions[entity] = entity.position
    return entity
end

positions[player] = { x = 0, y = 0 }
level.distance = function(_, a, b)
    local pa, pb = positions[a], positions[b]
    return math.max(math.abs(pa.x - pb.x), math.abs(pa.y - pb.y))
end
level.get_max_cover = function() return current_cover end
level.can_melee = function(_, enemy, target_position)
    local ep = positions[enemy]
    return math.max(math.abs(ep.x - target_position.x), math.abs(ep.y - target_position.y)) <= 1
end

reset_player()
ENEMY:initialize()

local claws = make_weapon("melee", "melee", {
    damage = 6,
    accuracy = 20,
    crit_damage = 100,
}, "melee", "slash")
local fireball = make_weapon("ranged", nil, {
    damage = 8,
    min_distance = 2,
    opt_distance = 2,
    max_distance = 9,
}, "ranged", "impact")

local hybrid = make_enemy(5, { claws, fireball })
local far_data = ENEMY:analyze(hybrid)
assert(far_data.weapon_damage == 8, "hybrid enemy at range should use its ranged weapon")
assert(far_data.shots == 1, "a missing shots attribute must default to one shot")
assert(far_data.min_distance == 2, "weapon min_distance must be read from the blueprint")
assert(far_data.opt_distance == 2, "ranged opt_distance must be preserved")
assert(far_data.max_distance == 9, "ranged max_distance must be preserved")
-- Native range factor: 1 + (opt - d)/(max + 1 - opt) = 1 + (2-5)/8 = 0.625.
-- Native effective accuracy includes aggregated attached weapon accuracy (20 -> 1.2).
approx(far_data.chance_to_hit, 75, "ranged chance should use native range, accuracy, and evasion factors")

local close = make_enemy(1, { claws, fireball })
local close_data = ENEMY:analyze(close)
assert(close_data.weapon_damage == 6, "hybrid enemy in melee reach should use its melee weapon")
assert(close_data.shots == 1, "melee weapon without shots must still produce one shot")
approx(close_data.chance_to_hit, 100, "native melee hit chance clamps 100 + accuracy - evasion to 100")

local ranged_only = make_enemy(1, { fireball }, { accuracy = 0 }, { group = "demon", melee = 0 })
local min_range_data = ENEMY:analyze(ranged_only)
approx(min_range_data.chance_to_hit, 50, "distance below min_distance should apply native d/min falloff")

local missing_range_weapon = make_weapon("ranged", nil, {
    damage = 16,
    min_distance = 2,
}, "ranged", "impact")
local missing_range_enemy = make_enemy(5, { missing_range_weapon }, { accuracy = 0 }, { group = "demon", melee = 0 })
local missing_range_data = ENEMY:analyze(missing_range_enemy)
assert(missing_range_data.opt_distance == 2 and missing_range_data.max_distance == 9,
    "archreaver-like missing opt/max range falls back conservatively to 2/9, not 1/1")
approx(missing_range_data.chance_to_hit, 63, "fallback range 2/9 uses normal ranged falloff at distance 5")

local burst = make_weapon("ranged", nil, {
    damage = 4,
    shots = 3,
    opt_distance = 5,
    max_distance = 10,
})
local burst_enemy = make_enemy(3, { burst }, {}, { group = "demon", melee = 0 })
assert(ENEMY:analyze(burst_enemy).shots == 3, "explicit shot counts must be preserved")

local debuffed = make_enemy(1, { claws, fireball })
debuffed.extra_attributes.accuracy = -50
local debuffed_data = ENEMY:analyze(debuffed)
assert(debuffed_data.accuracy == 50, "legacy effective enemy accuracy field should include pain/buff modifiers")
assert(debuffed_data.effective_accuracy == -30, "native accuracy input should aggregate own and attached weapon attributes")
assert(debuffed.last_groups.accuracy == "melee", "accuracy lookup should use the selected weapon group")
approx(debuffed_data.chance_to_hit, 70, "native melee hit chance uses 100 + effective accuracy - evasion")

local enraged = make_enemy(1, { claws, fireball })
enraged.extra_muls.damage_mult = 1.5
local enraged_data = ENEMY:analyze(enraged)
approx(enraged_data.damage_mult, 1.5, "effective damage multiplier should include attached buffs")
assert(enraged_data.damage == 9, "effective damage multiplier should affect calculated damage")
assert(enraged.last_mul_groups.damage_mult == "melee", "damage multiplier lookup should use the weapon group")

-- Native get_attack_info composition: trunc((damage + damage_add) * damage_type_mult * damage_mult).
local composite_weapon = make_weapon("ranged", nil, {
    damage = 10,
    shots = 2,
    opt_distance = 1,
    max_distance = 5,
}, "ranged", "slash")
local composite_enemy = make_enemy(1, { composite_weapon }, {}, { group = "demon", melee = 0 })
composite_enemy.extra_attributes.damage_add = 5
composite_enemy.extra_muls.damage_type_mult = 2
composite_enemy.extra_muls.damage_mult = 1.5
composite_enemy.extra_muls.shots_mod = 1.5
local composite_data = ENEMY:analyze(composite_enemy)
assert(composite_data.weapon_damage == 10, "selected weapon damage input should be isolated")
assert(composite_data.damage_add == 5, "effective damage_add should be included")
approx(composite_data.damage_type_mult, 2, "damage_type_mult should use the damage-type group")
approx(composite_data.damage_mult, 1.5, "damage_mult should use the weapon group")
assert(composite_data.damage == 45, "native damage composition should truncate after all three multipliers")
assert(composite_data.shots == 3, "native shots should truncate max(1, shots) * shots_mod")

local melee_shots = make_weapon("melee", "melee", { damage = 6, shots = 4 }, "melee", "slash")
local melee_shots_enemy = make_enemy(1, { melee_shots })
assert(ENEMY:analyze(melee_shots_enemy).shots == 1, "native melee attack_info keeps shots at one")

-- Native crit tiers from roll_damage: guaranteed floor(chance/100), fractional extra tier.
local tiers_50 = ENEMY:crit_level_distribution(50, 100)
assert(#tiers_50 == 2, "50% crit chance should have two tiers")
assert(tiers_50[1].level == 0 and tiers_50[2].level == 1, "50% crit chance tiers are 0 and 1")
approx(tiers_50[1].chance, 0.5, "non-crit chance")
approx(tiers_50[2].chance, 0.5, "crit chance")

local tiers_150 = ENEMY:crit_level_distribution(150, 50)
assert(#tiers_150 == 2, "150% crit chance should have two tiers")
assert(tiers_150[1].level == 1 and tiers_150[2].level == 2, "150% crit chance has guaranteed tier 1 plus 50% tier 2")
approx(tiers_150[1].chance, 0.5, "tier 1 chance")
approx(tiers_150[2].chance, 0.5, "tier 2 chance")

local tiers_100 = ENEMY:crit_level_distribution(100, 50)
assert(#tiers_100 == 1 and tiers_100[1].level == 1 and tiers_100[1].chance == 1,
    "100% crit chance is a guaranteed single crit tier")
local tiers_none = ENEMY:crit_level_distribution(50, 0)
assert(#tiers_none == 1 and tiers_none[1].level == 0 and tiers_none[1].chance == 1,
    "zero crit damage disables crits even with positive crit chance")
assert(ENEMY:crit_damage_for_level(10, 1, 50) == 15, "crit tier 1 with crit_damage 50 should truncate to 15")
assert(ENEMY:crit_damage_for_level(10, 2, 50) == 20, "crit tier 2 with crit_damage 50 should truncate to 20")

-- Native protection_info / calculate_damage ordering and rounding.
reset_player()
player.attributes.armor = { [1] = 2, slash = 2, pierce = -1, plasma = -1 }
player.attributes.resist = { slash = 20 }
player.extra_muls_group = { damage_mod = { slash = 1.5 } }
local slash_prot = ENEMY:protection_info("slash", false)
assert(slash_prot.armor == 4, "armor table base + typed entry should sum before armor_mult")
assert(slash_prot.resist == 20, "typed resist should be read")
approx(slash_prot.damage_mod, 1.5, "typed damage_mod multiplier should be applied")
assert(slash_prot.min_damage == 1, "default min_damage is one")
assert(ENEMY:calculate_damage(10, slash_prot) == 8,
    "mitigation order: subtract armor, ceil damage_mod, ceil resistance, then gate/min_damage")

player.attributes.resist = { slash = 30, melee = 20 }
local melee_slash_prot = ENEMY:protection_info("slash", true)
assert(melee_slash_prot.resist == 44, "melee resistance combines typed and melee resist with truncated product / 100")

player.attributes.armor = { [1] = 2 }
player.attributes.resist = {}
player.extra_muls_group = {}
local acid_prot = ENEMY:protection_info("acid", false)
assert(acid_prot.armor == 10, "acid armor_mult 5 multiplies raw armor")
assert(acid_prot.armor_damage == 3.0, "acid armor_damage metadata should be preserved")
assert(ENEMY:calculate_damage(15, acid_prot) == 5, "acid armor is applied before health damage")
local toxin_prot = ENEMY:protection_info("toxin", false)
assert(toxin_prot.armor == 0 and toxin_prot.min_damage == 0, "toxin bypasses armor and may be reduced to zero")
assert(ENEMY:calculate_damage(10, toxin_prot) == 10, "toxin armor_mult 0 should not subtract armor")
local fire_prot = ENEMY:protection_info("fire", false)
assert(fire_prot.min_damage == 0, "fire min_damage is zero")

local gate_prot = { damage_mod = 1.0, gate = 5, armor = 0, resist = 0, min_damage = 1 }
assert(ENEMY:calculate_damage(20, gate_prot) == 5, "positive gate caps damage")
assert(ENEMY:calculate_damage(3, gate_prot) == 3, "damage below gate is unchanged")
local floor_prot = { damage_mod = 1.0, gate = 0, armor = 10, resist = 0, min_damage = 3 }
assert(ENEMY:calculate_damage(5, floor_prot) == 3, "min_damage applies after armor/gate")
local immune_prot = { damage_mod = 1.0, gate = 0, armor = 0, resist = 100, min_damage = 1 }
assert(ENEMY:calculate_damage(10, immune_prot) == 0, "resist above 99 yields zero damage")

-- Degrading armor state scales equipped gear armor by current/max health before armor_mult.
reset_player()
player.attributes.armor = { [1] = 2, slash = 2 }
local armor_item = {
    attributes = { armor = { [1] = 2, slash = 2 }, health = 100 },
    health = { current = 50 },
    armor = { degrading = true },
}
armor_item.attribute = function(self, name, group)
    return stored_add(self, name, group)
end
player.get_slot = function(_, slot)
    if slot == "armor" then return armor_item end
    return nil
end
assert(ENEMY:armor_value("slash") == 2, "half-health degrading armor should scale its raw armor contribution to 2")
local degraded_prot = ENEMY:protection_info("slash", false)
assert(degraded_prot.armor == 2, "protection armor should use the degraded raw armor value")
armor_item.armor.degrading = false
assert(ENEMY:armor_value("slash") == 4, "non-degrading armor should keep full armor value at reduced health")
armor_item.armor.degrading = true
armor_item.health = nil
assert(ENEMY:armor_value("slash") == 4, "armor without a health component should use state 1.0")
player.get_slot = nil
reset_player()

-- Post-mitigation hit + crit distribution for a melee attack.
reset_player()
player.attributes.armor = { [1] = 2, slash = 2 }
local crit_weapon = make_weapon("melee", "melee", {
    damage = 10,
    crit_chance = 50,
    crit_damage = 100,
}, "melee", "slash")
local crit_enemy = make_enemy(1, { crit_weapon })
local crit_data = ENEMY:analyze(crit_enemy)
approx(crit_data.chance_to_hit, 100, "melee attack with no accuracy/evasion modifiers should always hit")
assert(#crit_data.outcomes == 2, "50% crit should produce non-crit and crit damage outcomes")
assert(crit_data.outcomes[1].damage == 6, "non-crit damage after slash armor 4 should be 6")
approx(crit_data.outcomes[1].chance, 0.5, "non-crit outcome probability")
assert(crit_data.outcomes[2].damage == 16, "crit tier 1 raw 20 minus armor 4 should be 16")
approx(crit_data.outcomes[2].chance, 0.5, "crit outcome probability")

-- Crit defence reduces crit chance before tiering.
player.attributes.crit_defence = 30
local crit_already_defended = ENEMY:analyze(crit_enemy)
player.attributes.crit_defence = nil
assert(crit_already_defended.crit_chance_after_defence == 20,
    "target crit_defence should subtract from effective crit chance")
local defended_tiers = crit_already_defended.outcomes
assert(#defended_tiers == 2, "defended crit chance 20 should still have a crit outcome")
approx(defended_tiers[1].chance, 0.8, "non-crit outcome with 20% crit")
approx(defended_tiers[2].chance, 0.2, "crit outcome with 20% crit")

-- Miss and crit outcomes combine as independent per-shot probabilities.
reset_player()
player.attributes.armor = { [1] = 2, slash = 2 }
player.attributes.evasion = 50
local mixed_data = ENEMY:analyze(crit_enemy)
approx(mixed_data.chance_to_hit, 50, "native melee chance with evasion 50")
assert(#mixed_data.outcomes == 3, "miss, non-crit, and crit outcomes should be present")
assert(mixed_data.outcomes[1].damage == 0, "miss outcome has zero damage")
approx(mixed_data.outcomes[1].chance, 0.5, "miss probability")
assert(mixed_data.outcomes[2].damage == 6, "non-crit outcome damage")
approx(mixed_data.outcomes[2].chance, 0.25, "non-crit outcome probability after hit chance")
assert(mixed_data.outcomes[3].damage == 16, "crit outcome damage")
approx(mixed_data.outcomes[3].chance, 0.25, "crit outcome probability after hit chance")

-- Native ranged hit factors: accuracy scaling, evasion cap, beam bypass, and max+1 cutoff.
reset_player()
player.attributes.evasion = 90
local ranged_acc_weapon = make_weapon("ranged", nil, {
    damage = 5,
    opt_distance = 4,
    max_distance = 8,
}, "ranged", "impact")
local ranged_acc_enemy = make_enemy(3, { ranged_acc_weapon }, { accuracy = 25 }, { group = "demon", melee = 0 })
local ranged_acc_data = ENEMY:analyze(ranged_acc_enemy)
approx(ranged_acc_data.chance_to_hit, 13, "100 * 1.0 range * 1.25 accuracy * 0.1 evasion rounds to 13")
assert(ranged_acc_data.chance_to_hit == 13, "native ranged chance uses round-nearest")

reset_player()
local max_weapon = make_weapon("ranged", nil, {
    damage = 5,
    opt_distance = 4,
    max_distance = 8,
}, "ranged", "impact")
local at_max_minus_one = make_enemy(8, { max_weapon }, { accuracy = 0 }, { group = "demon", melee = 0 })
approx(ENEMY:analyze(at_max_minus_one).chance_to_hit, 20,
    "at max_distance, range factor is (max+1-opt - (d-opt))/(max+1-opt) = 1/5")
local at_max_plus_one = make_enemy(9, { max_weapon }, { accuracy = 0 }, { group = "demon", melee = 0 })
assert(ENEMY:analyze(at_max_plus_one).chance_to_hit == 0, "distance >= max_distance + 1 yields zero chance")

reset_player()
local beam_weapon = make_weapon("ranged", "beam", {
    damage = 5,
    opt_distance = 4,
    max_distance = 8,
}, "ranged", "impact")
local beam_enemy = make_enemy(3, { beam_weapon }, { accuracy = 50 }, { group = "demon", melee = 0 })
local beam_data = ENEMY:analyze(beam_enemy)
approx(beam_data.chance_to_hit, 100, "native beam path uses accuracy factor 1.0 instead of 1 + accuracy/100")

reset_player()
local extreme_acc_weapon = make_weapon("ranged", nil, {
    damage = 5,
    opt_distance = 4,
    max_distance = 8,
}, "ranged", "impact")
local extreme_acc_enemy = make_enemy(2, { extreme_acc_weapon }, { accuracy = 100 }, { group = "demon", melee = 0 })
approx(ENEMY:analyze(extreme_acc_enemy).chance_to_hit, 100, "ranged chance clamps above 100")

-- Analyzer integration: per-shot native outcomes feed the total-damage odds.
ANALYZER.enemies = { crit_data }
ANALYZER.chances = {}
ANALYZER:create_chances()
assert(#ANALYZER.chances == 1, "one selected attack should add one shot chance entry")
ANALYZER:calculate_odds()
local odds_by_damage = {}
for _, odd in ipairs(ANALYZER.damage_odds) do
    odds_by_damage[odd.damage] = odd.odd
end
approx(odds_by_damage[6], 50, "analyzer should expose non-crit post-mitigation probability")
approx(odds_by_damage[16], 50, "analyzer should expose crit post-mitigation probability")

-- Armor depletion across sequential shots uses shared armor health state.
reset_player()
player.attributes.armor = { [1] = 2, slash = 2 }
local wear_item = {
    attributes = { armor = { [1] = 2, slash = 2 }, health = 100 },
    health = { current = 100 },
    armor = { degrading = true, permanent = false },
}
wear_item.attribute = function(self, name, group)
    return stored_add(self, name, group)
end
player.get_slot = function(_, slot)
    if slot == "armor" then return wear_item end
    return nil
end

local wear_weapon = make_weapon("ranged", nil, {
    damage = 10,
    shots = 3,
    opt_distance = 1,
    max_distance = 5,
    armor_damage = 3.0,
}, "ranged", "slash")
local wear_enemy = make_enemy(1, { wear_weapon }, {}, { group = "demon", melee = 0 })
local wear_data = ENEMY:analyze(wear_enemy)
approx(wear_data.chance_to_hit, 100, "armor depletion fixture should always hit")
approx(wear_data.armor_damage_multiplier, 3.0, "weapon armor_damage modifier should be captured")
assert(wear_data.outcomes[1].damage == 6, "first shot uses full slash armor 4")
ANALYZER.enemies = { wear_data }
ANALYZER.chances = {}
ANALYZER.armor_state = nil
ANALYZER:create_chances()
assert(#ANALYZER.chances == 3, "three-shot burst creates three sequential chances")
ANALYZER:calculate_odds()
assert(#ANALYZER.damage_odds == 1, "deterministic no-crit burst should have one total-damage outcome")
assert(ANALYZER.damage_odds[1].damage == 21,
    "armor depletion changes later shots: 6 + 7 + 8 = 21 health damage")
approx(ANALYZER.damage_odds[1].odd, 100, "total probability remains 100%")
assert(wear_item.health.current == 100, "model simulation must not mutate the live armor item health")

-- Non-permanent armor is marked destroyed at zero health; permanent armor remains at zero armor state.
local base_armor_state = ENEMY:initial_armor_state()
local broken_state = ENEMY:apply_armor_damage(base_armor_state, 100)
assert(broken_state.slots[1].health_current == 0, "armor damage reduces health to zero")
assert(broken_state.slots[1].alive == false, "non-permanent armor is destroyed at zero health")
wear_item.armor.permanent = true
local permanent_state = ENEMY:apply_armor_damage(ENEMY:initial_armor_state(), 100)
assert(permanent_state.slots[1].alive == true, "permanent armor survives zero health")
assert(ENEMY:armor_value_from_state("slash", permanent_state) == 0, "zero-health armor contributes no armor")

-- Armor-damage-zero damage type (punch) does not deplete armor across shots.
reset_player()
player.attributes.armor = { [1] = 2, slash = 2 }
wear_item.health.current = 100
wear_item.armor.permanent = false
wear_item.armor.degrading = true
player.get_slot = function(_, slot)
    if slot == "armor" then return wear_item end
    return nil
end
local punch_weapon = make_weapon("ranged", nil, {
    damage = 10,
    shots = 3,
    opt_distance = 1,
    max_distance = 5,
}, "ranged", "punch")
local punch_enemy = make_enemy(1, { punch_weapon }, {}, { group = "demon", melee = 0 })
local punch_data = ENEMY:analyze(punch_enemy)
ANALYZER.enemies = { punch_data }
ANALYZER.chances = {}
ANALYZER.armor_state = nil
ANALYZER:create_chances()
ANALYZER:calculate_odds()
assert(ANALYZER.damage_odds[1].damage == 24,
    "punch armor_damage 0 keeps armor 2 constant, so each shot deals 8 (total 24)")
assert(wear_item.health.current == 100, "punch does not degrade armor health in simulation")
player.get_slot = nil
reset_player()

-- Cover uses the Lua API's 0..1 fraction; hunker cover_mod increases effective cover.
reset_player()
current_cover = 0.5
ENEMY:initialize()
local cover_weapon = make_weapon("ranged", nil, {
    damage = 5,
    opt_distance = 4,
    max_distance = 8,
}, "ranged", "impact")
local cover_enemy = make_enemy(2, { cover_weapon }, { accuracy = 0 }, { group = "demon", melee = 0 })
approx(ENEMY:analyze(cover_enemy).chance_to_hit, 50, "0.5 cover fraction should halve ranged hit chance")
player.extra_attributes.cover_mod = 50
ENEMY:initialize()
approx(ENEMY:analyze(cover_enemy).chance_to_hit, 25,
    "hunker cover_mod 50 raises 0.5 cover to 0.75 effective cover")
current_cover = 0
reset_player()

-- Native spread>0 targeting scales both hit chance and base damage by range and cover entry factor.
reset_player()
current_cover = 0
ENEMY:initialize()
local shotgun_weapon = make_weapon("shotgun", nil, {
    damage = 40,
    spread = 3,
    opt_distance = 2,
    max_distance = 7,
}, "shotguns", "slash")
local shotgun_enemy = make_enemy(1, { shotgun_weapon }, {}, { group = "demon", melee = 0 })
local shotgun_data = ENEMY:analyze(shotgun_enemy)
assert(shotgun_data.is_shotgun, "effective spread > 0 selects the shotgun path")
assert(not shotgun_data.approximate, "shotgun uses the conservative direct-target cone assumption")
assert(shotgun_data.chance_to_hit == 100, "uncovered shotgun at optimal range has 100% targeting chance")
assert(shotgun_data.damage == 40, "uncovered shotgun at optimal range keeps base damage")
assert(#shotgun_data.outcomes == 1 and shotgun_data.outcomes[1].damage == 40,
    "shotgun base outcome equals scaled damage after mitigation")

local shotgun_far_enemy = make_enemy(4, { shotgun_weapon }, {}, { group = "demon", melee = 0 })
local shotgun_far = ENEMY:analyze(shotgun_far_enemy)
assert(shotgun_far.chance_to_hit == 66, "shotgun range factor 2/3 truncates hit chance to 66")
assert(shotgun_far.damage == 26, "shotgun range factor 2/3 truncates scaled base damage to 26")

current_cover = 0.5
ENEMY:initialize()
local shotgun_cover = ENEMY:analyze(shotgun_enemy)
assert(shotgun_cover.chance_to_hit == 75, "0.5 cover yields shotgun entry factor 1 - 0.5*0.5 = 0.75")
assert(shotgun_cover.damage == 30, "shotgun scaled damage uses same 0.75 entry factor")
assert(#shotgun_cover.outcomes == 2, "shotgun outcome includes miss and hit")
approx(shotgun_cover.outcomes[1].chance, 0.25, "shotgun miss probability")
assert(shotgun_cover.outcomes[1].damage == 0, "shotgun miss has zero damage")
approx(shotgun_cover.outcomes[2].chance, 0.75, "shotgun hit probability")
assert(shotgun_cover.outcomes[2].damage == 30, "shotgun hit damage is scaled and mitigated")
current_cover = 0
reset_player()

-- Normal explosive projectiles assume the player is directly hit; no area/splash cell enumeration is needed.
reset_player()
ENEMY:initialize()
local normal_explosive_weapon = make_weapon("ranged", nil, {
    damage = 30,
    explosion = 2,
    opt_distance = 4,
    max_distance = 8,
}, "explosives", "slash")
local normal_explosive_enemy = make_enemy(3, { normal_explosive_weapon }, {}, { group = "demon", melee = 0 })
local normal_explosive_data = ENEMY:analyze(normal_explosive_enemy)
assert(not normal_explosive_data.approximate and not normal_explosive_data.explosion_area_unmodeled,
    "normal explosive projectile assumes a direct hit instead of being marked approximate")
assert(normal_explosive_data.damage == 30, "normal explosive direct hit keeps composed weapon damage")

-- Newly attack-applied status risks from effective weapon slevel and target resistance.
reset_player()
player.attributes.resist = { toxin = 25 }
local status_weapon = make_weapon("ranged", "pistol", {
    damage = 5,
    opt_distance = 4,
    max_distance = 8,
    slevel = { toxin = 4, bleed = 2, ignite = 3, cold = 2 },
}, "pistols", "impact")
local status_enemy = make_enemy(2, { status_weapon }, { accuracy = 0 }, { group = "demon", melee = 0 })
local status_enemy_data = ENEMY:analyze(status_enemy)
local risk_ids = {}
for _, risk in ipairs(status_enemy_data.new_status_risks) do risk_ids[risk.id] = risk.amount end
assert(risk_ids.poisoned == 3, "toxin slevel 4 with toxin resist 25 yields 3 status amount")
assert(risk_ids.bleed == 2, "bleed slevel 2 yields bleed risk")
assert(risk_ids.burning == 3, "ignite slevel 3 yields burning risk")
assert(risk_ids.freeze and risk_ids.freeze > 0, "cold slevel yields freeze/chill risk")
reset_player()

-- Eligibility excludes friendly/pet entities and disabled/stunned enemies.
reset_player()
local eligible_enemy = make_enemy(2, { fireball }, {}, { group = "demon", melee = 0 })
assert(ENEMY:is_eligible(eligible_enemy), "ordinary hostile AI is eligible")
eligible_enemy.children.disabled = {}
assert(not ENEMY:is_eligible(eligible_enemy), "disabled child excludes enemy")
eligible_enemy.children.disabled = nil
eligible_enemy.children.stunned = {}
assert(not ENEMY:is_eligible(eligible_enemy), "stunned child excludes enemy")
eligible_enemy.children.stunned = nil
eligible_enemy.children.friendly = {}
assert(not ENEMY:is_eligible(eligible_enemy), "friendly child excludes enemy")
eligible_enemy.children.friendly = nil
eligible_enemy.data.ai.state = "pet"
assert(not ENEMY:is_eligible(eligible_enemy), "pet AI state excludes enemy")
eligible_enemy.data.ai.state = nil
eligible_enemy.data.disabled = true
assert(not ENEMY:is_eligible(eligible_enemy), "data.disabled excludes enemy")

-- Scripted known patterns are marked approximate; waiting/telegraph turns contribute no damage.
reset_player()
local mortar_weapon = make_weapon("mortar", "mortar", {
    damage = 25,
    min_distance = 2,
    opt_distance = 2,
    max_distance = 9,
}, "explosives", "slash")
local mortar_enemy = make_enemy(2, { mortar_weapon }, {}, { group = "demon", melee = 0, do_attack = "do_mortar_attack" })
local mortar_wait = ENEMY:analyze(mortar_enemy)
assert(mortar_wait.pattern == "mortar", "mortar callback should be detected")
assert(mortar_wait.scripted_wait, "mortar without stored target is a setup/wait turn")
assert(mortar_wait.approximate, "scripted mortar is marked approximate")
assert(mortar_wait.chance_to_hit == 0 and mortar_wait.damage == 0,
    "mortar setup turn contributes no immediate damage")

mortar_enemy.data.ai.mortar = { x = 1, y = 0 }
local mortar_fire = ENEMY:analyze(mortar_enemy)
assert(mortar_fire.pattern == "mortar" and not mortar_fire.scripted_wait, "stored mortar target fires next turn")
assert(mortar_fire.approximate, "firing mortar remains approximate")
approx(mortar_fire.chance_to_hit, 100, "unobstructed mortar at optimal range uses normal targeting approximation")
assert(mortar_fire.damage == 25, "mortar weapon damage should be modeled")

local dual_mortar_enemy = make_enemy(2, { mortar_weapon }, {},
    { group = "demon", melee = 0, do_attack = "do_dual_mortar_attack" })
dual_mortar_enemy.data.ai.mortar = { { x = 1, y = 0 }, { x = 2, y = 0 } }
local dual = ENEMY:analyze(dual_mortar_enemy)
assert(dual.pattern == "dual_mortar" and dual.approximate, "dual mortar pattern is approximate")
assert(dual.shots == 2, "dual mortar models two fired mortar targets")

local charged_weapon = make_weapon("beam", "beam", {
    damage = 40,
    accuracy = 25,
    min_distance = 2,
    opt_distance = 6,
    max_distance = 12,
}, "semi", "plasma")
local charged_enemy = make_enemy(3, { charged_weapon }, {},
    { group = "demon", melee = 0, do_attack = "do_charged_attack" })
local charged_wait = ENEMY:analyze(charged_enemy)
assert(charged_wait.pattern == "charged" and charged_wait.scripted_wait,
    "uncharged enemy waits instead of firing")
charged_enemy.data.ai.charged = true
local charged_fire = ENEMY:analyze(charged_enemy)
assert(charged_fire.pattern == "charged" and not charged_fire.scripted_wait,
    "charged enemy fires its ranged weapon next turn")
assert(charged_fire.damage == 40, "charged attack uses selected ranged weapon damage")

local unknown_enemy = make_enemy(2, { mortar_weapon }, {},
    { group = "demon", melee = 0, do_attack = "do_unknown_scripted_attack" })
local unknown = ENEMY:analyze(unknown_enemy)
assert(unknown.unsupported, "unknown scripted callback is marked unsupported")
assert(unknown.pattern == "unsupported:do_unknown_scripted_attack", "unsupported pattern is identified")
assert(unknown.chance_to_hit == 0 and unknown.damage == 0, "unsupported attack is excluded from exact damage")

-- Action-triggered self-destruct patterns are modeled conservatively as direct-hit explosions.
reset_player()
ENEMY:initialize()
local watcher_enemy = make_enemy(1, {}, {}, { group = "demon", state = "watcher_idle" })
watcher_enemy.data.is_watcher = true
local watcher_result = ENEMY:analyze(watcher_enemy)
assert(not watcher_result.unsupported and watcher_result.pattern == "watcher_self_destruct"
    and watcher_result.approximate, "watcher self-destruct is included as an approximate attack")
assert(watcher_result.chance_to_hit == 100 and watcher_result.damage == 40,
    "adjacent watcher self-destruct direct-hit explosion contributes its 40 damage")
local far_watcher_enemy = make_enemy(2, {}, {}, { group = "demon", state = "watcher_idle" })
far_watcher_enemy.data.is_watcher = true
local far_watcher_result = ENEMY:analyze(far_watcher_enemy)
assert(far_watcher_result.scripted_wait and far_watcher_result.damage == 0
    and far_watcher_result.chance_to_hit == 0,
    "watcher at distance >= 2 does not action-self-destruct")
world.get_id = function(_, entity) return entity.blueprint_id end
local fanatic_enemy = make_enemy(1, {}, {}, { group = "zombie", melee = 1 })
fanatic_enemy.blueprint_id = "fanatic1"
DIFFICULTY = 1
local fanatic_result = ENEMY:analyze(fanatic_enemy)
assert(not fanatic_result.unsupported and fanatic_result.pattern == "fanatic_self_destruct"
    and fanatic_result.approximate, "fanatic self-destruct is included as an approximate attack")
assert(fanatic_result.damage == 25, "fanatic self-destruct damage includes difficulty scaling (15 + 10*1)")
local far_fanatic_enemy = make_enemy(2, {}, {}, { group = "zombie", melee = 1 })
far_fanatic_enemy.blueprint_id = "fanatic1"
local far_fanatic_result = ENEMY:analyze(far_fanatic_enemy)
assert(far_fanatic_result.scripted_wait and far_fanatic_result.damage == 0,
    "distant fanatic without an armed countdown does not explode immediately")
far_fanatic_enemy.children.fanatic_attack = { attributes = { counter = 3 } }
local pending_fanatic = ENEMY:analyze(far_fanatic_enemy)
assert(pending_fanatic.scripted_wait and pending_fanatic.damage == 0,
    "fanatic countdown below the final second still waits")
far_fanatic_enemy.children.fanatic_attack.attributes.counter = 4
local ticking_fanatic = ENEMY:analyze(far_fanatic_enemy)
assert(not ticking_fanatic.scripted_wait and ticking_fanatic.damage == 25,
    "fanatic countdown reaching the 5 s trigger is included conservatively")
DIFFICULTY = nil
world.get_id = nil

-- All installed scripted do_attack callbacks are mapped to known approximate patterns.
local scripted_callbacks = {
    "boss_s2_attack", "cboss_do_attack", "do_charged_attack", "do_cryomancer_mortar_attack",
    "do_dual_mortar_attack", "do_mortar_attack", "sentry_attack", "sentry_launcher_attack",
    "tank_mech_do_attack",
}
for _, callback in ipairs(scripted_callbacks) do
    local scripted_enemy = make_enemy(2, { mortar_weapon }, {},
        { group = "demon", melee = 0, do_attack = callback })
    if callback == "do_charged_attack" then scripted_enemy.data.ai.charged = true end
    if callback == "sentry_launcher_attack" then scripted_enemy.data.ai.targeted = true end
    if callback == "boss_s2_attack" or callback == "tank_mech_do_attack" or callback == "cboss_do_attack" then
        scripted_enemy.data.ai.mortar = { { x = 1, y = 0 } }
    end
    local result = ENEMY:analyze(scripted_enemy)
    assert(not result.unsupported, "known callback must not be unsupported: " .. callback)
    assert(result.approximate, "known scripted callback must be approximate: " .. callback)
    assert(result.pattern ~= "normal", "known callback must map to a scripted pattern: " .. callback)
end

local launcher_enemy = make_enemy(2, { mortar_weapon }, {},
    { group = "demon", melee = 0, do_attack = "sentry_launcher_attack" })
local launcher_wait = ENEMY:analyze(launcher_enemy)
assert(launcher_wait.pattern == "sentry_launcher" and launcher_wait.scripted_wait,
    "sentry launcher without targeted coordinate waits/telegraphs")

-- Sentry weapons with empty clips wait/reload; boss respects deploying/tick setup states.
local empty_clip_weapon = make_weapon("ranged", nil, { damage = 6, shots = 3, opt_distance = 3, max_distance = 7 }, "auto", "impact")
empty_clip_weapon.clip = { count = 0 }
local sentry_reload_enemy = make_enemy(3, { empty_clip_weapon }, {}, { group = "security", melee = 0, do_attack = "sentry_attack" })
local sentry_reload = ENEMY:analyze(sentry_reload_enemy)
assert(sentry_reload.pattern == "sentry" and sentry_reload.scripted_wait,
    "empty clipping sentry weapon waits to reload instead of firing")

local boss_auto_weapon = make_weapon("ranged", "auto", { damage = 10, shots = 3, opt_distance = 5, max_distance = 11 }, "auto", "plasma")
local boss_enemy = make_enemy(5, { boss_auto_weapon }, {}, { group = "exalted", melee = 0, do_attack = "boss_s2_attack", tick = 1 })
local boss_auto = ENEMY:analyze(boss_enemy)
assert(boss_auto.pattern == "boss" and not boss_auto.scripted_wait, "boss fires auto weapon on non-setup tick")
assert(boss_auto.approximate, "boss scripted attack remains approximate")
boss_enemy.data.ai.tick = 0
assert(ENEMY:analyze(boss_enemy).scripted_wait, "boss tick 0 sets up mortar instead of firing")
boss_enemy.data.ai.tick = 1
boss_enemy.data.ai.deploying = 2
assert(ENEMY:analyze(boss_enemy).scripted_wait, "deploying boss waits without attacking")

-- Beam penetrating cover is approximated by clearing cover effect and marking the attack approximate.
reset_player()
current_cover = 0.5
ENEMY:initialize()
local beam_cover_weapon = make_weapon("beam", "beam", { damage = 5, opt_distance = 4, max_distance = 8 }, "semi", "plasma")
local beam_cover_enemy = make_enemy(2, { beam_cover_weapon }, { accuracy = 50 }, { group = "demon", melee = 0 })
local beam_cover = ENEMY:analyze(beam_cover_enemy)
approx(beam_cover.chance_to_hit, 100, "beam cover penetration ignores normal cover fraction")
assert(beam_cover.cover_penetration and not beam_cover.approximate,
    "beam conservatively uses direct beam damage with cover penetration")

-- Decoded explosion-area geometry: circle radius r + 0.5 and linear falloff for r > 1.
reset_player()
ENEMY:initialize()
approx(ENEMY:explosion_splash_factor({ x = 0, y = 0 }, 1), 1.0, "explosion center has full factor")
approx(ENEMY:explosion_splash_factor({ x = 1, y = 1 }, 1), 1.0, "radius 1 diagonal neighbor is inside (r+0.5)^2")
approx(ENEMY:explosion_splash_factor({ x = 2, y = 0 }, 1), 0.0, "radius 1 excludes cells at distance 2")
approx(ENEMY:explosion_splash_factor({ x = 2, y = 0 }, 2), 0.5, "radius 2 linear falloff (4-2)/4")
approx(ENEMY:explosion_splash_factor({ x = 0, y = 0 }, 2), 1.0, "explosion center keeps full factor for larger radius")
approx(ENEMY:explosion_splash_factor({ x = 3, y = 0 }, 2), 0.0, "radius 2 excludes cells outside 2.5 radius")
-- Decoded negative-radius branch: abs(radius) ring but centre cell excluded.
approx(ENEMY:explosion_splash_factor({ x = 0, y = 0 }, -1), 0.0, "negative radius excludes the centre cell")
approx(ENEMY:explosion_splash_factor({ x = 1, y = 0 }, -1), 1.0, "negative radius -1 includes the adjacent ring")
approx(ENEMY:explosion_splash_factor({ x = 2, y = 0 }, -2), 0.5, "negative radius -2 uses abs(radius) falloff")
approx(ENEMY:explosion_splash_factor({ x = 2, y = 0 }, 0), 0.0, "zero explosion radius has no area")
-- Native splash_mod scales the factor; target evasion rolls halves it.
approx(ENEMY:explosion_target_factor({ x = 2, y = 0 }, 2, 0.5), 0.25,
    "splash_mod 0.5 multiplies the geometric factor")
approx(ENEMY:explosion_evasion_chance(0), 0.0, "zero evasion has no explosion evasion chance")
approx(ENEMY:explosion_evasion_chance(50), 0.5, "evasion 50 gives a 50% explosion half-damage roll")
approx(ENEMY:explosion_evasion_chance(150), 1.0, "explosion evasion chance clamps at one")

-- Scripted mortar uses splash_mod and effective evasion as probability branches.
reset_player()
player.attributes.splash_mod = 0.5
player.attributes.evasion = 50
ENEMY:initialize()
local factor_mortar = make_weapon("mortar", "mortar", {
    damage = 25, explosion = 2, min_distance = 2, opt_distance = 2, max_distance = 9,
}, "explosives", "slash")
local factor_enemy = make_enemy(2, { factor_mortar }, {}, { group = "demon", melee = 0, do_attack = "do_mortar_attack" })
factor_enemy.data.ai.mortar = { x = 2, y = 0 }
local factor_result = ENEMY:analyze(factor_enemy)
approx(factor_result.splash_factor, 0.5, "direct-hit centre factor 1 * splash_mod 0.5 = 0.5")
approx(factor_result.splash_factor_evaded, 0.25, "evaded explosion factor is halved again")
approx(factor_result.explosion_evasion_chance, 0.5, "evasion chance is recorded for the outcome distribution")
assert(factor_result.damage == 12, "legacy damage field keeps the full-factor worst case (25 * 0.5 truncated)")
assert(#factor_result.outcomes == 2, "evasion creates full and halved explosion outcomes")
assert(factor_result.outcomes[1].damage == 6, "evaded explosion branch deals truncated 25 * 0.25 = 6")
approx(factor_result.outcomes[1].chance, 0.5, "halved branch probability matches evasion chance")
assert(factor_result.outcomes[2].damage == 12, "full explosion branch deals truncated 25 * 0.5 = 12")
approx(factor_result.outcomes[2].chance, 0.5, "full branch probability is 1 - evasion chance")
reset_player()
ENEMY:initialize()

-- Scripted mortar firing conservatively assumes a direct hit at the blast centre.
reset_player()
local explosive_mortar_weapon = make_weapon("mortar", "mortar", {
    damage = 25, explosion = 1, min_distance = 2, opt_distance = 2, max_distance = 9,
}, "explosives", "slash")
local explosive_enemy = make_enemy(2, { explosive_mortar_weapon }, {}, { group = "demon", melee = 0, do_attack = "do_mortar_attack" })
explosive_enemy.data.ai.mortar = { x = 1, y = 0 }
local explosive_hit = ENEMY:analyze(explosive_enemy)
approx(explosive_hit.splash_factor, 1.0, "adjacent mortar target splashes the player at radius 1")
assert(explosive_hit.chance_to_hit == 100 and explosive_hit.damage == 25,
    "radius-1 mortar splash applies full composed damage")
explosive_enemy.data.ai.mortar = { x = 2, y = 0 }
local explosive_out = ENEMY:analyze(explosive_enemy)
approx(explosive_out.splash_factor, 1.0, "direct-hit assumption ignores stored target offset")
assert(explosive_out.chance_to_hit == 100 and explosive_out.damage == 25,
    "mortar firing conservatively assumes direct hit at full damage")

local big_explosive_weapon = make_weapon("mortar", "mortar", {
    damage = 25, explosion = 2, min_distance = 2, opt_distance = 2, max_distance = 9,
}, "explosives", "slash")
local big_explosive_enemy = make_enemy(2, { big_explosive_weapon }, {}, { group = "demon", melee = 0, do_attack = "do_mortar_attack" })
big_explosive_enemy.data.ai.mortar = { x = 2, y = 0 }
local big_explosive_hit = ENEMY:analyze(big_explosive_enemy)
approx(big_explosive_hit.splash_factor, 1.0, "radius-2 mortar assumes direct hit at the blast centre")
assert(big_explosive_hit.damage == 25, "direct-hit explosion keeps full composed damage")

-- Tank/cboss do_attack fires the auto child; mortar volleys happen in the bulwarked state.
reset_player()
local tank_auto = make_weapon("tank_auto", "ranged", {
    damage = 5, shots = 2, opt_distance = 3, max_distance = 8,
}, "auto", "impact")
local tank_mortar = make_weapon("tank_mortar", "mortar", {
    damage = 25, explosion = 1, min_distance = 2, opt_distance = 2, max_distance = 9,
}, "explosives", "slash")
local tank_enemy = make_enemy(4, { tank_auto, tank_mortar }, {}, {
    group = "exalted", melee = 0, do_attack = "tank_mech_do_attack", state = "tank_mech_bulwarked", bulwark = 0,
})
tank_enemy.children.tank_mech_auto = tank_auto
tank_enemy.children.tank_mech_mortar = tank_mortar
local tank_setup = ENEMY:analyze(tank_enemy)
assert(tank_setup.pattern == "tank_mech_bulwarked" and tank_setup.scripted_wait,
    "bulwarked tank without mortar list waits/sets up")
tank_enemy.data.ai.mortar = { { x = 1, y = 0 }, { x = -1, y = 0 } }
local tank_volley = ENEMY:analyze(tank_enemy)
assert(tank_volley.pattern == "tank_mech_bulwarked" and not tank_volley.scripted_wait,
    "bulwarked tank with mortar list fires the volley")
assert(tank_volley.shots == 2 and tank_volley.damage == 25 and tank_volley.splash_factor == 1,
    "tank mortar volley uses #ai.mortar shots and radius-1 splash")
tank_enemy.data.ai.state = "hunt"
local tank_auto_fire = ENEMY:analyze(tank_enemy)
assert(tank_auto_fire.pattern == "tank_mech" and not tank_auto_fire.scripted_wait,
    "hunt tank do_attack fires the auto weapon even if a mortar list is present")
assert(tank_auto_fire.shots == 2 and tank_auto_fire.damage == 5,
    "tank auto weapon damage/shots are preserved")

local cboss_auto = make_weapon("cboss_auto", "ranged", {
    damage = 6, shots = 1, opt_distance = 3, max_distance = 8,
}, "auto", "impact")
local cboss_mortar = make_weapon("cboss_mortar", "mortar", {
    damage = 20, explosion = 1, min_distance = 2, opt_distance = 2, max_distance = 9,
}, "explosives", "slash")
local cboss_enemy = make_enemy(4, { cboss_auto, cboss_mortar }, {}, {
    group = "exalted", melee = 0, do_attack = "cboss_do_attack", state = "cboss_bulwarked", bulwark = 0,
})
cboss_enemy.children.cboss_auto = cboss_auto
cboss_enemy.children.cboss_mortar = cboss_mortar
assert(ENEMY:analyze(cboss_enemy).scripted_wait, "bulwarked cboss without mortar list waits")
cboss_enemy.data.ai.mortar = { { x = 0, y = 1 } }
local cboss_volley = ENEMY:analyze(cboss_enemy)
assert(cboss_volley.pattern == "cboss_bulwarked" and cboss_volley.shots == 1 and cboss_volley.damage == 20,
    "cboss bulwarked mortar volley is modeled")

-- Boss visibility/tick setup branch and mortar volley targeting.
reset_player()
local boss_auto_weapon = make_weapon("boss_auto", "auto", {
    damage = 10, shots = 3, opt_distance = 5, max_distance = 11,
}, "auto", "plasma")
local boss_mortar_weapon = make_weapon("boss_mortar", "mortar", {
    damage = 25, explosion = 1, min_distance = 2, opt_distance = 2, max_distance = 11,
}, "explosives", "slash")
local boss_visibility_enemy = make_enemy(5, { boss_auto_weapon, boss_mortar_weapon }, {}, {
    group = "exalted", melee = 0, do_attack = "boss_s2_attack", tick = 3, deploying = -1,
})
boss_visibility_enemy.children.boss_auto_weapon = boss_auto_weapon
boss_visibility_enemy.children.boss_mortar = boss_mortar_weapon
local visible = false
level.can_see_entity = function() return visible end
assert(ENEMY:analyze(boss_visibility_enemy).scripted_wait,
    "invisible boss tick 3 (mod 3 setup) waits instead of firing")
visible = true
local visible_boss_fire = ENEMY:analyze(boss_visibility_enemy)
assert(visible_boss_fire.pattern == "boss" and not visible_boss_fire.scripted_wait,
    "visible boss on non-setup tick fires auto weapon")
boss_visibility_enemy.data.ai.tick = 1
boss_visibility_enemy.data.ai.mortar = { { x = 1, y = 0 }, { x = 0, y = 1 } }
local boss_mortar_fire = ENEMY:analyze(boss_visibility_enemy)
assert(boss_mortar_fire.pattern == "boss_mortar" and boss_mortar_fire.shots == 2,
    "boss mortar list fires #ai.mortar shots")
assert(boss_mortar_fire.damage == 25 and boss_mortar_fire.splash_factor == 1,
    "boss mortar explosion radius 1 splashes adjacent target cell")
level.can_see_entity = nil

-- Deployed boss at distance 1 also fires boss_stomp as an extra approximate attack.
reset_player()
ENEMY:initialize()
local deployed_boss = make_enemy(1, { boss_auto_weapon }, { accuracy = 20 }, {
    group = "exalted", melee = 0, do_attack = "boss_s2_attack", tick = 1, deploying = -1,
    state = "boss_s2_attack",
})
deployed_boss.children.boss_auto_weapon = boss_auto_weapon
local deployed_data = ENEMY:analyze(deployed_boss)
assert(deployed_data.pattern == "boss" and not deployed_data.scripted_wait,
    "deployed boss still resolves its main scripted attack")
assert(#deployed_data.extra_attacks == 1, "deployed adjacent boss adds one boss_stomp extra attack")
local stomp_data = deployed_data.extra_attacks[1]
assert(stomp_data.pattern == "boss_stomp" and stomp_data.approximate and not stomp_data.unsupported,
    "boss_stomp is included as an approximate extra attack")
assert(stomp_data.chance_to_hit == 100 and stomp_data.damage == 100 and stomp_data.splash_factor == 1,
    "adjacent boss_stomp uses full 100 damage from the negative-radius ring")
ANALYZER.enemies = { deployed_data }
ANALYZER.chances = {}
ANALYZER.armor_state = nil
ANALYZER:create_chances()
assert(#ANALYZER.chances == deployed_data.shots + 1,
    "analyzer chances include the extra boss_stomp attack after the main attack")

local far_boss = make_enemy(2, { boss_auto_weapon }, { accuracy = 20 }, {
    group = "exalted", melee = 0, do_attack = "boss_s2_attack", tick = 1, deploying = -1,
    state = "boss_s2_attack",
})
far_boss.children.boss_auto_weapon = boss_auto_weapon
assert(#ENEMY:analyze(far_boss).extra_attacks == 0,
    "deployed boss at distance 2 does not add boss_stomp")

reset_player()
current_cover = 0
ENEMY:initialize()

print("enemy attack fixture tests: ok")
