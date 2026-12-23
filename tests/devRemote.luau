-- Run from the repository root with lune run tests/devRemote.luau.
-- Load the production remote listener with a mock signal and player services.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local function loadModule(path, env)
	return luau.load(fs.readFile(path), {environment = env or {}, injectGlobals = true})()
end
local access = loadModule("src/server/DevAccess.luau")
local stats = loadModule("src/shared/Config/Stats.luau")
local callback
local remotes = {getEvent = function(name)
	assert(name == "DevAction")
	return {OnServerEvent = {Connect = function(_, f) callback = f end}}
end}
local shared = {Config = {Stats = stats}, Remotes = remotes}
local studio = false
local service = loadModule("src/server/DevService.luau", {
	game = {GetService = function(_, name)
		if name == "RunService" then return {IsStudio = function() return studio end} end
		return {WaitForChild = function() return shared end}
	end},
	require = function(module) return module end,
	script = {Parent = {DevAccess = access}},
})
local player = {UserId = 87654321}
local changes, resets, stops = 0, 0, 0
local profile = {coins = 9, stats = stats.createDefaultLevels(), xp = stats.createDefaultXP(), gymTicketSeconds = 0, welcomePassesUsed = 3}
local session = {stamina = 2, maxStamina = 50}
local function stop(p)
	assert(p == player)
	stops += 1
end
service.init({
	getProfile = function(p) assert(p == player) return profile end,
	markDirty = function() changes += 1 end,
	sendState = function() end,
	resetProfile = function() resets += 1 end,
}, {cancelRound = stop}, {stopTraining = stop}, {getSession = function() return session end, dropOff = stop})
local cases = {{"AddCoins", 500}, {"ZeroCoins"}, {"Stat", 5, "Grip"}, {"AllStats", 40}, {"Refill"}, {"Ticket"}, {"Welcome"}, {"Reset"}}
for _, args in cases do callback(player, table.unpack(args)) end
assert(changes == 0 and stops == 0 and resets == 0 and profile.coins == 9 and session.stamina == 2)
studio = true
for _, invalid in {{"AddCoins", math.huge}, {"AddCoins", 0/0}, {"AddCoins", -1}, {"Stat", 999, "Grip"}, {"Stat", 5, "Unknown"}, {"AllStats", 41}, {"Unknown"}} do
	callback(player, table.unpack(invalid))
end
assert(changes == 0)
for _, args in cases do
	callback(player, table.unpack(args))
	if args[1] == "AddCoins" then assert(profile.coins == 509) end
	if args[1] == "Stat" then assert(profile.stats.Grip == 6) end
end
assert(changes == #cases and resets == 1 and stops == 3 and profile.coins == 0)
assert(profile.gymTicketSeconds == 1800 and profile.welcomePassesUsed == 0 and session.stamina == 50)
for _, stat in stats.STAT_ORDER do assert(profile.stats[stat] == 40) end
print("DevAction: all eight real handlers denied outside Studio, authorized in Studio, seven invalid requests rejected.")
