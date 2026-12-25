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

    local show_enemies = self.config.show_enemy_cth and self.analyzer:visible_enemies() > 0
    local status_summary = nil
    if self.config.show_status_warning then
      status_summary = self.analyzer.status_summary
    end
    local show_status = status_summary and (status_summary.has_active or status_summary.has_new)

    -- @ref LLP 0002.000#status-effect-estimation — status lines obey the level-up guard and can show without enemies.
    if self.analyzer:will_level_up() == false and (show_enemies or show_status) then
      if show_enemies then
        local result = self:create_content_odds()
        if self.rounds_shown <= 3 then
          self:create_long_title()
          self:add_damage_lines(result, self.add_dmg_line_long)
        else
          self:create_short_title()
          self:add_damage_lines(result, self.add_dmg_line_short)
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

  create_content_odds = function(self)
    local health = self.analyzer.health_current
    local result = {}
    local has_odd = false
    for i, dmg_odd in pairs(self.analyzer.damage_odds) do
      LOGGER:trace("create_content_odds for=" .. dmg_odd.odd .. "%=" .. dmg_odd.damage)
      if dmg_odd.odd >= 1 and dmg_odd.damage >= health then result.die = dmg_odd end
      if dmg_odd.damage >= (health * 3 / 4) and dmg_odd.damage < health then
        result.health75 = dmg_odd
        has_odd = true
      end
      if dmg_odd.odd >= 1 and dmg_odd.damage >= (health * 1 / 2) and dmg_odd.damage < (health * 3 / 4) then
        result.health50 = dmg_odd
        has_odd = true
      end
      if dmg_odd.odd >= 1 and dmg_odd.damage >= (health * 1 / 4) and dmg_odd.damage < (health * 1 / 2) then
        result.health25 = dmg_odd
        has_odd = true
      end
      if dmg_odd.odd >= 1 and dmg_odd.damage >= (health * 1 / 10) and dmg_odd.damage < (health * 1 / 4) then
        result.health10 = dmg_odd
        has_odd = true
      end
    end
    if has_odd == false then
      if #self.analyzer.damage_odds > 0 then
        LOGGER:trace("adding odd=" ..
          self.analyzer.damage_odds[1].odd .. "%=" .. self.analyzer.damage_odds[1].damage)
        result.other = self.analyzer.damage_odds[1]
      else
        LOGGER:trace("no odds adding empty one")
        result.other = { odd = 0, damage = 0 }
      end
    else
    end
    return result
  end,

  add_damage_lines = function(self, result, format_function)
    if result.die then
      format_function(self, result.die.odd, result.die.damage, "DIE", "R", result.die.approx)
    end
    if result.health75 then
      format_function(self, result.health75.odd, result.health75.damage,
        "3/4", "Y", result.health75.approx)
    end
    if result.health50 then
      format_function(self, result.health50.odd, result.health50.damage,
        "1/2", "Y", result.health50.approx)
    end
    if result.health25 then
      format_function(self, result.health25.odd, result.health25.damage,
        "1/4", nil, result.health25.approx)
    end
    if result.health10 then
      format_function(self, result.health10.odd, result.health10.damage,
        "/10", nil, result.health10.approx)
    end
    if result.other then
      format_function(self, result.other.odd, result.other.damage,
        "Atk", nil, result.other.approx)
    end
  end,
  add_dmg_line_long = function(self, odd, damage, text, color, approx)
    local prefix = approx and "~" or ""
    local line = ""
    if text and color then
      line = string.format("{%s%s} %.f%% %s%i", color, text, odd, prefix, damage)
    elseif text then
      line = string.format("%s %.f%% %s%i", text, odd, prefix, damage)
    else
      line = string.format("%.f%% %s%i", odd, prefix, damage)
    end
    self:calculate_size_x(line)
    if string.len(self.content) > 0 then self.content = self.content .. "\n" end
    self.content = self.content .. line
  end,

  add_dmg_line_short = function(self, odd, damage, text, color, approx)
    local prefix = approx and "~" or ""
    local line = ""
    if text and color then
      line = string.format("{%s%s} %s%.f%%", color, text, prefix, odd)
    elseif text then
      line = string.format("%s %s%.f%%", text, prefix, odd)
    else
      line = string.format("%s%.f%%", prefix, odd)
    end
    self:calculate_size_x(line)
    if string.len(self.content) > 0 then self.content = self.content .. "\n" end
    self.content = self.content .. line
  end,

  create_short_title = function(self)
    self.title = string.format("{R%i} %s", self.analyzer:visible_enemies(), "En.")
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
