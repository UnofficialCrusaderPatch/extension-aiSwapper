-- AI Swapper owns the extra start counts; the game owns acquisition and groups.
local util = require("scripts.util")
local installed = false

local function address(aob, name)
  return util.getAddress(aob, "aiSwapper.startTroops." .. name,
    "'%s': native starting-troop capability is unavailable.", nil, true)
end

local function callTarget(tail, name)
  local site = address("E8 ? ? ? ? " .. tail, name)
  -- Relative capture starts at offset zero, supported by UCP 3.0.7's extractor.
  local extracted, target = utils.AOBExtract("@(E8 ? ? ? ?) " .. tail)
  assert(extracted == site)
  return site, target
end

local function expectBytes(site, expected)
  local actual = core.readBytes(site, #expected)
  for i, value in ipairs(expected) do
    if actual[i] ~= value then
      error("aiSwapper.startTroops: native function context changed or is occupied.")
    end
  end
end

local function install(getCounts)
  if installed then return end

  -- The restart caller identifies the same initializer without overlapping
  -- Recorder's post-launch observer in the new-skirmish menu caller.
  local _, initialize = callTarget(
    "83 C4 04 53 6A 0E B9 ? ? ? ? E8 ? ? ? ? 5F 5E B9 ? ? ? ? 5B E9 ? ? ? ?", "initialize")
  expectBytes(initialize, {0x55, 0x8B, 0xEC, 0x83, 0xE4, 0xF8})

  local spawnSite, spawnAddress = callTarget(
    "85 C0 74 4E 8B 54 24 2C 8B C8 69 C9 90 04 00 00", "spawnUnit")
  expectBytes(spawnSite - 12, {0x57, 0x6A, 0x08, 0x53, 0x55, 0x56, 0x56, 0xB9})
  local units = core.readInteger(spawnSite - 4)
  expectBytes(spawnAddress, {0x53, 0x8B, 0xD9, 0xB9, 1, 0, 0, 0,
    0x57, 0x8B, 0xF9, 0x8D, 0x83, 0x30, 0x0B, 0, 0,
    0x66, 0x83, 0x38, 0, 0x74, 0x1B, 0x81, 0xFF})
  local lastUnit = core.readInteger(spawnAddress + 25)
  if lastUnit ~= 2499 and lastUnit ~= 9999 then
    error("aiSwapper.startTroops: unsupported native unit capacity.")
  end
  local spawnUnit = core.exposeCode(spawnAddress, 7, 1)

  -- The same bulk-spawn caller supplies the AI owner after its native role
  -- selection. Reuse its owner, not its attack/reserve role selection.
  expectBytes(spawnSite + 0x46, {0x6A, 0x14, 0xEB, 0x02, 0x6A, 0x11, 0x50, 0xB9})
  expectBytes(spawnSite + 0x52, {0xE8})
  expectBytes(spawnSite + 0x57, {0x83, 0x6C, 0x24, 0x18, 0x01, 0x75, 0x96})
  local ai = core.readInteger(spawnSite + 0x4E)

  -- Resolve the existing initial-defense call after the AIV behaviour gate.
  -- Its mapper/group hooks remain in charge, including the native keep group
  -- for types without an AIV row. Do not preassign the tunneling attack role.
  local defenseSite, defenseAddress = callTarget(
    "83 C7 01 81 C6 90 04 00 00 3B 3D ? ? ? ? 0F 8C ? ? ? ? " ..
    "5E 5F 5D 5B C2 04 00", "assignStartingDefense")
  expectBytes(defenseSite - 3, {0x57, 0x8B, 0xCB})
  expectBytes(defenseAddress, {0x53, 0x55, 0x8B, 0x6C, 0x24, 0x0C,
    0x8B, 0xDD, 0x69, 0xDB, 0x90, 0x04, 0, 0, 0x56, 0x0F, 0xBF, 0xB3})
  -- The callee's unit-owner operand must refer to the acquired unit pool.
  if core.readInteger(defenseAddress + 18) ~= units + 0x6AA then
    error("aiSwapper.startTroops: native defense unit context changed.")
  end
  local assignStartingDefense = core.exposeCode(defenseAddress, 2, 1)

  local setup = address("89 44 24 10 BE ? ? ? ? C7 44 24 14 ? ? ? ? " ..
    "8B 44 24 10 83 3C 85 ? ? ? ? FF BB 64 00 00 00", "players")
  local characterPlayer1 = core.readInteger(setup + 13)
  local humanSlots = core.readInteger(setup + 24)
  local scale = address("8B 54 24 14 8B 02 8B 0D ? ? ? ? 8B 1C 8D ? ? ? ? " ..
    "83 E8 01 EB 02 33 C0 8B 15 ? ? ? ? 8D 0C 42 03 C8 8D 3C 89 C1 E7 04 " ..
    "8D BF ? ? ? ? C7 44 24 1C 14 00 00 00", "modeAndAdvantage")
  local advantageIndex = core.readInteger(scale + 8)
  local aiScaleTable = core.readInteger(scale + 15)
  local gameMode = core.readInteger(scale + 28)
  local coordinates = address("89 4C 24 18 C7 44 24 14 14 00 00 00 BD ? ? ? ? " ..
    "8D 64 24 00 83 3C 8D ? ? ? ? FF 75 0E 83 3C 8D ? ? ? ? 00", "coordinates")
  local xyPlayer1 = core.readInteger(coordinates + 13)
  local aiSlots = core.readInteger(coordinates + 34)

  local original
  original = core.hookCode(function(argument)
    local result = original(argument)
    local counts, anyPositive = getCounts()
    if not anyPositive then return result end
    local mode = core.readInteger(gameMode) - 1
    local advantage = core.readInteger(advantageIndex)
    if mode < 0 or mode > 2 or advantage < 0 or advantage > 5 then
      error("aiSwapper.startTroops: unsupported native match settings.")
    end
    local percentage = core.readInteger(aiScaleTable + advantage * 4)
    for player = 1, 8 do
      if core.readInteger(humanSlots + player * 4) == -1 and
          core.readInteger(aiSlots + player * 4) ~= 0 then
        local offset = (player - 1) * 0x39F4
        local character = core.readInteger(characterPlayer1 + offset) - 2
        local count = counts[character] and counts[character][mode] or 0
        count = math.floor(count * percentage / 100)
        if count > 0 then
          local x = core.readInteger(xyPlayer1 + offset)
          local y = core.readInteger(xyPlayer1 + offset + 4)
          -- Match the native start service's admission guard and coordinate units.
          if x > 0 or y > 0 then
            for _ = 1, math.min(count, lastUnit) do
              local unit = spawnUnit(units, player, player, x * 8, y * 8, 8, 5)
              if unit == 0 then break end -- native pool full: no retry/census
              assignStartingDefense(ai, unit)
            end
          end
        end
      end
    end
    return result
  end, initialize, 1, 0, 6)
  installed = true
end

return {install = install}
