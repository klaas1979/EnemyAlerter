-- Run with: lua tests/test_info_alert.lua
-- @ref LLP 0001#desired-outcome — the suppressed callback must not issue another alert UI call.
local cleared = {}
local alerts = 0
ui = {
    alert_clear = function(_, id)
        cleared[#cleared + 1] = id
    end,
    alert = function()
        alerts = alerts + 1
    end,
}

dofile("EnemyAlerter/info_alert.lua")

INFO_ALERT:suppress_for_current_action()
assert(INFO_ALERT.suppress_next_show, "menu callback should suppress the pending info alert")
assert(cleared[1] == INFO_ALERT.id, "suppression should clear the already visible info alert")

INFO_ALERT:show()
assert(not INFO_ALERT.suppress_next_show, "suppression should be consumed by the next show attempt")
assert(#cleared == 1, "suppressed show must not issue another UI operation")
assert(alerts == 0, "suppressed show must not open the info alert")

print("info alert suppression tests: ok")
