--!strict
-- Pure Luau gear catalog: 5 slots mapping 1:1 to stats, 4 generic tiers each.

local Stats = if script then require(script.Parent.Stats) else require("./Stats")

export type GearSlotId = "ChalkBag" | "ClimbingShoes" | "Harness" | "DynoBoots" | "ReachGloves"

export type GearSlotDefinition = {
	id: GearSlotId,
	name: string,
	stat: Stats.StatId,
	description: string,
}

export type GearTierInfo = {
	tier: number,
	tierName: string,
	bonusLevels: number,
	cost: number,
}

export type OwnedGear = {
	ChalkBag: number,
	ClimbingShoes: number,
	Harness: number,
	DynoBoots: number,
	ReachGloves: number,
}

local Gear = {}

Gear.MAX_TIER = 4

Gear.SLOTS = {
	{
		id = "ChalkBag",
		name = "Chalk Bag",
		stat = "Grip",
		description = "Boosts effective Grip level for a bigger stamina pool.",
	},
	{
		id = "ClimbingShoes",
		name = "Climbing Shoes",
		stat = "Technique",
		description = "Boosts effective Technique level for lower move cost and wider Perfect timing.",
	},
	{
		id = "Harness",
		name = "Harness",
		stat = "Endurance",
		description = "Boosts effective Endurance level for faster rest ledge recovery.",
	},
	{
		id = "DynoBoots",
		name = "Dyno Boots",
		stat = "Jump",
		description = "Boosts effective Jump level for longer Dyno leaps.",
	},
	{
		id = "ReachGloves",
		name = "Reach Gloves",
		stat = "Reach",
		description = "Boosts effective Reach level to grab farther holds.",
	},
} :: { GearSlotDefinition }

Gear.SLOTS_BY_ID = {} :: { [GearSlotId]: GearSlotDefinition }
Gear.SLOT_BY_STAT = {} :: { [Stats.StatId]: GearSlotDefinition }
for _, slot in ipairs(Gear.SLOTS) do
	Gear.SLOTS_BY_ID[slot.id] = slot
	Gear.SLOT_BY_STAT[slot.stat] = slot
end

Gear.TIERS = {
	{ tier = 1, tierName = "Standard", bonusLevels = 2, cost = 1500 },
	{ tier = 2, tierName = "Reinforced", bonusLevels = 4, cost = 6000 },
	{ tier = 3, tierName = "Pro", bonusLevels = 6, cost = 20000 },
	{ tier = 4, tierName = "Master", bonusLevels = 8, cost = 60000 },
} :: { GearTierInfo }

function Gear.createDefaultOwned(): OwnedGear
	return {
		ChalkBag = 0,
		ClimbingShoes = 0,
		Harness = 0,
		DynoBoots = 0,
		ReachGloves = 0,
	}
end

function Gear.isValidSlotId(value: any): boolean
	return type(value) == "string" and Gear.SLOTS_BY_ID[value :: GearSlotId] ~= nil
end

function Gear.getTierInfo(tier: number): GearTierInfo?
	if tier < 1 or tier > Gear.MAX_TIER then
		return nil
	end
	return Gear.TIERS[tier]
end

function Gear.getNextTierInfo(currentTier: number): GearTierInfo?
	local nextTier = math.floor(currentTier) + 1
	if nextTier < 1 or nextTier > Gear.MAX_TIER then
		return nil
	end
	return Gear.TIERS[nextTier]
end

function Gear.getItemDisplayName(slotId: GearSlotId, tier: number): string
	local slot = Gear.SLOTS_BY_ID[slotId]
	if not slot then
		return tostring(slotId)
	end
	local tierInfo = Gear.getTierInfo(tier)
	if not tierInfo then
		return slot.name .. " (None)"
	end
	return tierInfo.tierName .. " " .. slot.name
end

function Gear.getStatBonus(ownedGear: { [string]: number }?, statId: Stats.StatId): number
	if not ownedGear then
		return 0
	end
	local slot = Gear.SLOT_BY_STAT[statId]
	if not slot then
		return 0
	end
	local ownedTier = math.clamp(math.floor(ownedGear[slot.id] or 0), 0, Gear.MAX_TIER)
	local info = Gear.getTierInfo(ownedTier)
	if not info then
		return 0
	end
	return info.bonusLevels
end

return Gear
