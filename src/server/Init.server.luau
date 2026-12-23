--!strict
-- Server bootstrapper: initializes remotes, builds the world, and starts all services.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local WallGenerator = require(Shared:WaitForChild("WallGenerator"))

Remotes.init()
local world = WallGenerator.buildWorld()

local DataService = require(script.Parent:WaitForChild("DataService"))
local StatService = require(script.Parent:WaitForChild("StatService"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local ClimbService = require(script.Parent:WaitForChild("ClimbService"))
local GymService = require(script.Parent:WaitForChild("GymService"))
local YardService = require(script.Parent:WaitForChild("YardService"))

local DevService = require(script.Parent.DevService)

DataService.init()
StatService.init(DataService)
EconomyService.init(DataService)
ClimbService.init(DataService, StatService, EconomyService, world)
GymService.init(DataService, StatService, EconomyService, world, ClimbService)
YardService.init(DataService, StatService, EconomyService, world)

DevService.init(DataService, GymService, YardService, ClimbService)

-- Merge live runtime states into every StateUpdated / GetInitialState snapshot
DataService.setRuntimeProvider(function(player: Player)
	local gym = GymService.getRuntimeState(player)
	local yard = YardService.getRuntimeState(player)
	local climb = ClimbService.getRuntimeState(player)
	return {
		devTools = DevService.allowed(player),
		inGym = gym.inGym,
		gymTicketActive = gym.gymTicketActive,
		activeRoundStat = gym.activeRoundStat,
		yardActiveStat = yard.yardActiveStat,
		yardPausedForCheckIn = yard.yardPausedForCheckIn,
		yardSecondsUntilCheckIn = yard.yardSecondsUntilCheckIn,
		climbing = climb.active,
		climbMountainId = climb.mountainId,
	}
end)

-- Wire UI modal triggers from world ProximityPrompts
local uiModalEvent = Remotes.getEvent("UIModalTrigger")
world.gearShopPrompt.Triggered:Connect(function(player: Player)
	uiModalEvent:FireClient(player, "GearShop")
end)
for _, mWorld in ipairs(world.mountainOrder) do
	local mId = mWorld.config.id
	mWorld.routeCardPrompt.Triggered:Connect(function(player: Player)
		uiModalEvent:FireClient(player, "RouteCard", mId)
	end)
end

-- Initial state RemoteFunction (waits briefly if player profile is still loading)
local getInitialFn = Remotes.getFunction("GetInitialState")
getInitialFn.OnServerInvoke = function(player: Player)
	local deadline = os.clock() + 5.0
	while os.clock() < deadline do
		local snap = DataService.buildSnapshot(player)
		if snap then
			return snap
		end
		task.wait(0.05)
	end
	return DataService.buildSnapshot(player)
end

print("[CRUX] Server initialized successfully with Basecamp + 3 mountains.")
