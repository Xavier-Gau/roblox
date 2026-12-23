--!strict
-- Centralized RemoteEvent / RemoteFunction registry for CRUX.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FOLDER_NAME = "CruxRemotes"

local REMOTE_EVENTS = {
	"StateUpdated",
	"ToastNotification",
	"ClimbRequest",
	"ClimbStateUpdated",
	"BuyGymTicket",
	"GymRoundAction",
	"YardAction",
	"BuyGear",
	"DevAction",
	"UIModalTrigger",
}

local REMOTE_FUNCTIONS = {
	"GetInitialState",
}

local Remotes = {}

function Remotes.init(): Folder
	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	local folder: Folder
	if existing and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end

	for _, name in ipairs(REMOTE_EVENTS) do
		if not folder:FindFirstChild(name) then
			local ev = Instance.new("RemoteEvent")
			ev.Name = name
			ev.Parent = folder
		end
	end

	for _, name in ipairs(REMOTE_FUNCTIONS) do
		if not folder:FindFirstChild(name) then
			local fn = Instance.new("RemoteFunction")
			fn.Name = name
			fn.Parent = folder
		end
	end

	return folder
end

function Remotes.getFolder(): Folder
	return ReplicatedStorage:WaitForChild(FOLDER_NAME) :: Folder
end

function Remotes.getEvent(name: string): RemoteEvent
	local folder = Remotes.getFolder()
	return folder:WaitForChild(name) :: RemoteEvent
end

function Remotes.getFunction(name: string): RemoteFunction
	local folder = Remotes.getFolder()
	return folder:WaitForChild(name) :: RemoteFunction
end

return Remotes
