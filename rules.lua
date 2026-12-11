-- SPDX-License-Identifier: GPL-3.0-or-later
local M = { skills = {} }
local banner = "mandate_current"
local rewarded = "mandate_rewarded-round"
local state = "mandate_progress-turn"
local choices = { "mandate_judge", "mandate_damage", "mandate_discard" }
local name = "mandate_rule"

local function enabled(player)
  local room = player and (player.room or Fk:currentRoom())
  return room and room:getSettings("gameMode") == "mandate_mode"
end

function M.declare(player)
  local room = player.room
  local old = room:getBanner(banner)
  local choice = room:askToChoice(player, { choices = choices, skill_name = name })
  room:setBanner(banner, { player.id, choice })
  return old and room:getPlayerById(old[1])
end

local function grant(player)
  if not player:isAlive() then return end
  local room = player.room
  room:setPlayerMark(player, rewarded, 1)
  local options = player:isWounded() and { "mandate_heal", "mandate_draw" } or { "mandate_draw" }
  local choice = room:askToChoice(player, { choices = options, skill_name = name })
  if choice == "mandate_heal" then
    room:recover { who = player, num = 1, recoverBy = player, skillName = name }
  else
    player:drawCards(2, name)
  end
end

function M.reward(player)
  if not player or not player:isAlive() then return end
  local room = player.room
  grant(player)
  local current = room:getBanner(banner)
  local declarer = current and room:getPlayerById(current[1])
  if declarer and declarer ~= player and declarer:isAlive() and declarer:getMark(rewarded) == 0 then
    grant(declarer)
  end
end

function M.is_revealed(card)
  return card:getMark("mandate_revealed") ~= 0
end

function M.reveal(player, id)
  local room = player.room
  room:setCardMark(Fk:getCardById(id, true), "mandate_revealed", player.id)
  room:showCards({ id }, player)
end

local function update(player, field, value)
  local progress = table.simpleClone(player:getTableMark(state))
  progress[field] = value
  player.room:setPlayerMark(player, state, progress)
end

local rule = fk.CreateSkill { name = name, tags = { Skill.Compulsory } }
M.skills[#M.skills + 1] = rule
rule:addEffect(fk.RoundStart, {
  global = true,
  can_trigger = function(self, event, target, player)
    return enabled(player) and player.role == "lord" and player:isAlive() and not player.room:getBanner(banner)
  end,
  on_use = function(self, event, target, player) M.declare(player) end,
})
rule:addEffect(fk.FinishJudge, {
  global = true,
  can_refresh = function(self, event, target, player)
    if not enabled(player) or target ~= player or player.phase ~= Player.Judge then return false end
    local parent = player.room.logic:getCurrentEvent():findParent(GameEvent.CardEffect)
    return parent and parent.data.card and parent.data.card.sub_type == Card.SubtypeDelayedTrick
  end,
  on_refresh = function(self, event, target, player) update(player, "judged", true) end,
})
rule:addEffect(fk.CardUseFinished, {
  global = true,
  can_refresh = function(self, event, target, player, use)
    return enabled(player) and target == player and player.phase == Player.Play and next(use.damageDealt or {}) ~= nil
  end,
  on_refresh = function(self, event, target, player)
    update(player, "damage", (player:getTableMark(state).damage or 0) + 1)
  end,
})
rule:addEffect(fk.AfterCardsMove, {
  global = true,
  can_refresh = function(self, event, target, player) return enabled(player) end,
  on_refresh = function(self, event, target, player, moves)
    local room = player.room
    local types
    for _, move in ipairs(moves) do
      for _, info in ipairs(move.moveInfo) do
        local card = Fk:getCardById(info.cardId, true)
        if card:getMark("mandate_revealed") == player.id and info.fromArea == Card.PlayerHand
          and move.from == player and (move.to ~= player or move.toArea ~= Card.PlayerHand) then
          room:setCardMark(card, "mandate_revealed", 0)
        end
        if player.phase == Player.Discard and move.from == player and move.moveReason == fk.ReasonDiscard and move.proposer == player then
          types = types or table.simpleClone(player:getTableMark(state).discard or {})
          table.insertIfNeed(types, card.type)
        end
      end
    end
    if types then update(player, "discard", types) end
  end,
})
function M.completedMandates(player)
  local progress = player:getTableMark(state)
  local completed = {}
  if progress.judged then completed[choices[1]] = true end
  if (progress.damage or 0) >= 2 then completed[choices[2]] = true end
  if #(progress.discard or {}) >= 3 then completed[choices[3]] = true end
  return completed
end

function M.currentMandate(room)
  local current = room:getBanner(banner)
  return current and current[2]
end

rule:addEffect(fk.TurnEnd, {
  global = true,
  can_trigger = function(self, event, target, player)
    if not enabled(player) or target ~= player or not player:isAlive() then return false end
    return M.completedMandates(player)[M.currentMandate(player.room)] == true
  end,
  on_use = function(self, event, target, player) M.reward(player) end,
})
rule:addEffect(fk.Death, {
  global = true,
  can_refresh = function(self, event, target, player)
    if not enabled(player) or player ~= target then return false end
    local data = player.room:getBanner(banner)
    return data and data[1] == player.id
  end,
  on_refresh = function(self, event, target, player) player.room:setBanner(banner, 0) end,
})
rule:addEffect("maxcards", {
  global = true,
  correct_func = function(self, player)
    if not enabled(player) then return 0 end
    local total = 0
    for _, id in ipairs(player:getCardIds("h")) do
      if M.is_revealed(Fk:getCardById(id, true)) then total = total + 1 end
    end
    return total
  end,
})

local reveal = fk.CreateSkill { name = "mandate_reveal" }
M.skills[#M.skills + 1] = reveal
reveal:addEffect("active", {
  card_num = 0,
  target_num = 0,
  can_use = function(self, player) return player.role == "renegade" and not player.role_shown end,
  on_use = function(self, room, effect)
    local player = effect.from
    room:broadcastProperty(player, "role")
    room:setPlayerProperty(player, "role_shown", true)
    M.reward(room.current)
  end,
})
Fk:loadTranslationTable {
  mandate_rule = "天命", mandate_reveal = "亮出内奸身份",
  [":mandate_reveal"] = "出牌阶段，你可亮出身份牌，令当前回合角色执行一次天命奖励。",
  mandate_judge = "判定阶段完成一次延时锦囊的判定",
  mandate_damage = "出牌阶段使用两张分别造成伤害的牌",
  mandate_discard = "弃牌阶段弃置三个不同类别的牌",
  mandate_heal = "回复1点体力", mandate_draw = "摸两张牌",
  mandate_revealed = "明置",
}
return M
