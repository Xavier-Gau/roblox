--!strict
-- Programmatic world builder for CRUX Basecamp, Gym (5 stations + Ticket Desk),
-- Outdoor AFK Yard, Gear Shop, Summit Board, and all 3 Launch Mountains.

local Workspace = game:GetService("Workspace")

local Config = script.Parent:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))
local Mountains = require(Config:WaitForChild("Mountains"))
local Gear = require(Config:WaitForChild("Gear"))

export type HoldEntry = {
	holdId: string,
	index: number,
	part: BasePart,
	localX: number,
	localY: number,
	kind: string,
	isDyno: boolean,
	isRestLedge: boolean,
	isAlternate: boolean,
	attachCFrame: CFrame,
	restStandCFrame: CFrame?,
}

export type MountainWorld = {
	config: Mountains.MountainConfig,
	model: Model,
	wallBaseCFrame: CFrame,
	wallFaceZ: number,
	holdsFolder: Folder,
	holdsById: { [string]: HoldEntry },
	orderedMainHolds: { HoldEntry },
	summitTrigger: BasePart,
	summitStandCFrame: CFrame,
	baseDropCFrame: CFrame,
	baseCenter: Vector3,
	routeCardPrompt: ProximityPrompt,
	startPrompt: ProximityPrompt,
	descendPrompt: ProximityPrompt,
}

export type StationEntry = {
	statId: Stats.StatId,
	name: string,
	position: Vector3,
	prompt: ProximityPrompt,
	model: Model,
}

export type WorldRegistry = {
	root: Folder,
	mountains: { [string]: MountainWorld },
	mountainOrder: { MountainWorld },
	gymInteriorCFrame: CFrame,
	gymInteriorSize: Vector3,
	gymInteriorZone: BasePart,
	gymStations: { [Stats.StatId]: StationEntry },
	ticketDeskPrompt: ProximityPrompt,
	yardCenter: Vector3,
	yardRadius: number,
	yardStations: { [Stats.StatId]: StationEntry },
	yardCheckInPrompt: ProximityPrompt,
	gearShopPosition: Vector3,
	gearShopPrompt: ProximityPrompt,
	summitBoardModel: Model,
	basecampSpawnCFrame: CFrame,
}

local WallGenerator = {}

local WALL_DEPTH = 26
local HOLD_PROTRUDE = 0.7
local CLIMBER_STANDOFF = 2.1

local function rgb(arr: { number }): Color3
	return Color3.fromRGB(arr[1], arr[2], arr[3])
end

local function makePart(props: { [string]: any }, parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if props.Position ~= nil and props.CFrame == nil then
		part.CFrame = CFrame.new(props.Position)
	end
	for k, v in pairs(props) do
		if k ~= "Position" then
			(part :: any)[k] = v
		end
	end
	part.Parent = parent
	return part
end

local function makeLabel(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3, bold: boolean?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Position = pos
	lbl.Text = text
	lbl.TextColor3 = color
	lbl.TextScaled = true
	lbl.FontFace = Font.fromEnum(if bold then Enum.Font.GothamBold else Enum.Font.GothamMedium)
	lbl.Parent = parent
	return lbl
end

local function makeBillboard(adornee: BasePart, title: string, subtitle: string?, accent: Color3?, offsetY: number?): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = "StationSign"
	gui.Size = UDim2.new(0, 190, 0, 56)
	gui.StudsOffset = Vector3.new(0, offsetY or 4.5, 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = 120
	gui.Parent = adornee

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(18, 24, 34)
	bg.BackgroundTransparency = 0.15
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = bg

	local stroke = Instance.new("UIStroke")
	stroke.Color = accent or Color3.fromRGB(255, 204, 84)
	stroke.Thickness = 2
	stroke.Parent = bg

	local titleLbl = makeLabel(bg, title, UDim2.new(0.92, 0, 0.54, 0), UDim2.new(0.04, 0, 0.06, 0), Color3.fromRGB(255, 255, 255), true)
	titleLbl.Name = "Title"
	if subtitle then
		local subLbl = makeLabel(bg, subtitle, UDim2.new(0.92, 0, 0.34, 0), UDim2.new(0.04, 0, 0.58, 0), Color3.fromRGB(205, 218, 232), false)
		subLbl.Name = "Subtitle"
	end
	return gui
end

local function makePrompt(parent: Instance, actionText: string, objectText: string, maxDist: number?): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = maxDist or 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	return prompt
end

local function makeTrail(fromPos: Vector3, toPos: Vector3, width: number, color: Color3, parent: Instance)
	local flatFrom = Vector3.new(fromPos.X, 0.12, fromPos.Z)
	local flatTo = Vector3.new(toPos.X, 0.12, toPos.Z)
	local delta = flatTo - flatFrom
	local dist = delta.Magnitude
	if dist < 2 then
		return
	end
	local mid = (flatFrom + flatTo) * 0.5
	makePart({
		Name = "TrailSegment",
		Size = Vector3.new(width, 0.24, dist),
		CFrame = CFrame.lookAt(mid, flatTo),
		Color = color,
		Material = Enum.Material.Ground,
		CanCollide = true,
	}, parent)
end

local function makePineTree(pos: Vector3, scale: number, parent: Instance)
	local model = Instance.new("Model")
	model.Name = "PineTree"
	model.Parent = parent

	local trunkH = 7 * scale
	makePart({
		Name = "Trunk",
		Size = Vector3.new(1.5 * scale, trunkH, 1.5 * scale),
		Position = pos + Vector3.new(0, trunkH * 0.5, 0),
		Color = Color3.fromRGB(98, 68, 44),
		Material = Enum.Material.Wood,
	}, model)

	local foliageColors = {
		Color3.fromRGB(40, 88, 52),
		Color3.fromRGB(48, 102, 58),
		Color3.fromRGB(58, 118, 68),
	}
	for tier = 1, 3 do
		local w = (9.5 - tier * 2.1) * scale
		local h = (5.2 - tier * 0.4) * scale
		local y = trunkH + (tier - 1) * 3.4 * scale
		makePart({
			Name = "Foliage" .. tostring(tier),
			Size = Vector3.new(w, h, w),
			Position = pos + Vector3.new(0, y, 0),
			Color = foliageColors[tier],
			Material = Enum.Material.Grass,
		}, model)
	end
end

local function buildBasecampPlaza(root: Folder): (Model, CFrame)
	local plaza = Instance.new("Model")
	plaza.Name = "Basecamp"
	plaza.Parent = root

	-- Central stone plaza pad
	makePart({
		Name = "PlazaFloor",
		Size = Vector3.new(90, 0.4, 90),
		Position = Vector3.new(0, 0.2, 10),
		Color = Color3.fromRGB(168, 162, 150),
		Material = Enum.Material.Cobblestone,
	}, plaza)

	-- Compass ring emblem in center
	makePart({
		Name = "CompassRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.5, 22, 22),
		CFrame = CFrame.new(0, 0.22, 10) * CFrame.Angles(0, 0, math.pi / 2),
		Color = Color3.fromRGB(228, 180, 68),
		Material = Enum.Material.SmoothPlastic,
	}, plaza)

	makePart({
		Name = "CompassInner",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.55, 17, 17),
		CFrame = CFrame.new(0, 0.24, 10) * CFrame.Angles(0, 0, math.pi / 2),
		Color = Color3.fromRGB(48, 56, 68),
		Material = Enum.Material.Slate,
	}, plaza)

	-- Basecamp overhead welcome arch
	local archZ = 48
	makePart({
		Name = "ArchLeft",
		Size = Vector3.new(2.5, 18, 2.5),
		Position = Vector3.new(-14, 9, archZ),
		Color = Color3.fromRGB(108, 76, 48),
		Material = Enum.Material.Wood,
	}, plaza)
	makePart({
		Name = "ArchRight",
		Size = Vector3.new(2.5, 18, 2.5),
		Position = Vector3.new(14, 9, archZ),
		Color = Color3.fromRGB(108, 76, 48),
		Material = Enum.Material.Wood,
	}, plaza)
	local banner = makePart({
		Name = "ArchBanner",
		Size = Vector3.new(31, 4.5, 2),
		CFrame = CFrame.lookAt(Vector3.new(0, 17.5, archZ), Vector3.new(0, 17.5, 0)),
		Color = Color3.fromRGB(28, 36, 48),
		Material = Enum.Material.WoodPlanks,
	}, plaza)
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.Parent = banner
	makeLabel(sg, "CRUX BASECAMP", UDim2.new(1, 0, 0.72, 0), UDim2.new(0, 0, 0.14, 0), Color3.fromRGB(255, 208, 86), true)
	local sgBack = Instance.new("SurfaceGui")
	sgBack.Face = Enum.NormalId.Back
	sgBack.Parent = banner
	makeLabel(sgBack, "CRUX BASECAMP", UDim2.new(1, 0, 0.72, 0), UDim2.new(0, 0, 0.14, 0), Color3.fromRGB(255, 208, 86), true)

	-- Lantern posts around plaza corners
	local lanternOffsets = {
		Vector3.new(-36, 0, -26),
		Vector3.new(36, 0, -26),
		Vector3.new(-36, 0, 44),
		Vector3.new(36, 0, 44),
	}
	for _, off in ipairs(lanternOffsets) do
		makePart({
			Name = "LanternPost",
			Size = Vector3.new(1, 9, 1),
			Position = off + Vector3.new(0, 4.5, 0),
			Color = Color3.fromRGB(64, 52, 42),
			Material = Enum.Material.Metal,
		}, plaza)
		makePart({
			Name = "LanternBulb",
			Size = Vector3.new(1.6, 1.6, 1.6),
			Position = off + Vector3.new(0, 9.6, 0),
			Color = Color3.fromRGB(255, 224, 138),
			Material = Enum.Material.Neon,
		}, plaza)
	end

	-- Warm-up boulders near perimeter
	local treesFolder = Instance.new("Folder")
	treesFolder.Name = "ScenicScenery"
	treesFolder.Parent = root

	local treeSpots = {
		Vector3.new(-155, 0, -85),
		Vector3.new(-175, 0, -135),
		Vector3.new(-140, 0, -210),
		Vector3.new(-215, 0, -195),
		Vector3.new(-95, 0, -250),
		Vector3.new(-65, 0, -185),
		Vector3.new(85, 0, -175),
		Vector3.new(125, 0, -245),
		Vector3.new(185, 0, -165),
		Vector3.new(235, 0, -195),
		Vector3.new(195, 0, -95),
		Vector3.new(175, 0, 45),
		Vector3.new(155, 0, 125),
		Vector3.new(-155, 0, 85),
		Vector3.new(-185, 0, 125),
		Vector3.new(-45, 0, 135),
		Vector3.new(35, 0, 145),
		Vector3.new(0, 0, 185),
		Vector3.new(-350, 0, -145),
		Vector3.new(410, 0, -145),
		Vector3.new(-145, 0, -390),
		Vector3.new(145, 0, -390),
	}
	for i, spot in ipairs(treeSpots) do
		local scale = 0.9 + ((i * 17) % 7) * 0.14
		makePineTree(spot, scale, treesFolder)
	end

	-- Distant perimeter cliff framing (~1500 x 1500 valley feel)
	local rimSpecs = {
		{ pos = Vector3.new(0, 45, -720), size = Vector3.new(1480, 90, 60) },
		{ pos = Vector3.new(-720, 38, 0), size = Vector3.new(60, 76, 1480) },
		{ pos = Vector3.new(720, 38, 0), size = Vector3.new(60, 76, 1480) },
		{ pos = Vector3.new(0, 26, 720), size = Vector3.new(1480, 52, 60) },
	}
	for idx, spec in ipairs(rimSpecs) do
		makePart({
			Name = "ValleyRim_" .. tostring(idx),
			Size = spec.size,
			Position = spec.pos,
			Color = Color3.fromRGB(102, 108, 120),
			Material = Enum.Material.Rock,
		}, treesFolder)
	end

	return plaza, CFrame.new(0, 3.5, 32)
end

local function buildSummitBoard(root: Folder): Model
	local board = Instance.new("Model")
	board.Name = "SummitBoard"
	board.Parent = root

	local pos = Vector3.new(0, 0, -36)
	local cf = CFrame.lookAt(pos, Vector3.new(0, 0, 32))

	makePart({
		Name = "BasePlinth",
		Size = Vector3.new(26, 1.8, 5),
		CFrame = cf * CFrame.new(0, 0.9, 0),
		Color = Color3.fromRGB(92, 96, 104),
		Material = Enum.Material.Slate,
	}, board)

	makePart({
		Name = "PostLeft",
		Size = Vector3.new(2, 15, 2),
		CFrame = cf * CFrame.new(-11.5, 8.5, 0),
		Color = Color3.fromRGB(88, 64, 42),
		Material = Enum.Material.Wood,
	}, board)

	makePart({
		Name = "PostRight",
		Size = Vector3.new(2, 15, 2),
		CFrame = cf * CFrame.new(11.5, 8.5, 0),
		Color = Color3.fromRGB(88, 64, 42),
		Material = Enum.Material.Wood,
	}, board)

	local panel = makePart({
		Name = "BoardPanel",
		Size = Vector3.new(22, 12.5, 1.2),
		CFrame = cf * CFrame.new(0, 9.2, -0.3),
		Color = Color3.fromRGB(22, 28, 38),
		Material = Enum.Material.SmoothPlastic,
	}, board)

	local sg = Instance.new("SurfaceGui")
	sg.Name = "SummitBoardGui"
	sg.Face = Enum.NormalId.Front
	sg.CanvasSize = Vector2.new(900, 520)
	sg.Parent = panel

	local header = makeLabel(sg, "SUMMIT BOARD — 3 LAUNCH MOUNTAINS", UDim2.new(0.94, 0, 0.14, 0), UDim2.new(0.03, 0, 0.03, 0), Color3.fromRGB(255, 206, 86), true)
	header.Name = "Header"

	for i, m in ipairs(Mountains.LIST) do
		local row = Instance.new("Frame")
		row.Name = "Row_" .. m.id
		row.Size = UDim2.new(0.94, 0, 0.23, 0)
		row.Position = UDim2.new(0.03, 0, 0.19 + (i - 1) * 0.26, 0)
		row.BackgroundColor3 = Color3.fromRGB(34, 44, 58)
		row.BorderSizePixel = 0
		row.Parent = sg

		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0, 10)
		rc.Parent = row

		makeLabel(row, m.name, UDim2.new(0.32, 0, 0.50, 0), UDim2.new(0.02, 0, 0.08, 0), Color3.fromRGB(255, 255, 255), true)
		local meta = string.format("H:%d  |  Moves:%d  |  Gate CR %d", m.height, m.moves, m.gateCR)
		makeLabel(row, meta, UDim2.new(0.50, 0, 0.36, 0), UDim2.new(0.02, 0, 0.56, 0), Color3.fromRGB(190, 210, 228), false)

		local cruxTxt = string.format("Crux: %.1f R / %.1f J  |  +%d / +%d", m.cruxReach, m.cruxJump, m.firstClearCoins, m.repeatCoins)
		makeLabel(row, cruxTxt, UDim2.new(0.42, 0, 0.42, 0), UDim2.new(0.35, 0, 0.12, 0), Color3.fromRGB(255, 222, 130), false)

		local statusLbl = makeLabel(row, "UNCLIMBED", UDim2.new(0.20, 0, 0.56, 0), UDim2.new(0.78, 0, 0.22, 0), Color3.fromRGB(255, 166, 98), true)
		statusLbl.Name = "Status_" .. m.id
	end

	return board
end

local function buildGym(root: Folder): (CFrame, Vector3, BasePart, { [Stats.StatId]: StationEntry }, ProximityPrompt)
	local gym = Instance.new("Model")
	gym.Name = "ClimbingGym"
	gym.Parent = root

	local center = Vector3.new(-95, 0, 10)
	local width = 76
	local depth = 64
	local height = 26
	-- Front entrance faces East (+X toward Basecamp)
	local gymCF = CFrame.lookAt(center, Vector3.new(0, 0, 10))

	-- Floor slab
	makePart({
		Name = "GymFloor",
		Size = Vector3.new(width, 0.8, depth),
		CFrame = gymCF * CFrame.new(0, 0.4, 0),
		Color = Color3.fromRGB(58, 66, 82),
		Material = Enum.Material.SmoothPlastic,
	}, gym)

	-- Walls (front wall has wide open entrance)
	local wallColor = Color3.fromRGB(224, 220, 212)
	local trimColor = Color3.fromRGB(38, 92, 146)
	-- Back wall (+Z in gymCF)
	makePart({
		Name = "BackWall",
		Size = Vector3.new(width, height, 2),
		CFrame = gymCF * CFrame.new(0, height * 0.5, depth * 0.5),
		Color = wallColor,
		Material = Enum.Material.Concrete,
	}, gym)
	-- Left wall (-X)
	makePart({
		Name = "LeftWall",
		Size = Vector3.new(2, height, depth),
		CFrame = gymCF * CFrame.new(-width * 0.5, height * 0.5, 0),
		Color = wallColor,
		Material = Enum.Material.Concrete,
	}, gym)
	-- Right wall (+X)
	makePart({
		Name = "RightWall",
		Size = Vector3.new(2, height, depth),
		CFrame = gymCF * CFrame.new(width * 0.5, height * 0.5, 0),
		Color = wallColor,
		Material = Enum.Material.Concrete,
	}, gym)
	-- Front wall split for 20-stud open entrance (-Z faces Basecamp)
	makePart({
		Name = "FrontWallLeft",
		Size = Vector3.new(28, height, 2),
		CFrame = gymCF * CFrame.new(-24, height * 0.5, -depth * 0.5),
		Color = wallColor,
		Material = Enum.Material.Concrete,
	}, gym)
	makePart({
		Name = "FrontWallRight",
		Size = Vector3.new(28, height, 2),
		CFrame = gymCF * CFrame.new(24, height * 0.5, -depth * 0.5),
		Color = wallColor,
		Material = Enum.Material.Concrete,
	}, gym)
	-- Header above entrance
	local header = makePart({
		Name = "GymHeader",
		Size = Vector3.new(24, 9, 2.4),
		CFrame = gymCF * CFrame.new(0, height - 4.5, -depth * 0.5),
		Color = trimColor,
		Material = Enum.Material.SmoothPlastic,
	}, gym)
	local headerGui = Instance.new("SurfaceGui")
	headerGui.Face = Enum.NormalId.Front
	headerGui.Parent = header
	makeLabel(headerGui, "CRUX CLIMBING GYM", UDim2.new(0.95, 0, 0.52, 0), UDim2.new(0.025, 0, 0.14, 0), Color3.fromRGB(255, 255, 255), true)
	makeLabel(headerGui, "FIRST 3 SESSIONS FREE", UDim2.new(0.95, 0, 0.28, 0), UDim2.new(0.025, 0, 0.66, 0), Color3.fromRGB(130, 240, 178), true)

	-- Skylight roof strips
	makePart({
		Name = "RoofLeft",
		Size = Vector3.new(width * 0.34, 1.5, depth + 2),
		CFrame = gymCF * CFrame.new(-width * 0.33, height + 0.5, 0),
		Color = trimColor,
		Material = Enum.Material.Metal,
	}, gym)
	makePart({
		Name = "RoofRight",
		Size = Vector3.new(width * 0.34, 1.5, depth + 2),
		CFrame = gymCF * CFrame.new(width * 0.33, height + 0.5, 0),
		Color = trimColor,
		Material = Enum.Material.Metal,
	}, gym)
	makePart({
		Name = "RoofSkylight",
		Size = Vector3.new(width * 0.34, 0.6, depth),
		CFrame = gymCF * CFrame.new(0, height + 0.5, 0),
		Color = Color3.fromRGB(185, 224, 255),
		Material = Enum.Material.Glass,
		Transparency = 0.62,
		CanCollide = false,
	}, gym)

	-- Invisible interior zone used by GymService to count down tickets ONLY inside the gym
	local zoneSize = Vector3.new(width - 4, height + 2, depth - 4)
	local zoneCF = gymCF * CFrame.new(0, height * 0.5, 0)
	local zonePart = makePart({
		Name = "GymInteriorZone",
		Size = zoneSize,
		CFrame = zoneCF,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	}, gym)

	-- Ticket Desk right beside the entrance
	local deskPart = makePart({
		Name = "TicketDesk",
		Size = Vector3.new(10, 4.2, 4.2),
		CFrame = gymCF * CFrame.new(16, 2.5, -20),
		Color = Color3.fromRGB(44, 62, 88),
		Material = Enum.Material.WoodPlanks,
	}, gym)
	makePart({
		Name = "TicketDeskTop",
		Size = Vector3.new(10.6, 0.5, 4.8),
		CFrame = gymCF * CFrame.new(16, 4.8, -20),
		Color = Color3.fromRGB(238, 194, 86),
		Material = Enum.Material.SmoothPlastic,
	}, gym)
	makeBillboard(deskPart, "TICKET DESK", "Welcome Pass / Passes", Color3.fromRGB(255, 206, 86), 4.8)
	local ticketPrompt = makePrompt(deskPart, "Open Ticket Desk", "Gym Passes", 14)

	-- 5 Gym Training Stations along perimeter interior walls
	local stationSpecs: { { stat: Stats.StatId, pos: Vector3, size: Vector3, rotY: number } } = {
		{ stat = "Reach", pos = Vector3.new(-28, 8, -8), size = Vector3.new(3, 15, 14), rotY = math.pi * 0.5 },
		{ stat = "Jump", pos = Vector3.new(-28, 5, 14), size = Vector3.new(10, 1.8, 12), rotY = math.pi * 0.5 },
		{ stat = "Grip", pos = Vector3.new(-10, 8, 25), size = Vector3.new(12, 13, 3), rotY = 0 },
		{ stat = "Technique", pos = Vector3.new(14, 8, 25), size = Vector3.new(14, 15, 3), rotY = 0 },
		{ stat = "Endurance", pos = Vector3.new(29, 7, 4), size = Vector3.new(3, 12, 22), rotY = -math.pi * 0.5 },
	}

	local stations: { [Stats.StatId]: StationEntry } = {}
	for _, spec in ipairs(stationSpecs) do
		local def = Stats.DEFINITIONS[spec.stat]
		local sModel = Instance.new("Model")
		sModel.Name = "GymStation_" .. spec.stat
		sModel.Parent = gym

		local accent = rgb(def.color)
		local matCF = gymCF * CFrame.new(spec.pos.X, 1.1, spec.pos.Z)
		local basePad = makePart({
			Name = "StationPad",
			Size = Vector3.new(spec.size.X + 2.5, 0.6, spec.size.Z + 2.5),
			CFrame = matCF,
			Color = Color3.fromRGB(36, 44, 58),
			Material = Enum.Material.Fabric,
		}, sModel)
		basePad:SetAttribute("StationType", "Gym")
		basePad:SetAttribute("StatId", spec.stat)

		local app = makePart({
			Name = "Apparatus",
			Size = spec.size,
			CFrame = gymCF * CFrame.new(spec.pos.X, spec.pos.Y, spec.pos.Z),
			Color = accent,
			Material = Enum.Material.SmoothPlastic,
		}, sModel)

		-- Decorative rungs/holds on each apparatus
		for r = 1, 5 do
			local off = (r - 3) * 2.0
			if spec.stat == "Reach" or spec.stat == "Grip" then
				makePart({
					Name = "Rung_" .. tostring(r),
					Size = Vector3.new(if spec.stat == "Grip" then 8 else 1.2, 0.6, if spec.stat == "Grip" then 1.2 else 8),
					CFrame = gymCF * CFrame.new(spec.pos.X + (if spec.stat == "Reach" then 1.8 else 0), 3.5 + r * 2.2, spec.pos.Z + (if spec.stat == "Grip" then -1.8 else 0)),
					Color = Color3.fromRGB(248, 240, 224),
					Material = Enum.Material.Wood,
				}, sModel)
			elseif spec.stat == "Endurance" then
				makePart({
					Name = "TraverseHold_" .. tostring(r),
					Size = Vector3.new(1.2, 1.2, 1.4),
					CFrame = gymCF * CFrame.new(spec.pos.X - 1.9, 6 + (r % 2) * 2.2, spec.pos.Z + off * 1.6),
					Color = Color3.fromRGB(255, 224, 92),
					Material = Enum.Material.SmoothPlastic,
				}, sModel)
			elseif spec.stat == "Technique" then
				makePart({
					Name = "SlabHold_" .. tostring(r),
					Size = Vector3.new(1.3, 0.9, 1.2),
					CFrame = gymCF * CFrame.new(spec.pos.X + off, 4.5 + r * 2.0, spec.pos.Z - 1.8),
					Color = Color3.fromRGB(255, 255, 255),
					Material = Enum.Material.SmoothPlastic,
				}, sModel)
			elseif spec.stat == "Jump" then
				makePart({
					Name = "DynoPad_" .. tostring(r),
					Size = Vector3.new(3.2, 1.2 + r * 0.6, 3.2),
					CFrame = gymCF * CFrame.new(spec.pos.X + (r - 3) * 1.5, 2.0 + r * 0.4, spec.pos.Z + (r % 2) * 2.5 - 1.25),
					Color = Color3.fromRGB(255, 232, 160),
					Material = Enum.Material.Fabric,
				}, sModel)
			end
		end

		makeBillboard(app, def.stationName, "+" .. def.displayName .. " (45s)", accent, spec.size.Y * 0.5 + 3.2)
		local prompt = makePrompt(basePad, "Train " .. def.displayName, def.stationName, 14)

		stations[spec.stat] = {
			statId = spec.stat,
			name = def.stationName,
			position = basePad.CFrame.Position,
			prompt = prompt,
			model = sModel,
		}
	end

	return zoneCF, zoneSize, zonePart, stations, ticketPrompt
end

local function buildYard(root: Folder): (Vector3, number, { [Stats.StatId]: StationEntry }, ProximityPrompt)
	local yard = Instance.new("Model")
	yard.Name = "TrainingYard"
	yard.Parent = root

	local center = Vector3.new(95, 0, -15)
	local radius = 50

	-- Courtyard floor mat
	makePart({
		Name = "YardGround",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.45, radius * 1.75, radius * 1.75),
		CFrame = CFrame.new(center.X, 0.22, center.Z) * CFrame.Angles(0, 0, math.pi / 2),
		Color = Color3.fromRGB(116, 152, 92),
		Material = Enum.Material.Grass,
	}, yard)

	-- Decorative wooden perimeter fence segments leaving wide West entrance
	for i = 0, 15 do
		local angle = (i / 16) * math.pi * 2
		-- Skip West entrance arc facing Basecamp Plaza
		if math.cos(angle) > -0.78 then
			local px = center.X + math.cos(angle) * 41
			local pz = center.Z + math.sin(angle) * 41
			makePart({
				Name = "FencePost_" .. tostring(i),
				Size = Vector3.new(1.4, 4.5, 1.4),
				Position = Vector3.new(px, 2.25, pz),
				Color = Color3.fromRGB(118, 86, 56),
				Material = Enum.Material.Wood,
			}, yard)
		end
	end

	-- Overhead sign facing Basecamp
	local signPost = makePart({
		Name = "YardBanner",
		Size = Vector3.new(24, 4.2, 1.4),
		CFrame = CFrame.lookAt(center + Vector3.new(-35, 11, 0), Vector3.new(0, 11, 0)),
		Color = Color3.fromRGB(48, 86, 52),
		Material = Enum.Material.WoodPlanks,
	}, yard)
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.Parent = signPost
	makeLabel(sg, "FREE AFK YARD  (5 XP/m + 2 c/m)", UDim2.new(0.95, 0, 0.56, 0), UDim2.new(0.025, 0, 0.1, 0), Color3.fromRGB(255, 255, 255), true)
	makeLabel(sg, "90 min/day  •  Rest Set every 4 min", UDim2.new(0.95, 0, 0.30, 0), UDim2.new(0.025, 0, 0.65, 0), Color3.fromRGB(212, 245, 192), false)

	-- Central Rest Set Check-In Kiosk
	local kiosk = makePart({
		Name = "RestSetKiosk",
		Size = Vector3.new(6, 5.5, 6),
		Position = center + Vector3.new(0, 2.75, 0),
		Color = Color3.fromRGB(68, 178, 112),
		Material = Enum.Material.SmoothPlastic,
	}, yard)
	makeBillboard(kiosk, "REST SET KIOSK", "Tap every 4 min", Color3.fromRGB(112, 246, 152), 5.2)
	local checkInPrompt = makePrompt(kiosk, "Rest Set Check-In", "Outdoor Yard", 18)

	-- 5 outdoor stat pads in a ring around the kiosk
	local stations: { [Stats.StatId]: StationEntry } = {}
	for i, statId in ipairs(Stats.STAT_ORDER) do
		local def = Stats.DEFINITIONS[statId]
		local angle = ((i - 1) / #Stats.STAT_ORDER) * math.pi * 2 - math.pi * 0.5
		local padPos = center + Vector3.new(math.cos(angle) * 20, 0.7, math.sin(angle) * 20)

		local sModel = Instance.new("Model")
		sModel.Name = "YardStation_" .. statId
		sModel.Parent = yard

		local pad = makePart({
			Name = "YardPad",
			Size = Vector3.new(9, 0.7, 9),
			Position = padPos,
			Color = rgb(def.color),
			Material = Enum.Material.WoodPlanks,
		}, sModel)
		pad:SetAttribute("StationType", "Yard")
		pad:SetAttribute("StatId", statId)

		makeBillboard(pad, "Yard: " .. def.displayName, "5 XP/m • 2 c/m", rgb(def.color), 4.0)
		local prompt = makePrompt(pad, "Train " .. def.displayName, "AFK Yard (Free)", 12)

		stations[statId] = {
			statId = statId,
			name = "Yard " .. def.displayName,
			position = pad.CFrame.Position,
			prompt = prompt,
			model = sModel,
		}
	end

	return center, radius, stations, checkInPrompt
end

local function buildGearShop(root: Folder): (Vector3, ProximityPrompt)
	local shop = Instance.new("Model")
	shop.Name = "GearShop"
	shop.Parent = root

	local pos = Vector3.new(85, 0, 68)
	local cf = CFrame.lookAt(pos, Vector3.new(0, 0, 20))

	-- Floor & roof pavilion
	makePart({
		Name = "ShopFloor",
		Size = Vector3.new(38, 0.8, 24),
		CFrame = cf * CFrame.new(0, 0.4, 0),
		Color = Color3.fromRGB(134, 102, 72),
		Material = Enum.Material.WoodPlanks,
	}, shop)
	makePart({
		Name = "ShopBackWall",
		Size = Vector3.new(38, 15, 2),
		CFrame = cf * CFrame.new(0, 8, 11),
		Color = Color3.fromRGB(82, 64, 48),
		Material = Enum.Material.Wood,
	}, shop)
	makePart({
		Name = "ShopRoof",
		Size = Vector3.new(42, 2, 28),
		CFrame = cf * CFrame.new(0, 16, 0),
		Color = Color3.fromRGB(48, 76, 98),
		Material = Enum.Material.Slate,
	}, shop)
	local fascia = makePart({
		Name = "ShopSign",
		Size = Vector3.new(26, 3.6, 1.4),
		CFrame = cf * CFrame.new(0, 14.2, -13),
		Color = Color3.fromRGB(30, 40, 52),
		Material = Enum.Material.SmoothPlastic,
	}, shop)
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.Parent = fascia
	makeLabel(sg, "GEAR SHOP  •  5 SLOTS / 4 TIERS", UDim2.new(0.95, 0, 0.72, 0), UDim2.new(0.025, 0, 0.14, 0), Color3.fromRGB(255, 208, 86), true)

	-- Pillars
	for _, px in ipairs({ -17, 17 }) do
		makePart({
			Name = "ShopPillar",
			Size = Vector3.new(2, 15, 2),
			CFrame = cf * CFrame.new(px, 8, -10),
			Color = Color3.fromRGB(98, 74, 52),
			Material = Enum.Material.Wood,
		}, shop)
	end

	-- 5 display pedestals showing generic gear slots
	for i, slot in ipairs(Gear.SLOTS) do
		local xOff = (i - 3) * 6.5
		local def = Stats.DEFINITIONS[slot.stat]
		local ped = makePart({
			Name = "Pedestal_" .. slot.id,
			Size = Vector3.new(3.2, 3.6, 3.2),
			CFrame = cf * CFrame.new(xOff, 2.6, 4),
			Color = Color3.fromRGB(54, 60, 72),
			Material = Enum.Material.Slate,
		}, shop)
		makePart({
			Name = "DisplayItem_" .. slot.id,
			Size = Vector3.new(2.0, 2.0, 2.0),
			CFrame = cf * CFrame.new(xOff, 5.6, 4),
			Color = rgb(def.color),
			Material = Enum.Material.Neon,
		}, shop)
		makeBillboard(ped, slot.name, "+" .. slot.stat, rgb(def.color), 5.6)
	end

	-- Shop counter
	local counter = makePart({
		Name = "ShopCounter",
		Size = Vector3.new(18, 3.8, 3.5),
		CFrame = cf * CFrame.new(0, 2.7, -6),
		Color = Color3.fromRGB(168, 128, 78),
		Material = Enum.Material.WoodPlanks,
	}, shop)
	local shopPrompt = makePrompt(counter, "Open Gear Shop", "Buy Climbing Gear", 14)

	return counter.CFrame.Position, shopPrompt
end

local function buildMountain(root: Folder, config: Mountains.MountainConfig): MountainWorld
	local model = Instance.new("Model")
	model.Name = "Mountain_" .. config.id
	model.Parent = root

	local basePos = Vector3.new(config.basePosition.x, config.basePosition.y, config.basePosition.z)
	-- Face directly toward Basecamp Plaza center (0, 0, 0)
	local wallBaseCF = CFrame.lookAt(basePos, Vector3.new(0, basePos.Y, 0))
	local wallFaceZ = -WALL_DEPTH * 0.5
	local h = config.height
	local w = config.wallWidth

	-- Main climbing face
	makePart({
		Name = "MainWall",
		Size = Vector3.new(w, h, WALL_DEPTH),
		CFrame = wallBaseCF * CFrame.new(0, h * 0.5, 0),
		Color = rgb(config.rockColor),
		Material = Enum.Material.Rock,
	}, model)

	-- Flanking sculpted mountain buttresses for alpine silhouette
	for _, side in ipairs({ -1, 1 }) do
		local bw = w * 0.72
		local bh = h * (if side == -1 then 0.88 else 0.78)
		makePart({
			Name = if side == -1 then "LeftButtress" else "RightButtress",
			Size = Vector3.new(bw, bh, WALL_DEPTH * 1.35),
			CFrame = wallBaseCF * CFrame.new(side * (w * 0.5 + bw * 0.42), bh * 0.5, WALL_DEPTH * 0.16),
			Color = rgb(config.rockColor):Lerp(Color3.fromRGB(64, 70, 80), 0.2),
			Material = Enum.Material.Rock,
		}, model)

		local shoulderH = h * 0.52
		makePart({
			Name = if side == -1 then "LeftShoulder" else "RightShoulder",
			Size = Vector3.new(bw * 0.9, shoulderH, WALL_DEPTH * 1.6),
			CFrame = wallBaseCF * CFrame.new(side * (w + bw * 0.35), shoulderH * 0.5, WALL_DEPTH * 0.28),
			Color = rgb(config.accentColor),
			Material = Enum.Material.Slate,
		}, model)
	end

	-- Back slope mass behind summit
	makePart({
		Name = "BackMass",
		Size = Vector3.new(w * 1.5, h * 0.72, 34),
		CFrame = wallBaseCF * CFrame.new(0, h * 0.36, WALL_DEPTH * 0.5 + 22),
		Color = rgb(config.rockColor):Lerp(Color3.fromRGB(58, 64, 72), 0.28),
		Material = Enum.Material.Rock,
	}, model)

	-- Padded base landing mat
	local baseMat = makePart({
		Name = "BaseCrashPad",
		Size = Vector3.new(w * 0.9, 0.8, 18),
		CFrame = wallBaseCF * CFrame.new(0, 0.4, wallFaceZ - 10),
		Color = Color3.fromRGB(48, 56, 70),
		Material = Enum.Material.Fabric,
	}, model)

	-- Start gate bar & Start Climb prompt
	local startPillar = makePart({
		Name = "StartAnchor",
		Size = Vector3.new(4.5, 4.5, 2.2),
		CFrame = wallBaseCF * CFrame.new(0, 2.25, wallFaceZ - 4.5),
		Color = rgb(config.holdColor),
		Material = Enum.Material.Neon,
		Transparency = 0.25,
	}, model)
	startPillar:SetAttribute("MountainId", config.id)
	makeBillboard(startPillar, config.name, string.format("Gate CR %d  •  %d Moves", config.gateCR, config.moves), rgb(config.holdColor), 5.2)
	local startPrompt = makePrompt(startPillar, "Start Climb", config.name, 16)

	-- Route Card sign at base (live player stats injected by client UIController)
	local cardStand = makePart({
		Name = "RouteCard_" .. config.id,
		Size = Vector3.new(10.5, 7.6, 1.0),
		CFrame = wallBaseCF * CFrame.new(-12, 4.8, wallFaceZ - 12),
		Color = Color3.fromRGB(20, 26, 36),
		Material = Enum.Material.SmoothPlastic,
	}, model)
	makePart({
		Name = "RouteCardPost",
		Size = Vector3.new(1.2, 4.2, 1.2),
		CFrame = wallBaseCF * CFrame.new(-12, 2.1, wallFaceZ - 12),
		Color = Color3.fromRGB(92, 68, 46),
		Material = Enum.Material.Wood,
	}, model)

	local rcGui = Instance.new("SurfaceGui")
	rcGui.Name = "RouteCardGui"
	rcGui.Face = Enum.NormalId.Front
	rcGui.CanvasSize = Vector2.new(420, 320)
	rcGui.Parent = cardStand

	makeLabel(rcGui, config.name, UDim2.new(0.92, 0, 0.16, 0), UDim2.new(0.04, 0, 0.04, 0), rgb(config.holdColor), true)
	makeLabel(
		rcGui,
		string.format("Height %d  •  %d Moves  •  %s", config.height, config.moves, if config.restLedgeEvery > 0 then "Ledge /" .. tostring(config.restLedgeEvery) else "No Ledges"),
		UDim2.new(0.92, 0, 0.11, 0),
		UDim2.new(0.04, 0, 0.21, 0),
		Color3.fromRGB(210, 224, 240),
		false
	)
	local crLbl = makeLabel(rcGui, string.format("Gate CR %d", config.gateCR), UDim2.new(0.92, 0, 0.14, 0), UDim2.new(0.04, 0, 0.34, 0), Color3.fromRGB(255, 222, 128), true)
	crLbl.Name = "PlayerCRStatus"

	local rLbl = makeLabel(rcGui, string.format("Reach Crux: %.1f", config.cruxReach), UDim2.new(0.92, 0, 0.15, 0), UDim2.new(0.04, 0, 0.50, 0), Color3.fromRGB(255, 255, 255), true)
	rLbl.Name = "PlayerReachValue"

	local jLbl = makeLabel(rcGui, string.format("Dyno Crux: %.1f", config.cruxJump), UDim2.new(0.92, 0, 0.15, 0), UDim2.new(0.04, 0, 0.66, 0), Color3.fromRGB(255, 255, 255), true)
	jLbl.Name = "PlayerJumpValue"

	makeLabel(
		rcGui,
		string.format("1st: %d  |  Repeat: %d coins", config.firstClearCoins, config.repeatCoins),
		UDim2.new(0.92, 0, 0.12, 0),
		UDim2.new(0.04, 0, 0.83, 0),
		Color3.fromRGB(152, 236, 174),
		false
	)
	local routeCardPrompt = makePrompt(cardStand, "Inspect Route Card", config.name, 14)

	-- Holds folder built deterministically from Mountains.generateRoutePlan
	local holdsFolder = Instance.new("Folder")
	holdsFolder.Name = "Holds"
	holdsFolder.Parent = model

	local plan = Mountains.generateRoutePlan(config)
	local holdsById: { [string]: HoldEntry } = {}
	local orderedMainHolds: { HoldEntry } = {}

	for _, planned in ipairs(plan) do
		local holdColor = rgb(config.holdColor)
		local holdSize = Vector3.new(2.4, 1.35, 1.45)
		local material = Enum.Material.SmoothPlastic

		if planned.kind == "Start" then
			holdColor = Color3.fromRGB(112, 238, 134)
			holdSize = Vector3.new(3.4, 1.6, 1.6)
		elseif planned.kind == "CruxReach" then
			holdColor = Color3.fromRGB(64, 198, 255)
			holdSize = Vector3.new(2.7, 1.5, 1.6)
			material = Enum.Material.Neon
		elseif planned.kind == "Dyno" then
			holdColor = Color3.fromRGB(255, 152, 48)
			holdSize = Vector3.new(3.0, 1.65, 1.75)
			material = Enum.Material.Neon
		elseif planned.kind == "RestLedge" then
			holdColor = Color3.fromRGB(92, 224, 168)
			holdSize = Vector3.new(4.8, 1.6, 2.0)
		elseif planned.kind == "SummitLip" then
			holdColor = Color3.fromRGB(255, 224, 72)
			holdSize = Vector3.new(4.4, 1.6, 1.9)
			material = Enum.Material.Neon
		elseif planned.kind == "Alternate" then
			holdColor = Color3.fromRGB(218, 214, 198)
			holdSize = Vector3.new(2.1, 1.25, 1.35)
		end

		local holdCF = wallBaseCF * CFrame.new(planned.localX, planned.localY, wallFaceZ - HOLD_PROTRUDE)
		local part = makePart({
			Name = planned.holdId,
			Size = holdSize,
			CFrame = holdCF,
			Color = holdColor,
			Material = material,
			CanCollide = false,
		}, holdsFolder)

		part:SetAttribute("MountainId", config.id)
		part:SetAttribute("HoldId", planned.holdId)
		part:SetAttribute("HoldOrder", planned.index)
		part:SetAttribute("HoldKind", planned.kind)
		part:SetAttribute("IsDyno", planned.isDyno)
		part:SetAttribute("IsRestLedge", planned.isRestLedge)
		part:SetAttribute("IsAlternate", planned.isAlternate)
		part:SetAttribute("LocalX", planned.localX)
		part:SetAttribute("LocalY", planned.localY)
		part:SetAttribute("BaseColor", holdColor)

		local clickDetector = Instance.new("ClickDetector")
		clickDetector.Name = "GrabClick"
		clickDetector.MaxActivationDistance = 42
		clickDetector.Parent = part

		-- Physical rest ledge shelf players can visibly rest on
		local restStandCF: CFrame? = nil
		if planned.isRestLedge then
			makePart({
				Name = "RestLedgePlatform_" .. tostring(planned.index),
				Size = Vector3.new(7.5, 1.3, 5.2),
				CFrame = wallBaseCF * CFrame.new(planned.localX, planned.localY - 2.3, wallFaceZ - 2.5),
				Color = Color3.fromRGB(118, 178, 146),
				Material = Enum.Material.Slate,
			}, model)
			restStandCF = wallBaseCF * CFrame.new(planned.localX, planned.localY + 1.2, wallFaceZ - CLIMBER_STANDOFF) * CFrame.Angles(0, math.pi, 0)
		end

		local attachCF = wallBaseCF * CFrame.new(planned.localX, planned.localY - 0.5, wallFaceZ - CLIMBER_STANDOFF) * CFrame.Angles(0, math.pi, 0)

		local entry: HoldEntry = {
			holdId = planned.holdId,
			index = planned.index,
			part = part,
			localX = planned.localX,
			localY = planned.localY,
			kind = planned.kind,
			isDyno = planned.isDyno,
			isRestLedge = planned.isRestLedge,
			isAlternate = planned.isAlternate,
			attachCFrame = attachCF,
			restStandCFrame = restStandCF,
		}
		holdsById[entry.holdId] = entry
		if not entry.isAlternate then
			table.insert(orderedMainHolds, entry)
		end
	end

	table.sort(orderedMainHolds, function(a, b)
		return a.index < b.index
	end)

	-- Summit platform, glowing Summit Trigger, Flag, and Descend Pad
	makePart({
		Name = "SummitDeck",
		Size = Vector3.new(w, 1.4, 20),
		CFrame = wallBaseCF * CFrame.new(0, h - 0.7, 2),
		Color = Color3.fromRGB(214, 218, 224),
		Material = Enum.Material.Slate,
	}, model)

	local summitTrigger = makePart({
		Name = "SummitTrigger",
		Size = Vector3.new(w * 0.75, 5, 10),
		CFrame = wallBaseCF * CFrame.new(0, h + 2.5, 1),
		Color = Color3.fromRGB(255, 220, 72),
		Material = Enum.Material.Neon,
		Transparency = 0.78,
		CanCollide = false,
	}, model)
	summitTrigger:SetAttribute("MountainId", config.id)

	-- Flagpole
	makePart({
		Name = "SummitPole",
		Size = Vector3.new(0.6, 12, 0.6),
		CFrame = wallBaseCF * CFrame.new(0, h + 6, 4),
		Color = Color3.fromRGB(230, 234, 240),
		Material = Enum.Material.Metal,
	}, model)
	local flag = makePart({
		Name = "SummitFlag",
		Size = Vector3.new(6.5, 3.4, 0.3),
		CFrame = wallBaseCF * CFrame.new(3.5, h + 10.2, 4),
		Color = rgb(config.holdColor),
		Material = Enum.Material.Fabric,
		CanCollide = false,
	}, model)
	makeBillboard(flag, config.name .. " SUMMIT", string.format("+%d / +%d Coins", config.firstClearCoins, config.repeatCoins), Color3.fromRGB(255, 226, 98), 4.0)

	-- Fast descend pad
	local descendPad = makePart({
		Name = "DescendPad",
		Size = Vector3.new(6, 0.8, 6),
		CFrame = wallBaseCF * CFrame.new(-7, h + 0.4, 4),
		Color = Color3.fromRGB(78, 172, 255),
		Material = Enum.Material.Neon,
	}, model)
	makeBillboard(descendPad, "DESCEND", "Return to Basecamp", Color3.fromRGB(130, 208, 255), 3.6)
	local descendPrompt = makePrompt(descendPad, "Return to Basecamp", config.name .. " Summit", 14)

	local summitStandCF = wallBaseCF * CFrame.new(0, h + 3.2, 0) * CFrame.Angles(0, math.pi, 0)
	local baseDropCF = wallBaseCF * CFrame.new(0, 3.8, wallFaceZ - 11) * CFrame.Angles(0, math.pi, 0)

	return {
		config = config,
		model = model,
		wallBaseCFrame = wallBaseCF,
		wallFaceZ = wallFaceZ,
		holdsFolder = holdsFolder,
		holdsById = holdsById,
		orderedMainHolds = orderedMainHolds,
		summitTrigger = summitTrigger,
		summitStandCFrame = summitStandCF,
		baseDropCFrame = baseDropCF,
		baseCenter = baseMat.CFrame.Position,
		routeCardPrompt = routeCardPrompt,
		startPrompt = startPrompt,
		descendPrompt = descendPrompt,
	}
end

function WallGenerator.buildWorld(): WorldRegistry
	local existing = Workspace:FindFirstChild("CruxWorld")
	if existing then
		existing:Destroy()
	end

	local root = Instance.new("Folder")
	root.Name = "CruxWorld"
	root.Parent = Workspace

	local _, spawnCF = buildBasecampPlaza(root)
	local summitBoard = buildSummitBoard(root)
	local gymCF, gymSize, gymZone, gymStations, ticketPrompt = buildGym(root)
	local yardCenter, yardRadius, yardStations, yardCheckInPrompt = buildYard(root)
	local gearShopPos, gearShopPrompt = buildGearShop(root)

	local trailsFolder = Instance.new("Folder")
	trailsFolder.Name = "Trails"
	trailsFolder.Parent = root
	local trailColor = Color3.fromRGB(158, 138, 108)
	makeTrail(Vector3.new(0, 0, 10), Vector3.new(-62, 0, 10), 10, trailColor, trailsFolder)
	makeTrail(Vector3.new(0, 0, 10), Vector3.new(58, 0, -15), 10, trailColor, trailsFolder)
	makeTrail(Vector3.new(0, 0, 10), Vector3.new(72, 0, 56), 9, trailColor, trailsFolder)

	local mountains: { [string]: MountainWorld } = {}
	local mountainOrder: { MountainWorld } = {}
	for _, cfg in ipairs(Mountains.LIST) do
		local mWorld = buildMountain(root, cfg)
		mountains[cfg.id] = mWorld
		table.insert(mountainOrder, mWorld)
		makeTrail(Vector3.new(0, 0, -28), mWorld.baseCenter, 11, trailColor, trailsFolder)
	end

	return {
		root = root,
		mountains = mountains,
		mountainOrder = mountainOrder,
		gymInteriorCFrame = gymCF,
		gymInteriorSize = gymSize,
		gymInteriorZone = gymZone,
		gymStations = gymStations,
		ticketDeskPrompt = ticketPrompt,
		yardCenter = yardCenter,
		yardRadius = yardRadius,
		yardStations = yardStations,
		yardCheckInPrompt = yardCheckInPrompt,
		gearShopPosition = gearShopPos,
		gearShopPrompt = gearShopPrompt,
		summitBoardModel = summitBoard,
		basecampSpawnCFrame = spawnCF,
	}
end

return WallGenerator
