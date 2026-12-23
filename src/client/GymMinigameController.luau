--!strict
-- 5 Completely Distinct Tactile 45s Gym Minigames with Strict Input Validation & Dual-Stat XP:
--  1. Slab Route     (+Technique & +Endurance) — Project Sekai 4-Lane Rhythm (D/F/J/K or Arrows + 4 mobile tap zones)
--  2. Campus Board   (+Reach & +Grip)          — osu! Approach-Circle Aim & Timing (1,2,3... • 300/100/Miss)
--  3. Dyno Pads      (+Jump & +Reach)          — Vertical Precision Charge & Launch Bar (moving green sweet spot)
--  4. Hangboard      (+Grip & +Technique)      — Vertical Tension Zone Balance + Heat/Pump Meter + Shake Out windows
--  5. Traverse Wall  (+Endurance & +Jump)      — Strict Directional Arrow Combo (Sprint) + Hands-Off Breathe Recovery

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
local InputValidator = require(Shared:WaitForChild("InputValidator"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local GymMinigameController = {}

-- Persistent sleek HUD
local screenGui: ScreenGui
local topBar: Frame
local titleLbl: TextLabel
local dualTagLbl: TextLabel
local timerLbl: TextLabel
local timerFill: Frame
local comboLbl: TextLabel
local xpLbl: TextLabel
local stageFrame: Frame
local bottomHint: Frame
local hintLbl: TextLabel
local phaseBadge: TextLabel
local summaryCard: Frame

-- Active round state
local activeRoundId: string? = nil
local activeStat: Stats.StatId? = nil
local activeSecondaryStat: Stats.StatId? = nil
local activeStationModel: Model? = nil
local settings = GymTiers.stationSettings(0)
local exitBtn: TextButton
type Burst = {origin: BasePart, target: BasePart, done: (number) -> (), exit: () -> ()}
local burst: Burst? = nil
local characterTween: Tween? = nil
local activeDuration = 45
local activeTargetScore = 30
local startTime = 0
local currentScore = 0
local combo = 0
local finishedSent = false

-- Camera / cleanup state
local baseCameraCF: CFrame? = nil
local currentShake = 0
local savedCameraType: Enum.CameraType? = nil
local savedCameraSubject: Instance? = nil
local activeTween: Tween? = nil
local cameraConn: RBXScriptConnection? = nil
local gameplayConn: RBXScriptConnection? = nil
local inputBeganConn: RBXScriptConnection? = nil
local inputEndedConn: RBXScriptConnection? = nil

local tempInstances: { Instance } = {}
local modifiedParts: { { part: BasePart, color: Color3, material: Enum.Material, transparency: number } } = {}
local hiddenArcDots: { BasePart } = {}

local function makeCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function makeStroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function makeText(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3, textSize: number?, bold: boolean?, alignX: Enum.TextXAlignment?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Position = pos
	lbl.Text = text
	lbl.TextColor3 = color
	lbl.TextSize = textSize or 14
	lbl.FontFace = Font.fromEnum(if bold then Enum.Font.GothamBold else Enum.Font.GothamMedium)
	lbl.TextXAlignment = alignX or Enum.TextXAlignment.Center
	lbl.Parent = parent
	return lbl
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
	if characterTween then
		characterTween:Cancel()
		characterTween = nil
	end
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

	for _, child in ipairs(stageFrame:GetChildren()) do
		child:Destroy()
	end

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
	if burst then return nil end
	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return if hrp and hrp:IsA("BasePart") then hrp else nil
end

local function tweenCharacterTo(targetCF: CFrame, duration: number)
	local hrp = getCharacterRoot()
	if not hrp then
		return
	end
	local tween = TweenService:Create(
		hrp,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = targetCF }
	)
	characterTween = tween
	tween:Play()
end

local function playSfx(kind: string, comboCount: number?)
	local s = Instance.new("Sound")
	s.Volume = 0.36
	if kind == "hit" then
		s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		s.PlaybackSpeed = math.clamp(0.95 + (comboCount or 0) * 0.045, 0.9, 1.75)
	elseif kind == "perfect" then
		s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		s.PlaybackSpeed = math.clamp(1.24 + (comboCount or 0) * 0.04, 1.2, 2.0)
		s.Volume = 0.44
	elseif kind == "jump" then
		s.SoundId = "rbxasset://sounds/action_jump.mp3"
		s.Volume = 0.42
	elseif kind == "land" then
		s.SoundId = "rbxasset://sounds/action_jump_land.mp3"
		s.Volume = 0.44
	elseif kind == "miss" or kind == "buzz" then
		s.SoundId = "rbxasset://sounds/button.wav"
		s.PlaybackSpeed = 0.52
		s.Volume = 0.42
	else
		s.SoundId = "rbxasset://sounds/button.wav"
	end
	s.Parent = SoundService
	s:Play()
	task.delay(1.5, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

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
		NumberSequenceKeypoint.new(0.6, 1.3),
		NumberSequenceKeypoint.new(1, 0.15),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	emitter.Lifetime = NumberRange.new(0.32, 0.68)
	emitter.Speed = NumberRange.new(2.0, 6.2)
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
	bb.Size = UDim2.new(0, 230, 0, 48)
	bb.AlwaysOnTop = true
	bb.Adornee = anchor
	bb.Parent = anchor

	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.Text = text
	lbl.TextColor3 = color
	lbl.TextStrokeTransparency = 0.2
	lbl.TextScaled = true
	lbl.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	lbl.Parent = bb

	local rise = TweenService:Create(anchor, TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = CFrame.new(worldPos + Vector3.new(0, 4.0, 0)),
	})
	local fade = TweenService:Create(lbl, TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	rise:Play()
	fade:Play()

	task.delay(0.95, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

local function spawn2DJudgment(posScale: UDim2, text: string, color: Color3)
	if not stageFrame then
		return
	end
	local lbl = makeText(stageFrame, text, UDim2.new(0, 180, 0, 34), posScale, color, 22, true)
	lbl.AnchorPoint = Vector2.new(0.5, 0.5)
	lbl.TextStrokeTransparency = 0.2
	local t1 = TweenService:Create(lbl, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = posScale + UDim2.new(0, 0, -0.055, 0),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	t1:Play()
	task.delay(0.5, function()
		if lbl.Parent then
			lbl:Destroy()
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

local function updateTopHUD(elapsed: number)
	local rem = math.max(0, activeDuration - elapsed)
	timerLbl.Text = string.format("%.1fs", rem)
	timerFill.Size = UDim2.new(math.clamp(rem / math.max(1, activeDuration), 0, 1), 0, 1, 0)

	local norm = math.clamp(currentScore / math.max(1, activeTargetScore), 0, 1)
	local priXP, perf, secXP = GymTiers.calculateRoundXP(norm)
	xpLbl.Text = string.format("+%d / +%d XP (%.2fx)", priXP, secXP, perf)

	if burst then xpLbl.Text = string.format("%d%%", math.min(100, math.floor(norm * 100))) end

	if combo >= 2 then
		comboLbl.Visible = true
		comboLbl.Text = string.format("COMBO ×%d", combo)
	else
		comboLbl.Visible = false
	end
end

local function closeMinigame()
	activeRoundId = nil
	finishedSent = true
	clearRoundVisuals()
	if burst then
		burst = nil
		ProximityPromptService.Enabled = true
	else
		restoreCameraAndPrompts()
	end
	topBar.Visible = false
	bottomHint.Visible = false
	stageFrame.Visible = false
end

local function finishRound(leaving: boolean?)
	if not activeRoundId or finishedSent then
		return
	end
	finishedSent = true
	local rId = activeRoundId
	local finalScore = currentScore
	if burst then
		local done = burst.done
		closeMinigame()
		done(finalScore)
		return
	end
	if leaving then
		closeMinigame()
	else
		clearRoundVisuals()
		hintLbl.Text = "Banking Dual-Stat XP..."
	end
	Remotes.getEvent("GymRoundAction"):FireServer(if leaving then "Leave" else "Finish", {
		roundId = rId,
		score = finalScore,
	})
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
		TweenInfo.new(0.5, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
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
	if burst then
		if prefix == "ArcDot_" then return {} end
		if prefix == "Target_" then return {burst.target} end
		return {burst.origin, burst.target}
	end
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

local function showSummaryCard(payload: { [string]: any })
	for _, c in ipairs(summaryCard:GetChildren()) do
		if c.Name ~= "Corner" and c.Name ~= "Stroke" then
			c:Destroy()
		end
	end

	local priDef = Stats.DEFINITIONS[payload.statId :: Stats.StatId]
	local secDef = Stats.DEFINITIONS[payload.secondaryStatId :: Stats.StatId]
	local priName = if priDef then priDef.displayName else tostring(payload.statId)
	local secName = if secDef then secDef.displayName else tostring(payload.secondaryStatId)
	local priXP = payload.xpAwarded or 0
	local secXP = payload.secondaryXpAwarded or 0
	local perf = payload.performance or 1.0

	makeText(summaryCard, (payload.stationName or "Training") .. " Complete!", UDim2.new(1, -24, 0, 28), UDim2.new(0, 12, 0, 14), Color3.fromRGB(255, 224, 108), 19, true)
	makeText(summaryCard, string.format("Performance: %.2fx", perf), UDim2.new(1, -24, 0, 20), UDim2.new(0, 12, 0, 44), Color3.fromRGB(205, 220, 238), 13, false)

	local priPill = Instance.new("Frame")
	priPill.Size = UDim2.new(0.9, 0, 0, 38)
	priPill.Position = UDim2.new(0.05, 0, 0, 74)
	priPill.BackgroundColor3 = Color3.fromRGB(28, 42, 34)
	priPill.BorderSizePixel = 0
	priPill.Parent = summaryCard
	makeCorner(priPill, 8)
	makeText(priPill, string.format("PRIMARY (100%%)  •  +%d %s XP", priXP, priName), UDim2.fromScale(1, 1), UDim2.new(0, 0, 0, 0), Color3.fromRGB(112, 248, 158), 14, true)

	local secPill = Instance.new("Frame")
	secPill.Size = UDim2.new(0.9, 0, 0, 38)
	secPill.Position = UDim2.new(0.05, 0, 0, 120)
	secPill.BackgroundColor3 = Color3.fromRGB(26, 36, 52)
	secPill.BorderSizePixel = 0
	secPill.Parent = summaryCard
	makeCorner(secPill, 8)
	makeText(secPill, string.format("SECONDARY (50%%)  •  +%d %s XP", secXP, secName), UDim2.fromScale(1, 1), UDim2.new(0, 0, 0, 0), Color3.fromRGB(118, 208, 255), 14, true)

	local doneBtn = Instance.new("TextButton")
	doneBtn.Size = UDim2.new(0.5, 0, 0, 32)
	doneBtn.AnchorPoint = Vector2.new(0.5, 0)
	doneBtn.Position = UDim2.new(0.5, 0, 0, 168)
	doneBtn.BackgroundColor3 = Color3.fromRGB(48, 156, 92)
	doneBtn.Text = "Awesome!"
	doneBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	doneBtn.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	doneBtn.TextSize = 14
	doneBtn.BorderSizePixel = 0
	makeCorner(doneBtn, 8)
	doneBtn.Parent = summaryCard
	doneBtn.MouseButton1Click:Connect(function()
		summaryCard.Visible = false
	end)

	summaryCard.Visible = true
	local hrp = getCharacterRoot()
	if hrp then
		spawnFloatingPopup(hrp.Position + Vector3.new(0, 1.5, 0), string.format("+%d %s  •  +%d %s XP", priXP, priName, secXP, secName), Color3.fromRGB(112, 248, 168))
	end

	task.delay(4.8, function()
		if summaryCard.Visible then
			summaryCard.Visible = false
		end
	end)
end

-- =========================================================================
-- 1. SLAB ROUTE (+Technique & +Endurance): Project Sekai 4-Lane Rhythm Game
-- =========================================================================
local function runSlabSekai(stationModel: Model)
	local holds = getOrderedNodes(stationModel, "SlabHold_")
	if #holds >= 1 then
		tweenCharacterTo(holds[1].CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.2)
	end

	phaseBadge.Visible = true
	phaseBadge.Text = "PROJECT SEKAI • 4-LANE RHYTHM"
	phaseBadge.TextColor3 = Color3.fromRGB(108, 248, 168)
	hintLbl.Text = "Desktop: D / F / J / K (or ← ↓ ↑ →) • Mobile: Tap the 4 lane zones at the judgment line!"

	local LANE_COLORS = {
		Color3.fromRGB(242, 74, 128),  -- Pink-red hold
		Color3.fromRGB(68, 198, 255),  -- Cyan hold
		Color3.fromRGB(112, 238, 128), -- Mint-green hold
		Color3.fromRGB(255, 198, 62),  -- Amber hold
	}
	local LANE_KEYS = { "D / ←", "F / ↓", "J / ↑", "K / →" }

	local highway = Instance.new("Frame")
	highway.Name = "SekaiHighway"
	highway.Size = UDim2.new(0, 420, 0, 390)
	highway.AnchorPoint = Vector2.new(0.5, 1)
	highway.Position = UDim2.new(0.5, 0, 1, -64)
	highway.BackgroundColor3 = Color3.fromRGB(10, 14, 22)
	highway.BackgroundTransparency = 0.28
	highway.BorderSizePixel = 0
	highway.ClipsDescendants = true
	highway.Parent = stageFrame
	makeCorner(highway, 14)
	makeStroke(highway, Color3.fromRGB(92, 214, 138), 2)

	local JUDGE_Y = 0.80
	local TRAVEL_SEC = settings.slabTravelSeconds
	local laneFlashes: { Frame } = {}
	local receptorButtons: { TextButton } = {}

	for lane = 1, 4 do
		local lx = (lane - 1) * 0.25
		local laneBg = Instance.new("Frame")
		laneBg.Size = UDim2.new(0.25, 0, 1, 0)
		laneBg.Position = UDim2.new(lx, 0, 0, 0)
		laneBg.BackgroundColor3 = if lane % 2 == 0 then Color3.fromRGB(18, 24, 34) else Color3.fromRGB(12, 16, 26)
		laneBg.BackgroundTransparency = 0.45
		laneBg.BorderSizePixel = 0
		laneBg.Parent = highway

		-- Vertical divider line
		if lane > 1 then
			local sep = Instance.new("Frame")
			sep.Size = UDim2.new(0, 2, 1, 0)
			sep.Position = UDim2.new(lx, -1, 0, 0)
			sep.BackgroundColor3 = Color3.fromRGB(78, 92, 114)
			sep.BackgroundTransparency = 0.35
			sep.BorderSizePixel = 0
			sep.Parent = highway
		end

		local flash = Instance.new("Frame")
		flash.Size = UDim2.new(0.25, 0, 1, 0)
		flash.Position = UDim2.new(lx, 0, 0, 0)
		flash.BackgroundColor3 = LANE_COLORS[lane]
		flash.BackgroundTransparency = 1
		flash.BorderSizePixel = 0
		flash.Parent = highway
		laneFlashes[lane] = flash

		-- Bottom mobile tap receptor
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0.23, 0, 0, 62)
		btn.Position = UDim2.new(lx + 0.01, 0, JUDGE_Y, -12)
		btn.BackgroundColor3 = LANE_COLORS[lane]
		btn.BackgroundTransparency = 0.55
		btn.Text = LANE_KEYS[lane]
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		btn.FontFace = Font.fromEnum(Enum.Font.GothamBold)
		btn.TextSize = 14
		btn.BorderSizePixel = 0
		makeCorner(btn, 10)
		makeStroke(btn, LANE_COLORS[lane], 2)
		btn.Parent = highway
		receptorButtons[lane] = btn
	end

	-- Glowing Judgment Line
	local judgeLine = Instance.new("Frame")
	judgeLine.Size = UDim2.new(1, 0, 0, 5)
	judgeLine.Position = UDim2.new(0, 0, JUDGE_Y, 0)
	judgeLine.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	judgeLine.BorderSizePixel = 0
	judgeLine.ZIndex = 4
	judgeLine.Parent = highway

	type SekaiNote = { lane: number, hitTime: number, frame: Frame, judged: boolean }
	local notes: { SekaiNote } = {}
	local holdCursor = 1
	local nextSpawnClock = os.clock() + 0.55
	local lastLane = 0

	local function flashLane(lane: number, color: Color3)
		local f = laneFlashes[lane]
		if not f then
			return
		end
		f.BackgroundColor3 = color
		f.BackgroundTransparency = 0.42
		TweenService:Create(f, TweenInfo.new(0.18), { BackgroundTransparency = 1 }):Play()
	end

	local function registerMiss(lane: number?, label: string?)
		combo = 0
		playSfx("miss")
		if lane then
			flashLane(lane, Color3.fromRGB(248, 62, 62))
		else
			for i = 1, 4 do
				flashLane(i, Color3.fromRGB(248, 62, 62))
			end
		end
		spawn2DJudgment(UDim2.new(0.5, 0, 0.42, 0), label or "MISS", Color3.fromRGB(255, 92, 92))
	end

	local function hitLane(lane: number)
		if finishedSent then
			return
		end
		local now = os.clock()
		local best: SekaiNote? = nil
		local bestErr = 999
		for _, n in ipairs(notes) do
			if not n.judged and n.lane == lane then
				local err = math.abs(n.hitTime - now)
				if err < bestErr then
					bestErr = err
					best = n
				end
			end
		end

		if not best or bestErr > 0.24 then
			registerMiss(lane, "MISS (Empty Lane)")
			return
		end

		best.judged = true
		best.frame:Destroy()
		flashLane(lane, LANE_COLORS[lane])

		if bestErr <= 0.065 then
			combo += 1
			currentScore += 1.25
			playSfx("perfect", combo)
			spawn2DJudgment(UDim2.new(0.5, 0, 0.40, 0), string.format("PERFECT! ×%d", combo), Color3.fromRGB(112, 255, 178))
		elseif bestErr <= 0.125 then
			combo += 1
			currentScore += 0.95
			playSfx("hit", combo)
			spawn2DJudgment(UDim2.new(0.5, 0, 0.40, 0), "GREAT!", Color3.fromRGB(108, 224, 255))
		else
			combo += 1
			currentScore += 0.55
			playSfx("hit", combo)
			spawn2DJudgment(UDim2.new(0.5, 0, 0.40, 0), "GOOD", Color3.fromRGB(255, 224, 96))
		end

		if #holds > 0 then
			holdCursor = (holdCursor % #holds) + 1
			local h = holds[holdCursor]
			tweenCharacterTo(h.CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.16)
			emitChalkPuff(h.Position, 10)
			addCameraShake(0.08)
		end
	end

	for lane, btn in ipairs(receptorButtons) do
		local l = lane
		btn.MouseButton1Down:Connect(function()
			hitLane(l)
		end)
	end

	inputBeganConn = UserInputService.InputBegan:Connect(function(input)
		if finishedSent or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		local lane, status = InputValidator.getSekaiLaneForKey(input.KeyCode.Name)
		if status == "ignore" then
			return
		elseif status == "lane" and lane then
			hitLane(lane)
		else
			registerMiss(nil, "WRONG KEY!")
		end
	end)

	local function spawnNote(lane: number)
		local nFrame = Instance.new("Frame")
		nFrame.Size = UDim2.new(0.22, 0, 0, 22)
		nFrame.AnchorPoint = Vector2.new(0.5, 0.5)
		nFrame.Position = UDim2.new((lane - 0.5) * 0.25, 0, -0.05, 0)
		nFrame.BackgroundColor3 = LANE_COLORS[lane]
		nFrame.BorderSizePixel = 0
		nFrame.ZIndex = 3
		makeCorner(nFrame, 6)
		makeStroke(nFrame, Color3.fromRGB(255, 255, 255), 1.8)
		nFrame.Parent = highway

		table.insert(notes, {
			lane = lane,
			hitTime = os.clock() + TRAVEL_SEC,
			frame = nFrame,
			judged = false,
		})
	end

	gameplayConn = RunService.RenderStepped:Connect(function()
		if finishedSent then
			return
		end
		local now = os.clock()
		local elapsed = now - startTime
		if now >= nextSpawnClock and elapsed < (activeDuration - 1.4) then
			local lane = math.random(1, 4)
			if lane == lastLane then
				lane = (lane % 4) + 1
			end
			lastLane = lane
			spawnNote(lane)
			local gap = math.max(0.42, 0.72 - math.min(elapsed, 30) * 0.008)
			nextSpawnClock = now + gap * settings.slabIntervalScale
		end

		for i = #notes, 1, -1 do
			local n = notes[i]
			if n.judged then
				table.remove(notes, i)
				continue
			end
			local timeToHit = n.hitTime - now
			local progress = 1 - (timeToHit / TRAVEL_SEC)
			n.frame.Position = UDim2.new((n.lane - 0.5) * 0.25, 0, progress * JUDGE_Y, 0)
			if timeToHit < -0.22 then
				n.judged = true
				n.frame:Destroy()
				table.remove(notes, i)
				registerMiss(n.lane, "MISS")
			end
		end
	end)
end

-- =========================================================================
-- 2. CAMPUS BOARD (+Reach & +Grip): osu! Style Approach-Circle Aim & Timing
-- =========================================================================
local function runCampusOsu(stationModel: Model)
	local rungs = getOrderedNodes(stationModel, "Rung_")
	if #rungs >= 1 then
		tweenCharacterTo(rungs[1].CFrame * CFrame.new(0, -1.55, -1.55) * CFrame.Angles(0, math.pi, 0), 0.2)
	end

	phaseBadge.Visible = true
	phaseBadge.Text = "OSU! • APPROACH CIRCLES"
	phaseBadge.TextColor3 = Color3.fromRGB(108, 224, 255)
	hintLbl.Text = "Click/Tap circle #1 as the outer approach ring hits the rim! (Or hover + Z)"

	local playfield = Instance.new("Frame")
	playfield.Name = "OsuPlayfield"
	playfield.Size = UDim2.new(0.84, 0, 0.68, 0)
	playfield.AnchorPoint = Vector2.new(0.5, 0.5)
	playfield.Position = UDim2.new(0.5, 0, 0.54, 0)
	playfield.BackgroundColor3 = Color3.fromRGB(12, 16, 26)
	playfield.BackgroundTransparency = 0.72
	playfield.BorderSizePixel = 0
	playfield.Parent = stageFrame
	makeCorner(playfield, 16)
	makeStroke(playfield, Color3.fromRGB(74, 178, 255), 2)

	-- Catch missed clicks outside the circle strictly
	local missCatcher = Instance.new("TextButton")
	missCatcher.Size = UDim2.fromScale(1, 1)
	missCatcher.BackgroundTransparency = 1
	missCatcher.Text = ""
	missCatcher.ZIndex = 1
	missCatcher.Parent = playfield

	type OsuCircle = {
		seq: number,
		pos: Vector2,
		spawnTime: number,
		hitTime: number,
		duration: number,
		container: Frame,
		button: TextButton,
		ring: Frame,
		color: Color3,
		cleared: boolean,
	}

	local palette = {
		Color3.fromRGB(74, 198, 255),
		Color3.fromRGB(255, 118, 168),
		Color3.fromRGB(255, 206, 72),
		Color3.fromRGB(112, 238, 152),
	}

	local circles: { OsuCircle } = {}
	local nextSeq = 1
	local nextExpectedSeq = 1
	local lastPos = Vector2.new(0.5, 0.5)
	local nextSpawn = os.clock() + 0.35
	local rungCursor = 1
	local CIRCLE_PX = settings.circlePixels

	local function recordMiss(worldNormPos: Vector2?, reason: string?)
		combo = 0
		playSfx("miss")
		local p = worldNormPos or Vector2.new(0.5, 0.5)
		spawn2DJudgment(UDim2.new(0.08 + p.X * 0.84, 0, 0.2 + p.Y * 0.68, 0), reason or "✗ MISS", Color3.fromRGB(255, 86, 86))
	end

	local function attemptHit(circle: OsuCircle)
		if finishedSent or circle.cleared then
			return
		end
		if circle.seq ~= nextExpectedSeq then
			recordMiss(circle.pos, "OUT OF ORDER!")
			return
		end

		local err = math.abs(circle.hitTime - os.clock())
		circle.cleared = true
		circle.container:Destroy()
		nextExpectedSeq += 1

		if err <= 0.19 then
			combo += 1
			currentScore += 1.35
			playSfx("perfect", combo)
			spawn2DJudgment(UDim2.new(0.08 + circle.pos.X * 0.84, 0, 0.2 + circle.pos.Y * 0.68, 0), string.format("300! ×%d", combo), Color3.fromRGB(108, 248, 255))
		elseif err <= 0.38 then
			combo += 1
			currentScore += 0.78
			playSfx("hit", combo)
			spawn2DJudgment(UDim2.new(0.08 + circle.pos.X * 0.84, 0, 0.2 + circle.pos.Y * 0.68, 0), "100", Color3.fromRGB(132, 244, 152))
		else
			recordMiss(circle.pos, "TOO EARLY")
			return
		end

		if #rungs > 0 then
			rungCursor = (rungCursor % #rungs) + 1
			local r = rungs[rungCursor]
			tweenCharacterTo(r.CFrame * CFrame.new(0, -1.55, -1.55) * CFrame.Angles(0, math.pi, 0), 0.16)
			emitChalkPuff(r.Position, 14)
			addCameraShake(0.14)
		end
	end

	local function spawnCircle()
		local distScale = math.min(0.36, 0.16 + combo * 0.015)
		local angle = math.random() * math.pi * 2
		local nx = math.clamp(lastPos.X + math.cos(angle) * distScale, 0.14, 0.86)
		local ny = math.clamp(lastPos.Y + math.sin(angle) * distScale, 0.18, 0.82)
		lastPos = Vector2.new(nx, ny)

		local approachDur = math.max(0.88, 1.38 - math.min(combo, 18) * 0.025) * settings.approachTimeScale
		local seq = nextSeq
		nextSeq += 1
		local col = palette[(seq % #palette) + 1]

		local holder = Instance.new("Frame")
		holder.Size = UDim2.new(0, CIRCLE_PX, 0, CIRCLE_PX)
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.fromScale(nx, ny)
		holder.BackgroundTransparency = 1
		holder.ZIndex = 200 - (seq % 150)
		holder.Parent = playfield

		local ring = Instance.new("Frame")
		ring.Size = UDim2.new(0, CIRCLE_PX * 2.2, 0, CIRCLE_PX * 2.2)
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.Position = UDim2.fromScale(0.5, 0.5)
		ring.BackgroundTransparency = 1
		ring.ZIndex = holder.ZIndex - 1
		makeCorner(ring, 999)
		makeStroke(ring, Color3.fromRGB(255, 255, 255), 3)
		ring.Parent = holder

		local btn = Instance.new("TextButton")
		btn.Size = UDim2.fromScale(1, 1)
		btn.BackgroundColor3 = col
		btn.BackgroundTransparency = 0.15
		btn.Text = tostring(((seq - 1) % 9) + 1)
		btn.TextColor3 = Color3.fromRGB(16, 20, 28)
		btn.FontFace = Font.fromEnum(Enum.Font.GothamBold)
		btn.TextSize = 26
		btn.BorderSizePixel = 0
		btn.ZIndex = holder.ZIndex
		makeCorner(btn, 999)
		makeStroke(btn, Color3.fromRGB(255, 255, 255), 3.5)
		btn.Parent = holder

		local circle: OsuCircle = {
			seq = seq,
			pos = lastPos,
			spawnTime = os.clock(),
			hitTime = os.clock() + approachDur,
			duration = approachDur,
			container = holder,
			button = btn,
			ring = ring,
			color = col,
			cleared = false,
		}
		table.insert(circles, circle)

		btn.MouseButton1Down:Connect(function()
			attemptHit(circle)
		end)
	end

	missCatcher.MouseButton1Down:Connect(function()
		recordMiss(nil, "✗ MISS (Missed Circle)")
	end)

	-- Strict osu! keyboard support: only Z when hovering directly over the active circle!
	inputBeganConn = UserInputService.InputBegan:Connect(function(input)
		if finishedSent or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		if InputValidator.isIgnoredKey(input.KeyCode.Name) then
			return
		end
		if input.KeyCode == Enum.KeyCode.Z then
			local mPos = UserInputService:GetMouseLocation()
			for _, c in ipairs(circles) do
				if not c.cleared and c.seq == nextExpectedSeq then
					local absPos = c.button.AbsolutePosition
					local absSize = c.button.AbsoluteSize
					local center = absPos + absSize * 0.5
					if (mPos - center).Magnitude <= (CIRCLE_PX * 0.72) then
						attemptHit(c)
						return
					end
				end
			end
			recordMiss(nil, "AIM AT CIRCLE!")
		else
			recordMiss(nil, "WRONG KEY!")
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function()
		if finishedSent then
			return
		end
		local now = os.clock()
		local elapsed = now - startTime
		if now >= nextSpawn and elapsed < (activeDuration - 1.2) then
			spawnCircle()
			local interval = math.max(0.62, 1.08 - math.min(combo, 16) * 0.025)
			nextSpawn = now + interval
		end

		for i = #circles, 1, -1 do
			local c = circles[i]
			if c.cleared then
				table.remove(circles, i)
				continue
			end
			local frac = (c.hitTime - now) / c.duration
			if frac < -0.32 then
				c.cleared = true
				c.container:Destroy()
				table.remove(circles, i)
				if c.seq == nextExpectedSeq then
					nextExpectedSeq += 1
				end
				recordMiss(c.pos, "✗ MISSED")
			else
				local clamped = math.max(0, frac)
				local px = CIRCLE_PX + clamped * CIRCLE_PX * 1.45
				c.ring.Size = UDim2.new(0, px, 0, px)
				local st = c.ring:FindFirstChildOfClass("UIStroke")
				if st then
					st.Color = if math.abs(frac) <= 0.16 then Color3.fromRGB(98, 255, 162) else Color3.fromRGB(255, 255, 255)
				end
			end
		end
	end)
end

-- =========================================================================
-- 3. DYNO PADS (+Jump & +Reach): Vertical Precision Charge & Launch Bar
-- =========================================================================
local function runDynoChargeLaunch(stationModel: Model)
	local targets = getOrderedNodes(stationModel, "Target_")
	local dots = getOrderedNodes(stationModel, "ArcDot_")
	local mountAnchor = if burst then burst.origin else stationModel:FindFirstChild("MountAnchor")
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

	phaseBadge.Visible = true
	phaseBadge.Text = "HOLD TO CHARGE • RELEASE IN GREEN"
	phaseBadge.TextColor3 = Color3.fromRGB(255, 204, 86)
	hintLbl.Text = "HOLD Space or Launch Button to charge — RELEASE inside the moving green Sweet Spot!"

	-- Vertical Power Meter
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(0, 60, 0, 270)
	bar.AnchorPoint = Vector2.new(1, 0.5)
	bar.Position = UDim2.new(1, -46, 0.54, 0)
	bar.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
	bar.BorderSizePixel = 0
	bar.Parent = stageFrame
	makeCorner(bar, 12)
	local barStroke = makeStroke(bar, Color3.fromRGB(255, 168, 52), 2.5)

	local sweetZone = Instance.new("Frame")
	sweetZone.Size = UDim2.new(1, -6, settings.dynoZoneWidth, 0)
	sweetZone.AnchorPoint = Vector2.new(0.5, 0.5)
	sweetZone.Position = UDim2.new(0.5, 0, 0.30, 0)
	sweetZone.BackgroundColor3 = Color3.fromRGB(82, 242, 142)
	sweetZone.BackgroundTransparency = 0.25
	sweetZone.BorderSizePixel = 0
	makeCorner(sweetZone, 8)
	sweetZone.Parent = bar

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(1, -8, 0.05, 0)
	fill.AnchorPoint = Vector2.new(0.5, 1)
	fill.Position = UDim2.new(0.5, 0, 1, -4)
	fill.BackgroundColor3 = Color3.fromRGB(255, 188, 58)
	fill.BorderSizePixel = 0
	fill.ZIndex = 2
	makeCorner(fill, 8)
	fill.Parent = bar

	local launchBtn = Instance.new("TextButton")
	launchBtn.Size = UDim2.new(0, 180, 0, 62)
	launchBtn.AnchorPoint = Vector2.new(1, 1)
	launchBtn.Position = UDim2.new(1, -130, 1, -82)
	launchBtn.BackgroundColor3 = Color3.fromRGB(238, 138, 42)
	launchBtn.Text = "HOLD & RELEASE"
	launchBtn.TextColor3 = Color3.fromRGB(16, 20, 28)
	launchBtn.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	launchBtn.TextSize = 15
	launchBtn.BorderSizePixel = 0
	makeCorner(launchBtn, 12)
	makeStroke(launchBtn, Color3.fromRGB(255, 232, 168), 2)
	launchBtn.Parent = stageFrame

	local startCF = mountAnchor.CFrame
	local targetIdx = 2
	local sweetCenter = 0.72
	local sweetHalf = sweetZone.Size.Y.Scale / 2
	local charge = 0
	local charging = false
	local launching = false
	local tClock = 0
	local highlight: Highlight? = nil

	local function selectTarget()
		if highlight then
			highlight:Destroy()
			highlight = nil
		end
		targetIdx = math.random(1, #targets)
		highlight = createHoldHighlight(targets[targetIdx], Color3.fromRGB(255, 174, 52), Color3.fromRGB(255, 255, 255))
		for _, d in ipairs(dots) do
			d.Transparency = 1
		end
	end

	local function updateArcDots(power: number)
		local p0 = startCF.Position
		local tgtPos = targets[targetIdx].Position
		local maxReach = math.clamp(power / math.max(0.4, sweetCenter), 0.1, 1.25)
		local p2 = p0:Lerp(tgtPos, maxReach)
		local ctrl = Vector3.new((p0.X + p2.X) * 0.5, math.max(p0.Y, p2.Y) + 3.2 * maxReach, (p0.Z + p2.Z) * 0.5)
		local inSweet = math.abs(power - sweetCenter) <= sweetHalf
		local col = if inSweet then Color3.fromRGB(98, 248, 148) elseif power > sweetCenter + sweetHalf then Color3.fromRGB(255, 92, 86) else Color3.fromRGB(255, 208, 72)

		for i, dot in ipairs(dots) do
			local t = i / (#dots + 1)
			local u = 1 - t
			dot.CFrame = CFrame.new((u * u) * p0 + (2 * u * t) * ctrl + (t * t) * p2)
			dot.Color = col
			dot.Transparency = if power > 0.03 then 0.15 else 1
		end
	end

	local launchRound = activeRoundId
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
		local err = math.abs(pwr - sweetCenter)
		local stuckPerfect = err <= sweetHalf
		local stuckGood = (not stuckPerfect) and err <= (sweetHalf + 0.10)
		local travelFrac = if stuckPerfect then 1.0 elseif stuckGood then 0.92 else math.clamp(pwr / math.max(0.4, sweetCenter), 0.25, 1.15)
		local destPos = p0:Lerp(tgt.Position, travelFrac)
		local hrp = getCharacterRoot()
		playSfx("jump")

		task.spawn(function()
			local dur = 0.34
			local tStart = os.clock()
			local ctrl = Vector3.new((p0.X + destPos.X) * 0.5, math.max(p0.Y, destPos.Y) + 3.4, (p0.Z + destPos.Z) * 0.5)
			while os.clock() - tStart < dur and not finishedSent and launchRound == activeRoundId do
				local a = math.clamp((os.clock() - tStart) / dur, 0, 1)
				local u = 1 - a
				if hrp then
					hrp.CFrame = CFrame.new((u * u) * p0 + (2 * u * a) * ctrl + (a * a) * destPos) * (startCF - startCF.Position)
				end
				RunService.RenderStepped:Wait()
			end
			if finishedSent or launchRound ~= activeRoundId then
				return
			end
			if stuckPerfect then
				combo += 1
				currentScore += 1.45
				emitChalkPuff(tgt.Position, 24)
				addCameraShake(0.4)
				playSfx("perfect", combo)
				playSfx("land")
				spawnFloatingPopup(tgt.Position, string.format("DYNO STICK! ×%d", combo), Color3.fromRGB(108, 255, 158))
			elseif stuckGood then
				combo += 1
				currentScore += 0.85
				emitChalkPuff(tgt.Position, 12)
				addCameraShake(0.2)
				playSfx("hit", combo)
				spawnFloatingPopup(tgt.Position, "NICE CATCH!", Color3.fromRGB(255, 224, 96))
			else
				combo = 0
				playSfx("miss")
				barStroke.Color = Color3.fromRGB(248, 62, 62)
				spawnFloatingPopup(destPos, if pwr > sweetCenter then "OVERCHARGED!" else "UNDERCHARGED!", Color3.fromRGB(255, 102, 102))
				task.delay(0.3, function()
					if barStroke.Parent then
						barStroke.Color = Color3.fromRGB(255, 168, 52)
					end
				end)
			end
			task.wait(0.28)
			if not finishedSent and launchRound == activeRoundId then
				tweenCharacterTo(startCF, 0.22)
				selectTarget()
				launching = false
			end
		end)
	end

	tweenCharacterTo(startCF, 0.2)
	selectTarget()

	launchBtn.MouseButton1Down:Connect(function()
		if not launching and not finishedSent then
			charging = true
			charge = 0.04
		end
	end)
	launchBtn.MouseButton1Up:Connect(function()
		if charging then
			releaseLaunch()
		end
	end)

	inputBeganConn = UserInputService.InputBegan:Connect(function(input)
		if finishedSent or launching or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.UserInputType == Enum.UserInputType.Keyboard then
			local res = InputValidator.validateHoldReleaseKey(input.KeyCode.Name)
			if res == "valid" then
				charging = true
				charge = 0.04
			elseif res == "mistake" then
				combo = 0
				playSfx("buzz")
				spawn2DJudgment(UDim2.new(0.5, 0, 0.42, 0), "HOLD SPACE!", Color3.fromRGB(255, 102, 102))
			end
		elseif (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) and not charging then
			charging = true
			charge = 0.04
		end
	end)
	inputEndedConn = UserInputService.InputEnded:Connect(function(input)
		if not charging then
			return
		end
		if input.KeyCode == Enum.KeyCode.Space or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			releaseLaunch()
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		tClock += dt
		sweetCenter = 0.62 + math.sin(tClock * settings.dynoTargetSpeed) * 0.20
		sweetZone.Position = UDim2.new(0.5, 0, 1 - sweetCenter, 0)

		if charging and not launching then
			charge = math.min(1.06, charge + dt * settings.chargeSpeed)
			local hrp = getCharacterRoot()
			if hrp then
				hrp.CFrame = startCF * CFrame.new(0, -math.min(1.1, charge * 1.1), 0)
			end
			updateArcDots(charge)
			if charge >= 1.06 then
				releaseLaunch()
			end
		end

		fill.Size = UDim2.new(1, -8, math.clamp(charge, 0.02, 1), -8)
		fill.BackgroundColor3 = if math.abs(charge - sweetCenter) <= sweetHalf
			then Color3.fromRGB(82, 248, 146)
			elseif charge > sweetCenter + sweetHalf then Color3.fromRGB(248, 86, 82)
			else Color3.fromRGB(255, 198, 62)
	end)
end

-- =========================================================================
-- 4. HANGBOARD (+Grip & +Technique): Tension Zone Balance + Pump Meter
-- =========================================================================
local function runHangboardTension(stationModel: Model)
	local fb = stationModel:FindFirstChild("InteractiveNodes") and stationModel.InteractiveNodes:FindFirstChild("Fingerboard")
	local statusBar = stationModel:FindFirstChild("InteractiveNodes") and stationModel.InteractiveNodes:FindFirstChild("GripStatusBar")
	local mountAnchor = stationModel:FindFirstChild("MountAnchor")
	if not fb or not fb:IsA("BasePart") or not mountAnchor or not mountAnchor:IsA("BasePart") then
		return
	end
	if statusBar and statusBar:IsA("BasePart") then
		recordPartOriginal(statusBar)
	end

	phaseBadge.Visible = true
	hintLbl.Text = "HOLD Space / Touch to keep marker inside the drifting GREEN zone • RELEASE on SHAKE OUT!"

	-- Vertical Grip-Tension Balance Gauge (Right)
	local tBar = Instance.new("Frame")
	tBar.Size = UDim2.new(0, 56, 0, 260)
	tBar.AnchorPoint = Vector2.new(1, 0.5)
	tBar.Position = UDim2.new(1, -48, 0.53, 0)
	tBar.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
	tBar.BorderSizePixel = 0
	tBar.Parent = stageFrame
	makeCorner(tBar, 12)
	makeStroke(tBar, Color3.fromRGB(240, 88, 88), 2)
	makeText(tBar, "GRIP", UDim2.new(1, 0, 0, 18), UDim2.new(0, 0, 1, 4), Color3.fromRGB(255, 255, 255), 11, true)

	local greenZone = Instance.new("Frame")
	greenZone.Size = UDim2.new(1, -6, settings.gripZoneWidth, 0)
	greenZone.AnchorPoint = Vector2.new(0.5, 0.5)
	greenZone.Position = UDim2.new(0.5, 0, 0.5, 0)
	greenZone.BackgroundColor3 = Color3.fromRGB(78, 232, 136)
	greenZone.BackgroundTransparency = 0.25
	greenZone.BorderSizePixel = 0
	makeCorner(greenZone, 8)
	greenZone.Parent = tBar

	local marker = Instance.new("Frame")
	marker.Size = UDim2.new(1, 12, 0, 12)
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Position = UDim2.new(0.5, 0, 0.5, 0)
	marker.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	marker.BorderSizePixel = 0
	marker.ZIndex = 3
	makeCorner(marker, 4)
	marker.Parent = tBar

	-- Vertical Heat / Forearm Pump Meter (Left)
	local pBar = Instance.new("Frame")
	pBar.Size = UDim2.new(0, 38, 0, 260)
	pBar.AnchorPoint = Vector2.new(0, 0.5)
	pBar.Position = UDim2.new(0, 48, 0.53, 0)
	pBar.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
	pBar.BorderSizePixel = 0
	pBar.Parent = stageFrame
	makeCorner(pBar, 10)
	makeStroke(pBar, Color3.fromRGB(255, 138, 62), 2)
	makeText(pBar, "PUMP", UDim2.new(1.5, 0, 0, 18), UDim2.new(-0.25, 0, 1, 4), Color3.fromRGB(255, 198, 128), 11, true)

	local pumpFill = Instance.new("Frame")
	pumpFill.Size = UDim2.new(1, -6, 0.25, 0)
	pumpFill.AnchorPoint = Vector2.new(0.5, 1)
	pumpFill.Position = UDim2.new(0.5, 0, 1, -3)
	pumpFill.BackgroundColor3 = Color3.fromRGB(255, 168, 56)
	pumpFill.BorderSizePixel = 0
	makeCorner(pumpFill, 7)
	pumpFill.Parent = pBar

	local holdPad = Instance.new("TextButton")
	holdPad.Size = UDim2.new(0, 174, 0, 62)
	holdPad.AnchorPoint = Vector2.new(1, 1)
	holdPad.Position = UDim2.new(1, -126, 1, -82)
	holdPad.BackgroundColor3 = Color3.fromRGB(228, 72, 76)
	holdPad.Text = "HOLD TO GRIP"
	holdPad.TextColor3 = Color3.fromRGB(255, 255, 255)
	holdPad.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	holdPad.TextSize = 15
	holdPad.BorderSizePixel = 0
	makeCorner(holdPad, 12)
	makeStroke(holdPad, Color3.fromRGB(255, 196, 196), 2)
	holdPad.Parent = stageFrame

	local holding = false
	local tension = 0.45
	local zoneCenter = 0.5
	local heat = 0.2
	local isRest = false
	local phaseTimer = 4.5
	local chalkCooldown = 0
	local elapsedClock = 0
	local hangCF = mountAnchor.CFrame

	local function setPhase(rest: boolean)
		isRest = rest
		if rest then
			phaseTimer = 2.4
			phaseBadge.Text = "SHAKE OUT / CHALK UP! (RELEASE)"
			phaseBadge.TextColor3 = Color3.fromRGB(108, 248, 158)
			if statusBar and statusBar:IsA("BasePart") then
				statusBar.Color = Color3.fromRGB(82, 242, 138)
			end
			tweenCharacterTo(hangCF * CFrame.new(0, -0.75, -0.35), 0.18)
		else
			phaseTimer = 4.2
			phaseBadge.Text = "BALANCE GRIP IN GREEN ZONE!"
			phaseBadge.TextColor3 = Color3.fromRGB(255, 124, 124)
			if statusBar and statusBar:IsA("BasePart") then
				statusBar.Color = Color3.fromRGB(244, 88, 88)
			end
			tweenCharacterTo(hangCF * CFrame.new(0, 0.2, 0), 0.16)
		end
	end

	tweenCharacterTo(hangCF, 0.2)
	setPhase(false)

	holdPad.MouseButton1Down:Connect(function()
		holding = true
	end)
	holdPad.MouseButton1Up:Connect(function()
		holding = false
	end)
	holdPad.MouseLeave:Connect(function()
		holding = false
	end)

	inputBeganConn = UserInputService.InputBegan:Connect(function(input)
		if finishedSent or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.UserInputType == Enum.UserInputType.Keyboard then
			local res = InputValidator.validateHoldReleaseKey(input.KeyCode.Name)
			if res == "valid" then
				holding = true
			elseif res == "mistake" then
				combo = 0
				heat = math.min(1.0, heat + 0.08)
				playSfx("buzz")
				spawn2DJudgment(UDim2.new(0.5, 0, 0.42, 0), "USE SPACE!", Color3.fromRGB(255, 102, 102))
			end
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			holding = true
		end
	end)
	inputEndedConn = UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Space or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			holding = false
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		elapsedClock += dt
		phaseTimer -= dt
		if phaseTimer <= 0 then
			setPhase(not isRest)
		end

		zoneCenter = 0.5 + math.sin(elapsedClock * settings.gripTargetSpeed) * 0.28
		greenZone.Position = UDim2.new(0.5, 0, 1 - zoneCenter, 0)

		local vel = if holding then 0.72 else -0.58
		tension = math.clamp(tension + vel * dt, 0.04, 0.96)
		marker.Position = UDim2.new(0.5, 0, 1 - tension, 0)

		if isRest then
			if not holding then
				heat = math.max(0.04, heat - dt * 0.45)
				currentScore += dt * 1.15
				chalkCooldown += dt
				if chalkCooldown >= 0.75 then
					chalkCooldown = 0
					emitChalkPuff(fb.Position - Vector3.new(0, 1.0, 0), 12)
					spawnFloatingPopup(fb.Position, "CHALK UP!", Color3.fromRGB(112, 248, 158))
					playSfx("hit", combo)
				end
			else
				heat = math.min(1.0, heat + dt * 0.28)
				combo = 0
			end
		else
			if math.abs(tension - zoneCenter) <= greenZone.Size.Y.Scale / 2 and heat < 0.98 then
				heat = math.min(1.0, heat + dt * 0.18)
				currentScore += dt * 1.15
				if math.floor(currentScore) > combo * 3 then
					combo += 1
				end
			else
				heat = math.min(1.0, heat + dt * (if holding then 0.24 else 0.04))
			end
			if heat >= 0.99 then
				combo = 0
				heat = 0.42
				addCameraShake(0.32)
				playSfx("buzz")
				spawnFloatingPopup(fb.Position, "PUMPED OUT!", Color3.fromRGB(255, 102, 102))
			end
		end

		pumpFill.Size = UDim2.new(1, -6, math.clamp(heat, 0.03, 1), -6)
		pumpFill.BackgroundColor3 = if isRest
			then Color3.fromRGB(92, 242, 146)
			elseif heat > 0.78 then Color3.fromRGB(246, 82, 76)
			else Color3.fromRGB(255, 178, 68)
	end)
end

-- =========================================================================
-- 5. TRAVERSE WALL (+Endurance & +Jump): Strict Directional Combo & Pacing
-- =========================================================================
local function runTraverseComboPacing(stationModel: Model)
	local holds = getOrderedNodes(stationModel, "TraverseHold_")
	if #holds < 2 then
		return
	end
	for _, h in ipairs(holds) do
		recordPartOriginal(h)
	end

	phaseBadge.Visible = true
	hintLbl.Text = "SPRINT: Press exact arrows in order (WASD/Arrows or Mobile Pad) • BREATHE: Hands OFF!"

	-- Arrow Combo Strip
	local seqFrame = Instance.new("Frame")
	seqFrame.Size = UDim2.new(0, 380, 0, 74)
	seqFrame.AnchorPoint = Vector2.new(0.5, 0)
	seqFrame.Position = UDim2.new(0.5, 0, 0, 146)
	seqFrame.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
	seqFrame.BackgroundTransparency = 0.14
	seqFrame.BorderSizePixel = 0
	seqFrame.Parent = stageFrame
	makeCorner(seqFrame, 12)
	local seqStroke = makeStroke(seqFrame, Color3.fromRGB(184, 128, 255), 2)

	local seqLayout = Instance.new("UIListLayout")
	seqLayout.FillDirection = Enum.FillDirection.Horizontal
	seqLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	seqLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	seqLayout.Padding = UDim.new(0, 10)
	seqLayout.Parent = seqFrame

	-- Horizontal Stamina Pacing Bar
	local stamBg = Instance.new("Frame")
	stamBg.Size = UDim2.new(0, 340, 0, 20)
	stamBg.AnchorPoint = Vector2.new(0.5, 1)
	stamBg.Position = UDim2.new(0.5, 0, 1, -148)
	stamBg.BackgroundColor3 = Color3.fromRGB(18, 24, 34)
	stamBg.BorderSizePixel = 0
	stamBg.Parent = stageFrame
	makeCorner(stamBg, 8)
	makeStroke(stamBg, Color3.fromRGB(110, 120, 144), 1.5)

	local stamFill = Instance.new("Frame")
	stamFill.Size = UDim2.new(1, 0, 1, 0)
	stamFill.BackgroundColor3 = Color3.fromRGB(184, 128, 255)
	stamFill.BorderSizePixel = 0
	makeCorner(stamFill, 8)
	stamFill.Parent = stamBg
	makeText(stamBg, "PACING STAMINA", UDim2.fromScale(1, 1), UDim2.new(0, 0, 0, 0), Color3.fromRGB(255, 255, 255), 11, true)

	-- Strict 4-direction Mobile Pad
	local mobilePad = Instance.new("Frame")
	mobilePad.Size = UDim2.new(0, 310, 0, 62)
	mobilePad.AnchorPoint = Vector2.new(0.5, 1)
	mobilePad.Position = UDim2.new(0.5, 0, 1, -78)
	mobilePad.BackgroundTransparency = 1
	mobilePad.Parent = stageFrame

	local padDirs: { { dir: InputValidator.Direction, txt: string } } = {
		{ dir = "LEFT", txt = "← [A]" },
		{ dir = "UP", txt = "↑ [W]" },
		{ dir = "DOWN", txt = "↓ [S]" },
		{ dir = "RIGHT", txt = "→ [D]" },
	}

	local ALL_DIRS: { InputValidator.Direction } = { "LEFT", "RIGHT", "UP", "DOWN" }
	local sequence: { InputValidator.Direction } = {}
	local tiles: { TextLabel } = {}
	local stepIndex = 1
	local recoverTimer = 0
	local holdIdx = 1
	local travelDir = 1
	local stamina = 1.0
	local highlight: Highlight? = nil

	local function refreshHighlight()
		if highlight then
			highlight:Destroy()
			highlight = nil
		end
		local h = holds[holdIdx]
		if recoverTimer > 0 then
			highlight = createHoldHighlight(h, Color3.fromRGB(82, 242, 142), Color3.fromRGB(255, 255, 255))
		else
			highlight = createHoldHighlight(h, Color3.fromRGB(192, 132, 255), Color3.fromRGB(255, 255, 255))
		end
	end

	local function rebuildSequence()
		for _, t in ipairs(tiles) do
			t:Destroy()
		end
		table.clear(tiles)
		table.clear(sequence)

		local len = settings.comboLength
		for i = 1, len do
			local d = ALL_DIRS[math.random(1, #ALL_DIRS)]
			sequence[i] = d
			local tile = Instance.new("TextLabel")
			tile.Size = UDim2.new(0, 50, 0, 52)
			tile.BackgroundColor3 = Color3.fromRGB(36, 44, 62)
			tile.Text = InputValidator.getDirectionArrow(d)
			tile.TextColor3 = Color3.fromRGB(255, 255, 255)
			tile.FontFace = Font.fromEnum(Enum.Font.GothamBold)
			tile.TextSize = 26
			tile.BorderSizePixel = 0
			makeCorner(tile, 10)
			makeStroke(tile, Color3.fromRGB(102, 114, 142), 2)
			tile.Parent = seqFrame
			tiles[i] = tile
		end
		stepIndex = 1
		if tiles[1] then
			tiles[1].BackgroundColor3 = Color3.fromRGB(142, 84, 224)
		end
	end

	local function enterRecover()
		recoverTimer = 2.6
		phaseBadge.Text = "BREATHE / HOLD STILL (NO KEYS!)"
		phaseBadge.TextColor3 = Color3.fromRGB(108, 248, 162)
		seqStroke.Color = Color3.fromRGB(92, 242, 146)
		for _, tile in ipairs(tiles) do
			tile.BackgroundColor3 = Color3.fromRGB(32, 74, 48)
		end
		refreshHighlight()
		spawnFloatingPopup(holds[holdIdx].Position, "BREATHE...", Color3.fromRGB(108, 248, 162))
	end

	local function enterSprint()
		recoverTimer = 0
		phaseBadge.Text = "SPRINT: PRESS ARROWS IN ORDER!"
		phaseBadge.TextColor3 = Color3.fromRGB(204, 152, 255)
		seqStroke.Color = Color3.fromRGB(184, 128, 255)
		rebuildSequence()
		refreshHighlight()
	end

	local function flashWrongTile(msg: string)
		combo = 0
		stamina = math.max(0.06, stamina - 0.10)
		playSfx("buzz")
		seqStroke.Color = Color3.fromRGB(248, 62, 62)
		local activeTile = tiles[stepIndex]
		if activeTile then
			activeTile.BackgroundColor3 = Color3.fromRGB(228, 52, 56)
		end
		spawn2DJudgment(UDim2.new(0.5, 0, 0.36, 0), msg, Color3.fromRGB(255, 92, 92))
		task.delay(0.28, function()
			if seqStroke.Parent then
				seqStroke.Color = if recoverTimer > 0 then Color3.fromRGB(92, 242, 146) else Color3.fromRGB(184, 128, 255)
			end
			if activeTile and activeTile.Parent and recoverTimer <= 0 then
				activeTile.BackgroundColor3 = Color3.fromRGB(142, 84, 224)
			end
		end)
	end

	local function handleDirAttempt(dirPressed: InputValidator.Direction?)
		if finishedSent then
			return
		end
		if recoverTimer > 0 then
			flashWrongTile("HOLD STILL! DON'T PRESS!")
			return
		end
		local required = sequence[stepIndex]
		if not dirPressed or dirPressed ~= required then
			flashWrongTile("WRONG! NEED " .. InputValidator.getDirectionArrow(required))
			return
		end

		-- Exact strict match!
		tiles[stepIndex].BackgroundColor3 = Color3.fromRGB(54, 188, 108)
		combo += 1
		currentScore += 1.05
		stamina = math.max(0.06, stamina - 0.11)

		local nextH = holdIdx + travelDir
		if nextH > #holds or nextH < 1 then
			travelDir = -travelDir
			nextH = holdIdx + travelDir
		end
		holdIdx = nextH
		local h = holds[holdIdx]
		tweenCharacterTo(h.CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.15)
		emitChalkPuff(h.Position, 12)
		playSfx("hit", combo)
		addCameraShake(0.08)

		stepIndex += 1
		if stepIndex > #sequence then
			enterRecover()
		else
			tiles[stepIndex].BackgroundColor3 = Color3.fromRGB(142, 84, 224)
			refreshHighlight()
		end
	end

	for i, spec in ipairs(padDirs) do
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0, 70, 0, 56)
		btn.Position = UDim2.new(0, (i - 1) * 80, 0, 0)
		btn.BackgroundColor3 = Color3.fromRGB(48, 56, 78)
		btn.Text = spec.txt
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		btn.FontFace = Font.fromEnum(Enum.Font.GothamBold)
		btn.TextSize = 14
		btn.BorderSizePixel = 0
		makeCorner(btn, 10)
		makeStroke(btn, Color3.fromRGB(184, 128, 255), 1.8)
		btn.Parent = mobilePad
		local d = spec.dir
		btn.MouseButton1Down:Connect(function()
			handleDirAttempt(d)
		end)
	end

	tweenCharacterTo(holds[1].CFrame * CFrame.new(0, -1.35, -1.45) * CFrame.Angles(0, math.pi, 0), 0.2)
	enterSprint()

	inputBeganConn = UserInputService.InputBegan:Connect(function(input)
		if finishedSent or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		if InputValidator.isIgnoredKey(input.KeyCode.Name) then
			return
		end
		if recoverTimer > 0 then
			flashWrongTile("HOLD STILL! BREATHE!")
			return
		end
		local required = sequence[stepIndex]
		local status = InputValidator.validateSingleDirectionKey(input.KeyCode.Name, required)
		if status == "match" then
			handleDirAttempt(required)
		else
			flashWrongTile("WRONG! NEED " .. InputValidator.getDirectionArrow(required))
		end
	end)

	gameplayConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		if recoverTimer > 0 then
			recoverTimer -= dt
			stamina = math.min(1.0, stamina + dt * 0.44)
			currentScore += dt * 0.55
			if recoverTimer <= 0 then
				emitChalkPuff(holds[holdIdx].Position, 10)
				enterSprint()
			end
		end
		stamFill.Size = UDim2.new(math.clamp(stamina, 0.02, 1), 0, 1, 0)
		stamFill.BackgroundColor3 = if recoverTimer > 0
			then Color3.fromRGB(92, 242, 146)
			elseif stamina < 0.25 then Color3.fromRGB(244, 92, 86)
			else Color3.fromRGB(184, 128, 255)
	end)
end

local function beginRound(payload: { [string]: any }, mountain: Model?)
	clearRoundVisuals()
	if savedCameraType then restoreCameraAndPrompts() end
	summaryCard.Visible = false

	activeRoundId = payload.roundId
	activeStat = payload.statId
	activeSecondaryStat = payload.secondaryStatId or (GymTiers.getSecondaryStat(tostring(activeStat)) :: Stats.StatId?)
	local difficulty = payload.difficulty or GymTiers.difficulty(payload.level)
	settings = GymTiers.stationSettings(difficulty)
	activeDuration = payload.duration or 45
	activeTargetScore = payload.targetScore or 30
	currentScore = 0
	combo = 0
	finishedSent = false
	startTime = os.clock()

	local world = Workspace:FindFirstChild("CruxWorld")
	local gym = world and world:FindFirstChild("ClimbingGym")
	local station = gym and gym:FindFirstChild("GymStation_" .. tostring(activeStat))
	activeStationModel = if mountain then mountain elseif station and station:IsA("Model") then station else nil

	local priDef = Stats.DEFINITIONS[activeStat :: Stats.StatId]
	local secDef = if activeSecondaryStat then Stats.DEFINITIONS[activeSecondaryStat] else nil
	titleLbl.Text = string.format("%s • %s", payload.stationName, GymTiers.tier(difficulty))
	dualTagLbl.Text = string.format(
		"+%s (100%%) & +%s (50%%)",
		if priDef then priDef.displayName else tostring(activeStat),
		if secDef then secDef.displayName else "?"
	)
	dualTagLbl.Text = if burst then "Complete the hold challenge" else string.format("Lv %d  •  %s", payload.level, dualTagLbl.Text)
	exitBtn.Text = if burst then "Exit Climb" else "Leave Training"
	topBar.Visible = true
	bottomHint.Visible = true
	stageFrame.Visible = true
	ProximityPromptService.Enabled = false

	if activeStationModel then
		if not burst then startCameraFollow(activeStationModel) end
		if activeStat == "Technique" then
			runSlabSekai(activeStationModel)
		elseif activeStat == "Reach" then
			runCampusOsu(activeStationModel)
		elseif activeStat == "Jump" then
			runDynoChargeLaunch(activeStationModel)
		elseif activeStat == "Grip" then
			runHangboardTension(activeStationModel)
		elseif activeStat == "Endurance" then
			runTraverseComboPacing(activeStationModel)
		end
	end

	task.spawn(function()
		local rId = activeRoundId
		while activeRoundId == rId and not finishedSent do
			local elapsed = os.clock() - startTime
			updateTopHUD(elapsed)
			if elapsed >= activeDuration or (burst and currentScore >= activeTargetScore) then
				finishRound()
				break
			end
			task.wait(0.08)
		end
	end)
end

function GymMinigameController.stopBurst()
	if burst then closeMinigame() end
end

function GymMinigameController.startBurst(payload, mountain: Model, context: Burst)
	GymMinigameController.stopBurst()
	burst = context
	beginRound(payload, mountain)
end

function GymMinigameController.init()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "CruxGymMinigame"
	screenGui.ResetOnSpawn = false
	screenGui.DisplayOrder = 10
	screenGui.Parent = playerGui

	-- Container holding per-minigame interactive UI
	stageFrame = Instance.new("Frame")
	stageFrame.Name = "MinigameStage"
	stageFrame.Size = UDim2.fromScale(1, 1)
	stageFrame.BackgroundTransparency = 1
	stageFrame.Visible = false
	stageFrame.Parent = screenGui

	-- Slim dual-stat top action pill
	topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(1, -12, 0, 64)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(560, 64)
	limit.Parent = topBar
	topBar.AnchorPoint = Vector2.new(0.5, 0)
	topBar.Position = UDim2.new(0.5, 0, 0, 72)
	topBar.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
	topBar.BackgroundTransparency = 0.12
	topBar.BorderSizePixel = 0
	topBar.Visible = false
	topBar.ZIndex = 20
	topBar.Parent = screenGui
	makeCorner(topBar, 12)
	makeStroke(topBar, Color3.fromRGB(218, 52, 56), 1.8)

	titleLbl = makeText(topBar, "Station", UDim2.new(0.42, 0, 0, 20), UDim2.new(0, 14, 0, 5), Color3.fromRGB(255, 255, 255), 15, true, Enum.TextXAlignment.Left)
	dualTagLbl = makeText(topBar, "+Primary & +Secondary", UDim2.new(0.48, 0, 0, 16), UDim2.new(0, 14, 0, 25), Color3.fromRGB(118, 224, 255), 11, true, Enum.TextXAlignment.Left)
	timerLbl = makeText(topBar, "45.0s", UDim2.new(0, 62, 0, 22), UDim2.new(0.47, 0, 0, 6), Color3.fromRGB(255, 226, 108), 15, true)
	xpLbl = makeText(topBar, "+0 / +0 XP (1.00x)", UDim2.new(0.47, -14, 0, 18), UDim2.new(0.5, 0, 0, 26), Color3.fromRGB(112, 248, 156), 12, true, Enum.TextXAlignment.Right)

	exitBtn = Instance.new("TextButton")
	exitBtn.Size = UDim2.new(0, 82, 0, 26)
	exitBtn.Position = UDim2.new(1, -90, 0, 8)
	exitBtn.BackgroundColor3 = Color3.fromRGB(154, 42, 46)
	exitBtn.Text = "Leave Training"
	exitBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	exitBtn.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	exitBtn.TextSize = 12
	exitBtn.BorderSizePixel = 0
	makeCorner(exitBtn, 7)
	exitBtn.Parent = topBar
	local function leave()
		if not activeRoundId or finishedSent then return end
		if burst then
			burst.exit()
		else
			finishRound(true)
		end
	end
	exitBtn.Activated:Connect(leave)
	UserInputService.InputBegan:Connect(function(input)
		if UserInputService:GetFocusedTextBox() then return end
		if input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.X then leave() end
	end)

	local timerTrack = Instance.new("Frame")
	timerTrack.Size = UDim2.new(1, -28, 0, 7)
	timerTrack.Position = UDim2.new(0, 14, 0, 46)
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

	comboLbl = makeText(topBar, "COMBO ×2", UDim2.new(0, 128, 0, 22), UDim2.new(0.5, 0, 1, 6), Color3.fromRGB(255, 255, 255), 13, true)
	comboLbl.AnchorPoint = Vector2.new(0.5, 0)
	comboLbl.BackgroundTransparency = 0
	comboLbl.BackgroundColor3 = Color3.fromRGB(218, 46, 50)
	comboLbl.Visible = false
	makeCorner(comboLbl, 999)

	-- Slim bottom hint banner
	bottomHint = Instance.new("Frame")
	bottomHint.Size = UDim2.new(0, 560, 0, 52)
	bottomHint.AnchorPoint = Vector2.new(0.5, 1)
	bottomHint.Position = UDim2.new(0.5, 0, 1, -14)
	bottomHint.BackgroundTransparency = 1
	bottomHint.Visible = false
	bottomHint.ZIndex = 20
	bottomHint.Parent = screenGui

	phaseBadge = makeText(bottomHint, "", UDim2.new(1, 0, 0, 24), UDim2.new(0, 0, 0, 0), Color3.fromRGB(255, 255, 255), 16, true)
	phaseBadge.TextStrokeTransparency = 0.2

	hintLbl = makeText(bottomHint, "", UDim2.new(1, 0, 0, 24), UDim2.new(0, 0, 1, -24), Color3.fromRGB(235, 242, 250), 12, false)
	hintLbl.BackgroundTransparency = 0.24
	hintLbl.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
	makeCorner(hintLbl, 8)

	-- End-of-round dual-stat XP summary card
	summaryCard = Instance.new("Frame")
	summaryCard.Size = UDim2.new(0, 390, 0, 214)
	summaryCard.AnchorPoint = Vector2.new(0.5, 0.5)
	summaryCard.Position = UDim2.new(0.5, 0, 0.5, 0)
	summaryCard.BackgroundColor3 = Color3.fromRGB(16, 22, 32)
	summaryCard.BackgroundTransparency = 0.04
	summaryCard.BorderSizePixel = 0
	summaryCard.Visible = false
	summaryCard.ZIndex = 40
	summaryCard.Parent = screenGui
	local scCorner = Instance.new("UICorner")
	scCorner.Name = "Corner"
	scCorner.CornerRadius = UDim.new(0, 14)
	scCorner.Parent = summaryCard
	local scStroke = Instance.new("UIStroke")
	scStroke.Name = "Stroke"
	scStroke.Color = Color3.fromRGB(98, 238, 152)
	scStroke.Thickness = 2
	scStroke.Parent = summaryCard

	Remotes.getEvent("GymRoundAction").OnClientEvent:Connect(function(action: string, payload: any)
		if action == "Started" and type(payload) == "table" then
			beginRound(payload)
		elseif action == "Ended" then
			if activeRoundId then closeMinigame() end
			if type(payload) == "table" and payload.accepted == true and not payload.leftEarly then
				showSummaryCard(payload)
			end
		end
	end)
end

return GymMinigameController
