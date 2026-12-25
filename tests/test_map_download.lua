-- Run with: lua tests/test_map_download.lua
-- @ref LLP 0000.000#jovisec-pda-integration — map must not render before download; state resets per episode.

LOGGER = {
    trace = function() end,
    debug = function() end,
    info = function() end,
    error = function() end,
}

local blueprints = {}
function register_blueprint(name)
    return function(definition)
        blueprints[name] = definition
    end
end

nova = {
    require = function() end,
}

local current_level
world = {
    get_level = function() return current_level end,
    get_id = function(_, entity) return entity.id end,
    register_on_entity = function() end,
}

local destroyed = {}
world.destroy = function(self_, entity)
    destroyed[#destroyed + 1] = entity
    entity.destroyed = true
    if entity.parent then
        entity.parent.event = nil
    end
end

dofile("EnemyAlerter/levelmap.lua")
dofile("EnemyAlerter/runlog.lua")
dofile("EnemyAlerter/config.lua")

local player_state = { attributes = { map_downloaded = -1 } }
local player_entity = {
    child = function(_, id)
        if id == "enemy_alerter_config" then
            return player_state
        end
        return nil
    end,
}
world.get_player = function() return player_entity end

local function set_saved_state(value)
    CONFIG.map_downloaded = value
    if value == nil then
        player_state.attributes.map_downloaded = -1
    elseif value then
        player_state.attributes.map_downloaded = 1
    else
        player_state.attributes.map_downloaded = 0
    end
end

assert(blueprints["enemy_alerter_config"].attributes.map_downloaded == -1,
    "persistent map state starts unknown in the player config entity blueprint")

local function make_terminal()
    local terminal = { id = "terminal", attach_count = 0 }
    function terminal:child(id)
        if id == "event_pda_update" then
            return self.event
        end
        return nil
    end
    function terminal:attach(id)
        if id == "event_pda_update" then
            self.attach_count = self.attach_count + 1
            if not self.event then
                self.event = { id = id, parent = self }
            end
        end
    end
    return terminal
end

local function set_level(episode, depth, terminals)
    current_level = {
        level_info = { episode = episode, depth = depth },
        terminals = terminals or {},
    }
    function current_level:entities()
        local index = 0
        return function()
            index = index + 1
            return self.terminals[index]
        end
    end
end

local function set_campaign_levels(episode, branch_index, blueprint)
    world.data = {
        current = 1,
        level = {
            { episode = episode, branch_index = branch_index, blueprint = blueprint, depth = 1 },
            { episode = episode, branch_index = branch_index, blueprint = blueprint, depth = 2 },
        },
    }
end

-- A previously downloaded map must be reset when the next episode starts.
set_saved_state(true)
set_campaign_levels(2, 9, "level_europa_biolabs")
set_level(2, 8, { make_terminal() })
LEVELMAP:on_enter_level({}, false)
assert(CONFIG.map_downloaded == false, "starting a new episode resets map_downloaded")
assert(player_state.attributes.map_downloaded == 0, "episode reset persists to the player config entity")
assert(CONFIG:is_map_downloaded() == false, "new episode starts without downloaded map")
assert(LEVELMAP.create_map() == "Download the map from a terminal!",
    "new episode does not render the map before download")

-- Unknown saved state on a level without terminals must default to not downloaded.
set_saved_state(nil)
set_campaign_levels(1, 6, "level_callisto_mines")
set_level(1, 2, {})
assert(CONFIG:is_map_downloaded() == false, "unknown state without terminal is not downloaded")
assert(LEVELMAP.create_map() == "Download the map from a terminal!",
    "level without terminals does not render an undownloaded map")

-- Old saves without the attribute still reconstruct state from terminal markers.
set_saved_state(nil)
local pending_terminal = make_terminal()
pending_terminal.event = { id = "event_pda_update", parent = pending_terminal }
set_level(1, 2, { pending_terminal })
assert(CONFIG:is_map_downloaded() == false, "terminal download marker means map is not downloaded")

set_saved_state(nil)
set_level(1, 2, { make_terminal() })
assert(CONFIG:is_map_downloaded() == true, "terminal without download marker means map was downloaded")
assert(player_state.attributes.map_downloaded == 1, "inferred state is persisted to the player config entity")

-- Mixed markers are still treated as not downloaded until a clean download clears them all.
set_saved_state(nil)
local clean_terminal = make_terminal()
local stale_terminal = make_terminal()
stale_terminal.event = { id = "event_pda_update", parent = stale_terminal }
set_level(1, 2, { clean_terminal, stale_terminal })
assert(CONFIG:is_map_downloaded() == false, "any remaining download marker means not downloaded")

-- Entering an eligible level attaches exactly one download option per terminal.
set_saved_state(false)
local terminal_a = make_terminal()
local terminal_b = make_terminal()
set_level(1, 2, { terminal_a, terminal_b })
LEVELMAP:on_enter_level({}, false)
assert(terminal_a.attach_count == 1 and terminal_b.attach_count == 1,
    "download option attached to each terminal")
LEVELMAP:on_enter_level({}, false)
assert(terminal_a.attach_count == 1 and terminal_b.attach_count == 1,
    "download option is not attached twice")

-- First-level terminals get no download option and map stays undownloaded.
set_saved_state(true)
local first_level_terminal = make_terminal()
set_level(1, 1, { first_level_terminal })
LEVELMAP:on_enter_level({}, false)
assert(CONFIG.map_downloaded == false and first_level_terminal.attach_count == 0,
    "first level resets state and has no terminal download option")
assert(player_state.attributes.map_downloaded == 0, "first-level reset persists to the player config entity")

-- Activating download removes every download marker on the level, not just the used one.
set_saved_state(false)
destroyed = {}
set_level(1, 2, { terminal_a, terminal_b })
local update_a = { id = "event_pda_update", parent = terminal_a }
local update_b = { id = "event_pda_update", parent = terminal_b }
terminal_a.event = update_a
terminal_b.event = update_b
local activated = {}
ecs = {
    parent = function(_, entity) return entity.parent end,
}
local hints = {}
ui = {
    set_hint = function(self_, text, id, duration)
        hints[#hints + 1] = { text = text, id = id, duration = duration }
    end,
    activate_terminal = function(self_, who, parent)
        activated[#activated + 1] = { who = who, parent = parent }
    end,
}
local callback_source = blueprints["event_pda_update"].callbacks.on_activate
local loader = loadstring or load
local on_activate = assert(loader("return " .. callback_source))()
local downloader = {}
on_activate(update_a, downloader, current_level)
assert(CONFIG.map_downloaded == true, "activation marks map downloaded")
assert(player_state.attributes.map_downloaded == 1,
    "activation persists downloaded state to the player config entity")
assert(#destroyed == 2, "activation destroys all terminal download markers")
assert(update_a.destroyed and update_b.destroyed, "both markers are destroyed")
assert(terminal_a.event == nil and terminal_b.event == nil, "terminals no longer offer download")
assert(#hints == 1 and #activated == 1, "activation still shows hint and reopens terminal")
assert(activated[1].who == downloader and activated[1].parent == terminal_a,
    "activation reopens the parent terminal for the player")

-- After a save/load (Lua memory reset), the persisted player entity attribute wins,
-- including on levels without terminals.
CONFIG.map_downloaded = nil
set_level(1, 2, {})
assert(CONFIG:is_map_downloaded() == true,
    "persisted state keeps the map downloaded after save/load on a terminal-less level")

-- A persisted "not downloaded" state also survives save/load on a terminal-less level.
set_saved_state(false)
CONFIG.map_downloaded = nil
set_level(1, 2, {})
assert(CONFIG:is_map_downloaded() == false,
    "persisted undownloaded state is not overridden on a terminal-less level")

print("map download state tests: ok")
