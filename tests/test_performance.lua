-- Run with: lua tests/test_performance.lua
-- @ref LLP 0002.000#probability-and-performance-contract — Lua-model benchmark and probability mass guard.

LOGGER = {
    debug = function() end,
    trace = function() end,
}

dofile("EnemyAlerter/analyzer.lua")

local function approx(actual, expected, message)
    assert(math.abs(actual - expected) < 0.000001,
        (message or "value mismatch") .. ": expected " .. expected .. ", got " .. actual)
end

local shots = {}
local shot_count = 40
local miss_probability = 0.2
local zero_probability = 1.0
for _ = 1, shot_count do
    table.insert(shots, {
        outcomes = {
            { damage = 0, chance = miss_probability },
            { damage = 5, chance = 0.5 },
            { damage = 12, chance = 0.3 },
        },
    })
    zero_probability = zero_probability * miss_probability
end

ANALYZER.chances = shots
local start_clock = os.clock()
ANALYZER:calculate_odds()
local elapsed = os.clock() - start_clock

local positive_mass = 0
for _, odd in ipairs(ANALYZER.damage_odds) do
    positive_mass = positive_mass + odd.odd / 100
end
approx(positive_mass, 1 - zero_probability, "40-shot sparse convolution preserves total probability mass")
assert(#ANALYZER.damage_odds > 0, "benchmark should produce positive damage bands")
assert(elapsed < 2.0, "40-shot Lua model convolution should stay within generous model budget: " .. elapsed .. "s")

print(string.format("analyzer performance model tests: ok (%d shots, %d bands, %.4fs)",
    shot_count, #ANALYZER.damage_odds, elapsed))
