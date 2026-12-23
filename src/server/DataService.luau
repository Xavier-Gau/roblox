--!strict
-- Persistent player data store with automatic in-memory fallback for Studio/offline testing.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local Gear = require(Config:WaitForChild("Gear"))
local GymTiers = require(Config:WaitForChild("GymTiers"))
local Remotes = require(Shared:WaitForChild("Remotes"))

export type PlayerProfile = {
	version: number,
	stats: Stats.StatLevels,
	xp: Stats.StatLevels,
	coins: number,
	clearedMountains: { [string]: boolean },
	ownedGear: Gear.OwnedGear,
	welcomePassesUsed: number,
	gymTicketSeconds: number,
	yardUtcDay: number,
	yardSecondsUsedToday: number,
}

local DATASTORE_NAME = "CruxPlayerData_v1"
local AUTOSAVE_INTERVAL = 60

local DataService = {}

local profiles: { [Player]: PlayerProfile } = {}
local dirtyFlags: { [Player]: boolean } = {}
local dataStore: DataStore? = nil
local useMemoryFallback = false
local runtimeProvider: ((Player) -> { [string]: any })? = nil

local stateUpdatedEvent: RemoteEvent
local toastEvent: RemoteEvent

local function getCurrentUtcDay(): number
	return math.floor(os.time() / 86400)
end

local function createDefaultProfile(): PlayerProfile
	return {
		version = 1,
		stats = Stats.createDefaultLevels(),
		xp = Stats.createDefaultXP(),
		coins = 0,
		clearedMountains = {},
		ownedGear = Gear.createDefaultOwned(),
		welcomePassesUsed = 0,
		gymTicketSeconds = 0,
		yardUtcDay = getCurrentUtcDay(),
		yardSecondsUsedToday = 0,
	}
end

local function reconcileProfile(raw: any): PlayerProfile
	local profile = createDefaultProfile()
	if type(raw) ~= "table" then
		return profile
	end

	if type(raw.stats) == "table" then
		for _, statId in ipairs(Stats.STAT_ORDER) do
			local val = raw.stats[statId]
			if type(val) == "number" and val == val then
				profile.stats[statId] = math.clamp(math.floor(val), Stats.MIN_LEVEL, Stats.MAX_LEVEL)
			end
		end
	end

	if type(raw.xp) == "table" then
		for _, statId in ipairs(Stats.STAT_ORDER) do
			local val = raw.xp[statId]
			if type(val) == "number" and val == val then
				profile.xp[statId] = math.max(0, math.floor(val))
			end
		end
	end

	if type(raw.coins) == "number" and raw.coins == raw.coins then
		profile.coins = math.max(0, math.floor(raw.coins))
	end

	if type(raw.clearedMountains) == "table" then
		for k, v in pairs(raw.clearedMountains) do
			if type(k) == "string" and v == true then
				profile.clearedMountains[k] = true
			end
		end
	end

	if type(raw.ownedGear) == "table" then
		for _, slot in ipairs(Gear.SLOTS) do
			local val = raw.ownedGear[slot.id]
			if type(val) == "number" and val == val then
				profile.ownedGear[slot.id] = math.clamp(math.floor(val), 0, Gear.MAX_TIER)
			end
		end
	end

	if type(raw.welcomePassesUsed) == "number" and raw.welcomePassesUsed == raw.welcomePassesUsed then
		profile.welcomePassesUsed = math.clamp(math.floor(raw.welcomePassesUsed), 0, GymTiers.FREE_WELCOME_SESSIONS)
	end

	if type(raw.gymTicketSeconds) == "number" and raw.gymTicketSeconds == raw.gymTicketSeconds then
		profile.gymTicketSeconds = math.max(0, raw.gymTicketSeconds)
	end

	local today = getCurrentUtcDay()
	if type(raw.yardUtcDay) == "number" and math.floor(raw.yardUtcDay) == today then
		profile.yardUtcDay = today
		if type(raw.yardSecondsUsedToday) == "number" and raw.yardSecondsUsedToday == raw.yardSecondsUsedToday then
			profile.yardSecondsUsedToday = math.clamp(raw.yardSecondsUsedToday, 0, GymTiers.YARD_DAILY_CAP_SECONDS)
		end
	else
		profile.yardUtcDay = today
		profile.yardSecondsUsedToday = 0
	end

	return profile
end

local function cloneForSave(profile: PlayerProfile): { [string]: any }
	local statsCopy: { [string]: number } = {}
	local xpCopy: { [string]: number } = {}
	local gearCopy: { [string]: number } = {}
	local clearedCopy: { [string]: boolean } = {}

	for _, statId in ipairs(Stats.STAT_ORDER) do
		statsCopy[statId] = profile.stats[statId]
		xpCopy[statId] = profile.xp[statId]
	end
	for _, slot in ipairs(Gear.SLOTS) do
		gearCopy[slot.id] = profile.ownedGear[slot.id]
	end
	for k, v in pairs(profile.clearedMountains) do
		if v then
			clearedCopy[k] = true
		end
	end

	return {
		version = 1,
		stats = statsCopy,
		xp = xpCopy,
		coins = math.floor(profile.coins),
		clearedMountains = clearedCopy,
		ownedGear = gearCopy,
		welcomePassesUsed = math.floor(profile.welcomePassesUsed),
		gymTicketSeconds = math.floor(profile.gymTicketSeconds),
		yardUtcDay = profile.yardUtcDay,
		yardSecondsUsedToday = math.floor(profile.yardSecondsUsedToday),
	}
end

local function getStoreKey(player: Player): string
	return "player_" .. tostring(player.UserId)
end

local function loadProfile(player: Player): PlayerProfile
	if useMemoryFallback or not dataStore then
		return createDefaultProfile()
	end

	local ok, result = pcall(function()
		return (dataStore :: DataStore):GetAsync(getStoreKey(player))
	end)

	if not ok then
		warn(string.format("[DataService] DataStore read failed for %s (%s); using session memory fallback.", player.Name, tostring(result)))
		useMemoryFallback = true
		return createDefaultProfile()
	end

	return reconcileProfile(result)
end

function DataService.saveProfile(player: Player): boolean
	local profile = profiles[player]
	if not profile then
		return false
	end
	if useMemoryFallback or not dataStore then
		dirtyFlags[player] = false
		return true
	end

	local payload = cloneForSave(profile)
	local ok, err = pcall(function()
		(dataStore :: DataStore):SetAsync(getStoreKey(player), payload)
	end)

	if ok then
		if profiles[player] == profile then dirtyFlags[player] = false end
		return true
	end
	warn(string.format("[DataService] DataStore save failed for %s: %s", player.Name, tostring(err)))
	return false
end

function DataService.getCurrentUtcDay(): number
	return getCurrentUtcDay()
end

function DataService.ensureUtcDay(profile: PlayerProfile): boolean
	local today = getCurrentUtcDay()
	if profile.yardUtcDay ~= today then
		profile.yardUtcDay = today
		profile.yardSecondsUsedToday = 0
		return true
	end
	return false
end

function DataService.setRuntimeProvider(fn: (Player) -> { [string]: any })
	runtimeProvider = fn
end

function DataService.getProfile(player: Player): PlayerProfile?
	return profiles[player]
end

function DataService.resetProfile(player: Player)
	profiles[player] = createDefaultProfile()
	dirtyFlags[player] = true
end

function DataService.markDirty(player: Player)
	dirtyFlags[player] = true
end

function DataService.buildSnapshot(player: Player): { [string]: any }?
	local profile = profiles[player]
	if not profile then
		return nil
	end
	DataService.ensureUtcDay(profile)

	local effectiveLevels: { [string]: number } = {}
	local gearBonuses: { [string]: number } = {}
	local xpToNext: { [string]: number } = {}
	local baseStats: { [string]: number } = {}
	local xpMap: { [string]: number } = {}

	for _, statId in ipairs(Stats.STAT_ORDER) do
		local baseLvl = profile.stats[statId]
		local bonus = Gear.getStatBonus(profile.ownedGear, statId)
		baseStats[statId] = baseLvl
		gearBonuses[statId] = bonus
		effectiveLevels[statId] = baseLvl + bonus
		xpMap[statId] = profile.xp[statId]
		xpToNext[statId] = if baseLvl >= Stats.MAX_LEVEL then 0 else Stats.getXPForNextLevel(baseLvl)
	end

	local cr = Stats.getClimberRating(baseStats)
	local caps = Stats.getCapabilities(effectiveLevels)

	local clearedCopy: { [string]: boolean } = {}
	for k, v in pairs(profile.clearedMountains) do
		if v then
			clearedCopy[k] = true
		end
	end

	local gearCopy: { [string]: number } = {}
	for _, slot in ipairs(Gear.SLOTS) do
		gearCopy[slot.id] = profile.ownedGear[slot.id]
	end

	local runtime = if runtimeProvider then runtimeProvider(player) else {}

	return {
		stats = baseStats,
		gearBonuses = gearBonuses,
		effectiveLevels = effectiveLevels,
		xp = xpMap,
		xpToNext = xpToNext,
		climberRating = cr,
		capabilities = caps,
		coins = math.floor(profile.coins),
		clearedMountains = clearedCopy,
		ownedGear = gearCopy,
		welcomePassesUsed = profile.welcomePassesUsed,
		welcomePassesRemaining = GymTiers.getRemainingWelcomePasses(profile.welcomePassesUsed),
		gymTicketSeconds = math.floor(profile.gymTicketSeconds),
		yardSecondsUsedToday = math.floor(profile.yardSecondsUsedToday),
		yardDailyCapSeconds = GymTiers.YARD_DAILY_CAP_SECONDS,
		dataMode = if useMemoryFallback then "Session" else "DataStore",
		runtime = runtime,
	}
end

function DataService.sendState(player: Player)
	local snapshot = DataService.buildSnapshot(player)
	if snapshot and player.Parent == Players then
		stateUpdatedEvent:FireClient(player, snapshot)
	end
end

function DataService.sendToast(player: Player, title: string, message: string, kind: string?)
	if player.Parent == Players then
		toastEvent:FireClient(player, {
			title = title,
			message = message,
			kind = kind or "info",
		})
	end
end

function DataService.init()
	stateUpdatedEvent = Remotes.getEvent("StateUpdated")
	toastEvent = Remotes.getEvent("ToastNotification")

	if game.GameId == 0 then
		useMemoryFallback = true
		print("[DataService] Unpublished local place detected (GameId == 0); using clean in-memory persistence.")
	else
		local ok, store = pcall(function()
			return DataStoreService:GetDataStore(DATASTORE_NAME)
		end)
		if ok and store then
			dataStore = store
		else
			useMemoryFallback = true
			warn("[DataService] DataStore unavailable; using clean in-memory persistence.")
		end
	end

	local function onPlayerAdded(player: Player)
		local profile = loadProfile(player)
		profiles[player] = profile
		dirtyFlags[player] = false
		DataService.sendState(player)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)

	Players.PlayerRemoving:Connect(function(player: Player)
		if dirtyFlags[player] then
			DataService.saveProfile(player)
		end
		profiles[player] = nil
		dirtyFlags[player] = nil
	end)

	game:BindToClose(function()
		for player, _ in pairs(profiles) do
			if dirtyFlags[player] then
				DataService.saveProfile(player)
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_INTERVAL)
			for player, isDirty in pairs(dirtyFlags) do
				if isDirty and player.Parent == Players then
					DataService.saveProfile(player)
				end
			end
		end
	end)
end

return DataService
