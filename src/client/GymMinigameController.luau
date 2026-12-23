--!strict
-- Tactile 3D interactive Gym training controller for all 5 stations:
--  1. Campus Board (Reach): tap glowing 3D rungs directly or use W/A/D/Arrows/Space
--  2. Dyno Pads (Jump): hold to charge 3D parabolic launch arc, release in sweet spot
--  3. Hangboard (Grip): hold tension through shrinking 3D rings, release on green Shake Out windows
--  4. Slab Route (Technique): beat-sync shrinking 3D rhythm rings directly over the next hold
--  5. Traverse Wall (Endurance): alternate rapid Sprint taps and steady Breathe/Recover Rest Jugs
--
-- Keeps full server-authoritative round validation, 45s duration, and XP payout intact.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local GymTiers = require(Config:WaitForChild("GymTiers"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local GymMinigameController = {}

-- Minimal non-intrusive HUD elements (90%+ of screen shows the lit 3D gym!)
local screenGui: ScreenGui
local topBar: Frame
local titleLbl: TextLabel
local timerLbl: TextLabel
local timerFill: Frame
local comboLbl: TextLabel
local xpLbl: TextLabel
local bottomHint: Frame
local hintLbl: TextLabel
local phaseBadge: TextLabel
local meterCard: Frame
local meterLabel: TextLabel
local meterFill: Frame
local meterSweet: Frame

-- Active round state
local activeRoundId: string? = nil
local activeStat: Stats.StatId? = nil
local activeStationModel: Model? = nil
local activeDuration = 45
local activeTargetScore = 20
local startTime = 0
local currentScore = 0
local combo = 0
local finishedSent = false

-- Visual / camera state
local baseCameraCF: CFrame? = nil
local currentShake = 0
local savedCameraType: Enum.CameraType? = nil
local savedCameraSubject: Instance? = nil
local activeTween: Tween? = nil
local cameraConn: RBXScriptConnection? = nil
local gameplayConn: RBXScriptConnection? = nil
local inputBeganConn: RBXScriptConnection? = nil
local inputEndedConn: RBXScriptConnection? = nil
local isHoldingInput = false

-- Temporary 3D overlays for instant cleanup on end/cancel
local tempInstances: { Instance } = {}
local modifiedParts: { { part: BasePart, color: Color3, material: Enum.Material, transparency: number } } = {}
local hiddenArcDots: { BasePart } = {}

local function makeCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function makeStroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
end

local function registerTemp(inst: Instance)
	table.insert(tempInstances, inst)
end

local function recordPartOriginal(part: BasePart)
	for _, entry in ipairs(modifiedParts) do
		if entry.part == part then
			return
		end
	end
	table.insert(modifiedParts, {
		part = part,
		color = part.Color,
		material = part.Material,
		transparency = part.Transparency,
	})
end

local function clearRoundVisuals()
	if activeTween then
		activeTween:Cancel()
		activeTween = nil
	end
	if gameplayConn then
		gameplayConn:Disconnect()
		gameplayConn = nil
	end
	if cameraConn then
		cameraConn:Disconnect()
		cameraConn = nil
	end
	if inputBeganConn then
		inputBeganConn:Disconnect()
		inputBeganConn = nil
	end
	if inputEndedConn then
		inputEndedConn:Disconnect()
		inputEndedConn = nil
	end
	isHoldingInput = false

	for _, inst in ipairs(tempInstances) do
		if inst.Parent then
			inst:Destroy()
		end
	end
	table.clear(tempInstances)

	for _, entry in ipairs(modifiedParts) do
		if entry.part and entry.part.Parent then
			entry.part.Color = entry.color
			entry.part.Material = entry.material
			entry.part.Transparency = entry.transparency
		end
	end
	table.clear(modifiedParts)

	for _, dot in ipairs(hiddenArcDots) do
		if dot and dot.Parent then
			dot.Transparency = 1
		end
	end
	table.clear(hiddenArcDots)
end

local function restoreCameraAndPrompts()
	ProximityPromptService.Enabled = true
	local cam = Workspace.CurrentCamera
	if cam then
		cam.CameraType = savedCameraType or Enum.CameraType.Custom
		if savedCameraSubject then
			cam.CameraSubject = savedCameraSubject
		else
			local char = localPlayer.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum then
				cam.CameraSubject = hum
			end
		end
	end
	savedCameraType = nil
	savedCameraSubject = nil
	baseCameraCF = nil
	currentShake = 0
end

local function getCharacterRoot(): BasePart?
	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return if hrp and hrp:IsA("BasePart") then hrp else nil
end

local function tweenCharacterTo(targetCF: CFrame, duration: number, style: Enum.EasingStyle?)
	local hrp = getCharacterRoot()
	if not hrp then
		return
	end
	local tween = TweenService:Create(
		hrp,
		TweenInfo.new(duration, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = targetCF }
	)
	tween:Play()
end

-- Juice: SFX via built-in local Studio sound assets
local function playSfx(kind: string, comboCount: number?)
	local s = Instance.new("Sound")
	s.Volume = 0.38
	if kind == "hit" then
		s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		s.PlaybackSpeed = math.clamp(0.95 + (comboCount or 0) * 0.055, 0.9, 1.75)
	elseif kind == "perfect" then
		s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		s.PlaybackSpeed = math.clamp(1.22 + (comboCount or 0) * 0.05, 1.2, 2.0)
		s.Volume = 0.45
	elseif kind == "jump" then
		s.SoundId = "rbxasset://sounds/action_jump.mp3"
		s.Volume = 0.42
	elseif kind == "land" then
		s.SoundId = "rbxasset://sounds/action_jump_land.mp3"
		s.Volume = 0.45
	elseif kind == "miss" then
		s.SoundId = "rbxasset://sounds/button.wav"
		s.PlaybackSpeed = 0.65
		s.Volume = 0.32
	else
		s.SoundId = "rbxasset://sounds/button.wav"
	end
	s.Parent = SoundService
	s:Play()
	task.delay(1.8, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

-- Juice: chalk-puff particle burst in 3D space
local function emitChalkPuff(worldPos: Vector3, count: number?)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.4, 0.4, 0.4)
	anchor.CFrame = CFrame.new(worldPos)
	anchor.Parent = Workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(Color3.fromRGB(252, 252, 250))
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.6, 1.35),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	emitter.Lifetime = NumberRange.new(0.35, 0.72)
	emitter.Speed = NumberRange.new(2.2, 6.5)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 3.2
	emitter.Rate = 0
	emitter.Parent = anchor

	emitter:Emit(count or 14)
	task.delay(1.0, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

-- Juice: upward-floating 3D +XP / PERFECT / COMBO popup
local function spawnFloatingPopup(worldPos: Vector3, text: string, color: Color3)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(worldPos + Vector3.new(0, 1.1, 0))
	anchor.Parent = Workspace

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 200, 0, 44)
	bb.AlwaysOnTop = true
	bb.Adornee = anchor
	bb.Parent = anchor

	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.Text = text
	lbl.TextColor3 = color
	lbl.TextStrokeTransparency = 0.25
	lbl.TextScaled = true
	lbl.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	lbl.Parent = bb

	local rise = TweenService:Create(anchor, TweenInfo.new(0.82, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = CFrame.new(worldPos + Vector3.new(0, 3.8, 0)),
	})
	local fade = TweenService:Create(lbl, TweenInfo.new(0.82, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	rise:Play()
	fade:Play()

	task.delay(0.9, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

local function addCameraShake(amount: number)
	currentShake = math.min(0.9, currentShake + amount)
end

local function createHoldHighlight(adornee: BasePart, fillColor: Color3, outlineColor: Color3): Highlight
	local h = Instance.new("Highlight")
	h.Adornee = adornee
	h.FillColor = fillColor
	h.FillTransparency = 0.35
	h.OutlineColor = outlineColor
	h.OutlineTransparency = 0.05
	h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	h.Parent = adornee
	registerTemp(h)
	return h
end

local function create3DRingBillboard(adornee: BasePart, ringColor: Color3, sweetColor: Color3, labelText: string): (BillboardGui, Frame, Frame, TextLabel)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 140, 0, 140)
	bb.AlwaysOnTop = true
	bb.Adornee = adornee
	bb.StudsOffset = Vector3.new(0, 0.2, 0)
	bb.Parent = adornee
	registerTemp(bb)

	local sweet = Instance.new("Frame")
	sweet.Size = UDim2.new(0, 56, 0, 56)
	sweet.AnchorPoint = Vector2.new(0.5, 0.5)
	sweet.Position = UDim2.fromScale(0.5, 0.5)
	sweet.BackgroundTransparency = 1
	sweet.Parent = bb
	makeCorner(sweet, 999)
	makeStroke(sweet, sweetColor, 4)

	local moving = Instance.new("Frame")
	moving.Size = UDim2.new(0, 124, 0, 124)
	moving.AnchorPoint = Vector2.new(0.5, 0.5)
	moving.Position = UDim2.fromScale(0.5, 0.5)
	moving.BackgroundTransparency = 1
	moving.Parent = bb
	makeCorner(moving, 999)
	makeStroke(moving, ringColor, 3.5)

	local badge = Instance.new("TextLabel")
	badge.Size = UDim2.new(1, 0, 0, 22)
	badge.Position = UDim2.new(0, 0, 1, -20)
	badge.BackgroundTransparency = 1
	badge.Text = labelText
	badge.TextColor3 = Color3.fromRGB(255, 255, 255)
	badge.TextStrokeTransparency = 0.2
	badge.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	badge.TextSize = 14
	badge.Parent = bb

	return bb, moving, sweet, badge
end

local function updateTopHUD(elapsed: number)
	local rem = math.max(0, activeDuration - elapsed)
	timerLbl.Text = string.format("%.1fs", rem)
	timerFill.Size = UDim2.new(math.clamp(rem / math.max(1, activeDuration), 0, 1), 0, 1, 0)

	local norm = math.clamp(currentScore / math.max(1, activeTargetScore), 0, 1)
	local projXP, perf = GymTiers.calculateRoundXP(norm)
	xpLbl.Text = string.format("+%d XP (%.2fx)", projXP, perf)

	if combo >= 2 then
		comboLbl.Visible = true
		comboLbl.Text = string.format("COMBO ×%d", combo)
	else
		comboLbl.Visible = false
	end
end

local function finishRound()
	if not activeRoundId or finishedSent then
		return
	end
	finishedSent = true
	local rId = activeRoundId
	local finalScore = currentScore
	clearRoundVisuals()
	hintLbl.Text = "Banking training XP..."
	Remotes.getEvent("GymRoundAction"):FireServer("Finish", {
		roundId = rId,
		score = finalScore,
	})
end

local function didClickTargetPart(screenPos: Vector2, targetPart: BasePart, pixelRadius: number): boolean
	local cam = Workspace.CurrentCamera
	if not cam then
		return false
	end
	local ray = cam:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { targetPart }
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 120, params)
	if hit and hit.Instance == targetPart then
		return true
	end
	-- Forgiving mobile/touch viewport proximity fallback
	local proj, onScreen = cam:WorldToViewportPoint(targetPart.Position)
	if onScreen then
		local distPx = (Vector2.new(proj.X, proj.Y) - screenPos).Magnitude
		if distPx <= pixelRadius then
			return true
		end
	end
	return false
end

local function startCameraFollow(stationModel: Model)
	local cam = Workspace.CurrentCamera
	local camAnchor = stationModel:FindFirstChild("CameraAnchor")
	if not cam or not camAnchor or not camAnchor:IsA("BasePart") then
		return
	end

	savedCameraType = cam.CameraType
	savedCameraSubject = cam.CameraSubject
	baseCameraCF = camAnchor.CFrame
	cam.CameraType = Enum.CameraType.Scriptable

	activeTween = TweenService:Create(
		cam,
		TweenInfo.new(0.55, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
		{ CFrame = camAnchor.CFrame }
	)
	activeTween:Play()

	cameraConn = RunService.RenderStepped:Connect(function(dt)
		if currentShake > 0.005 and baseCameraCF then
			local sx = (math.random() - 0.5) * 2 * currentShake
			local sy = (math.random() - 0.5) * 2 * currentShake
			cam.CFrame = baseCameraCF * CFrame.new(sx, sy, 0) * CFrame.Angles(sy * 0.025, sx * 0.025, 0)
			currentShake = math.max(0, currentShake - dt * 3.2)
		elseif activeTween == nil and baseCameraCF then
			cam.CFrame = baseCameraCF
		end
	end)
	if activeTween then
		activeTween.Completed:Connect(function()
			activeTween = nil
		end)
	end
end

local function getOrderedNodes(stationModel: Model, prefix: string): { BasePart }
	local folder = stationModel:FindFirstChild("InteractiveNodes")
	local list: { BasePart } = {}
	if not folder then
		return list
	end
	for _, c in ipairs(folder:GetChildren()) do
		if c:IsA("BasePart") and string.sub(c.Name, 1, #prefix) == prefix then
			table.insert(list, c)
		end
	end
	table.sort(list, function(a, b)
		local ia = (a:GetAttribute("NodeIndex") :: number?) or (a:GetAttribute("ArcIndex") :: number?) or 0
		local ib = (b:GetAttribute("NodeIndex") :: number?) or (b:GetAttribute("ArcIndex") :: number?) or 0
		return ia < ib
	end)
	return list
end

-- =========================================================================
-- 1. CAMPUS BOARD (Reach): click/tap glowing 3D wooden rungs or A/W/D/Space
-- =========================================================================
local function runCampusBoard(stationModel: Model)
	local rungs = getOrderedNodes(stationModel, "Rung_")
	if #rungs < 2 then
		return
	end
	meterCard.Visible = false
	phaseBadge.Visible = true
	hintLbl.Text = "Click/Tap the glowing 3D rung (or press A / D / W / Space) before the ring closes!"

	for _, r in ipairs(rungs) do
		recordPartOriginal(r)
	end

	local curIdx = 1
	local nextIdx = 2
	local windowTotal = 2.0
	local windowLeft = windowTotal
	local highlight: Highlight? = nil
	local ringGui: BillboardGui? = nil
	local movingRing: Frame? = nil

	local function getRequiredDir(fromPart: BasePart, toPart: BasePart): string
		local fx = (fromPart:GetAttribute("LocalX") :: number?) or 0
		local tx = (toPart:GetAttribute("LocalX") :: number?) or 0
		if tx < fx - 0.8 then
			return "LEFT [A]"
		elseif tx > fx + 0.8 then
			return "RIGHT [D]"
		end
		return "UP [W]"
	end

	local function clearTargetDecor()
		if highlight then
			highlight:Destroy()
			highlight = nil
		end
		if ringGui then
			ringGui:Destroy()
			ringGui = nil
		end
		movingRing = nil
	end

	local function pickNextTarget()
		clearTargetDecor()
		if curIdx >= #rungs then
			curIdx = 1
			local first = rungs[1]
			tweenCharacterTo(first.CFrame * CFrame.new(0, -1.6, -1.55) * CFrame.Angles(0, math.pi, 0), 0.25)
		end
		local step = if math.random() < 0.35 and curIdx + 2 <= #rungs then 2 else 1
		nextIdx = math.min(#rungs, curIdx + step)

		local target = rungs[nextIdx]
		target.Color = Color3.fromRGB(74, 214, 255)
		target.Material = Enum.Material.Neon
		highlight = createHoldHighlight(target, Color3.fromRGB(74, 214, 255), Color3.fromRGB(255, 255, 255))

		local dirLabel = getRequiredDir(rungs[curIdx], target)
		phaseBadge.Text = "NEXT: " .. dirLabel
		phaseBadge.TextColor3 = Color3.fromRGB(108, 224, 255)

		local bb, mv = create3DRingBillboard(target, Color3.fromRGB(74, 214, 255), Color3.fromRGB(255, 255, 255), dirLabel)
		ringGui = bb
		movingRing = mv
		windowTotal = math.max(1.15, 2.0 - math.min(combo, 10) * 0.06)
		windowLeft = windowTotal
	end

	local function commitGrab()
		if finishedSent then
			return
		end
		local prev = rungs[curIdx]
		local target = rungs[nextIdx]
		prev.Color = (prev:GetAttribute("BaseColor") :: Color3?) or prev.Color
		prev.Material = Enum.Material.Wood

		local ratio = windowLeft / windowTotal
		local gain = if ratio >= 0.35 then 1.2 else 0.85
		combo += 1
		currentScore += gain
		curIdx = nextIdx

		tweenCharacterTo(target.CFrame * CFrame.new(0, -1.55, -1.55) * CFrame.Angles(0, math.pi, 0), 0.16)
		emitChalkPuff(target.Position, 16)
		addCameraShake(if ratio >= 0.35 then 0.22 else 0.12)
		playSfx(if ratio >= 0.35 then "perfect" else "hit", combo)
		spawnFloatingPopup(
			target.Position,
			if ratio >= 0.35 then string.format("SNAP! ×%d", combo) else "REACH!",
			if ratio >= 0.35 then Color3.fromRGB(108, 232, 255) else Color3.fromRGB(255, 236, 128)
		)
		pickNextTarget()
	end

	-- Mount cleanly at Rung_1
	tweenCharacterTo(rungs[1].CFrame * CFrame.new(0, -1.55, -1.55) * CFrame.Angles(0, math.pi, 0), 0.2)
	pickNextTarget()

	inputBeganConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or finishedSent then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			local target = rungs[nextIdx]
			if didClickTargetPart(Vector2.new(input.Position.X, input.Position.Y), target, 92) then
				commitGrab()
			else
				combo = 0
				playSfx("miss")
			end
		elseif input.KeyCode == Enum.KeyCode.W or input.KeyCode == Enum.KeyCode.A or input.KeyCode == Enum.KeyCode.D
			or input.KeyCode == Enum.KeyCode.Up or input.KeyCode == Enum.KeyCode.Left or input.KeyCode == Enum.KeyCode.Right
			or input.KeyCode == Enum.KeyCode.Space then
			commitGrab()
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		windowLeft -= dt
		if movingRing then
			local frac = math.clamp(windowLeft / windowTotal, 0, 1)
			local px = math.floor(42 + frac * 86)
			movingRing.Size = UDim2.new(0, px, 0, px)
		end
		if windowLeft <= 0 then
			combo = 0
			playSfx("miss")
			spawnFloatingPopup(rungs[nextIdx].Position, "MISSED!", Color3.fromRGB(255, 118, 118))
			rungs[nextIdx].Color = (rungs[nextIdx]:GetAttribute("BaseColor") :: Color3?) or rungs[nextIdx].Color
			rungs[nextIdx].Material = Enum.Material.Wood
			pickNextTarget()
		end
	end)
end

-- =========================================================================
-- 2. DYNO PADS (Jump): hold to charge 3D parabolic arc, release in sweet spot
-- =========================================================================
local function runDynoPads(stationModel: Model)
	local targets = getOrderedNodes(stationModel, "Target_")
	local dots = getOrderedNodes(stationModel, "ArcDot_")
	local mountAnchor = stationModel:FindFirstChild("MountAnchor")
	if #targets == 0 or not mountAnchor or not mountAnchor:IsA("BasePart") then
		return
	end

	for _, d in ipairs(dots) do
		table.insert(hiddenArcDots, d)
		recordPartOriginal(d)
	end
	for _, t in ipairs(targets) do
		recordPartOriginal(t)
	end

	meterCard.Visible = true
	meterLabel.Text = "DYNO POWER ARC"
	meterSweet.Visible = true
	meterSweet.Position = UDim2.new(0.70, 0, 0, 0)
	meterSweet.Size = UDim2.new(0.20, 0, 1, 0)
	phaseBadge.Visible = true
	hintLbl.Text = "HOLD Mouse / Touch / Space to charge the 3D arc — RELEASE in the gold zone to launch!"

	local startCF = mountAnchor.CFrame
	local targetIdx = 2
	local charge = 0
	local charging = false
	local launching = false
	local highlight: Highlight? = nil

	local function selectTarget()
		if highlight then
			highlight:Destroy()
			highlight = nil
		end
		targetIdx = math.random(1, #targets)
		local tgt = targets[targetIdx]
		highlight = createHoldHighlight(tgt, Color3.fromRGB(255, 174, 52), Color3.fromRGB(255, 255, 255))
		phaseBadge.Text = "HOLD TO CHARGE"
		phaseBadge.TextColor3 = Color3.fromRGB(255, 206, 92)
		for _, d in ipairs(dots) do
			d.Transparency = 1
		end
	end

	local function updateArcDots(power: number)
		local p0 = startCF.Position
		local tgtPos = targets[targetIdx].Position
		local maxReach = math.clamp(power / 0.80, 0.1, 1.22)
		local p2 = p0:Lerp(tgtPos, maxReach)
		local apexY = math.max(p0.Y, p2.Y) + 3.2 * maxReach
		local ctrl = (p0 + p2) * 0.5
		ctrl = Vector3.new(ctrl.X, apexY, ctrl.Z)

		local inSweet = power >= 0.70 and power <= 0.90
		local dotCol = if inSweet then Color3.fromRGB(98, 248, 148) elseif power > 0.90 then Color3.fromRGB(255, 92, 86) else Color3.fromRGB(255, 208, 72)

		for i, dot in ipairs(dots) do
			local t = i / (#dots + 1)
			local u = 1 - t
			local pos = (u * u) * p0 + (2 * u * t) * ctrl + (t * t) * p2
			dot.CFrame = CFrame.new(pos)
			dot.Color = dotCol
			dot.Transparency = if power > 0.03 then 0.15 else 1
		end
	end

	local function releaseLaunch()
		if launching or finishedSent then
			return
		end
		launching = true
		charging = false
		local pwr = charge
		charge = 0

		local tgt = targets[targetIdx]
		local p0 = startCF.Position
		local stuckPerfect = pwr >= 0.70 and pwr <= 0.90
		local stuckGood = (not stuckPerfect) and pwr >= 0.56 and pwr <= 0.98
		local travelFrac = if stuckPerfect then 1.0 elseif stuckGood then 0.92 else math.clamp(pwr / 0.80, 0.25, 1.15)
		local destPos = p0:Lerp(tgt.Position, travelFrac)
		local hrp = getCharacterRoot()
		playSfx("jump")

		task.spawn(function()
			local dur = 0.34
			local tStart = os.clock()
			local apex = math.max(p0.Y, destPos.Y) + 3.4
			local ctrl = Vector3.new((p0.X + destPos.X) * 0.5, apex, (p0.Z + destPos.Z) * 0.5)
			while os.clock() - tStart < dur and not finishedSent do
				local a = math.clamp((os.clock() - tStart) / dur, 0, 1)
				local u = 1 - a
				local pos = (u * u) * p0 + (2 * u * a) * ctrl + (a * a) * destPos
				if hrp then
					hrp.CFrame = CFrame.new(pos) * (startCF - startCF.Position)
				end
				RunService.RenderStepped:Wait()
			end

			if finishedSent then
				return
			end
			if stuckPerfect then
				combo += 1
				currentScore += 1.45
				emitChalkPuff(tgt.Position, 24)
				addCameraShake(0.42)
				playSfx("perfect", combo)
				spawnFloatingPopup(tgt.Position, string.format("DYNO STICK! ×%d", combo), Color3.fromRGB(108, 255, 158))
				playSfx("land")
			elseif stuckGood then
				combo += 1
				currentScore += 0.85
				emitChalkPuff(tgt.Position, 12)
				addCameraShake(0.22)
				playSfx("hit", combo)
				spawnFloatingPopup(tgt.Position, "NICE CATCH!", Color3.fromRGB(255, 224, 96))
			else
				combo = 0
				playSfx("miss")
				spawnFloatingPopup(destPos, if pwr > 0.98 then "OVERSHOT!" else "SHORT!", Color3.fromRGB(255, 118, 118))
			end

			task.wait(0.32)
			if not finishedSent then
				tweenCharacterTo(startCF, 0.25)
				selectTarget()
				launching = false
			end
		end)
	end

	tweenCharacterTo(startCF, 0.2)
	selectTarget()

	inputBeganConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or finishedSent or launching then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.Space then
			charging = true
			charge = 0.05
			phaseBadge.Text = "RELEASE IN GOLD ZONE!"
		end
	end)
	inputEndedConn = UserInputService.InputEnded:Connect(function(input)
		if not charging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.Space then
			releaseLaunch()
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		if charging and not launching then
			charge = math.min(1.08, charge + dt * 0.92)
			-- Physically coil/crouch character down while charging
			local hrp = getCharacterRoot()
			if hrp then
				hrp.CFrame = startCF * CFrame.new(0, -math.min(1.1, charge * 1.1), 0)
			end
			updateArcDots(charge)
			if charge >= 1.08 then
				releaseLaunch()
			end
		end
		local frac = math.clamp(charge, 0, 1)
		meterFill.Size = UDim2.new(frac, 0, 1, 0)
		meterFill.BackgroundColor3 = if charge >= 0.70 and charge <= 0.90
			then Color3.fromRGB(92, 242, 146)
			elseif charge > 0.90 then Color3.fromRGB(246, 92, 86)
			else Color3.fromRGB(255, 198, 68)
	end)
end

-- =========================================================================
-- 3. HANGBOARD (Grip): hold tension rings, release on green Shake Out windows
-- =========================================================================
local function runHangboard(stationModel: Model)
	local fb = stationModel:FindFirstChild("InteractiveNodes") and stationModel.InteractiveNodes:FindFirstChild("Fingerboard")
	local statusBar = stationModel:FindFirstChild("InteractiveNodes") and stationModel.InteractiveNodes:FindFirstChild("GripStatusBar")
	local mountAnchor = stationModel:FindFirstChild("MountAnchor")
	if not fb or not fb:IsA("BasePart") or not mountAnchor or not mountAnchor:IsA("BasePart") then
		return
	end
	if statusBar and statusBar:IsA("BasePart") then
		recordPartOriginal(statusBar)
	end

	meterCard.Visible = true
	meterLabel.Text = "GRIP HEAT"
	meterSweet.Visible = false
	phaseBadge.Visible = true
	hintLbl.Text = "HOLD Mouse / Touch / Space to hang — RELEASE when the light turns GREEN to Shake Out!"

	local _, movingRing, _, badge = create3DRingBillboard(fb, Color3.fromRGB(248, 96, 96), Color3.fromRGB(112, 246, 152), "PULL!")
	local heat = 0.25
	local isRestWindow = false
	local phaseTimer = 4.2
	local ringPhase = 1.0
	local chalkTimer = 0
	local hangCF = mountAnchor.CFrame

	local function setWindow(rest: boolean)
		isRestWindow = rest
		if rest then
			phaseTimer = 2.2
			phaseBadge.Text = "SHAKE OUT / CHALK UP!"
			phaseBadge.TextColor3 = Color3.fromRGB(108, 248, 156)
			badge.Text = "RELEASE!"
			if statusBar and statusBar:IsA("BasePart") then
				statusBar.Color = Color3.fromRGB(82, 242, 138)
			end
			tweenCharacterTo(hangCF * CFrame.new(0, -0.75, -0.35), 0.18)
		else
			phaseTimer = 3.8
			phaseBadge.Text = "HOLD DEAD HANG!"
			phaseBadge.TextColor3 = Color3.fromRGB(255, 118, 118)
			badge.Text = "HOLD!"
			if statusBar and statusBar:IsA("BasePart") then
				statusBar.Color = Color3.fromRGB(244, 88, 88)
			end
			tweenCharacterTo(hangCF * CFrame.new(0, 0.2, 0), 0.16)
		end
	end

	tweenCharacterTo(hangCF, 0.2)
	setWindow(false)

	inputBeganConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or finishedSent then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.Space then
			isHoldingInput = true
		end
	end)
	inputEndedConn = UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.Space then
			isHoldingInput = false
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		phaseTimer -= dt
		if phaseTimer <= 0 then
			setWindow(not isRestWindow)
		end

		ringPhase -= dt * (if isRestWindow then 0.55 else 0.95)
		if ringPhase < 0 then
			ringPhase = 1.0
		end
		local px = math.floor(40 + ringPhase * 90)
		movingRing.Size = UDim2.new(0, px, 0, px)
		local stroke = movingRing:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if isRestWindow then Color3.fromRGB(92, 248, 148) else Color3.fromRGB(255, 98, 92)
		end

		if isRestWindow then
			if not isHoldingInput then
				heat = math.max(0.05, heat - dt * 0.42)
				currentScore += dt * 1.15
				chalkTimer += dt
				if chalkTimer >= 0.75 then
					chalkTimer = 0
					emitChalkPuff(fb.Position - Vector3.new(0, 1.0, 0), 10)
					spawnFloatingPopup(fb.Position, "CHALK UP!", Color3.fromRGB(112, 248, 158))
					playSfx("hit", combo)
				end
			else
				heat = math.min(1.0, heat + dt * 0.25)
			end
		else
			if isHoldingInput then
				if heat < 0.98 then
					heat = math.min(1.0, heat + dt * 0.21)
					currentScore += dt * 1.05
					if math.floor(currentScore) > combo * 4 then
						combo += 1
					end
				else
					-- Overheated! Shake off slightly and reset heat
					combo = 0
					heat = 0.45
					addCameraShake(0.32)
					playSfx("miss")
					spawnFloatingPopup(fb.Position, "OVERHEATED!", Color3.fromRGB(255, 118, 118))
				end
			else
				heat = math.max(0.08, heat - dt * 0.14)
			end
		end

		meterFill.Size = UDim2.new(math.clamp(heat, 0, 1), 0, 1, 0)
		meterFill.BackgroundColor3 = if isRestWindow
			then Color3.fromRGB(92, 242, 146)
			elseif heat > 0.78 then Color3.fromRGB(246, 82, 76)
			else Color3.fromRGB(255, 178, 68)
	end)
end

-- =========================================================================
-- 4. SLAB ROUTE (Technique): shrinking 3D rhythm rings directly over next hold
-- =========================================================================
local function runSlabRoute(stationModel: Model)
	local holds = getOrderedNodes(stationModel, "SlabHold_")
	if #holds < 2 then
		return
	end
	meterCard.Visible = false
	phaseBadge.Visible = true
	phaseBadge.Text = "STEP ON THE BEAT"
	phaseBadge.TextColor3 = Color3.fromRGB(112, 242, 158)
	hintLbl.Text = "Tap / Click the glowing hold (or Space) as the 3D shrinking ring hits the green circle!"

	for _, h in ipairs(holds) do
		recordPartOriginal(h)
	end

	local curIdx = 1
	local nextIdx = 2
	local ringPhase = 1.0
	local highlight: Highlight? = nil
	local ringGui: BillboardGui? = nil
	local movingRing: Frame? = nil

	local function clearTarget()
		if highlight then
			highlight:Destroy()
			highlight = nil
		end
		if ringGui then
			ringGui:Destroy()
			ringGui = nil
		end
		movingRing = nil
	end

	local function focusNext()
		clearTarget()
		if nextIdx > #holds then
			nextIdx = 1
		end
		local tgt = holds[nextIdx]
		tgt.Color = Color3.fromRGB(112, 252, 158)
		tgt.Material = Enum.Material.Neon
		highlight = createHoldHighlight(tgt, Color3.fromRGB(92, 242, 148), Color3.fromRGB(255, 255, 255))
		local bb, mv = create3DRingBillboard(tgt, Color3.fromRGB(255, 232, 108), Color3.fromRGB(92, 248, 152), "BEAT!")
		ringGui = bb
		movingRing = mv
		ringPhase = 1.0
	end

	local function stepHold()
		if finishedSent then
			return
		end
		local target = holds[nextIdx]
		local prev = holds[curIdx]
		prev.Color = (prev:GetAttribute("BaseColor") :: Color3?) or prev.Color
		prev.Material = Enum.Material.SmoothPlastic

		local err = math.abs(ringPhase - 0.34)
		if err <= 0.14 then
			combo += 1
			currentScore += 1.25
			spawnFloatingPopup(target.Position, string.format("PERFECT! ×%d", combo), Color3.fromRGB(108, 255, 162))
			playSfx("perfect", combo)
			addCameraShake(0.16)
			emitChalkPuff(target.Position, 14)
		elseif err <= 0.28 then
			combo += 1
			currentScore += 0.72
			spawnFloatingPopup(target.Position, "GOOD FLOW", Color3.fromRGB(255, 232, 112))
			playSfx("hit", combo)
			emitChalkPuff(target.Position, 8)
		else
			combo = 0
			currentScore += 0.2
			spawnFloatingPopup(target.Position, "OFF BEAT", Color3.fromRGB(255, 142, 112))
			playSfx("miss")
		end

		tweenCharacterTo(target.CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.22)
		curIdx = nextIdx
		nextIdx += 1
		focusNext()
	end

	tweenCharacterTo(holds[1].CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.2)
	focusNext()

	inputBeganConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or finishedSent then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			stepHold()
		elseif input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.W or input.KeyCode == Enum.KeyCode.E then
			stepHold()
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		ringPhase -= dt * 0.78
		if ringPhase <= 0 then
			combo = 0
			ringPhase = 1.0
		end
		if movingRing then
			local px = math.floor(32 + ringPhase * 98)
			movingRing.Size = UDim2.new(0, px, 0, px)
		end
	end)
end

-- =========================================================================
-- 5. TRAVERSE WALL (Endurance): alternate Sprint taps & Breathe/Recover jugs
-- =========================================================================
local function runTraverseWall(stationModel: Model)
	local holds = getOrderedNodes(stationModel, "TraverseHold_")
	if #holds < 3 then
		return
	end
	for _, h in ipairs(holds) do
		recordPartOriginal(h)
	end

	meterCard.Visible = true
	meterLabel.Text = "PACING STAMINA"
	meterSweet.Visible = false
	phaseBadge.Visible = true

	local idx = 1
	local direction = 1
	local stamina = 1.0
	local recoverTimer = 0
	local highlight: Highlight? = nil

	local function refreshMode()
		if highlight then
			highlight:Destroy()
			highlight = nil
		end
		local h = holds[idx]
		local isRest = h:GetAttribute("IsRestJug") == true
		if isRest and recoverTimer > 0 then
			phaseBadge.Text = "BREATHE / RECOVER (DON'T TAP!)"
			phaseBadge.TextColor3 = Color3.fromRGB(108, 248, 162)
			hintLbl.Text = "Hold steady on the emerald Rest Jug to refill Pacing Stamina!"
			highlight = createHoldHighlight(h, Color3.fromRGB(82, 242, 142), Color3.fromRGB(255, 255, 255))
		else
			local nextI = idx + direction
			if nextI > #holds or nextI < 1 then
				direction = -direction
				nextI = idx + direction
			end
			local nextHold = holds[nextI]
			phaseBadge.Text = if direction == 1 then "SPRINT → RIGHT!" else "SPRINT ← LEFT!"
			phaseBadge.TextColor3 = Color3.fromRGB(204, 152, 255)
			hintLbl.Text = "Tap rapidly (Click / Touch / A / D / Space) to sprint across the Traverse Wall!"
			highlight = createHoldHighlight(nextHold, Color3.fromRGB(192, 132, 255), Color3.fromRGB(255, 255, 255))
		end
	end

	local function advanceHold()
		if finishedSent then
			return
		end
		if recoverTimer > 0 then
			-- Tapping during recovery burns pacing stamina instead of recovering
			stamina = math.max(0.05, stamina - 0.14)
			combo = 0
			playSfx("miss")
			spawnFloatingPopup(holds[idx].Position, "BREATHE!", Color3.fromRGB(255, 198, 92))
			return
		end

		if stamina < 0.08 then
			playSfx("miss")
			return
		end

		local nextI = idx + direction
		if nextI > #holds or nextI < 1 then
			direction = -direction
			nextI = idx + direction
		end
		idx = nextI
		local h = holds[idx]
		stamina = math.max(0.05, stamina - 0.14)
		combo += 1
		currentScore += 1.05

		tweenCharacterTo(h.CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.15)
		emitChalkPuff(h.Position, 12)
		playSfx("hit", combo)
		addCameraShake(0.1)

		if h:GetAttribute("IsRestJug") == true then
			recoverTimer = 2.6
			spawnFloatingPopup(h.Position, "REST JUG!", Color3.fromRGB(108, 248, 162))
		end
		refreshMode()
	end

	tweenCharacterTo(holds[1].CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.2)
	refreshMode()

	inputBeganConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or finishedSent then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
			or input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.A or input.KeyCode == Enum.KeyCode.D
			or input.KeyCode == Enum.KeyCode.Left or input.KeyCode == Enum.KeyCode.Right then
			advanceHold()
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		if recoverTimer > 0 then
			recoverTimer -= dt
			stamina = math.min(1.0, stamina + dt * 0.42)
			currentScore += dt * 0.55
			if recoverTimer <= 0 then
				emitChalkPuff(holds[idx].Position, 10)
				refreshMode()
			end
		end
		meterFill.Size = UDim2.new(math.clamp(stamina, 0, 1), 0, 1, 0)
		meterFill.BackgroundColor3 = if recoverTimer > 0
			then Color3.fromRGB(92, 242, 146)
			elseif stamina < 0.25 then Color3.fromRGB(244, 92, 86)
			else Color3.fromRGB(186, 128, 255)
	end)
end

local function beginRound(payload: { [string]: any })
	clearRoundVisuals()
	restoreCameraAndPrompts()

	activeRoundId = payload.roundId
	activeStat = payload.statId
	activeDuration = payload.duration or 45
	activeTargetScore = payload.targetScore or 20
	currentScore = 0
	combo = 0
	finishedSent = false
	startTime = os.clock()

	local world = Workspace:FindFirstChild("CruxWorld")
	local gym = world and world:FindFirstChild("ClimbingGym")
	local station = gym and gym:FindFirstChild("GymStation_" .. tostring(activeStat))
	activeStationModel = if station and station:IsA("Model") then station else nil

	local def = Stats.DEFINITIONS[activeStat :: Stats.StatId]
	titleLbl.Text = string.format("%s  •  +%s", payload.stationName or "Gym Station", if def then def.displayName else tostring(activeStat))
	topBar.Visible = true
	bottomHint.Visible = true
	ProximityPromptService.Enabled = false

	if activeStationModel then
		startCameraFollow(activeStationModel)
		if activeStat == "Reach" then
			runCampusBoard(activeStationModel)
		elseif activeStat == "Jump" then
			runDynoPads(activeStationModel)
		elseif activeStat == "Grip" then
			runHangboard(activeStationModel)
		elseif activeStat == "Technique" then
			runSlabRoute(activeStationModel)
		elseif activeStat == "Endurance" then
			runTraverseWall(activeStationModel)
		end
	end

	task.spawn(function()
		local rId = activeRoundId
		while activeRoundId == rId and not finishedSent do
			local elapsed = os.clock() - startTime
			updateTopHUD(elapsed)
			if elapsed >= activeDuration then
				finishRound()
				break
			end
			task.wait(0.1)
		end
	end)
end

function GymMinigameController.init()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "CruxGymMinigame"
	screenGui.ResetOnSpawn = false
	screenGui.DisplayOrder = 10
	screenGui.Parent = playerGui

	-- Slim top action pill (keeps 90% of the viewport open to the 3D gym!)
	topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(0, 520, 0, 58)
	topBar.AnchorPoint = Vector2.new(0.5, 0)
	topBar.Position = UDim2.new(0.5, 0, 0, 72)
	topBar.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
	topBar.BackgroundTransparency = 0.14
	topBar.BorderSizePixel = 0
	topBar.Visible = false
	topBar.Parent = screenGui
	makeCorner(topBar, 12)
	makeStroke(topBar, Color3.fromRGB(218, 52, 56), 1.8)

	titleLbl = Instance.new("TextLabel")
	titleLbl.BackgroundTransparency = 1
	titleLbl.Size = UDim2.new(0.46, 0, 0, 22)
	titleLbl.Position = UDim2.new(0, 14, 0, 6)
	titleLbl.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	titleLbl.TextSize = 15
	titleLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Parent = topBar

	timerLbl = Instance.new("TextLabel")
	timerLbl.BackgroundTransparency = 1
	timerLbl.Size = UDim2.new(0, 62, 0, 22)
	timerLbl.Position = UDim2.new(0.48, 0, 0, 6)
	timerLbl.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	timerLbl.TextSize = 15
	timerLbl.TextColor3 = Color3.fromRGB(112, 232, 255)
	timerLbl.Parent = topBar

	xpLbl = Instance.new("TextLabel")
	xpLbl.BackgroundTransparency = 1
	xpLbl.Size = UDim2.new(0, 120, 0, 22)
	xpLbl.Position = UDim2.new(1, -214, 0, 6)
	xpLbl.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	xpLbl.TextSize = 13
	xpLbl.TextColor3 = Color3.fromRGB(112, 248, 156)
	xpLbl.TextXAlignment = Enum.TextXAlignment.Right
	xpLbl.Parent = topBar

	local exitBtn = Instance.new("TextButton")
	exitBtn.Size = UDim2.new(0, 82, 0, 26)
	exitBtn.Position = UDim2.new(1, -90, 0, 6)
	exitBtn.BackgroundColor3 = Color3.fromRGB(154, 42, 46)
	exitBtn.Text = "Dismount"
	exitBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	exitBtn.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	exitBtn.TextSize = 12
	exitBtn.BorderSizePixel = 0
	makeCorner(exitBtn, 7)
	exitBtn.Parent = topBar
	exitBtn.MouseButton1Click:Connect(function()
		if activeRoundId then
			activeRoundId = nil
			finishedSent = true
			clearRoundVisuals()
			restoreCameraAndPrompts()
			topBar.Visible = false
			bottomHint.Visible = false
			Remotes.getEvent("GymRoundAction"):FireServer("Cancel")
		end
	end)

	local timerTrack = Instance.new("Frame")
	timerTrack.Size = UDim2.new(1, -28, 0, 7)
	timerTrack.Position = UDim2.new(0, 14, 0, 38)
	timerTrack.BackgroundColor3 = Color3.fromRGB(38, 44, 56)
	timerTrack.BorderSizePixel = 0
	timerTrack.Parent = topBar
	makeCorner(timerTrack, 4)

	timerFill = Instance.new("Frame")
	timerFill.Size = UDim2.new(1, 0, 1, 0)
	timerFill.BackgroundColor3 = Color3.fromRGB(224, 54, 58)
	timerFill.BorderSizePixel = 0
	timerFill.Parent = timerTrack
	makeCorner(timerFill, 4)

	comboLbl = Instance.new("TextLabel")
	comboLbl.Size = UDim2.new(0, 128, 0, 22)
	comboLbl.AnchorPoint = Vector2.new(0.5, 0)
	comboLbl.Position = UDim2.new(0.5, 0, 1, 6)
	comboLbl.BackgroundColor3 = Color3.fromRGB(218, 46, 50)
	comboLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
	comboLbl.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	comboLbl.TextSize = 13
	comboLbl.Visible = false
	comboLbl.Parent = topBar
	makeCorner(comboLbl, 999)

	-- Slim bottom hint & contextual gauge (Dyno Power / Grip Heat / Endurance Stamina)
	bottomHint = Instance.new("Frame")
	bottomHint.Size = UDim2.new(0, 520, 0, 78)
	bottomHint.AnchorPoint = Vector2.new(0.5, 1)
	bottomHint.Position = UDim2.new(0.5, 0, 1, -18)
	bottomHint.BackgroundTransparency = 1
	bottomHint.Visible = false
	bottomHint.Parent = screenGui

	phaseBadge = Instance.new("TextLabel")
	phaseBadge.Size = UDim2.new(1, 0, 0, 24)
	phaseBadge.Position = UDim2.new(0, 0, 0, 0)
	phaseBadge.BackgroundTransparency = 1
	phaseBadge.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	phaseBadge.TextSize = 17
	phaseBadge.TextStrokeTransparency = 0.25
	phaseBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
	phaseBadge.Parent = bottomHint

	meterCard = Instance.new("Frame")
	meterCard.Size = UDim2.new(0, 340, 0, 24)
	meterCard.AnchorPoint = Vector2.new(0.5, 0)
	meterCard.Position = UDim2.new(0.5, 0, 0, 26)
	meterCard.BackgroundColor3 = Color3.fromRGB(22, 28, 38)
	meterCard.BorderSizePixel = 0
	meterCard.Visible = false
	meterCard.Parent = bottomHint
	makeCorner(meterCard, 8)
	makeStroke(meterCard, Color3.fromRGB(82, 92, 112), 1.5)

	meterSweet = Instance.new("Frame")
	meterSweet.Size = UDim2.new(0.2, 0, 1, 0)
	meterSweet.Position = UDim2.new(0.7, 0, 0, 0)
	meterSweet.BackgroundColor3 = Color3.fromRGB(255, 208, 72)
	meterSweet.BackgroundTransparency = 0.55
	meterSweet.BorderSizePixel = 0
	meterSweet.Visible = false
	meterSweet.Parent = meterCard
	makeCorner(meterSweet, 6)

	meterFill = Instance.new("Frame")
	meterFill.Size = UDim2.new(0.2, 0, 1, 0)
	meterFill.BackgroundColor3 = Color3.fromRGB(92, 242, 146)
	meterFill.BorderSizePixel = 0
	meterFill.Parent = meterCard
	makeCorner(meterFill, 8)

	meterLabel = Instance.new("TextLabel")
	meterLabel.Size = UDim2.fromScale(1, 1)
	meterLabel.BackgroundTransparency = 1
	meterLabel.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	meterLabel.TextSize = 11
	meterLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	meterLabel.TextStrokeTransparency = 0.4
	meterLabel.Parent = meterCard

	hintLbl = Instance.new("TextLabel")
	hintLbl.Size = UDim2.new(1, 0, 0, 22)
	hintLbl.Position = UDim2.new(0, 0, 1, -22)
	hintLbl.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
	hintLbl.BackgroundTransparency = 0.25
	hintLbl.FontFace = Font.fromEnum(Enum.Font.GothamMedium)
	hintLbl.TextSize = 12
	hintLbl.TextColor3 = Color3.fromRGB(235, 242, 250)
	hintLbl.Parent = bottomHint
	makeCorner(hintLbl, 8)

	Remotes.getEvent("GymRoundAction").OnClientEvent:Connect(function(action: string, payload: any)
		if action == "Started" and type(payload) == "table" then
			beginRound(payload)
		elseif action == "Ended" then
			activeRoundId = nil
			finishedSent = true
			clearRoundVisuals()
			restoreCameraAndPrompts()
			topBar.Visible = false
			bottomHint.Visible = false
		end
	end)
end

return GymMinigameController
