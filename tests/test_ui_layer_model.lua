-- Run with: lua tests/test_ui_layer_model.lua
-- @ref LLP 0001#desired-outcome — model the native layer stack to reproduce the competing-UI freeze.
--
-- This is NOT an in-game test. It models the UI layer mechanics of Jupiter Hell 1.9d
-- (jh_mac symbols/disassembly + installed Lua data, no game source used) and drives
-- the repository's real EnemyAlerter/info_alert.lua through them:
--
--  * interface_base keeps an ordered layer vector; push_layer appends (last = top).
--  * lua_ui_alert() pushes a new alert_view layer. lua_ui_alert_clear(id) removes every
--    layer whose get_id() == id and destroys it.
--  * alert_view::update() renders only. A non-modal alert_view never sets its finished
--    flag; is_finished() is false until something clears it. Only modal alerts finish
--    on a dismiss key.
--  * term_interface is one persistent layer pushed by prepare(). Its update() starts
--    with interface->is_top_layer(this) and returns early (no rendering, no input
--    polling) when another layer is above it. term_interface::is_modal() is true
--    while in-game and its terminal group list is non-empty.
--  * interface_base::handle_io_event() walks layers top -> bottom calling
--    handle_event(); the base interface_layer::handle_event() returns is_modal().
--    The first layer returning true consumes the IO event, so parse_input_event()/
--    handle_input_event() (which turn keys into game commands) do not run.
--  * interface_base::update() removes finished layers, then calls update(dt) on
--    every remaining layer.
--
-- The consequence is a deadlock: a non-modal info alert pushed above an active
-- terminal layer hides the terminal from is_top_layer(), while the terminal's
-- is_modal() still consumes every IO event and the info alert never finishes.
-- No game command (on_pre_command/on_action) can run any more, so the mod Lua
-- never gets a chance to call ui:alert_clear().
--
-- The mod's one-shot suppression only covers commands classified as COMMAND_USE/
-- COMMAND_ACTIVATE and callbacks on_terminal_activate/on_station_activate. Installed
-- game Lua also opens ui:terminal() from on_move/on_enter/on_enter_level handlers
-- (e.g. halls_cathedral level blueprint on_move for the frozen heart wish,
-- elevator_01_royal on_enter, runtime_hubris on_enter_level) without any of those
-- hooks, which reaches the deadlock state modelled in scenario 1 below.

LOGGER = {
    trace = function() end,
    debug = function() end,
    info = function() end,
    error = function() end,
}

function ivec2(x, y) return { x = x, y = y } end

-- Minimal native-like layer model -------------------------------------------
local Interface = {}
Interface.__index = Interface

function Interface.new()
    return setmetatable({ layers = {}, commands = 0, state = 4 }, Interface)
end

function Interface:push_layer(layer)
    self.layers[#self.layers + 1] = layer
end

function Interface:is_top(layer)
    return self.layers[#self.layers] == layer
end

function Interface:is_modal()
    for _, layer in ipairs(self.layers) do
        if layer:is_modal() then return true end
    end
    return false
end

-- Returns true when a layer consumed the IO event (no game command results).
function Interface:handle_io_event()
    for i = #self.layers, 1, -1 do
        if self.layers[i]:handle_event() then return true end
    end
    self.commands = self.commands + 1
    return false
end

function Interface:update(dt)
    local i = 1
    while i <= #self.layers do
        if self.layers[i]:is_finished() then
            table.remove(self.layers, i)
        else
            i = i + 1
        end
    end
    for _, layer in ipairs(self.layers) do
        layer:update(dt)
    end
end

local TermLayer = {}
TermLayer.__index = TermLayer

function TermLayer.new()
    return setmetatable({ groups = 0, responsive_ticks = 0 }, TermLayer)
end

-- lua_ui_terminal() calls term_interface::initialize(): fills the group list.
function TermLayer:activate(groups)
    self.groups = groups
end

function TermLayer:is_modal()
    return self.groups > 0
end

function TermLayer:is_finished() return false end
function TermLayer:get_id() return 0 end
function TermLayer:handle_event() return self:is_modal() end

function TermLayer:update()
    -- term_interface::update() returns early unless it is the top layer.
    if not ui.interface:is_top(self) then return end
    self.responsive_ticks = self.responsive_ticks + 1
end

local AlertLayer = {}
AlertLayer.__index = AlertLayer

function AlertLayer.new(id, modal)
    return setmetatable({ id = id, modal = modal, finished = false }, AlertLayer)
end

function AlertLayer:is_modal() return self.modal end
function AlertLayer:is_finished() return self.finished end
function AlertLayer:get_id() return self.id end
function AlertLayer:handle_event() return self:is_modal() end

function AlertLayer:update()
    -- alert_view::update(): a non-modal alert never sets the finished flag.
    if self.modal then self.finished = true end
end

-- ui binding used by EnemyAlerter/info_alert.lua ----------------------------
ui = {
    interface = Interface.new(),
    alert = function(self, settings)
        self.interface:push_layer(AlertLayer.new(settings.id, settings.modal))
    end,
    alert_clear = function(self, id)
        local layers = self.interface.layers
        local i = 1
        while i <= #layers do
            if layers[i]:get_id() == id then
                table.remove(layers, i)
            else
                i = i + 1
            end
        end
    end,
    terminal = function(self, groups)
        self.term:activate(groups or 1)
    end,
}

-- Load the repository's real info alert presentation code.
dofile("EnemyAlerter/info_alert.lua")

CONFIG = { show_enemy_cth = true }
local analyzer = {
    damage_odds = {},
    enemies = {},
    health_current = 100,
    visible_enemies = function() return 1 end,
    prev_visible_enemies = function() return 1 end,
    will_level_up = function() return false end,
}
INFO_ALERT.analyzer = analyzer
INFO_ALERT.config = CONFIG

local term = TermLayer.new()
-- prepare() pushes the persistent term layer; nothing is active yet.
ui.interface:push_layer(term)
ui.term = term

-- Scenario 1: a move-command handler opens ui:terminal() without USE/ACTIVATE or
-- on_terminal_activate (e.g. halls_cathedral on_move, elevator_01_royal on_enter,
-- runtime_hubris on_enter_level). on_action then shows the info alert.
local function scenario_uncovered_terminal_then_info_alert()
    local iface = ui.interface
    term:activate(3)
    assert(iface:is_top(term), "terminal is top layer after ui:terminal()")
    assert(iface:is_modal(), "active terminal layer is modal")

    -- world::simulate -> emsg_action -> player on_action -> INFO_ALERT:show()
    INFO_ALERT:show()
    assert(#iface.layers == 2, "info alert layer was pushed")
    local alert = iface.layers[#iface.layers]
    assert(alert.id == INFO_ALERT.id and alert:is_modal() == false, "top layer is non-modal info alert")

    -- Terminal can no longer update (not top) even though it still consumes input.
    local before = term.responsive_ticks
    for _ = 1, 120 do iface:update(16) end
    assert(term.responsive_ticks == before, "terminal update stopped: not top layer")
    assert(alert:is_finished() == false, "non-modal info alert never finishes by itself")
    assert(#iface.layers == 2, "both layers remain on the stack")

    -- Every IO event is consumed by the terminal's is_modal() while the terminal is
    -- not top -> no game command runs -> no on_pre_command/on_action -> the mod never
    -- reaches ui:alert_clear().
    for _ = 1, 5 do
        assert(iface:handle_io_event() == true, "IO event consumed, no command dispatched")
    end
    assert(iface.commands == 0, "no game command was executed in the deadlock state")

    -- Only an external alert_clear could break the state; in game nothing calls it.
    ui:alert_clear(INFO_ALERT.id)
    assert(#iface.layers == 1 and iface:is_top(term), "clearing the alert restores the terminal layer")
    iface:update(16)
    assert(term.responsive_ticks == before + 1, "terminal responds again once top layer")
    term:activate(0)
end

-- Scenario 2: covered path. on_pre_command sees COMMAND_USE/ACTIVATE (or the terminal
-- callback fires) -> one-shot suppression is consumed by on_action -> no alert.
local function scenario_covered_terminal_path()
    INFO_ALERT:suppress_for_current_action()
    ui:terminal(3)
    INFO_ALERT:show() -- on_action: suppressed
    assert(#ui.interface.layers == 1 and ui.interface:is_top(term), "no alert layer on covered path")
    for _ = 1, 3 do ui.interface:update(16) end
    assert(term.responsive_ticks > 0, "terminal stays responsive on covered path")
    term:activate(0)
end

-- Scenario 3: ordinary safe action with no terminal open: non-modal info alert is
-- on top, does not consume IO events and normal commands still run.
local function scenario_safe_info_alert()
    INFO_ALERT:show()
    assert(#ui.interface.layers == 2, "info alert shown on ordinary action")
    local alert = ui.interface.layers[2]
    assert(alert.id == INFO_ALERT.id and not alert:is_modal(), "alert is non-modal")
    assert(ui.interface:handle_io_event() == false, "non-modal alert does not consume IO events")
    assert(ui.interface.commands == 1, "normal command still dispatched")
end

scenario_uncovered_terminal_then_info_alert()
scenario_covered_terminal_path()
scenario_safe_info_alert()

print("ui layer deadlock model tests: ok")
