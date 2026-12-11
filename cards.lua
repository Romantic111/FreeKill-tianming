-- SPDX-License-Identifier: GPL-3.0-or-later
return function(pack, mandate, troops, load_equipment)
  local cards = {}
  local translations = {}
  local function card(id, label, spec)
    spec.name = "mandate_" .. id
    cards[#cards + 1] = fk.CreateCard(spec)
    translations[spec.name] = label
    return spec.name
  end

  local function trick(id, label, description, skill_spec, card_spec)
    local name = "mandate_" .. id .. "_skill"
    local skill = fk.CreateSkill { name = name }
    skill_spec.target_filter = skill_spec.target_filter or Util.CardTargetFilter
    skill:addEffect("cardskill", skill_spec)
    pack:loadSkillSkels { skill }
    card_spec = card_spec or {}
    card_spec.type = Card.TypeTrick
    card_spec.skill = name
    local card_name = card(id, label, card_spec)
    translations[":" .. card_name] = description
  end

  local function equip(id, label, description, subtype, range, tags)
    local name = "#mandate_" .. id .. "_equip"
    local skill = fk.CreateSkill { name = name, tags = tags, attached_equip = "mandate_" .. id }
    pack:loadSkillSkels { skill }
    local card_name = card(id, label, {
      type = Card.TypeEquip, sub_type = subtype, attack_range = range, equip_skill = name,
    })
    translations[name] = label
    translations[":" .. card_name] = description
    return skill
  end

  local confinement = card("indulgence", "画地为牢", {
    type = Card.TypeTrick, sub_type = Card.SubtypeDelayedTrick, skill = "indulgence_skill",
  })
  translations[":" .. confinement] = Fk:translate(":indulgence")
  local function other(self, from, to) return from ~= to end
  local function lose(room, target, thrower, area, name)
    local id = room:askToChooseCard(thrower, { target = target, flag = area, skill_name = name })
    if id then room:throwCard({ id }, name, target, thrower) end
    return id
  end
  local function damage(room, effect, nature, name)
    if effect.to:isAlive() then
      room:damage { from = effect.from, to = effect.to, damage = 1, card = effect.card, damageType = nature, skillName = name }
    end
  end

  trick("water_attack", "水攻", "出牌阶段，对你攻击范围内的一名其他角色使用。其选择弃置装备区的一张牌，或受到你造成的1点雷电伤害。", {
    target_num = 1,
    mod_target_filter = other,
    target_filter = function(self, from, to, selected, selected_cards, card_, extra)
      return from:inMyAttackRange(to) and Util.CardTargetFilter(self, from, to, selected, selected_cards, card_, extra)
    end,
    on_effect = function(self, room, effect)
      local to = effect.to
      local equips = table.filter(to:getCardIds("e"), function(id) return not to:prohibitDiscard(id) end)
      local choices = { "mandate_take_damage" }
      if #equips > 0 then table.insert(choices, 1, "mandate_discard_equips") end
      if room:askToChoice(to, { choices = choices, skill_name = self.name }) == "mandate_discard_equips" then
        room:askToDiscard(to, {
          min_num = 1, max_num = 1, include_equip = true, cancelable = false,
          pattern = tostring(Exppattern { id = equips }), skill_name = self.name,
        })
      else
        damage(room, effect, fk.ThunderDamage, self.name)
      end
    end,
  }, { is_damage_card = true, damage_type = fk.ThunderDamage })
  trick("fire_attack", "火攻", "弃置目标一张手牌，然后你可弃置一张同花色手牌，对其造成1点火焰伤害。", {
    target_num = 1,
    mod_target_filter = function(self, from, to) return not to:isKongcheng() end,
    on_effect = function(self, room, effect)
      if effect.from.dead or effect.to:isKongcheng() then return end
      local id = lose(room, effect.to, effect.from, "h", self.name)
      if not id or effect.from.dead or effect.to.dead then return end
      local match = {}
      local suit = Fk:getCardById(id).suit
      for _, cid in ipairs(effect.from:getCardIds("h")) do
        if Fk:getCardById(cid).suit == suit and not effect.from:prohibitDiscard(cid) then match[#match + 1] = cid end
      end
      if #match == 0 then return end
      local discarded = room:askToDiscard(effect.from, {
        min_num = 1, max_num = 1, include_equip = false, cancelable = true,
        pattern = tostring(Exppattern { id = match }), skill_name = self.name,
      })
      if #discarded > 0 then damage(room, effect, fk.FireDamage, self.name) end
    end,
  }, { is_damage_card = true, damage_type = fk.FireDamage })

  trick("chain", "勠力同心", "对一至两名角色使用。未横置则横置，已横置则选择摸一张牌或重置。", {
    min_target_num = 1, max_target_num = 2, mod_target_filter = Util.TrueFunc,
    on_effect = function(self, room, effect)
      local to = effect.to
      if not to.chained then
        to:setChainState(true)
      elseif room:askToChoice(to, { choices = { "mandate_draw_one", "mandate_unchain" }, skill_name = self.name }) == "mandate_draw_one" then
        to:drawCards(1, self.name)
      else
        to:setChainState(false)
      end
    end,
  }, { multiple_targets = true })

  local lure = fk.CreateSkill { name = "mandate_lure_status" }
  pack:loadSkillSkels { lure }
  lure:addEffect("prohibit", {
    global = true,
    prohibit_use = function(self, player) return player:getMark("@mandate_lured-phase") ~= 0 end,
    prohibit_response = function(self, player) return player:getMark("@mandate_lured-phase") ~= 0 end,
  })
  lure:addEffect("distance", {
    global = true,
    correct_func = function(self, from, to) return from ~= to and -from:getMark("mandate_lure_distance-phase") or 0 end,
  })
  lure:addEffect(fk.Damaged, {
    global = true,
    can_refresh = function(self, event, target, player) return target == player and player:getMark("@mandate_lured-phase") ~= 0 end,
    on_refresh = function(self, event, target, player) player.room:setPlayerMark(player, "@mandate_lured-phase", 0) end,
  })
  trick("lure", "调虎离山", "对一至两名角色使用。目标不能使用或打出牌，直到受到伤害或阶段结束。你与其他角色距离-1至阶段结束。", {
    min_target_num = 1, max_target_num = 2, mod_target_filter = Util.TrueFunc,
    on_effect = function(self, room, effect)
      room:setPlayerMark(effect.to, "@mandate_lured-phase", 1)
    end,
    on_action = function(self, room, use, finished)
      if finished and use.from:isAlive() then room:addPlayerMark(use.from, "mandate_lure_distance-phase", 1) end
    end,
  }, { multiple_targets = true })

  local beacon = card("beacon", "烽火狼烟", {
    type = Card.TypeTrick, skill = "savage_assault_skill",
    is_damage_card = true, damage_type = fk.NormalDamage, multiple_targets = true,
  })
  translations[":" .. beacon] = Fk:translate(":savage_assault")

  trick("rest", "以逸待劳", "对包括你在内的一至两名角色使用。目标依次摸两张，再依次使用一张装备牌或弃置两张手牌。", {
    min_target_num = 1, max_target_num = 2, mod_target_filter = Util.TrueFunc,
    target_filter = function(self, from, to, selected, cards_, card_, extra)
      return (#selected > 0 or from == to) and Util.CardTargetFilter(self, from, to, selected, cards_, card_, extra)
    end,
    on_effect = function(self, room, effect)
      effect.to:drawCards(2, self.name)
      local extra = effect.use.extra_data
      extra.mandate_rest = extra.mandate_rest or {}
      table.insert(extra.mandate_rest, effect.to)
    end,
    on_action = function(self, room, use, finished)
      use.extra_data = use.extra_data or {}
      if not finished then
        use.extra_data.mandate_rest = {}
        return
      end
      for _, player in ipairs(use.extra_data.mandate_rest or {}) do
        if player:isAlive() then
          local equipment = table.filter(player:getCardIds("h"), function(id) return Fk:getCardById(id).type == Card.TypeEquip end)
          local played = #equipment > 0 and room:askToUseRealCard(player, { pattern = equipment, skill_name = self.name, cancelable = true })
          if not played then
            room:askToDiscard(player, { min_num = 2, max_num = 2, include_equip = false, cancelable = false, skill_name = self.name })
          end
        end
      end
    end,
  }, { multiple_targets = true })

  trick("feast", "联军盛宴", "亮出等同目标人数的牌。目标依次获得一张，或弃置一张亮出的牌以回复1点体力。", {
    can_use = Util.CanUseFixedTarget, mod_target_filter = Util.TrueFunc,
    on_action = function(self, room, use, finished)
      use.extra_data = use.extra_data or {}
      if not finished then
        local last = use.extra_data.mandate_feast_last
        if last and table.contains(use.tos, last) then
          table.removeOne(use.tos, last)
          use.tos[#use.tos + 1] = last
          if use.extra_data.mandate_feast_extra then
            use.additionalEffectToPlayer = use.additionalEffectToPlayer or {}
            use.additionalEffectToPlayer[last] = (use.additionalEffectToPlayer[last] or 0) + 1
          end
        end
        local ids = room:getNCards(#use.tos + (last and use.extra_data.mandate_feast_extra and 1 or 0))
        if #ids > 0 then
          room:moveCards { ids = ids, toArea = Card.Processing, moveReason = fk.ReasonPut, moveVisible = true }
        end
        use.extra_data.mandate_feast = ids
      else
        local ids = table.filter(use.extra_data.mandate_feast or {}, function(id) return room:getCardArea(id) == Card.Processing end)
        if #ids > 0 then room:moveCards { ids = ids, toArea = Card.DiscardPile, moveReason = fk.ReasonPutIntoDiscardPile } end
      end
    end,
    on_effect = function(self, room, effect)
      local ids = table.filter(effect.extra_data.mandate_feast or {}, function(id) return room:getCardArea(id) == Card.Processing end)
      if #ids == 0 then return end
      local to = effect.to
      local heal = to:isWounded() and room:askToChoice(to, {
        choices = { "mandate_obtain", "mandate_heal" }, skill_name = self.name,
      }) == "mandate_heal"
      room:fillAG(to, ids)
      local id = room:askToAG(to, { id_list = ids, cancelable = false, skill_name = self.name })
      room:closeAG(to)
      if heal then
        room:moveCardTo(id, Card.DiscardPile, nil, fk.ReasonPutIntoDiscardPile, self.name, nil, true, to)
        if to:isAlive() then room:recover { who = to, num = 1, recoverBy = to, skillName = self.name } end
      else
        room:obtainCard(to, id, true, fk.ReasonPrey, to, self.name)
      end
    end,
  }, { multiple_targets = true })

  trick("raid", "趁火打劫", "其他角色受伤后可对其使用，获得其一张牌。若克制其兵种则获得至多两张。", {
    target_num = 1,
    can_use = function(self, player, card, extra) return extra and extra.mandate_raid_target ~= nil end,
    mod_target_filter = function(self, from, to, selected, card, extra)
      return extra and to.id == extra.mandate_raid_target and from ~= to and not to:isAllNude()
    end,
    on_effect = function(self, room, effect)
      local from, to = effect.from, effect.to
      local limit = troops.beats(from, to) and 2 or 1
      for i = 1, limit do
        if from.dead or to.dead or to:isAllNude() then break end
        if i == 2 and room:askToChoice(from, { choices = { "mandate_obtain", "Cancel" }, skill_name = self.name }) == "Cancel" then break end
        local id = room:askToChooseCard(from, { target = to, flag = "hej", skill_name = self.name })
        room:obtainCard(from, id, false, fk.ReasonPrey, from, self.name)
      end
    end,
  })
  local raid = fk.CreateSkill { name = "mandate_raid_window", tags = { Skill.Compulsory } }
  pack:loadSkillSkels { raid }
  raid:addEffect(fk.Damaged, {
    global = true, mute = true,
    can_trigger = function(self, event, target, player)
      return target ~= player and target:isAlive() and not target:isAllNude() and player:isAlive()
        and player.room:getSettings("gameMode") == "mandate_mode"
        and table.find(player:getCardIds("h"), function(id) return Fk:getCardById(id).name == "mandate_raid" end) ~= nil
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      local use = room:askToUseCard(player, {
        skill_name = "mandate_raid", pattern = "mandate_raid", cancelable = true,
        extra_data = { mandate_raid_target = target.id, must_targets = { target.id }, exclusive_targets = { target.id } },
      })
      if use then room:useCard(use) end
    end,
  })

  load_equipment(card, equip, mandate, troops, pack)
  for _, pair in ipairs({
    { "black_horse", "踢雪乌骓", Card.SubtypeOffensiveRide },
    { "carriage", "轩辕龙辇", Card.SubtypeDefensiveRide },
  }) do
    card(pair[1], pair[2], { type = Card.TypeEquip, sub_type = pair[3] })
  end
  Fk:loadTranslationTable(translations)
  Fk:loadTranslationTable {
    mandate_take_damage = "受到伤害", mandate_discard_equips = "弃置装备区的一张牌",
    mandate_draw_one = "摸一张牌", mandate_unchain = "重置", mandate_obtain = "获得一张牌",
    ["@mandate_lured-phase"] = "调虎离山",
  }
  return cards
end
