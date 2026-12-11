-- SPDX-License-Identifier: GPL-3.0-or-later
return function(general, skill, mandate)
  local function hasLordSkill(player)
    for _, name in ipairs({ player.general, player.deputyGeneral }) do
      local entry = Fk.generals[name]
      if entry then
        for _, id in ipairs(entry:getSkillNameList(true)) do
          if Fk.skills[id] and Fk.skills[id]:hasTag(Skill.Lord) then return true end
        end
      end
    end
    return false
  end

  local exchange = skill("wangye", "王业",
    "出牌阶段，你可以获得或交给一名其他角色一张手牌，然后若你与该角色的手牌数相同，你可回复一点体力；否则你在当前阶段不能发动此技能。")
  local blocked = "mandate_wangye_failed-phase"
  exchange:addEffect("active", {
    card_num = 0, target_num = 1, card_filter = Util.FalseFunc,
    can_use = function(self, player) return player:getMark(blocked) == 0 end,
    target_filter = function(self, player, target, selected)
      return #selected == 0 and target ~= player and (not target:isKongcheng() or not player:isKongcheng())
    end,
    on_use = function(self, room, effect)
      local player, other = effect.from, effect.tos[1]
      local choices = {}
      if not other:isKongcheng() then choices[#choices + 1] = "mandate_wangye_take" end
      if not player:isKongcheng() then choices[#choices + 1] = "mandate_wangye_give" end
      if #choices == 0 then return end
      local choice = room:askToChoice(player, { choices = choices, skill_name = exchange.name })
      local taking = choice == "mandate_wangye_take"
      local giver, receiver = taking and other or player, taking and player or other
      local id = room:askToChooseCard(player, { target = giver, flag = "h", skill_name = exchange.name })
      room:obtainCard(receiver, id, false, taking and fk.ReasonPrey or fk.ReasonGive, player, exchange.name)
      if not player:isAlive() then return end
      if player:getHandcardNum() ~= other:getHandcardNum() then
        room:setPlayerMark(player, blocked, 1)
      elseif player:isWounded() and room:askToSkillInvoke(player, { skill_name = exchange.name }) then
        room:recover { who = player, num = 1, skillName = exchange.name }
      end
    end,
  })
  Fk:loadTranslationTable { mandate_wangye_take = "获得其一张手牌", mandate_wangye_give = "交给其一张手牌" }

  local aid = skill("renwang", "仁望",
    "主公技，你需使用【杀】或【闪】时，你可令与你势力相同的其他角色依次选择是否代替你使用之；若其他角色的武将牌上均无主公技，发动此技能无视势力的限制。",
    { Skill.Lord })
  local function helpers(player)
    local others = Fk:currentRoom():getOtherPlayers(player)
    if not table.find(others, hasLordSkill) then return others end
    return table.filter(others, function(other) return other.kingdom == player.kingdom end)
  end
  aid:addEffect("viewas", {
    pattern = "slash,jink", card_filter = Util.FalseFunc,
    enabled_at_play = function(self, player) return #helpers(player) > 0 end,
    enabled_at_response = function(self, player, response) return not response and #helpers(player) > 0 end,
    interaction = function(self, player)
      local names = player:getViewAsCardNames(aid.name, { "slash", "jink" })
      return UI.CardNameBox { choices = names, all_choices = { "slash", "jink" } }
    end,
    view_as = function(self, player, cards)
      local name = self.interaction.data
      if #cards ~= 0 or (name ~= "slash" and name ~= "jink") then return end
      local card = Fk:cloneCard(name)
      card.skillName = aid.name
      return card
    end,
    before_use = function(self, player, use)
      local room = player.room
      for _, other in ipairs(helpers(player)) do
        local response = room:askToResponse(other, { skill_name = aid.name, pattern = use.card.trueName, cancelable = true })
        if response then
          response.skipDrop = true
          room:responseCard(response)
          use.card = response.card
          return
        end
      end
      return aid.name
    end,
  })
  general("liubei", "刘备", "天剑君执", "shu", 4, "infantry", { exchange, aid })

  local hero = skill("jianxiong", "奸雄",
    "轮次技，你造成或受到伤害后，你可依次获得所有其他角色的一张手牌，然后你选择明置一张点数大于当前手牌数的牌并重置此技能，或将武将牌翻面。")
  local function canHero(player)
    return player:isAlive() and player:hasSkill(hero.name) and player:usedSkillTimes(hero.name, Player.HistoryRound) == 0
  end
  local function heroUse(self, event, target, player)
    local room = player.room
    for _, other in ipairs(room:getOtherPlayers(player)) do
      if not player:isAlive() then return end
      if other:isAlive() and not other:isKongcheng() then
        local id = room:askToChooseCard(player, { target = other, flag = "h", skill_name = hero.name })
        room:obtainCard(player, id, false, fk.ReasonPrey, player, hero.name)
      end
    end
    if not player:isAlive() then return end
    local eligible = table.filter(player:getCardIds("h"), function(id)
      local card = Fk:getCardById(id, true)
      return card.number > player:getHandcardNum() and not mandate.is_revealed(card)
    end)
    local revealed = #eligible > 0 and room:askToCards(player, { min_num = 1, max_num = 1, include_equip = false,
      pattern = tostring(Exppattern { id = eligible }), skill_name = hero.name, cancelable = true }) or {}
    if #revealed > 0 then
      mandate.reveal(player, revealed[1])
      player:setSkillUseHistory(hero.name, 0, Player.HistoryRound)
    else
      player:turnOver()
    end
  end
  hero:addEffect(fk.Damage, {
    can_trigger = function(self, event, target, player, data) return data.from == player and canHero(player) end,
    on_use = heroUse,
  })
  hero:addEffect(fk.Damaged, {
    can_trigger = function(self, event, target, player) return target == player and canHero(player) end,
    on_use = heroUse,
  })
  local allegiance = skill("guixin", "归心",
    "主公技，你获得与你势力相同的其他角色的牌时，其可令你声明一项“天命”；若主公的武将牌上无主公技，其他角色发动此技能时，无视标签的限制。",
    { Skill.Lord })
  allegiance:addEffect(fk.AfterCardsMove, {
    global = true,
    can_trigger = function(self, event, target, player, moves)
      if not player:isAlive() then return false end
      local lord = table.find(player.room.alive_players, function(other) return other.role == "lord" end)
      if not player:hasSkill(allegiance.name) then
        if not lord or hasLordSkill(lord) or not table.contains(Fk.generals[player.general]:getSkillNameList(true), allegiance.name) then
          return false
        end
      end
      return table.find(moves, function(move)
        return move.to == player and move.toArea == Card.PlayerHand and move.from and move.from ~= player
          and move.from:isAlive() and move.from.kingdom == player.kingdom
      end) ~= nil
    end,
    on_cost = Util.TrueFunc,
    on_use = function(self, event, target, player, moves)
      local seen = {}
      for _, move in ipairs(moves) do
        local other = move.from
        if move.to == player and move.toArea == Card.PlayerHand and other and other ~= player
          and other:isAlive() and other.kingdom == player.kingdom and not seen[other.id] then
          seen[other.id] = true
          if player:isAlive() and player.room:askToSkillInvoke(other, { skill_name = allegiance.name }) then
            mandate.declare(player)
          end
        end
      end
    end,
  })
  general("caocao", "曹操", "孤行霸道", "wei", 4, "cavalry", { hero, allegiance })

  local tactics = skill("qiaobian", "巧变",
    "判定阶段开始时或你受到伤害后，你可重铸一张手牌，再可将任意角色判定区或装备区的一张与重铸牌类别不同的牌置入另一名角色的对应区域；然后若你的判定区有牌，你可回复一点体力。")
  local function tacticsCost(self, event, target, player)
    local cards = player.room:askToCards(player, { min_num = 1, max_num = 1, include_equip = false,
      cancelable = true, skill_name = tactics.name })
    if #cards == 0 then return false end
    event:setCostData(self, { cards = cards })
    return true
  end
  local function tacticsUse(self, event, target, player)
    local room = player.room
    local cards = event:getCostData(self).cards
    local kind = Fk:getCardById(cards[1]).type
    room:recastCard(cards, player, tactics.name)
    if not player:isAlive() then return end
    local excluded = {}
    for _, other in ipairs(room.alive_players) do
      for _, id in ipairs(other:getCardIds("ej")) do
        if Fk:getCardById(id).type == kind then excluded[#excluded + 1] = id end
      end
    end
    local pair = room:askToChooseToMoveCardInBoard(player,
      { skill_name = tactics.name, exclude_ids = excluded, cancelable = true })
    if #pair == 2 then
      room:askToMoveCardInBoard(player, { target_one = pair[1], target_two = pair[2],
        skill_name = tactics.name, exclude_ids = excluded })
    end
    if player:isAlive() and player:isWounded() and #player:getCardIds("j") > 0
      and room:askToSkillInvoke(player, { skill_name = tactics.name }) then
      room:recover { who = player, num = 1, skillName = tactics.name }
    end
  end
  tactics:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Judge and player:hasSkill(tactics.name) and not player:isKongcheng()
    end,
    on_cost = tacticsCost,
    on_use = tacticsUse,
  })
  tactics:addEffect(fk.Damaged, {
    can_trigger = function(self, event, target, player)
      return target == player and player:hasSkill(tactics.name) and not player:isKongcheng()
    end,
    on_cost = tacticsCost,
    on_use = tacticsUse,
  })
  general("zhanghe", "张郃", "料敌机先", "wei", 4, "crossbowman", { tactics })

  local bulwark = skill("jingping", "靖屏",
    "锁定技，若你仅有一张手牌，此牌视为【杀】；若此牌的原牌面为【杀】，你将此牌当任意基本牌使用或打出。",
    { Skill.Compulsory })
  local function onlySlash(player)
    local hand = player:getCardIds("h")
    return #hand == 1 and Fk:getCardById(hand[1], true).trueName == "slash" and hand[1] or nil
  end
  bulwark:addEffect("filter", {
    card_filter = function(self, card, player, judging)
      local hand = player:getCardIds("h")
      return not judging and player:hasSkill(bulwark.name) and #hand == 1 and hand[1] == card.id
        and card.name ~= "slash"
    end,
    view_as = function(self, player, card)
      local slash = Fk:cloneCard("slash", card.suit, card.number)
      slash.skillName = bulwark.name
      return slash
    end,
  })
  bulwark:addEffect("viewas", {
    pattern = ".|.|.|.|basic",
    enabled_at_play = function(self, player) return onlySlash(player) ~= nil end,
    enabled_at_response = function(self, player) return onlySlash(player) ~= nil end,
    interaction = function(self, player)
      local cards = table.filter(Fk:getAllCardNames("b"), function(name) return Fk:cloneCard(name).type == Card.TypeBasic end)
      return UI.CardNameBox { choices = player:getViewAsCardNames(bulwark.name, cards, { onlySlash(player) }), all_choices = cards }
    end,
    card_filter = function(self, player, id, selected) return #selected == 0 and id == onlySlash(player) end,
    view_as = function(self, player, cards)
      local name = self.interaction.data
      if #cards ~= 1 or cards[1] ~= onlySlash(player) or not Fk.all_card_types[name] then return end
      local card = Fk:cloneCard(name)
      if card.type ~= Card.TypeBasic then return end
      card.skillName = bulwark.name
      card:addSubcard(cards[1])
      return card
    end,
  })
  local exile = skill("nangui", "难归",
    "独往技，锁定技，回合结束时，你减一点体力上限，再执行一个额外回合。", { Skill.Compulsory })
  local awakened = "mandate_nangui_awakened"
  exile:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      if target ~= player or player.phase ~= Player.Start or not player:hasSkill(exile.name)
        or player:getMark(awakened) ~= 0 then return false end
      return not table.find(player.room:getOtherPlayers(player), function(other) return other.role == player.role end)
    end,
    on_cost = function(self, event, target, player)
      return player.room:askToSkillInvoke(player, { skill_name = exile.name })
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      player.role_shown = true
      room:broadcastProperty(player, "role")
      room:broadcastProperty(player, "role_shown")
      room:setPlayerMark(player, awakened, 1)
    end,
  })
  exile:addEffect(fk.TurnEnd, {
    can_trigger = function(self, event, target, player)
      return target == player and player:isAlive() and player:hasSkill(exile.name) and player:getMark(awakened) ~= 0
    end,
    on_use = function(self, event, target, player)
      player.room:changeMaxHp(player, -1)
      if player:isAlive() then player:gainAnExtraTurn(true, exile.name) end
    end,
  })
  general("xiahouba", "夏侯霸", "壮志棘途", "shu", 4, "crossbowman", { bulwark, exile })

  local polish = skill("dili", "砥砺", "传承技，你的攻击范围减少时，你可重铸一张牌。")
  local range_mark = "mandate_dili_range"
  local function rememberRange(self, event, target, player)
    player.room:setPlayerMark(player, range_mark, { player:getAttackRange() })
  end
  for _, event_type in ipairs({ fk.GameStart, fk.BeforeCardsMove, fk.EventPhaseChanging, fk.BeforeHpChanged }) do
    polish:addEffect(event_type, {
      can_refresh = function(self, event, target, player) return player:hasSkill(polish.name) end,
      on_refresh = rememberRange,
    })
  end
  for _, event_type in ipairs({ fk.AfterCardsMove, fk.EventPhaseStart, fk.HpChanged, fk.AfterPropertyChange }) do
    polish:addEffect(event_type, {
      can_trigger = function(self, event, target, player)
        local previous = player:getTableMark(range_mark)[1]
        return player:hasSkill(polish.name) and previous and previous > player:getAttackRange() and not player:isNude()
      end,
      on_cost = function(self, event, target, player)
        rememberRange(self, event, target, player)
        local cards = player.room:askToCards(player, { min_num = 1, max_num = 1, include_equip = true,
          skill_name = polish.name, cancelable = true })
        if #cards == 0 then return false end
        event:setCostData(self, { cards = cards })
        return true
      end,
      on_use = function(self, event, target, player)
        player.room:recastCard(event:getCostData(self).cards, player, polish.name)
      end,
    })
  end
  polish:addEffect(fk.Death, {
    can_trigger = function(self, event, target, player)
      return target == player and player:hasSkill(polish.name, true) and #player.room:getOtherPlayers(player) > 0
    end,
    on_cost = function(self, event, target, player)
      local chosen = player.room:askToChoosePlayers(player, { targets = player.room:getOtherPlayers(player),
        min_num = 1, max_num = 1, cancelable = true, skill_name = polish.name })
      if #chosen == 0 then return false end
      event:setCostData(self, { tos = chosen })
      return true
    end,
    on_use = function(self, event, target, player)
      local other = event:getCostData(self).tos[1]
      player.room:handleAddLoseSkills(other, polish.name, polish.name)
      player.room:setPlayerMark(other, range_mark, { other:getAttackRange() })
    end,
  })
  local volunteer = skill("qingying", "请缨",
    "其他角色使用【杀】对在你攻击范围内的角色造成伤害后，你可视为对在其攻击范围外的另一名角色使用一张【杀】。")
  local function volunteerTargets(player, victim, source)
    local slash = Fk:cloneCard("slash")
    return table.filter(player.room:getOtherPlayers(player), function(other)
      return other ~= victim and not source:inMyAttackRange(other)
        and player:canUseTo(slash, other, { bypass_times = true })
    end)
  end
  volunteer:addEffect(fk.Damaged, {
    can_trigger = function(self, event, target, player, data)
      return player:hasSkill(volunteer.name) and data.from and data.from ~= player
        and data.card and data.card.trueName == "slash" and player:inMyAttackRange(target)
        and #volunteerTargets(player, target, data.from) > 0
    end,
    on_cost = function(self, event, target, player, data)
      local chosen = player.room:askToChoosePlayers(player, { targets = volunteerTargets(player, target, data.from),
        min_num = 1, max_num = 1, cancelable = true, skill_name = volunteer.name })
      if #chosen == 0 then return false end
      event:setCostData(self, { tos = chosen })
      return true
    end,
    on_use = function(self, event, target, player)
      player.room:useVirtualCard("slash", nil, player, event:getCostData(self).tos[1], volunteer.name, true)
    end,
  })
  general("huangzhong", "黄忠", "神弓定军", "shu", 4, "crossbowman", { polish, volunteer })

  local omen = skill("guicai", "鬼才",
    "判定阶段开始时，若你的判定区无牌，你可视为使用一张普通锦囊牌，再选择一种延时锦囊牌，然后你发起判定此牌。")
  omen:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Judge and player:hasSkill(omen.name) and #player:getCardIds("j") == 0
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      local normal = table.filter(Fk:getAllCardNames("t"), function(name) return Fk:cloneCard(name):isCommonTrick() end)
      if #normal == 0 or not room:askToUseVirtualCard(player, { name = normal, skill_name = omen.name,
        cancelable = true, extra_data = { bypass_times = true } }) or not player:isAlive() then return end
      local delayed = table.filter(Fk:getAllCardNames("d"), function(name)
        return Fk:cloneCard(name).sub_type == Card.SubtypeDelayedTrick
      end)
      if #delayed == 0 then return end
      local name = room:askToChoice(player, { choices = delayed, skill_name = omen.name })
      local card = Fk:cloneCard(name)
      room:doCardEffect(CardEffectData:new { card = card, to = player, tos = { player } })
    end,
  })
  local legacy = skill("yiji", "遗计",
    "你阵亡时，你可令一名其他角色获得弃牌堆的三张牌；然后其可回复至多X点体力（X为其获得的锦囊牌数）。")
  legacy:addEffect(fk.Death, {
    can_trigger = function(self, event, target, player)
      return target == player and player:hasSkill(legacy.name, true) and #player.room.discard_pile >= 3
        and #player.room:getOtherPlayers(player) > 0
    end,
    on_cost = function(self, event, target, player)
      local chosen = player.room:askToChoosePlayers(player, { targets = player.room:getOtherPlayers(player),
        min_num = 1, max_num = 1, cancelable = true, skill_name = legacy.name })
      if #chosen == 0 then return false end
      event:setCostData(self, { tos = chosen })
      return true
    end,
    on_use = function(self, event, target, player)
      local room = player.room
      local other = event:getCostData(self).tos[1]
      if not other:isAlive() or #room.discard_pile < 3 then return end
      local available = table.simpleClone(room.discard_pile)
      local cards = {}
      room:fillAG(other, available)
      for _ = 1, 3 do
        local id = room:askToAG(other, { id_list = available, cancelable = false, skill_name = legacy.name })
        cards[#cards + 1] = id
        table.removeOne(available, id)
        room:takeAG(other, id)
      end
      room:closeAG(other)
      room:obtainCard(other, cards, true, fk.ReasonJustMove, player, legacy.name)
      if not other:isAlive() then return end
      local count = #table.filter(cards, function(id) return Fk:getCardById(id, true).type == Card.TypeTrick end)
      local choices = { "0" }
      for i = 1, math.min(count, other.maxHp - other.hp) do choices[#choices + 1] = tostring(i) end
      if #choices == 1 then return end
      local amount = tonumber(room:askToChoice(other, { choices = choices, skill_name = legacy.name }))
      if amount > 0 then room:recover { who = other, num = amount, skillName = legacy.name } end
    end,
  })
  general("guojia", "郭嘉", "胜败定着", "wei", 3, "sage", { omen, legacy })

  local relief = skill("huanshi", "缓释",
    "准备阶段，你可交换当前回合的摸牌阶段与弃牌阶段的顺序；然后你在当前回合的摸牌阶段改为依次使用两张【勠力同心】。")
  local relief_mark = "mandate_huanshi-turn"
  local function phaseIndices(player)
    local turn = player.room.logic:getCurrentEvent():findParent(GameEvent.Turn, true)
    if not turn then return end
    local draw, discard
    for i = turn.data.phase_index + 1, #turn.data.phase_table do
      local phase = turn.data.phase_table[i].phase
      if not draw and phase == Player.Draw then draw = i end
      if not discard and phase == Player.Discard then discard = i end
    end
    return turn, draw, discard
  end
  relief:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      if target ~= player or player.phase ~= Player.Start or not player:hasSkill(relief.name) then return false end
      local _, draw, discard = phaseIndices(player)
      return draw ~= nil and discard ~= nil
    end,
    on_use = function(self, event, target, player)
      local turn, draw, discard = phaseIndices(player)
      if not draw or not discard then return end
      local phases = turn.data.phase_table
      phases[draw], phases[discard] = phases[discard], phases[draw]
      player.room:setPlayerMark(player, relief_mark, 1)
    end,
  })
  relief:addEffect(fk.EventPhaseStart, {
    can_trigger = function(self, event, target, player)
      return target == player and player.phase == Player.Draw and player:getMark(relief_mark) ~= 0
    end,
    on_cost = Util.TrueFunc,
    on_use = function(self, event, target, player)
      local room = player.room
      room:setPlayerMark(player, relief_mark, 0)
      player:endCurrentPhase()
      for _ = 1, 2 do
        if not player:isAlive() then break end
        room:askToUseVirtualCard(player, { name = "mandate_chain", skill_name = relief.name, cancelable = false })
      end
    end,
  })
  local harmony = skill("hehe", "和合",
    "你可跳过出牌阶段，再视为使用一张你改为最后结算角色的【联军盛宴】；若无其他角色的手牌数多于你，你可额外亮出一张牌，再令此牌对你额外结算一次。")
  harmony:addEffect(fk.EventPhaseChanging, {
    can_trigger = function(self, event, target, player, data)
      return target == player and data.phase == Player.Play and not data.skipped and player:hasSkill(harmony.name)
    end,
    on_use = function(self, event, target, player, data)
      local room = player.room
      data.skipped = true
      local others = room:getOtherPlayers(player)
      local extra = not table.find(others, function(other) return other:getHandcardNum() > player:getHandcardNum() end)
        and room:askToSkillInvoke(player, { skill_name = harmony.name })
      room:useVirtualCard("mandate_feast", nil, player, table.simpleClone(room.alive_players), harmony.name, true,
        { mandate_feast_last = player, mandate_feast_extra = extra })
    end,
  })
  general("zhugejin", "诸葛瑾", "温使维盟", "wu", 3, "sage", { relief, harmony })
end
