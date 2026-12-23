--!strict
-- Manages coins and server-authoritative Gear Shop purchases (5 slots, 4 tiers).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Gear = require(Config:WaitForChild("Gear"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local EconomyService = {}

local DataService: any = nil

function EconomyService.init(dataService: any)
	DataService = dataService

	local buyGearEvent = Remotes.getEvent("BuyGear")
	buyGearEvent.OnServerEvent:Connect(function(player: Player, slotId: any)
		EconomyService.handleBuyGear(player, slotId)
	end)
end

function EconomyService.addCoins(player: Player, amount: number, suppressSync: boolean?): boolean
	if type(amount) ~= "number" or amount <= 0 or amount ~= amount then
		return false
	end
	local profile = DataService.getProfile(player)
	if not profile then
		return false
	end

	profile.coins = math.max(0, profile.coins + math.floor(amount))
	DataService.markDirty(player)
	if not suppressSync then
		DataService.sendState(player)
	end
	return true
end

function EconomyService.trySpendCoins(player: Player, cost: number): boolean
	if type(cost) ~= "number" or cost < 0 or cost ~= cost then
		return false
	end
	local profile = DataService.getProfile(player)
	if not profile then
		return false
	end

	local intCost = math.floor(cost)
	if profile.coins < intCost then
		return false
	end
	profile.coins -= intCost
	DataService.markDirty(player)
	DataService.sendState(player)
	return true
end

function EconomyService.handleBuyGear(player: Player, slotId: any)
	if not Gear.isValidSlotId(slotId) then
		DataService.sendToast(player, "Gear Shop", "Invalid gear slot requested.", "error")
		return
	end

	local profile = DataService.getProfile(player)
	if not profile then
		return
	end

	local typedSlot = slotId :: Gear.GearSlotId
	local slotDef = Gear.SLOTS_BY_ID[typedSlot]
	local currentTier = profile.ownedGear[typedSlot] or 0
	local nextInfo = Gear.getNextTierInfo(currentTier)
	if not nextInfo then
		DataService.sendToast(player, "Gear Shop", slotDef.name .. " is already Max Tier (Master).", "info")
		return
	end

	if profile.coins < nextInfo.cost then
		DataService.sendToast(
			player,
			"Not Enough Coins",
			string.format("Need %d coins for %s %s (+%d %s).", nextInfo.cost, nextInfo.tierName, slotDef.name, nextInfo.bonusLevels, slotDef.stat),
			"warning"
		)
		return
	end

	profile.coins -= nextInfo.cost
	profile.ownedGear[typedSlot] = nextInfo.tier
	DataService.markDirty(player)

	DataService.sendToast(
		player,
		"Gear Upgraded!",
		string.format("Equipped %s %s (+%d %s levels).", nextInfo.tierName, slotDef.name, nextInfo.bonusLevels, slotDef.stat),
		"success"
	)
	DataService.sendState(player)
end

return EconomyService
