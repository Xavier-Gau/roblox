--!strict
-- Server-authoritative climbing service: validates reach/dyno distance, stamina,
-- perfect-window cost reduction, rest ledge recovery, safe slip, and summit rewards.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local GymTiers = require(Config:WaitForChild("GymTiers"))
local Remotes = require(Shared:WaitForChild("Remotes"))

export type ClimbSession = {
	mountainId: string,
	currentHoldId: string,
	currentHoldIndex: number,
	stamina: number,
	maxStamina: number,
	onRestLedge: boolean,
	lastRestLedgeHoldId: string?,
	lastMoveClock: number,
	lastTickClock: number,
	lastMistakeClock: number?,
	summitAwarded: boolean,
	challenge: {id: number, holdId: string, started: number, targetScore: number, perfect: boolean}?,
}

local DISTANCE_EPSILON = 0.03
local MOUNTAIN_DIFFICULTY = { PebbleHill = 0, GraniteRidge = 0.5, PineCrag = 1 }
local BURST_STATIONS = { "Reach", "Technique", "Endurance" }
local BURST_SECONDS = 6
local nextChallenge = 0
local MIN_MOVE_INTERVAL = 0.16
local MISTAKE_STAMINA_COST = 2.0
local MISTAKE_COOLDOWN = 0.15
local MAX_START_DISTANCE = 48
local TICK_INTERVAL = 0.25

local ClimbService = {}

local DataService: any = nil
local StatService: any = nil
local EconomyService: any = nil
local World: any = nil

local sessions: { [Player]: ClimbSession } = {}
local climbStateEvent: RemoteEvent

local function getCharacterParts(player: Player): (Model?, BasePart?, Humanoid?)
	local char = player.Character
	if not char then
		return nil, nil, nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hrp:IsA("BasePart") or not hum then
		return nil, nil, nil
	end
	return char, hrp, hum
end

local function releaseCharacter(player: Player, targetCF: CFrame?)
	local _, hrp, hum = getCharacterParts(player)
	if hrp then
		hrp.Anchored = false
		if targetCF then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			hrp.CFrame = targetCF
		end
	end
	if hum then
		hum.AutoRotate = true
		hum.PlatformStand = false
	end
end

local function placeCharacterOnHold(player: Player, holdEntry: any)
	local _, hrp, hum = getCharacterParts(player)
	if not hrp or not hum then
		return
	end
	hrp.Anchored = true
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	hum.AutoRotate = false
	hum.PlatformStand = true
	hrp.CFrame = if holdEntry.isRestLedge and holdEntry.restStandCFrame then holdEntry.restStandCFrame else holdEntry.attachCFrame
end

local function sendClimbState(player: Player, extra: { [string]: any }?)
	local session = sessions[player]
	local payload: { [string]: any }
	if session then
		local mWorld = World.mountains[session.mountainId]
		payload = {
			active = true,
			mountainId = session.mountainId,
			mountainName = if mWorld then mWorld.config.name else session.mountainId,
			totalMoves = if mWorld then mWorld.config.moves else 0,
			currentHoldId = session.currentHoldId,
			currentHoldIndex = session.currentHoldIndex,
			stamina = session.stamina,
			maxStamina = session.maxStamina,
			onRestLedge = session.onRestLedge,
			hasRestCheckpoint = session.lastRestLedgeHoldId ~= nil,
		}
	else
		payload = {
			active = false,
		}
	end

	if extra then
		for k, v in pairs(extra) do
			payload[k] = v
		end
	end

	if player.Parent == Players then
		climbStateEvent:FireClient(player, payload)
	end
end

local function triggerSafeSlip(player: Player, reason: string)
	local session = sessions[player]
	if not session then
		return
	end
	local mWorld = World.mountains[session.mountainId]
	if not mWorld then
		sessions[player] = nil
		releaseCharacter(player, World.basecampSpawnCFrame)
		sendClimbState(player, { slipped = true })
		return
	end

	session.challenge = nil
	local caps = StatService.getCapabilities(player)

	if session.lastRestLedgeHoldId then
		local ledgeHold = mWorld.holdsById[session.lastRestLedgeHoldId]
		if ledgeHold then
			session.currentHoldId = ledgeHold.holdId
			session.currentHoldIndex = ledgeHold.index
			session.onRestLedge = true
			session.maxStamina = caps.staminaPool
			session.stamina = math.max(math.min(caps.staminaPool, 15), session.stamina)
			session.lastTickClock = os.clock()
			placeCharacterOnHold(player, ledgeHold)
			DataService.sendToast(
				player,
				"Slipped to Rest Ledge",
				string.format("%s Recovering stamina on ledge #%d.", reason, ledgeHold.index),
				"warning"
			)
			sendClimbState(player, { slipped = true })
			return
		end
	end

	-- No rest ledge reached yet: drop safely onto the padded mat at the wall base
	sessions[player] = nil
	releaseCharacter(player, mWorld.baseDropCFrame)
	DataService.sendToast(
		player,
		"Slipped Safely",
		reason .. " Landed on the crash pad—no items lost!",
		"warning"
	)
	sendClimbState(player, { slipped = true })
end

local function completeSummit(player: Player)
	local session = sessions[player]
	if not session or session.summitAwarded then
		return
	end
	local mWorld = World.mountains[session.mountainId]
	local profile = DataService.getProfile(player)
	if not mWorld or not profile then
		return
	end

	session.summitAwarded = true
	local cfg = mWorld.config
	local isFirstClear = not profile.clearedMountains[cfg.id]
	local reward = if isFirstClear then cfg.firstClearCoins else cfg.repeatCoins

	if isFirstClear then
		profile.clearedMountains[cfg.id] = true
		DataService.markDirty(player)
	end
	EconomyService.addCoins(player, reward, true)

	sessions[player] = nil
	releaseCharacter(player, mWorld.summitStandCFrame)

	local toastTitle = if isFirstClear then "FIRST CLEAR: " .. cfg.name .. "!" else cfg.name .. " Summited!"
	local toastMsg = if isFirstClear
		then string.format("First ascent complete! +%d coins awarded.", reward)
		else string.format("Summit repeated! +%d coins awarded.", reward)
	DataService.sendToast(player, toastTitle, toastMsg, "success")
	DataService.sendState(player)
	sendClimbState(player, { summited = true, rewardCoins = reward, isFirstClear = isFirstClear })
end

local function updateSessionStamina(player: Player, session: ClimbSession, now: number): boolean
	local dt = math.clamp(now - session.lastTickClock, 0, 2.0)
	session.lastTickClock = now
	if dt <= 0 then
		return true
	end

	local caps = StatService.getCapabilities(player)
	session.maxStamina = caps.staminaPool

	if session.onRestLedge then
		session.stamina = math.min(caps.staminaPool, session.stamina + caps.enduranceRecovery * dt)
	else
		session.stamina = math.max(0, session.stamina - Stats.HANG_DRAIN_PER_SEC * dt)
		if session.stamina <= 0 then
			triggerSafeSlip(player, "Grip gave out!")
			return false
		end
	end
	return true
end

function ClimbService.getSession(player: Player): ClimbSession?
	return sessions[player]
end

function ClimbService.getRuntimeState(player: Player)
	local session = sessions[player]
	if not session then
		return { active = false }
	end
	return {
		active = true,
		mountainId = session.mountainId,
		currentHoldId = session.currentHoldId,
		currentHoldIndex = session.currentHoldIndex,
		stamina = session.stamina,
		maxStamina = session.maxStamina,
		onRestLedge = session.onRestLedge,
	}
end

function ClimbService.startClimb(player: Player, mountainId: string)
	if sessions[player] then return end
	local mWorld = World.mountains[mountainId]
	if not mWorld then
		DataService.sendToast(player, "Climb", "Unknown mountain route.", "error")
		return
	end

	local _, hrp, hum = getCharacterParts(player)
	if not hrp or not hum or hum.Health <= 0 then
		return
	end

	local cr = StatService.getClimberRating(player)
	if cr < mWorld.config.gateCR then
		DataService.sendToast(
			player,
			"CR Gate Locked",
			string.format("%s requires CR %d (you have CR %d). Train in the Gym or Yard!", mWorld.config.name, mWorld.config.gateCR, cr),
			"warning"
		)
		return
	end

	local distToBase = (hrp.Position - mWorld.baseCenter).Magnitude
	if distToBase > MAX_START_DISTANCE then
		DataService.sendToast(player, "Climb", "Walk closer to the mountain base to start climbing.", "warning")
		return
	end

	local startHold = mWorld.holdsById["H_0"]
	if not startHold then
		return
	end

	local caps = StatService.getCapabilities(player)
	local now = os.clock()
	sessions[player] = {
		mountainId = mountainId,
		currentHoldId = startHold.holdId,
		currentHoldIndex = startHold.index,
		stamina = caps.staminaPool,
		maxStamina = caps.staminaPool,
		onRestLedge = false,
		lastRestLedgeHoldId = nil,
		lastMoveClock = now - 1.0,
		lastTickClock = now,
		summitAwarded = false,
	}

	placeCharacterOnHold(player, startHold)
	DataService.sendToast(
		player,
		"On the Wall: " .. mWorld.config.name,
		"Choose a hold to play its challenge. Complete it to move.",
		"info"
	)
	sendClimbState(player, { started = true })
end

local function attemptHold(player: Player, payload: any, starting: boolean)
	local targetHoldId = payload.holdId
	if type(targetHoldId) ~= "string" then
		return
	end
	local session = sessions[player]
	if not session then
		return
	end

	local now = os.clock()
	if not updateSessionStamina(player, session, now) then
		return
	end

	if (now - session.lastMoveClock) < MIN_MOVE_INTERVAL then
		return
	end

	local mWorld = World.mountains[session.mountainId]
	if not mWorld then
		return
	end

	local currentHold = mWorld.holdsById[session.currentHoldId]
	local targetHold = mWorld.holdsById[targetHoldId]
	if not currentHold or not targetHold then
		return
	end
	if targetHold.index ~= currentHold.index + 1 then
		return
	end

	local caps = StatService.getCapabilities(player)
	local dist = (targetHold.part.Position - currentHold.part.Position).Magnitude

	-- Server-authoritative distance check (with small float32 epsilon)
	if targetHold.isDyno then
		if dist > (caps.jump + DISTANCE_EPSILON) then
			DataService.sendToast(
				player,
				"Dyno Out of Range",
				string.format("Need %.1f Jump (you have %.1f). Train on Dyno Pads!", dist, caps.jump),
				"warning"
			)
			sendClimbState(player, { rejected = true })
			return
		end
	else
		if dist > (caps.reach + DISTANCE_EPSILON) then
			DataService.sendToast(
				player,
				"Hold Out of Reach",
				string.format("Need %.1f Reach (you have %.1f). Train on Campus Board!", dist, caps.reach),
				"warning"
			)
			sendClimbState(player, { rejected = true })
			return
		end
	end

	local pending = session.challenge
	if starting then
		if pending and now - pending.started < BURST_SECONDS + 3 then return end
		local difficulty = MOUNTAIN_DIFFICULTY[session.mountainId]
		local station = if targetHold.isDyno then "Jump" else BURST_STATIONS[(targetHold.index - 1) % #BURST_STATIONS + 1]
		local targetScore = if station == "Endurance" then GymTiers.comboLength(difficulty) * 1.05
			elseif station == "Jump" then 0.85 else 1.4 + difficulty * 0.6
		nextChallenge += 1
		local timing = payload.timingError
		session.challenge = {
			id = nextChallenge, holdId = targetHoldId, started = now, targetScore = targetScore,
			perfect = type(timing) == "number" and timing >= 0 and timing <= caps.perfectWindow * 0.5 + 0.025,
		}
		sendClimbState(player, {burst = {
			id = nextChallenge, roundId = tostring(nextChallenge), holdId = targetHoldId,
			statId = station, stationName = Stats.DEFINITIONS[station].stationName,
			targetScore = targetScore, difficulty = difficulty, duration = BURST_SECONDS,
		}})
		return
	end

	if not pending or pending.id ~= payload.id or pending.holdId ~= targetHoldId then return end
	session.challenge = nil
	local elapsed = now - pending.started
	local score = payload.score
	if elapsed < 0.15 or elapsed > BURST_SECONDS + 3 or type(score) ~= "number"
		or not (score >= pending.targetScore - 0.00001 and score <= pending.targetScore + 2) then
		ClimbService.handleMistake(player)
		return
	end
	local isPerfect = pending.perfect

	local moveCost = if isPerfect then caps.moveCost * Stats.PERFECT_COST_MULTIPLIER else caps.moveCost
	if session.stamina < moveCost then
		triggerSafeSlip(player, "Not enough stamina for that move!")
		return
	end

	session.stamina = math.max(0, session.stamina - moveCost)
	session.currentHoldId = targetHold.holdId
	session.currentHoldIndex = targetHold.index
	session.lastMoveClock = now
	session.onRestLedge = targetHold.isRestLedge

	if targetHold.isRestLedge then
		session.lastRestLedgeHoldId = targetHold.holdId
	end

	placeCharacterOnHold(player, targetHold)

	if targetHold.index >= mWorld.config.moves then
		completeSummit(player)
		return
	end

	sendClimbState(player, {
		moved = true,
		wasPerfect = isPerfect,
		wasDyno = targetHold.isDyno,
		costPaid = moveCost,
		reachedRestLedge = targetHold.isRestLedge,
	})
end

function ClimbService.handleMistake(player: Player)
	local session = sessions[player]
	if not session then
		return
	end
	local now = os.clock()
	if session.lastMistakeClock and (now - session.lastMistakeClock) < MISTAKE_COOLDOWN then
		return
	end
	session.lastMistakeClock = now

	if not updateSessionStamina(player, session, now) then
		return
	end

	session.onRestLedge = false
	session.stamina = math.max(0, session.stamina - MISTAKE_STAMINA_COST)
	if session.stamina <= 0 then
		triggerSafeSlip(player, "Lost footing on a bad move!")
		return
	end

	sendClimbState(player, {
		mistake = true,
		costPaid = MISTAKE_STAMINA_COST,
	})
end

function ClimbService.dropOff(player: Player)
	local session = sessions[player]
	if not session then
		return
	end
	local mWorld = World.mountains[session.mountainId]
	sessions[player] = nil
	releaseCharacter(player, if mWorld then mWorld.baseDropCFrame else World.basecampSpawnCFrame)
	sendClimbState(player, { dropped = true })
end

function ClimbService.init(dataService: any, statService: any, economyService: any, worldRegistry: any)
	DataService = dataService
	StatService = statService
	EconomyService = economyService
	World = worldRegistry

	climbStateEvent = Remotes.getEvent("ClimbStateUpdated")
	local climbRequestEvent = Remotes.getEvent("ClimbRequest")

	climbRequestEvent.OnServerEvent:Connect(function(player: Player, action: any, payload: any)
		if action == "StartClimb" and type(payload) == "table" and type(payload.mountainId) == "string" then
			ClimbService.startClimb(player, payload.mountainId)
		elseif action == "BeginHold" and type(payload) == "table" then
			attemptHold(player, payload, true)
		elseif action == "FinishHold" and type(payload) == "table" then
			attemptHold(player, payload, false)
		elseif action == "Mistake" then
			ClimbService.handleMistake(player)
		elseif action == "DropOff" then
			ClimbService.dropOff(player)
		end
	end)

	-- Wire mountain ProximityPrompts and SummitTrigger fallback
	for _, mWorld in ipairs(World.mountainOrder) do
		local mId = mWorld.config.id
		mWorld.startPrompt.Triggered:Connect(function(player: Player)
			ClimbService.startClimb(player, mId)
		end)

		mWorld.descendPrompt.Triggered:Connect(function(player: Player)
			sessions[player] = nil
			releaseCharacter(player, World.basecampSpawnCFrame)
			sendClimbState(player, { returned = true })
		end)

		mWorld.summitTrigger.Touched:Connect(function(hit: BasePart)
			local char = hit.Parent
			if not char then
				return
			end
			local player = Players:GetPlayerFromCharacter(char)
			if not player then
				return
			end
			local session = sessions[player]
			if session and session.mountainId == mId and session.currentHoldIndex >= mWorld.config.moves then
				completeSummit(player)
			end
		end)
	end

	local function hookPlayer(player: Player)
		player.CharacterRemoving:Connect(function()
			if sessions[player] then
				sessions[player] = nil
				sendClimbState(player, { reset = true })
			end
		end)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end
	Players.PlayerAdded:Connect(hookPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		sessions[player] = nil
	end)

	-- Background hang-drain & rest-ledge recovery loop
	task.spawn(function()
		while true do
			task.wait(TICK_INTERVAL)
			local now = os.clock()
			for player, session in pairs(sessions) do
				if player.Parent == Players then
					local stillOnWall = updateSessionStamina(player, session, now)
					if stillOnWall then
						sendClimbState(player)
					end
				end
			end
		end
	end)
end

return ClimbService
