INFO_ALERT = {
  id = 7903,
  analyzer = nil,
  config = nil,
  rounds_shown = 0,
  size_x = 0,
  suppress_next_show = false,

  clear = function(self)
    ui:alert_clear(self.id)
  end,

  suppress_for_current_action = function(self)
    self.suppress_next_show = true
    self:clear()
  end,

  -- @ref LLP 0001#desired-outcome — clear and suppress the info alert before other game UI opens.
  -- Any ui:terminal()/ui:confirm() caller (terminal entities, stations, configuration, and game
  -- callbacks such as on_move/on_enter/on_enter_level handlers) must not leave the non-modal
  -- info alert above the terminal layer: term_interface stops updating when it is not the top
  -- layer while still consuming all IO events, which freezes input.
  install_ui_guard = function(self)
    if self.ui_guard_installed then return end
    if not (ui and ui.terminal) then return end
    local function guard(name)
      local native = ui[name]
      if not native then return end
      ui[name] = function(...)
        self:suppress_for_current_action()
        return native(...)
      end
    end
    guard("terminal")
    guard("confirm")
    self.ui_guard_installed = true
  end,

  display_mode = function(self)
    local mode = self.config and self.config.threat_display_mode
    if type(mode) == "string" then
      mode = string.lower(mode)
      if mode == "off" or mode == "auto" or mode == "compact" or mode == "detailed" then
        return mode
      end
    end
    -- Backward-compatible fallback for older config callers/tests.
    if self.config and self.config.show_enemy_cth == false then
      return "off"
    end
    return "auto"
  end,

  format_percent = function(self, odd)
    if odd and odd > 0 and odd < 1 then
      return "<1%"
    end
    return string.format("%.0f%%", odd or 0)
  end,

  format_compact_entry = function(self, label, entry)
    local approx = entry.approx and "~" or ""
    return string.format("%s %s%s", label, approx, self:format_percent(entry.odd))
  end,

  append_line = function(self, line)
    self:calculate_size_x(line)
    if string.len(self.content) > 0 then self.content = self.content .. "\n" end
    self.content = self.content .. line
  end,

  show = function(self)
    -- @ref LLP 0001#desired-outcome — don't create another alert during a menu-opening action.
    -- @ref LLP 0000.000#callback-and-alert-lifecycle — keep alert operations within the UI lifecycle contract.
    if self.suppress_next_show then
      self.suppress_next_show = false
      return
    end

    self:clear()
    self.title = ""
    self.content = ""

    local mode = self:display_mode()
    local compact = mode == "compact" or (mode == "auto" and self.rounds_shown > 3)
    local enemy_candidates = mode ~= "off" and self.analyzer:visible_enemies() > 0
    local result = nil
    local show_enemies = enemy_candidates
    if enemy_candidates then
      result = self:create_content_odds()
      if compact and not self:threat_is_relevant(result) then
        show_enemies = false
      end
    end
    local status_summary = nil
    if self.config.show_status_warning then
      status_summary = self.analyzer.status_summary
    end
    local show_status = status_summary and (status_summary.has_active or status_summary.has_new)

    -- @ref LLP 0002.000#status-effect-estimation — status lines obey the level-up guard and can show without enemies.
    -- @ref LLP 0000.002#display-mode-off-switch-and-short-mode-relevance — mode selection and compact relevance filter.
    if self.analyzer:will_level_up() == false and (show_enemies or show_status) then
      if show_enemies then
        if compact then
          self:create_short_title(result.die)
          self:add_compact_damage_lines(result)
        else
          self:create_long_title()
          self:add_detailed_damage_lines(result)
        end
        self:set_shown_alert()
      else
        self.title = "Status"
        self.size_x = self.title:len() + 2
      end
      if show_status then
        self:add_status_lines(status_summary)
      end
      if self.analyzer.unsupported_count and self.analyzer.unsupported_count > 0 then
        self:add_status_lines({ new_line = "Unsupported attack(s): " .. self.analyzer.unsupported_count })
      end
      ui:alert {
        id = self.id,
        title = self.title,
        teletype = 0,
        content = self.content,
        size = ivec2(self.size_x, -1),
        position = ivec2(1, 20),
        modal = false,
      }
    end
  end,

  add_status_lines = function(self, status_summary)
    local lines = {}
    if status_summary.line then table.insert(lines, status_summary.line) end
    if status_summary.new_line then table.insert(lines, status_summary.new_line) end
    for _, line in ipairs(lines) do
      if string.len(self.content) > 0 then self.content = self.content .. "\n" end
      self.content = self.content .. line
      self:calculate_size_x(line)
    end
  end,

  create_long_title = function(self)
    self.title = string.format("{R%i} %s", self.analyzer:visible_enemies(), "Enemies")
    self.size_x = self.title:len() + 2
  end,

  create_long_content_enemies = function(self)
    for i, e in pairs(self.analyzer.enemies) do
      local line
      if e.shots > 1 then
        line = string.format("%ix%i (%.f%%)", e.damage, e.shots, e.chance_to_hit)
      else
        line = string.format("%i (%.f%%)", e.damage, e.chance_to_hit)
      end
      self:calculate_size_x(line)
      if i > 1 then self.content = self.content .. "\n" end
      self.content = self.content .. line
    end
  end,

  -- @ref LLP 0000.002#current-display-contract — health-relative category aggregation from damage_odds.
  -- @ref LLP 0000.002#damage-range-vs-probability — summed category probabilities and current-health HP ranges.
  create_content_odds = function(self)
    local health = self.analyzer.health_current or 0
    local result = {}
    local function add_band(slot, dmg_odd)
      local odd = dmg_odd.odd or 0
      if odd <= 0 then return end
      local entry = result[slot]
      if not entry then
        entry = { odd = 0, approx = false }
        result[slot] = entry
      end
      entry.odd = entry.odd + odd
      entry.approx = entry.approx or (dmg_odd.approx == true)
    end
    for _, dmg_odd in ipairs(self.analyzer.damage_odds or {}) do
      local damage = dmg_odd.damage or 0
      if damage > 0 then
        local slot = "other"
        if damage >= health then
          slot = "die"
        elseif damage >= health * 0.75 then
          slot = "health75"
        elseif damage >= health * 0.5 then
          slot = "health50"
        elseif damage >= health * 0.25 then
          slot = "health25"
        elseif damage >= health * 0.10 then
          slot = "health10"
        end
        add_band(slot, dmg_odd)
      end
    end
    return result
  end,

  band_ranges = function(self, health)
    local h = health or 0
    return {
      die = { min_damage = math.ceil(h), max_damage = nil },
      health75 = { min_damage = math.ceil(h * 0.75), max_damage = math.ceil(h) - 1 },
      health50 = { min_damage = math.ceil(h * 0.50), max_damage = math.ceil(h * 0.75) - 1 },
      health25 = { min_damage = math.ceil(h * 0.25), max_damage = math.ceil(h * 0.50) - 1 },
      health10 = { min_damage = math.ceil(h * 0.10), max_damage = math.ceil(h * 0.25) - 1 },
      other = { min_damage = 1, max_damage = math.ceil(h * 0.10) - 1 },
    }
  end,

  format_hp_range = function(self, range)
    if not range or not range.min_damage then return "" end
    if range.max_damage == nil then
      return string.format("(%d+ HP)", range.min_damage)
    end
    if range.max_damage < range.min_damage then
      return ""
    end
    if range.min_damage == range.max_damage then
      return string.format("(%d HP)", range.min_damage)
    end
    return string.format("(%d-%d HP)", range.min_damage, range.max_damage)
  end,

  threat_is_relevant = function(self, result)
    if result and result.die and (result.die.odd or 0) > 0 then
      return true
    end
    for _, slot in ipairs({ "health75", "health50", "health25", "health10" }) do
      local entry = result and result[slot]
      if entry and (entry.odd or 0) >= 1 then
        return true
      end
    end
    return false
  end,

  -- @ref LLP 0000.002#damage-range-vs-probability — detailed mode: consequence label, probability, HP range.
  add_detailed_damage_lines = function(self, result)
    local health = self.analyzer.health_current or 0
    local ranges = self:band_ranges(health)
    local specs = {
      { key = "die", label = "DIE", color = "R" },
      { key = "health75", label = "3/4", color = "Y" },
      { key = "health50", label = "1/2", color = "Y" },
      { key = "health25", label = "1/4" },
      { key = "health10", label = "/10" },
      { key = "other", label = "<1/10" },
    }
    for _, spec in ipairs(specs) do
      local entry = result[spec.key]
      if entry and (entry.odd or 0) > 0 then
        local label = spec.label
        if spec.color then
          label = "{" .. spec.color .. label .. "}"
        end
        local line = string.format("%s %s%s", label, entry.approx and "~" or "",
          self:format_percent(entry.odd))
        local range_text = self:format_hp_range(ranges[spec.key])
        if range_text ~= "" then
          line = line .. " " .. range_text
        end
        self:append_line(line)
      end
    end
  end,

  -- @ref LLP 0000.002#display-mode-off-switch-and-short-mode-relevance — compact: DIE in title, two body lines.
  add_compact_damage_lines = function(self, result)
    local line1 = {}
    local line2 = {}
    local function add_part(parts, key, label)
      local entry = result[key]
      if entry and (entry.odd or 0) > 0 then
        table.insert(parts, self:format_compact_entry(label, entry))
      end
    end
    add_part(line1, "health75", "3/4")
    add_part(line1, "health50", "1/2")
    add_part(line2, "health25", "1/4")
    add_part(line2, "health10", "/10")
    add_part(line2, "other", "<1/10")
    if #line1 > 0 then
      self:append_line(table.concat(line1, " · "))
    end
    if #line2 > 0 then
      self:append_line(table.concat(line2, " · "))
    end
  end,

  create_short_title = function(self, die_entry)
    local title = string.format("{R%i} %s", self.analyzer:visible_enemies(), "En.")
    if die_entry and (die_entry.odd or 0) > 0 then
      title = title .. " · " .. self:format_compact_entry("DIE", die_entry)
    end
    self.title = title
    self.size_x = self.title:len() + 3
  end,

  create_short_content_enemies = function(self)
    for i, e in pairs(self.analyzer.enemies) do
      local line
      if e.shots > 1 then
        line = string.format("%ix%i %.f%%", e.damage, e.shots, e.chance_to_hit)
      else
        line = string.format("%i %.f%%", e.damage, e.chance_to_hit)
      end
      self:calculate_size_x(line)
      if i > 1 then self.content = self.content .. "\n" end
      self.content = self.content .. line
    end
  end,

  calculate_size_x = function(self, line)
    self.size_x = math.max(line:len() + 4, self.size_x)
  end,

  set_shown_alert = function(self)
    local now = self.analyzer:visible_enemies()
    local last = self.analyzer:prev_visible_enemies()
    if now > last then
      self.rounds_shown = 0
    elseif now > 0 then
      self.rounds_shown = self.rounds_shown + 1
    end
  end
}
