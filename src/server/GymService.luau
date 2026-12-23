--!strict
-- Manages timed Gym tickets (paused outside the gym, first 3 Welcome Passes free)
-- and server-validated 45-second training rounds for all 5 stations.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local GymTiers = require(Config:WaitForChild("GymTiers"))
local Remotes = require(Shared:WaitForChild("Remotes"))

type ActiveRound = {
	roundId: string,
	statId: Stats.StatId,
	startedAt: number,
}

local MAX_STATION_DISTANCE = 28
local STATION_TARGET_SCORES = {
	Reach = 34,     -- Campus Board (osu! Approach Circles)
	Jump = 13,      -- Dyno Pads (Precision Charge & Launch)
	Grip = 36,      -- Hangboard (Tension Zone Balance)
	Technique = 48, -- Slab Route (Project Sekai 4-Lane Rhythm)
	Endurance = 32, -- Traverse Wall (Strict Directional Combo & Pacing)
}

local GymService = {}

local DataService: any = nil
local StatService: any = nil
local EconomyService: any = nil
local World: any = nil
local ClimbService: any = nil

local activeRounds: { [Player]: ActiveRound } = {}
local insideGymCache: { [Player]: boolean } = {}
local nextRoundSeq = 0
local gymRoundEvent: RemoteEvent
local uiModalEvent: RemoteEvent

local function isPointInLocalBox(point: Vector3, boxCF: CFrame, boxSize: Vector3): boolean
	local rel = boxCF:PointToObjectSpace(point)
	local half = boxSize * 0.5
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

function GymService.isPlayerInsideGym(player: Player): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return false
	end
	return isPointInLocalBox(hrp.Position, World.gymInteriorCFrame, World.gymInteriorSize)
end

function GymService.getRuntimeState(player: Player)
	local profile = DataService.getProfile(player)
	local inGym = insideGymCache[player] == true
	local ticketSeconds = if profile then profile.gymTicketSeconds else 0
	return {
		inGym = inGym,
		gymTicketActive = inGym and ticketSeconds > 0,
		activeRoundStat = if activeRounds[player] then activeRounds[player].statId else nil,
	}
end

function GymService.handleBuyTicket(player: Player, durationMinutes: any)
	if type(durationMinutes) ~= "number" or not GymTiers.BY_MINUTES[durationMinutes] then
		DataService.sendToast(player, "Ticket Desk", "Invalid ticket duration.", "error")
		return
	end

	local profile = DataService.getProfile(player)
	if not profile then
		return
	end

	local cr = StatService.getClimberRating(player)
	local price, isWelcomePass = GymTiers.getEffectivePrice(durationMinutes, cr, profile.welcomePassesUsed)
	if price == nil then
		return
	end

	-- Prevent wasting a free Welcome Pass while a ticket still has time remaining
	if isWelcomePass and profile.gymTicketSeconds > 0 then
		DataService.sendToast(
			player,
			"Ticket Active",
			"Use your current gym time before redeeming another free Welcome Pass.",
			"info"
		)
		return
	end

	if isWelcomePass then
		profile.welcomePassesUsed += 1
		profile.gymTicketSeconds += durationMinutes * 60
		DataService.markDirty(player)
		local remaining = GymTiers.getRemainingWelcomePasses(profile.welcomePassesUsed)
		DataService.sendToast(
			player,
			"Welcome Pass Activated!",
			string.format("+%d min Gym time (FREE). %d Welcome Pass(es) left.", durationMinutes, remaining),
			"success"
		)
		DataService.sendState(player)
		return
	end

	if not EconomyService.trySpendCoins(player, price) then
		DataService.sendToast(
			player,
			"Not Enough Coins",
			string.format("Need %d coins for a %d min Gym pass (CR %d).", price, durationMinutes, cr),
			"warning"
		)
		return
	end

	profile.gymTicketSeconds += durationMinutes * 60
	DataService.markDirty(player)
	DataService.sendToast(
		player,
		"Gym Pass Purchased!",
		string.format("Added %d min for %d coins. Timer only runs inside the Gym.", durationMinutes, price),
		"success"
	)
	DataService.sendState(player)
end

local function mountPlayerOnStation(player: Player, station: any)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hrp and hrp:IsA("BasePart") then
		hrp.Anchored = true
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if station.mountCFrame then
			hrp.CFrame = station.mountCFrame
		end
	end
	if hum then
		hum.AutoRotate = false
		hum.WalkSpeed = 0
		hum.PlatformStand = true
	end
end

local function dismountPlayer(player: Player, statId: Stats.StatId?)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local station = if statId then World.gymStations[statId] else nil
	if hrp and hrp:IsA("BasePart") then
		hrp.Anchored = false
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if station and station.dismountCFrame then
			hrp.CFrame = station.dismountCFrame
		end
	end
	if hum then
		hum.AutoRotate = true
		hum.WalkSpeed = 16
		hum.PlatformStand = false
	end
end

local function handleStartRound(player: Player, statId: any)
	if not Stats.isValidStatId(statId) then
		return
	end
	local typedStat = statId :: Stats.StatId

	if ClimbService and ClimbService.getSession and ClimbService.getSession(player) then
		DataService.sendToast(player, "Busy Climbing", "Drop off the mountain before starting a Gym station.", "warning")
		return
	end

	if activeRounds[player] then
		DataService.sendToast(player, "Training Busy", "Finish your current Gym round first.", "warning")
		return
	end

	local profile = DataService.getProfile(player)
	if not profile then
		return
	end

	if profile.gymTicketSeconds <= 0 then
		uiModalEvent:FireClient(player, "TicketDesk")
		DataService.sendToast(
			player,
			"Gym Pass Needed",
			"Claim a free Welcome Pass or buy a pass at the Ticket Desk!",
			"warning"
		)
		return
	end

	if not GymService.isPlayerInsideGym(player) then
		DataService.sendToast(player, "Gym", "Step inside the Climbing Gym to train.", "warning")
		return
	end

	local station = World.gymStations[typedStat]
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not station or not hrp or not hrp:IsA("BasePart") then
		return
	end

	if (hrp.Position - station.position).Magnitude > MAX_STATION_DISTANCE then
		DataService.sendToast(player, "Gym", "Walk closer to the " .. station.name .. ".", "warning")
		return
	end

	nextRoundSeq += 1
	local roundId = string.format("%d_%d", player.UserId, nextRoundSeq)
	activeRounds[player] = {
		roundId = roundId,
		statId = typedStat,
		startedAt = os.clock(),
	}

	mountPlayerOnStation(player, station)

	local def = Stats.DEFINITIONS[typedStat]
	local secondaryStat = def.secondaryStat
	gymRoundEvent:FireClient(player, "Started", {
		roundId = roundId,
		statId = typedStat,
		level = profile.stats[typedStat],
		secondaryStatId = secondaryStat,
		stationName = station.name,
		duration = GymTiers.ROUND_DURATION,
		targetScore = STATION_TARGET_SCORES[typedStat] or 20,
	})
end

local function handleFinishRound(player: Player, payload: any, leaving: boolean)
	local round = activeRounds[player]
	if not round or type(payload) ~= "table" then
		return
	end
	if payload.roundId ~= round.roundId then
		return
	end

	local elapsed = os.clock() - round.startedAt
	local statId = round.statId
	activeRounds[player] = nil
	dismountPlayer(player, statId)

	-- Server-side duration sanity check (45s nominal round)
	if (not leaving and elapsed < GymTiers.MIN_SERVER_ROUND_SECONDS) or elapsed > GymTiers.MAX_SERVER_ROUND_SECONDS then
		DataService.sendToast(player, "Round Invalid", "Training round duration failed validation.", "warning")
		gymRoundEvent:FireClient(player, "Ended", { accepted = false })
		return
	end

	local rawScore = payload.score
	if type(rawScore) ~= "number" or rawScore ~= rawScore or rawScore == math.huge or rawScore < 0 then
		rawScore = 0
	end

	local target = STATION_TARGET_SCORES[statId] or 20
	local fraction = if leaving then GymTiers.leaveFraction(elapsed) else 1
	local normalized = math.clamp(rawScore / math.max(1, target * fraction), 0, 1)
	local primaryXP, performance, secondaryXP = GymTiers.calculateRoundXP(normalized, fraction)

	local def = Stats.DEFINITIONS[statId]
	local secondaryStat = def.secondaryStat
	local secDef = Stats.DEFINITIONS[secondaryStat]

	DataService.sendToast(
		player,
		if leaving then "Left Training" else def.stationName .. " Complete!",
		string.format(
			"+%d %s XP & +%d %s XP (%.2fx perf)",
			primaryXP,
			def.displayName,
			secondaryXP,
			secDef.displayName,
			performance
		),
		"success"
	)
	StatService.addXP(player, statId, primaryXP)
	StatService.addXP(player, secondaryStat, secondaryXP)
	gymRoundEvent:FireClient(player, "Ended", {
		accepted = true,
		leftEarly = leaving,
		statId = statId,
		secondaryStatId = secondaryStat,
		stationName = def.stationName,
		xpAwarded = primaryXP,
		secondaryXpAwarded = secondaryXP,
		performance = performance,
	})
end

function GymService.cancelRound(player: Player)
	local round = activeRounds[player]
	if round then
		local statId = round.statId
		activeRounds[player] = nil
		dismountPlayer(player, statId)
		gymRoundEvent:FireClient(player, "Ended", { accepted = false, cancelled = true })
	end
end

function GymService.init(dataService: any, statService: any, economyService: any, worldRegistry: any, climbService: any?)
	DataService = dataService
	StatService = statService
	EconomyService = economyService
	World = worldRegistry
	ClimbService = climbService

	gymRoundEvent = Remotes.getEvent("GymRoundAction")
	uiModalEvent = Remotes.getEvent("UIModalTrigger")
	local buyTicketEvent = Remotes.getEvent("BuyGymTicket")

	buyTicketEvent.OnServerEvent:Connect(function(player: Player, durationMinutes: any)
		GymService.handleBuyTicket(player, durationMinutes)
	end)

	gymRoundEvent.OnServerEvent:Connect(function(player: Player, action: any, payload: any)
		if action == "Start" and type(payload) == "table" then
			handleStartRound(player, payload.statId)
		elseif action == "Finish" or action == "Leave" then
			handleFinishRound(player, payload, action == "Leave")
		end
	end)

	World.ticketDeskPrompt.Triggered:Connect(function(player: Player)
		uiModalEvent:FireClient(player, "TicketDesk")
	end)

	for _, statId in ipairs(Stats.STAT_ORDER) do
		local station = World.gymStations[statId]
		station.prompt.Triggered:Connect(function(player: Player)
			handleStartRound(player, statId)
		end)
	end

	local function hookPlayer(player: Player)
		player.CharacterRemoving:Connect(function()
			local round = activeRounds[player]
			if round then
				activeRounds[player] = nil
				gymRoundEvent:FireClient(player, "Ended", { accepted = false, cancelled = true })
			end
		end)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end
	Players.PlayerAdded:Connect(hookPlayer)

	Players.PlayerRemoving:Connect(function(player: Player)
		activeRounds[player] = nil
		insideGymCache[player] = nil
	end)

	-- 1 Hz ticket timer loop: ONLY counts down while inside the Gym building
	task.spawn(function()
		while true do
			task.wait(1.0)
			for _, player in ipairs(Players:GetPlayers()) do
				local profile = DataService.getProfile(player)
				if profile then
					local wasInside = insideGymCache[player] == true
					local isInside = GymService.isPlayerInsideGym(player)
					insideGymCache[player] = isInside

					local changed = (wasInside ~= isInside)
					if isInside and profile.gymTicketSeconds > 0 then
						local before = math.floor(profile.gymTicketSeconds)
						profile.gymTicketSeconds = math.max(0, profile.gymTicketSeconds - 1)
						DataService.markDirty(player)
						if before == 1 and profile.gymTicketSeconds == 0 then
							DataService.sendToast(
								player,
								"Gym Pass Expired",
								"Your Gym ticket ran out. Grab another pass at the Ticket Desk!",
								"warning"
							)
							changed = true
						elseif (before % 5 == 0) then
							changed = true
						end
					end

					if changed then
						DataService.sendState(player)
					end
				end
			end
		end
	end)
end

return GymService
