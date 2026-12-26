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
    armor_state = nil,
    status_summary = nil,
    unsupported_count = 0,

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
        self.armor_state = ENEMY:initial_armor_state()
        self.unsupported_count = 0

---@diagnostic disable-next-line: undefined-field
        for e in ENEMY.level:targets(player, 14) do
            -- @ref LLP 0002.000#scripted-attack-approximations — filter friendly/pet and disabled/stunned AI.
            if ENEMY:is_eligible(e) then
                local data = ENEMY:analyze(e)
                table.insert(self.enemies, data)
                if data.unsupported then
                    self.unsupported_count = self.unsupported_count + 1
                end
                LOGGER:debug("Created " .. data:tostring())
            end
        end

        self:sort_enemies()
        -- @ref LLP 0002.000#status-effect-estimation — summarize active status ticks and carry armor state into shots.
        if STATUS then
            self.status_summary = STATUS:analyze(player, self.enemies, self.armor_state)
            if self.status_summary and self.status_summary.armor_state_after then
                self.armor_state = self.status_summary.armor_state_after
            end
        else
            self.status_summary = nil
        end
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
    -- @ref LLP 0002.000#armor-depletion-across-shots — defined enemy order: descending displayed chance to hit, then per-enemy shot order.
    sort_enemies = function(self)
        table.sort(self.enemies, function(a, b)
            return (a.chance_to_hit or 0) > (b.chance_to_hit or 0)
        end)
    end,

    --- Creates a list of chances based on enemy data.
    -- @ref LLP 0002.000#native-critical-resolution — preserve per-shot mitigated damage outcomes.
    create_chances = function(self)
        local function add_chances(enemy_data)
            if enemy_data.shots and (enemy_data.outcomes or enemy_data.damage) then
                for _ = 1, enemy_data.shots do
                    table.insert(self.chances, {
                        chance_to_hit = enemy_data.chance_to_hit,
                        damage = enemy_data.damage,
                        outcomes = enemy_data.outcomes,
                        enemy_data = enemy_data,
                    })
                end
            end
        end
        for _, enemy_data in ipairs(self.enemies) do
            add_chances(enemy_data)
            -- @ref LLP 0002.000#armor-depletion-across-shots — extra same-turn attacks follow the selected attack in defined order.
            for _, extra in ipairs(enemy_data.extra_attacks or {}) do
                add_chances(extra)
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
    -- @ref LLP 0000.002#approximate-marker-semantics — track approximation per damage path/band.
    calculate_odds = function(self)
        local function add_distribution(distribution, damage, probability, approx)
            local entry = distribution[damage]
            if not entry then
                entry = { probability = 0, approx = false }
                distribution[damage] = entry
            end
            entry.probability = entry.probability + probability
            entry.approx = entry.approx or approx
        end

        local distribution = { [0] = { probability = 1.0, approx = false } }
        local has_stateful = false
        if ENEMY and ENEMY.shot_outcomes_for_armor then
            for _, shot in ipairs(self.chances) do
                if shot.enemy_data and shot.enemy_data.raw_tiers then
                    has_stateful = true
                    break
                end
            end
        end

        if has_stateful then
            -- @ref LLP 0002.000#armor-depletion-across-shots — sequence shots with shared armor health state.
            local initial_armor = self.armor_state
            if not initial_armor then
                initial_armor = ENEMY:initial_armor_state()
            end
            local states = {
                { total = 0, armor = initial_armor, probability = 1.0, approx = false },
            }
            for _, shot in ipairs(self.chances) do
                local next_states = {}
                local stateful_shot = shot.enemy_data and shot.enemy_data.raw_tiers
                for _, entry in ipairs(states) do
                    if stateful_shot then
                        local events = ENEMY:shot_outcomes_for_armor(shot.enemy_data, entry.armor)
                        for _, event in ipairs(events) do
                            local chance = event.chance or 0
                            if chance > 0 then
                                local event_damage = math.max(0, math.floor(event.damage or 0))
                                local total = entry.total + event_damage
                                local armor = event.armor_state or entry.armor
                                local key = ENEMY:armor_state_key(armor) .. "|" .. tostring(total)
                                local target = next_states[key]
                                if not target then
                                    target = { total = total, armor = armor, probability = 0, approx = false }
                                    next_states[key] = target
                                end
                                target.probability = target.probability + entry.probability * chance
                                local event_approx = event.approx == true
                                    or (shot.enemy_data and shot.enemy_data.approximate and event_damage > 0)
                                    or false
                                target.approx = target.approx or entry.approx or event_approx
                            end
                        end
                    else
                        local outcomes = shot.outcomes
                        if not outcomes then
                            local chance = math.max(0, math.min(100, shot.chance_to_hit or 0)) / 100
                            local damage = math.max(0, math.floor(shot.damage or 0))
                            outcomes = {}
                            if 1 - chance > 0 then
                                table.insert(outcomes, { damage = 0, chance = 1 - chance })
                            end
                            if chance > 0 then
                                table.insert(outcomes, { damage = damage, chance = chance })
                            end
                        end
                        for _, outcome in ipairs(outcomes) do
                            local chance = outcome.chance or 0
                            if chance > 0 then
                                local outcome_damage = math.max(0, math.floor(outcome.damage or 0))
                                local total = entry.total + outcome_damage
                                local armor = entry.armor
                                local key = ENEMY:armor_state_key(armor) .. "|" .. tostring(total)
                                local target = next_states[key]
                                if not target then
                                    target = { total = total, armor = armor, probability = 0, approx = false }
                                    next_states[key] = target
                                end
                                target.probability = target.probability + entry.probability * chance
                                local outcome_approx = outcome.approx == true
                                    or (shot.enemy_data and shot.enemy_data.approximate and outcome_damage > 0)
                                    or false
                                target.approx = target.approx or entry.approx or outcome_approx
                            end
                        end
                    end
                end
                local keys = {}
                for key in pairs(next_states) do
                    table.insert(keys, key)
                end
                table.sort(keys)
                states = {}
                for _, key in ipairs(keys) do
                    if next_states[key].probability > 0 then
                        table.insert(states, next_states[key])
                    end
                end
            end
            distribution = {}
            for _, entry in ipairs(states) do
                add_distribution(distribution, entry.total, entry.probability, entry.approx)
            end
        else
            for _, shot in ipairs(self.chances) do
                local next_distribution = {}
                if shot.outcomes then
                    -- @ref LLP 0002.000#native-critical-resolution — convolve native hit/crit/armor outcomes including zero.
                    for total_damage, entry in pairs(distribution) do
                        for _, outcome in ipairs(shot.outcomes) do
                            local chance = outcome.chance or 0
                            if chance > 0 then
                                local outcome_damage = math.max(0, math.floor(outcome.damage or 0))
                                local outcome_approx = outcome.approx == true
                                    or (shot.enemy_data and shot.enemy_data.approximate and outcome_damage > 0)
                                    or false
                                add_distribution(next_distribution, total_damage + outcome_damage,
                                    entry.probability * chance, entry.approx or outcome_approx)
                            end
                        end
                    end
                else
                    local chance_to_hit = math.max(0, math.min(100, shot.chance_to_hit or 0)) / 100
                    local shot_damage = math.max(0, math.floor(shot.damage or 0))
                    local hit_approx = shot.enemy_data and shot.enemy_data.approximate and shot_damage > 0 or false
                    for total_damage, entry in pairs(distribution) do
                        add_distribution(next_distribution, total_damage,
                            entry.probability * (1 - chance_to_hit), entry.approx)
                        add_distribution(next_distribution, total_damage + shot_damage,
                            entry.probability * chance_to_hit, entry.approx or hit_approx)
                    end
                end
                distribution = next_distribution
            end
        end

        self.damage_odds = {}
        for damage, entry in pairs(distribution) do
            if damage > 0 and entry.probability > 0 then
                -- @ref LLP 0000.002#approximate-marker-semantics — only bands containing positive approximate damage are marked.
                table.insert(self.damage_odds, {
                    odd = entry.probability * 100,
                    damage = damage,
                    approx = entry.approx == true,
                })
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
