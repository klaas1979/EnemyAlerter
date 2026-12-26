-- Run with: lua tests/test_config_terminal.lua
-- @ref LLP 0000.002#display-mode-off-switch-and-short-mode-relevance — terminal configuration exposes mode selection.
-- @ref LLP 0000.000#enemy-information — configuration terminal keeps status warnings independent.
-- @ref LLP 0000.001#requirements — configuration settings persist in the saved config entity and show installed version.

LOGGER = {
    trace = function() end,
    debug = function() end,
    info = function() end,
    error = function() end,
}

nova = {
    require = function() end,
}

local blueprints = {}
function register_blueprint(name)
    return function(definition)
        blueprints[name] = definition
        return definition
    end
end

function coord(x, y) return { x = x, y = y } end

LEVELMAP = { create_map = function() return "" end }
CPIOD_LOG = { description = function() return "" end }

local captured = nil
ui = {
    terminal = function(_, config, entity, list)
        captured = { config = config, entity = entity, list = list }
    end,
}

dofile("EnemyAlerter/meta.lua")
dofile("EnemyAlerter/config.lua")

local config = CONFIG
local config_entity = {
    attributes = {
        map_downloaded = -1,
        threat_display_mode = -1,
        show_status_warning = -1,
        show_rushing_alert = -1,
        warn_flaming_movement = -1,
        warn_toxic_movement = -1,
    },
}
local player_entity = {
    child = function(_, id)
        if id == "enemy_alerter_config" then return config_entity end
        return nil
    end,
}
world = {
    hash = function(_, value) return value end,
    get_player = function() return player_entity end,
}

local function option_by_id(list, id)
    for _, option in ipairs(list) do
        if option.id == id then return option end
    end
    return nil
end

assert(meta and meta.version and meta.version ~= "",
    "meta.lua exposes the installed mod version")
assert(CONFIG.threat_display_mode == "auto", "default threat display mode is auto")
assert(blueprints["enemy_alerter_config"].attributes.threat_display_mode == -1,
    "persistent threat mode starts unknown in the config entity blueprint")
assert(blueprints["enemy_alerter_config"].attributes.show_status_warning == -1,
    "persistent status toggle starts unknown in the config entity blueprint")

EA_TERMINAL:show(config_entity, player_entity, EA_SETTINGS)
assert(captured, "main configuration terminal opened")
assert(captured.list.title == "Enemy Alerter PDA - HellOS v" .. meta.version,
    "configuration terminal title shows the installed meta version")
local display_entry = option_by_id(captured.list, "enemy_info_config")
assert(display_entry and display_entry.name == "Enemy threat display",
    "main terminal lists the enemy threat display settings")
assert(display_entry.desc:find("Off/Auto/Compact/Detailed", 1, true),
    "terminal description mentions all display modes")

EA_TERMINAL:activate_option(config_entity, player_entity, world:hash("enemy_info_config"))
assert(captured, "enemy threat display submenu opened")
local mode_ids = {
    "threat_mode_off", "threat_mode_auto", "threat_mode_compact", "threat_mode_detailed",
}
for _, id in ipairs(mode_ids) do
    assert(option_by_id(captured.list, id), "terminal submenu missing mode option " .. id)
end

EA_TERMINAL:activate_option(config_entity, player_entity, world:hash("threat_mode_compact"))
assert(CONFIG.threat_display_mode == "compact" and CONFIG.show_enemy_cth == true,
    "selecting Compact mode updates config and keeps enemy info enabled")
assert(config_entity.attributes.threat_display_mode == 2,
    "selecting Compact mode persists its code in the config entity")
EA_TERMINAL:activate_option(config_entity, player_entity, world:hash("threat_mode_off"))
assert(CONFIG.threat_display_mode == "off" and CONFIG.show_enemy_cth == false,
    "selecting Off mode updates config and disables enemy info")
assert(config_entity.attributes.threat_display_mode == 0, "Off mode persists code 0")
EA_TERMINAL:activate_option(config_entity, player_entity, world:hash("threat_mode_detailed"))
assert(CONFIG.threat_display_mode == "detailed" and CONFIG.show_enemy_cth == true,
    "selecting Detailed mode updates config")
assert(config_entity.attributes.threat_display_mode == 3, "Detailed mode persists code 3")
EA_TERMINAL:activate_option(config_entity, player_entity, world:hash("threat_mode_auto"))
assert(CONFIG.threat_display_mode == "auto" and CONFIG.show_enemy_cth == true,
    "selecting Auto mode restores default mode")
assert(config_entity.attributes.threat_display_mode == 1, "Auto mode persists code 1")
assert(CONFIG.show_status_warning == true,
    "status warning setting remains independent of threat display mode")

-- Toggle every boolean setting off and verify persistence in the config entity.
local setting_ids = {
    { id = "show_status_no", key = "show_status_warning" },
    { id = "show_rushing_no", key = "show_rushing_alert" },
    { id = "warn_flaming_no", key = "warn_flaming_movement" },
    { id = "warn_toxic_no", key = "warn_toxic_movement" },
}
for _, setting in ipairs(setting_ids) do
    EA_TERMINAL:activate_option(config_entity, player_entity, world:hash(setting.id))
    assert(CONFIG[setting.key] == false, setting.key .. " can be disabled via terminal")
    assert(config_entity.attributes[setting.key] == 0,
        setting.key .. " persists disabled value 0 in config entity")
end
EA_TERMINAL:activate_option(config_entity, player_entity, world:hash("threat_mode_compact"))
assert(config_entity.attributes.threat_display_mode == 2, "Compact mode persisted before reload")

-- Simulate a fresh Lua state + save/load: defaults are replaced by entity attributes.
CONFIG.threat_display_mode = "auto"
CONFIG.show_enemy_cth = true
CONFIG.show_status_warning = true
CONFIG.show_rushing_alert = true
CONFIG.warn_flaming_movement = true
CONFIG.warn_toxic_movement = true
assert(CONFIG:sync_from_entity(config_entity) == true, "sync restores persisted settings")
assert(CONFIG.threat_display_mode == "compact" and CONFIG.show_enemy_cth == true,
    "saved threat display mode survives reload")
assert(CONFIG.show_status_warning == false and CONFIG.show_rushing_alert == false
    and CONFIG.warn_flaming_movement == false and CONFIG.warn_toxic_movement == false,
    "saved warning toggles survive reload")

-- Legacy saves without the new attributes keep defaults instead of reading -1/unknown.
CONFIG.threat_display_mode = "auto"
CONFIG.show_enemy_cth = true
CONFIG.show_status_warning = true
CONFIG.show_rushing_alert = true
CONFIG.warn_flaming_movement = true
CONFIG.warn_toxic_movement = true
CONFIG:sync_from_entity({ attributes = { threat_display_mode = -1, show_status_warning = -1 } })
assert(CONFIG.threat_display_mode == "auto" and CONFIG.show_status_warning == true
    and CONFIG.warn_flaming_movement == true,
    "unknown persisted values keep defaults")

-- The blueprint on_load callback uses the same restore path.
local loader = loadstring or load
local on_load = assert(loader("return " .. blueprints["enemy_alerter_config"].callbacks.on_load))()
CONFIG.threat_display_mode = "auto"
CONFIG.show_enemy_cth = true
CONFIG.show_status_warning = true
on_load(config_entity)
assert(CONFIG.threat_display_mode == "compact" and CONFIG.show_status_warning == false,
    "config entity on_load restores saved settings")

print("configuration terminal threat display tests: ok")
