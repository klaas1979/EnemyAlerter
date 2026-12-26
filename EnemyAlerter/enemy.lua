-- @ref LLP 0002.000#effective-attribute-inputs — prefer the game's aggregated effective attributes.
local function effective_attribute(entity, name, group, fallback)
  if entity and entity.attribute then
    local value
    if group ~= nil then
      value = entity:attribute(name, group)
    else
      value = entity:attribute(name)
    end
    if value ~= nil then
      return value
    end
  end
  local raw = entity and entity.attributes and entity.attributes[name]
  if raw ~= nil then
    return raw
  end
  return fallback
end

local function effective_multiplier(entity, name, group, fallback)
  if not (entity and entity.synthetic) and world and world.get_attribute_mul and entity then
    local value
    if group ~= nil then
      value = world:get_attribute_mul(entity, name, group)
    else
      value = world:get_attribute_mul(entity, name)
    end
    if value ~= nil then
      return value
    end
  end
  local raw = entity and entity.attributes and entity.attributes[name]
  if raw ~= nil then
    return raw
  end
  return fallback or 1.0
end

local function synthetic_weapon(attributes, weapon_data)
  local weapon = {
    synthetic = true,
    attributes = attributes or {},
    weapon = weapon_data or {},
  }
  weapon.attribute = function(self, name, group)
    local value = self.attributes[name]
    if type(value) == "table" then
      if group ~= nil then
        return value[group] or value[1] or 0
      end
      return value[1] or 0
    end
    return value or 0
  end
  return weapon
end

local function hash_name(name)
  if world and world.hash then
    return world:hash(name)
  end
  return name
end

-- Native `trunc(float)` / `cvttss2si` truncates toward zero.
local function truncate(value)
  if value >= 0 then
    return math.floor(value)
  end
  return math.ceil(value)
end

local function round_nearest(value)
  -- Native hit chance is computed in float32 and rounded with math::round.
  -- Small epsilon compensates Lua double rounding at exact .5 boundaries.
  if value >= 0 then
    return math.floor(value + 0.5 + 1e-9)
  end
  return math.ceil(value - 0.5 - 1e-9)
end

-- Native damage_type_data defaults: min_damage=1, armor_mult=1.0, armor_damage=1.0.
-- Only overrides observed in the installed damage-type blueprints are listed.
-- @ref LLP 0002.000#native-damage-and-protection-pipeline — damage-type blueprint defaults and overrides.
local DAMAGE_TYPE_OVERRIDES = {
  { name = "punch",    min_damage = 0, armor_mult = 1.0, armor_damage = 0.0 },
  { name = "toxin",    min_damage = 0, armor_mult = 0.0, armor_damage = 0.0 },
  { name = "poison",   min_damage = 0, armor_mult = 0.0, armor_damage = 0.0 },
  { name = "emp",      min_damage = 0, armor_mult = 0.0, armor_damage = 0.0 },
  { name = "fire",     min_damage = 0, armor_mult = 1.0, armor_damage = 1.0 },
  { name = "plasma",   min_damage = 1, armor_mult = 1.0, armor_damage = 1.5 },
  { name = "acid",     min_damage = 1, armor_mult = 5.0, armor_damage = 3.0 },
  { name = "internal", min_damage = 0, armor_mult = 0.0, armor_damage = 0.0 },
}

ENEMY = {
  level = nil,
  player = nil,
  player_position = nil,
  player_evasion = 0,
  player_cover_mod = 0,

  initialize = function(self)
    self.level = world:get_level()
    self.player = world:get_player()
    self.player_position = world:get_position(self.player)
    self.player_evasion = effective_attribute(self.player, "evasion", nil, 0)
    self.player_cover_mod = effective_attribute(self.player, "cover_mod", nil, 0)
  end,

  create_data = function(self)
    return {
      id = nil,
      weapon_damage = 0,
      damage = 0, -- native attack_info.damage (pre-mitigation, after damage modifiers)
      damage_add = 0,
      damage_type = nil,
      damage_type_mult = 1.0,
      shots = 1, -- JH treats a missing shots attribute as one shot.
      is_shotgun = false,
      approximate = false,
      cover_fraction = 0,
      cover_effective = 0,
      cover_mult = 1.0,
      is_melee = false,
      weapon_type = nil,
      weapon_group = nil,
      distance = nil,
      straight_distance = nil,
      min_distance = 0,
      opt_distance = 1,
      max_distance = 1,
      weapon_accuracy = 0,
      effective_accuracy = 0,
      damage_mult = 1.0,
      crit_chance = 0,
      crit_damage = 0,
      crit_chance_after_defence = 0,

      cover = 0,
      accuracy = 100,
      chance_to_hit = 100,
      protection = nil,
      outcomes = nil,
      new_status_risks = {},
      pattern = "normal",
      scripted_wait = false,
      unsupported = false,
      extra_attacks = {},

      ---@diagnostic disable-next-line: redefined-local
      set_weapon = function(self, weapon)
        if weapon then
          local group = weapon.weapon and weapon.weapon.group
          local weapon_type = weapon.weapon and weapon.weapon.type
          self.weapon_group = group
          self.weapon_type = weapon_type
          self.damage_type = weapon.weapon and weapon.weapon.damage_type
          self.is_melee = weapon_type == hash_name("melee")
          local wa = weapon.attributes
          if wa then
            if wa.damage then
              self.weapon_damage = wa.damage
            end
            if wa.shots then
              self.shots = wa.shots
            end
            local min_distance = effective_attribute(weapon, "min_distance", group, nil)
            local opt_distance = effective_attribute(weapon, "opt_distance", group, nil)
            local max_distance = effective_attribute(weapon, "max_distance", group, nil)
            if min_distance and min_distance > 0 then
              self.min_distance = min_distance
            elseif wa.min_distance then
              self.min_distance = wa.min_distance
            end
            if opt_distance and opt_distance > 0 then
              self.opt_distance = opt_distance
            else
              self.opt_distance = wa.opt_distance
            end
            if max_distance and max_distance > 0 then
              self.max_distance = max_distance
            else
              self.max_distance = wa.max_distance
            end
            local weapon_accuracy = effective_attribute(weapon, "accuracy", group, wa.accuracy or 0)
            self.weapon_accuracy = weapon_accuracy or 0
          end
        end
      end,

      ---@diagnostic disable-next-line: redefined-local
      weapon_chance_to_hit = function(self)
        local result = 1.0
        if self.min_distance and self.distance < self.min_distance then
          result = (self.min_distance - self.distance) / self.min_distance
        elseif self.max_distance and self.distance > self.max_distance then
          result = 0.0
        elseif self.opt_distance and self.max_distance and self.distance > self.opt_distance then
          local steps = (self.max_distance - self.opt_distance)
          result = (steps - (self.distance - self.opt_distance)) / steps
        elseif self.opt_distance and self.distance <= self.opt_distance then
          result = 1.0
        elseif self.distance > 1.5 then
          result = 0.0
        end
        return result
      end,

      ---@diagnostic disable-next-line: redefined-local
      tostring = function(self)
        return string.format(
          "wpn_dxs=%ix%i dmg_mult=%.2f calc_dmg=%i cth=%.f%% dst=%.1f rng=%i/%i/%i, cov=%.2f, shotgun=%s",
          self.weapon_damage or 0, self.shots or 1, self.damage_mult or 1, self.damage or 0,
          self.chance_to_hit or 100, self.distance or 1, self.min_distance or 0, self.opt_distance or 1,
          self.max_distance or 1, self.cover or 0, tostring(self.is_shotgun))
      end,
    }
  end,

  -- @ref LLP 0002#findings — JH exposes weapons by index; enemies can carry melee and ranged weapons.
  collect_weapons = function(self, enemy)
    local weapons = {}
    local index = 0
    while index < 16 do
      local weapon = enemy:get_weapon(index)
      if not weapon then break end
      table.insert(weapons, weapon)
      index = index + 1
    end
    return weapons
  end,

  blueprint_id = function(self, enemy)
    if world and world.get_id and enemy then
      local ok, id = pcall(world.get_id, world, enemy)
      if ok and id ~= nil then
        return id
      end
    end
    return nil
  end,

  -- @ref LLP 0002.000#scripted-attack-approximations — exclude friendly/pet and disabled/stunned enemies.
  is_eligible = function(self, enemy)
    if not (enemy and enemy.data and enemy.data.ai) then
      return false
    end
    if enemy.data.disabled or enemy.data.is_player then
      return false
    end
    if enemy.data.ai.state == "pet" then
      return false
    end
    if enemy.child then
      if enemy:child("disabled") or enemy:child("stunned") or enemy:child("friendly") then
        return false
      end
    end
    if effective_attribute(enemy, "friendly", nil, 0) ~= 0 then
      return false
    end
    return true
  end,

  find_weapon_by_type = function(self, weapons, type_name)
    local type_hash = hash_name(type_name)
    for _, weapon in ipairs(weapons) do
      if weapon.weapon and weapon.weapon.type == type_hash then
        return weapon
      end
    end
    return nil
  end,

  first_ranged_weapon = function(self, weapons, exclude_mortar)
    local melee_hash = hash_name("melee")
    local mortar_hash = hash_name("mortar")
    for _, weapon in ipairs(weapons) do
      if weapon.weapon and weapon.weapon.type ~= melee_hash then
        if not (exclude_mortar and weapon.weapon.type == mortar_hash) then
          return weapon
        end
      end
    end
    return nil
  end,

  weapon_empty = function(self, weapon)
    return weapon and weapon.clip and weapon.clip.count ~= nil and weapon.clip.count <= 0
  end,

  can_see_player = function(self, enemy)
    if self.level and self.level.can_see_entity and self.player then
      local vision = (enemy and enemy.data and enemy.data.ai and enemy.data.ai.vision) or 8
      local ok, result = pcall(self.level.can_see_entity, self.level, enemy, self.player, vision)
      if ok and result ~= nil then
        return result and true or false
      end
    end
    return true
  end,

  scripted_child_weapon = function(self, enemy, child_id)
    if enemy and enemy.child then
      local weapon = enemy:child(child_id)
      if weapon and weapon.weapon then
        return weapon
      end
    end
    return nil
  end,

  -- @ref LLP 0002.000#scripted-attack-approximations — decoded positive/negative explosion circle/falloff.
  explosion_splash_factor = function(self, target, radius)
    if not (target and self.player_position and radius and radius ~= 0) then
      return 0.0
    end
    local magnitude = math.abs(radius)
    local dx = (target.x or 0) - (self.player_position.x or 0)
    local dy = (target.y or 0) - (self.player_position.y or 0)
    local distance_squared = dx * dx + dy * dy
    local cover_radius = magnitude + 0.5
    if distance_squared >= cover_radius * cover_radius then
      return 0.0
    end
    -- The decoded negative-radius branch keeps the abs(radius) falloff ring
    -- but excludes the centre cell; positive radius includes it.
    if radius < 0 and distance_squared == 0 then
      return 0.0
    end
    if magnitude == 1 then
      return 1.0
    end
    local distance = math.floor(math.sqrt(distance_squared))
    local factor = (2 * magnitude - distance) / (2 * magnitude)
    return math.max(0.0, math.min(1.0, factor))
  end,

  -- @ref LLP 0002.000#scripted-attack-approximations — native level::fire splash_mod scaling.
  explosion_target_factor = function(self, target, radius, splash_mod)
    local factor = self:explosion_splash_factor(target, radius)
    if factor <= 0 then
      return 0.0
    end
    if splash_mod ~= nil and splash_mod ~= 1.0 then
      factor = factor * splash_mod
    end
    return math.max(0.0, factor)
  end,

  -- @ref LLP 0002.000#scripted-attack-approximations — native level::fire evasion roll halves splash factor.
  explosion_evasion_chance = function(self, evasion)
    local chance = (evasion or 0) * 0.01
    return math.max(0.0, math.min(1.0, chance))
  end,

  -- @ref LLP 0002.000#scripted-attack-approximations — known scripted attack callbacks and conservative states.
  resolve_scripted_attack = function(self, enemy, weapons, distance)
    local ai = enemy and enemy.data and enemy.data.ai or {}
    -- @ref LLP 0002.000#scripted-attack-approximations — action-triggered self-destruct callbacks are not normal AI weapon selection.
    -- @ref LLP 0002.000#attack-pattern-inventory — watcher/fanatic self-destruct families are explicitly unsupported.
    local blueprint = self:blueprint_id(enemy)
    local watcher_patterns = {
      watcher = true,
      cryowatcher = true,
      pyrowatcher = true,
      exalted_watcher = true,
    }
    -- @ref LLP 0002.000#scripted-attack-approximations — self-destruct damage is included conservatively as a direct hit.
    if (enemy and enemy.data and enemy.data.is_watcher) or watcher_patterns[blueprint] then
      local attributes = { damage = 40, shots = 1, explosion = 2 }
      if blueprint == "cryowatcher" then
        attributes.slevel = { cold = 3 }
      end
      return {
        handled = true,
        pattern = "watcher_self_destruct",
        approximate = true,
        unsupported = false,
        weapon = synthetic_weapon(attributes, {
          group = hash_name("env"),
          damage_type = hash_name("slash"),
        }),
        explosion_targets = self.player_position,
      }
    end
    if blueprint == "fanatic1" then
      local difficulty = type(DIFFICULTY) == "number" and DIFFICULTY or 3
      difficulty = math.max(0, math.min(3, difficulty))
      return {
        handled = true,
        pattern = "fanatic_self_destruct",
        approximate = true,
        unsupported = false,
        weapon = synthetic_weapon({
          damage = 15 + 10 * difficulty,
          shots = 1,
          explosion = 2,
        }, {
          group = hash_name("env"),
          damage_type = hash_name("slash"),
        }),
        explosion_targets = self.player_position,
      }
    end
    local scripted = ai.do_attack
    if not scripted then
      return nil
    end
    local specs = {
      do_mortar_attack = { pattern = "mortar", weapon = "mortar", wait_unless = "mortar" },
      do_dual_mortar_attack = { pattern = "dual_mortar", weapon = "mortar", wait_unless = "mortar",
        multi_shots = "mortar", default_shots = 2 },
      do_cryomancer_mortar_attack = { pattern = "cryomancer_mortar", weapon = "mortar", wait_unless = "mortar" },
      do_charged_attack = { pattern = "charged", weapon = "first_or_selected", wait_unless = "charged" },
      sentry_attack = { pattern = "sentry", weapon = "ranged" },
      sentry_launcher_attack = { pattern = "sentry_launcher", weapon = "ranged", wait_unless = "targeted" },
      boss_s2_attack = { pattern = "boss", weapon = "auto", multi_shots = "mortar" },
      tank_mech_do_attack = { pattern = "tank_mech", weapon = "tank_mech_auto" },
      cboss_do_attack = { pattern = "cboss", weapon = "cboss_auto" },
    }
    local spec = specs[scripted]
    if not spec then
      return {
        handled = true,
        unsupported = true,
        pattern = "unsupported:" .. tostring(scripted),
        approximate = true,
        weapon = self:select_weapon(enemy, weapons, distance) or weapons[1],
      }
    end

    local wait = false
    local pattern = spec.pattern
    local weapon = nil
    local shots_override = nil
    local explosion_targets = nil
    local state = ai.state

    if scripted == "tank_mech_do_attack" or scripted == "cboss_do_attack" then
      local prefix = scripted == "tank_mech_do_attack" and "tank_mech" or "cboss"
      local mortar_child = self:scripted_child_weapon(enemy, prefix .. "_mortar")
      local mortar_weapon = self:find_weapon_by_type(weapons, "mortar") or mortar_child
      if state == prefix .. "_bulwarked" then
        pattern = prefix .. "_bulwarked"
        weapon = mortar_weapon or self:first_ranged_weapon(weapons, false) or self:select_weapon(enemy, weapons, distance) or weapons[1]
        if ai.mortar and type(ai.mortar) == "table" and #ai.mortar > 0 then
          shots_override = #ai.mortar
          explosion_targets = ai.mortar
        else
          wait = true
        end
      else
        weapon = self:scripted_child_weapon(enemy, prefix .. "_auto")
          or self:first_ranged_weapon(weapons, true)
          or self:select_weapon(enemy, weapons, distance)
          or weapons[1]
      end
    elseif scripted == "boss_s2_attack" then
      local visible = self:can_see_player(enemy)
      local mortar_child = self:scripted_child_weapon(enemy, "boss_mortar")
      local mortar_weapon = self:find_weapon_by_type(weapons, "mortar") or mortar_child
      local auto_child = self:scripted_child_weapon(enemy, "boss_auto_weapon")
      local auto_weapon = auto_child or self:first_ranged_weapon(weapons, true)
      if ai.mortar and type(ai.mortar) == "table" and #ai.mortar > 0 then
        pattern = "boss_mortar"
        weapon = mortar_weapon or auto_weapon or self:select_weapon(enemy, weapons, distance) or weapons[1]
        shots_override = #ai.mortar
        explosion_targets = ai.mortar
      elseif (ai.deploying and ai.deploying >= 0) or ((ai.tick or 0) % 5 == 0)
          or ((not visible) and ((ai.tick or 0) % 3 == 0)) then
        wait = true
        weapon = auto_weapon or self:select_weapon(enemy, weapons, distance) or weapons[1]
      elseif visible then
        weapon = auto_weapon or self:select_weapon(enemy, weapons, distance) or weapons[1]
      else
        wait = true
        weapon = auto_weapon or self:select_weapon(enemy, weapons, distance) or weapons[1]
      end
    else
      if spec.wait_unless and not ai[spec.wait_unless] then
        wait = true
      end
      if spec.weapon == "mortar" then
        weapon = self:find_weapon_by_type(weapons, "mortar") or self:first_ranged_weapon(weapons, false)
      elseif spec.weapon == "ranged" then
        weapon = self:first_ranged_weapon(weapons, false)
      elseif spec.weapon == "first_or_selected" then
        weapon = weapons[1] or self:select_weapon(enemy, weapons, distance)
      elseif spec.weapon == "auto" then
        weapon = self:first_ranged_weapon(weapons, true) or self:select_weapon(enemy, weapons, distance)
      end
      if (spec.pattern == "sentry" or spec.pattern == "sentry_launcher") and self:weapon_empty(weapon) then
        wait = true
      end
      if spec.multi_shots and ai[spec.multi_shots] and type(ai[spec.multi_shots]) == "table" then
        shots_override = #ai[spec.multi_shots]
        if shots_override < 1 and spec.default_shots then
          shots_override = spec.default_shots
        end
        explosion_targets = ai[spec.multi_shots]
      elseif spec.default_shots and ai[spec.multi_shots] then
        shots_override = spec.default_shots
      end
      if not wait and ai.mortar ~= nil and
          (pattern == "mortar" or pattern == "dual_mortar" or pattern == "cryomancer_mortar") then
        explosion_targets = ai.mortar
      end
    end

    weapon = weapon or self:select_weapon(enemy, weapons, distance) or weapons[1]
    if (pattern == "sentry" or pattern == "sentry_launcher") and self:weapon_empty(weapon) then
      wait = true
    end

    return {
      handled = true,
      pattern = pattern,
      approximate = true,
      wait = wait,
      unsupported = false,
      weapon = weapon,
      shots_override = shots_override,
      explosion_targets = explosion_targets,
    }
  end,

  -- @ref LLP 0002#findings — normal AI uses melee only in reach and otherwise its first ranged weapon.
  select_weapon = function(self, enemy, weapons, distance)
    local melee_weapon = nil
    local ranged_weapon = nil
    local melee_hash = world:hash("melee")
    for _, weapon in ipairs(weapons) do
      if weapon.weapon then
        if weapon.weapon.type == melee_hash then
          if not melee_weapon then
            melee_weapon = weapon
          end
        elseif not ranged_weapon then
          ranged_weapon = weapon
        end
      end
    end

    local ai = (enemy.data and enemy.data.ai) or {}
    local melee_count = ai.melee or 0
    local can_melee = true
    if self.level and self.level.can_melee then
      can_melee = self.level:can_melee(enemy, self.player_position)
    end

    if distance < 3 and melee_count > 0 and can_melee and melee_weapon then
      return melee_weapon
    end
    return ranged_weapon or melee_weapon or weapons[1]
  end,

  -- Native get_attack_info uses the aggregating attribute helper for the attacker
  -- and selected weapon. The selected weapon is already part of the attacker's
  -- descendant aggregate; isolate non-selected weapon contributions so one
  -- selected attack is modeled while attached buffs/modifiers are retained.
  -- @ref LLP 0002.000#native-attack-information — effective attribute isolation.
  effective_selected_add = function(self, enemy, weapons, selected, name, group, fallback)
    local selected_value = effective_attribute(selected, name, group, nil)
    if selected_value == nil then
      selected_value = fallback or 0
    end
    if enemy and enemy.attribute then
      local aggregated = effective_attribute(enemy, name, group, nil)
      if aggregated ~= nil then
        local weapons_sum = 0
        for _, weapon in ipairs(weapons) do
          weapons_sum = weapons_sum + (effective_attribute(weapon, name, group, 0) or 0)
        end
        return (aggregated - weapons_sum) + selected_value
      end
    end
    return selected_value
  end,

  effective_selected_mul = function(self, enemy, weapons, selected, name, group, fallback)
    local selected_value = effective_multiplier(selected, name, group, fallback)
    if enemy then
      local aggregated = effective_multiplier(enemy, name, group, fallback)
      local weapons_product = 1.0
      for _, weapon in ipairs(weapons) do
        weapons_product = weapons_product * effective_multiplier(weapon, name, group, 1.0)
      end
      local enemy_only = aggregated
      if weapons_product ~= 0 then
        enemy_only = aggregated / weapons_product
      end
      return enemy_only * selected_value
    end
    return selected_value
  end,

  -- @ref LLP 0002.000#native-damage-and-protection-pipeline — map damage type to native data defaults/overrides.
  damage_type_definition = function(self, damage_type)
    local definition = {
      min_damage = 1,
      armor_mult = 1.0,
      armor_damage = 1.0,
    }
    if damage_type ~= nil then
      for _, override in ipairs(DAMAGE_TYPE_OVERRIDES) do
        if damage_type == hash_name(override.name) then
          definition.min_damage = override.min_damage
          definition.armor_mult = override.armor_mult
          definition.armor_damage = override.armor_damage
          break
        end
      end
    end
    return definition
  end,

  -- @ref LLP 0002.000#native-damage-and-protection-pipeline — native armor state and durability.
  initial_armor_state = function(self)
    local state = { slots = {} }
    if self.player and self.player.get_slot then
      for _, slot_name in ipairs({ "armor", "head" }) do
        local item = self.player:get_slot(slot_name)
        if item then
          local max_health = effective_attribute(item, "health", nil, 0) or 0
          local current_health = nil
          if item.health and item.health.current ~= nil then
            current_health = item.health.current
          end
          local degrading = true
          local permanent = false
          if item.armor then
            if item.armor.degrading ~= nil then degrading = item.armor.degrading end
            if item.armor.permanent ~= nil then permanent = item.armor.permanent end
          end
          table.insert(state.slots, {
            name = slot_name,
            item = item,
            health_max = max_health,
            health_current = current_health,
            degrading = degrading,
            permanent = permanent,
            alive = true,
          })
        end
      end
    end
    return state
  end,

  copy_armor_state = function(self, state)
    local copy = { slots = {} }
    if state and state.slots then
      for _, slot in ipairs(state.slots) do
        table.insert(copy.slots, {
          name = slot.name,
          item = slot.item,
          health_max = slot.health_max,
          health_current = slot.health_current,
          degrading = slot.degrading,
          permanent = slot.permanent,
          alive = slot.alive,
        })
      end
    end
    return copy
  end,

  armor_state_key = function(self, state)
    if not (state and state.slots) or #state.slots == 0 then
      return ""
    end
    local parts = {}
    for _, slot in ipairs(state.slots) do
      local health = 0
      if slot.alive and slot.health_current ~= nil then
        health = slot.health_current
      end
      table.insert(parts, tostring(health))
    end
    return table.concat(parts, ":")
  end,

  armor_value_from_state = function(self, damage_type, state, raw_total_override)
    local raw_total = raw_total_override
    if raw_total == nil then
      raw_total = effective_attribute(self.player, "armor", damage_type, 0) or 0
    end
    if not (state and state.slots) or #state.slots == 0 then
      return raw_total
    end
    local adjusted = raw_total
    for _, slot in ipairs(state.slots) do
      local item_raw = effective_attribute(slot.item, "armor", damage_type, 0) or 0
      local factor = 0.0
      if slot.alive then
        if slot.degrading and slot.health_current ~= nil and slot.health_max and slot.health_max > 0 then
          factor = slot.health_current / slot.health_max
        else
          factor = 1.0
        end
      end
      adjusted = adjusted - item_raw + round_nearest(item_raw * factor)
    end
    return adjusted
  end,

  armor_value = function(self, damage_type)
    return self:armor_value_from_state(damage_type, self:initial_armor_state())
  end,

  -- @ref LLP 0002.000#native-damage-and-protection-pipeline — native damage_armor health reduction.
  apply_armor_damage = function(self, state, amount)
    local next_state = self:copy_armor_state(state)
    if not amount or amount <= 0 then
      return next_state
    end
    for _, slot in ipairs(next_state.slots) do
      if slot.alive and slot.health_current ~= nil then
        local new_health = math.max(0, slot.health_current - amount)
        slot.health_current = new_health
        if new_health <= 0 and not slot.permanent then
          slot.alive = false
        end
      end
    end
    return next_state
  end,

  protection_info_from_state = function(self, damage_type, is_melee, armor_state, static_snapshot)
    local definition = self:damage_type_definition(damage_type)
    local raw_armor_total = nil
    local armor_mult = definition.armor_mult
    local armor_damage = definition.armor_damage
    local min_damage = definition.min_damage
    local resist
    local damage_mod
    local gate
    if static_snapshot then
      raw_armor_total = static_snapshot.raw_armor_total
      armor_mult = static_snapshot.armor_mult
      armor_damage = static_snapshot.armor_damage
      min_damage = static_snapshot.min_damage
      resist = static_snapshot.resist
      damage_mod = static_snapshot.damage_mod
      gate = static_snapshot.gate
    end
    local raw_armor = self:armor_value_from_state(damage_type, armor_state, raw_armor_total)
    local armor = truncate(raw_armor * armor_mult)
    if not static_snapshot then
      resist = effective_attribute(self.player, "resist", damage_type, 0) or 0
      if is_melee then
        local melee_resist = effective_attribute(self.player, "resist", hash_name("melee"), 0) or 0
        resist = 100 - truncate((100 - resist) * (100 - melee_resist) / 100)
      end
      damage_mod = effective_multiplier(self.player, "damage_mod", damage_type, 1.0)
      gate = effective_attribute(self.player, "gate", damage_type, 0) or 0
    end
    return {
      damage_mod = damage_mod,
      gate = gate,
      armor = armor,
      raw_armor = raw_armor,
      armor_mult = armor_mult,
      armor_damage = armor_damage,
      resist = resist,
      min_damage = min_damage,
    }
  end,

  -- @ref LLP 0002.000#native-damage-and-protection-pipeline — native protection lookup.
  protection_info = function(self, damage_type, is_melee)
    return self:protection_info_from_state(damage_type, is_melee, self:initial_armor_state())
  end,

  -- @ref LLP 0002.000#native-damage-and-protection-pipeline — native calculate_damage order/rounding.
  calculate_damage = function(self, damage, protection)
    if protection.resist > 99 then
      return 0
    end
    local mitigated = math.max(0, damage - protection.armor)
    if protection.damage_mod ~= 1.0 then
      mitigated = math.ceil(mitigated * protection.damage_mod)
    end
    if protection.resist ~= 0 then
      mitigated = math.ceil(mitigated * (1 - 0.01 * protection.resist))
    end
    if protection.gate > 0 and protection.gate < mitigated then
      mitigated = protection.gate
    end
    if protection.min_damage > mitigated then
      mitigated = protection.min_damage
    end
    return mitigated
  end,

  -- @ref LLP 0002.000#native-critical-resolution — native crit-tier distribution from roll_damage.
  crit_level_distribution = function(self, crit_chance, crit_damage)
    if crit_chance <= 0 or crit_damage <= 0 then
      return { { level = 0, chance = 1.0 } }
    end
    local guaranteed = math.floor(crit_chance / 100)
    local remainder = crit_chance - guaranteed * 100
    if remainder == 0 then
      return { { level = guaranteed, chance = 1.0 } }
    end
    local extra_chance = remainder / 100
    return {
      { level = guaranteed, chance = 1 - extra_chance },
      { level = guaranteed + 1, chance = extra_chance },
    }
  end,

  crit_damage_for_level = function(self, base_damage, crit_level, crit_damage)
    if crit_level <= 0 then
      return base_damage
    end
    return truncate(base_damage * (1 + 0.01 * crit_level * crit_damage))
  end,

  -- @ref LLP 0002.000#native-critical-resolution — combine hit chance, crit tiers, protection, and armor state.
  shot_outcomes_for_armor = function(self, enemy_data, armor_state)
    local hit_chance = math.max(0, math.min(100, enemy_data.chance_to_hit or 0)) / 100
    local protection = self:protection_info_from_state(
      enemy_data.damage_type, enemy_data.is_melee, armor_state, enemy_data.protection_static)
    local events = {}
    if 1 - hit_chance > 0 then
      table.insert(events, { damage = 0, chance = 1 - hit_chance, armor_state = armor_state })
    end

    local tiers = enemy_data.raw_tiers or {}
    for _, tier in ipairs(tiers) do
      local chance = hit_chance * tier.chance
      if chance > 0 then
        local raw_damage = tier.raw_damage
        local damage = self:calculate_damage(raw_damage, protection)
        local armor_amount = truncate(raw_damage * (enemy_data.armor_damage_multiplier or 1.0) *
          (protection.armor_damage or 1.0))
        local next_state = self:apply_armor_damage(armor_state, armor_amount)
        table.insert(events, { damage = damage, chance = chance, armor_state = next_state })
      end
    end
    return events
  end,

  build_outcomes = function(self, enemy_data)
    local events = self:shot_outcomes_for_armor(enemy_data, self:initial_armor_state())
    local probabilities = {}
    for _, event in ipairs(events) do
      probabilities[event.damage] = (probabilities[event.damage] or 0) + event.chance
    end

    local outcomes = {}
    local damages = {}
    for damage in pairs(probabilities) do
      table.insert(damages, damage)
    end
    table.sort(damages)
    for _, damage in ipairs(damages) do
      local chance = probabilities[damage]
      if chance > 0 then
        table.insert(outcomes, { damage = damage, chance = chance })
      end
    end
    enemy_data.outcomes = outcomes
    return outcomes
  end,

  -- @ref LLP 0002.000#status-effect-estimation — weapon slevel/affinity/resistance new-status risks.
  attack_status_level = function(self, enemy, weapons, weapon, status_id)
    local group = hash_name(status_id)
    local level = self:effective_selected_add(enemy, weapons, weapon, "slevel", group, 0)
    if level > 0 then
      local bonus = effective_attribute(enemy, "affinity", group, 0) or 0
      if bonus ~= 0 then
        level = math.max(math.ceil(level * (1 + bonus / 100)), 0)
      end
    end
    return level
  end,

  compute_new_status_risks = function(self, enemy, weapons, weapon, enemy_data)
    local risks = {}
    if (enemy_data.chance_to_hit or 0) <= 0 then
      return risks
    end
    local function resist(resist_id)
      return effective_attribute(self.player, "resist", hash_name(resist_id), 0) or 0
    end
    local function add_risk(id, name, resist_id, raw_amount, extra)
      local target_resist = resist(resist_id)
      if raw_amount > 0 and target_resist < 100 then
        local amount = math.ceil(raw_amount * (100 - target_resist) / 100)
        if amount > 0 then
          local risk = { id = id, name = name, amount = amount }
          if extra then
            for key, value in pairs(extra) do risk[key] = value end
          end
          table.insert(risks, risk)
        end
      end
    end

    local toxin = self:attack_status_level(enemy, weapons, weapon, "toxin")
    if toxin > 0 then
      add_risk("poisoned", "Poisoned", "toxin", toxin)
    end
    local bleed = self:attack_status_level(enemy, weapons, weapon, "bleed")
    if bleed > 0 then
      add_risk("bleed", "Bleeding", "bleed", bleed)
    end
    local ignite = self:attack_status_level(enemy, weapons, weapon, "ignite")
    if ignite > 0 then
      add_risk("burning", "Burning", "ignite", ignite)
    end
    local cold = self:attack_status_level(enemy, weapons, weapon, "cold")
    if cold > 0 then
      local cold_resist = resist("cold")
      if cold_resist < 100 then
        local duration = 200 * cold * ((100 - cold_resist) / 100)
        if duration > 0 then
          table.insert(risks, { id = "freeze", name = "Frozen/Chilled", amount = duration })
        end
      end
    end
    local emp = self:attack_status_level(enemy, weapons, weapon, "emp")
    local player_data = self.player and self.player.data
    if emp > 0 and player_data and (player_data.is_mechanical or player_data.is_semimechanical) then
      local emp_resist = resist("emp")
      if emp_resist < 100 then
        local value = emp * 25 - emp_resist
        if value > 0 then
          if value < 75 or player_data.is_semimechanical then
            table.insert(risks, { id = "disrupted", name = "Disrupted", amount = value })
          else
            table.insert(risks, { id = "disabled", name = "Disabled", amount = value * 10 })
          end
        end
      end
    end
    return risks
  end,

  -- @ref LLP 0002#findings — native melee/ranged selection replaces the former approximation.
  analyze = function(self, enemy, scripted_override)
    local enemy_data = self:create_data()
    enemy_data.id = tostring(enemy)
    enemy_data.distance = self.level:distance(self.player, enemy)
    local enemy_position = world:get_position(enemy)
    local dx = enemy_position.x - self.player_position.x
    local dy = enemy_position.y - self.player_position.y
    enemy_data.straight_distance = math.sqrt(dx * dx + dy * dy)

    local weapons = self:collect_weapons(enemy)
    local scripted = scripted_override or self:resolve_scripted_attack(enemy, weapons, enemy_data.distance)
    local weapon
    if scripted and scripted.handled then
      weapon = scripted.weapon or self:select_weapon(enemy, weapons, enemy_data.distance) or enemy:get_weapon()
      enemy_data.pattern = scripted.pattern
      enemy_data.approximate = scripted.approximate
      enemy_data.unsupported = scripted.unsupported or false
      enemy_data.explosion_targets = scripted.explosion_targets
    else
      weapon = self:select_weapon(enemy, weapons, enemy_data.distance) or enemy:get_weapon()
    end
    enemy_data:set_weapon(weapon)
    enemy_data.cover = self.level:get_max_cover(enemy_position, self.player_position)

    local group = enemy_data.weapon_group
    local wa = weapon and weapon.attributes or {}

    -- @ref LLP 0002.000#scripted-attack-approximations — waiting/telegraph and unsupported patterns contribute no positive damage band.
    if scripted and scripted.handled and (scripted.wait or scripted.unsupported) then
      if scripted.wait then enemy_data.scripted_wait = true end
      local damage_type = enemy_data.damage_type
      enemy_data.protection = self:protection_info(damage_type, enemy_data.is_melee)
      enemy_data.protection_static = {
        raw_armor_total = effective_attribute(self.player, "armor", damage_type, 0) or 0,
        armor_mult = enemy_data.protection.armor_mult,
        armor_damage = enemy_data.protection.armor_damage,
        min_damage = enemy_data.protection.min_damage,
        resist = enemy_data.protection.resist,
        damage_mod = enemy_data.protection.damage_mod,
        gate = enemy_data.protection.gate,
      }
      enemy_data.shots = 1
      enemy_data.damage = 0
      enemy_data.chance_to_hit = 0
      enemy_data.raw_tiers = { { level = 0, chance = 1.0, raw_damage = 0 } }
      enemy_data.new_status_risks = {}
      self:build_outcomes(enemy_data)
      return enemy_data
    end

    -- Native effective accuracy lookup (attacker + selected weapon, weapon-group context).
    local weapon_accuracy_sum = 0
    for _, attached_weapon in ipairs(weapons) do
      weapon_accuracy_sum = weapon_accuracy_sum + (effective_attribute(attached_weapon, "accuracy", group, 0) or 0)
    end
    local total_accuracy
    if enemy and enemy.attribute then
      total_accuracy = effective_attribute(enemy, "accuracy", group, 0) or 0
    else
      total_accuracy = (enemy.attributes.accuracy or 0) + weapon_accuracy_sum
    end
    enemy_data.accuracy = 100 + (total_accuracy - weapon_accuracy_sum)
    enemy_data.effective_accuracy = total_accuracy
    enemy_data.weapon_accuracy = effective_attribute(weapon, "accuracy", group, wa.accuracy or 0) or 0

    -- get_attack_info: damage = trunc((damage + damage_add) * damage_type_mult * damage_mult)
    local raw_weapon_damage = wa.damage or 0
    local base_damage = self:effective_selected_add(enemy, weapons, weapon, "damage", group, raw_weapon_damage)
    local damage_add = self:effective_selected_add(enemy, weapons, weapon, "damage_add", group, 0)
    local damage_type = enemy_data.damage_type
    local damage_type_mult = self:effective_selected_mul(enemy, weapons, weapon, "damage_type_mult", damage_type, 1.0)
    local damage_mult = self:effective_selected_mul(enemy, weapons, weapon, "damage_mult", group, 1.0)
    enemy_data.weapon_damage = base_damage
    enemy_data.damage_add = damage_add
    enemy_data.damage_type_mult = damage_type_mult
    enemy_data.damage_mult = damage_mult
    if base_damage > 0 then
      enemy_data.damage = truncate((base_damage + damage_add) * damage_type_mult * damage_mult)
    else
      enemy_data.damage = 0
    end

    -- Native range_info and shot composition (melee keeps shots=1 and zero ranges).
    local raw_min = wa.min_distance or 0
    local raw_opt = wa.opt_distance
    if not raw_opt then
      raw_opt = raw_min > 0 and raw_min or 1
    end
    local raw_max = wa.max_distance
    if not raw_max then
      -- Conservative fallback for blueprints without an explicit max range
      -- (e.g. archreaver_fireball matches other demon ranged attacks at 2/9).
      raw_max = enemy_data.is_melee and 1 or math.max(raw_opt, 9)
    end
    local eff_min = self:effective_selected_add(enemy, weapons, weapon, "min_distance", group, raw_min)
    local eff_opt = self:effective_selected_add(enemy, weapons, weapon, "opt_distance", group, raw_opt)
    local eff_max = self:effective_selected_add(enemy, weapons, weapon, "max_distance", group, raw_max)
    enemy_data.min_distance = eff_min > 0 and eff_min or raw_min
    enemy_data.opt_distance = eff_opt > 0 and eff_opt or raw_opt
    enemy_data.max_distance = eff_max > 0 and eff_max or raw_max

    local crit_chance = self:effective_selected_add(enemy, weapons, weapon, "crit_chance", group, 0)
    enemy_data.crit_chance = crit_chance
    if crit_chance > 0 then
      enemy_data.crit_damage = self:effective_selected_add(enemy, weapons, weapon, "crit_damage", group, wa.crit_damage or 0)
    else
      enemy_data.crit_damage = 0
    end

    if not enemy_data.is_melee then
      local shots_attr = self:effective_selected_add(enemy, weapons, weapon, "shots", group, wa.shots or 0)
      if shots_attr < 2 then
        shots_attr = 1
      end
      local shots_mod = self:effective_selected_mul(enemy, weapons, weapon, "shots_mod", group, 1.0)
      local shots = truncate(shots_attr * shots_mod)
      if shots < 2 then
        shots = 1
      end
      enemy_data.shots = shots
    else
      enemy_data.shots = 1
    end
    if scripted and scripted.handled and scripted.shots_override and scripted.shots_override > 0 then
      enemy_data.shots = scripted.shots_override
    end

    local player_evasion = effective_attribute(self.player, "evasion", group, self.player_evasion or 0) or 0
    self.player_evasion = player_evasion
    local spread = self:effective_selected_add(enemy, weapons, weapon, "spread", group, wa.spread or 0)
    enemy_data.spread = spread
    enemy_data.is_shotgun = spread > 0
    enemy_data.cover_fraction = math.max(0, math.min(1, enemy_data.cover or 0))
    enemy_data.cover_effective = self:effective_cover(enemy_data)
    enemy_data.cover_mult = self:effective_selected_mul(enemy, weapons, weapon, "cover_mult", nil, 1.0)
    -- @ref LLP 0002.000#native-hit-chance — beam/rail use conservative cover-penetration simplification.
    local penetrating = enemy_data.weapon_type == hash_name("beam") or enemy_data.weapon_type == hash_name("rail")
    if penetrating and enemy_data.cover_effective > 0 then
      enemy_data.cover_penetration = true
      enemy_data.cover_effective = 0
    end

    local raw_armor_total = effective_attribute(self.player, "armor", damage_type, 0) or 0
    enemy_data.protection = self:protection_info(damage_type, enemy_data.is_melee)
    enemy_data.protection_static = {
      raw_armor_total = raw_armor_total,
      armor_mult = enemy_data.protection.armor_mult,
      armor_damage = enemy_data.protection.armor_damage,
      min_damage = enemy_data.protection.min_damage,
      resist = enemy_data.protection.resist,
      damage_mod = enemy_data.protection.damage_mod,
      gate = enemy_data.protection.gate,
    }
    enemy_data.armor_damage_multiplier = self:effective_selected_mul(
      enemy, weapons, weapon, "armor_damage", group, 1.0)
    local crit_defence = effective_attribute(self.player, "crit_defence", group, 0) or 0
    enemy_data.crit_chance_after_defence = math.max(0, enemy_data.crit_chance - crit_defence)

    -- @ref LLP 0002.000#scripted-attack-approximations — decoded scripted mortar explosion splash approximation.
    local explosion_radius = self:effective_selected_add(enemy, weapons, weapon, "explosion", group, wa.explosion or 0)
    enemy_data.explosion_radius = explosion_radius or 0
    local applied_explosion = false
    local damage_variants = nil
    if scripted and scripted.explosion_targets and explosion_radius and explosion_radius ~= 0 then
      enemy_data.approximate = true
      applied_explosion = true
      local splash_mod = effective_multiplier(self.player, "splash_mod", nil, 1.0) or 1.0
      enemy_data.splash_mod = splash_mod
      -- Conservative simplification: explosive attacks assume the player is
      -- directly hit at the blast centre instead of enumerating target cells.
      -- The deployed boss_stomp keeps its self-position negative-radius ring.
      local explosion_target = self.player_position
      if scripted.explosion_uses_target and scripted.explosion_targets then
        explosion_target = scripted.explosion_targets
      end
      local best_factor = self:explosion_target_factor(explosion_target, explosion_radius, splash_mod)
      enemy_data.splash_factor = best_factor
      if best_factor <= 0 then
        enemy_data.damage = 0
        enemy_data.chance_to_hit = 0
        damage_variants = { { damage = 0, chance = 1.0 } }
      else
        local base_damage = enemy_data.damage or 0
        local full_damage = truncate(base_damage * best_factor)
        local evasion_chance = self:explosion_evasion_chance(player_evasion)
        local evaded_factor = best_factor * 0.5
        enemy_data.splash_factor_evaded = evaded_factor
        enemy_data.explosion_evasion_chance = evasion_chance
        enemy_data.damage = full_damage
        enemy_data.chance_to_hit = 100
        damage_variants = {}
        if 1 - evasion_chance > 0 then
          table.insert(damage_variants, { damage = full_damage, chance = 1 - evasion_chance })
        end
        if evasion_chance > 0 then
          table.insert(damage_variants, {
            damage = truncate(base_damage * evaded_factor),
            chance = evasion_chance,
          })
        end
      end
    elseif enemy_data.is_shotgun then
      -- Native spread>0 targeting scales hit chance and base damage by the target
      -- entry factor and range falloff. Conservative assumption: the player is in
      -- the cone and no obstacle attenuation is applied.
      local range_factor = self:native_range_factor(enemy_data)
      local entry_factor = math.max(0, math.min(1,
        1 - 0.5 * (enemy_data.cover_effective or 0) * (enemy_data.cover_mult or 1.0)))
      enemy_data.entry_factor = entry_factor
      enemy_data.chance_to_hit = math.max(0, math.min(100,
        truncate(100 * entry_factor * range_factor)))
      enemy_data.damage = truncate((enemy_data.damage or 0) * entry_factor * range_factor)
    else
      self:chance_to_hit(enemy_data, player_evasion)
    end
    if applied_explosion and (enemy_data.damage or 0) <= 0 then
      enemy_data.chance_to_hit = 0
    end

    local crit_tiers = self:crit_level_distribution(
      enemy_data.crit_chance_after_defence or 0,
      enemy_data.crit_damage or 0)
    enemy_data.raw_tiers = {}
    local raw_variants = damage_variants or { { damage = enemy_data.damage or 0, chance = 1.0 } }
    for _, variant in ipairs(raw_variants) do
      for _, tier in ipairs(crit_tiers) do
        local chance = (variant.chance or 0) * (tier.chance or 0)
        if chance > 0 then
          table.insert(enemy_data.raw_tiers, {
            level = tier.level,
            chance = chance,
            raw_damage = self:crit_damage_for_level(
              variant.damage or 0, tier.level, enemy_data.crit_damage or 0),
          })
        end
      end
    end
    enemy_data.new_status_risks = self:compute_new_status_risks(enemy, weapons, weapon, enemy_data)
    self:build_outcomes(enemy_data)
    -- @ref LLP 0002.000#scripted-attack-approximations — deployed boss_stomp is an extra adjacent self-position blast.
    if not scripted_override and enemy and enemy.data and enemy.data.ai
        and enemy.data.ai.state == "boss_s2_attack" and enemy_data.distance <= 1 then
      local stomp_weapon = synthetic_weapon({
        damage = 100,
        shots = 1,
        explosion = -1,
      }, {
        group = hash_name("env"),
        damage_type = hash_name("slash"),
      })
      local stomp = self:analyze(enemy, {
        handled = true,
        pattern = "boss_stomp",
        approximate = true,
        unsupported = false,
        weapon = stomp_weapon,
        explosion_targets = enemy_position,
        explosion_uses_target = true,
      })
      table.insert(enemy_data.extra_attacks, stomp)
    end
    return enemy_data
  end,

  -- @ref LLP 0002.000#native-hit-chance — cover is a 0..1 fraction; hunker cover_mod increases it.
  effective_cover = function(self, enemy_data)
    local cover = math.max(0, math.min(1, enemy_data.cover_fraction or enemy_data.cover or 0))
    local cover_mod = self.player_cover_mod or 0
    if cover_mod ~= 0 then
      cover = cover + (1 - cover) * cover_mod / 100
    end
    return math.max(0, math.min(1, cover))
  end,

  -- @ref LLP 0002.000#native-hit-chance — native melee clamp and ranged range/evasion factors.
  native_range_factor = function(self, enemy_data)
    local min_distance = enemy_data.min_distance or 0
    local opt_distance = enemy_data.opt_distance or 0
    local max_distance = enemy_data.max_distance or 0
    local distance = enemy_data.straight_distance or enemy_data.distance or 0

    if distance >= max_distance + 1 then
      return 0.0
    end
    if distance >= opt_distance then
      local span = (max_distance + 1) - opt_distance
      if span <= 0 then
        return 0.0
      end
      local factor = 1.0 + (opt_distance - distance) / span
      return math.max(0.0, math.min(1.0, factor))
    end
    -- distance < opt_distance
    if min_distance >= 2 and distance < min_distance then
      return math.max(0.0, math.min(1.0, distance / min_distance))
    end
    return 1.0
  end,

  chance_to_hit = function(self, enemy_data, effective_evasion)
    local evasion = effective_evasion or self.player_evasion or 0
    if enemy_data.is_melee then
      local chance = 100 + (enemy_data.effective_accuracy or 0) - math.min(evasion, 90)
      enemy_data.chance_to_hit = math.max(0, math.min(100, chance))
    else
      local accuracy_factor = 1.0
      if enemy_data.weapon_type ~= hash_name("beam") then
        accuracy_factor = 1.0 + 0.01 * (enemy_data.effective_accuracy or 0)
      end
      local evasion_factor = 1.0 - 0.01 * math.min(evasion, 90)
      local range_factor = self:native_range_factor(enemy_data)
      -- Cover ray/obstacle geometry remains approximated by level:get_max_cover
      -- (0..1 fraction) increased by target cover_mod (hunker).
      local cover_factor = 1 - (enemy_data.cover_effective or 0)
      local chance = 100 * range_factor * accuracy_factor * evasion_factor * cover_factor
      enemy_data.chance_to_hit = math.max(0, math.min(100, round_nearest(chance)))
      LOGGER:debug("native_ranged range=" .. range_factor ..
        ", eacc=" .. (enemy_data.effective_accuracy or 0) ..
        ", p_cover=" .. (enemy_data.cover or 0) .. ", p_cover_mod=" .. (self.player_cover_mod or 0) ..
        ", p_evasion=" .. evasion .. ", e_weap_acc=" .. tostring(enemy_data.weapon_accuracy))
    end
  end,

  shotgun_damage = function(self, enemy_data)
    -- Legacy helper kept for compatibility; analyze() uses the decoded spread entry/range path.
    LOGGER:trace("Shotgun dmg=" ..
      enemy_data:weapon_chance_to_hit() .. "*" .. enemy_data.damage)
    enemy_data.damage = math.floor(enemy_data:weapon_chance_to_hit() * enemy_data.damage)
    LOGGER:debug("Shotgun dmg=" .. enemy_data.damage)
  end,
}
