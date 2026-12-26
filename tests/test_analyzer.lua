-- Run with: lua tests/test_analyzer.lua
-- @ref LLP 0002#validation-approach — deterministic probability and level-up guard vectors.
-- @ref LLP 0002.000#validation-contract — exercise the model's probability boundary cases.
LOGGER = {
    debug = function() end,
    trace = function() end,
}

-- Keep these tests independent of the game's native Lua formatter.
string.format = function() return "" end

dofile("EnemyAlerter/analyzer.lua")

local function approx(actual, expected, message)
    assert(math.abs(actual - expected) < 0.000001,
        (message or "probability mismatch") .. ": expected " .. expected .. ", got " .. actual)
end

local function probability_for(damage)
    for _, outcome in ipairs(ANALYZER.damage_odds) do
        if outcome.damage == damage then return outcome.odd / 100 end
    end
    return 0
end

ANALYZER.chances = {
    { chance_to_hit = 50, damage = 10 },
    { chance_to_hit = 50, damage = 10 },
}
ANALYZER:calculate_odds()
approx(probability_for(10), 0.5, "one of two equal shots hits")
approx(probability_for(20), 0.25, "both equal shots hit")

ANALYZER.chances = {
    { chance_to_hit = 0, damage = 10 },
    { chance_to_hit = 100, damage = 4 },
}
ANALYZER:calculate_odds()
approx(probability_for(4), 1, "certain hit with an impossible shot")
approx(probability_for(10), 0, "zero chance is clamped")

ANALYZER.chances = {
    { chance_to_hit = 150, damage = 3 },
}
ANALYZER:calculate_odds()
approx(probability_for(3), 1, "chance above 100 percent is clamped")

ANALYZER.chances = {}
ANALYZER:calculate_odds()
assert(#ANALYZER.damage_odds == 0, "no attacks must produce no positive-damage outcome")

-- @ref LLP 0002.000#native-critical-resolution — convolve per-shot hit/crit/mitigation outcomes including zero.
ANALYZER.chances = {
    { outcomes = {
        { chance = 0.5, damage = 0 },
        { chance = 0.25, damage = 6 },
        { chance = 0.25, damage = 16 },
    } },
}
ANALYZER:calculate_odds()
approx(probability_for(6), 0.25, "non-crit post-mitigation outcome probability")
approx(probability_for(16), 0.25, "crit post-mitigation outcome probability")
approx(probability_for(0), 0, "zero-damage outcome is excluded from positive damage_odds")

ANALYZER.chances = {
    { outcomes = { { chance = 0.5, damage = 0 }, { chance = 0.5, damage = 10 } } },
    { outcomes = { { chance = 0.5, damage = 0 }, { chance = 0.5, damage = 10 } } },
}
ANALYZER:calculate_odds()
approx(probability_for(10), 0.5, "one of two equal weighted outcomes")
approx(probability_for(20), 0.25, "both equal weighted outcomes")

-- Approximate marker is tracked per damage band: an approximate shot that misses
-- does not taint bands produced by exact damage.
ANALYZER.chances = {
    { chance_to_hit = 50, damage = 5, enemy_data = { approximate = true } },
    { chance_to_hit = 100, damage = 7, enemy_data = { approximate = false } },
}
ANALYZER:calculate_odds()
local approx_by_damage = {}
for _, odd in ipairs(ANALYZER.damage_odds) do
    approx_by_damage[odd.damage] = odd.approx
end
assert(approx_by_damage[7] == false, "exact-only band stays unmarked when approximate shot misses")
assert(approx_by_damage[12] == true, "band containing approximate damage is marked")
approx(probability_for(7), 0.5, "exact-only band probability")
approx(probability_for(12), 0.5, "approximate-damage band probability")

ANALYZER.prev_xp = 0
ANALYZER.current_xp = 99
ANALYZER.prev_progression_multiplier = 0.5
ANALYZER.progression_multiplier = 0.5
assert(not ANALYZER:will_level_up(), "do not predict a level-up below the scaled threshold")
ANALYZER.current_xp = 100
assert(ANALYZER:will_level_up(), "predict a level-up at the scaled Haste threshold")

ANALYZER.prev_xp = 0
ANALYZER.current_xp = 299
ANALYZER.prev_progression_multiplier = 1.5
ANALYZER.progression_multiplier = 1.5
assert(not ANALYZER:will_level_up(), "do not predict below the higher progression threshold")
ANALYZER.current_xp = 300
assert(ANALYZER:will_level_up(), "predict at the higher progression threshold")

print("analyzer regression tests: ok")
