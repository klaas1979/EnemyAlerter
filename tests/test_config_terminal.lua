-- Run with: lua tests/test_config_terminal.lua
-- @ref LLP 0000.002#display-mode-off-switch-and-short-mode-relevance — terminal configuration exposes mode selection.
-- @ref LLP 0000.000#enemy-information — configuration terminal keeps status warnings independent.

LOGGER = {
    trace = function() end,
    debug = function() end,
    info = function() end,
    error = function() end,
}

nova = {
    require = function() end,
}

function register_blueprint(name)
    return function(definition)
        return definition
    end
end

function coord(x, y) return { x = x, y = y } end

LEVELMAP = { create_map = function() return "" end }
CPIOD_LOG = { description = function() return "" end }

world = {
    hash = function(_, value) return value end,
}

local captured = nil
ui = {
    terminal = function(_, config, entity, list)
        captured = { config = config, entity = entity, list = list }
    end,
}

dofile("EnemyAlerter/config.lua")

local config = CONFIG
local entity = {}

local function option_by_id(list, id)
    for _, option in ipairs(list) do
        if option.id == id then return option end
    end
    return nil
end

assert(CONFIG.threat_display_mode == "auto", "default threat display mode is auto")
EA_TERMINAL:show(config, entity, EA_SETTINGS)
assert(captured, "main configuration terminal opened")
local display_entry = option_by_id(captured.list, "enemy_info_config")
assert(display_entry and display_entry.name == "Enemy threat display",
    "main terminal lists the enemy threat display settings")
assert(display_entry.desc:find("Off/Auto/Compact/Detailed", 1, true),
    "terminal description mentions all display modes")

EA_TERMINAL:activate_option(config, entity, world:hash("enemy_info_config"))
assert(captured, "enemy threat display submenu opened")
local mode_ids = {
    "threat_mode_off", "threat_mode_auto", "threat_mode_compact", "threat_mode_detailed",
}
for _, id in ipairs(mode_ids) do
    assert(option_by_id(captured.list, id), "terminal submenu missing mode option " .. id)
end

EA_TERMINAL:activate_option(config, entity, world:hash("threat_mode_compact"))
assert(CONFIG.threat_display_mode == "compact" and CONFIG.show_enemy_cth == true,
    "selecting Compact mode updates config and keeps enemy info enabled")
EA_TERMINAL:activate_option(config, entity, world:hash("threat_mode_off"))
assert(CONFIG.threat_display_mode == "off" and CONFIG.show_enemy_cth == false,
    "selecting Off mode updates config and disables enemy info")
EA_TERMINAL:activate_option(config, entity, world:hash("threat_mode_detailed"))
assert(CONFIG.threat_display_mode == "detailed" and CONFIG.show_enemy_cth == true,
    "selecting Detailed mode updates config")
EA_TERMINAL:activate_option(config, entity, world:hash("threat_mode_auto"))
assert(CONFIG.threat_display_mode == "auto" and CONFIG.show_enemy_cth == true,
    "selecting Auto mode restores default mode")
assert(CONFIG.show_status_warning == true,
    "status warning setting remains independent of threat display mode")

print("configuration terminal threat display tests: ok")
