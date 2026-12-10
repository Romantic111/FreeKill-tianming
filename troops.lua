-- SPDX-License-Identifier: GPL-3.0-or-later
local M = { skills = {}, for_general = {}, order = { "cavalry", "infantry", "crossbowman", "sage", "outsider" } }
local mark = "@mandate_troop"
local names = { cavalry = "铁骑", infantry = "劲卒", crossbowman = "弩师", sage = "智哲", outsider = "异人" }
local beats = { cavalry = "infantry", infantry = "crossbowman", crossbowman = "cavalry" }

function M.get(player)
  return player and player:getMark(mark)
end

function M.beats(from, to)
  local counter, target = beats[M.get(from)], M.get(to)
  return counter ~= nil and (target == counter or target == "sage" or target == "outsider")
end

function M.assign(player, kind)
  local room = player.room
  local old = M.get(player)
  if names[old] then room:handleAddLoseSkills(player, "-mandate_" .. old) end
  room:setPlayerMark(player, mark, kind)
  room:handleAddLoseSkills(player, "mandate_" .. kind)
end

local function skill(kind, tag, description)
  local name = "mandate_" .. kind
  local skel = fk.CreateSkill { name = name, tags = { tag } }
  M.skills[#M.skills + 1] = skel
  Fk:loadTranslationTable { [name] = names[kind], [kind] = names[kind], [":" .. name] = description }
  return skel
end

local cavalry = skill("cavalry", Skill.Compulsory, "使用【杀】指定被你克制的角色为唯一目标时，判定点数大于7则弃置其一张牌。")
cavalry:addEffect(fk.TargetSpecified, {
  can_trigger = function(self, event, target, player, data)
    return target == player and player:hasSkill(cavalry.name) and data.card.trueName == "slash"
      and data:isOnlyTarget(data.to) and M.beats(player, data.to)
  end,
  on_use = function(self, event, target, player, data)
    local room = player.room
    local judge = { who = player, reason = cavalry.name, pattern = ".|8~13" }
    room:judge(judge)
    if judge:matchPattern() and data.to:isAlive() and not data.to:isNude() then
      local id = room:askToChooseCard(player, { target = data.to, flag = "he", skill_name = cavalry.name })
      room:throwCard({ id }, cavalry.name, data.to, player)
    end
  end,
})
local infantry = skill("infantry", Skill.Compulsory, "打出【杀】或【闪】后，同兵种角色依次可交给你一张手牌。")
infantry:addEffect(fk.CardRespondFinished, {
  can_trigger = function(self, event, target, player, data)
    return target == player and player:hasSkill(infantry.name)
      and (data.card.trueName == "slash" or data.card.trueName == "jink")
  end,
  on_use = function(self, event, target, player)
    local room = player.room
    for _, other in ipairs(room:getOtherPlayers(player)) do
      if M.get(other) == "infantry" and not other:isKongcheng() and player:isAlive() then
        local cards = room:askToCards(other, {
          max_num = 1, min_num = 1, include_equip = false, cancelable = true, skill_name = infantry.name,
        })
        if #cards > 0 then room:moveCardTo(cards, Card.PlayerHand, player, fk.ReasonGive, infantry.name, nil, false, other) end
      end
    end
  end,
})
local bow = skill("crossbowman", Skill.Compulsory, "攻击范围增加未将你纳入攻击范围、且被你克制的角色数。")
bow:addEffect("atkrange", {
  correct_func = function(self, player)
    if not player:hasSkill(bow.name) then return 0 end
    local count = 0
    for _, other in ipairs(Fk:currentRoom().alive_players) do
      if other ~= player and M.beats(player, other) and not other:inMyAttackRange(player, nil, nil, { self.name }) then
        count = count + 1
      end
    end
    return count
  end,
})
local sage = skill("sage", Skill.Compulsory, "对其他非智哲角色使用锦囊牌时无视距离。")
sage:addEffect("targetmod", {
  bypass_distances = function(self, player, cardSkill, card, to)
    return player:hasSkill(sage.name) and card and card.type == Card.TypeTrick
      and to and to ~= player and M.get(to) ~= "sage"
  end,
})
local outsider = skill("outsider", Skill.Limited, "出牌阶段限一次，你可将兵种改为另一种兵种。")
outsider:addEffect("active", {
  card_num = 0, target_num = 0, max_game_use_time = 1,
  can_use = function(self, player) return M.get(player) == "outsider" end,
  on_use = function(self, room, effect)
    local choices = { "cavalry", "infantry", "crossbowman", "sage" }
    M.assign(effect.from, room:askToChoice(effect.from, { choices = choices, skill_name = outsider.name }))
  end,
})
Fk:loadTranslationTable { [mark] = "兵种" }
return M
