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
  [":" .. mode.name] = "使用专属108张牌堆，加入天命与兵种。当前使用测试武将。",
  mandate = "天命身份", mandate_cards = "天命牌堆", mandate_generals = "天命测试武将",

}
local kingdoms = { "wei", "shu", "wu", "qun" }
for i = 1, 64 do
  local name = string.format("mandate_test_%02d", i)
  General:new(generals, name, kingdoms[(i - 1) % #kingdoms + 1], 4)
  troops.for_general[name] = troops.order[(i - 1) % #troops.order + 1]
  names[name] = string.format("测试武将 %02d", i)
end
Fk:loadTranslationTable(names)

return { rules, cards, generals }
