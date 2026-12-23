--!strict
-- Interactive 45-second Gym training minigames for all 5 stations:
-- Reach (Campus Board), Jump (Dyno Pads), Grip (Hangboard), Technique (Slab Route), Endurance (Traverse Wall).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local GymTiers = require(Config:WaitForChild("GymTiers"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local GymMinigameController = {}

local overlay: Frame
local titleLbl: TextLabel
local timerLbl: TextLabel
local scoreLbl: TextLabel
local multLbl: TextLabel
local arena: Frame
local hintLbl: TextLabel

local activeRoundId: string? = nil
local activeStat: Stats.StatId? = nil
local activeDuration = 45
local activeTargetScore = 20
local startTime = 0
local currentScore = 0
local finishedSent = false
local renderConn: RBXScriptConnection? = nil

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

local function clearArena()
	if renderConn then
		renderConn:Disconnect()
		renderConn = nil
	end
	for _, child in ipairs(arena:GetChildren()) do
		child:Destroy()
	end
end

local function updateHeader(elapsed: number)
	local rem = math.max(0, activeDuration - elapsed)
	timerLbl.Text = string.format("%.1fs", rem)
	scoreLbl.Text = string.format("Score: %d / %d", math.floor(currentScore), activeTargetScore)
	local norm = math.clamp(currentScore / math.max(1, activeTargetScore), 0, 1)
	local _, perf = GymTiers.calculateRoundXP(norm)
	multLbl.Text = string.format("Perf: %.2fx", perf)
end

local function finishRound()
	if not activeRoundId or finishedSent then
		return
	end
	finishedSent = true
	local rId = activeRoundId
	local finalScore = currentScore
	clearArena()
	hintLbl.Text = "Submitting round to server..."
	Remotes.getEvent("GymRoundAction"):FireServer("Finish", {
		roundId = rId,
		score = finalScore,
	})
end

local function startCampusBoard()
	hintLbl.Text = "Tap the glowing rung as fast as possible!"
	local buttons: { TextButton } = {}
	local targetIdx = 1

	local function pickNext()
		targetIdx = math.random(1, 5)
		for i, b in ipairs(buttons) do
			if i == targetIdx then
				b.BackgroundColor3 = Color3.fromRGB(74, 198, 255)
				b.Text = "GRAB RUNG " .. tostring(i)
			else
				b.BackgroundColor3 = Color3.fromRGB(36, 46, 62)
				b.Text = "Rung " .. tostring(i)
			end
		end
	end

	for i = 1, 5 do
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0.84, 0, 0, 38)
		btn.Position = UDim2.new(0.08, 0, 0, 12 + (5 - i) * 44)
		btn.BackgroundColor3 = Color3.fromRGB(36, 46, 62)
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 15
		btn.BorderSizePixel = 0
		makeCorner(btn, 8)
		btn.Parent = arena
		buttons[i] = btn

		btn.MouseButton1Click:Connect(function()
			if finishedSent then
				return
			end
			if i == targetIdx then
				currentScore += 1
				pickNext()
			else
				currentScore = math.max(0, currentScore - 0.5)
			end
		end)
	end
	pickNext()
end

local function startDynoPads()
	hintLbl.Text = "Tap LAUNCH when the marker hits the bright gold peak!"
	local track = Instance.new("Frame")
	track.Size = UDim2.new(0.88, 0, 0, 38)
	track.Position = UDim2.new(0.06, 0, 0, 74)
	track.BackgroundColor3 = Color3.fromRGB(28, 36, 48)
	track.BorderSizePixel = 0
	track.Parent = arena
	makeCorner(track, 10)

	local zone = Instance.new("Frame")
	zone.Size = UDim2.new(0.18, 0, 1, 0)
	zone.Position = UDim2.new(0.41, 0, 0, 0)
	zone.BackgroundColor3 = Color3.fromRGB(255, 198, 62)
	zone.BorderSizePixel = 0
	zone.Parent = track
	makeCorner(zone, 8)

	local needle = Instance.new("Frame")
	needle.Size = UDim2.new(0, 10, 1, 10)
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Position = UDim2.new(0.5, 0, 0.5, 0)
	needle.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	needle.BorderSizePixel = 0
	needle.Parent = track
	makeCorner(needle, 4)

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(0.6, 0, 0, 56)
	btn.AnchorPoint = Vector2.new(0.5, 0)
	btn.Position = UDim2.new(0.5, 0, 0, 148)
	btn.BackgroundColor3 = Color3.fromRGB(255, 152, 48)
	btn.Text = "LAUNCH DYNO"
	btn.TextColor3 = Color3.fromRGB(16, 20, 28)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 18
	btn.BorderSizePixel = 0
	makeCorner(btn, 10)
	btn.Parent = arena

	local pos = 0.5
	local dir = 1
	local cooldown = 0
	renderConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		pos += dir * dt * 1.15
		if pos >= 0.96 then
			pos = 0.96
			dir = -1
		elseif pos <= 0.04 then
			pos = 0.04
			dir = 1
		end
		needle.Position = UDim2.new(pos, 0, 0.5, 0)
		cooldown = math.max(0, cooldown - dt)
	end)

	btn.MouseButton1Click:Connect(function()
		if finishedSent or cooldown > 0 then
			return
		end
		cooldown = 0.25
		local err = math.abs(pos - 0.5)
		if err <= 0.095 then
			currentScore += 1.2
		elseif err <= 0.20 then
			currentScore += 0.6
		end
	end)
end

local function startHangboard()
	hintLbl.Text = "HOLD the red button to keep the marker inside the green bar!"
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(0.88, 0, 0, 38)
	bar.Position = UDim2.new(0.06, 0, 0, 74)
	bar.BackgroundColor3 = Color3.fromRGB(28, 36, 48)
	bar.BorderSizePixel = 0
	bar.Parent = arena
	makeCorner(bar, 10)

	local sweet = Instance.new("Frame")
	sweet.Size = UDim2.new(0.26, 0, 1, 0)
	sweet.Position = UDim2.new(0.37, 0, 0, 0)
	sweet.BackgroundColor3 = Color3.fromRGB(76, 212, 128)
	sweet.BorderSizePixel = 0
	sweet.Parent = bar
	makeCorner(sweet, 8)

	local cursor = Instance.new("Frame")
	cursor.Size = UDim2.new(0, 12, 1, 10)
	cursor.AnchorPoint = Vector2.new(0.5, 0.5)
	cursor.Position = UDim2.new(0.5, 0, 0.5, 0)
	cursor.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	cursor.BorderSizePixel = 0
	cursor.Parent = bar
	makeCorner(cursor, 4)

	local holdBtn = Instance.new("TextButton")
	holdBtn.Size = UDim2.new(0.64, 0, 0, 58)
	holdBtn.AnchorPoint = Vector2.new(0.5, 0)
	holdBtn.Position = UDim2.new(0.5, 0, 0, 146)
	holdBtn.BackgroundColor3 = Color3.fromRGB(240, 88, 88)
	holdBtn.Text = "HOLD TO PULL"
	holdBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	holdBtn.Font = Enum.Font.GothamBold
	holdBtn.TextSize = 18
	holdBtn.BorderSizePixel = 0
	makeCorner(holdBtn, 10)
	holdBtn.Parent = arena

	local holding = false
	holdBtn.MouseButton1Down:Connect(function()
		holding = true
	end)
	holdBtn.MouseButton1Up:Connect(function()
		holding = false
	end)
	holdBtn.MouseLeave:Connect(function()
		holding = false
	end)

	local gripPos = 0.45
	local targetCenter = 0.5
	local t = 0
	renderConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		t += dt
		targetCenter = 0.5 + math.sin(t * 0.9) * 0.28
		sweet.Position = UDim2.new(targetCenter - 0.13, 0, 0, 0)

		local vel = if holding then 0.52 else -0.44
		gripPos = math.clamp(gripPos + vel * dt, 0.04, 0.96)
		cursor.Position = UDim2.new(gripPos, 0, 0.5, 0)

		if math.abs(gripPos - targetCenter) <= 0.13 then
			currentScore += dt * 1.15
		end
	end)
end

local function startSlabRoute()
	hintLbl.Text = "Tap FOOTWORK as the shrinking ring aligns with the green ring!"
	local ringContainer = Instance.new("Frame")
	ringContainer.Size = UDim2.new(0, 130, 0, 130)
	ringContainer.AnchorPoint = Vector2.new(0.5, 0.5)
	ringContainer.Position = UDim2.new(0.5, 0, 0, 86)
	ringContainer.BackgroundTransparency = 1
	ringContainer.Parent = arena

	local sweetRing = Instance.new("Frame")
	sweetRing.Size = UDim2.new(0, 62, 0, 62)
	sweetRing.AnchorPoint = Vector2.new(0.5, 0.5)
	sweetRing.Position = UDim2.fromScale(0.5, 0.5)
	sweetRing.BackgroundTransparency = 1
	sweetRing.Parent = ringContainer
	makeCorner(sweetRing, 999)
	makeStroke(sweetRing, Color3.fromRGB(92, 238, 148), 5)

	local movingRing = Instance.new("Frame")
	movingRing.Size = UDim2.new(0, 120, 0, 120)
	movingRing.AnchorPoint = Vector2.new(0.5, 0.5)
	movingRing.Position = UDim2.fromScale(0.5, 0.5)
	movingRing.BackgroundTransparency = 1
	movingRing.Parent = ringContainer
	makeCorner(movingRing, 999)
	makeStroke(movingRing, Color3.fromRGB(255, 255, 255), 3)

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(0.62, 0, 0, 50)
	btn.AnchorPoint = Vector2.new(0.5, 0)
	btn.Position = UDim2.new(0.5, 0, 0, 166)
	btn.BackgroundColor3 = Color3.fromRGB(92, 214, 138)
	btn.Text = "PLACE FOOT"
	btn.TextColor3 = Color3.fromRGB(14, 22, 18)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 17
	btn.BorderSizePixel = 0
	makeCorner(btn, 10)
	btn.Parent = arena

	local phase = 1.0
	local tappedThisCycle = false
	renderConn = RunService.RenderStepped:Connect(function(dt)
		if finishedSent then
			return
		end
		phase -= dt * 0.72
		if phase < 0 then
			phase = 1.0
			tappedThisCycle = false
		end
		local px = math.floor(24 + phase * 100)
		movingRing.Size = UDim2.new(0, px, 0, px)
	end)

	btn.MouseButton1Click:Connect(function()
		if finishedSent or tappedThisCycle then
			return
		end
		tappedThisCycle = true
		local err = math.abs(phase - 0.38)
		if err <= 0.14 then
			currentScore += 1.0
		elseif err <= 0.28 then
			currentScore += 0.45
		end
	end)
end

local function startTraverseWall()
	hintLbl.Text = "Match the highlighted direction lane (Left / Center / Right)!"
	local names = { "LEFT", "CENTER", "RIGHT" }
	local nextLane = 1

	local promptLbl = Instance.new("TextLabel")
	promptLbl.Size = UDim2.new(1, 0, 0, 46)
	promptLbl.Position = UDim2.new(0, 0, 0, 34)
	promptLbl.BackgroundTransparency = 1
	promptLbl.Font = Enum.Font.GothamBold
	promptLbl.TextSize = 26
	promptLbl.TextColor3 = Color3.fromRGB(198, 162, 255)
	promptLbl.Parent = arena

	local laneButtons: { TextButton } = {}
	local function pickLane()
		nextLane = math.random(1, 3)
		promptLbl.Text = "NEXT HOLD: " .. names[nextLane]
		for i, b in ipairs(laneButtons) do
			b.BackgroundColor3 = if i == nextLane then Color3.fromRGB(168, 118, 255) else Color3.fromRGB(38, 44, 62)
		end
	end

	for i = 1, 3 do
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0.29, 0, 0, 84)
		btn.Position = UDim2.new(0.03 + (i - 1) * 0.325, 0, 0, 110)
		btn.Text = names[i]
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 16
		btn.BorderSizePixel = 0
		makeCorner(btn, 10)
		btn.Parent = arena
		laneButtons[i] = btn

		btn.MouseButton1Click:Connect(function()
			if finishedSent then
				return
			end
			if i == nextLane then
				currentScore += 1
				pickLane()
			else
				currentScore = math.max(0, currentScore - 0.5)
			end
		end)
	end
	pickLane()
end

local function beginRound(payload: { [string]: any })
	clearArena()
	activeRoundId = payload.roundId
	activeStat = payload.statId
	activeDuration = payload.duration or 45
	activeTargetScore = payload.targetScore or 20
	currentScore = 0
	finishedSent = false
	startTime = os.clock()

	local def = Stats.DEFINITIONS[activeStat :: Stats.StatId]
	titleLbl.Text = string.format("%s — +%s", payload.stationName or "Training", if def then def.displayName else tostring(activeStat))
	overlay.Visible = true

	if activeStat == "Reach" then
		startCampusBoard()
	elseif activeStat == "Jump" then
		startDynoPads()
	elseif activeStat == "Grip" then
		startHangboard()
	elseif activeStat == "Technique" then
		startSlabRoute()
	elseif activeStat == "Endurance" then
		startTraverseWall()
	end

	task.spawn(function()
		local rId = activeRoundId
		while activeRoundId == rId and not finishedSent do
			local elapsed = os.clock() - startTime
			updateHeader(elapsed)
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
	local gui = Instance.new("ScreenGui")
	gui.Name = "CruxGymMinigame"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.Parent = playerGui

	overlay = Instance.new("Frame")
	overlay.Size = UDim2.new(0, 460, 0, 360)
	overlay.AnchorPoint = Vector2.new(0.5, 0.5)
	overlay.Position = UDim2.new(0.5, 0, 0.52, 0)
	overlay.BackgroundColor3 = Color3.fromRGB(16, 22, 32)
	overlay.BorderSizePixel = 0
	overlay.Visible = false
	overlay.Parent = gui
	makeCorner(overlay, 14)
	makeStroke(overlay, Color3.fromRGB(98, 178, 255), 2)

	titleLbl = Instance.new("TextLabel")
	titleLbl.BackgroundTransparency = 1
	titleLbl.Size = UDim2.new(0.75, 0, 0, 28)
	titleLbl.Position = UDim2.new(0, 16, 0, 12)
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = 18
	titleLbl.TextColor3 = Color3.fromRGB(255, 220, 102)
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Parent = overlay

	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Size = UDim2.new(0, 72, 0, 28)
	cancelBtn.Position = UDim2.new(1, -86, 0, 12)
	cancelBtn.BackgroundColor3 = Color3.fromRGB(118, 54, 54)
	cancelBtn.Text = "Cancel"
	cancelBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	cancelBtn.Font = Enum.Font.GothamBold
	cancelBtn.TextSize = 12
	cancelBtn.BorderSizePixel = 0
	makeCorner(cancelBtn, 6)
	cancelBtn.Parent = overlay
	cancelBtn.MouseButton1Click:Connect(function()
		if activeRoundId then
			activeRoundId = nil
			finishedSent = true
			clearArena()
			overlay.Visible = false
			Remotes.getEvent("GymRoundAction"):FireServer("Cancel")
		end
	end)

	timerLbl = Instance.new("TextLabel")
	timerLbl.BackgroundTransparency = 1
	timerLbl.Size = UDim2.new(0.3, 0, 0, 22)
	timerLbl.Position = UDim2.new(0, 16, 0, 44)
	timerLbl.Font = Enum.Font.GothamBold
	timerLbl.TextSize = 14
	timerLbl.TextColor3 = Color3.fromRGB(122, 232, 255)
	timerLbl.TextXAlignment = Enum.TextXAlignment.Left
	timerLbl.Parent = overlay

	scoreLbl = Instance.new("TextLabel")
	scoreLbl.BackgroundTransparency = 1
	scoreLbl.Size = UDim2.new(0.35, 0, 0, 22)
	scoreLbl.Position = UDim2.new(0.32, 0, 0, 44)
	scoreLbl.Font = Enum.Font.GothamBold
	scoreLbl.TextSize = 14
	scoreLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
	scoreLbl.Parent = overlay

	multLbl = Instance.new("TextLabel")
	multLbl.BackgroundTransparency = 1
	multLbl.Size = UDim2.new(0.3, 0, 0, 22)
	multLbl.Position = UDim2.new(0.67, 0, 0, 44)
	multLbl.Font = Enum.Font.GothamBold
	multLbl.TextSize = 14
	multLbl.TextColor3 = Color3.fromRGB(112, 244, 152)
	multLbl.TextXAlignment = Enum.TextXAlignment.Right
	multLbl.Parent = overlay

	arena = Instance.new("Frame")
	arena.Size = UDim2.new(1, -28, 0, 232)
	arena.Position = UDim2.new(0, 14, 0, 74)
	arena.BackgroundColor3 = Color3.fromRGB(24, 30, 42)
	arena.BorderSizePixel = 0
	arena.Parent = overlay
	makeCorner(arena, 10)

	hintLbl = Instance.new("TextLabel")
	hintLbl.BackgroundTransparency = 1
	hintLbl.Size = UDim2.new(1, -28, 0, 32)
	hintLbl.Position = UDim2.new(0, 14, 1, -40)
	hintLbl.Font = Enum.Font.GothamMedium
	hintLbl.TextSize = 13
	hintLbl.TextColor3 = Color3.fromRGB(196, 214, 236)
	hintLbl.Parent = overlay

	Remotes.getEvent("GymRoundAction").OnClientEvent:Connect(function(action: string, payload: any)
		if action == "Started" and type(payload) == "table" then
			beginRound(payload)
		elseif action == "Ended" then
			activeRoundId = nil
			finishedSent = true
			clearArena()
			overlay.Visible = false
		end
	end)
end

return GymMinigameController
