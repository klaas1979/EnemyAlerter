nova.require "analyzer"
nova.require "config"
nova.require "enemy"
nova.require "info_alert"
nova.require "logger"
nova.require "status"
nova.require "stop_alert"

-- set the logging level
LOGGER:set_level('info')
LOGGER:info("Enemy Alerter loading")

-- @ref LLP 0001#desired-outcome — make every terminal/confirm opening clear/suppress the info alert.
INFO_ALERT:install_ui_guard()

--[[
NOTES: game will freeze if the INFO_ALERT is shown and a ui:terminal or another ui:alert is shown

TODOs:
- effective evasion/armor/resistance, armor depletion, crits, and damage-type protection are covered by Lua model fixtures; weapon armor_damage lookup binding is statically confirmed (LLP 0002.000)
- scripted callback families are mapped with state-aware auto/bulwarked handling and mortar explosion splash approximations; exact map geometry/cone/ray cover parity and negative-radius explosions remain approximate (LLP 0002.000)
- status tick phase/window assumptions are documented and fixture-tested with the conservative 100 ms action window; slowed-action window scaling remains approximate (LLP 0002.000)
- remaining static/model gaps: exact normal cover-ray geometry, shotgun cone enumeration, beam/rail/overkill branch scope, and status timer phase (LLP 0002.000)

Multi-weapon/demon ranged attacks, default shot counts, effective attributes, and the statically traced native hit/damage/crit/armor/resistance pipeline are handled in enemy.lua/analyzer.lua; in-game check pending (LLP 0002.000).
--]]

EA_MAIN = {}
EA_MAIN.on_pre_command = function(self, entity, command, target, position, time_confirm)
    -- A prior menu callback may not have had a matching on_action callback.
    INFO_ALERT.suppress_next_show = false

    -- display the configuration once for each level
    CONFIG:show_config_terminal_on_level_entry(entity)

    STOP_ALERT:set_last_command(command, target)

    -- start checks to be aborted
    local result = 0
    -- check if command needs to be prevented
    -- check rushing
    result = STOP_ALERT:rushing_check()
    if result == 0 then -- only check move into flames if not rushing
        result = STOP_ALERT:move_into_flames_check(entity, command, time_confirm)
    end
    if result == 0 then -- only check move into toxic if not rushing and no flames
        result = STOP_ALERT:move_into_toxic_cloud_check(entity, command, time_confirm)
    end
    if result == -1 then              -- stop the command and play some audio about it
        LOGGER:info("Stopped command " .. STOP_ALERT:last_command() .. ", ms: " .. ui:get_time_ms())
        world:play_voice("vo_refuse") -- refuse the action verbally
    end
    return result
end

register_blueprint "enemy_alerter" {
    flags = { EF_NOPICKUP },
    callbacks = {
        on_action = [=[
            function (self, entity)
                -- @ref LLP 0000.000#callback-and-alert-lifecycle — retain analyzer/update/display sequencing as a tested boundary.
                LOGGER:trace("on_action")
                ANALYZER:store_health(entity)
                ANALYZER:initialize()
                INFO_ALERT.analyzer = ANALYZER
                INFO_ALERT.config = CONFIG
                INFO_ALERT:show()
                LOGGER:trace("on_action end")
            end
        ]=],

        -- store last action type and check if command should be stopped
        on_pre_command = [=[
            function ( self, entity, command, target, position, time_confirm )
                return EA_MAIN.on_pre_command( self, entity, command, target, position, time_confirm )
            end
        ]=],

        on_enter_level = [=[
            function ( self, entity, reenter )
                LEVELMAP:on_enter_level(entity, reenter)
                CONFIG:on_enter_level(reenter)
            end
        ]=],
    }
}

world.register_on_entity(function(x)
    if x.data and x.data.ai and x.data.ai.group == "player" then
        x:attach("enemy_alerter")
        x:attach("enemy_alerter_config")
    end
end)

-- Starting to save configuration for setting cooldown and other things
-- nova.require "data/lua/configuration"
-- nova.require "configuration"
--[[function read_configuration_test()
    LOGGER:log("Config " .. tostring(configuration_scheme))
    LOGGER:log("Tutorial hints " .. tostring(configuration_scheme['general']['tutorial_hints']))
    LOGGER:log("configuration " .. tostring(configuration['prev_name']))
end]]
