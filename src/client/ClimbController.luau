--!strict
-- Mobile-first climbing controller:
--  * Auto-snaps target reticle from thumbstick / WASD / Arrow direction onto next reachable hold
--  * Greys out holds beyond Reach (or Dyno holds beyond Jump)
--  * Supports direct tap/click on holds, on-screen GRAB / DYNO button, and Space / E
--  * Displays animated Timing Ring synced to Technique PerfectWindow for 50% stamina savings

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local GREY_OUT_COLOR = Color3.fromRGB(115, 118, 124)
local DISTANCE_EPSILON = 0.03
local RING_CYCLE_SECONDS = 1.0
local SWEET_PHASE = 0.38

local ClimbController = {}

local UIController: any = nil
local climbRequestEvent: RemoteEvent

local playerCaps = {
	reach = 6.2,
	jump = 7.25,
	staminaPool = 105,
	moveCost = 5.928,
	perfectWindow = 0.155,
	enduranceRecovery = 4.15,
}

local climbState: { [string]: any } = { active = false }
local snappedTarget: {
	holdId: string,
	part: BasePart,
	distance: number,
	isDyno: boolean,
	reachable: boolean,
}? = nil

local ringPhase = 1.0
local selectionBox: SelectionBox? = nil
local hookedHolds: { [Instance]: boolean } = {}

local function getTimingError(): number
	return math.abs(ringPhase - SWEET_PHASE) * RING_CYCLE_SECONDS
end

local function grabHold(holdId: string)
	if not climbState.active then
		return
	end
	climbRequestEvent:FireServer("GrabHold", {
		holdId = holdId,
		timingError = getTimingError(),
	})
end

local function grabSnapped()
	if not climbState.active or not snappedTarget then
		return
	end
	grabHold(snappedTarget.holdId)
end

local function dropOff()
	if not climbState.active then
		return
	end
	climbRequestEvent:FireServer("DropOff")
end

local function getHoldMap(mountainId: string): ({ [string]: BasePart }, BasePart?)
	local world = Workspace:FindFirstChild("CruxWorld")
	local mModel = world and world:FindFirstChild("Mountain_" .. mountainId)
	local holdsFolder = mModel and mModel:FindFirstChild("Holds")
	local map: { [string]: BasePart } = {}
	if holdsFolder then
		for _, child in ipairs(holdsFolder:GetChildren()) do
			if child:IsA("BasePart") then
				local hId = child:GetAttribute("HoldId")
				if type(hId) == "string" then
					map[hId] = child
				end
			end
		end
	end
	local mainWall = mModel and mModel:FindFirstChild("MainWall")
	return map, if mainWall and mainWall:IsA("BasePart") then mainWall else nil
end

local function restoreAllHoldColors()
	local world = Workspace:FindFirstChild("CruxWorld")
	if not world then
		return
	end
	for _, mModel in ipairs(world:GetChildren()) do
		local holdsFolder = mModel:FindFirstChild("Holds")
		if holdsFolder then
			for _, part in ipairs(holdsFolder:GetChildren()) do
				if part:IsA("BasePart") then
					local baseColor = part:GetAttribute("BaseColor")
					if typeof(baseColor) == "Color3" then
						part.Color = baseColor
					end
				end
			end
		end
	end
end

local function hookHoldClickDetectors()
	local world = Workspace:FindFirstChild("CruxWorld")
	if not world then
		return
	end
	for _, mModel in ipairs(world:GetChildren()) do
		local holdsFolder = mModel:FindFirstChild("Holds")
		if holdsFolder then
			for _, part in ipairs(holdsFolder:GetChildren()) do
				if part:IsA("BasePart") and not hookedHolds[part] then
					local cd = part:FindFirstChildOfClass("ClickDetector")
					if cd then
						hookedHolds[part] = true
						cd.MouseClick:Connect(function()
							local mId = part:GetAttribute("MountainId")
							local hId = part:GetAttribute("HoldId")
							if type(mId) ~= "string" or type(hId) ~= "string" then
								return
							end
							if climbState.active and climbState.mountainId == mId then
								grabHold(hId)
							elseif hId == "H_0" then
								climbRequestEvent:FireServer("StartClimb", { mountainId = mId })
							end
						end)
					end
				end
			end
		end
	end
end

local function getInputWallDirection(): Vector2
	local dx = 0
	local dy = 0

	if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then
		dy += 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then
		dy -= 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then
		dx -= 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then
		dx += 1
	end

	-- Mobile thumbstick / controller fallback from Humanoid.MoveDirection
	if dx == 0 and dy == 0 then
		local char = localPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local cam = Workspace.CurrentCamera
		if hum and cam and hum.MoveDirection.Magnitude > 0.08 then
			local move = hum.MoveDirection
			local rightDot = move:Dot(cam.CFrame.RightVector)
			local flatLook = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
			local lookDot = if flatLook.Magnitude > 0.01 then move:Dot(flatLook.Unit) else 0
			dx = rightDot
			dy = lookDot
		end
	end

	local vec = Vector2.new(dx, dy)
	if vec.Magnitude < 0.08 then
		return Vector2.new(0, 1) -- Default upward snap for easy one-tap mobile climbing
	end
	return vec.Unit
end

local function updateTargetAndHoldColors()
	if not climbState.active then
		snappedTarget = nil
		if selectionBox then
			selectionBox.Adornee = nil
		end
		return
	end

	local holdMap = getHoldMap(climbState.mountainId)
	local currentHold = holdMap[climbState.currentHoldId]
	if not currentHold then
		snappedTarget = nil
		return
	end

	local curPos = currentHold.Position
	local curOrder = (currentHold:GetAttribute("HoldOrder") :: number?) or 0
	local desiredDir = getInputWallDirection()
	local cam = Workspace.CurrentCamera
	local camRight = if cam then Vector3.new(cam.CFrame.RightVector.X, 0, cam.CFrame.RightVector.Z) else Vector3.xAxis
	if camRight.Magnitude > 0.01 then
		camRight = camRight.Unit
	else
		camRight = Vector3.xAxis
	end
	local desiredWorld = camRight * desiredDir.X + Vector3.yAxis * desiredDir.Y
	if desiredWorld.Magnitude > 0.01 then
		desiredWorld = desiredWorld.Unit
	else
		desiredWorld = Vector3.yAxis
	end

	local bestReachable: any = nil
	local bestReachScore = -1e9
	local bestFallback: any = nil
	local bestFallbackScore = -1e9

	for holdId, part in pairs(holdMap) do
		local baseColor = part:GetAttribute("BaseColor")
		local isDyno = part:GetAttribute("IsDyno") == true
		local delta3D = part.Position - curPos
		local dist = delta3D.Magnitude
		local maxDist = if isDyno then playerCaps.jump else playerCaps.reach
		local isReachable = (dist <= maxDist + DISTANCE_EPSILON)

		if holdId == climbState.currentHoldId then
			if typeof(baseColor) == "Color3" then
				part.Color = baseColor
			end
			continue
		end

		-- Grey out holds beyond Reach (or Dyno holds beyond Jump)
		if isReachable then
			if typeof(baseColor) == "Color3" then
				part.Color = baseColor
			end
		else
			part.Color = GREY_OUT_COLOR
		end

		local order = (part:GetAttribute("HoldOrder") :: number?) or 0
		if dist > 0.05 then
			local dir3D = delta3D.Unit
			local align = dir3D:Dot(desiredWorld)
			local progressBonus = if order > curOrder then 0.25 else -0.35
			local nearBonus = -dist * 0.08
			local score = align * 2.0 + progressBonus + nearBonus

			if dist <= 13.0 then
				if isReachable then
					if align > -0.15 and score > bestReachScore then
						bestReachScore = score
						bestReachable = {
							holdId = holdId,
							part = part,
							distance = dist,
							isDyno = isDyno,
							reachable = true,
						}
					end
				elseif align > 0.25 and score > bestFallbackScore then
					bestFallbackScore = score
					bestFallback = {
						holdId = holdId,
						part = part,
						distance = dist,
						isDyno = isDyno,
						reachable = false,
					}
				end
			end
		end
	end

	snappedTarget = bestReachable or bestFallback

	if selectionBox then
		if snappedTarget then
			selectionBox.Adornee = snappedTarget.part
			selectionBox.Color3 = if snappedTarget.reachable
				then (if snappedTarget.isDyno then Color3.fromRGB(255, 168, 52) else Color3.fromRGB(98, 248, 152))
				else Color3.fromRGB(160, 164, 172)
		else
			selectionBox.Adornee = nil
		end
	end
end

function ClimbController.updateSnapshot(snapshot: { [string]: any })
	if snapshot.capabilities then
		playerCaps = snapshot.capabilities
	end
end

function ClimbController.init(uiController: any)
	UIController = uiController
	climbRequestEvent = Remotes.getEvent("ClimbRequest")
	local climbStateEvent = Remotes.getEvent("ClimbStateUpdated")

	local box = Instance.new("SelectionBox")
	box.Name = "HoldReticle"
	box.LineThickness = 0.14
	box.SurfaceTransparency = 0.72
	box.Parent = Workspace
	selectionBox = box

	UIController.setClimbCallbacks(grabSnapped, dropOff)

	climbStateEvent.OnClientEvent:Connect(function(state: { [string]: any })
		local wasActive = climbState.active == true
		climbState = state

		if state.wasPerfect then
			UIController.showToast("PERFECT MOVE!", "50% less stamina used.", "success")
		end

		if not state.active and wasActive then
			snappedTarget = nil
			if selectionBox then
				selectionBox.Adornee = nil
			end
			restoreAllHoldColors()
			UIController.updateClimbHUD(state, nil)
			UIController.updateTimingRing(false, ringPhase, 0.15, false)
		elseif state.active then
			hookHoldClickDetectors()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or not climbState.active then
			return
		end
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.E then
			grabSnapped()
		elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Q then
			dropOff()
		end
	end)

	task.spawn(function()
		while true do
			hookHoldClickDetectors()
			task.wait(2.0)
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		if not climbState.active then
			return
		end
		ringPhase -= dt / RING_CYCLE_SECONDS
		if ringPhase < 0 then
			ringPhase += 1.0
		end
		updateTargetAndHoldColors()
		UIController.updateClimbHUD(climbState, snappedTarget)
		local perfectRatio = math.clamp(playerCaps.perfectWindow / RING_CYCLE_SECONDS, 0.12, 0.45)
		local isDyno = snappedTarget ~= nil and snappedTarget.isDyno
		UIController.updateTimingRing(true, ringPhase, perfectRatio, isDyno)
	end)
end

return ClimbController
