--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)
local Stats = require(Shared.Config.Stats)
local Gym = require(Shared.Config.GymTiers)
local Validator = require(Shared.InputValidator)
local View = require(script.Parent.ClimbSegmentView)

local Controller = {}
local player = Players.LocalPlayer
local mouse = player:GetMouse()
local state: any = nil
local caps = {reach = 6.2, jump = 7.25}
local selected: BasePart? = nil

function Controller.updateSnapshot(snapshot)
	if snapshot.capabilities then caps = snapshot.capabilities end
end

function Controller.init(ui)
	local remote = Remotes.getEvent("ClimbRequest")
	local screen = Instance.new("ScreenGui")
	screen.Name = "CruxClimb"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 10
	screen.Enabled = false
	screen.Parent = player:WaitForChild("PlayerGui")
	local card = View.frame(screen, UDim2.fromOffset(364, 313), UDim2.fromScale(0.5, 0.55), Color3.fromRGB(19, 29, 41))
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	local scale = Instance.new("UIScale")
	scale.Parent = card
	local header = View.label(card, "", UDim2.fromOffset(255, 23), UDim2.fromOffset(9, 4))
	header.TextXAlignment = Enum.TextXAlignment.Left
	local exit = View.button(card, "Exit Climb", UDim2.fromOffset(85, 26), UDim2.fromOffset(271, 4))
	exit.Activated:Connect(function() remote:FireServer("DropOff") end)
	local fills = {}
	for i = 1, 5 do
		local bar = View.frame(card, UDim2.fromOffset(66, 20), UDim2.fromOffset(9 + (i-1)*70, 34), Color3.fromRGB(49, 62, 76))
		fills[i] = View.frame(bar, UDim2.fromScale(0, 1), UDim2.new(), Color3.fromRGB(35, 113, 89))
		View.label(bar, i .. "/5", UDim2.fromScale(1, 1), UDim2.new())
	end
	local status = View.label(card, "", UDim2.fromOffset(350, 25), UDim2.fromOffset(7, 56))
	local staminaTrack = View.frame(card, UDim2.fromOffset(346, 3), UDim2.fromOffset(9, 81), Color3.fromRGB(49, 62, 76))
	local staminaFill = View.frame(staminaTrack, UDim2.fromScale(1, 1), UDim2.new(), Color3.fromRGB(98, 225, 171))
	local banner = View.label(card, "", UDim2.fromOffset(344, 106), UDim2.fromOffset(10, 121))
	banner.TextSize = 20
	banner.TextWrapped = true
	local stage: Frame? = nil
	local draw: any = nil
	local held: InputObject? = nil
	local targetBox = Instance.new("SelectionBox")
	targetBox.LineThickness = 0.09
	targetBox.Parent = screen
	local fraction = 0
	local missUntil = 0
	local function closeStage()
		draw = nil
		held = nil
		if stage then
			stage:Destroy()
			stage = nil
		end
	end

	local function send(key: string, release: boolean, pointer: Vector2?)
		if not state or workspace:GetServerTimeNow() < state.cue.readyAt then return end
		local payload: any = {id = state.cue.id, key = key, release = release}
		if selected then payload.holdId = selected:GetAttribute("HoldId") end
		if pointer and stage then
			local field = stage:FindFirstChild("AimField")
			if field and field:IsA("GuiObject") then
				local relative = pointer - field.AbsolutePosition
				payload.x = relative.X / field.AbsoluteSize.X
				payload.y = relative.Y / field.AbsoluteSize.Y
			end
		end
		remote:FireServer("SegmentInput", payload)
	end
	local function press(input: InputObject)
		if held or not state or workspace:GetServerTimeNow() < state.cue.readyAt then return end
		held = input
		send("Space", false)
	end
	local function releaseHeld()
		if held then
			held = nil
			send("Space", true)
		end
	end
	Input.WindowFocusReleased:Connect(releaseHeld)
	Input.InputEnded:Connect(function(input)
		if held and (held == input or (held.UserInputType ~= Enum.UserInputType.Touch
			and held.UserInputType == input.UserInputType and held.KeyCode == input.KeyCode)) then
			releaseHeld()
		end
	end)
	Input.InputBegan:Connect(function(input, processed)
		if Input:GetFocusedTextBox() then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if processed then return end
			local part = mouse.Target
			if not part then return end
			if not state and part:GetAttribute("HoldId") == "H_0" then
				remote:FireServer("StartClimb", {mountainId = part:GetAttribute("MountainId")})
			elseif state and part:GetAttribute("MountainId") == state.mountainId and part:GetAttribute("HoldOrder") == state.currentHoldIndex + 1 then
				selected = part
			end
			return
		end
		if not state or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
		local key = input.KeyCode.Name
		if key == "Backspace" then
			remote:FireServer("DropOff")
			return
		end
		if processed or Validator.isIgnoredKey(key) then return end
		if key == "Space" and (state.cue.station == "Grip" or state.cue.station == "Jump") then
			press(input)
		else
			send(key, false, Input:GetMouseLocation())
		end
	end)

	Remotes.getEvent("ClimbStateUpdated").OnClientEvent:Connect(function(nextState)
		if not nextState.active then
			closeStage()
			state = nil
			selected = nil
			targetBox.Adornee = nil
			screen.Enabled = false
			return
		end
		local entering = not state or state.segment ~= nextState.segment or nextState.started
		if not state or state.cue.id ~= nextState.cue.id then
			held = nil
			selected = nil
		end
		if nextState.started then
			fraction = 0
			missUntil = 0
		end
		state = nextState
		if entering then
			closeStage()
			local name = Stats.DEFINITIONS[state.cue.station].stationName
			banner.Text = string.format("SEGMENT %d/5 — %s\n%d%%–%d%%", state.segment, string.upper(name), (state.segment-1)*20, state.segment*20)
			stage = View.frame(card, UDim2.fromOffset(344, 215), UDim2.fromOffset(10, 87), card.BackgroundColor3)
			draw = View.build(stage, state.cue.station, send, press)
		end
		if state.mistake then missUntil = os.clock() + 0.45 end
		if state.wasPerfect then ui.showToast("Perfect move", "Half stamina cost.", "success") end
		screen.Enabled = true
	end)

	RunService.RenderStepped:Connect(function(dt)
		if not state or not stage then return end
		local now = workspace:GetServerTimeNow()
		local viewport = screen.AbsoluteSize
		if viewport.X >= 760 then
			card.Position = UDim2.new(1, -198, 0.56, 0)
		else
			card.Position = UDim2.fromScale(0.5, 0.55)
		end
		scale.Scale = math.min(1, (viewport.X-12)/364, (viewport.Y-16)/345)
		fraction += (state.currentHoldIndex/state.totalMoves - fraction) * (1 - math.exp(-16*dt))
		for i, fill in ipairs(fills) do
			fill.Size = UDim2.fromScale(math.clamp(fraction*5 - i + 1, 0, 1), 1)
		end
		header.Text = string.format("%s  ·  %d%%", state.mountainName, math.round(100*state.currentHoldIndex/state.totalMoves))
		local cue = state.cue
		local onLedge = if state.onRestLedge then " · Resting" else ""
		status.Text = string.format("%s · %s · Stamina %d/%d%s", Stats.DEFINITIONS[cue.station].stationName,
			Gym.tier(cue.difficulty), math.ceil(state.stamina), state.maxStamina, onLedge)
		staminaFill.Size = UDim2.fromScale(math.clamp(state.stamina / state.maxStamina, 0, 1), 1)
		status.TextColor3 = if os.clock() < missUntil then Color3.fromRGB(255, 100, 95) else Color3.fromRGB(239, 246, 251)
		banner.Visible = now < state.transitionUntil
		stage.Visible = not banner.Visible
		if stage.Visible then draw(cue, now) end
		local world = workspace:FindFirstChild("CruxWorld")
		local mountain = world and world:FindFirstChild("Mountain_" .. state.mountainId)
		local holds = mountain and mountain:FindFirstChild("Holds")
		local origin = holds and holds:FindFirstChild(state.currentHoldId)
		local target = selected or (holds and holds:FindFirstChild("H_" .. (state.currentHoldIndex + 1)))
		if target and target:IsA("BasePart") and origin and origin:IsA("BasePart") then
			local reach = if target:GetAttribute("IsDyno") then caps.jump else caps.reach
			targetBox.Color3 = if (origin.Position-target.Position).Magnitude <= reach + 0.03 then Color3.fromRGB(104, 235, 162) else Color3.fromRGB(130, 130, 130)
			targetBox.Adornee = target
		end
	end)
end

return Controller
