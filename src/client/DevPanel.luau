--!strict
local Players = game:GetService("Players")
local Input = game:GetService("UserInputService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Stats = require(Shared.Config.Stats)
local Remotes = require(Shared.Remotes)
local DevPanel = {}
local initialized = false

function DevPanel.init()
	if initialized then return end
	initialized = true
	local remote = Remotes.getEvent("DevAction")
	local gui = Instance.new("ScreenGui")
	gui.Name = "CruxDevTools"
	gui.DisplayOrder = 50
	gui.ResetOnSpawn = false
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local panel = Instance.new("ScrollingFrame")
	panel.Position = UDim2.fromOffset(8, 42)
	panel.Size = UDim2.new(0, 290, 0.68, 0)
	panel.BackgroundColor3 = Color3.fromRGB(22, 29, 41)
	panel.CanvasSize = UDim2.new()
	panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
	panel.Visible = false
	panel.Parent = gui
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 4)
	list.Parent = panel

	local function button(parent: Instance, label: string, width: number, activate: () -> ())
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(width, 30)
		b.BackgroundColor3 = Color3.fromRGB(53, 71, 88)
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Text = label
		b.Parent = parent
		b.Activated:Connect(activate)
		return b
	end
	local function toggle()
		panel.Visible = not panel.Visible
	end
	button(gui, "[DEV]", 66, toggle).Position = UDim2.fromOffset(8, 8)
	Input.InputBegan:Connect(function(input)
		if not Input:GetFocusedTextBox() and (input.KeyCode == Enum.KeyCode.F9 or input.KeyCode == Enum.KeyCode.Backquote) then toggle() end
	end)

	local order = 0
	local function row(label: string)
		order += 1
		local frame = Instance.new("Frame")
		frame.LayoutOrder = order
		frame.Size = UDim2.new(1, -8, 0, 30)
		frame.BackgroundTransparency = 1
		frame.Parent = panel
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 3)
		layout.Parent = frame
		local title = Instance.new("TextLabel")
		title.Size = UDim2.fromOffset(80, 30)
		title.Text = label
		title.BackgroundTransparency = 1
		title.TextColor3 = Color3.new(1, 1, 1)
		title.Parent = frame
		return frame
	end
	local coins = row("Coins")
	for i, amount in ipairs({500, 5000, 50000, 0}) do
		button(coins, ({"+500", "+5k", "+50k", "0"})[i], 44, function()
			remote:FireServer(if amount == 0 then "ZeroCoins" else "AddCoins", amount)
		end)
	end
	local custom = row("Custom coins")
	local field = Instance.new("TextBox")
	field.Size = UDim2.fromOffset(95, 30)
	field.Text = ""
	field.PlaceholderText = "Amount"
	field.Parent = custom
	button(custom, "Add", 70, function()
		local value = tonumber(field.Text)
		if value then remote:FireServer("AddCoins", value) end
	end)
	for _, stat in ipairs(Stats.STAT_ORDER) do
		local line = row(stat)
		for _, delta in ipairs({-1, 1, 5}) do
			button(line, string.format("%+d", delta), 57, function() remote:FireServer("Stat", delta, stat) end)
		end
	end
	local presets = row("All levels")
	for _, level in ipairs({1, 10, 20, 40}) do
		button(presets, tostring(level), 44, function() remote:FireServer("AllStats", level) end)
	end
	for _, item in ipairs({{"Refill Stamina", "Refill"}, {"+30m Ticket", "Ticket"}, {"Reset Welcome Pass", "Welcome"}, {"Reset Data", "Reset"}}) do
		button(row("Utility"), item[1], 182, function() remote:FireServer(item[2]) end)
	end
end

return DevPanel
