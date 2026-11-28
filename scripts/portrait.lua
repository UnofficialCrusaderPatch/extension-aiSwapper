local util = require("scripts.util")

local gmModule = modules.gmResourceModifier


--[[ IDs and Constants ]]--

local DATA_PATH_NORMAL_PORTRAIT = "portrait.png"
local DATA_PATH_SMALL_PORTRAIT = "portrait_small.png"

local GM_DATA = {
  GM_INDEX               = 46,
  FIRST_ICON_INDEX       = 522,
  FIRST_SMALL_ICON_INDEX = 700,
}

--[[ Module variables ]]--

local slotIds = {}      -- image index -> resource id aiSwapper shows in that slot
local overlaySlots = {} -- image index -> true while that slot shows a portrait overlay
local unfreedIds = {}   -- resource id -> true, for resources whose free failed


--[[ Functions ]]--

-- Frees resourceId and retries every resource whose free failed before.
local function freeResource(resourceId)
  unfreedIds[resourceId] = true
  for id in pairs(unfreedIds) do
    if gmModule:FreeGm1Resource(id) then
      unfreedIds[id] = nil
    end
  end
end

-- Restores the game's picture in a slot aiSwapper set.
local function releaseSlot(imageIndex)
  local resourceId = slotIds[imageIndex]
  if resourceId ~= nil and gmModule:SetGm(GM_DATA.GM_INDEX, imageIndex, -1, -1) then
    slotIds[imageIndex] = nil
    overlaySlots[imageIndex] = nil
    freeResource(resourceId)
  end
end

-- Shows newId in the slot. Without newId, or if it can not be set, the slot is released.
-- Returns whether the slot shows newId.
local function replaceSlot(imageIndex, newId, isOverlay)
  if newId > -1 then
    if gmModule:SetGm(GM_DATA.GM_INDEX, imageIndex, newId, 0) then
      local oldId = slotIds[imageIndex]
      slotIds[imageIndex] = newId
      overlaySlots[imageIndex] = isOverlay or nil
      if oldId ~= nil then
        freeResource(oldId)
      end
      return true
    end
    freeResource(newId)
  end
  releaseSlot(imageIndex)
  return false
end

local function resetPortrait(index)
  releaseSlot(GM_DATA.FIRST_ICON_INDEX + index)
  releaseSlot(GM_DATA.FIRST_SMALL_ICON_INDEX + index)
end

-- Restores the game's picture in the lord's slots that show a portrait overlay.
local function releaseOverlay(index)
  for _, imageIndex in ipairs({ GM_DATA.FIRST_ICON_INDEX + index, GM_DATA.FIRST_SMALL_ICON_INDEX + index }) do
    if overlaySlots[imageIndex] then
      releaseSlot(imageIndex)
    end
  end
end

local function loadImage(path)
  return util.doesFileExist(path) and gmModule:LoadResourceFromImage(path) or -1
end

-- Returns integer x, y and a scale above 0 and at most 16, or nil.
local function toPlacement(placement)
  if type(placement) ~= "table" then
    return nil
  end
  local x = math.tointeger(placement.x or 0)
  local y = math.tointeger(placement.y or 0)
  local scale = placement.scale or 1
  if x == nil or y == nil or type(scale) ~= "number" or not (scale > 0 and scale <= 16) then
    return nil
  end
  return { x = x, y = y, scale = scale }
end

-- Returns the resource ids of both overlay portraits; -1 for one not created.
local function loadOverlay(normalIndex, smallIndex, pathroot, aiName, overlay)
  local large = toPlacement(overlay.large)
  local small = toPlacement(overlay.small)
  local smallImage = overlay.image
  if type(overlay.small) == "table" and overlay.small.image ~= nil then
    smallImage = overlay.small.image
  end
  local largePath = util.getAiDataPath(pathroot, overlay.image)
  local smallPath = type(smallImage) == "string" and util.getAiDataPath(pathroot, smallImage)
  if large == nil or small == nil or not smallPath
      or not util.doesFileExist(largePath) or not util.doesFileExist(smallPath) then
    log(WARNING, aiName .. " has an invalid portrait_overlay.")
    return -1, -1
  end
  return gmModule:CreateOverlayResource(GM_DATA.GM_INDEX, normalIndex, largePath, large.x, large.y, large.scale),
    gmModule:CreateOverlayResource(GM_DATA.GM_INDEX, smallIndex, smallPath, small.x, small.y, small.scale)
end

-- overlay: optional meta.json "portrait_overlay" =
--   {image, large = {x, y, scale}, small = {image (optional, replaces image), x, y, scale}}
local function loadAndSetPortrait(indexToReplace, pathroot, aiName, overlay)
  local normalIndex = GM_DATA.FIRST_ICON_INDEX + indexToReplace
  local smallIndex = GM_DATA.FIRST_SMALL_ICON_INDEX + indexToReplace

  local isOverlay = type(overlay) == "table" and type(overlay.image) == "string"
  local normalId, smallId
  if isOverlay then
    normalId, smallId = loadOverlay(normalIndex, smallIndex, pathroot, aiName, overlay)
  else
    normalId = loadImage(util.getAiDataPath(pathroot, DATA_PATH_NORMAL_PORTRAIT))
    smallId = loadImage(util.getAiDataPath(pathroot, DATA_PATH_SMALL_PORTRAIT))
  end

  local normalSet = replaceSlot(normalIndex, normalId, isOverlay)
  local smallSet = replaceSlot(smallIndex, smallId, isOverlay)
  if not normalSet then
    log(WARNING, aiName .. " has no portrait.")
  end
  if not smallSet then
    log(WARNING, aiName .. " has no small portrait.")
  end
  if not normalSet and not smallSet then
    util.reportComponentFailure(pathroot, aiName, "portraits")
  end
end


return {
  resetPortrait      = resetPortrait,
  releaseOverlay     = releaseOverlay,
  loadAndSetPortrait = loadAndSetPortrait,
}
