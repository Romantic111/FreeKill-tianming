-- SPDX-License-Identifier: GPL-3.0-or-later
local root = (...):gsub("%.init$", "") .. "."
local cards = Package:new("mandate_cards", Package.CardPack)
local generals = Package:new("mandate_generals", Package.GeneralPack)
local rules = Package:new("mandate", Package.SpecialPack)
local mandate = require(root .. "rules")
local troops = require(root .. "troops")

cards:loadCardSkels(require(root .. "cards")(cards, mandate, troops, require(root .. "equipment")))
rules:loadSkillSkels(mandate.skills)
rules:loadSkillSkels(troops.skills)

local suits = { Card.Spade, Card.Heart, Card.Club, Card.Diamond }
local deck_count = 0
for rank, row in ipairs(require(root .. "deck")) do
  for i, names in ipairs(row) do
    for _, name in ipairs(names) do
      cards:addCardSpec(name, suits[i], rank)
      deck_count = deck_count + 1
    end
  end
end
assert(deck_count == 108, "天命模式牌堆应为 108 张")

local role = assert(Fk.game_modes.aaa_role_mode)
local mode = fk.CreateGameMode {
  name = "mandate_mode",
  main_mode = "role_mode",
  minPlayer = role.minPlayer,
  maxPlayer = role.maxPlayer,
  whitelist = { "mandate", "mandate_cards", "mandate_generals" },
  logic = function()
    local logic = role.logic():subclass("mandate_logic")
    function logic:chooseGenerals()
      local room = self.room
      local settings = room.settings
      local active_settings = settings._mode or {}
      settings._mode = active_settings
      local max = #room.general_pile // #room.players
      local min = room:getSettings("enableDeputy") and 2 or 1
      active_settings.generalNum = math.max(min, math.min(room:getSettings("generalNum"), max))
      logic.super.chooseGenerals(self)
    end
    function logic:attachSkillToPlayers()
      logic.super.attachSkillToPlayers(self)
      for _, player in ipairs(self.room.alive_players) do
        local troop = troops.for_general[player.general]
        if troop then troops.assign(player, troop) end
        if player.role == "renegade" then
          self.room:handleAddLoseSkills(player, "mandate_reveal")
        end
      end
    end
    return logic
  end,
  surrender_func = role.surrenderFunc,
  is_counted = role.countInFunc,
  build_draw_pile = function()
    local result = {}
    for _, card in ipairs(cards.cards) do
      result[#result + 1] = card.id
    end
    assert(#result == 108, "未加载完整天命模式牌堆")
    return result, {}
  end,
}
rules:addGameMode(mode)
for _, package in ipairs({ rules, cards, generals }) do
  package.game_modes_whitelist = { mode.name }
end

local names = {
  [mode.name] = "天命身份（原型）",
  [":" .. mode.name] = "使用专属108张牌堆，加入天命与兵种，提供天命武将与联调用测试武将。",
  mandate = "天命身份", mandate_cards = "天命牌堆", mandate_generals = "天命武将",

}
local suppress = fk.CreateSkill { name = "mandate_kanluan", tags = { Skill.Compulsory } }
local function livingWithRole(room, role_name)
  local count = 0
  for _, player in ipairs(room.alive_players) do
    if player.role == role_name then count = count + 1 end
  end
  return count
end
suppress:addEffect(fk.DrawNCards, {
  can_trigger = function(self, event, target, player)
    return target == player and player:hasSkill(suppress.name) and player.phase == Player.Draw
      and livingWithRole(player.room, "loyalist") > 0
  end,
  on_use = function(self, event, target, player, data)
    data.n = data.n + livingWithRole(player.room, "loyalist")
  end,
})
suppress:addEffect("distance", {
  correct_func = function(self, from, to)
    if from ~= to and from.phase == Player.Play and from:hasSkill(suppress.name) then
      return -livingWithRole(Fk:currentRoom(), "rebel")
    end
    return 0
  end,
})
suppress:addEffect("maxcards", {
  fixed_func = function(self, player)
    if player.phase == Player.Discard and player:hasSkill(suppress.name)
      and livingWithRole(Fk:currentRoom(), "renegade") > 0 then return 1 end
  end,
})
generals:loadSkillSkels { suppress }
local huangfusong = General:new(generals, "mandate_huangfusong", "qun", 5)
huangfusong:addSkill(suppress.name)
troops.for_general[huangfusong.name] = "infantry"
names[huangfusong.name] = "皇甫嵩"
names["#" .. huangfusong.name] = "匡国销氛"
names[suppress.name] = "戡乱"
names[":" .. suppress.name] = "锁定技，摸牌阶段，每有一名忠臣存活，你摸牌数+1；出牌阶段，每有一名反贼存活，你与其他角色的距离-1；弃牌阶段，若内奸存活，你的手牌上限视为1。"

local fury = fk.CreateSkill { name = "mandate_juemeng" }
local fury_mark = "mandate_juemeng-phase"
fury:addEffect("viewas", {
  pattern = "analeptic",
  filter_pattern = { min_num = 1, max_num = 1, pattern = ".|.|black" },
  view_as = function(self, player, subcards)
    if #subcards ~= 1 then return end
    local wine = Fk:cloneCard("analeptic")
    wine.skillName = fury.name
    wine:addSubcard(subcards[1])
    return wine
  end,
  before_use = function(self, player)
    if player.phase == Player.Play then player.room:setPlayerMark(player, fury_mark, 1) end
  end,
})
fury:addEffect("targetmod", {
  bypass_times = function(self, player, card_skill, scope)
    return scope == Player.HistoryPhase and player:getMark(fury_mark) ~= 0
  end,
})

local recover_courage = fk.CreateSkill { name = "mandate_fuyong", tags = { Skill.Limited } }
recover_courage:addEffect(fk.EventPhaseStart, {
  can_trigger = function(self, event, target, player)
    return target == player and player:hasSkill(recover_courage.name) and player.phase == Player.Start
      and player.hp == 1 and player:usedSkillTimes(recover_courage.name, Player.HistoryGame) == 0
  end,
  on_use = function(self, event, target, player)
    player.room:recover { who = player, num = 2, recoverBy = player, skillName = recover_courage.name }
    if player:isAlive() then player:drawCards(3, recover_courage.name) end
  end,
})
generals:loadSkillSkels { fury, recover_courage }
local zhangfei = General:new(generals, "mandate_zhangfei", "shu", 4)
zhangfei:addSkills { fury.name, recover_courage.name }
troops.for_general[zhangfei.name] = "infantry"
names[zhangfei.name] = "张飞"
names["#" .. zhangfei.name] = "怒矛折虏"
names[fury.name] = "绝猛"
names[":" .. fury.name] = "你可将一张黑色牌当一张【酒】使用；若此时为你的出牌阶段，你在当前阶段使用牌时，无视次数的限制。"
names[recover_courage.name] = "复勇"
names[":" .. recover_courage.name] = "限定技，准备阶段，若你的体力值为一，你可回复两点体力，再摸三张牌。"
local kingdoms = { "wei", "shu", "wu", "qun" }
require(root .. "warriors")(generals, troops, names, mandate)
for i = 1, 64 do
  local name = string.format("mandate_test_%02d", i)
  General:new(generals, name, kingdoms[(i - 1) % #kingdoms + 1], 4)
  troops.for_general[name] = troops.order[(i - 1) % #troops.order + 1]
  names[name] = string.format("测试武将 %02d", i)
end
Fk:loadTranslationTable(names)

return { rules, cards, generals }
