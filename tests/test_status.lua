-- Run with: lua tests/test_status.lua
-- @ref LLP 0002.000#status-effect-estimation — active/new status model and info-alert lines.
-- @ref LLP 0002.000#status-timer-contract — one DOT tick per normal 1 s action window.

LOGGER = {
    debug = function() end,
    trace = function() end,
}

world = {
    hash = function(_, value) return value end,
}

-- Identity mitigation keeps status tick arithmetic isolated; mitigation itself is covered in test_enemy.
ENEMY = {
    protection_info = function() return {} end,
    calculate_damage = function(_, damage) return damage end,
    damage_type_definition = function(_, damage_type)
        if damage_type == "acid" then return { armor_damage = 3.0, min_damage = 1, armor_mult = 5.0 } end
        if damage_type == "fire" then return { armor_damage = 1.0, min_damage = 0, armor_mult = 1.0 } end
        return { armor_damage = 0.0, min_damage = 0, armor_mult = 0.0 }
    end,
    apply_armor_damage = function(_, state, amount)
        local copy = { slots = {} }
        for _, slot in ipairs(state.slots or {}) do
            local new_slot = {}
            for k, v in pairs(slot) do new_slot[k] = v end
            if new_slot.health_current then
                new_slot.health_current = math.max(0, new_slot.health_current - amount)
            end
            table.insert(copy.slots, new_slot)
        end
        copy.last_damage = amount
        return copy
    end,
}

dofile("EnemyAlerter/status.lua")

local children = {}
local player = {
    attributes = { resist = { bleed = 50, toxin = 0, ignite = 0, acid = 0 } },
    child = function(_, id) return children[id] end,
}

local function approx(actual, expected, message)
    assert(math.abs(actual - expected) < 0.000001,
        (message or "value mismatch") .. ": expected " .. expected .. ", got " .. actual)
end

-- Active DOT ticks, resistance decay, burning cap, acid, and control statuses.
children = {
    bleed = { attributes = { amount = 10 } },
    poisoned = { attributes = { amount = 10 } },
    burning = { attributes = { amount = 60, rmod = 0 } },
    acided = { attributes = { amount = 5 } },
    freeze = {},
    disrupted = {},
    disabled = {},
}
local summary = STATUS:analyze(player, {
    { new_status_risks = { { id = "bleed", name = "Bleed" }, { id = "disrupted", name = "Disrupt" } } },
})
approx(summary.entries[1].damage, 10, "poison ticks once per second in a 1000 ms window")
approx(summary.entries[1].ticks, 1, "poison has one approximate tick in a 1000 ms window")
approx(summary.entries[2].damage, 50, "burning caps at 50 and ticks once per second in a 1000 ms window")
approx(summary.entries[2].ticks, 1, "burning has one approximate tick in a 1000 ms window")
approx(summary.entries[3].damage, 5, "acid ticks once per second in a 1000 ms window")
approx(summary.entries[3].ticks, 1, "acid has one approximate tick in a 1000 ms window")
approx(summary.tick_damage, 65, "burning removes bleed from the active status estimate")
assert(summary.has_active, "active statuses present")
assert(summary.has_new, "new status risks present")
assert(summary.line == "Status: ~65 Poison, Burn, Acid, Disrupt, Disable",
    "burning removes bleed/freeze from the active status summary line")
assert(not summary.active_ids.bleed and not summary.active_ids.freeze,
    "burning tick destroys active bleed and freeze children")
assert(summary.new_line == "New: Bleed, Disrupt", "new status risk is shown separately")

-- Longer window: bleed interval 3 s -> 1 tick; poison interval 1 s -> 3 ticks with 1 decay/tick.
STATUS.window_ms = 3000
children = {
    bleed = { attributes = { amount = 10 } },
    poisoned = { attributes = { amount = 10 } },
}
local six = STATUS:analyze(player, nil)
approx(six.entries[1].damage, 10, "bleed 3 s window still estimates one tick (phase approximate)")
approx(six.entries[2].damage, 27, "poisoned 3 s window ticks 10, 9, 8 (max-1 decay each tick)")
STATUS.window_ms = 1000

-- Burning uses ignite resist minus rmod for decay, while tick damage still uses capped current amount.
children = { burning = { attributes = { amount = 60, rmod = 0 } } }
player.attributes.resist.ignite = 100
local burn = STATUS:analyze(player, nil)
approx(burn.entries[1].damage, 50, "burning still ticks current capped damage before expiring")
children = {}

-- Poison/bleed at 100% resist produce no tick damage but remain active status names.
player.attributes.resist.bleed = 100
player.attributes.resist.toxin = 100
children = { bleed = { attributes = { amount = 10 } }, poisoned = { attributes = { amount = 10 } } }
local immune = STATUS:analyze(player, nil)
approx(immune.tick_damage, 0, "100% status resistance blocks bleed/poison tick damage")
assert(immune.has_active and immune.line == "Status: ~0 Bleed, Poison",
    "immune statuses remain listed with ~0 estimate")

-- Status ticks deplete armor through the shared damage_armor path (acid armor_damage 3, fire 1).
children = { acided = { attributes = { amount = 5 } }, burning = { attributes = { amount = 4, rmod = 0 } } }
player.attributes.resist.acid = 0
player.attributes.resist.ignite = 0
local armor_state_in = { slots = { { name = "armor", health_current = 100, health_max = 100 } } }
local with_armor = STATUS:analyze(player, nil, armor_state_in)
assert(with_armor.entries[2].armor_damage == 15, "acided one tick armor_damage 5 * 3 = 15")
assert(with_armor.entries[1].armor_damage == 4, "burning one tick armor_damage 4 * 1 = 4")
assert(with_armor.armor_damage == 19, "status armor depletion sums active tick armor damage")
assert(with_armor.armor_state_after.slots[1].health_current == 81,
    "armor_state_after reflects sequential status tick armor depletion")

-- Without burning, bleed/freeze remain active; adding burning removes both from the tick estimate.
children = { bleed = { attributes = { amount = 10 } }, freeze = {} }
player.attributes.resist.bleed = 0
local no_burn = STATUS:analyze(player, nil)
assert(no_burn.active_ids.bleed and no_burn.active_ids.freeze,
    "bleed and freeze remain active without burning")
approx(no_burn.tick_damage, 10, "bleed ticks when no burning is active")
children = {
    bleed = { attributes = { amount = 10 } },
    burning = { attributes = { amount = 4, rmod = 0 } },
    freeze = {},
}
local burned = STATUS:analyze(player, nil)
assert(burned.active_ids.burning and not burned.active_ids.bleed and not burned.active_ids.freeze,
    "burning removes active bleed and freeze")
approx(burned.tick_damage, 4, "removed bleed no longer contributes tick damage")
assert(burned.line == "Status: ~4 Burn", "burning-only summary lists only Burn")
children = {}

-- Info-alert presentation: status-only output, enemy-info disabled, separate new-risk line, level-up guard.
local alerts = {}
ui = {
    alert_clear = function() end,
    alert = function(_, settings) alerts[#alerts + 1] = settings end,
}
function ivec2(x, y) return { x = x, y = y } end
dofile("EnemyAlerter/info_alert.lua")

local analyzer = {
    damage_odds = {},
    enemies = {},
    health_current = 100,
    status_summary = summary,
    visible_enemies = function() return 0 end,
    prev_visible_enemies = function() return 0 end,
    will_level_up = function() return false end,
}
CONFIG = { show_enemy_cth = false, show_status_warning = true }
INFO_ALERT.analyzer = analyzer
INFO_ALERT.config = CONFIG
INFO_ALERT:show()
assert(#alerts == 1, "status lines can activate info alert with zero enemies and enemy info disabled")
assert(alerts[1].title == "Status", "status-only alert uses Status title")
assert(alerts[1].content == summary.line .. "\n" .. summary.new_line,
    "status-only alert contains active line and separate new-risk line")
assert(alerts[1].content:find("~65", 1, true), "approximate status damage carries ~ marker")
assert(alerts[1].content:find("Poison, Burn, Acid, Disrupt, Disable", 1, true),
    "status names are compact and omit burn-removed states")

analyzer.unsupported_count = 1
alerts = {}
INFO_ALERT:show()
assert(#alerts == 1 and not alerts[1].content:find("Unsupported attack(s):", 1, true),
    "status-only alert does not append unsupported enemy attack count")
analyzer.unsupported_count = 0

CONFIG.show_status_warning = false
INFO_ALERT:show()
assert(#alerts == 1, "disabled status warning suppresses status-only alert")

CONFIG.show_status_warning = true
analyzer.will_level_up = function() return true end
INFO_ALERT:show()
assert(#alerts == 1, "level-up guard suppresses all info-alert displays including status")
analyzer.will_level_up = function() return false end

-- Enemy info visible: existing odds lines precede appended status lines.
-- @ref LLP 0000.002#current-display-contract — status/new/unsupported lines append after damage lines.
alerts = {}
analyzer.visible_enemies = function() return 1 end
analyzer.prev_visible_enemies = function() return 1 end
analyzer.damage_odds = { { odd = 50, damage = 4, approx = true } }
analyzer.unsupported_count = 1
CONFIG.show_enemy_cth = true
INFO_ALERT.rounds_shown = 0
INFO_ALERT:show()
assert(#alerts == 1, "combined enemy/status alert shown")
assert(alerts[1].title:find("1", 1, true), "enemy title retained when enemy info is shown")
assert(alerts[1].content:find("<1/10 ~50% (1-9 HP)", 1, true), "approximate damage band is marked with ~")
assert(alerts[1].content:find("Status: ~65", 1, true), "status summary appended to enemy odds")
assert(alerts[1].content:find("New: Bleed, Disrupt", 1, true), "new status line appended separately")
assert(alerts[1].content:find("Unsupported attack(s): 1", 1, true), "unsupported attack count is surfaced")

print("status model and info alert tests: ok")
