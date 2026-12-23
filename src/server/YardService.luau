--!strict
-- Free outdoor AFK Yard training: 1 stat at a time, 5 XP/min + 2 coins/min,
-- capped at 90 min/day (resets 00:00 UTC), Rest Set check-in every 4 min (pauses credit instead of kicking).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local GymTiers = require(Config:WaitForChild("GymTiers"))
local Remotes = require(Shared:WaitForChild("Remotes"))

type YardSession = {
	statId: Stats.StatId,
	secondsSinceCheckIn: number,
	pausedForCheckIn: boolean,
	xpBuffer: number,
	coinBuffer: number,
}

local YardService = {}

local DataService: any = nil
local StatService: any = nil
local EconomyService: any = nil
local World: any = nil

local sessions: { [Player]: YardSession } = {}
local tickCounter = 0

local function isInYard(player: Player): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return false
	end
	local offset = hrp.Position - World.yardCenter
	local horizDist = Vector3.new(offset.X, 0, offset.Z).Magnitude
	return horizDist <= World.yardRadius
end

function YardService.getRuntimeState(player: Player)
	local session = sessions[player]
	if not session then
		return {
			yardActiveStat = nil,
			yardPausedForCheckIn = false,
			yardSecondsUntilCheckIn = 0,
		}
	end
	return {
		yardActiveStat = session.statId,
		yardPausedForCheckIn = session.pausedForCheckIn,
		yardSecondsUntilCheckIn = math.max(0, math.floor(GymTiers.YARD_CHECKIN_INTERVAL_SECONDS - session.secondsSinceCheckIn)),
	}
end

function YardService.startTraining(player: Player, statId: any)
	if not Stats.isValidStatId(statId) then
		return
	end
	local typedStat = statId :: Stats.StatId
	local profile = DataService.getProfile(player)
	if not profile then
		return
	end
	DataService.ensureUtcDay(profile)

	if not isInYard(player) then
		DataService.sendToast(player, "AFK Yard", "Walk into the Outdoor Yard to start free training.", "warning")
		return
	end

	if profile.yardSecondsUsedToday >= GymTiers.YARD_DAILY_CAP_SECONDS then
		DataService.sendToast(
			player,
			"Daily Yard Cap Reached",
			"You used all 90 min of free Yard training today. Resets at 00:00 UTC.",
			"warning"
		)
		return
	end

	sessions[player] = {
		statId = typedStat,
		secondsSinceCheckIn = 0,
		pausedForCheckIn = false,
		xpBuffer = 0,
		coinBuffer = 0,
	}

	local def = Stats.DEFINITIONS[typedStat]
	DataService.sendToast(
		player,
		"Yard Training: " .. def.displayName,
		"Earning 5 XP/min + 2 coins/min. Tap Rest Set every 4 min to keep earning!",
		"success"
	)
	DataService.sendState(player)
end

function YardService.checkIn(player: Player)
	local session = sessions[player]
	if not session then
		DataService.sendToast(player, "AFK Yard", "Step onto a Yard pad first to begin training.", "info")
		return
	end
	session.secondsSinceCheckIn = 0
	session.pausedForCheckIn = false
	DataService.sendToast(player, "Rest Set Complete!", "Training credit active for another 4 minutes.", "success")
	DataService.sendState(player)
end

function YardService.stopTraining(player: Player)
	if sessions[player] then
		sessions[player] = nil
		DataService.sendToast(player, "AFK Yard", "Stopped Yard training.", "info")
		DataService.sendState(player)
	end
end

function YardService.init(dataService: any, statService: any, economyService: any, worldRegistry: any)
	DataService = dataService
	StatService = statService
	EconomyService = economyService
	World = worldRegistry

	local yardEvent = Remotes.getEvent("YardAction")
	yardEvent.OnServerEvent:Connect(function(player: Player, action: any, statId: any)
		if action == "StartTraining" then
			YardService.startTraining(player, statId)
		elseif action == "RestSetCheckIn" then
			YardService.checkIn(player)
		elseif action == "StopTraining" then
			YardService.stopTraining(player)
		end
	end)

	World.yardCheckInPrompt.Triggered:Connect(function(player: Player)
		YardService.checkIn(player)
	end)

	for _, statId in ipairs(Stats.STAT_ORDER) do
		local station = World.yardStations[statId]
		station.prompt.Triggered:Connect(function(player: Player)
			YardService.startTraining(player, statId)
		end)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		sessions[player] = nil
	end)

	local xpPerSec = GymTiers.YARD_XP_PER_MINUTE / 60
	local coinsPerSec = GymTiers.YARD_COINS_PER_MINUTE / 60

	task.spawn(function()
		while true do
			task.wait(1.0)
			tickCounter += 1

			for player, session in pairs(sessions) do
				if player.Parent ~= Players then
					sessions[player] = nil
					continue
				end

				local profile = DataService.getProfile(player)
				if not profile then
					continue
				end

				local resetOccurred = DataService.ensureUtcDay(profile)
				local dirtyState = resetOccurred

				-- Leaving the Yard cleanly stops the session
				if not isInYard(player) then
					sessions[player] = nil
					DataService.sendToast(player, "AFK Yard", "Left the Yard—training stopped.", "info")
					DataService.sendState(player)
					continue
				end

				-- Enforce 90 min/day cap
				if profile.yardSecondsUsedToday >= GymTiers.YARD_DAILY_CAP_SECONDS then
					sessions[player] = nil
					DataService.sendToast(
						player,
						"Daily Yard Cap Reached",
						"90 min/day reached! Free Yard resets at 00:00 UTC.",
						"info"
					)
					DataService.sendState(player)
					continue
				end

				-- Rest Set check-in pauses credit instead of kicking
				if session.pausedForCheckIn then
					if tickCounter % 5 == 0 then
						DataService.sendState(player)
					end
					continue
				end

				session.secondsSinceCheckIn += 1
				if session.secondsSinceCheckIn >= GymTiers.YARD_CHECKIN_INTERVAL_SECONDS then
					session.pausedForCheckIn = true
					DataService.sendToast(
						player,
						"Rest Set Check-In Needed",
						"Training credit paused (not kicked). Tap Rest Set to resume!",
						"warning"
					)
					DataService.sendState(player)
					continue
				end

				profile.yardSecondsUsedToday = math.min(GymTiers.YARD_DAILY_CAP_SECONDS, profile.yardSecondsUsedToday + 1)
				session.xpBuffer += xpPerSec
				session.coinBuffer += coinsPerSec
				DataService.markDirty(player)

				if session.xpBuffer >= 1 then
					local grantXP = math.floor(session.xpBuffer)
					session.xpBuffer -= grantXP
					StatService.addXP(player, session.statId, grantXP)
					dirtyState = false
				end

				if session.coinBuffer >= 1 then
					local grantCoins = math.floor(session.coinBuffer)
					session.coinBuffer -= grantCoins
					EconomyService.addCoins(player, grantCoins)
					dirtyState = false
				end

				if dirtyState or (tickCounter % 5 == 0) then
					DataService.sendState(player)
				end
			end
		end
	end)
end

return YardService
