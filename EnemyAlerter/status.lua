-- @ref LLP 0002.000#status-effect-estimation — approximate active/new status summary model.
-- @ref LLP 0002.000#status-timer-contract — installed on_timer values are 10 ms units (100 = 1 s, 300 = 3 s).
local function attribute(entity, name, group)
  if entity and entity.attribute then
    if group ~= nil then
      return entity:attribute(name, group) or 0
    end
    return entity:attribute(name) or 0
  end
  local raw = entity and entity.attributes and entity.attributes[name]
  if type(raw) == "number" then return raw end
  if type(raw) == "table" and group ~= nil then return raw[group] or raw[1] or 0 end
  return 0
end

local function group_hash(name)
  if world and world.hash then return world:hash(name) end
  return name
end

local function clamp(value, min_value, max_value)
  return math.max(min_value, math.min(max_value, value))
end

local function truncate(value)
  if value >= 0 then return math.floor(value) end
  return math.ceil(value)
end

STATUS = {
  -- Normal base player action window (1 second). Installed status on_timer
  -- callbacks return 10 ms units: 100 = 1 s, 300 = 3 s. Exact timer phase and
  -- slowed-action duration are not exposed through the Lua status API, so tick
  -- timing stays approximate.
  window_ms = 1000,

  definitions = {
    bleed = {
      id = "bleed", name = "Bleed", child = "bleed", kind = "dot",
      resist = "bleed", damage_type = "internal", interval = 3000, decay = true, max_ticks = nil,
    },
    poisoned = {
      id = "poisoned", name = "Poison", child = "poisoned", kind = "dot",
      resist = "toxin", damage_type = "poison", interval = 1000, decay = true,
    },
    burning = {
      id = "burning", name = "Burn", child = "burning", kind = "dot",
      resist = "ignite", damage_type = "fire", interval = 1000, decay = true, cap = 50, uses_rmod = true,
    },
    acided = {
      id = "acided", name = "Acid", child = "acided", kind = "dot",
      resist = "acid", damage_type = "acid", interval = 1000, decay = false,
    },
    freeze = { id = "freeze", name = "Freeze", child = "freeze", kind = "control" },
    disrupted = { id = "disrupted", name = "Disrupt", child = "disrupted", kind = "control" },
    disabled = { id = "disabled", name = "Disable", child = "disabled", kind = "control" },
  },

  mitigate = function(self, damage_type, amount, armor_state)
    if ENEMY and ENEMY.calculate_damage then
      local protection = nil
      if armor_state and ENEMY.protection_info_from_state then
        protection = ENEMY:protection_info_from_state(group_hash(damage_type), false, armor_state)
      elseif ENEMY.protection_info then
        protection = ENEMY:protection_info(group_hash(damage_type), false)
      end
      if protection then
        return ENEMY:calculate_damage(amount, protection)
      end
    end
    return math.max(0, amount)
  end,

  tick_count = function(self, definition, window_ms)
    if definition.kind ~= "dot" then return 0 end
    local window = window_ms or self.window_ms
    return math.max(1, math.ceil(window / definition.interval))
  end,

  estimate_dot = function(self, player, child, definition, window_ms, armor_state)
    local amount = child.attributes and child.attributes.amount or 0
    amount = math.max(0, amount)
    local resist_id = definition.resist
    local resist = clamp(attribute(player, "resist", group_hash(resist_id)), 0, 100)
    if definition.id == "bleed" or definition.id == "poisoned" then
      if resist >= 100 then
        return 0, { amount_after = amount, ticks = 0 }
      end
    elseif definition.id == "burning" then
      local bresist = attribute(player, "resist", group_hash("ignite"))
      local rmod = child.attributes and child.attributes.rmod or 0
      resist = clamp(bresist, 0, 100)
      if resist > 0 and rmod > 0 then
        resist = math.max(0, resist - rmod)
      end
    end

    local ticks = self:tick_count(definition, window_ms)
    local total = 0
    local current = amount
    local applied_ticks = 0
    local detail = { armor_damage = 0 }
    for _ = 1, ticks do
      local tick_amount = current
      if definition.cap then
        tick_amount = math.min(tick_amount, definition.cap)
      end
      if tick_amount > 0 then
        total = total + self:mitigate(definition.damage_type, tick_amount, armor_state)
        applied_ticks = applied_ticks + 1
        -- @ref LLP 0002.000#status-effect-estimation — status ticks use the same damage_armor path.
        if armor_state and ENEMY and ENEMY.apply_armor_damage then
          local definition_data = nil
          if ENEMY.damage_type_definition then
            definition_data = ENEMY:damage_type_definition(group_hash(definition.damage_type))
          end
          local armor_multiplier = definition_data and definition_data.armor_damage or 1.0
          local armor_damage = truncate(tick_amount * armor_multiplier)
          if armor_damage > 0 then
            armor_state = ENEMY:apply_armor_damage(armor_state, armor_damage)
            detail.armor_damage = (detail.armor_damage or 0) + armor_damage
          end
        end
      end
      if definition.decay and current > 0 then
        local reduce = math.max(1, current * resist / 100)
        local next_amount = current - reduce
        if definition.cap then
          next_amount = math.min(next_amount, definition.cap)
        end
        current = next_amount
      end
    end
    return total, { amount_after = current, ticks = applied_ticks, armor_damage = detail.armor_damage or 0,
      armor_state = armor_state }
  end,

  analyze = function(self, player, enemies, armor_state)
    local working_armor_state = armor_state
    local summary = {
      window_ms = self.window_ms,
      entries = {},
      active_names = {},
      active_ids = {},
      tick_damage = 0,
      armor_damage = 0,
      has_active = false,
      new_risks = {},
      new_names = {},
      new_ids = {},
      has_new = false,
    }

    if player and player.child then
      -- @ref LLP 0002.000#status-effect-estimation — burning tick destroys freeze/bleed children.
      local burning_active = player:child(self.definitions.burning.child) ~= nil
      for _, definition in ipairs({
        self.definitions.bleed,
        self.definitions.poisoned,
        self.definitions.burning,
        self.definitions.acided,
        self.definitions.freeze,
        self.definitions.disrupted,
        self.definitions.disabled,
      }) do
        local child = player:child(definition.child)
        local removed_by_burning = burning_active
          and (definition.id == "bleed" or definition.id == "freeze")
        if child and not removed_by_burning then
          local damage = 0
          local detail = {}
          if definition.kind == "dot" then
            damage, detail = self:estimate_dot(player, child, definition, nil, working_armor_state)
            if detail.armor_state then
              working_armor_state = detail.armor_state
              summary.armor_damage = summary.armor_damage + (detail.armor_damage or 0)
            end
          end
          table.insert(summary.entries, {
            id = definition.id,
            name = definition.name,
            kind = definition.kind,
            damage = damage,
            approx = true,
            ticks = detail.ticks or 0,
          })
          table.insert(summary.active_names, definition.name)
          summary.active_ids[definition.id] = true
          summary.tick_damage = summary.tick_damage + damage
          summary.has_active = true
          if detail.armor_damage then
            summary.entries[#summary.entries].armor_damage = detail.armor_damage
          end
        end
      end
    end

    if enemies then
      for _, enemy_data in ipairs(enemies) do
        if enemy_data.new_status_risks then
          for _, risk in ipairs(enemy_data.new_status_risks) do
            if not summary.new_ids[risk.id] then
              summary.new_ids[risk.id] = true
              table.insert(summary.new_risks, risk)
              table.insert(summary.new_names, risk.name)
              summary.has_new = true
            end
          end
        end
      end
    end

    if armor_state then
      summary.armor_state_after = working_armor_state
    end
    summary.line = nil
    summary.new_line = nil
    if summary.has_active then
      summary.line = string.format("Status: ~%.0f %s", summary.tick_damage,
        table.concat(summary.active_names, ", "))
    end
    if summary.has_new then
      summary.new_line = "New: " .. table.concat(summary.new_names, ", ")
    end
    return summary
  end,
}
