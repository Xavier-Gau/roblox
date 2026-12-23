--!strict
-- Pure Luau stat definitions, progression formulas, and derived climbing capabilities.
-- Kept free of Roblox globals so it runs cleanly in both Studio and standalone Luau tests.

export type StatId = "Reach" | "Jump" | "Grip" | "Technique" | "Endurance"

export type StatDefinition = {
	id: StatId,
	displayName: string,
	stationName: string,
	secondaryStat: StatId,
	minigameStyle: string,
	unit: string,
	shortDescription: string,
	color: { number },
}

export type StatLevels = {
	Reach: number,
	Jump: number,
	Grip: number,
	Technique: number,
	Endurance: number,
}

local Stats = {}

Stats.MIN_LEVEL = 1
Stats.MAX_LEVEL = 40
Stats.BASE_MOVE_COST = 6.0
Stats.MIN_MOVE_COST = 3.0
Stats.HANG_DRAIN_PER_SEC = 0.6
Stats.PERFECT_COST_MULTIPLIER = 0.5
Stats.XP_BASE = 50
Stats.XP_GROWTH = 1.10

Stats.STAT_ORDER = {
	"Reach",
	"Jump",
	"Grip",
	"Technique",
	"Endurance",
} :: { StatId }

Stats.DEFINITIONS = {
	Reach = {
		id = "Reach",
		displayName = "Reach",
		stationName = "Campus Board",
		secondaryStat = "Grip",
		minigameStyle = "osu! Approach Circles",
		unit = "studs",
		shortDescription = "Max distance to grab the next hold.",
		color = { 74, 178, 255 },
	},
	Jump = {
		id = "Jump",
		displayName = "Jump",
		stationName = "Dyno Pads",
		secondaryStat = "Reach",
		minigameStyle = "Precision Charge & Launch",
		unit = "studs",
		shortDescription = "Max gap distance for a Dyno leap.",
		color = { 255, 168, 52 },
	},
	Grip = {
		id = "Grip",
		displayName = "Grip",
		stationName = "Hangboard",
		secondaryStat = "Technique",
		minigameStyle = "Tension Zone Balance",
		unit = "stamina",
		shortDescription = "Increases total stamina pool.",
		color = { 240, 88, 88 },
	},
	Technique = {
		id = "Technique",
		displayName = "Technique",
		stationName = "Slab Route",
		secondaryStat = "Endurance",
		minigameStyle = "Project Sekai 4-Lane Rhythm",
		unit = "efficiency",
		shortDescription = "Lowers stamina cost per move and widens Perfect timing.",
		color = { 92, 214, 138 },
	},
	Endurance = {
		id = "Endurance",
		displayName = "Endurance",
		stationName = "Traverse Wall",
		secondaryStat = "Jump",
		minigameStyle = "Directional Combo & Pacing",
		unit = "stam/s",
		shortDescription = "Speeds up stamina recovery on rest ledges.",
		color = { 174, 126, 255 },
	},
} :: { [StatId]: StatDefinition }

function Stats.isValidStatId(value: any): boolean
	return type(value) == "string" and Stats.DEFINITIONS[value :: StatId] ~= nil
end

function Stats.createDefaultLevels(): StatLevels
	return {
		Reach = Stats.MIN_LEVEL,
		Jump = Stats.MIN_LEVEL,
		Grip = Stats.MIN_LEVEL,
		Technique = Stats.MIN_LEVEL,
		Endurance = Stats.MIN_LEVEL,
	}
end

function Stats.createDefaultXP(): StatLevels
	return {
		Reach = 0,
		Jump = 0,
		Grip = 0,
		Technique = 0,
		Endurance = 0,
	}
end

function Stats.getClimberRating(baseLevels: { [string]: number }): number
	local total = 0
	for _, statId in ipairs(Stats.STAT_ORDER) do
		local raw = baseLevels[statId] or Stats.MIN_LEVEL
		local clamped = math.clamp(math.floor(raw), Stats.MIN_LEVEL, Stats.MAX_LEVEL)
		total += clamped
	end
	return total
end

function Stats.getReach(level: number): number
	return 6.0 + 0.20 * level
end

function Stats.getJump(level: number): number
	return 7.0 + 0.25 * level
end

function Stats.getStaminaPool(level: number): number
	return 100 + 5 * level
end

function Stats.getMoveCost(level: number): number
	return math.max(Stats.MIN_MOVE_COST, Stats.BASE_MOVE_COST * (1 - 0.012 * level))
end

function Stats.getPerfectWindow(level: number): number
	return 0.15 + 0.005 * level
end

function Stats.getEnduranceRecovery(level: number): number
	return 4 + 0.15 * level
end

-- Rest ledge spacing rule at a mountain's gate stat level.
function Stats.getRestLedgeInterval(gateStatLevel: number): number
	local pool = Stats.getStaminaPool(gateStatLevel)
	local cost = Stats.getMoveCost(gateStatLevel)
	return math.floor(0.8 * pool / cost)
end

-- Per-level XP cost: floor(50 * 1.10^(L-1)).
function Stats.getXPForNextLevel(level: number): number
	if level < Stats.MIN_LEVEL then
		level = Stats.MIN_LEVEL
	end
	return math.floor(Stats.XP_BASE * (Stats.XP_GROWTH ^ (level - 1)))
end

-- Closed-form geometric series cumulative XP rounded to the nearest integer:
-- L10 = 679, L20 = 2558, L30 = 7432, L40 = 20072.
function Stats.getCumulativeXP(targetLevel: number): number
	if targetLevel <= 1 then
		return 0
	end
	local exactTotal = Stats.XP_BASE * (((Stats.XP_GROWTH ^ (targetLevel - 1)) - 1) / (Stats.XP_GROWTH - 1))
	return math.floor(exactTotal + 0.5)
end

-- Discrete sum of per-level floored XP costs (slightly lower than geometric sum due to per-step flooring:
-- L10 = 676, L20 = 2547, L30 = 7416, L40 = 20053).
function Stats.getDiscreteCumulativeXP(targetLevel: number): number
	if targetLevel <= 1 then
		return 0
	end
	local sum = 0
	for lvl = 1, targetLevel - 1 do
		sum += Stats.getXPForNextLevel(lvl)
	end
	return sum
end

function Stats.getCapabilities(effectiveLevels: { [string]: number })
	local reachLvl = effectiveLevels.Reach or Stats.MIN_LEVEL
	local jumpLvl = effectiveLevels.Jump or Stats.MIN_LEVEL
	local gripLvl = effectiveLevels.Grip or Stats.MIN_LEVEL
	local techLvl = effectiveLevels.Technique or Stats.MIN_LEVEL
	local endLvl = effectiveLevels.Endurance or Stats.MIN_LEVEL

	return {
		reach = Stats.getReach(reachLvl),
		jump = Stats.getJump(jumpLvl),
		staminaPool = Stats.getStaminaPool(gripLvl),
		moveCost = Stats.getMoveCost(techLvl),
		perfectWindow = Stats.getPerfectWindow(techLvl),
		enduranceRecovery = Stats.getEnduranceRecovery(endLvl),
	}
end

return Stats
