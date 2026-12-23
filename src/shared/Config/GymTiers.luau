--!strict
-- Pure Luau Gym ticket pricing, Welcome Pass rules, and 45-second minigame XP formulas.

export type GymTier = {
	durationMinutes: number,
	durationSeconds: number,
	multiplier: number,
	label: string,
}

local GymTiers = {}

GymTiers.FREE_WELCOME_SESSIONS = 3
GymTiers.ROUND_DURATION = 45
GymTiers.BASE_ROUND_XP = 45
GymTiers.SECONDARY_XP_RATIO = 0.5
GymTiers.MIN_PERFORMANCE = 0.6
GymTiers.MAX_PERFORMANCE = 1.5
GymTiers.MIN_SERVER_ROUND_SECONDS = 42.0
GymTiers.MAX_SERVER_ROUND_SECONDS = 65.0

-- Dual-attribute pairing for every Gym station (Primary 100% + Secondary 50%)
GymTiers.STATION_SECONDARY_STAT = {
	Reach = "Grip",         -- Campus Board (osu!)
	Jump = "Reach",         -- Dyno Pads (Charge & Launch)
	Grip = "Technique",     -- Hangboard (Tension Balance)
	Technique = "Endurance", -- Slab Route (Project Sekai)
	Endurance = "Jump",     -- Traverse Wall (Combo & Pacing)
} :: { [string]: string }

-- AFK Yard rules (kept alongside training constants for easy balancing)
GymTiers.YARD_XP_PER_MINUTE = 5
GymTiers.YARD_COINS_PER_MINUTE = 2
GymTiers.YARD_DAILY_CAP_MINUTES = 90
GymTiers.YARD_DAILY_CAP_SECONDS = 90 * 60
GymTiers.YARD_CHECKIN_INTERVAL_SECONDS = 4 * 60

GymTiers.TIERS = {
	{
		durationMinutes = 10,
		durationSeconds = 600,
		multiplier = 1.0,
		label = "10 Min Pass",
	},
	{
		durationMinutes = 30,
		durationSeconds = 1800,
		multiplier = 2.5,
		label = "30 Min Pass",
	},
	{
		durationMinutes = 60,
		durationSeconds = 3600,
		multiplier = 4.0,
		label = "60 Min Pass",
	},
} :: { GymTier }

GymTiers.BY_MINUTES = {} :: { [number]: GymTier }
for _, tier in ipairs(GymTiers.TIERS) do
	GymTiers.BY_MINUTES[tier.durationMinutes] = tier
end

function GymTiers.getBasePrice(climberRating: number): number
	local cr = math.max(5, math.floor(climberRating))
	return 100 + 6 * cr
end

function GymTiers.getTicketPrice(durationMinutes: number, climberRating: number): number?
	local tier = GymTiers.BY_MINUTES[durationMinutes]
	if not tier then
		return nil
	end
	local base = GymTiers.getBasePrice(climberRating)
	return math.floor(base * tier.multiplier + 0.5)
end

function GymTiers.hasFreeWelcomePass(welcomePassesUsed: number): boolean
	return math.floor(welcomePassesUsed) < GymTiers.FREE_WELCOME_SESSIONS
end

function GymTiers.getRemainingWelcomePasses(welcomePassesUsed: number): number
	return math.max(0, GymTiers.FREE_WELCOME_SESSIONS - math.floor(welcomePassesUsed))
end

function GymTiers.getEffectivePrice(durationMinutes: number, climberRating: number, welcomePassesUsed: number): (number?, boolean)
	local formulaPrice = GymTiers.getTicketPrice(durationMinutes, climberRating)
	if not formulaPrice then
		return nil, false
	end
	if GymTiers.hasFreeWelcomePass(welcomePassesUsed) then
		return 0, true
	end
	return formulaPrice, false
end

function GymTiers.getSecondaryStat(primaryStat: string): string?
	return GymTiers.STATION_SECONDARY_STAT[primaryStat]
end

-- Maps normalized minigame score [0..1] to performance multiplier [0.6..1.5]:
-- Primary XP   = round(45 * performance)       => 27 to 68 XP per 45s round (100%)
-- Secondary XP = round(45 * 0.5 * performance) => 14 to 34 XP per 45s round (50% bonus)
function GymTiers.difficulty(level: number): number
	return math.clamp((level - 1) / 39, 0, 1)
end

function GymTiers.tier(difficulty: number): string
	return if difficulty < 1/3 then "Easy" elseif difficulty < 2/3 then "Medium" else "Hard"
end

function GymTiers.comboLength(difficulty: number): number
	return 3 + math.floor(difficulty * 3 + 0.5)
end

function GymTiers.stationSettings(difficulty: number)
	return {
		slabTravelSeconds = 1.35 - 0.55 * difficulty,
		slabIntervalScale = 1.18 - 0.44 * difficulty,
		circlePixels = 88 - 36 * difficulty,
		approachTimeScale = 1.12 - 0.40 * difficulty,
		dynoZoneWidth = 0.28 - 0.14 * difficulty,
		dynoTargetSpeed = 1.1 + difficulty,
		chargeSpeed = 0.78 + 0.45 * difficulty,
		gripZoneWidth = 0.32 - 0.16 * difficulty,
		gripTargetSpeed = 0.85 + 0.85 * difficulty,
		comboLength = GymTiers.comboLength(difficulty),
	}
end

function GymTiers.leaveFraction(elapsed: number): number
	return if elapsed < 10 then 0 else math.min(1, elapsed / GymTiers.ROUND_DURATION)
end

function GymTiers.calculateRoundXP(normalizedScore: number, fraction: number?): (number, number, number)
	local clampedScore = math.clamp(normalizedScore, 0, 1)
	local performance = GymTiers.MIN_PERFORMANCE + (GymTiers.MAX_PERFORMANCE - GymTiers.MIN_PERFORMANCE) * clampedScore
	local primaryXP = math.floor(GymTiers.BASE_ROUND_XP * performance * (fraction or 1) + 0.5)
	local secondaryXP = math.floor(GymTiers.BASE_ROUND_XP * GymTiers.SECONDARY_XP_RATIO * performance * (fraction or 1) + 0.5)
	return primaryXP, performance, secondaryXP
end

function GymTiers.calculateDualRoundXP(normalizedScore: number)
	local primaryXP, performance, secondaryXP = GymTiers.calculateRoundXP(normalizedScore)
	return {
		primaryXP = primaryXP,
		secondaryXP = secondaryXP,
		totalXP = primaryXP + secondaryXP,
		performance = performance,
	}
end

return GymTiers
