-- Exercise the production remote listener with a controlled server clock.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Mountains = require("../src/shared/Config/Mountains")
local Stats = require("../src/shared/Config/Stats")
local Challenge = require("../src/shared/ClimbChallenge")
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

local function signal()
	return {Connect = function(self, callback) self.fire = callback end}
end
local function folder(children)
	function children:WaitForChild(name) return assert(self[name], name) end
	return children
end
local events = {}
local function event(name)
	if not events[name] then
		events[name] = {OnServerEvent = signal(), FireClient = function(self, _, state) self.last = state end}
	end
	return events[name]
end
local players = {GetPlayers = function() return {} end, PlayerRemoving = signal(), PlayerAdded = signal()}
local shared = folder({Config = folder({Stats = Stats, Mountains = Mountains}), ClimbChallenge = Challenge, Remotes = {getEvent = event}})
local services = {Players = players, ReplicatedStorage = folder({Shared = shared})}
local now = 0
local service = luau.load(fs.readFile("src/server/ClimbService.luau"), {injectGlobals = true, environment = {
	require = function(module) return module end,
	game = {GetService = function(_, name) return services[name] end},
	os = {clock = function() return now end}, workspace = {GetServerTimeNow = function() return now end},
	Vector3 = Vector3, task = {spawn = function() end},
}})()

local root = {Position = Vector3.zero, IsA = function() return true end}
local player = {Parent = players, GetNetworkPing = function() return 0 end, Character = {
	FindFirstChild = function() return root end,
	FindFirstChildOfClass = function() return {Health = 100} end,
}}
local caps = {reach = 12, jump = 12, staminaPool = 1000, moveCost = 3, perfectWindow = 0.15, enduranceRecovery = 5}
local profile = {clearedMountains = {}}
local totalCoins = 0
local world = {mountains = {}, mountainOrder = {}}
for _, config in ipairs(Mountains.LIST) do
	local m = {config = config, holdsById = {}, baseCenter = Vector3.zero, baseDropCFrame = CFrame.identity,
		startPrompt = {Triggered = signal()}, descendPrompt = {Triggered = signal()}, summitTrigger = {Touched = signal()}}
	for _, hold in ipairs(Mountains.generateRoutePlan(config)) do
		local pos = Vector3.new(hold.localX, hold.localY, 0)
		hold.part = {Position = pos}
		hold.attachCFrame = CFrame.new(pos)
		m.holdsById[hold.holdId] = hold
	end
	world.mountains[config.id] = m
	table.insert(world.mountainOrder, m)
end
local function noop() end
service.init({getProfile = function() return profile end, markDirty = noop, sendState = noop, sendToast = noop},
	{getClimberRating = function() return 200 end, getCapabilities = function() return caps end},
	{addCoins = function(_, n) totalCoins += n end}, world)
local request = event("ClimbRequest").OnServerEvent.fire
local function input(c, key, release, x, y)
	request(player, "SegmentInput", {id = c.id, key = key, release = release == true, x = x, y = y})
end
local function solve(c)
	now = math.max(now, c.readyAt)
	if c.station == "Reach" then
		now = c.readyAt + 0.8 * (1.55 - 0.48*c.difficulty)
		input(c, "Aim", false, c.x, c.y)
	elseif c.station == "Technique" then
		now = c.readyAt + 0.8 * (1.25 - 0.45*c.difficulty)
		input(c, ({"D","F","J","K"})[c.lane])
	elseif c.station == "Endurance" then
		local keys = {LEFT = "A", RIGHT = "D", UP = "W", DOWN = "S"}
		for _, dir in ipairs(c.directions) do
			now += 0.12
			input(c, keys[dir])
		end
	elseif c.station == "Grip" then
		local speed = 1 + 0.55*c.difficulty
		-- Alternate pressure inside the green zone; release after enough balanced time.
		for _ = 1, 10 do
			local tension = Challenge.grip(c, now)
			input(c, "Space")
			now += (0.61 - tension)/(0.48*speed)
			input(c, "Space", true)
			if not service.getSession(player) or service.getSession(player).challenge ~= c then return end
			now += 0.10/(0.36*speed)
		end
		error("Grip did not complete")
	else
		input(c, "Space")
		repeat
			now += 0.01
			local center, half = Challenge.zone(c, now)
			if math.abs(Challenge.charge(c, now) - center) < half/2 then break end
		until now - c.readyAt > 2
		input(c, "Space", true)
	end
end

local ends = {PebbleHill = {2,4,6,8}, GraniteRidge = {4,8,12,16}, PineCrag = {7,14,20,27}}
for _, cfg in ipairs(Mountains.LIST) do
	service.startClimb(player, cfg.id)
	local s = assert(service.getSession(player))
	local transitions = 0
	local slipped = false
	while service.getSession(player) do
		local c, initial, segment, transition = s.challenge, s.currentHoldIndex, s.segment, s.transitionUntil
		if initial == 0 then
			assert(segment == 1 and c.readyAt == now + 0.9)
			input(c, "Aim", false, c.x, c.y)
			assert(s.currentHoldIndex == 0 and s.challenge == c, "Input during banner")
			caps.reach = 0
			solve(c)
			assert(s.currentHoldIndex == 0 and event("ClimbStateUpdated").last.rejected, "Reach gate")
			caps.reach = 12
			c = s.challenge
		end
		if initial == 27 and cfg.id == "PineCrag" and not slipped then
			assert(segment == 5 and s.lastRestLedgeHoldId == "H_21")
			s.stamina = 0.001
			now += 1
			input(c, "Space")
			assert(s.currentHoldIndex == 21 and s.segment == 4 and s.challenge.station == "Grip" and s.onRestLedge)
			assert(s.challenge.id ~= c.id and s.transitionUntil == now + 0.9)
			input(c, "Space", true)
			assert(s.currentHoldIndex == 21, "Obsolete input after slip")
			now += 60
			s.stamina = caps.staminaPool
			slipped = true
			continue
		end
		if c.station == "Jump" and world.mountains[cfg.id].holdsById["H_" .. (initial + 1)].isDyno then
			caps.jump = 0
			solve(c)
			assert(s.currentHoldIndex == initial and event("ClimbStateUpdated").last.rejected, "Jump gate")
			caps.jump = 12
			c = s.challenge
		end
		now = math.max(now, c.readyAt)
		input(c, "P")
		assert(s.currentHoldIndex == initial, "Wrong key advanced hold")
		solve(c)
		assert(s.currentHoldIndex == initial + 1, "Expected move after " .. c.station)
		input(c, "Space", true)
		assert(s.currentHoldIndex == initial + 1, "Replayed input")
		if service.getSession(player) then
			if segment ~= s.segment then
				assert(s.currentHoldIndex == ends[cfg.id][segment] and s.transitionUntil == now + 0.9)
				transitions += 1
			else
				assert(s.transitionUntil == transition, "Same-segment move restarted banner")
			end
		end
	end
	assert(transitions == (if slipped then 5 else 4))
	assert(profile.clearedMountains[cfg.id] and not root.Anchored)
	service.startClimb(player, cfg.id)
	request(player, "DropOff")
	assert(not service.getSession(player) and not root.Anchored, "Exit during transition")
end
assert(totalCoins == 1700, "Summit rewards must be awarded once")
print("Mountain segment integration tests passed on all three routes")
