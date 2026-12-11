-- SPDX-License-Identifier: GPL-3.0-or-later
local court = require((...):gsub("warriors$", "court"))
return function(generals, troops, names, mandate)
  local function skill(id, label, description, tags)
    local result = fk.CreateSkill { name = "mandate_" .. id, tags = tags }
    names[result.name] = label
    names[":" .. result.name] = description
    return result
  end

  local function general(id, label, title, kingdom, hp, troop, skills, gender)
    local result = General:new(generals, "mandate_" .. id, kingdom, hp, hp, gender)
    generals:loadSkillSkels(skills)
    for _, entry in ipairs(skills) do result:addSkill(entry.name) end
    troops.for_general[result.name] = troop
    names[result.name] = label
    names["#" .. result.name] = title
  end

  local duel = skill("hengxiao", "横嚣",
    "锁定技，出牌阶段结束时，若你在当前阶段未使用过【杀】，你失去一点体力，再视为使用一张【决斗】。",
    { Skill.Compulsory })
  duel:addEffect(fk.EventPhaseEnd, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Play and player:hasSkill(duel.name)
        and player:usedCardTimes("slash", Player.HistoryPhase) == 0
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      room:loseHp(player, 1, duel.name)
      if player:isAlive() then
        room:askToUseVirtualCard(player, { name = "duel", skill_name = duel.name, cancelable = false })
      end
    end,
  })

  local ride = skill("zongchi", "纵驰",
    "锁定技，你与其他角色的距离-（1），且其他角色与你的距离+（1）；若你的装备区有坐骑牌，（）的数值改为你的体力值。",
    { Skill.Compulsory })
  local function rideDistance(player)
    if not player:hasSkill(ride.name) then return 0 end
    if #player:getEquipments(Card.SubtypeOffensiveRide) > 0 or #player:getEquipments(Card.SubtypeDefensiveRide) > 0 then
      return player.hp
    end
    return 1
  end
  ride:addEffect("distance", {
    correct_func = function(self, from, to)
      return rideDistance(to) - rideDistance(from)
    end,
  })
  general("machao", "马超", "猊骑慑武", "shu", 4, "cavalry", { duel, ride })

  local damage = skill("luoyi", "裸衣",
    "锁定技，若你的装备区仅有武器牌，你为伤害来源的【杀】或【决斗】造成伤害的值+1。",
    { Skill.Compulsory })
  damage:addEffect(fk.DamageCaused, {
    can_trigger = function(self, event, target, player, data)
      local weapons = player:getEquipments(Card.SubtypeWeapon)
      return target == player and player:hasSkill(damage.name) and #weapons > 0
        and #weapons == #player:getCardIds("e") and data.card
        and (data.card.trueName == "slash" or data.card.trueName == "duel")
    end,
    on_use = function(self, event, target, player, data) data:changeDamage(1) end,
  })
  local interrupt = skill("handou", "酣斗",
    "轮次技，其他角色在其出牌阶段开始时，你可弃置一张装备牌，再令其结束当前阶段；然后若你弃置的牌不为武器牌，你视为对其使用一张【决斗】。")
  interrupt:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target ~= player and target.phase == Player.Play and player:hasSkill(interrupt.name)
        and not player:isNude() and player:usedSkillTimes(interrupt.name, Player.HistoryRound) == 0
    end,
    on_cost = function(self, event, target, player)
      local cards = player.room:askToDiscard(player, {
        min_num = 1, max_num = 1, include_equip = true, cancelable = true, skip = true,
        pattern = ".|.|.|.|equip", skill_name = interrupt.name,
      })
      if #cards == 0 then return false end
      event:setCostData(self, { cards = cards })
      return true
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      local cards = event:getCostData(self).cards
      local subtype = Fk:getCardById(cards[1]).sub_type
      room:throwCard(cards, interrupt.name, player, player)
      target:endCurrentPhase()
      if subtype ~= Card.SubtypeWeapon and player:isAlive() and target:isAlive() then
        room:useVirtualCard("duel", nil, player, target, interrupt.name)
      end
    end,
  })
  general("xuchu", "许褚", "暴勇虎痴", "wei", 4, "infantry", { damage, interrupt })

  local discord = skill("lijian", "离间",
    "阶段技，你可弃置一张红心牌，再令一名男性角色视为对另一名男性角色使用一张【决斗】；若其中一名角色被另一名角色兵种克制，这些角色在当前阶段受到伤害的值+1。")
  local discord_mark = "mandate_lijian-phase"
  discord:addEffect("active", {
    card_num = 1,
    target_num = 2,
    max_phase_use_time = 1,
    card_filter = function(self, player, id, selected)
      return #selected == 0 and Fk:getCardById(id).suit == Card.Heart and not player:prohibitDiscard(id)
    end,
    target_filter = function(self, player, target, selected)
      return target ~= player and target:isMale() and #selected < 2 and not table.contains(selected, target)
        and (#selected == 0 or selected[1]:canUseTo(Fk:cloneCard("duel"), target))
    end,
    on_use = function(self, room, effect)
      local from, to = table.unpack(effect.tos)
      room:throwCard(effect.cards, discord.name, effect.from, effect.from)
      if troops.beats(from, to) or troops.beats(to, from) then
        room:addPlayerMark(from, discord_mark, 1)
        room:addPlayerMark(to, discord_mark, 1)
      end
      if from:isAlive() and to:isAlive() then room:useVirtualCard("duel", nil, from, to, discord.name) end
    end,
  })
  discord:addEffect(fk.DamageInflicted, {
    global = true,
    can_trigger = function(self, event, target, player)
      return target == player and player:getMark(discord_mark) > 0
    end,
    on_cost = Util.TrueFunc,
    on_use = function(self, event, target, player, data) data:changeDamage(1) end,
  })
  local moon = skill("biyue", "闭月", "锁定技，结束阶段，你摸X张牌（X为场上的女性角色数）。", { Skill.Compulsory })
  moon:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Finish and player:hasSkill(moon.name)
    end,
    on_use = function(self, event, target, player)
      local women = table.filter(player.room.alive_players, function(other) return other:isFemale() end)
      if #women > 0 then player:drawCards(#women, moon.name) end
    end,
  })
  general("diaochan", "貂蝉", "一舞倾世", "qun", 3, "outsider", { discord, moon }, General.Female)

  local raid = skill("duorui", "夺锐",
    "摸牌阶段结束时或你造成伤害时，你可明置一张【杀】，再获得一至两名其他角色各一张手牌，然后你弃置X张牌（X为这些角色中未被你兵种克制的角色数）。")
  local function raidTargets(player)
    return table.filter(player.room:getOtherPlayers(player), function(other) return not other:isKongcheng() end)
  end
  local function raidCards(player)
    return table.filter(player:getCardIds("h"), function(id)
      local card = Fk:getCardById(id)
      return card.trueName == "slash" and not mandate.is_revealed(card)
    end)
  end
  local function canRaid(player)
    return player:hasSkill(raid.name) and #raidCards(player) > 0 and #raidTargets(player) > 0
  end
  local function raidUse(self, event, target, player)
    local room = player.room
    local slash = room:askToChooseCard(player, { target = player, flag = { card_data = {{ "slash", raidCards(player) }} },
      skill_name = raid.name })
    if not slash then return end
    mandate.reveal(player, slash)
    local targets = room:askToChoosePlayers(player, {
      targets = raidTargets(player), min_num = 1, max_num = 2, skill_name = raid.name, cancelable = false,
    })
    local cost = 0
    for _, other in ipairs(targets) do
      if not troops.beats(player, other) then cost = cost + 1 end
      if player:isAlive() and other:isAlive() and not other:isKongcheng() then
        local id = room:askToChooseCard(player, { target = other, flag = "h", skill_name = raid.name })
        room:obtainCard(player, id, false, fk.ReasonPrey, player, raid.name)
      end
    end
    if cost > 0 and player:isAlive() then
      room:askToDiscard(player, { min_num = cost, max_num = cost, include_equip = true,
        cancelable = false, skill_name = raid.name })
    end
  end
  raid:addEffect(fk.EventPhaseEnd, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Draw and canRaid(player)
    end,
    on_use = raidUse,
  })
  raid:addEffect(fk.Damage, {
    can_trigger = function(self, event, target, player, data)
      return data.from == player and canRaid(player)
    end,
    on_use = raidUse,
  })
  general("zhangliao", "张辽", "威名止啼", "wei", 4, "infantry", { raid })

  local plunder = skill("jielie", "劫猎",
    "回合技，一名装备区有牌的其他角色受到伤害后，你可令其获得装备区的所有牌，再视为对其使用一张【趁火打劫】；然后你可使用一张装备牌，再对其造成一点伤害。")
  plunder:addEffect(fk.Damaged, {
    can_trigger = function(self, event, target, player)
      return target ~= player and target:isAlive() and #target:getCardIds("e") > 0
        and player:hasSkill(plunder.name) and player:usedSkillTimes(plunder.name, Player.HistoryTurn) == 0
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      room:obtainCard(target, target:getCardIds("e"), true, fk.ReasonJustMove, player, plunder.name)
      if not player:isAlive() or not target:isAlive() then return end
      room:useVirtualCard("mandate_raid", nil, player, target, plunder.name, true,
        { mandate_raid_target = target.id })
      if not player:isAlive() or not target:isAlive() then return end
      local equips = table.filter(player:getCardIds("h"), function(id) return Fk:getCardById(id).type == Card.TypeEquip end)
      if #equips > 0 and room:askToUseRealCard(player, { pattern = equips, skill_name = plunder.name, cancelable = true })
        and player:isAlive() and target:isAlive() then
        room:damage { from = player, to = target, damage = 1, skillName = plunder.name }
      end
    end,
  })
  general("panzhang", "潘璋", "锋刃斩虎", "wu", 4, "infantry", { plunder })

  local crown = skill("xumian", "虚冕",
    "锁定技，结束阶段，若【玉玺】未在其他角色的装备区，你声明一项“天命”；回合结束时，若【玉玺】在你的装备区，且你在当前回合执行过未被声明“天命”的操作，你执行一次“天命奖励”；轮次结束时，若【玉玺】在弃牌堆，你将【玉玺】置于你的装备区。",
    { Skill.Compulsory })
  local function sealIn(ids)
    return table.find(ids, function(id) return Fk:getCardById(id, true).name == "mandate_seal" end)
  end
  crown:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Finish and player:hasSkill(crown.name)
        and not table.find(player.room:getOtherPlayers(player), function(other) return sealIn(other:getCardIds("e")) end)
    end,
    on_use = function(self, event, target, player) mandate.declare(player) end,
  })
  crown:addEffect(fk.TurnEnd, {
    can_trigger = function(self, event, target, player)
      if target ~= player or not player:hasSkill(crown.name) or not sealIn(player:getCardIds("e")) then return false end
      for completed in pairs(mandate.completedMandates(player)) do
        if completed ~= mandate.currentMandate(player.room) then return true end
      end
      return false
    end,
    on_use = function(self, event, target, player) mandate.reward(player) end,
  })
  crown:addEffect(fk.RoundEnd, {
    can_trigger = function(self, event, target, player)
      return player:hasSkill(crown.name) and sealIn(player.room.discard_pile) ~= nil
    end,
    on_use = function(self, event, target, player)
      local id = sealIn(player.room.discard_pile)
      if id then player.room:moveCardIntoEquip(player, id, crown.name, true, player) end
    end,
  })
  general("yuanshu", "袁术", "妄尊伪帝", "qun", 4, "infantry", { crown })

  local charge = skill("yicong", "义从",
    "转换技，一名角色的准备阶段，你可弃置一张手牌，再令其与除其以外的所有角色的距离①+X②-X（X为你的体力值），直到当前回合结束；然后若你与其的兵种相同，你可获得一名与你兵种不同的其他角色的一张手牌。",
    { Skill.Switch })
  local charge_mark = "mandate_yicong-turn"
  charge:addEffect("distance", {
    global = true,
    correct_func = function(self, from, to)
      if from == to then return 0 end
      return from:getMark(charge_mark) + to:getMark(charge_mark)
    end,
  })
  charge:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target.phase == Player.Start and player:hasSkill(charge.name) and not player:isKongcheng()
    end,
    on_cost = function(self, event, target, player)
      local cards = player.room:askToDiscard(player, {
        min_num = 1, max_num = 1, include_equip = false, cancelable = true, skip = true, skill_name = charge.name,
      })
      if #cards == 0 then return false end
      event:setCostData(self, { cards = cards, increase = player:getSwitchSkillState(charge.name) == fk.SwitchYang })
      return true
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      local cost = event:getCostData(self)
      room:throwCard(cost.cards, charge.name, player, player)
      if not player:isAlive() or not target:isAlive() then return end
      room:addPlayerMark(target, charge_mark, cost.increase and player.hp or -player.hp)
      local troop = troops.get(player)
      if troop ~= troops.get(target) then return end
      local candidates = table.filter(room:getOtherPlayers(player), function(other)
        return troops.get(other) ~= troop and not other:isKongcheng()
      end)
      if #candidates == 0 then return end
      local chosen = room:askToChoosePlayers(player, { targets = candidates, min_num = 1, max_num = 1,
        skill_name = charge.name, cancelable = true })
      if #chosen == 0 then return end
      local id = room:askToChooseCard(player, { target = chosen[1], flag = "h", skill_name = charge.name })
      room:obtainCard(player, id, false, fk.ReasonPrey, player, charge.name)
    end,
  })
  general("gongsunzan", "公孙瓒", "策马逐疆", "qun", 4, "cavalry", { charge })

  local prohibition = skill("jinjiu", "禁酒",
    "锁定技，出牌阶段，所有角色的【酒】视为【杀】；你使用此类【杀】时，无视次数的限制。",
    { Skill.Compulsory })
  prohibition:addEffect("filter", {
    global = true,
    card_filter = function(self, card, player, judging)
      local current = Fk:currentRoom():getCurrent()
      return not judging and current and current.phase == Player.Play and current:hasSkill(prohibition.name)
        and card.trueName == "analeptic" and table.contains(player:getCardIds("h"), card.id)
    end,
    view_as = function(self, player, card)
      local slash = Fk:cloneCard("slash", card.suit, card.number)
      slash.skillName = prohibition.name
      return slash
    end,
  })
  prohibition:addEffect("targetmod", {
    bypass_times = function(self, player, card_skill, scope, card)
      return player:hasSkill(prohibition.name) and scope == Player.HistoryPhase and card
        and card.trueName == "slash" and table.contains(card.skillNames, prohibition.name)
    end,
  })
  local command = skill("zhihui", "指麾",
    "阶段技，你可令一名其他角色依次选择是否重铸一张不为【杀】的基本牌、是否弃置一张非基本牌。然后你可执行其未执行的任意项，每执行一项后，你再视为对其使用一张【杀】。")
  command:addEffect("active", {
    card_num = 0, target_num = 1, max_phase_use_time = 1,
    card_filter = Util.FalseFunc,
    target_filter = function(self, player, target, selected) return target ~= player and #selected == 0 end,
    on_use = function(self, room, effect)
      local player, other = effect.from, effect.tos[1]
      local function recast(who)
        if not who:isAlive() then return false end
        local legal = table.filter(who:getCardIds("he"), function(id)
          local card = Fk:getCardById(id)
          return card.type == Card.TypeBasic and card.trueName ~= "slash"
        end)
        if #legal == 0 then return false end
        local cards = room:askToCards(who, { min_num = 1, max_num = 1, include_equip = true,
          pattern = tostring(Exppattern { id = legal }), skill_name = command.name, cancelable = true })
        if #cards == 0 then return false end
        room:recastCard(cards, who, command.name)
        return true
      end
      local function discard(who)
        if not who:isAlive() then return false end
        local legal = table.filter(who:getCardIds("he"), function(id)
          return Fk:getCardById(id).type ~= Card.TypeBasic and not who:prohibitDiscard(id)
        end)
        if #legal == 0 then return false end
        return #room:askToDiscard(who, { min_num = 1, max_num = 1, include_equip = true,
          pattern = tostring(Exppattern { id = legal }), skill_name = command.name, cancelable = true }) > 0
      end
      local recast_done = recast(other)
      local discard_done = discard(other)
      for _, action in ipairs({ { recast_done, recast }, { discard_done, discard } }) do
        if not action[1] and action[2](player) and player:isAlive() and other:isAlive() then
          room:useVirtualCard("slash", nil, player, other, command.name, true)
        end
      end
    end,
  })
  general("gaoshun", "高顺", "陷阵无前", "qun", 4, "infantry", { prohibition, command })

  local grit = skill("buqu", "不屈",
    "锁定技，你受到伤害时，你发起判定；若你无与此判定牌的点数相同的除外牌，你回复一点体力，再将此牌除外。",
    { Skill.Compulsory })
  local excluded = "mandate_buqu_excluded"
  names[excluded] = "除外"
  grit:addEffect(fk.DamageInflicted, {
    can_trigger = function(self, event, target, player)
      return target == player and player:hasSkill(grit.name)
    end,
    on_use = function(self, event, target, player)
      player.room:judge { who = player, reason = grit.name }
    end,
  })
  grit:addEffect(fk.FinishJudge, {
    global = true,
    can_trigger = function(self, event, target, player, data)
      return target == player and player:isAlive() and data.reason == grit.name and data.card
        and not table.find(player:getPile(excluded), function(id) return Fk:getCardById(id, true).number == data.card.number end)
    end,
    on_cost = Util.TrueFunc,
    on_use = function(self, event, target, player, data)
      local room = player.room
      local id = data.card:getEffectiveId()
      if player:isWounded() then room:recover { who = player, num = 1, skillName = grit.name } end
      if player:isAlive() and room:getCardArea(id) == Card.Processing then
        player:addToPile(excluded, { id }, true, grit.name)
      end
    end,
  })
  local guard = skill("dianhou", "殿后",
    "阶段技，你可将你的所有手牌或装备区的一张牌当一张【决斗】使用；你因此牌受到伤害后，你可令一名其他角色摸两张牌。")
  guard:addEffect("viewas", {
    pattern = "duel", max_phase_use_time = 1,
    enabled_at_play = function(self, player) return player:usedSkillTimes(guard.name, Player.HistoryPhase) == 0 end,
    enabled_at_response = Util.FalseFunc,
    card_filter = function(self, player, id, selected)
      local hand = player:getCardIds("h")
      if #selected == 0 then return table.contains(player:getCardIds("he"), id) end
      return table.contains(hand, selected[1]) and table.contains(hand, id) and not table.contains(selected, id)
    end,
    view_as = function(self, player, cards)
      local hand = player:getCardIds("h")
      local equip = #cards == 1 and table.contains(player:getCardIds("e"), cards[1])
      if not equip and (#hand == 0 or #cards ~= #hand or not table.every(cards, function(id) return table.contains(hand, id) end)) then return end
      local card = Fk:cloneCard("duel")
      card.skillName = guard.name
      card:addSubcards(cards)
      return card
    end,
  })
  guard:addEffect(fk.Damaged, {
    can_trigger = function(self, event, target, player, data)
      return target == player and player:hasSkill(guard.name) and data.card
        and table.contains(data.card.skillNames, guard.name) and #player.room:getOtherPlayers(player) > 0
    end,
    on_cost = function(self, event, target, player)
      local chosen = player.room:askToChoosePlayers(player, { targets = player.room:getOtherPlayers(player),
        min_num = 1, max_num = 1, skill_name = guard.name, cancelable = true })
      if #chosen == 0 then return false end
      event:setCostData(self, { tos = chosen })
      return true
    end,
    on_use = function(self, event)
      local other = event:getCostData(self).tos[1]
      if other:isAlive() then other:drawCards(2, guard.name) end
    end,
  })
  general("zhoutai", "周泰", "名誉之痕", "wu", 4, "infantry", { grit, guard })

  local balk = skill("bahu", "跋扈",
    "准备阶段，你可与一名其他角色交换装备区的所有牌；结束阶段，此次与你交换牌的角色选择再交换一次，或令你弃置等同于你装备数的牌。")
  local balk_mark = "mandate_bahu-turn"
  balk:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Start and player:hasSkill(balk.name)
        and #player.room:getOtherPlayers(player) > 0
    end,
    on_cost = function(self, event, target, player)
      local chosen = player.room:askToChoosePlayers(player, { targets = player.room:getOtherPlayers(player),
        min_num = 1, max_num = 1, skill_name = balk.name, cancelable = true })
      if #chosen == 0 then return false end
      event:setCostData(self, { tos = chosen })
      return true
    end,
    on_use = function(self, event, target, player)
      local other = event:getCostData(self).tos[1]
      player.room:setPlayerMark(player, balk_mark, other.id)
      player.room:swapAllCards(player, { player, other }, balk.name, "e")
    end,
  })
  balk:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      if target ~= player or player.phase ~= Player.Finish or player:getMark(balk_mark) == 0 then return false end
      local other = player.room:getPlayerById(player:getMark(balk_mark))
      return other and other:isAlive()
    end,
    on_cost = Util.TrueFunc,
    on_use = function(self, event, target, player)
      local room = player.room
      local other = room:getPlayerById(player:getMark(balk_mark))
      if room:askToChoice(other, { choices = { "mandate_bahu_exchange", "mandate_bahu_discard" }, skill_name = balk.name })
        == "mandate_bahu_exchange" then
        room:swapAllCards(other, { player, other }, balk.name, "e")
      else
        local count = #player:getCardIds("e")
        if count > 0 then room:askToDiscard(player, { min_num = count, max_num = count, include_equip = true,
          skill_name = balk.name, cancelable = false }) end
      end
    end,
  })
  names.mandate_bahu_exchange = "交换装备区的所有牌"
  names.mandate_bahu_discard = "令其弃置等同于其装备数的牌"
  local wit = skill("jiezhi", "捷智",
    "阶段技，你可将一张手牌当一张你在当前回合使用过的基本牌或普通锦囊牌使用；然后你可弃置装备区中本阶段未置入的一张牌，重置此技能的次数。")
  local used_mark = "mandate_jiezhi_used-turn"
  local new_equip = "mandate_jiezhi_equip-phase"
  wit:addEffect(fk.CardUsing, {
    can_refresh = function(self, event, target, player, data)
      return target == player and player:hasSkill(wit.name)
        and (data.card.type == Card.TypeBasic or data.card:isCommonTrick())
    end,
    on_refresh = function(self, event, target, player, data)
      player.room:addTableMarkIfNeed(player, used_mark, data.card.name)
    end,
  })
  wit:addEffect(fk.AfterCardsMove, {
    can_refresh = function(self, event, target, player)
      return player.phase == Player.Play and player:hasSkill(wit.name)
    end,
    on_refresh = function(self, event, target, player, moves)
      for _, move in ipairs(moves) do
        if move.to == player and move.toArea == Card.PlayerEquip then
          for _, info in ipairs(move.moveInfo) do player.room:addTableMarkIfNeed(player, new_equip, info.cardId) end
        end
      end
    end,
  })
  wit:addEffect("viewas", {
    handly_pile = false, max_phase_use_time = 1,
    enabled_at_play = function(self, player) return #player:getTableMark(used_mark) > 0 and not player:isKongcheng() end,
    enabled_at_response = Util.FalseFunc,
    interaction = function(self, player)
      local choices = table.filter(player:getTableMark(used_mark), function(name) return player:canUse(Fk:cloneCard(name)) end)
      return UI.CardNameBox { choices = choices }
    end,
    card_filter = function(self, player, id, selected)
      return #selected == 0 and table.contains(player:getCardIds("h"), id)
    end,
    view_as = function(self, player, cards)
      local chosen = self.interaction.data
      if #cards ~= 1 or not chosen or not table.contains(player:getTableMark(used_mark), chosen) then return end
      local card = Fk:cloneCard(chosen)
      card.skillName = wit.name
      card:addSubcard(cards[1])
      return card
    end,
  })
  wit:addEffect(fk.CardUseFinished, {
    can_trigger = function(self, event, target, player, data)
      return target == player and player:isAlive() and table.contains(data.card.skillNames, wit.name)
    end,
    on_cost = Util.TrueFunc,
    on_use = function(self, event, target, player)
      local room = player.room
      local legal = table.filter(player:getCardIds("e"), function(id)
        return not table.contains(player:getTableMark(new_equip), id) and not player:prohibitDiscard(id)
      end)
      if #legal == 0 then return end
      local discarded = room:askToDiscard(player, { min_num = 1, max_num = 1, include_equip = true,
        pattern = tostring(Exppattern { id = legal }), skill_name = wit.name, cancelable = true })
      if #discarded > 0 then player:setSkillUseHistory(wit.name, 0, Player.HistoryPhase) end
    end,
  })
  general("zhugeke", "诸葛恪", "兴家赤族", "wu", 3, "crossbowman", { balk, wit })

  local wind = skill("chenglan", "乘岚",
    "摸牌阶段，你可额外摸X张牌（X为你的攻击范围），然后你依次使用或重铸一张不为你在当前阶段获得的手牌。")
  local wind_used = "mandate_chenglan-phase"
  local drawn = "mandate_chenglan_gained-phase"
  wind:addEffect(fk.AfterCardsMove, {
    can_refresh = function(self, event, target, player)
      return player.phase == Player.Draw and player:hasSkill(wind.name)
    end,
    on_refresh = function(self, event, target, player, moves)
      for _, move in ipairs(moves) do
        if move.to == player and move.toArea == Card.PlayerHand then
          for _, info in ipairs(move.moveInfo) do player.room:addTableMarkIfNeed(player, drawn, info.cardId) end
        end
      end
    end,
  })
  wind:addEffect(fk.DrawNCards, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Draw and player:hasSkill(wind.name)
    end,
    on_use = function(self, event, target, player, data)
      data.n = data.n + player:getAttackRange()
      player.room:setPlayerMark(player, wind_used, 1)
    end,
  })
  wind:addEffect(fk.AfterDrawNCards, {
    can_trigger = function(self, event, target, player)
      return target == player and player:getMark(wind_used) ~= 0
    end,
    on_cost = Util.TrueFunc,
    on_use = function(self, event, target, player)
      local room = player.room
      local old = table.filter(player:getCardIds("h"), function(id) return not table.contains(player:getTableMark(drawn), id) end)
      if #old == 0 then return end
      if room:askToUseRealCard(player, { pattern = old, skill_name = wind.name, cancelable = true }) then return end
      local cards = room:askToCards(player, { min_num = 1, max_num = 1, include_equip = false,
        pattern = tostring(Exppattern { id = old }), skill_name = wind.name, cancelable = false })
      if #cards > 0 then room:recastCard(cards, player, wind.name) end
    end,
  })
  local fire = skill("yanqu", "炎曲",
    "阶段技，若你在当前回合已使用的牌数不少于四，你可令至多三名其他角色依次选择弃置两张牌，或受到你造成的1点火焰伤害。")
  local count_mark = "mandate_yanqu_uses-turn"
  fire:addEffect(fk.CardUsing, {
    can_refresh = function(self, event, target, player) return target == player and player:hasSkill(fire.name) end,
    on_refresh = function(self, event, target, player) player.room:addPlayerMark(player, count_mark, 1) end,
  })
  fire:addEffect("active", {
    card_num = 0, min_target_num = 1, max_target_num = 3, max_phase_use_time = 1,
    card_filter = Util.FalseFunc,
    can_use = function(self, player) return player:getMark(count_mark) >= 4 end,
    target_filter = function(self, player, target, selected)
      return target ~= player and #selected < 3 and not table.contains(selected, target)
    end,
    on_use = function(self, room, effect)
      for _, target in ipairs(effect.tos) do
        if target:isAlive() then
          local legal = table.filter(target:getCardIds("he"), function(id) return not target:prohibitDiscard(id) end)
          local discarded = #legal >= 2 and room:askToDiscard(target, { min_num = 2, max_num = 2, include_equip = true,
            skill_name = fire.name, cancelable = true }) or {}
          if #discarded < 2 and target:isAlive() then
            room:damage { from = effect.from, to = target, damage = 1, damageType = fk.FireDamage, skillName = fire.name }
          end
        end
      end
    end,
  })
  general("zhouyu", "周瑜", "烈帅燃州", "wu", 3, "infantry", { wind, fire })
  court(general, skill, mandate)
end
