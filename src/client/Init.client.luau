--!strict
-- Client bootstrapper: initializes UI, climbing controls, Gym minigames, and state sync.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local UIController = require(script.Parent:WaitForChild("UIController"))
local ClimbController = require(script.Parent:WaitForChild("ClimbController"))
local GymMinigameController = require(script.Parent:WaitForChild("GymMinigameController"))

local DevPanel = require(script.Parent.DevPanel)

UIController.init()
ClimbController.init(UIController)
GymMinigameController.init()

local stateUpdatedEvent = Remotes.getEvent("StateUpdated")
local toastEvent = Remotes.getEvent("ToastNotification")
local uiModalEvent = Remotes.getEvent("UIModalTrigger")

local function applySnapshot(snapshot: any)
	if type(snapshot) ~= "table" then
		return
	end
	if snapshot.runtime and snapshot.runtime.devTools then DevPanel.init() end
	UIController.updateState(snapshot)
	ClimbController.updateSnapshot(snapshot)
end

stateUpdatedEvent.OnClientEvent:Connect(applySnapshot)

toastEvent.OnClientEvent:Connect(function(payload: any)
	if type(payload) == "table" then
		UIController.showToast(payload.title or "CRUX", payload.message or "", payload.kind)
	end
end)

uiModalEvent.OnClientEvent:Connect(function(modalName: any, arg: any)
	if type(modalName) == "string" then
		UIController.openModal(modalName, arg)
	end
end)

-- Fetch initial snapshot from server
task.spawn(function()
	local getInitialFn = Remotes.getFunction("GetInitialState")
	local ok, snap = pcall(function()
		return getInitialFn:InvokeServer()
	end)
	if ok and snap then
		applySnapshot(snap)
	end
end)

print("[CRUX] Client initialized.")
