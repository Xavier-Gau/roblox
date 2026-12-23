--!strict
-- Instance-bound button connections disappear with the segment frame. Each
-- renderer updates the same controls for all of its segment's holds.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Challenge = require(Shared.ClimbChallenge)
local Input = require(Shared.InputValidator)

local View = {}
local TILE = Color3.fromRGB(51, 68, 84)
local MINT = Color3.fromRGB(98, 225, 171)
local AMBER = Color3.fromRGB(250, 190, 82)

function View.frame(parent: Instance, size: UDim2, position: UDim2, color: Color3): Frame
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.Size = size
	f.Position = position
	f.BackgroundColor3 = color
	f.Parent = parent
	return f
end

function View.label(parent: Instance, value: string, size: UDim2, pos: UDim2): TextLabel
	local t = Instance.new("TextLabel")
	t.Size, t.Position, t.Text = size, pos, value
	t.BackgroundTransparency = 1
	t.TextColor3 = Color3.fromRGB(239, 246, 251)
	t.Font = Enum.Font.GothamBold
	t.TextSize = 14
	t.Parent = parent
	return t
end

function View.button(parent: Instance, value: string, size: UDim2, pos: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Size, b.Position, b.Text = size, pos, value
	b.BorderSizePixel = 0
	b.BackgroundColor3 = TILE
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 15
	b.Parent = parent
	return b
end

local function round(part: GuiObject)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = part
end

function View.build(parent: Frame, station: string, send, press)
	local hint = View.label(parent, "", UDim2.new(1, 0, 0, 24), UDim2.fromOffset(0, 0))
	if station == "Reach" then
		hint.Text = "Aim and tap when the rings meet · Z / X or touch"
		local field = View.frame(parent, UDim2.fromOffset(178, 178), UDim2.new(0.5, -89, 0, 28), TILE)
		field.Name = "AimField"
		local target = View.frame(field, UDim2.new(), UDim2.new(), MINT)
		target.AnchorPoint = Vector2.new(0.5, 0.5)
		round(target)
		local ring = View.frame(target, UDim2.fromScale(1, 1), UDim2.fromScale(0.5, 0.5), MINT)
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.BackgroundTransparency = 1
		round(ring)
		local stroke = Instance.new("UIStroke")
		stroke.Color = AMBER
		stroke.Thickness = 3
		stroke.Parent = ring
		local aim = View.button(field, "", UDim2.fromScale(1, 1), UDim2.new())
		aim.BackgroundTransparency = 1
		aim.ZIndex = 3
		aim.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				send("Aim", false, Vector2.new(input.Position.X, input.Position.Y))
			end
		end)
		return function(cue, now)
			local phase = Challenge.beat(cue, now)
			local diameter = Challenge.radius(cue) * 2
			target.Size = UDim2.fromScale(diameter, diameter)
			target.Position = UDim2.fromScale(cue.x, cue.y)
			local scale = 1 + (0.8 - phase) * 1.5
			ring.Size = UDim2.fromScale(scale, scale)
		end
	elseif station == "Technique" or station == "Endurance" then
		local slab = station == "Technique"
		hint.Text = if slab then "Hit the lane as its note reaches the line" else "Follow the arrows in order"
		local keys = if slab then {"D", "F", "J", "K"} else {"Left", "Up", "Down", "Right"}
		local symbols = {"←", "↑", "↓", "→"}
		for i, key in ipairs(keys) do
			local lane = View.button(parent, if slab then key else symbols[i],
				UDim2.new(0.235, 0, 0, 38), UDim2.new((i - 1) * 0.25 + 0.0075, 0, 1, -43))
			lane.Activated:Connect(function() send(key, false) end)
		end
		if slab then
			for i = 1, 4 do
				View.frame(parent, UDim2.new(0.235, 0, 0, 116), UDim2.new((i-1)*0.25+0.0075, 0, 0, 35), TILE)
			end
			View.frame(parent, UDim2.new(1, 0, 0, 3), UDim2.fromOffset(0, 127), AMBER)
			local note = View.frame(parent, UDim2.new(0.22, 0, 0, 6), UDim2.new(), MINT)
			return function(cue, now)
				local phase = Challenge.beat(cue, now)
				note.Position = UDim2.new((cue.lane-1)*0.25+0.015, 0, 0, 35 + 115*phase)
			end
		end
		local arrows = View.label(parent, "", UDim2.new(1, 0, 0, 80), UDim2.fromOffset(0, 55))
		arrows.TextSize = 29
		arrows.RichText = true
		return function(cue, now)
			if now < cue.readyAt then
				arrows.Text = "Breathe"
				return
			end
			local line = {}
			for i, dir in ipairs(cue.directions) do
				local arrow = Input.getDirectionArrow(dir)
				line[i] = if i == cue.step then '<font color="#62E1AB">' .. arrow .. '</font>' else arrow
			end
			arrows.Text = table.concat(line, "  ")
		end
	else
		local grip = station == "Grip"
		hint.Text = if grip then "Balance tension in green, then release to shake out" else "Charge and release inside the moving green zone"
		local track = View.frame(parent, UDim2.new(0.88, 0, 0, 26), UDim2.new(0.06, 0, 0, 65), TILE)
		local zone = View.frame(track, UDim2.new(), UDim2.new(), MINT)
		local marker = View.frame(track, UDim2.new(0, 4, 1, 6), UDim2.new(), AMBER)
		local detail = View.label(parent, "", UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 100))
		local b = View.button(parent, "Hold Space or press here", UDim2.new(0.8, 0, 0, 45), UDim2.new(0.1, 0, 1, -54))
		b.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then press(input) end
		end)
		return function(cue, now)
			local center, half = Challenge.zone(cue, now)
			zone.Size = UDim2.fromScale(2*half, 1)
			zone.Position = UDim2.fromScale(center-half, 0)
			local value = 0
			if grip then
				local tension, balanced = Challenge.grip(cue, now)
				value = tension
				local pct = math.min(100, math.floor(100 * balanced / Challenge.gripGoal(cue)))
				detail.Text = if pct == 100 then "Release to shake out" else string.format("Balance  %d%%", pct)
			else
				value = Challenge.charge(cue, now)
				detail.Text = string.format("Charge  %d%%", math.floor(100*value))
			end
			marker.Position = UDim2.new(value, -2, 0, -3)
		end
	end
end

return View
