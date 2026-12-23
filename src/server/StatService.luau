--!strict
-- Manages stat levels, gear bonuses, Climber Rating, capabilities, and XP level-ups.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local Gear = require(Config:WaitForChild("Gear"))

local StatService = {}

local DataService: any = nil

function StatService.init(dataService: any)
	DataService = dataService
end

function StatService.getEffectiveLevels(player: Player): { [string]: number }?
	local profile = DataService.getProfile(player)
	if not profile then
		return nil
	end
	local effective: { [string]: number } = {}
	for _, statId in ipairs(Stats.STAT_ORDER) do
		effective[statId] = profile.stats[statId] + Gear.getStatBonus(profile.ownedGear, statId)
	end
	return effective
end

function StatService.getClimberRating(player: Player): number
	local profile = DataService.getProfile(player)
	if not profile then
		return 5
	end
	return Stats.getClimberRating(profile.stats)
end

function StatService.getCapabilities(player: Player)
	local effective = StatService.getEffectiveLevels(player)
	if not effective then
		return Stats.getCapabilities(Stats.createDefaultLevels())
	end
	return Stats.getCapabilities(effective)
end

function StatService.addXP(player: Player, statId: Stats.StatId, amount: number, silent: boolean?): number
	if not Stats.isValidStatId(statId) or amount <= 0 then
		return 0
	end
	local profile = DataService.getProfile(player)
	if not profile then
		return 0
	end

	local gainedLevels = 0
	local currentLevel = profile.stats[statId]
	if currentLevel >= Stats.MAX_LEVEL then
		return 0
	end

	profile.xp[statId] += math.floor(amount)

	while profile.stats[statId] < Stats.MAX_LEVEL do
		local needed = Stats.getXPForNextLevel(profile.stats[statId])
		if profile.xp[statId] >= needed then
			profile.xp[statId] -= needed
			profile.stats[statId] += 1
			gainedLevels += 1
		else
			break
		end
	end

	if profile.stats[statId] >= Stats.MAX_LEVEL then
		profile.xp[statId] = 0
	end

	DataService.markDirty(player)

	if gainedLevels > 0 and not silent then
		local def = Stats.DEFINITIONS[statId]
		local newCR = Stats.getClimberRating(profile.stats)
		DataService.sendToast(
			player,
			def.displayName .. " Level Up!",
			string.format("%s reached Lv %d (CR %d)", def.displayName, profile.stats[statId], newCR),
			"success"
		)
	end

	DataService.sendState(player)
	return gainedLevels
end

return StatService
