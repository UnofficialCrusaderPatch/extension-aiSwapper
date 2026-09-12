-- starting troops get loaded for example here: SHC 0044211c

local util = require("scripts.util")

--[[ IDs and Constants ]]--

local DATA_PATH_CHARACTER = "character.json"

local START_TROOPS_INDEX = {
  EuropArcher   = 0,
  Crossbowman   = 1,
  Spearman      = 2,
  Pikeman       = 3,
  Maceman       = 4,
  Swordsman     = 5,
  Knight        = 6,
  Unknown       = 7,     -- preserved compatibility field; native dispatch skips this slot
  Engineer      = 8,
  Monk          = 9,
  ArabArcher    = 10,
  Slave         = 11,
  Slinger       = 12,
  Assassin      = 13,
  HorseArcher   = 14,
  ArabSwordsman = 15,
  FireThrower   = 16,
  FireBallista  = 17,    -- unmanned, maybe it is not used? Why no catapults?

  --[[
    - spawns two waves max (18), using the "default" start troops at least in normal match
    - nature (europe, arab) of the troops in singleplayer is those of the player lord
    - they do not count separately, having more than 18 spawns a bugged archer
    NOT TESTED: other modes, multiplayer, leave it at that
  ]] --
  --SimpleStart1    = 18 ,
  --SimpleStart2    = 19 ,
}
-- I am kinda wondering, if some of the values are actually not used as int? The lack of catapults...

local GAME_MODE_INDEX = {
  normal     = 0,
  crusader   = 1,
  deathmatch = 2,
}


--[[ Variables ]]--

local vanillaStartTroops = {}
local tunnelerStartTroops = {}
local function getTunnelerCounts()
  for _, modes in pairs(tunnelerStartTroops) do
    for _, count in pairs(modes) do
      if count > 0 then return tunnelerStartTroops, true end
    end
  end
  return tunnelerStartTroops, false
end


--[[ Addresses and Hooks ]]--

local ptrStartTroopsArray = util.getAddress(
  "8d bf ? ? ? ? c7 44 24 1c 14",
  "aiSwapper.troops", "'%s' was unable to find the start of the start troops array.",
  function(foundAddress) return core.readInteger(foundAddress + 2) + 0x140 end -- uses a fixed offset
)

local function getModeAddress(aiIndex, modeIndex)
  return ptrStartTroopsArray + (aiIndex * 60 + modeIndex * 20) * 4
end


-- load vanilla values
for aiIndex = 0, 15 do
  vanillaStartTroops[aiIndex] = {}
  for modeName, modeIndex in pairs(GAME_MODE_INDEX) do
    local startTroopInts = {}
    local startAddr = getModeAddress(aiIndex, modeIndex)
    for startTroopsIndex = 0, 19 do
      startTroopInts[startTroopsIndex] = core.readInteger(startAddr + startTroopsIndex * 4)
    end
    vanillaStartTroops[aiIndex][modeIndex] = startTroopInts
  end
end


--[[ Functions ]]--

local function setStartTroopsForMode(aiIndex, modeIndex, valueTable)
  local valueTable = valueTable or vanillaStartTroops[aiIndex][modeIndex]
  local startAddress = getModeAddress(aiIndex, modeIndex)
  for index, value in pairs(valueTable) do
    core.writeInteger(startAddress + index * 4, value)
  end
end

local function resetStartTroops(indexToReset)
  tunnelerStartTroops[indexToReset] = nil
  setStartTroopsForMode(indexToReset, GAME_MODE_INDEX.normal, nil)
  setStartTroopsForMode(indexToReset, GAME_MODE_INDEX.crusader, nil)
  setStartTroopsForMode(indexToReset, GAME_MODE_INDEX.deathmatch, nil)
end

local function resolveValueTable(source)
  local valueTable = {
    [0] = 0,
    [1] = 0,
    [2] = 0,
    [3] = 0,
    [4] = 0,
    [5] = 0,
    [6] = 0,
    [7] = 0,
    [8] = 0,
    [9] = 0,
    [10] = 0,
    [11] = 0,
    [12] = 0,
    [13] = 0,
    [14] = 0,
    [15] = 0,
    [16] = 0,
    [17] = 0,
    [18] = 0,
    [19] = 0,
  }

  for troopName, troopValue in pairs(source) do
    local troopIndex = START_TROOPS_INDEX[troopName]
    if troopName == "Tunneler" then
      -- Extra counts do not occupy or extend the game's packed 20-slot array.
    elseif troopIndex == nil then
      log(WARNING, string.format("Unable to resolve start troop name: '%s'. Ignored.", troopName))
    else
      valueTable[troopIndex] = troopValue
    end
  end

  return valueTable
end


local function setStartTroops(indexToReplace, pathroot, aiName, loadedCharacterJson, overrides)
  if loadedCharacterJson == nil then
    local loadedJson, err = util.loadDataFromJSON(util.getAiDataPath(pathroot, DATA_PATH_CHARACTER))
    if not loadedJson then
      log(WARNING, string.format("Could not load character file of AI '%s': %s", aiName, err))
      return
    end
    loadedCharacterJson = loadedJson
  end

  if not loadedCharacterJson.startTroops then
    log(WARNING, string.format("Could not load start troops data of AI '%s': No troop data found.", aiName))
    return
  end

  -- Per-character customization belongs to the selected startTroops component.
  -- Copy modes so the other character consumers keep their original data.
  local modes = {}
  for name, source in pairs(loadedCharacterJson.startTroops) do
    if GAME_MODE_INDEX[name] ~= nil then
      modes[name] = {}
      for unit, count in pairs(source) do modes[name][unit] = count end
    else
      modes[name] = source -- preserve the existing warning/ignore behavior
    end
  end
  for name, count in pairs(overrides or {}) do
    if GAME_MODE_INDEX[name] == nil then error("aiSwapper.startTroops: unknown count override mode.") end
    modes[name] = modes[name] or {}
    modes[name].Tunneler = count
  end

  -- Validate the whole character before changing any original or extra counts.
  local positive = false
  for modeName, modeTable in pairs(modes) do
    if GAME_MODE_INDEX[modeName] ~= nil then
      local count = modeTable.Tunneler
      if count == nil then count = 0 end
      if type(count) ~= "number" or count ~= math.floor(count) or count < 0 or count > 2499 then
        error("aiSwapper.startTroops: Tunneler must be an integer from 0 to 2499.")
      end
      positive = positive or count > 0
    end
  end
  if positive then require("scripts.troop-startup").install(getTunnelerCounts) end

  for modeName, modeTable in pairs(modes) do
    local modeIndex = GAME_MODE_INDEX[modeName]
    if modeIndex == nil then
      log(WARNING, string.format("Unable to resolve start troop game mode: '%s'. Ignored.", modeName))
    else
      if loadedCharacterJson.startTroops[modeName] ~= nil then
        setStartTroopsForMode(indexToReplace, modeIndex, resolveValueTable(modeTable))
      end
      tunnelerStartTroops[indexToReplace] = tunnelerStartTroops[indexToReplace] or {}
      tunnelerStartTroops[indexToReplace][modeIndex] = modeTable.Tunneler or 0
    end
  end

  return loadedCharacterJson
end


return {
  resetStartTroops = resetStartTroops,
  setStartTroops   = setStartTroops,
}
