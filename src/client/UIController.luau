--!strict
-- Responsive desktop + mobile HUD, modals (Stats, Gear Shop, Ticket Desk, Route Card, Yard),
-- climbing controls/stamina/timing ring, live world Route Card & Summit Board updates, and toasts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local Mountains = require(Config:WaitForChild("Mountains"))
local Gear = require(Config:WaitForChild("Gear"))
local GymTiers = require(Config:WaitForChild("GymTiers"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local UIController = {}

local screenGui: ScreenGui
local coinsLabel: TextLabel
local crLabel: TextLabel
local gymTimerLabel: TextLabel
local welcomeBadgeLabel: TextLabel

-- Modals
local statsPanel: Frame
local gearModal: Frame
local ticketModal: Frame
local routeCardModal: Frame
local yardModal: Frame
local toastContainer: Frame

-- Climbing UI
local climbHUD: Frame
local stamCardStroke: UIStroke
local staminaFill: Frame
local staminaText: TextLabel
local climbHeaderLabel: TextLabel
local targetInfoLabel: TextLabel
local dirButtons: { [string]: TextButton } = {}
local dropButton: TextButton
local timingRingFrame: Frame
local timingMovingRing: Frame
local timingSweetRing: Frame
local mistakeFlashUntil = 0
local mistakeFlashText = ""

-- Persistent Yard status bar
local yardBar: Frame
local yardBarText: TextLabel
local restSetBtn: TextButton

-- Dynamic content references
local statRows: { [string]: { levelLbl: TextLabel, detailLbl: TextLabel, xpFill: Frame, xpText: TextLabel } } = {}
local gearCards: { [string]: { statusLbl: TextLabel, buyBtn: TextButton, nextLbl: TextLabel } } = {}
local ticketButtons: { [number]: { priceLbl: TextLabel, buyBtn: TextButton } } = {}
local ticketHeaderSub: TextLabel
local yardModalSummary: TextLabel

local currentSnapshot: { [string]: any }? = nil
local activeRouteCardId: string? = nil

local onDirGrabPressed: ((string) -> ())? = nil
local onDropPressed: (() -> ())? = nil

local function formatMMSS(totalSec: number): string
	local s = math.max(0, math.floor(totalSec))
	local m = math.floor(s / 60)
	local rem = s % 60
	return string.format("%02d:%02d", m, rem)
end

local function makeCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function makeStroke(parent: Instance, color: Color3, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1.5
	s.Parent = parent
end

local function makeText(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3, bold: boolean?, textSize: number?, alignX: Enum.TextXAlignment?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Position = pos
	lbl.Text = text
	lbl.TextColor3 = color
	lbl.Font = if bold then Enum.Font.GothamBold else Enum.Font.GothamMedium
	lbl.TextSize = textSize or 14
	lbl.TextXAlignment = alignX or Enum.TextXAlignment.Left
	lbl.TextWrapped = true
	lbl.Parent = parent
	return lbl
end

local function makeButton(parent: Instance, text: string, size: UDim2, pos: UDim2, bg: Color3, textColor: Color3?): TextButton
	local btn = Instance.new("TextButton")
	btn.Size = size
	btn.Position = pos
	btn.BackgroundColor3 = bg
	btn.Text = text
	btn.TextColor3 = textColor or Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 14
	btn.AutoButtonColor = true
	btn.BorderSizePixel = 0
	makeCorner(btn, 8)
	btn.Parent = parent
	return btn
end

local function closeAllModals()
	statsPanel.Visible = false
	gearModal.Visible = false
	ticketModal.Visible = false
	routeCardModal.Visible = false
	yardModal.Visible = false
end

local function createModalBase(name: string, title: string, size: UDim2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.new(0.5, 0, 0.52, 0)
	frame.BackgroundColor3 = Color3.fromRGB(18, 24, 34)
	frame.BackgroundTransparency = 0.04
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = screenGui
	makeCorner(frame, 14)
	makeStroke(frame, Color3.fromRGB(72, 92, 122), 2)

	makeText(frame, title, UDim2.new(0.75, 0, 0, 32), UDim2.new(0, 16, 0, 10), Color3.fromRGB(255, 214, 96), true, 18)

	local closeBtn = makeButton(frame, "X", UDim2.new(0, 32, 0, 30), UDim2.new(1, -44, 0, 11), Color3.fromRGB(64, 42, 46))
	closeBtn.MouseButton1Click:Connect(function()
		frame.Visible = false
	end)

	return frame
end

local function buildTopBar()
	local bar = Instance.new("Frame")
	bar.Name = "TopHUD"
	bar.Size = UDim2.new(1, -24, 0, 56)
	bar.Position = UDim2.new(0, 12, 0, 10)
	bar.BackgroundColor3 = Color3.fromRGB(16, 22, 32)
	bar.BackgroundTransparency = 0.14
	bar.BorderSizePixel = 0
	bar.Parent = screenGui
	makeCorner(bar, 12)
	makeStroke(bar, Color3.fromRGB(68, 86, 116), 1.5)

	coinsLabel = makeText(bar, "0 Coins", UDim2.new(0, 130, 0, 24), UDim2.new(0, 14, 0, 8), Color3.fromRGB(255, 216, 86), true, 16)
	crLabel = makeText(bar, "CR 5", UDim2.new(0, 130, 0, 20), UDim2.new(0, 14, 0, 30), Color3.fromRGB(132, 216, 255), true, 14)

	gymTimerLabel = makeText(bar, "Gym Pass: 00:00 (PAUSED)", UDim2.new(0, 230, 0, 22), UDim2.new(0, 152, 0, 9), Color3.fromRGB(228, 236, 246), true, 13)
	welcomeBadgeLabel = makeText(bar, "Welcome Passes: 3/3 Free", UDim2.new(0, 230, 0, 18), UDim2.new(0, 152, 0, 31), Color3.fromRGB(118, 238, 164), false, 12)

	local statsBtn = makeButton(bar, "Stats", UDim2.new(0, 74, 0, 36), UDim2.new(1, -252, 0.5, -18), Color3.fromRGB(48, 82, 132))
	local gearBtn = makeButton(bar, "Gear", UDim2.new(0, 74, 0, 36), UDim2.new(1, -170, 0.5, -18), Color3.fromRGB(134, 88, 38))
	local yardBtn = makeButton(bar, "Yard", UDim2.new(0, 74, 0, 36), UDim2.new(1, -88, 0.5, -18), Color3.fromRGB(48, 118, 72))

	statsBtn.MouseButton1Click:Connect(function()
		local show = not statsPanel.Visible
		closeAllModals()
		statsPanel.Visible = show
	end)
	gearBtn.MouseButton1Click:Connect(function()
		local show = not gearModal.Visible
		closeAllModals()
		gearModal.Visible = show
	end)
	yardBtn.MouseButton1Click:Connect(function()
		local show = not yardModal.Visible
		closeAllModals()
		yardModal.Visible = show
	end)
end

local function buildStatsPanel()
	statsPanel = createModalBase("StatsPanel", "Climber Stats & Progression (Lv 1-40)", UDim2.new(0, 440, 0, 360))

	local yStart = 52
	for i, statId in ipairs(Stats.STAT_ORDER) do
		local def = Stats.DEFINITIONS[statId]
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -28, 0, 52)
		row.Position = UDim2.new(0, 14, 0, yStart + (i - 1) * 58)
		row.BackgroundColor3 = Color3.fromRGB(28, 36, 48)
		row.BorderSizePixel = 0
		row.Parent = statsPanel
		makeCorner(row, 8)

		local accent = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
		local stripe = Instance.new("Frame")
		stripe.Size = UDim2.new(0, 6, 1, -10)
		stripe.Position = UDim2.new(0, 6, 0, 5)
		stripe.BackgroundColor3 = accent
		stripe.BorderSizePixel = 0
		stripe.Parent = row
		makeCorner(stripe, 3)

		makeText(row, def.displayName .. " (" .. def.stationName .. ")", UDim2.new(0.58, 0, 0, 20), UDim2.new(0, 20, 0, 4), Color3.fromRGB(255, 255, 255), true, 13)
		local levelLbl = makeText(row, "Lv 1", UDim2.new(0.36, 0, 0, 20), UDim2.new(0.62, 0, 0, 4), accent, true, 13, Enum.TextXAlignment.Right)
		local detailLbl = makeText(row, "", UDim2.new(0.58, 0, 0, 16), UDim2.new(0, 20, 0, 24), Color3.fromRGB(188, 204, 222), false, 11)

		local xpBg = Instance.new("Frame")
		xpBg.Size = UDim2.new(0.36, 0, 0, 8)
		xpBg.Position = UDim2.new(0.62, 0, 0, 32)
		xpBg.BackgroundColor3 = Color3.fromRGB(16, 22, 30)
		xpBg.BorderSizePixel = 0
		xpBg.Parent = row
		makeCorner(xpBg, 4)

		local xpFill = Instance.new("Frame")
		xpFill.Size = UDim2.new(0, 0, 1, 0)
		xpFill.BackgroundColor3 = accent
		xpFill.BorderSizePixel = 0
		xpFill.Parent = xpBg
		makeCorner(xpFill, 4)

		local xpText = makeText(row, "0 / 50 XP", UDim2.new(0.36, 0, 0, 14), UDim2.new(0.62, 0, 0, 40), Color3.fromRGB(170, 184, 204), false, 10, Enum.TextXAlignment.Right)

		statRows[statId] = {
			levelLbl = levelLbl,
			detailLbl = detailLbl,
			xpFill = xpFill,
			xpText = xpText,
		}
	end
end

local function buildGearModal()
	gearModal = createModalBase("GearModal", "Gear Shop (5 Slots • Tiers +2/+4/+6/+8)", UDim2.new(0, 500, 0, 380))
	local buyGearEvent = Remotes.getEvent("BuyGear")

	for i, slot in ipairs(Gear.SLOTS) do
		local def = Stats.DEFINITIONS[slot.stat]
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -28, 0, 56)
		row.Position = UDim2.new(0, 14, 0, 52 + (i - 1) * 62)
		row.BackgroundColor3 = Color3.fromRGB(28, 36, 48)
		row.BorderSizePixel = 0
		row.Parent = gearModal
		makeCorner(row, 8)

		local accent = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
		makeText(row, slot.name .. "  (+" .. def.displayName .. ")", UDim2.new(0.55, 0, 0, 20), UDim2.new(0, 14, 0, 6), Color3.fromRGB(255, 255, 255), true, 14)
		local statusLbl = makeText(row, "Current: None", UDim2.new(0.55, 0, 0, 18), UDim2.new(0, 14, 0, 28), accent, false, 12)
		local nextLbl = makeText(row, "Next: Standard (+2) • 1,500", UDim2.new(0.36, 0, 0, 16), UDim2.new(0.46, 0, 0, 34), Color3.fromRGB(220, 228, 240), false, 11, Enum.TextXAlignment.Right)

		local buyBtn = makeButton(row, "Upgrade", UDim2.new(0, 112, 0, 30), UDim2.new(1, -122, 0, 6), Color3.fromRGB(54, 142, 86))
		buyBtn.MouseButton1Click:Connect(function()
			buyGearEvent:FireServer(slot.id)
		end)

		gearCards[slot.id] = {
			statusLbl = statusLbl,
			buyBtn = buyBtn,
			nextLbl = nextLbl,
		}
	end
end

local function buildTicketModal()
	ticketModal = createModalBase("TicketModal", "Gym Ticket Desk", UDim2.new(0, 440, 0, 290))
	ticketHeaderSub = makeText(ticketModal, "Timer counts down ONLY while inside the Gym.", UDim2.new(1, -28, 0, 30), UDim2.new(0, 14, 0, 46), Color3.fromRGB(190, 214, 236), false, 13)

	local buyTicketEvent = Remotes.getEvent("BuyGymTicket")

	for i, tier in ipairs(GymTiers.TIERS) do
		local card = Instance.new("Frame")
		card.Size = UDim2.new(1, -28, 0, 56)
		card.Position = UDim2.new(0, 14, 0, 86 + (i - 1) * 64)
		card.BackgroundColor3 = Color3.fromRGB(28, 36, 48)
		card.BorderSizePixel = 0
		card.Parent = ticketModal
		makeCorner(card, 8)

		makeText(card, tier.label, UDim2.new(0.48, 0, 0, 22), UDim2.new(0, 14, 0, 6), Color3.fromRGB(255, 255, 255), true, 15)
		local priceLbl = makeText(card, "FREE (Welcome Pass)", UDim2.new(0.55, 0, 0, 18), UDim2.new(0, 14, 0, 30), Color3.fromRGB(124, 238, 162), true, 12)

		local buyBtn = makeButton(card, "Claim / Buy", UDim2.new(0, 126, 0, 36), UDim2.new(1, -138, 0.5, -18), Color3.fromRGB(48, 124, 198))
		local mins = tier.durationMinutes
		buyBtn.MouseButton1Click:Connect(function()
			buyTicketEvent:FireServer(mins)
		end)

		ticketButtons[mins] = {
			priceLbl = priceLbl,
			buyBtn = buyBtn,
		}
	end
end

local function buildRouteCardModal()
	routeCardModal = createModalBase("RouteCardModal", "Mountain Route Card", UDim2.new(0, 420, 0, 286))
	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Size = UDim2.new(1, -28, 1, -64)
	body.Position = UDim2.new(0, 14, 0, 50)
	body.BackgroundColor3 = Color3.fromRGB(28, 36, 48)
	body.BorderSizePixel = 0
	body.Parent = routeCardModal
	makeCorner(body, 10)

	makeText(body, "", UDim2.new(1, -24, 0, 24), UDim2.new(0, 12, 0, 10), Color3.fromRGB(255, 255, 255), true, 17).Name = "MName"
	makeText(body, "", UDim2.new(1, -24, 0, 20), UDim2.new(0, 12, 0, 38), Color3.fromRGB(190, 210, 228), false, 13).Name = "MMeta"
	makeText(body, "", UDim2.new(1, -24, 0, 24), UDim2.new(0, 12, 0, 68), Color3.fromRGB(255, 222, 128), true, 14).Name = "CRCompare"
	makeText(body, "", UDim2.new(1, -24, 0, 24), UDim2.new(0, 12, 0, 98), Color3.fromRGB(255, 255, 255), true, 14).Name = "ReachCompare"
	makeText(body, "", UDim2.new(1, -24, 0, 24), UDim2.new(0, 12, 0, 126), Color3.fromRGB(255, 255, 255), true, 14).Name = "JumpCompare"
	makeText(body, "", UDim2.new(1, -24, 0, 22), UDim2.new(0, 12, 0, 158), Color3.fromRGB(148, 238, 174), false, 13).Name = "Rewards"

	local climbBtn = makeButton(body, "Start Climb", UDim2.new(1, -24, 0, 34), UDim2.new(0, 12, 1, -44), Color3.fromRGB(54, 146, 88))
	climbBtn.Name = "StartClimbBtn"
	climbBtn.MouseButton1Click:Connect(function()
		if activeRouteCardId then
			Remotes.getEvent("ClimbRequest"):FireServer("StartClimb", { mountainId = activeRouteCardId })
			routeCardModal.Visible = false
		end
	end)
end

local function buildYardModal()
	yardModal = createModalBase("YardModal", "Outdoor AFK Yard (Free)", UDim2.new(0, 440, 0, 310))
	yardModalSummary = makeText(
		yardModal,
		"5 XP/min + 2 coins/min • Cap: 90 min/day (resets 00:00 UTC) • Rest Set every 4 min.",
		UDim2.new(1, -28, 0, 38),
		UDim2.new(0, 14, 0, 46),
		Color3.fromRGB(190, 232, 198),
		false,
		12
	)

	local yardEvent = Remotes.getEvent("YardAction")
	for i, statId in ipairs(Stats.STAT_ORDER) do
		local def = Stats.DEFINITIONS[statId]
		local col = (i - 1) % 2
		local rowIdx = math.floor((i - 1) / 2)
		local btn = makeButton(
			yardModal,
			"Train " .. def.displayName,
			UDim2.new(0.45, 0, 0, 42),
			UDim2.new(0.03 + col * 0.49, 0, 0, 96 + rowIdx * 50),
			Color3.fromRGB(def.color[1], def.color[2], def.color[3]),
			Color3.fromRGB(14, 18, 24)
		)
		btn.MouseButton1Click:Connect(function()
			yardEvent:FireServer("StartTraining", statId)
			yardModal.Visible = false
		end)
	end

	local stopBtn = makeButton(yardModal, "Stop Training", UDim2.new(0.45, 0, 0, 42), UDim2.new(0.52, 0, 0, 196), Color3.fromRGB(118, 56, 56))
	stopBtn.MouseButton1Click:Connect(function()
		yardEvent:FireServer("StopTraining")
		yardModal.Visible = false
	end)

	local checkBtn = makeButton(yardModal, "REST SET CHECK-IN", UDim2.new(0.94, 0, 0, 40), UDim2.new(0.03, 0, 0, 254), Color3.fromRGB(54, 174, 102))
	checkBtn.MouseButton1Click:Connect(function()
		yardEvent:FireServer("RestSetCheckIn")
	end)
end

local function buildYardBar()
	yardBar = Instance.new("Frame")
	yardBar.Name = "YardBar"
	yardBar.Size = UDim2.new(0, 390, 0, 48)
	yardBar.AnchorPoint = Vector2.new(0.5, 0)
	yardBar.Position = UDim2.new(0.5, 0, 0, 74)
	yardBar.BackgroundColor3 = Color3.fromRGB(22, 42, 32)
	yardBar.BorderSizePixel = 0
	yardBar.Visible = false
	yardBar.Parent = screenGui
	makeCorner(yardBar, 10)
	makeStroke(yardBar, Color3.fromRGB(92, 224, 138), 2)

	yardBarText = makeText(yardBar, "Yard: Reach • Check-in in 04:00", UDim2.new(0, 246, 1, 0), UDim2.new(0, 12, 0, 0), Color3.fromRGB(235, 252, 238), true, 13)
	restSetBtn = makeButton(yardBar, "REST SET", UDim2.new(0, 114, 0, 34), UDim2.new(1, -124, 0.5, -17), Color3.fromRGB(56, 192, 108))
	restSetBtn.MouseButton1Click:Connect(function()
		Remotes.getEvent("YardAction"):FireServer("RestSetCheckIn")
	end)
end

local function buildClimbHUD()
	climbHUD = Instance.new("Frame")
	climbHUD.Name = "ClimbHUD"
	climbHUD.Size = UDim2.new(1, 0, 1, 0)
	climbHUD.BackgroundTransparency = 1
	climbHUD.Visible = false
	climbHUD.Parent = screenGui

	-- Bottom-center Stamina card
	local stamCard = Instance.new("Frame")
	stamCard.Size = UDim2.new(0, 340, 0, 82)
	stamCard.AnchorPoint = Vector2.new(0.5, 1)
	stamCard.Position = UDim2.new(0.5, 0, 1, -22)
	stamCard.BackgroundColor3 = Color3.fromRGB(16, 22, 32)
	stamCard.BackgroundTransparency = 0.12
	stamCard.BorderSizePixel = 0
	stamCard.Parent = climbHUD
	makeCorner(stamCard, 12)
	local scStroke = Instance.new("UIStroke")
	scStroke.Color = Color3.fromRGB(84, 108, 140)
	scStroke.Thickness = 2
	scStroke.Parent = stamCard
	stamCardStroke = scStroke

	climbHeaderLabel = makeText(stamCard, "Climbing Pebble Hill  •  Hold 0/10", UDim2.new(1, -24, 0, 20), UDim2.new(0, 12, 0, 6), Color3.fromRGB(255, 222, 120), true, 13)

	local barBg = Instance.new("Frame")
	barBg.Size = UDim2.new(1, -24, 0, 22)
	barBg.Position = UDim2.new(0, 12, 0, 30)
	barBg.BackgroundColor3 = Color3.fromRGB(36, 42, 54)
	barBg.BorderSizePixel = 0
	barBg.Parent = stamCard
	makeCorner(barBg, 8)

	staminaFill = Instance.new("Frame")
	staminaFill.Size = UDim2.new(1, 0, 1, 0)
	staminaFill.BackgroundColor3 = Color3.fromRGB(82, 224, 128)
	staminaFill.BorderSizePixel = 0
	staminaFill.Parent = barBg
	makeCorner(staminaFill, 8)

	staminaText = makeText(barBg, "105 / 105", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), Color3.fromRGB(255, 255, 255), true, 12, Enum.TextXAlignment.Center)
	targetInfoLabel = makeText(stamCard, "Press the exact key shown (A / W / D or Arrows)", UDim2.new(1, -24, 0, 18), UDim2.new(0, 12, 0, 56), Color3.fromRGB(190, 214, 238), false, 12)

	-- Strict directional mobile touch buttons (LEFT [A], UP [W], RIGHT [D])
	local padSpecs = {
		{ dir = "LEFT", label = "◀ LEFT [A]", x = -226, y = -96 },
		{ dir = "UP", label = "▲ UP [W]", x = -150, y = -156 },
		{ dir = "RIGHT", label = "RIGHT [D] ▶", x = -74, y = -96 },
	}
	for _, spec in ipairs(padSpecs) do
		local btn = makeButton(
			climbHUD,
			spec.label,
			UDim2.new(0, 108, 0, 54),
			UDim2.new(1, spec.x, 1, spec.y),
			Color3.fromRGB(48, 60, 78)
		)
		btn.AnchorPoint = Vector2.new(0.5, 0)
		btn.TextSize = 13
		makeStroke(btn, Color3.fromRGB(120, 142, 174), 1.5)
		local d = spec.dir
		btn.MouseButton1Click:Connect(function()
			if onDirGrabPressed then
				onDirGrabPressed(d)
			end
		end)
		dirButtons[d] = btn
	end

	dropButton = makeButton(climbHUD, "Exit Climb [Bksp]", UDim2.new(0, 128, 0, 32), UDim2.new(1, -148, 1, -206), Color3.fromRGB(122, 54, 54))
	dropButton.TextSize = 12
	dropButton.MouseButton1Click:Connect(function()
		if onDropPressed then
			onDropPressed()
		end
	end)

	-- Timing Ring for Technique Perfect Window & Dyno launches
	timingRingFrame = Instance.new("Frame")
	timingRingFrame.Name = "TimingRing"
	timingRingFrame.Size = UDim2.new(0, 128, 0, 128)
	timingRingFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	timingRingFrame.Position = UDim2.new(0.5, 0, 0.42, 0)
	timingRingFrame.BackgroundTransparency = 1
	timingRingFrame.Visible = false
	timingRingFrame.Parent = climbHUD

	timingSweetRing = Instance.new("Frame")
	timingSweetRing.Size = UDim2.new(0, 64, 0, 64)
	timingSweetRing.AnchorPoint = Vector2.new(0.5, 0.5)
	timingSweetRing.Position = UDim2.fromScale(0.5, 0.5)
	timingSweetRing.BackgroundTransparency = 1
	timingSweetRing.Parent = timingRingFrame
	makeCorner(timingSweetRing, 999)
	makeStroke(timingSweetRing, Color3.fromRGB(92, 246, 146), 4)

	timingMovingRing = Instance.new("Frame")
	timingMovingRing.Size = UDim2.new(0, 120, 0, 120)
	timingMovingRing.AnchorPoint = Vector2.new(0.5, 0.5)
	timingMovingRing.Position = UDim2.fromScale(0.5, 0.5)
	timingMovingRing.BackgroundTransparency = 1
	timingMovingRing.Parent = timingRingFrame
	makeCorner(timingMovingRing, 999)
	makeStroke(timingMovingRing, Color3.fromRGB(255, 224, 92), 3)

	makeText(timingRingFrame, "PERFECT", UDim2.new(1, 0, 0, 18), UDim2.new(0, 0, 1, 2), Color3.fromRGB(118, 255, 168), true, 12, Enum.TextXAlignment.Center)
end

local function refreshRouteCardModal()
	if not activeRouteCardId or not currentSnapshot then
		return
	end
	local cfg = Mountains.getById(activeRouteCardId)
	if not cfg then
		return
	end
	local body = routeCardModal:FindFirstChild("Body")
	if not body then
		return
	end

	local cr = currentSnapshot.climberRating or 5
	local caps = currentSnapshot.capabilities
	local reach = if caps then caps.reach else 6.2
	local jump = if caps then caps.jump else 7.25
	local cleared = currentSnapshot.clearedMountains and currentSnapshot.clearedMountains[cfg.id] == true

	local mName = body:FindFirstChild("MName") :: TextLabel
	local mMeta = body:FindFirstChild("MMeta") :: TextLabel
	local crLbl = body:FindFirstChild("CRCompare") :: TextLabel
	local rLbl = body:FindFirstChild("ReachCompare") :: TextLabel
	local jLbl = body:FindFirstChild("JumpCompare") :: TextLabel
	local rewLbl = body:FindFirstChild("Rewards") :: TextLabel

	mName.Text = cfg.name .. (if cleared then "  [SUMMITED]" else "")
	mMeta.Text = string.format(
		"Height %d  •  %d Moves  •  %s",
		cfg.height,
		cfg.moves,
		if cfg.restLedgeEvery > 0 then ("Rest ledge every " .. tostring(cfg.restLedgeEvery) .. " moves") else "No rest ledges"
	)

	local crOk = cr >= cfg.gateCR
	crLbl.Text = string.format("CR Gate: %d  vs  Your CR: %d  %s", cfg.gateCR, cr, if crOk then "[OK]" else "[LOCKED]")
	crLbl.TextColor3 = if crOk then Color3.fromRGB(112, 238, 152) else Color3.fromRGB(255, 118, 118)

	local rOk = reach + 0.03 >= cfg.cruxReach
	rLbl.Text = string.format("Reach Crux: %.1f  vs  Yours: %.2f  %s", cfg.cruxReach, reach, if rOk then "[READY]" else "[NEED MORE]")
	rLbl.TextColor3 = if rOk then Color3.fromRGB(112, 238, 152) else Color3.fromRGB(255, 186, 98)

	local jOk = jump + 0.03 >= cfg.cruxJump
	jLbl.Text = string.format("Dyno Crux: %.1f  vs  Yours: %.2f  %s", cfg.cruxJump, jump, if jOk then "[READY]" else "[NEED MORE]")
	jLbl.TextColor3 = if jOk then Color3.fromRGB(112, 238, 152) else Color3.fromRGB(255, 186, 98)

	rewLbl.Text = string.format("First Clear: %d coins  •  Repeat: %d coins", cfg.firstClearCoins, cfg.repeatCoins)
end

local function updatePhysicalWorldSigns(snapshot: { [string]: any })
	local worldFolder = Workspace:FindFirstChild("CruxWorld")
	if not worldFolder then
		return
	end

	local cr = snapshot.climberRating or 5
	local caps = snapshot.capabilities
	local reach = if caps then caps.reach else 6.2
	local jump = if caps then caps.jump else 7.25
	local clearedMap = snapshot.clearedMountains or {}

	-- Update Route Card signs on all 3 mountains
	for _, cfg in ipairs(Mountains.LIST) do
		local mModel = worldFolder:FindFirstChild("Mountain_" .. cfg.id)
		local card = mModel and mModel:FindFirstChild("RouteCard_" .. cfg.id)
		local sg = card and card:FindFirstChild("RouteCardGui")
		if sg then
			local crLbl = sg:FindFirstChild("PlayerCRStatus")
			local rLbl = sg:FindFirstChild("PlayerReachValue")
			local jLbl = sg:FindFirstChild("PlayerJumpValue")
			if crLbl and crLbl:IsA("TextLabel") then
				local ok = cr >= cfg.gateCR
				crLbl.Text = string.format("Gate CR %d  |  You: %d %s", cfg.gateCR, cr, if ok then "[OPEN]" else "[LOCKED]")
				crLbl.TextColor3 = if ok then Color3.fromRGB(118, 244, 158) else Color3.fromRGB(255, 124, 124)
			end
			if rLbl and rLbl:IsA("TextLabel") then
				local ok = reach + 0.03 >= cfg.cruxReach
				rLbl.Text = string.format("Reach Crux %.1f  vs  %.2f", cfg.cruxReach, reach)
				rLbl.TextColor3 = if ok then Color3.fromRGB(118, 244, 158) else Color3.fromRGB(255, 184, 96)
			end
			if jLbl and jLbl:IsA("TextLabel") then
				local ok = jump + 0.03 >= cfg.cruxJump
				jLbl.Text = string.format("Dyno Crux %.1f  vs  %.2f", cfg.cruxJump, jump)
				jLbl.TextColor3 = if ok then Color3.fromRGB(118, 244, 158) else Color3.fromRGB(255, 184, 96)
			end
		end
	end

	-- Update Summit Board completion badges
	local board = worldFolder:FindFirstChild("SummitBoard")
	local panel = board and board:FindFirstChild("BoardPanel")
	local bGui = panel and panel:FindFirstChild("SummitBoardGui")
	if bGui then
		for _, cfg in ipairs(Mountains.LIST) do
			local row = bGui:FindFirstChild("Row_" .. cfg.id)
			local st = row and row:FindFirstChild("Status_" .. cfg.id)
			if st and st:IsA("TextLabel") then
				if clearedMap[cfg.id] then
					st.Text = "CLEARED ✓"
					st.TextColor3 = Color3.fromRGB(112, 244, 152)
				elseif cr >= cfg.gateCR then
					st.Text = "READY"
					st.TextColor3 = Color3.fromRGB(122, 212, 255)
				else
					st.Text = "CR " .. tostring(cfg.gateCR)
					st.TextColor3 = Color3.fromRGB(255, 166, 98)
				end
			end
		end
	end
end

function UIController.init()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "CruxHUD"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = playerGui

	toastContainer = Instance.new("Frame")
	toastContainer.Name = "Toasts"
	toastContainer.Size = UDim2.new(0, 320, 0, 220)
	toastContainer.AnchorPoint = Vector2.new(1, 0)
	toastContainer.Position = UDim2.new(1, -14, 0, 76)
	toastContainer.BackgroundTransparency = 1
	toastContainer.Parent = screenGui

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.VerticalAlignment = Enum.VerticalAlignment.Top
	layout.Parent = toastContainer

	buildTopBar()
	buildStatsPanel()
	buildGearModal()
	buildTicketModal()
	buildRouteCardModal()
	buildYardModal()
	buildYardBar()
	buildClimbHUD()
end

function UIController.setClimbCallbacks(dirGrabFn: (string) -> (), dropFn: () -> ())
	onDirGrabPressed = dirGrabFn
	onDropPressed = dropFn
end

function UIController.openModal(modalName: string, arg: any?)
	closeAllModals()
	if modalName == "TicketDesk" then
		ticketModal.Visible = true
	elseif modalName == "GearShop" then
		gearModal.Visible = true
	elseif modalName == "Yard" then
		yardModal.Visible = true
	elseif modalName == "Stats" then
		statsPanel.Visible = true
	elseif modalName == "RouteCard" and type(arg) == "string" then
		activeRouteCardId = arg
		refreshRouteCardModal()
		routeCardModal.Visible = true
	end
end

function UIController.showToast(title: string, message: string, kind: string?)
	local accent = Color3.fromRGB(98, 186, 255)
	if kind == "success" then
		accent = Color3.fromRGB(92, 232, 142)
	elseif kind == "warning" then
		accent = Color3.fromRGB(255, 198, 76)
	elseif kind == "error" then
		accent = Color3.fromRGB(255, 102, 102)
	end

	local toast = Instance.new("Frame")
	toast.Size = UDim2.new(1, 0, 0, 58)
	toast.BackgroundColor3 = Color3.fromRGB(18, 24, 34)
	toast.BackgroundTransparency = 0.08
	toast.BorderSizePixel = 0
	toast.Parent = toastContainer
	makeCorner(toast, 10)
	makeStroke(toast, accent, 1.5)

	makeText(toast, title, UDim2.new(1, -18, 0, 20), UDim2.new(0, 10, 0, 6), accent, true, 13)
	makeText(toast, message, UDim2.new(1, -18, 0, 28), UDim2.new(0, 10, 0, 25), Color3.fromRGB(235, 242, 250), false, 11)

	task.delay(4.2, function()
		if toast.Parent then
			local tween = TweenService:Create(toast, TweenInfo.new(0.28), { BackgroundTransparency = 1 })
			tween:Play()
			task.delay(0.3, function()
				toast:Destroy()
			end)
		end
	end)
end

function UIController.updateState(snapshot: { [string]: any })
	currentSnapshot = snapshot
	local coins = snapshot.coins or 0
	local cr = snapshot.climberRating or 5
	local welcomeLeft = snapshot.welcomePassesRemaining or 0
	local ticketSec = snapshot.gymTicketSeconds or 0
	local runtime = snapshot.runtime or {}
	local caps = snapshot.capabilities or {}

	coinsLabel.Text = string.format("%d Coins", coins)
	crLabel.Text = string.format("CR %d / 200", cr)

	local timerState = if runtime.gymTicketActive then "ACTIVE" else "PAUSED"
	gymTimerLabel.Text = string.format("Gym Pass: %s (%s)", formatMMSS(ticketSec), timerState)
	gymTimerLabel.TextColor3 = if runtime.gymTicketActive then Color3.fromRGB(118, 246, 162) else Color3.fromRGB(220, 228, 238)
	welcomeBadgeLabel.Text = if welcomeLeft > 0
		then string.format("Welcome Passes: %d/%d Free", welcomeLeft, GymTiers.FREE_WELCOME_SESSIONS)
		else "Welcome Passes: Used"

	-- Stats rows
	for _, statId in ipairs(Stats.STAT_ORDER) do
		local row = statRows[statId]
		if row then
			local base = (snapshot.stats and snapshot.stats[statId]) or 1
			local bonus = (snapshot.gearBonuses and snapshot.gearBonuses[statId]) or 0
			local xp = (snapshot.xp and snapshot.xp[statId]) or 0
			local needed = (snapshot.xpToNext and snapshot.xpToNext[statId]) or 0

			row.levelLbl.Text = if bonus > 0
				then string.format("Lv %d (+%d Gear)", base, bonus)
				else string.format("Lv %d", base)

			if statId == "Reach" then
				row.detailLbl.Text = string.format("%.2f studs max hold", caps.reach or 6.2)
			elseif statId == "Jump" then
				row.detailLbl.Text = string.format("%.2f studs max Dyno", caps.jump or 7.25)
			elseif statId == "Grip" then
				row.detailLbl.Text = string.format("%d stamina pool", math.floor(caps.staminaPool or 105))
			elseif statId == "Technique" then
				row.detailLbl.Text = string.format("Cost %.2f • Perfect %.2fs", caps.moveCost or 5.93, caps.perfectWindow or 0.155)
			elseif statId == "Endurance" then
				row.detailLbl.Text = string.format("%.2f stam/s on ledges", caps.enduranceRecovery or 4.15)
			end

			if needed > 0 then
				row.xpFill.Size = UDim2.new(math.clamp(xp / needed, 0, 1), 0, 1, 0)
				row.xpText.Text = string.format("%d / %d XP", xp, needed)
			else
				row.xpFill.Size = UDim2.new(1, 0, 1, 0)
				row.xpText.Text = "MAX (Lv 40)"
			end
		end
	end

	-- Gear shop cards
	for _, slot in ipairs(Gear.SLOTS) do
		local card = gearCards[slot.id]
		if card then
			local ownedTier = (snapshot.ownedGear and snapshot.ownedGear[slot.id]) or 0
			local curInfo = Gear.getTierInfo(ownedTier)
			local nextInfo = Gear.getNextTierInfo(ownedTier)
			card.statusLbl.Text = if curInfo
				then string.format("Owned: %s (+%d %s)", curInfo.tierName, curInfo.bonusLevels, slot.stat)
				else "Owned: None (+0)"

			if nextInfo then
				card.nextLbl.Text = string.format("%s (+%d) • %d c", nextInfo.tierName, nextInfo.bonusLevels, nextInfo.cost)
				card.buyBtn.Text = "Buy T" .. tostring(nextInfo.tier)
				card.buyBtn.BackgroundColor3 = if coins >= nextInfo.cost then Color3.fromRGB(54, 148, 86) else Color3.fromRGB(78, 84, 96)
			else
				card.nextLbl.Text = "MAX TIER (+8)"
				card.buyBtn.Text = "MAX"
				card.buyBtn.BackgroundColor3 = Color3.fromRGB(64, 92, 118)
			end
		end
	end

	-- Ticket Desk modal prices
	ticketHeaderSub.Text = if welcomeLeft > 0
		then string.format("CR %d • Every station trains 2 stats (100%% + 50%% XP)! %d free Welcome Passes left.", cr, welcomeLeft)
		else string.format("CR %d • 2 stats/station (100%% + 50%% XP) • 10m=100+6×CR | 30m=2.5× | 60m=4×", cr)

	for _, tier in ipairs(GymTiers.TIERS) do
		local entry = ticketButtons[tier.durationMinutes]
		if entry then
			local price, isFree = GymTiers.getEffectivePrice(tier.durationMinutes, cr, snapshot.welcomePassesUsed or 0)
			if isFree then
				entry.priceLbl.Text = "FREE (Welcome Pass)"
				entry.priceLbl.TextColor3 = Color3.fromRGB(122, 244, 162)
				entry.buyBtn.Text = "Claim Free"
				entry.buyBtn.BackgroundColor3 = Color3.fromRGB(48, 162, 92)
			else
				entry.priceLbl.Text = string.format("%d coins", price or 0)
				entry.priceLbl.TextColor3 = Color3.fromRGB(255, 218, 96)
				entry.buyBtn.Text = "Buy Pass"
				entry.buyBtn.BackgroundColor3 = if coins >= (price or 0) then Color3.fromRGB(48, 124, 198) else Color3.fromRGB(78, 84, 96)
			end
		end
	end

	-- AFK Yard bar & modal summary
	local yardUsed = snapshot.yardSecondsUsedToday or 0
	local yardCap = snapshot.yardDailyCapSeconds or GymTiers.YARD_DAILY_CAP_SECONDS
	local remainMin = math.max(0, (yardCap - yardUsed) / 60)
	yardModalSummary.Text = string.format(
		"5 XP/min + 2 coins/min • Remaining today: %.1f / 90 min (resets 00:00 UTC) • Rest Set every 4 min.",
		remainMin
	)

	if runtime.yardActiveStat then
		yardBar.Visible = true
		if runtime.yardPausedForCheckIn then
			yardBarText.Text = string.format("Yard PAUSED (%s) — Press REST SET!", runtime.yardActiveStat)
			yardBarText.TextColor3 = Color3.fromRGB(255, 212, 96)
			restSetBtn.BackgroundColor3 = Color3.fromRGB(238, 152, 44)
		else
			yardBarText.Text = string.format(
				"Yard: %s • Check-in in %s",
				runtime.yardActiveStat,
				formatMMSS(runtime.yardSecondsUntilCheckIn or 0)
			)
			yardBarText.TextColor3 = Color3.fromRGB(224, 252, 232)
			restSetBtn.BackgroundColor3 = Color3.fromRGB(56, 178, 102)
		end
	else
		yardBar.Visible = false
	end

	refreshRouteCardModal()
	updatePhysicalWorldSigns(snapshot)
end

function UIController.flashClimbMistake(expectedText: string)
	mistakeFlashUntil = os.clock() + 0.48
	mistakeFlashText = expectedText
end

function UIController.updateClimbHUD(state: { [string]: any }, targetInfo: { [string]: any }?, candidateByDir: { [string]: any }?)
	if not state or not state.active then
		climbHUD.Visible = false
		timingRingFrame.Visible = false
		return
	end
	climbHUD.Visible = true

	local cur = state.currentHoldIndex or 0
	local total = state.totalMoves or 0
	local mName = state.mountainName or state.mountainId or "Route"
	climbHeaderLabel.Text = string.format(
		"%s  •  Hold %d/%d%s",
		mName,
		cur,
		total,
		if state.onRestLedge then "  [RESTING]" else ""
	)

	local stam = state.stamina or 0
	local maxStam = math.max(1, state.maxStamina or 100)
	local ratio = math.clamp(stam / maxStam, 0, 1)
	staminaFill.Size = UDim2.new(ratio, 0, 1, 0)
	if state.onRestLedge then
		staminaFill.BackgroundColor3 = Color3.fromRGB(82, 218, 255)
	elseif ratio < 0.25 then
		staminaFill.BackgroundColor3 = Color3.fromRGB(244, 92, 86)
	else
		staminaFill.BackgroundColor3 = Color3.fromRGB(82, 224, 128)
	end
	staminaText.Text = string.format("%d / %d", math.floor(stam + 0.5), math.floor(maxStam + 0.5))

	local flashingRed = os.clock() < mistakeFlashUntil
	stamCardStroke.Color = if flashingRed then Color3.fromRGB(248, 68, 68) else Color3.fromRGB(84, 108, 140)

	local dirMap = candidateByDir or {}
	for dir, btn in pairs(dirButtons) do
		local cand = dirMap[dir]
		if cand then
			if cand.reachable then
				btn.BackgroundColor3 = if cand.isDyno then Color3.fromRGB(238, 138, 42) else Color3.fromRGB(48, 178, 98)
			else
				btn.BackgroundColor3 = Color3.fromRGB(98, 92, 84)
			end
		else
			btn.BackgroundColor3 = if flashingRed then Color3.fromRGB(118, 42, 42) else Color3.fromRGB(44, 52, 66)
		end
	end

	if flashingRed then
		targetInfoLabel.Text = "✗ " .. mistakeFlashText .. " (-2 stamina)"
		targetInfoLabel.TextColor3 = Color3.fromRGB(255, 118, 118)
	elseif targetInfo and targetInfo.holdId then
		local dist = targetInfo.distance or 0
		local dir = targetInfo.direction or "UP"
		local keyHint = if dir == "LEFT" then "[A / ←]" elseif dir == "RIGHT" then "[D / →]" else "[W / ↑]"
		targetInfoLabel.TextColor3 = Color3.fromRGB(190, 214, 238)
		if targetInfo.isDyno then
			targetInfoLabel.Text = string.format("DYNO %s %.2f studs (%s)", keyHint, dist, if targetInfo.reachable then "In Jump range" else "Out of Jump range")
		else
			targetInfoLabel.Text = string.format("Press %s • %.2f studs (%s)", keyHint, dist, if targetInfo.reachable then "Match key!" else "Out of Reach")
		end
	else
		targetInfoLabel.TextColor3 = Color3.fromRGB(190, 214, 238)
		targetInfoLabel.Text = "Match the exact key prompt on the next hold"
	end
end

function UIController.updateTimingRing(visible: boolean, phase: number, perfectRatio: number, isDyno: boolean)
	timingRingFrame.Visible = visible
	if not visible then
		return
	end
	local sweetSize = math.clamp(math.floor(46 + perfectRatio * 48), 44, 96)
	timingSweetRing.Size = UDim2.new(0, sweetSize, 0, sweetSize)

	local ringPx = math.floor(24 + phase * 104)
	timingMovingRing.Size = UDim2.new(0, ringPx, 0, ringPx)
	local stroke = timingMovingRing:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if isDyno then Color3.fromRGB(255, 166, 56) else Color3.fromRGB(255, 224, 96)
	end
end

return UIController
