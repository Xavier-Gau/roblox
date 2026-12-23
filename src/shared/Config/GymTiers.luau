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
GymTiers.MIN_PERFORMANCE = 0.6
GymTiers.MAX_PERFORMANCE = 1.5
GymTiers.MIN_SERVER_ROUND_SECONDS = 42.0
GymTiers.MAX_SERVER_ROUND_SECONDS = 65.0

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

-- Maps normalized minigame score [0..1] to performance multiplier [0.6..1.5]
-- and round XP = round(45 * performance) => 27 to 68 XP per 45s round.
function GymTiers.calculateRoundXP(normalizedScore: number): (number, number)
	local clampedScore = math.clamp(normalizedScore, 0, 1)
	local performance = GymTiers.MIN_PERFORMANCE + (GymTiers.MAX_PERFORMANCE - GymTiers.MIN_PERFORMANCE) * clampedScore
	local xp = math.floor(GymTiers.BASE_ROUND_XP * performance + 0.5)
	return xp, performance
end

return GymTiers
