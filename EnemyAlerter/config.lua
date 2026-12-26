nova.require "logger"
nova.require "levelmap"
nova.require "runlog"

-- @ref LLP 0000.000#confirmed-invariants — preserve default-on info and independent warning controls.
CONFIG = {
  show_enemy_cth = true,
  threat_display_mode = "auto",
  show_status_warning = true,
  show_rushing_alert = true,
  warn_flaming_movement = true,
  warn_toxic_movement = true,
  level_enter_dialog_displayed = false,
  map_downloaded = nil,
}

local THREAT_MODE_TO_CODE = { off = 0, auto = 1, compact = 2, detailed = 3 }
local THREAT_CODE_TO_MODE = { [0] = "off", [1] = "auto", [2] = "compact", [3] = "detailed" }
local PERSISTED_BOOLEAN_KEYS = {
  "show_status_warning",
  "show_rushing_alert",
  "warn_flaming_movement",
  "warn_toxic_movement",
}

-- @ref LLP 0000.000#jovisec-pda-integration — persist map download state like the original PDA trait attribute.
CONFIG.get_map_state_entity = function(self)
  if not world or not world.get_player then
    return nil
  end
  local player = world:get_player()
  if not player or not player.child then
    return nil
  end
  return player:child("enemy_alerter_config")
end

-- @ref LLP 0000.000#jovisec-pda-integration — persist player settings in the saved config entity.
CONFIG.persist_settings = function(self, config_entity)
  local entity = config_entity or self:get_map_state_entity()
  if not entity or not entity.attributes then
    return
  end
  local attrs = entity.attributes
  local code = THREAT_MODE_TO_CODE[self.threat_display_mode]
  if code ~= nil then
    attrs.threat_display_mode = code
  end
  for _, key in ipairs(PERSISTED_BOOLEAN_KEYS) do
    attrs[key] = self[key] and 1 or 0
  end
end

CONFIG.sync_from_entity = function(self, config_entity)
  local entity = config_entity or self:get_map_state_entity()
  if not entity or not entity.attributes then
    return false
  end
  local attrs = entity.attributes
  local changed = false
  local code = attrs.threat_display_mode
  if type(code) == "string" then
    code = tonumber(code) or code
  end
  local mode = THREAT_CODE_TO_MODE[code]
  if mode then
    self.threat_display_mode = mode
    self.show_enemy_cth = mode ~= "off"
    changed = true
  end
  for _, key in ipairs(PERSISTED_BOOLEAN_KEYS) do
    local value = attrs[key]
    if value == 0 or value == 1 then
      self[key] = value == 1
      changed = true
    elseif value == true or value == false then
      self[key] = value
      changed = true
    end
  end
  return changed
end

CONFIG.set_threat_display_mode = function(self, mode, config_entity)
  if not THREAT_MODE_TO_CODE[mode] then
    mode = "auto"
  end
  self.threat_display_mode = mode
  self.show_enemy_cth = mode ~= "off"
  self:persist_settings(config_entity)
end

CONFIG.set_boolean_setting = function(self, key, value, config_entity)
  self[key] = value and true or false
  self:persist_settings(config_entity)
end

CONFIG.set_map_downloaded = function(self, downloaded)
  self.map_downloaded = downloaded
  local entity = self:get_map_state_entity()
  if entity and entity.attributes then
    entity.attributes.map_downloaded = downloaded and 1 or 0
  end
end

-- @ref LLP 0000.000#jovisec-pda-integration — reconstruct map download state without showing an undownloaded map.
CONFIG.is_map_downloaded = function(self)
  if self.map_downloaded == nil then
    local entity = self:get_map_state_entity()
    local persisted = entity and entity.attributes and entity.attributes.map_downloaded or nil
    if persisted == 0 or persisted == 1 then
      self.map_downloaded = persisted == 1
    else
      -- Default to not downloaded so a fresh/unknown state never displays the map.
      self.map_downloaded = false
      local level = world:get_level()
      local linfo = level.level_info
      local episode = linfo.episode
      local depth = linfo.depth
      depth = depth - 7 * (episode - 1)
      -- Backward-compatible reconstruction from terminal markers for saves without the attribute.
      if depth > 1 and episode <= 3 then
        local has_terminal = false
        local has_download_option = false
        for e in level:entities() do
          if world:get_id(e) == "terminal" then
            has_terminal = true
            if e:child("event_pda_update") then
              has_download_option = true
            end
          end
        end
        if has_terminal and not has_download_option then
          self.map_downloaded = true
        end
      end
      self:set_map_downloaded(self.map_downloaded)
    end
  end
  return self.map_downloaded
end

-- Helper function to create generic setting
local function create_setting(name, id, desc, active_option)
  return {
    name = name,
    id = id,
    description = function() return desc end,
    activate_option = active_option,
  }
end

-- Helper function to create settings
local function create_boolean_setting(name, id, desc, config_key, new_value)
  return create_setting(name, id, desc, function(self, config, entity, terminal)
    CONFIG:set_boolean_setting(config_key, new_value, config)
    LOGGER:debug(string.format("CONFIG.%s = %s", config_key, tostring(CONFIG[config_key])))
    terminal:show(config, entity, EA_SETTINGS)
  end)
end

-- Helper function for the cancel option
local function create_cancel_option(id)
  return {
    name = "Return",
    id = id,
    description = function() return "Safely stop configuration and return to main configuration screen" end,
    cancel = true,
    activate_option = function(self, config, entity, terminal)
      terminal:show(config, entity, EA_SETTINGS)
    end,
  }
end

-- @ref LLP 0000.002#display-mode-off-switch-and-short-mode-relevance — Off/Auto/Compact/Detailed threat display modes.
local function create_threat_mode_setting(name, id, desc, mode)
  return create_setting(name, id, desc, function(self, config, entity, terminal)
    CONFIG:set_threat_display_mode(mode, config)
    LOGGER:debug(string.format("CONFIG.threat_display_mode = %s", tostring(CONFIG.threat_display_mode)))
    terminal:show(config, entity, EA_SETTINGS)
  end)
end

-- Define settings using the helper functions
local EA_SETTINGS_INFO_SCREEN = {
  create_threat_mode_setting('{ROff} threat display', "threat_mode_off",
    "Hide the enemy threat display; status warnings remain independent.", "off"),
  create_threat_mode_setting('{YAuto} threat display', "threat_mode_auto",
    "Show detailed initially, then compact while relevant.", "auto"),
  create_threat_mode_setting('Compact threat display', "threat_mode_compact",
    "Show the two-line compact threat display when relevant.", "compact"),
  create_threat_mode_setting('Detailed threat display', "threat_mode_detailed",
    "Always show the detailed threat display with HP ranges.", "detailed"),
  create_cancel_option("enemy_info_cancel"),
}

-- @ref LLP 0002.000#status-effect-estimation — independent default-on status warning toggle.
local EA_SETTINGS_STATUS_WARNING = {
  create_boolean_setting('{RDisable} Status effect warning line', "show_status_no",
    "Disable active and newly-applied status warning lines.",
    "show_status_warning", false),
  create_boolean_setting('{YEnable} Status effect warning line', "show_status_yes",
    "Enable active and newly-applied status warning lines.",
    "show_status_warning", true),
  create_cancel_option("status_warning_cancel"),
}

local EA_SETTINGS_RUSHING_ALERT = {
  create_boolean_setting('{RDisable} Rushing Alert', "show_rushing_no",
    "Disable the rushed into enemy alert.",
    "show_rushing_alert", false),
  create_boolean_setting('{YEnable} Rushing Alert', "show_rushing_yes",
    "Enable the rushed into enemy alert.",
    "show_rushing_alert", true),
  create_cancel_option("enemy_rushing_cancel"),
}

local EA_SETTINGS_FLAMING_ALERT = {
  create_boolean_setting('{RDisable} warn before moving to flaming tiles', "warn_flaming_no",
    "Disable the confirmation dialog before moving onto flaming tiles.",
    "warn_flaming_movement", false),
  create_boolean_setting('{YEnable} warn before moving to flaming tiles', "warn_flaming_yes",
    "Enable the confirmation dialog before moving onto flaming tiles.",
    "warn_flaming_movement", true),
  create_cancel_option("flaming_tile_cancel"),
}

local EA_SETTINGS_TOXIC_ALERT = {
  create_boolean_setting('{RDisable} warn before moving into toxic clouds', "warn_toxic_no",
    "Disable the confirmation dialog before moving into toxic clouds.",
    "warn_toxic_movement", false),
  create_boolean_setting('{YEnable} warn before moving into toxic clouds', "warn_toxic_yes",
    "Enable the confirmation dialog before moving into toxic clouds.",
    "warn_toxic_movement", true),
  create_cancel_option("toxic_cloud_cancel"),
}

local EA_SETTINGS_DETACH_SKILL = {
  create_setting('{RDisable} Configuration via trait, use only terminals',
    "detach_trait",
    "Remove trait from player, configuration only via terminal",
    function(self, ea_trait, entity, terminal)
      LOGGER:debug("Detach configuration trait")
      local player = world:get_player()
      local trait = player:child("trait_enemy_alerter")
      if trait then
        world:destroy(trait)
      end
      terminal:show(ea_trait, entity, EA_SETTINGS)
    end),
  create_setting('{YEnable} Configuration via trait',
    "attach_trait",
    "Add trait back to player",
    function(self, ea_trait, entity, terminal)
      LOGGER:debug("Attach configuration trait")
      local player = world:get_player()
      if not player:child("trait_enemy_alerter") then
        player:attach("trait_enemy_alerter")
      end
      terminal:show(ea_trait, entity, EA_SETTINGS)
    end),
  create_cancel_option("enemy_rushing_cancel"),
}

-- Helper function to create a dynamic setting entry with description as function
local function create_dynamic_setting_entry(name, id, desc, settings_group, cancel)
  return {
    name = name,
    id = id,
    description = desc,
    cancel = cancel,
    activate_option = function(self, config, entity)
      EA_TERMINAL:show(config, entity, settings_group)
    end,
  }
end

-- Helper function to create a static setting entry with fixed description
local function create_static_setting_entry(name, id, desc, settings_group)
  return create_dynamic_setting_entry(name, id, function() return desc end, settings_group, false)
end

--[[
local logl = math.min(#cpiod_log, 15)
    local desc = ""
    for i = 1, logl do
        desc = desc .. cpiod_log[#cpiod_log - i + 1]
        if i < logl then
            desc = desc .. "\n"
        end
    end
    list.fsize = logl

    table.insert(list, {
        name = "Log",
        target = self,
        desc = desc,
        cancel = true,
    })
]]

-- Define EA_SETTINGS using the helper function
EA_SETTINGS = {
  create_dynamic_setting_entry("Map", "level_map", LEVELMAP.create_map, nil, true),

  create_dynamic_setting_entry("Log", "action_log", CPIOD_LOG.description, nil, true),

  --[[ Test for trait usage from menu, did not work
  {
    name = "Use trait",
    id = "use_trait",
    description = function() return "Use trait" end,
    cancel = false,
    activate_option = function()
      local player = world:get_player()
      local trait = player:child("ktrait_adrenaline")
      LOGGER:debug("trait=" .. tostring(trait))
      -- ( self, entity, level, target )
      world:lua_callback(trait, "on_use", trait, player, world:get_level(), world:get_target(player))
    end,
  },
  --]]

  create_static_setting_entry("Enemy threat display", "enemy_info_config",
    "Configure Off/Auto/Compact/Detailed threat display mode", EA_SETTINGS_INFO_SCREEN),

  create_static_setting_entry("Status effect warning", "status_warning_config",
    "Configure active and newly-applied status warnings", EA_SETTINGS_STATUS_WARNING),

  create_static_setting_entry("Rushing Alert", "rushing_alert_config",
    "Configure the rushing into enemy alert", EA_SETTINGS_RUSHING_ALERT),

  create_static_setting_entry("Flaming tile alert", "flaming_alert_config",
    "Configure the warning before moving into flaming tiles", EA_SETTINGS_FLAMING_ALERT),

  create_static_setting_entry("Toxic cloud alert", "toxic_alert_config",
    "Configure the warning before moving into toxic clouds", EA_SETTINGS_TOXIC_ALERT),

  create_static_setting_entry("Add/Remove configuration skill", "change_skill",
    "Adds or removes the skill for configuration", EA_SETTINGS_DETACH_SKILL),

  {
    name = "Close configuration",
    id = "close_enemy_alerter_configuration",
    description = function() return "Safely stop configuration and close window" end,
    cancel = true,
    activate_option = function(self, config, entity, id)
      LOGGER:debug("Close configuration")
    end,
  },
}

-- Centralized table to hold all settings references
-- new config options need to be added to this table
local ALL_SETTINGS = {
  EA_SETTINGS,
  EA_SETTINGS_INFO_SCREEN,
  EA_SETTINGS_STATUS_WARNING,
  EA_SETTINGS_RUSHING_ALERT,
  EA_SETTINGS_FLAMING_ALERT,
  EA_SETTINGS_TOXIC_ALERT,
  EA_SETTINGS_DETACH_SKILL,
}

EA_TERMINAL = {
  -- Displays the terminal interface with the provided options.
  -- @param self The terminal instance.
  -- @param config The configuration object.
  -- @param entity The entity to which the terminal is attached.
  -- @param options A table of options to display in the terminal.
  show = function(self, config, entity, options)
    LOGGER:trace(string.format("EA_TERMINAL:show called with config: %s, entity: %s, options: %s",
      tostring(config), tostring(entity), tostring(options)))
    if options then
      local terminal_list = self:create_terminal_list(options, config)

      -- Display the terminal UI with the constructed list
      ui:terminal(entity, config, terminal_list)
    end
    LOGGER:trace("EA_TERMINAL:show completed")
  end,

  -- Creates the terminal list from the provided options.
  -- @param options A table of options to include in the terminal list.
  -- @param config The configuration object.
  -- @return A table representing the terminal list.
  -- @ref LLP 0000.001#requirements — terminal title shows the installed meta.lua version.
  create_terminal_list = function(self, options, config)
    local installed_version = (type(meta) == "table" and meta.version ~= nil)
      and tostring(meta.version) or "unknown"
    local terminal_list = {
      title = string.format('Enemy Alerter PDA - HellOS v%s', installed_version),
      size = coord(56, 0),
      fsize = 18,
    }

    for i, option in pairs(options) do
      terminal_list[i] = {
        name = option.name,
        desc = option.description(),
        id = option.id,
        target = config,
        cancel = option.cancel or false,
      }
    end

    return terminal_list
  end,

  -- Activates the option corresponding to the provided ID.
  -- @param self The terminal instance.
  -- @param config The configuration object.
  -- @param entity The entity to which the terminal is attached.
  -- @param id The ID of the option to activate.
  activate_option = function(self, config, entity, id)
    LOGGER:trace(string.format("EA_TERMINAL:activate_option called with id: %s", tostring(id)))

    -- Iterate over all available settings and activate the matching option
    for _, settings in pairs(ALL_SETTINGS) do
      self:activate_option_list(config, entity, id, settings)
    end
  end,

  -- Activates the option from a specific settings list if the ID matches.
  -- @param self The terminal instance.
  -- @param config The configuration object.
  -- @param entity The entity to which the terminal is attached.
  -- @param id The ID of the option to activate.
  -- @param settings The list of settings to check against.
  activate_option_list = function(self, config, entity, id, settings)
    LOGGER:trace(string.format("EA_TERMINAL:activate_option_list called with id: %s", tostring(id)))

    for _, option in pairs(settings) do
      if id == world:hash(option.id) and option.activate_option then
        option:activate_option(config, entity, self) -- Pass terminal instance here
        return
      end
    end
  end,
}

-- Helper to call on level entry to show dialog if trait is not registered
function CONFIG.show_config_terminal_on_level_entry(self, player)
  if not CONFIG.level_enter_dialog_displayed then
    CONFIG.level_enter_dialog_displayed = true
    if not player:child("trait_enemy_alerter") then
      local config = player:child("enemy_alerter_config")
      EA_TERMINAL:show(config, player, EA_SETTINGS)
    end
  end
end

register_blueprint "enemy_alerter_config" {
  flags = { EF_NOPICKUP },
  attributes = {
    map_downloaded = -1, -- -1 unknown, 0 not downloaded, 1 downloaded (persisted in save)
    threat_display_mode = -1, -- -1 unknown, 0 off, 1 auto, 2 compact, 3 detailed
    show_status_warning = -1,
    show_rushing_alert = -1,
    warn_flaming_movement = -1,
    warn_toxic_movement = -1,
  },
  callbacks = {
    on_load = [=[
            function(self)
                CONFIG:sync_from_entity(self)
            end
        ]=],
    on_activate = [=[
            function(self, player, level, param, id)
                EA_TERMINAL:activate_option(self, player, id)
            end
        ]=],
  },
}

CONFIG.on_enter_level = function(self, reenter)
  self:sync_from_entity()
  self.level_enter_dialog_displayed = false
  if reenter then return end
  local level = world:get_level()
  for e in level:entities() do
    if world:get_id(e) == "terminal" then
      e:attach("enemy_alerter_terminal") -- attach configuration option
    end
  end
end

register_blueprint "trait_enemy_alerter" {
  blueprint = "trait",
  text = {
    name = "EnemyAlerter PDA",
    desc = "Helper PDA with map, log and enemy alerts",
    full = "Helper PDA with map, log and enemy alerts",
    abbr = "EA PDA",
  },
  skill = {
    cooldown = 0,
    cost = 0,
  },
  attributes = {
  },
  callbacks = {
    on_use = [=[
            function(self, entity)
                local config = entity:child("enemy_alerter_config")
                EA_TERMINAL:show(config, entity, EA_SETTINGS)
            end
        ]=],
  },
}

register_blueprint "event_pda_update"
{
  flags = { EF_NOPICKUP },
  text = {
    entry    = "Download map to PDA",
    complete = "PDA map downloaded",
    desc     = "Download the map to PDA to display current location"
  },
  data = {
    terminal = {
      priority = 9,
    },
  },
  callbacks = {
    on_activate = [=[
    function( self, who, level )
      local parent  = ecs:parent( self )
      local updates = {}
      local current_level = world:get_level()
      for e in current_level:entities() do
        if world:get_id(e) == "terminal" then
          local update = e:child("event_pda_update")
          if update then
            updates[#updates + 1] = update
          end
        end
      end
      for _, update in ipairs(updates) do
        world:destroy( update )
      end
      ui:set_hint( "{R".."Map downloaded".."}", 1001, 0 )
      CONFIG:set_map_downloaded( true )
      ui:activate_terminal( who, parent )
    end
    ]=], --Changes updated to 1 when the option is selected on a terminal.
  }
}

register_blueprint "enemy_alerter_terminal" {
  flags = { EF_NOPICKUP },
  text = {
    entry = "Configure Enemy Alerter",
    complete = "Configuration completed!",
    desc = "Configure Enemy Alerter settings"
  },
  data = {
    terminal = {
      priority = 100,
    },
  },
  callbacks = {
    on_activate = [=[
            function(self, who, level)
                local config = who:child("enemy_alerter_config")
                EA_TERMINAL:show(config, who, EA_SETTINGS)
            end
        ]=],
  }
}
