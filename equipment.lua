-- SPDX-License-Identifier: GPL-3.0-or-later
return function(card, equip, mandate, troops, pack)
  local weapon, armor, treasure = Card.SubtypeWeapon, Card.SubtypeArmor, Card.SubtypeTreasure
  local locked = { Skill.Compulsory }
  local function owns(skill, player)
    return player:hasSkill(skill.name)
  end
  local function slash(data)
    return data.card and data.card.trueName == "slash"
  end
  local function at_preparation(target, player)
    return target == player and player.phase == Player.Start
  end

  local crossbow = equip("crossbow", "诸葛连弩", "锁定技，出牌阶段使用【杀】的次数上限+3。", weapon, 1, locked)
  crossbow:addEffect("targetmod", {
    residue_func = function(self, player, skill, scope, c)
      if owns(crossbow, player) and c and c.trueName == "slash" and scope == Player.HistoryPhase then return 3 end
    end,
  })

  local swords = equip("double_swords", "雌雄双股剑", "使用【杀】指定目标时，若你没有手牌，可弃置一名目标至多两张牌。", weapon, 2)
  swords:addEffect(fk.TargetSpecified, {
    can_trigger = function(self, event, target, player, data)
      return target == player and owns(swords, player) and slash(data) and data.firstTarget and player:isKongcheng()
        and table.find(data:getAllTargets(), function(p) return p:isAlive() and not p:isNude() end)
    end,
    on_cost = function(self, event, target, player, data)
      local targets = table.filter(data:getAllTargets(), function(p) return p:isAlive() and not p:isNude() end)
      local chosen = player.room:askToChoosePlayers(player, { targets = targets, min_num = 1, max_num = 1, skill_name = swords.name })
      if #chosen == 1 then event:setCostData(self, { tos = chosen }); return true end
    end,
    on_use = function(self, event, target, player)
      local to = event:getCostData(self).tos[1]
      local room = player.room
      local ids = room:askToChooseCards(player, { target = to, flag = "he", min = 1, max = 2, skill_name = swords.name })
      if #ids > 0 then room:throwCard(ids, swords.name, to, player) end
    end,
  })

  local yitian = equip("yitian", "倚天剑", "准备阶段可明置一张【杀】，再声明天命。若是属性【杀】，可对前一名其他声明者造成1点同属性伤害。", weapon, 2)
  yitian:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return at_preparation(target, player) and owns(yitian, player) and not player:isKongcheng()
    end,
    on_cost = function(self, event, target, player)
      local pool = table.filter(player:getCardIds("h"), function(id)
        local c = Fk:getCardById(id)
        return c.trueName == "slash" and not mandate.is_revealed(c)
      end)
      if #pool == 0 then return false end
      local ids = player.room:askToCards(player, {
        min_num = 1, max_num = 1, include_equip = false, cancelable = true, skill_name = yitian.name,
        pattern = tostring(Exppattern { id = pool }),
      })
      if #ids > 0 then event:setCostData(self, { cards = ids }); return true end
    end,
    on_use = function(self, event, target, player)
      local id = event:getCostData(self).cards[1]
      local nature = Fk:getCardById(id).damage_type
      mandate.reveal(player, id)
      local old = mandate.declare(player)
      local room = player.room
      if old and old ~= player and old:isAlive() and nature and nature ~= fk.NormalDamage
        and room:askToSkillInvoke(player, { skill_name = yitian.name }) then
        room:damage { from = player, to = old, damage = 1, damageType = nature, skillName = yitian.name }
      end
    end,
  })

  local blade = equip("blade", "青龙偃月刀", "你的【杀】被【闪】抵消后，可以对该目标再使用【杀】，伤害+1。", weapon, 3)
  blade:addEffect(fk.CardEffectCancelledOut, {
    can_trigger = function(self, event, target, player, data)
      return data.from == player and owns(blade, player) and slash(data) and data.to:isAlive()
    end,
    on_cost = function(self, event, target, player, data)
      local use = player.room:askToUseCard(player, {
        pattern = "slash", skill_name = blade.name, cancelable = true,
        extra_data = { bypass_distances = true, bypass_times = true, extraUse = true, must_targets = { data.to.id }, exclusive_targets = { data.to.id } },
      })
      if use then event:setCostData(self, { extra_data = use }); return true end
    end,
    on_use = function(self, event, target, player)
      local use = event:getCostData(self).extra_data
      use.additionalDamage = (use.additionalDamage or 0) + 1
      use.extraUse = true
      player.room:useCard(use)
    end,
  })

  local spear = equip("spear", "丈八蛇矛", "可以横置武将牌，视为使用或打出一张【杀】。", weapon, 3)
  spear:addEffect("viewas", {
    pattern = "slash", card_filter = Util.FalseFunc,
    enabled_at_play = function(self, player) return not player.chained end,
    enabled_at_response = function(self, player) return not player.chained end,
    view_as = function(self, player, cards)
      if #cards ~= 0 or player.chained then return end
      local c = Fk:cloneCard("slash")
      c.skillName = spear.name
      return c
    end,
    before_use = function(self, player)
      if player.chained then return spear.name end
      player:setChainState(true)
    end,
  })

  local axe = equip("axe", "贯石斧", "你的【杀】对目标造成伤害后，可与该目标拼点，赢则再对其造成1点伤害。", weapon, 3)
  axe:addEffect(fk.Damage, {
    can_trigger = function(self, event, target, player, data)
      return target == player and owns(axe, player) and slash(data) and data.to and player:canPindian(data.to)
        and player.room.logic:damageByCardEffect()
    end,
    on_use = function(self, event, target, player, data)
      local result = player:pindian({ data.to }, axe.name).results[data.to]
      if result and result.winner == player and data.to:isAlive() then
        player.room:damage { from = player, to = data.to, damage = 1, skillName = axe.name }
      end
    end,
  })

  local halberd = equip("halberd", "方天画戟", "【杀】指定唯一目标时，可增加至多两名被你克制的目标。一名目标用【闪】抵消后，其他未结算目标的效果无效。", weapon, 4)
  halberd:addEffect(fk.TargetSpecifying, {
    can_trigger = function(self, event, target, player, data)
      return target == player and owns(halberd, player) and slash(data) and data:isOnlyTarget(data.to)
        and table.find(data:getExtraTargets(), function(p) return troops.beats(player, p) end)
    end,
    on_cost = function(self, event, target, player, data)
      local options = table.filter(data:getExtraTargets(), function(p) return troops.beats(player, p) end)
      local chosen = player.room:askToChoosePlayers(player, { targets = options, min_num = 1, max_num = 2, skill_name = halberd.name })
      if #chosen > 0 then event:setCostData(self, { tos = chosen }); return true end
    end,
    on_use = function(self, event, target, player, data)
      for _, to in ipairs(event:getCostData(self).tos) do data:addTarget(to) end
      data.use.extra_data = data.use.extra_data or {}
      data.use.extra_data.mandate_halberd = true
    end,
  })
  local halberd_rule = fk.CreateSkill { name = "mandate_halberd_rule" }
  pack:loadSkillSkels { halberd_rule }
  halberd_rule:addEffect(fk.CardEffectCancelledOut, {
    global = true,
    can_refresh = function(self, event, target, player, data)
      return data.from == player and data.use and data.use.extra_data and data.use.extra_data.mandate_halberd == true
    end,
    on_refresh = function(self, event, target, player, data) data.use.extra_data.mandate_halberd = "cancel" end,
  })
  halberd_rule:addEffect(fk.PreCardEffect, {
    global = true,
    can_refresh = function(self, event, target, player, data)
      return data.to == player and data.use and data.use.extra_data and data.use.extra_data.mandate_halberd == "cancel"
    end,
    on_refresh = function(self, event, target, player, data) data.nullified = true end,
  })

  local moon = equip("spear_moon", "银月枪", "锁定技，你的出牌阶段内，你攻击范围内的其他角色的非锁定技无效。", weapon, 3, locked)
  moon:addEffect("invalidity", {
    global = true,
    invalidity_func = function(self, from, skill)
      if skill:hasTag(Skill.Compulsory) or not skill:isPlayerSkill(from) then return false end
      local room = Fk:currentRoom()
      local current = room and room.current
      return current and current ~= from and current.phase == Player.Play and owns(moon, current) and current:inMyAttackRange(from)
    end,
  })

  local bow = equip("bow", "万石弓", "锁定技，若你是弩师，你使用的【杀】不可被目标抵消。", weapon, 5, locked)
  bow:addEffect(fk.TargetSpecified, {
    can_trigger = function(self, event, target, player, data)
      return target == player and owns(bow, player) and troops.get(player) == "crossbowman" and slash(data)
    end,
    on_use = function(self, event, target, player, data)
      data.use.unoffsetableList = data.use.unoffsetableList or {}
      table.insertIfNeed(data.use.unoffsetableList, data.to)
    end,
  })

  local catapult = equip("catapult", "霹雳车", "出牌阶段，可令霹雳车本回合攻击范围-1，并用一张【杀】拼点。赢则造成1点雷电伤害，否则弃置霹雳车。", weapon, 5)
  local function catapult_id(player)
    return table.find(player:getEquipments(weapon), function(id) return Fk:getCardById(id).name == "mandate_catapult" end)
  end
  catapult:addEffect("atkrange", {
    correct_func = function(self, player)
      return owns(catapult, player) and -player:getMark("mandate_catapult_spent-turn") or 0
    end,
  })
  catapult:addEffect("active", {
    card_num = 1, target_num = 1,
    can_use = function(self, player) return catapult_id(player) and player:getMark("mandate_catapult_spent-turn") < 4 end,
    card_filter = function(self, player, id, selected)
      return #selected == 0 and table.contains(player:getCardIds("h"), id) and Fk:getCardById(id).trueName == "slash"
    end,
    target_filter = function(self, player, to, selected) return #selected == 0 and player:canPindian(to) end,
    on_use = function(self, room, effect)
      local from, to = effect.from, effect.tos[1]
      local id = catapult_id(from)
      room:addPlayerMark(from, "mandate_catapult_spent-turn", 1)
      local result = from:pindian({ to }, catapult.name, Fk:getCardById(effect.cards[1])).results[to]
      if result and result.winner == from and to:isAlive() then
        room:damage { from = from, to = to, damage = 1, damageType = fk.ThunderDamage, skillName = catapult.name }
      elseif id and room:getCardOwner(id) == from and room:getCardArea(id) == Card.PlayerEquip then
        room:throwCard({ id }, catapult.name, from, from)
      end
    end,
  })

  local mirror = equip("heart_mirror", "护心镜", "锁定技，受到大于1点的伤害时改为1点。失去装备区里的此牌后回复1点体力。", armor, nil, locked)
  mirror:addEffect(fk.DamageInflicted, {
    can_trigger = function(self, event, target, player, data) return target == player and owns(mirror, player) and data.damage > 1 end,
    on_use = function(self, event, target, player, data) data:changeDamage(1 - data.damage) end,
  })
  local function on_loss(skill, card_name, fn)
    skill:addEffect(fk.AfterCardsMove, {
      global = true,
      can_trigger = function(self, event, target, player, moves)
        return player:isAlive() and table.find(moves, function(move)
          return move.from == player and table.find(move.moveInfo, function(info)
            return info.fromArea == Card.PlayerEquip and Fk:getCardById(info.cardId).name == card_name
          end)
        end)
      end,
      on_use = function(self, event, target, player) fn(player) end,
    })
  end
  on_loss(mirror, "mandate_heart_mirror", function(player)
    if player:isWounded() then player.room:recover { who = player, num = 1, recoverBy = player, skillName = mirror.name } end
  end)

  local vine = equip("vine", "藤甲", "锁定技，其他角色的普通【杀】造成的伤害-1，你受到的火焰伤害+1。", armor, nil, locked)
  vine:addEffect(fk.DamageInflicted, {
    can_trigger = function(self, event, target, player, data)
      return target == player and owns(vine, player)
        and (data.damageType == fk.FireDamage or (data.from and data.from ~= player and data.card and data.card.name == "slash"
          and player.room.logic:damageByCardEffect()))
    end,
    on_use = function(self, event, target, player, data) data:changeDamage(data.damageType == fk.FireDamage and 1 or -1) end,
  })

  local diagram = equip("eight_diagram", "八卦阵", "每回合限一次，需要使用或打出【闪】时可判定，红色则视为使用或打出【闪】。", armor)
  for _, timing in ipairs({ fk.AskForCardUse, fk.AskForCardResponse }) do
    diagram:addEffect(timing, {
      can_trigger = function(self, event, target, player, data)
        if target ~= player or not owns(diagram, player) or player:getMark("mandate_diagram-turn") ~= 0
          or not data.pattern or not Exppattern:Parse(data.pattern):matchExp("jink|0|nosuit|none") then return false end
        local jink = Fk:cloneCard("jink")
        if timing == fk.AskForCardUse then return not (data.extraData and data.extraData.not_passive) and not player:prohibitUse(jink) end
        return not player:prohibitResponse(jink)
      end,
      on_use = function(self, event, target, player, data)
        local room = player.room
        room:setPlayerMark(player, "mandate_diagram-turn", 1)
        local judge = { who = player, reason = diagram.name, pattern = ".|.|red" }
        room:judge(judge)
        if judge:matchPattern() then
          local c = Fk:cloneCard("jink")
          c.skillName = diagram.name
          data.result = { from = player, card = c, tos = timing == fk.AskForCardUse and {} or nil }
          return true
        end
      end,
    })
  end

  local seal = equip("seal", "玉玺", "锁定技，准备阶段摸等同场上势力数的牌。失去装备区的玉玺时，失去1点体力。", treasure, nil, locked)
  seal:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player) return at_preparation(target, player) and owns(seal, player) end,
    on_use = function(self, event, target, player)
      local kingdoms = {}
      for _, p in ipairs(player.room.alive_players) do table.insertIfNeed(kingdoms, p.kingdom) end
      player:drawCards(#kingdoms, seal.name)
    end,
  })
  on_loss(seal, "mandate_seal", function(player) player.room:loseHp(player, 1, seal.name) end)

  local arts = equip("essential_arts", "太平要术", "出牌阶段限一次，弃置一张牌，然后从弃牌堆取得一张同点数牌。", treasure)
  arts:addEffect("active", {
    card_num = 1, target_num = 0, max_phase_use_time = 1,
    card_filter = function(self, player, id, selected) return #selected == 0 and not player:prohibitDiscard(id) end,
    on_use = function(self, room, effect)
      local from, id = effect.from, effect.cards[1]
      local number = Fk:getCardById(id).number
      room:throwCard({ id }, arts.name, from, from)
      if from.dead then return end
      local ids = table.filter(room.discard_pile, function(cid) return Fk:getCardById(cid).number == number end)
      if #ids == 0 then return end
      room:fillAG(from, ids)
      local chosen = room:askToAG(from, { id_list = ids, cancelable = false, skill_name = arts.name })
      room:closeAG(from)
      room:obtainCard(from, chosen, true, fk.ReasonPrey, from, arts.name)
    end,
  })

  local bright = equip("bright_armor", "明光铠", "使用此牌时可令攻击范围包含你的其他角色依次弃置一张牌。其他角色受到伤害时，可令其获得此装备。", armor)
  bright:addEffect(fk.Damaged, {
    can_trigger = function(self, event, target, player) return target ~= player and target:isAlive() and owns(bright, player) end,
    on_use = function(self, event, target, player)
      local ids = player:getEquipments(armor)
      local id = table.find(ids, function(cid) return Fk:getCardById(cid).name == "mandate_bright_armor" end)
      if id then player.room:obtainCard(target, id, true, fk.ReasonGive, player, bright.name) end
    end,
  })
  local bright_use = fk.CreateSkill { name = "mandate_bright_armor_use" }
  pack:loadSkillSkels { bright_use }
  bright_use:addEffect(fk.CardUsing, {
    global = true,
    can_trigger = function(self, event, target, player, data)
      return target == player and data.card.name == "mandate_bright_armor"
        and table.find(player.room:getOtherPlayers(player), function(p) return p:inMyAttackRange(player) and not p:isNude() end)
    end,
    on_use = function(self, event, target, player)
      for _, p in ipairs(player.room:getOtherPlayers(player)) do
        if p:isAlive() and p:inMyAttackRange(player) then
          player.room:askToDiscard(p, { min_num = 1, max_num = 1, include_equip = true, cancelable = false, skill_name = bright.name })
        end
      end
    end,
  })
  Fk:loadTranslationTable { [bright_use.name] = "明光铠" }

  local ox_pile = "$mandate_wooden_ox"
  local ox = equip("wooden_ox", "木牛流马", "出牌阶段限一次，可将一张手牌置于此牌下，然后可将木牛流马移至另一名角色装备区。牌下的牌可如手牌使用或打出。", treasure)
  ox:addEffect("active", {
    card_num = 1, target_num = 0, max_phase_use_time = 1,
    card_filter = function(self, player, id, selected)
      return #selected == 0 and table.contains(player:getCardIds("h"), id)
    end,
    on_use = function(self, room, effect)
      local player = effect.from
      local id = table.find(player:getEquipments(treasure), function(cid) return Fk:getCardById(cid).name == "mandate_wooden_ox" end)
      if not id then return end
      player:addToPile(ox_pile, effect.cards, false, ox.name)
      if player.dead or room:getCardOwner(id) ~= player or room:getCardArea(id) ~= Card.PlayerEquip then return end
      local c = Fk:getCardById(id)
      local targets = table.filter(room:getOtherPlayers(player), function(p) return p:canMoveCardIntoEquip(c, false) end)
      if #targets == 0 then return end
      local choice = room:askToChoosePlayers(player, {
        min_num = 1, max_num = 1, targets = targets, cancelable = true, skill_name = ox.name,
      })
      if #choice == 1 then room:moveCardIntoEquip(choice[1], id, ox.name, false, player) end
    end,
  })
  ox:addEffect("filter", {
    global = true,
    handly_cards = function(self, player)
      if owns(ox, player) then return player:getPile(ox_pile) end
    end,
  })
  ox:addEffect(fk.AfterCardsMove, {
    global = true,
    can_refresh = function(self, event, target, player, moves)
      return #player:getPile(ox_pile) > 0 and table.find(moves, function(move)
        return move.from == player and table.find(move.moveInfo, function(info)
          return info.fromArea == Card.PlayerEquip and Fk:getCardById(info.cardId, true).name == "mandate_wooden_ox"
        end)
      end)
    end,
    on_refresh = function(self, event, target, player, moves)
      local room = player.room
      local move = table.find(moves, function(m)
        return m.from == player and table.find(m.moveInfo, function(info)
          return info.fromArea == Card.PlayerEquip and Fk:getCardById(info.cardId, true).name == "mandate_wooden_ox"
        end)
      end)
      local ids = player:getPile(ox_pile)
      if move.to and move.toArea == Card.PlayerEquip then
        move.to:addToPile(ox_pile, ids, false, ox.name)
      else
        room:moveCardTo(ids, Card.DiscardPile, nil, fk.ReasonPutIntoDiscardPile, ox.name, nil, true, player)
      end
    end,
  })
  Fk:loadTranslationTable { [ox_pile] = "木牛流马" }
end
