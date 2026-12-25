-- Base progression curve; JH scales the XP thresholds with progression.multiplier.
local XP_PER_LEVEL_NEEDED = {
    200, 400, 600, 800, 1000, 1200, 1400, 1600, 1800,
    2000, 2200, 2400, 2600, 2800, 3000, 3200, 3400, 3600, 3800,
}

--- Calculates the player level based on experience and JH's progression multiplier.
-- @param experience The current experience points of the player.
-- @param multiplier The current progression multiplier from the player entity.
-- @return The calculated level of the player.
-- @ref LLP 0002#findings — account for run-specific progression when suppressing level-up UI.
local function calculate_level(experience, multiplier)
    multiplier = multiplier or 1.0
    local total_xp = 0

    for level = 1, #XP_PER_LEVEL_NEEDED do
        total_xp = total_xp + math.floor(XP_PER_LEVEL_NEEDED[level] * multiplier)
        if experience < total_xp then
            return level
        end
    end

    return #XP_PER_LEVEL_NEEDED + 1
end

ANALYZER = {
    health_current = 100,
    health_before = 100,
    enemies = {},
    prev_enemies = {},
    chances = {},
    prev_xp = 0,
    current_xp = 0,
    prev_progression_multiplier = 1.0,
    progression_multiplier = 1.0,

    --- Initializes the analyzer by resetting values and gathering enemy data.
    initialize = function(self)
        self.prev_enemies = self.enemies
        self.enemies = {}
        self.chances = {}
        self.prev_xp = self.current_xp

        local player = world:get_player()
        self.prev_progression_multiplier = self.progression_multiplier
        self.progression_multiplier = player.progression.multiplier or 1.0
        self.current_xp = player.progression.experience
        ENEMY:initialize()

---@diagnostic disable-next-line: undefined-field
        for e in ENEMY.level:targets(player, 14) do
            if e.data and e.data.ai then
                local data = ENEMY:analyze(e)
                table.insert(self.enemies, data)
                LOGGER:debug("Created " .. data:tostring())
            end
        end

        self:sort_enemies()
        self:create_chances()
        self:calculate_odds()
    end,

    --- Checks if the player will level up based on current experience.
    -- @return True if the player will level up, false otherwise.
    will_level_up = function(self)
        local prev_level = calculate_level(self.prev_xp, self.prev_progression_multiplier)
        local current_level = calculate_level(self.current_xp, self.progression_multiplier)
        local result = prev_level < current_level

        LOGGER:debug(string.format("prev_level=%d, current_level=%d, cxp=%d, xp_mult=%.2f, will_level=%s",
            prev_level, current_level, self.current_xp, self.progression_multiplier, tostring(result)))
        return result
    end,

    --- Stores the player's current health for later comparison.
    -- @param player The player entity.
    store_health = function(self, player)
        self.health_before = self.health_current
        self.health_current = player.health.current
    end,

    --- Sorts the enemies based on their chance to hit.
    sort_enemies = function(self)
        table.sort(self.enemies, function(a, b)
            return (a.chance_to_hit or 0) > (b.chance_to_hit or 0)
        end)
    end,

    --- Creates a list of chances based on enemy data.
    create_chances = function(self)
        for _, enemy_data in pairs(self.enemies) do
            if enemy_data.shots and enemy_data.damage then
                for _ = 1, enemy_data.shots do
                    table.insert(self.chances, { chance_to_hit = enemy_data.chance_to_hit, damage = enemy_data.damage })
                end
            end
        end
        LOGGER:debug("Chances count=" .. #self.chances)
    end,

    --- Counts the number of visible enemies.
    -- @return The number of visible enemies.
    visible_enemies = function(self)
        return #self.enemies
    end,

    --- Counts the number of previously visible enemies.
    -- @return The number of previously visible enemies.
    prev_visible_enemies = function(self)
        return #self.prev_enemies
    end,

    --- Finds an enemy in the current list based on its ID.
    -- @param enemy The enemy to search for.
    -- @return The enemy data if found, nil otherwise.
    find_enemy = function(self, enemy)
        local search_id = tostring(enemy)
        for _, e in pairs(self.enemies) do
            if e.id == search_id then return e end
        end
        return nil
    end,

    --- Calculates exact total-damage probabilities across independent shots.
    -- @ref LLP 0002#findings — include both hit and miss outcomes for every shot.
    -- @ref LLP 0002.000#probability-and-performance-contract — preserve mass and merge equivalent damage states.
    calculate_odds = function(self)
        local distribution = { [0] = 1.0 }
        for _, shot in ipairs(self.chances) do
            local chance_to_hit = math.max(0, math.min(100, shot.chance_to_hit or 0)) / 100
            local shot_damage = math.max(0, math.floor(shot.damage or 0))
            local next_distribution = {}

            for total_damage, probability in pairs(distribution) do
                local miss_damage = total_damage
                next_distribution[miss_damage] = (next_distribution[miss_damage] or 0) +
                    probability * (1 - chance_to_hit)

                local hit_damage = total_damage + shot_damage
                next_distribution[hit_damage] = (next_distribution[hit_damage] or 0) +
                    probability * chance_to_hit
            end
            distribution = next_distribution
        end

        self.damage_odds = {}
        for damage, probability in pairs(distribution) do
            if damage > 0 and probability > 0 then
                table.insert(self.damage_odds, { odd = probability * 100, damage = damage })
            end
        end

        table.sort(self.damage_odds, function(a, b)
            if a.odd == b.odd then return a.damage < b.damage end
            return a.odd > b.odd
        end)

        LOGGER:debug("Created " .. #self.damage_odds .. " odds")
        for _, p in pairs(self.damage_odds) do
            LOGGER:trace(string.format("odd %.f%%=%i dmg", p.odd, p.damage))
        end
    end,
}
