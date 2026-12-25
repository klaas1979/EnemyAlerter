-- Run with: lua tests/test_ui_layer_model.lua
-- @ref LLP 0001#desired-outcome — model the native layer stack and the terminal UI guard.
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
-- Without a guard, a non-modal info alert pushed above an active terminal layer
-- deadlocks: the terminal layer stops updating (not top) while its is_modal() still
-- consumes every IO event and the info alert never finishes. No game command
-- (on_pre_command/on_action) can run any more, so mod Lua never reaches
-- ui:alert_clear(). The fix installs a ui:terminal() wrapper (INFO_ALERT:install_ui_guard)
-- so every terminal opening clears and suppresses the info alert first, regardless of
-- which Lua callback (on_move/on_enter/on_enter_level/terminal callbacks/config) opens it.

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
    terminal = function(self, who, what, list)
        self.term.terminal_calls = self.term.terminal_calls + 1
        self.term.last_terminal_args = { who, what, list }
        self.term:activate(1)
    end,
    confirm = function(self, settings)
        self.term.confirm_calls = self.term.confirm_calls + 1
        self.term.last_confirm_args = settings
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
ui.term = term
term.terminal_calls = 0
term.confirm_calls = 0

local function new_scene()
    ui.interface = Interface.new()
    term:activate(0)
    term.responsive_ticks = 0
    term.terminal_calls = 0
    term.last_terminal_args = nil
    term.confirm_calls = 0
    term.last_confirm_args = nil
    INFO_ALERT.rounds_shown = 0
    INFO_ALERT.suppress_next_show = false
    -- prepare() pushes the persistent term layer; nothing is active yet.
    ui.interface:push_layer(term)
    return ui.interface
end

-- Scenario 1 (documents the bug without the guard): a move-command handler opens
-- ui:terminal() without USE/ACTIVATE or on_terminal_activate (e.g. halls_cathedral
-- on_move, elevator_01_royal on_enter, runtime_hubris on_enter_level). on_action then
-- shows the info alert and deadlocks.
local function scenario_deadlock_without_guard()
    local iface = new_scene()
    term:activate(3)
    assert(iface:is_top(term), "terminal is top layer after terminal open")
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
end

-- Scenario 2: covered path. on_pre_command sees COMMAND_USE/ACTIVATE (or the terminal
-- callback fires) -> one-shot suppression is consumed by on_action -> no alert.
local function scenario_covered_terminal_path()
    local iface = new_scene()
    INFO_ALERT:suppress_for_current_action()
    ui:terminal("who", "what", {})
    INFO_ALERT:show() -- on_action: suppressed
    assert(#iface.layers == 1 and iface:is_top(term), "no alert layer on covered path")
    for _ = 1, 3 do iface:update(16) end
    assert(term.responsive_ticks == 3, "terminal stays responsive on covered path")
end

-- Scenario 3: ordinary safe action with no terminal open: non-modal info alert is
-- on top, does not consume IO events and normal commands still run.
local function scenario_safe_info_alert()
    local iface = new_scene()
    INFO_ALERT:show()
    assert(#iface.layers == 2, "info alert shown on ordinary action")
    local alert = iface.layers[2]
    assert(alert.id == INFO_ALERT.id and not alert:is_modal(), "alert is non-modal")
    assert(iface:handle_io_event() == false, "non-modal alert does not consume IO events")
    assert(iface.commands == 1, "normal command still dispatched")
end

-- Scenario 4: with the ui:terminal guard installed, opening a terminal while the
-- info alert is visible (any Lua callback, any command type) clears the info alert
-- before the terminal opens, suppresses the following on_action show, and keeps the
-- terminal responsive. Arguments and the calling convention are passed through.
local function scenario_ui_terminal_guard()
    local iface = new_scene()
    INFO_ALERT:install_ui_guard()
    local guarded = ui.terminal
    assert(INFO_ALERT.ui_guard_installed, "guard installed")
    INFO_ALERT:install_ui_guard()
    assert(ui.terminal == guarded, "guard installation is idempotent")

    -- ordinary action shows the info alert
    INFO_ALERT:show()
    assert(#iface.layers == 2 and iface.layers[2].id == INFO_ALERT.id, "info alert visible")

    -- e.g. a level on_move/on_enter handler opens ui:terminal while the alert is visible
    local what = "terminal-entity"
    local list = { title = "t" }
    ui:terminal("who", what, list)
    assert(term.terminal_calls == 1, "native ui:terminal was called once")
    assert(term.last_terminal_args[1] == "who" and term.last_terminal_args[2] == what
        and term.last_terminal_args[3] == list, "guard passes arguments through unchanged")
    assert(#iface.layers == 1 and iface:is_top(term), "guard cleared the info alert before the terminal opened")
    assert(iface:is_modal(), "terminal layer is active and modal")

    -- on_action after the command that opened the terminal is suppressed once
    INFO_ALERT:show()
    assert(#iface.layers == 1, "suppressed show does not push another alert layer")
    assert(not INFO_ALERT.suppress_next_show, "suppression consumed by the next show")

    local before = term.responsive_ticks
    for _ = 1, 3 do iface:update(16) end
    assert(term.responsive_ticks == before + 3, "terminal stays responsive with guard installed")

    -- after the terminal closes, an ordinary action can show the info alert again
    term:activate(0)
    INFO_ALERT:show()
    assert(#iface.layers == 2 and iface.layers[2].id == INFO_ALERT.id,
        "info alert appears again after the terminal is closed")
end

-- Scenario 5: guard installed, terminal opened while no alert is visible: nothing is
-- removed, the terminal opens normally, and the following on_action show is suppressed.
local function scenario_ui_terminal_guard_without_visible_alert()
    local iface = new_scene()
    ui:terminal("who", "what", {})
    assert(#iface.layers == 1 and iface:is_top(term), "terminal opened normally")
    INFO_ALERT:show()
    assert(#iface.layers == 1, "on_action after terminal opening stays suppressed")
end

-- Scenario 6: the same guard also wraps ui:confirm (confirmation dialogs opened during
-- commands, e.g. item-use or level-trigger confirms): a visible info alert is cleared
-- before the confirm opens and the following on_action show is suppressed.
local function scenario_ui_confirm_guard()
    local iface = new_scene()
    INFO_ALERT:show()
    assert(#iface.layers == 2, "info alert visible")
    local settings = { content = " Confirm? ", size = { x = 23, y = 8 } }
    ui:confirm(settings)
    assert(term.confirm_calls == 1, "native ui:confirm was called once")
    assert(term.last_confirm_args == settings, "confirm guard passes arguments through unchanged")
    assert(#iface.layers == 1, "guard cleared the info alert before the confirm opened")
    assert(INFO_ALERT.suppress_next_show, "suppression armed for the following on_action")
    INFO_ALERT:show()
    assert(#iface.layers == 1, "on_action after confirm opening stays suppressed")
end

scenario_deadlock_without_guard()
scenario_covered_terminal_path()
scenario_safe_info_alert()
scenario_ui_terminal_guard()
scenario_ui_terminal_guard_without_visible_alert()
scenario_ui_confirm_guard()

print("ui layer deadlock model tests: ok")
