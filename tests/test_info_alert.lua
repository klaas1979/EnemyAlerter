-- Run with: lua tests/test_info_alert.lua
-- @ref LLP 0001#desired-outcome — the suppressed callback must not issue another alert UI call.
-- @ref LLP 0000.002#display-mode-off-switch-and-short-mode-relevance — display modes, aggregation, and compact relevance.

local cleared = {}
local alerts = {}
function ivec2(x, y) return { x = x, y = y } end
ui = {
    alert_clear = function(_, id)
        cleared[#cleared + 1] = id
    end,
    alert = function(_, settings)
        alerts[#alerts + 1] = settings
    end,
}

dofile("EnemyAlerter/info_alert.lua")

INFO_ALERT:suppress_for_current_action()
assert(INFO_ALERT.suppress_next_show, "menu callback should suppress the pending info alert")
assert(cleared[1] == INFO_ALERT.id, "suppression should clear the already visible info alert")

INFO_ALERT:show()
assert(not INFO_ALERT.suppress_next_show, "suppression should be consumed by the next show attempt")
assert(#cleared == 1, "suppressed show must not issue another UI operation")
assert(#alerts == 0, "suppressed show must not open the info alert")

local function make_analyzer()
    return {
        damage_odds = {},
        enemies = {},
        health_current = 100,
        status_summary = nil,
        unsupported_count = 0,
        visible_enemies = function() return 1 end,
        prev_visible_enemies = function() return 1 end,
        will_level_up = function() return false end,
    }
end

local analyzer = make_analyzer()
CONFIG = {
    threat_display_mode = "detailed",
    show_enemy_cth = true,
    show_status_warning = false,
}
INFO_ALERT.analyzer = analyzer
INFO_ALERT.config = CONFIG
alerts = {}
INFO_ALERT.rounds_shown = 0

-- Detailed mode sums all bands in a health category, shows current-health HP ranges,
-- puts DIE in the body, and marks only categories containing approximate damage.
analyzer.damage_odds = {
    { odd = 10, damage = 20, approx = false },
    { odd = 5, damage = 15, approx = false },
    { odd = 20, damage = 80, approx = false },
    { odd = 8, damage = 90, approx = false },
    { odd = 12, damage = 100, approx = true },
    { odd = 3, damage = 120, approx = false },
}
INFO_ALERT:show()
assert(#alerts == 1, "detailed enemy alert shown")
assert(alerts[1].title == "{R1} Enemies", "detailed title contains visible enemy count")
local detailed = alerts[1].content
assert(detailed:find("{RDIE} ~15% (100+ HP)", 1, true),
    "DIE sums lethal bands, keeps approximate marker, and shows HP range")
assert(detailed:find("{Y3/4} 28% (75-99 HP)", 1, true),
    "3/4 sums all matching bands and shows HP range")
assert(detailed:find("/10 15% (10-24 HP)", 1, true),
    "/10 sums all matching bands and shows HP range")
assert(not detailed:find("3/4 20%", 1, true),
    "a single band is not shown instead of the category sum")

-- Compact mode hides irrelevant <1/10-only damage and then renders at most two lines.
CONFIG.threat_display_mode = "compact"
alerts = {}
analyzer.damage_odds = { { odd = 50, damage = 4, approx = false } }
INFO_ALERT:show()
assert(#alerts == 0, "compact mode hides irrelevant below-10%-health damage")

analyzer.damage_odds = {
    { odd = 20, damage = 80, approx = false },
    { odd = 10, damage = 55, approx = false },
    { odd = 5, damage = 30, approx = false },
    { odd = 2, damage = 12, approx = false },
    { odd = 1, damage = 3, approx = false },
}
alerts = {}
INFO_ALERT.rounds_shown = 0
INFO_ALERT:show()
assert(#alerts == 1, "compact mode shows relevant damage")
assert(alerts[1].title == "{R1} En.", "compact title omits DIE when death chance is zero")
assert(alerts[1].content == "3/4 20% · 1/2 10%\n1/4 5% · /10 2% · <1/10 1%",
    "compact body uses two two-category lines with <1/10 remainder")

-- Any positive death probability is relevant, even below 1%; compact shows it in the title.
analyzer.damage_odds = { { odd = 0.4, damage = 100, approx = true } }
alerts = {}
INFO_ALERT.rounds_shown = 0
INFO_ALERT:show()
assert(#alerts == 1, "positive death probability is always relevant in compact mode")
assert(alerts[1].title == "{R1} En. · DIE ~<1%", "compact title shows approximate sub-1% DIE chance")
assert(alerts[1].content == "", "DIE-only compact alert has no extra body line")

-- Off hides enemy output; Auto uses detailed initially and compact after rounds_shown > 3.
CONFIG.threat_display_mode = "off"
alerts = {}
analyzer.damage_odds = { { odd = 100, damage = 100, approx = false } }
INFO_ALERT.rounds_shown = 0
INFO_ALERT:show()
assert(#alerts == 0, "off mode hides enemy threat display")

-- Unsupported enemy attacks stay hidden whenever enemy output is hidden, including Off
-- or compact suppression with only status lines remaining.
CONFIG.show_status_warning = true
analyzer.status_summary = { has_active = true, line = "Status: ~10 Burn" }
analyzer.unsupported_count = 1
CONFIG.threat_display_mode = "off"
alerts = {}
INFO_ALERT:show()
assert(#alerts == 1 and alerts[1].title == "Status", "off mode still shows status-only alert")
assert(not alerts[1].content:find("Unsupported attack(s):", 1, true),
    "off/status-only alert does not show unsupported enemy attack count")

CONFIG.threat_display_mode = "compact"
analyzer.damage_odds = { { odd = 50, damage = 4, approx = false } }
alerts = {}
INFO_ALERT:show()
assert(#alerts == 1 and alerts[1].title == "Status", "compact irrelevant enemy output falls back to status-only")
assert(not alerts[1].content:find("Unsupported attack(s):", 1, true),
    "compact-suppressed status-only alert does not show unsupported enemy attack count")
analyzer.status_summary = nil
analyzer.unsupported_count = 0
CONFIG.show_status_warning = false

CONFIG.threat_display_mode = "auto"
alerts = {}
analyzer.damage_odds = { { odd = 100, damage = 20, approx = false } }
INFO_ALERT.rounds_shown = 0
INFO_ALERT:show()
assert(#alerts == 1 and alerts[1].title == "{R1} Enemies",
    "auto mode starts with detailed title")
alerts = {}
INFO_ALERT.rounds_shown = 4
INFO_ALERT:show()
assert(#alerts == 1 and alerts[1].title == "{R1} En.",
    "auto mode switches to compact display after rounds_shown > 3")

print("info alert suppression and display tests: ok")
