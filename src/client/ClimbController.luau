--!strict
-- Strict-input climbing controller:
--  * Classifies the required next hold(s) relative to the climber's perspective (LEFT / UP / RIGHT)
--  * Displays exact floating 3D keycap prompt ([A / <-], [W / ^], [D / ->]) on the next hold
--  * Strictly validates InputObject.KeyCode & mobile directional buttons — wrong inputs NEVER advance,
--    play an error buzz, flash red, break combo, and trigger a small stamina penalty on the server
--  * Keeps Reach grey-out, direct hold tap/click, and animated Technique Perfect Timing Ring intact

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InputValidator = require(Shared:WaitForChild("InputValidator"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local GREY_OUT_COLOR = Color3.fromRGB(115, 118, 124)
local DISTANCE_EPSILON = 0.03
local RING_CYCLE_SECONDS = 1.0
local SWEET_PHASE = 0.38

local Gym = require(script.Parent:WaitForChild("GymMinigameController"))
local playingBurst = false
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

type CandidateHold = {
	holdId: string,
	part: BasePart,
	distance: number,
	isDyno: boolean,
	reachable: boolean,
	direction: InputValidator.Direction,
	order: number,
}

local climbState: { [string]: any } = { active = false }
local candidateByDir: { [InputValidator.Direction]: CandidateHold } = {}
local primaryTarget: CandidateHold? = nil
local climbCombo = 0
local mistakeFlashUntil = 0

local ringPhase = 1.0
local selectionBox: SelectionBox? = nil
local promptBillboard: BillboardGui? = nil
local promptLabel: TextLabel? = nil
local hookedHolds: { [Instance]: boolean } = {}

local function playBuzz()
	local s = Instance.new("Sound")
	s.SoundId = "rbxasset://sounds/button.wav"
	s.PlaybackSpeed = 0.55
	s.Volume = 0.45
	s.Parent = SoundService
	s:Play()
	task.delay(1.0, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

local function getTimingError(): number
	return math.abs(ringPhase - SWEET_PHASE) * RING_CYCLE_SECONDS
end

local function getRequiredText(): string
	local parts: { string } = {}
	for _, dir in ipairs({ "LEFT", "UP", "RIGHT", "DOWN" } :: { InputValidator.Direction }) do
		if candidateByDir[dir] then
			table.insert(parts, InputValidator.getDirectionPromptLabel(dir))
		end
	end
	if #parts == 0 then
		return "WAIT"
	end
	return table.concat(parts, " or ")
end

local function triggerMistake(customReason: string?)
	if not climbState.active or playingBurst then
		return
	end
	climbCombo = 0
	mistakeFlashUntil = os.clock() + 0.48
	playBuzz()

	local expected = customReason or ("Need " .. getRequiredText())
	UIController.flashClimbMistake(expected)
	climbRequestEvent:FireServer("Mistake")
end

local function grabCandidate(cand: CandidateHold)
	if not climbState.active or playingBurst then
		return
	end
	if not cand.reachable then
		playBuzz()
		mistakeFlashUntil = os.clock() + 0.45
		local statNeed = if cand.isDyno then "Jump" else "Reach"
		UIController.flashClimbMistake(string.format("OUT OF RANGE (train %s)", statNeed))
		return
	end
	climbRequestEvent:FireServer("BeginHold", {holdId = cand.holdId, timingError = getTimingError()})
end

local function onDirectionalInput(pressedDir: string)
	if not climbState.active or playingBurst then
		return
	end
	local status, matchedDir = InputValidator.validateDirectionToken(pressedDir, candidateByDir)
	if status == "match" and matchedDir and candidateByDir[matchedDir] then
		grabCandidate(candidateByDir[matchedDir])
	else
		triggerMistake("Wrong direction! Need " .. getRequiredText())
	end
end

local function dropOff()
	if not climbState.active then
		return
	end
	climbCombo = 0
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
							if playingBurst then return end
							if climbState.active and climbState.mountainId == mId then
								-- Strictly require clicking a valid next-step candidate hold
								for _, cand in pairs(candidateByDir) do
									if cand.holdId == hId then
										grabCandidate(cand)
										return
									end
								end
								triggerMistake("Wrong hold! Tap " .. getRequiredText())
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

local function ensurePromptBillboard()
	if promptBillboard and promptBillboard.Parent then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "ClimbKeyPrompt"
	bb.Size = UDim2.new(0, 150, 0, 38)
	bb.StudsOffset = Vector3.new(0, 2.3, 0)
	bb.AlwaysOnTop = true
	bb.Enabled = false
	bb.Parent = Workspace

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 22, 32)
	lbl.BackgroundTransparency = 0.12
	lbl.TextColor3 = Color3.fromRGB(112, 248, 162)
	lbl.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	lbl.TextSize = 15
	lbl.TextStrokeTransparency = 0.35
	lbl.Parent = bb

	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = lbl

	local s = Instance.new("UIStroke")
	s.Color = Color3.fromRGB(112, 248, 162)
	s.Thickness = 2
	s.Parent = lbl

	promptBillboard = bb
	promptLabel = lbl
end

local function updateCandidatesAndColors()
	table.clear(candidateByDir)
	primaryTarget = nil

	if not climbState.active then
		if selectionBox then
			selectionBox.Adornee = nil
		end
		if promptBillboard then
			promptBillboard.Enabled = false
			promptBillboard.Adornee = nil
		end
		return
	end

	local holdMap, mainWall = getHoldMap(climbState.mountainId)
	local currentHold = holdMap[climbState.currentHoldId]
	if not currentHold then
		return
	end

	local curPos = currentHold.Position
	local curOrder = (currentHold:GetAttribute("HoldOrder") :: number?) or 0
	-- MainWall's front faces Basecamp; the climber faces into MainWall, so screen-right = -MainWall.RightVector
	local climberRight = if mainWall then -mainWall.CFrame.RightVector else Vector3.xAxis

	local nextOrderHolds: { CandidateHold } = {}
	local fallbackAhead: CandidateHold? = nil

	for holdId, part in pairs(holdMap) do
		local baseColor = part:GetAttribute("BaseColor")
		local isDyno = part:GetAttribute("IsDyno") == true
		local delta = part.Position - curPos
		local dist = delta.Magnitude
		local maxDist = if isDyno then playerCaps.jump else playerCaps.reach
		local isReachable = (dist <= maxDist + DISTANCE_EPSILON)

		if holdId == climbState.currentHoldId then
			if typeof(baseColor) == "Color3" then
				part.Color = baseColor
			end
			continue
		end

		if isReachable then
			if typeof(baseColor) == "Color3" then
				part.Color = baseColor
			end
		else
			part.Color = GREY_OUT_COLOR
		end

		local order = (part:GetAttribute("HoldOrder") :: number?) or 0
		if order > curOrder and dist <= 13.0 then
			local dir = InputValidator.classifyClimbOffset(delta:Dot(climberRight), delta.Y)
			local cand: CandidateHold = {
				holdId = holdId,
				part = part,
				distance = dist,
				isDyno = isDyno,
				reachable = isReachable,
				direction = dir,
				order = order,
			}
			if order == curOrder + 1 then
				table.insert(nextOrderHolds, cand)
			elseif not fallbackAhead or order < fallbackAhead.order or (order == fallbackAhead.order and dist < fallbackAhead.distance) then
				fallbackAhead = cand
			end
		end
	end

	if #nextOrderHolds == 0 and fallbackAhead then
		table.insert(nextOrderHolds, fallbackAhead)
	end

	for _, cand in ipairs(nextOrderHolds) do
		local existing = candidateByDir[cand.direction]
		-- Prefer non-alternate main-line hold or reachable hold if two share the same direction
		if not existing or (cand.reachable and not existing.reachable) or (cand.distance < existing.distance and cand.reachable == existing.reachable) then
			candidateByDir[cand.direction] = cand
		end
	end

	-- Pick primary displayed target (prefer reachable main-line)
	for _, dir in ipairs({ "UP", "LEFT", "RIGHT", "DOWN" } :: { InputValidator.Direction }) do
		local cand = candidateByDir[dir]
		if cand and (not primaryTarget or (cand.reachable and not primaryTarget.reachable)) then
			primaryTarget = cand
		end
	end

	local flashingRed = os.clock() < mistakeFlashUntil
	if selectionBox then
		if primaryTarget then
			selectionBox.Adornee = primaryTarget.part
			selectionBox.Color3 = if flashingRed
				then Color3.fromRGB(248, 68, 68)
				elseif primaryTarget.reachable then (if primaryTarget.isDyno then Color3.fromRGB(255, 168, 52) else Color3.fromRGB(98, 248, 152))
				else Color3.fromRGB(160, 164, 172)
		else
			selectionBox.Adornee = nil
		end
	end

	ensurePromptBillboard()
	if promptBillboard and promptLabel then
		if primaryTarget then
			promptBillboard.Adornee = primaryTarget.part
			promptBillboard.Enabled = true
			local txt = InputValidator.getDirectionPromptLabel(primaryTarget.direction)
			if primaryTarget.isDyno then
				txt = "DYNO " .. txt
			end
			promptLabel.Text = if flashingRed then ("✗ " .. txt) else txt
			local accent = if flashingRed
				then Color3.fromRGB(248, 72, 72)
				elseif primaryTarget.isDyno then Color3.fromRGB(255, 178, 58)
				else Color3.fromRGB(112, 248, 162)
			promptLabel.TextColor3 = accent
			local stroke = promptLabel:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = accent
			end
		else
			promptBillboard.Enabled = false
			promptBillboard.Adornee = nil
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

	UIController.setClimbCallbacks(onDirectionalInput, dropOff)

	climbStateEvent.OnClientEvent:Connect(function(state: { [string]: any })
		local wasActive = climbState.active == true
		climbState = state
		if not state.active or state.slipped or state.moved then
			Gym.stopBurst()
			playingBurst = false
		end
		if state.burst then
			local challenge = state.burst
			local holds = getHoldMap(state.mountainId)
			local target = holds[challenge.holdId]
			local origin = holds[state.currentHoldId]
			local mountain = target and target:FindFirstAncestorOfClass("Model")
			if origin and target and mountain then
				playingBurst = true
				Gym.startBurst(challenge, mountain, {
					origin = origin, target = target, exit = dropOff,
					done = function(score)
						playingBurst = false
						climbRequestEvent:FireServer("FinishHold", {
							id = challenge.id, holdId = challenge.holdId, score = score,
						})
					end,
				})
			end
		end

		if state.moved then
			climbCombo += 1
		elseif state.mistake or state.slipped then
			climbCombo = 0
		end

		if state.wasPerfect then
			UIController.showToast("PERFECT MOVE!", "50% less stamina used.", "success")
		end

		if not state.active and wasActive then
			climbCombo = 0
			table.clear(candidateByDir)
			primaryTarget = nil
			if selectionBox then
				selectionBox.Adornee = nil
			end
			if promptBillboard then
				promptBillboard.Enabled = false
				promptBillboard.Adornee = nil
			end
			restoreAllHoldColors()
			UIController.updateClimbHUD(state, nil, {})
			UIController.updateTimingRing(false, ringPhase, 0.15, false)
		elseif state.active then
			hookHoldClickDetectors()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject)
		if not climbState.active or playingBurst then
			return
		end
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		if input.KeyCode == Enum.KeyCode.Backspace then
			dropOff()
			return
		end

		-- Strict key validation: wrong keys (including Space, E, wrong arrows) trigger a Mistake!
		local result, matchedDir = InputValidator.validateMultiDirectionKey(input.KeyCode.Name, candidateByDir)
		if result == "ignore" then
			return
		elseif result == "match" and matchedDir and candidateByDir[matchedDir] then
			grabCandidate(candidateByDir[matchedDir])
		else
			triggerMistake("Wrong key! Press " .. getRequiredText())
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
		if playingBurst then
			if promptBillboard then promptBillboard.Enabled = false end
			UIController.updateClimbHUD({active = false}, nil, {})
			UIController.updateTimingRing(false, ringPhase, 0.15, false)
			return
		end
		updateCandidatesAndColors()
		UIController.updateClimbHUD(climbState, primaryTarget, candidateByDir)
		local perfectRatio = math.clamp(playerCaps.perfectWindow / RING_CYCLE_SECONDS, 0.12, 0.45)
		local isDyno = primaryTarget ~= nil and primaryTarget.isDyno
		UIController.updateTimingRing(true, ringPhase, perfectRatio, isDyno)
	end)
end

return ClimbController
