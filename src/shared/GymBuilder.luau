--!strict
-- Modern Industrial Bouldering Gym Builder (matches reference photos):
--  * Polished light-grey concrete walkways + thick beveled modular grey crash pads with dark seams
--  * Matte-black ceiling with exposed dark steel trusses, padded black columns, and linear LED strips
--  * Faceted charcoal / mid-grey / off-white walls, red geometric stripes, 3D volumes, colorful holds & chalk smudges
--  * Freestanding central bouldering island, black cubby benches, chalk buckets, modern reception desk
--  * Dark metal & glass storefront exterior with illuminated CRUX CLIMBING GYM sign
--  * 5 physical interactive training bays (CameraAnchor, MountAnchor, DismountAnchor, InteractiveNodes)
--
-- Uses pure CFrame assignment and FontFace = Font.fromEnum(...) for 100% parity between Studio and Lune.

local Config = script.Parent:WaitForChild("Config")
local Stats = require(Config:WaitForChild("Stats"))

export type BuiltStation = {
	statId: Stats.StatId,
	name: string,
	position: Vector3,
	prompt: ProximityPrompt,
	model: Model,
	mountCFrame: CFrame,
	dismountCFrame: CFrame,
}

export type GymBuildResult = {
	gymModel: Model,
	gymInteriorCFrame: CFrame,
	gymInteriorSize: Vector3,
	gymInteriorZone: BasePart,
	gymStations: { [Stats.StatId]: BuiltStation },
	ticketDeskPrompt: ProximityPrompt,
	entranceWorldPos: Vector3,
}

local GymBuilder = {}

-- Palette calibrated to match reference photography
local COL_CONCRETE_FLOOR = Color3.fromRGB(184, 182, 176)
local COL_CONCRETE_JOINT = Color3.fromRGB(142, 140, 134)
local COL_MAT_TOP = Color3.fromRGB(166, 169, 174)
local COL_MAT_SEAM = Color3.fromRGB(118, 122, 128)
local COL_MAT_BEVEL = Color3.fromRGB(96, 100, 106)
local COL_CEILING_BLACK = Color3.fromRGB(16, 18, 22)
local COL_TRUSS_STEEL = Color3.fromRGB(30, 33, 38)
local COL_COLUMN_PAD = Color3.fromRGB(34, 36, 42)
local COL_EXTERIOR_METAL = Color3.fromRGB(28, 31, 38)
local COL_EXTERIOR_TRIM = Color3.fromRGB(18, 20, 24)
local COL_WALL_CHARCOAL = Color3.fromRGB(58, 61, 68)
local COL_WALL_KICK = Color3.fromRGB(38, 40, 46)
local COL_WALL_MID = Color3.fromRGB(112, 116, 124)
local COL_WALL_WHITE = Color3.fromRGB(224, 224, 220)
local COL_ACCENT_RED = Color3.fromRGB(218, 38, 42)
local COL_WOOD_WALNUT = Color3.fromRGB(88, 60, 40)
local COL_WOOD_BIRCH = Color3.fromRGB(204, 168, 122)
local COL_BENCH_BLACK = Color3.fromRGB(22, 24, 28)
local COL_LED_WHITE = Color3.fromRGB(246, 250, 255)
local COL_LED_WARM = Color3.fromRGB(255, 224, 174)

local HOLD_PALETTE = {
	Color3.fromRGB(218, 44, 48),   -- red
	Color3.fromRGB(48, 134, 228),  -- blue
	Color3.fromRGB(242, 196, 44),  -- yellow
	Color3.fromRGB(64, 188, 86),   -- green
	Color3.fromRGB(142, 84, 204),  -- purple
	Color3.fromRGB(24, 26, 30),    -- black comp hold
}

local FLOOR_Y = 0.9
local MAT_TOP_Y = 2.35
local MAT_HEIGHT = MAT_TOP_Y - FLOOR_Y -- 1.45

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

local function makeWedge(props: { [string]: any }, parent: Instance): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Anchored = true
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		(wedge :: any)[k] = v
	end
	wedge.Parent = parent
	return wedge
end

local function makeLabel(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3, bold: boolean?, alignX: Enum.TextXAlignment?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Position = pos
	lbl.Text = text
	lbl.TextColor3 = color
	lbl.TextScaled = true
	lbl.TextXAlignment = alignX or Enum.TextXAlignment.Center
	lbl.FontFace = Font.fromEnum(if bold then Enum.Font.GothamBold else Enum.Font.GothamMedium)
	lbl.Parent = parent
	return lbl
end

local function makePrompt(parent: Instance, actionText: string, objectText: string, maxDist: number?): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = maxDist or 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	return prompt
end

local function makeStationSign(parent: Instance, cf: CFrame, width: number, title: string, subtitle: string, accent: Color3, floatingText: string?)
	local signPart = makePart({
		Name = "StationSignBoard",
		Size = Vector3.new(width, 2.5, 0.35),
		CFrame = cf,
		Color = COL_EXTERIOR_TRIM,
		Material = Enum.Material.Metal,
	}, parent)

	makePart({
		Name = "SignAccentBar",
		Size = Vector3.new(width, 0.22, 0.42),
		CFrame = cf * CFrame.new(0, -1.18, -0.02),
		Color = accent,
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, parent)

	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.CanvasSize = Vector2.new(math.floor(width * 48), 120)
	sg.LightInfluence = 0.25
	sg.Parent = signPart
	makeLabel(sg, title, UDim2.new(0.94, 0, 0.56, 0), UDim2.new(0.03, 0, 0.06, 0), Color3.fromRGB(255, 255, 255), true)
	makeLabel(sg, subtitle, UDim2.new(0.94, 0, 0.30, 0), UDim2.new(0.03, 0, 0.63, 0), accent, false)

	if floatingText then
		local bb = Instance.new("BillboardGui")
		bb.Name = "FloatingStationSign"
		bb.Size = UDim2.new(0, 260, 0, 48)
		bb.StudsOffset = Vector3.new(0, 2.8, 0)
		bb.AlwaysOnTop = false
		bb.MaxDistance = 95
		bb.Adornee = signPart
		bb.Parent = signPart

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
		bg.BackgroundTransparency = 0.16
		bg.BorderSizePixel = 0
		bg.Parent = bb

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = bg

		local stroke = Instance.new("UIStroke")
		stroke.Color = accent
		stroke.Thickness = 2
		stroke.Parent = bg

		makeLabel(bg, floatingText, UDim2.new(0.94, 0, 0.80, 0), UDim2.new(0.03, 0, 0.10, 0), Color3.fromRGB(255, 255, 255), true)
	end
end

local function makeAnchor(name: string, cf: CFrame, parent: Instance): Part
	return makePart({
		Name = name,
		Size = Vector3.new(0.6, 0.6, 0.6),
		CFrame = cf,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	}, parent)
end

-- Modular raised grey bouldering crash pad with beveled dark-grey edges and darker seams
local function addCrashMat(
	parent: Instance,
	baseCF: CFrame,
	cx: number,
	cz: number,
	sx: number,
	sz: number,
	bevelEdges: { front: boolean?, back: boolean?, left: boolean?, right: boolean? },
	name: string
)
	local matCF = baseCF * CFrame.new(cx, FLOOR_Y + MAT_HEIGHT * 0.5, cz)
	makePart({
		Name = name,
		Size = Vector3.new(sx, MAT_HEIGHT, sz),
		CFrame = matCF,
		Color = COL_MAT_TOP,
		Material = Enum.Material.Fabric,
	}, parent)

	-- Modular stitched panel seams every ~8 studs
	local cols = math.max(1, math.floor(sx / 8))
	if cols > 1 then
		for i = 1, cols - 1 do
			local lx = -sx * 0.5 + (sx / cols) * i
			makePart({
				Name = name .. "_SeamX_" .. tostring(i),
				Size = Vector3.new(0.28, 0.05, sz - 0.1),
				CFrame = matCF * CFrame.new(lx, MAT_HEIGHT * 0.5 + 0.015, 0),
				Color = COL_MAT_SEAM,
				Material = Enum.Material.Fabric,
				CanCollide = false,
			}, parent)
		end
	end
	local rows = math.max(1, math.floor(sz / 8))
	if rows > 1 then
		for i = 1, rows - 1 do
			local lz = -sz * 0.5 + (sz / rows) * i
			makePart({
				Name = name .. "_SeamZ_" .. tostring(i),
				Size = Vector3.new(sx - 0.1, 0.05, 0.28),
				CFrame = matCF * CFrame.new(0, MAT_HEIGHT * 0.5 + 0.015, lz),
				Color = COL_MAT_SEAM,
				Material = Enum.Material.Fabric,
				CanCollide = false,
			}, parent)
		end
	end

	-- Beveled dark-grey safety skirts along exposed walkway edges
	local bevelD = 1.65
	if bevelEdges.front then -- -Z edge
		makeWedge({
			Name = name .. "_BevelFront",
			Size = Vector3.new(sx, MAT_HEIGHT, bevelD),
			CFrame = baseCF * CFrame.new(cx, FLOOR_Y + MAT_HEIGHT * 0.5, cz - sz * 0.5 - bevelD * 0.5),
			Color = COL_MAT_BEVEL,
			Material = Enum.Material.Fabric,
		}, parent)
	end
	if bevelEdges.back then -- +Z edge
		makeWedge({
			Name = name .. "_BevelBack",
			Size = Vector3.new(sx, MAT_HEIGHT, bevelD),
			CFrame = baseCF * CFrame.new(cx, FLOOR_Y + MAT_HEIGHT * 0.5, cz + sz * 0.5 + bevelD * 0.5) * CFrame.Angles(0, math.pi, 0),
			Color = COL_MAT_BEVEL,
			Material = Enum.Material.Fabric,
		}, parent)
	end
	if bevelEdges.left then -- -X edge
		makeWedge({
			Name = name .. "_BevelLeft",
			Size = Vector3.new(sz, MAT_HEIGHT, bevelD),
			CFrame = baseCF * CFrame.new(cx - sx * 0.5 - bevelD * 0.5, FLOOR_Y + MAT_HEIGHT * 0.5, cz) * CFrame.Angles(0, math.pi * 0.5, 0),
			Color = COL_MAT_BEVEL,
			Material = Enum.Material.Fabric,
		}, parent)
	end
	if bevelEdges.right then -- +X edge
		makeWedge({
			Name = name .. "_BevelRight",
			Size = Vector3.new(sz, MAT_HEIGHT, bevelD),
			CFrame = baseCF * CFrame.new(cx + sx * 0.5 + bevelD * 0.5, FLOOR_Y + MAT_HEIGHT * 0.5, cz) * CFrame.Angles(0, -math.pi * 0.5, 0),
			Color = COL_MAT_BEVEL,
			Material = Enum.Material.Fabric,
		}, parent)
	end
end

-- 3D triangular/pyramidal climbing volume mounted onto a wall panel CFrame
local function addTriangleVolume(parent: Instance, panelCF: CFrame, width: number, height: number, depth: number, color: Color3, rotDeg: number?)
	local vCF = panelCF * CFrame.Angles(0, 0, math.rad(rotDeg or 0))
	makeWedge({
		Name = "VolumeLeft",
		Size = Vector3.new(depth, height, width * 0.5),
		CFrame = vCF * CFrame.new(-width * 0.25, 0, -depth * 0.5) * CFrame.Angles(0, -math.pi * 0.5, 0),
		Color = color,
		Material = Enum.Material.SmoothPlastic,
	}, parent)
	makeWedge({
		Name = "VolumeRight",
		Size = Vector3.new(depth, height, width * 0.5),
		CFrame = vCF * CFrame.new(width * 0.25, 0, -depth * 0.5) * CFrame.Angles(0, math.pi * 0.5, 0),
		Color = color,
		Material = Enum.Material.SmoothPlastic,
	}, parent)
end

-- Decorative hold + subtle white chalk smudge on wall face (panel local -Z is outward face)
local function addDecorHold(parent: Instance, faceCF: CFrame, color: Color3, scale: number?, addChalk: boolean?)
	local s = scale or 1.0
	local hold = makePart({
		Name = "WallHold",
		Size = Vector3.new(1.05 * s, 0.72 * s, 0.58 * s),
		CFrame = faceCF * CFrame.new(0, 0, -0.26 * s) * CFrame.Angles(0, 0, ((color.R * 97 + color.G * 53) % 6) - 0.5),
		Color = color,
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
	}, parent)
	if addChalk then
		makePart({
			Name = "ChalkSmudge",
			Size = Vector3.new(1.35 * s, 1.05 * s, 0.04),
			CFrame = faceCF * CFrame.new(0, -0.15 * s, -0.025),
			Color = Color3.fromRGB(246, 246, 244),
			Material = Enum.Material.Fabric,
			Transparency = 0.68,
			CanCollide = false,
		}, parent)
	end
	return hold
end

local function addRedStripe(parent: Instance, faceCF: CFrame, length: number, thickness: number, angleDeg: number)
	makePart({
		Name = "RedGeometricStripe",
		Size = Vector3.new(thickness, length, 0.09),
		CFrame = faceCF * CFrame.new(0, 0, -0.05) * CFrame.Angles(0, 0, math.rad(angleDeg)),
		Color = COL_ACCENT_RED,
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
	}, parent)
end

-- Black steel roof truss spanning along X at height Y=26..29.6
local function addRoofTruss(parent: Instance, gymCF: CFrame, zPos: number, span: number)
	local truss = Instance.new("Model")
	truss.Name = "RoofTruss"
	truss.Parent = parent

	makePart({
		Name = "TopChord",
		Size = Vector3.new(span, 0.65, 0.8),
		CFrame = gymCF * CFrame.new(0, 29.6, zPos),
		Color = COL_TRUSS_STEEL,
		Material = Enum.Material.Metal,
	}, truss)
	makePart({
		Name = "BottomChord",
		Size = Vector3.new(span, 0.65, 0.8),
		CFrame = gymCF * CFrame.new(0, 26.5, zPos),
		Color = COL_TRUSS_STEEL,
		Material = Enum.Material.Metal,
	}, truss)

	local bays = 12
	local bayW = span / bays
	for i = 0, bays do
		local lx = -span * 0.5 + i * bayW
		makePart({
			Name = "Vertical_" .. tostring(i),
			Size = Vector3.new(0.4, 3.1, 0.55),
			CFrame = gymCF * CFrame.new(lx, 28.05, zPos),
			Color = COL_TRUSS_STEEL,
			Material = Enum.Material.Metal,
			CanCollide = false,
		}, truss)
		if i < bays then
			local midX = lx + bayW * 0.5
			local diagLen = math.sqrt(bayW * bayW + 3.1 * 3.1)
			local tilt = math.atan2(3.1, bayW) * (if i % 2 == 0 then 1 else -1)
			makePart({
				Name = "Web_" .. tostring(i),
				Size = Vector3.new(diagLen, 0.28, 0.4),
				CFrame = gymCF * CFrame.new(midX, 28.05, zPos) * CFrame.Angles(0, 0, tilt),
				Color = COL_TRUSS_STEEL,
				Material = Enum.Material.Metal,
				CanCollide = false,
			}, truss)
		end
	end
end

-- Linear white LED strip fixture suspended below the trusses
local function addLinearLED(parent: Instance, gymCF: CFrame, lx: number, lz: number, length: number, alongZ: boolean, lightBrightness: number?)
	local housingSize = if alongZ then Vector3.new(1.0, 0.42, length + 0.4) else Vector3.new(length + 0.4, 0.42, 1.0)
	local stripSize = if alongZ then Vector3.new(0.68, 0.22, length) else Vector3.new(length, 0.22, 0.68)
	local fxCF = gymCF * CFrame.new(lx, 25.6, lz)

	makePart({
		Name = "LEDHousing",
		Size = housingSize,
		CFrame = fxCF,
		Color = COL_CEILING_BLACK,
		Material = Enum.Material.Metal,
		CanCollide = false,
	}, parent)

	local strip = makePart({
		Name = "LEDStrip",
		Size = stripSize,
		CFrame = fxCF * CFrame.new(0, -0.22, 0),
		Color = COL_LED_WHITE,
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, parent)

	-- Hanger rods connecting up to ceiling trusses
	local off = length * 0.36
	for _, s in ipairs({ -1, 1 }) do
		local rodCF = if alongZ
			then gymCF * CFrame.new(lx, 27.6, lz + s * off)
			else gymCF * CFrame.new(lx + s * off, 27.6, lz)
		makePart({
			Name = "HangerRod",
			Size = Vector3.new(0.14, 4.0, 0.14),
			CFrame = rodCF,
			Color = COL_TRUSS_STEEL,
			Material = Enum.Material.Metal,
			CanCollide = false,
		}, parent)
	end

	local surfLight = Instance.new("SurfaceLight")
	surfLight.Face = Enum.NormalId.Bottom
	surfLight.Color = COL_LED_WHITE
	surfLight.Brightness = lightBrightness or 1.4
	surfLight.Range = 36
	surfLight.Angle = 128
	surfLight.Shadows = true
	surfLight.Parent = strip
end

-- Sleek black cubby bench along the concrete walkways
local function addCubbyBench(parent: Instance, cf: CFrame, length: number)
	local bench = Instance.new("Model")
	bench.Name = "CubbyBench"
	bench.Parent = parent

	local depth = 2.4
	local height = 1.85
	makePart({
		Name = "TopSeat",
		Size = Vector3.new(length, 0.25, depth),
		CFrame = cf * CFrame.new(0, height - 0.125, 0),
		Color = COL_BENCH_BLACK,
		Material = Enum.Material.SmoothPlastic,
	}, bench)
	makePart({
		Name = "BottomPlinth",
		Size = Vector3.new(length, 0.2, depth),
		CFrame = cf * CFrame.new(0, 0.1, 0),
		Color = COL_BENCH_BLACK,
		Material = Enum.Material.SmoothPlastic,
	}, bench)
	makePart({
		Name = "BackDivider",
		Size = Vector3.new(length, height - 0.3, 0.18),
		CFrame = cf * CFrame.new(0, height * 0.5, 0),
		Color = Color3.fromRGB(16, 18, 22),
		Material = Enum.Material.SmoothPlastic,
	}, bench)

	local cubbies = math.max(3, math.floor(length / 1.9))
	for i = 0, cubbies do
		local lx = -length * 0.5 + (length / cubbies) * i
		makePart({
			Name = "Divider_" .. tostring(i),
			Size = Vector3.new(0.18, height - 0.3, depth),
			CFrame = cf * CFrame.new(lx, height * 0.5, 0),
			Color = COL_BENCH_BLACK,
			Material = Enum.Material.SmoothPlastic,
		}, bench)
	end
end

-- Small chalk bucket stand near each climbing station
local function addChalkBucket(parent: Instance, cf: CFrame, accent: Color3)
	local bucket = Instance.new("Model")
	bucket.Name = "ChalkBucket"
	bucket.Parent = parent

	makePart({
		Name = "StandBase",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, 2.0, 2.0),
		CFrame = cf * CFrame.new(0, 0.15, 0) * CFrame.Angles(0, 0, math.pi * 0.5),
		Color = COL_EXTERIOR_TRIM,
		Material = Enum.Material.Metal,
	}, bucket)
	makePart({
		Name = "BucketBody",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2.2, 1.5, 1.5),
		CFrame = cf * CFrame.new(0, 1.35, 0) * CFrame.Angles(0, 0, math.pi * 0.5),
		Color = Color3.fromRGB(38, 42, 48),
		Material = Enum.Material.Fabric,
	}, bucket)
	makePart({
		Name = "RimBand",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.22, 1.56, 1.56),
		CFrame = cf * CFrame.new(0, 2.22, 0) * CFrame.Angles(0, 0, math.pi * 0.5),
		Color = accent,
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
	}, bucket)
	makePart({
		Name = "ChalkFill",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.18, 1.32, 1.32),
		CFrame = cf * CFrame.new(0, 2.38, 0) * CFrame.Angles(0, 0, math.pi * 0.5),
		Color = Color3.fromRGB(248, 248, 246),
		Material = Enum.Material.Sand,
		CanCollide = false,
	}, bucket)
end

-- Freestanding Central Bouldering Island (iconic angular prow from photo _DSC1558)
local function buildCentralIsland(gym: Model, gymCF: CFrame)
	local island = Instance.new("Model")
	island.Name = "CentralBoulderingIsland"
	island.Parent = gym

	-- Raised central crash mat island with radial seam strips
	addCrashMat(gym, gymCF, 0, 1, 28, 22, { front = true, back = true, left = true, right = true }, "IslandCrashMat")

	local islandCF = gymCF * CFrame.new(0, MAT_TOP_Y, 1)

	-- Core dark inner mass
	makePart({
		Name = "IslandCore",
		Size = Vector3.new(11.5, 11.8, 8.2),
		CFrame = islandCF * CFrame.new(0, 5.9, 0.5),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, island)

	-- Front overhanging charcoal face (angled outward toward entrance!)
	local frontFace = islandCF * CFrame.new(-1.8, 8.2, -5.2) * CFrame.Angles(math.rad(-19), math.rad(14), 0)
	makePart({
		Name = "ProwCharcoalPanel",
		Size = Vector3.new(11.0, 16.5, 1.6),
		CFrame = frontFace * CFrame.new(0, 0, 0.8),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, island)
	addRedStripe(island, frontFace, 16.4, 0.72, 8)
	addTriangleVolume(island, frontFace * CFrame.new(2.2, -1.8, 0), 4.6, 5.0, 1.8, COL_WALL_MID, 18)
	addTriangleVolume(island, frontFace * CFrame.new(-3.0, 2.2, 0), 3.6, 4.0, 1.5, COL_WALL_WHITE, -22)

	-- Crisp off-white right facet
	local rightFace = islandCF * CFrame.new(6.2, 8.0, -0.6) * CFrame.Angles(math.rad(-12), math.rad(-58), 0)
	makePart({
		Name = "ProwWhitePanel",
		Size = Vector3.new(11.5, 16.0, 1.6),
		CFrame = rightFace * CFrame.new(0, 0, 0.8),
		Color = COL_WALL_WHITE,
		Material = Enum.Material.SmoothPlastic,
	}, island)
	addTriangleVolume(island, rightFace * CFrame.new(-2.0, -1.5, 0), 4.2, 4.2, 1.7, COL_WALL_MID, -14)
	addRedStripe(island, rightFace * CFrame.new(-5.2, 0, 0), 15.6, 0.55, 0)

	-- Mid-grey left overhanging facet
	local leftFace = islandCF * CFrame.new(-7.6, 7.6, 1.2) * CFrame.Angles(math.rad(-16), math.rad(72), 0)
	makePart({
		Name = "ProwGreyPanel",
		Size = Vector3.new(11.0, 15.2, 1.6),
		CFrame = leftFace * CFrame.new(0, 0, 0.8),
		Color = COL_WALL_MID,
		Material = Enum.Material.SmoothPlastic,
	}, island)
	addTriangleVolume(island, leftFace * CFrame.new(1.5, 1.0, 0), 4.0, 4.4, 1.6, COL_ACCENT_RED, 28)

	-- Back angled slab face
	local backFace = islandCF * CFrame.new(0, 7.6, 6.2) * CFrame.Angles(math.rad(14), math.pi, 0)
	makePart({
		Name = "BackSlabPanel",
		Size = Vector3.new(14.0, 15.4, 1.6),
		CFrame = backFace * CFrame.new(0, 0, 0.8),
		Color = COL_WALL_WHITE,
		Material = Enum.Material.SmoothPlastic,
	}, island)
	addRedStripe(island, backFace * CFrame.new(3.0, 0, 0), 15.0, 0.6, -22)

	-- Flat matte cap crowning the boulder
	makePart({
		Name = "IslandCap",
		Size = Vector3.new(14.2, 0.9, 12.6),
		CFrame = islandCF * CFrame.new(-0.3, 15.8, 0.3),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, island)

	-- Colorful boulder routes + subtle chalk marks on the central island
	local frontRedSpots = { { -3.5, -5.0 }, { -2.2, -2.5 }, { -1.2, 0.4 }, { -0.4, 3.2 }, { -1.6, 5.8 } }
	for _, xy in ipairs(frontRedSpots) do
		addDecorHold(island, frontFace * CFrame.new(xy[1], xy[2], 0), Color3.fromRGB(218, 44, 48), 1.35, true)
	end
	local frontBlueSpots = { { 1.6, -4.8 }, { 2.4, -2.0 }, { 1.8, 0.8 }, { 2.8, 3.6 }, { 1.2, 6.0 } }
	for _, xy in ipairs(frontBlueSpots) do
		addDecorHold(island, frontFace * CFrame.new(xy[1], xy[2], 0), Color3.fromRGB(48, 134, 228), 1.2, true)
	end
	local rightSpots = { { -2.5, -4.4 }, { 0.8, -1.8 }, { -0.4, 1.4 }, { 2.1, 4.2 }, { 0.5, 6.2 } }
	for i, xy in ipairs(rightSpots) do
		addDecorHold(island, rightFace * CFrame.new(xy[1], xy[2], 0), HOLD_PALETTE[(i % 2) * 2 + 1], 1.25, i % 2 == 0)
	end
	local leftSpots = { { -2.0, -4.0 }, { 0.5, -1.4 }, { -1.2, 1.6 }, { 1.8, 4.0 } }
	for i, xy in ipairs(leftSpots) do
		addDecorHold(island, leftFace * CFrame.new(xy[1], xy[2], 0), HOLD_PALETTE[(i % 3) + 3], 1.15, true)
	end
end

-- Decorative faceted architectural wall backdrop filling spaces between training stations
local function buildFacetedPerimeterBackdrop(gym: Model, gymCF: CFrame)
	local deco = Instance.new("Folder")
	deco.Name = "FacetedWalls"
	deco.Parent = gym

	-- Back-center vertical accent seam dividing Hangboard & Slab bays
	local dividerCF = gymCF * CFrame.new(2, 10.5, 38.6)
	makePart({
		Name = "BackDividerPanel",
		Size = Vector3.new(10, 17, 1.8),
		CFrame = dividerCF * CFrame.Angles(math.rad(-8), 0, 0),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, deco)
	addRedStripe(deco, dividerCF * CFrame.new(0, 0, -0.92), 16.5, 0.72, 18)
	addTriangleVolume(deco, dividerCF * CFrame.new(0, -1.2, -0.92), 5.0, 5.2, 1.8, COL_WALL_MID, 0)

	-- Back-right corner angular panel (photo Capture-d'ecran white/charcoal transition!)
	local brCF = gymCF * CFrame.new(40, 10.5, 35.5) * CFrame.Angles(math.rad(-14), math.rad(-35), 0)
	makePart({
		Name = "CornerWhiteFacet",
		Size = Vector3.new(16, 17.5, 2.0),
		CFrame = brCF,
		Color = COL_WALL_WHITE,
		Material = Enum.Material.SmoothPlastic,
	}, deco)
	addRedStripe(deco, brCF * CFrame.new(-3, 0, -1.02), 16.0, 0.55, -24)
	addTriangleVolume(deco, brCF * CFrame.new(1.5, 1.5, -1.02), 4.5, 4.5, 1.6, COL_WALL_CHARCOAL, 12)
	for i = 1, 5 do
		addDecorHold(
			deco,
			brCF * CFrame.new(-4 + i * 1.8, -5 + i * 2.2, -1.02),
			HOLD_PALETTE[4],
			1.15,
			i % 2 == 1
		)
	end

	-- Back-left corner angular dark panel
	local blCF = gymCF * CFrame.new(-40, 10.5, 35.5) * CFrame.Angles(math.rad(-16), math.rad(35), 0)
	makePart({
		Name = "CornerCharcoalFacet",
		Size = Vector3.new(16, 17.5, 2.0),
		CFrame = blCF,
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, deco)
	addRedStripe(deco, blCF * CFrame.new(2.4, 0, -1.02), 16.0, 0.62, 26)
	addTriangleVolume(deco, blCF * CFrame.new(-1.5, -1.0, -1.02), 4.8, 4.4, 1.9, COL_WALL_MID, -18)
	for i = 1, 5 do
		addDecorHold(
			deco,
			blCF * CFrame.new(-3.5 + i * 1.6, -4.5 + i * 2.0, -1.02),
			HOLD_PALETTE[3],
			1.2,
			true
		)
	end

	-- Dark kickboard skirting around all perimeter mat zones
	makePart({
		Name = "KickLeft",
		Size = Vector3.new(1.2, 3.0, 76),
		CFrame = gymCF * CFrame.new(-50.5, MAT_TOP_Y + 1.5, 2),
		Color = COL_WALL_KICK,
		Material = Enum.Material.SmoothPlastic,
	}, deco)
	makePart({
		Name = "KickBack",
		Size = Vector3.new(102, 3.0, 1.2),
		CFrame = gymCF * CFrame.new(0, MAT_TOP_Y + 1.5, 40.5),
		Color = COL_WALL_KICK,
		Material = Enum.Material.SmoothPlastic,
	}, deco)
	makePart({
		Name = "KickRight",
		Size = Vector3.new(1.2, 3.0, 76),
		CFrame = gymCF * CFrame.new(50.5, MAT_TOP_Y + 1.5, 2),
		Color = COL_WALL_KICK,
		Material = Enum.Material.SmoothPlastic,
	}, deco)

	-- Accent geometric wall between front-right window and Traverse Wall
	local rightFrontCF = gymCF * CFrame.new(47.2, 10.2, -24) * CFrame.Angles(0, math.pi * 0.5, 0)
	makePart({
		Name = "RightFrontFacet",
		Size = Vector3.new(16, 16, 1.6),
		CFrame = rightFrontCF,
		Color = COL_WALL_WHITE,
		Material = Enum.Material.SmoothPlastic,
	}, deco)
	addRedStripe(deco, rightFrontCF * CFrame.new(0, 0, -0.82), 14.0, 0.5, 38)
	for i = 1, 4 do
		addDecorHold(deco, rightFrontCF * CFrame.new(-4 + i * 2.1, -3.2 + (i % 2) * 4.4, -0.82), HOLD_PALETTE[i], 1.1, false)
	end
end

-- Exterior dark metal cladding, floor-to-ceiling clear glass windows, canopy & illuminated sign
local function buildStorefrontAndShell(gym: Model, gymCF: CFrame, width: number, depth: number, height: number)
	-- Solid outer back/side walls (dark industrial metal cladding on exterior)
	makePart({
		Name = "OuterBackWall",
		Size = Vector3.new(width + 2, height + 1, 2.2),
		CFrame = gymCF * CFrame.new(0, height * 0.5, depth * 0.5 + 0.6),
		Color = COL_EXTERIOR_METAL,
		Material = Enum.Material.Metal,
	}, gym)
	makePart({
		Name = "OuterLeftWall",
		Size = Vector3.new(2.2, height + 1, depth + 2),
		CFrame = gymCF * CFrame.new(-width * 0.5 - 0.6, height * 0.5, 0),
		Color = COL_EXTERIOR_METAL,
		Material = Enum.Material.Metal,
	}, gym)
	makePart({
		Name = "OuterRightWall",
		Size = Vector3.new(2.2, height + 1, depth + 2),
		CFrame = gymCF * CFrame.new(width * 0.5 + 0.6, height * 0.5, 0),
		Color = COL_EXTERIOR_METAL,
		Material = Enum.Material.Metal,
	}, gym)

	-- Matte-black industrial ceiling slab
	makePart({
		Name = "IndustrialCeiling",
		Size = Vector3.new(width + 3, 1.4, depth + 3),
		CFrame = gymCF * CFrame.new(0, height + 0.7, 0),
		Color = COL_CEILING_BLACK,
		Material = Enum.Material.Metal,
	}, gym)

	-- Front Storefront (-Z face at z = -42)
	local frontZ = -depth * 0.5
	-- Upper fascia parapet band
	local fascia = makePart({
		Name = "StorefrontFascia",
		Size = Vector3.new(width + 3, 12.2, 2.6),
		CFrame = gymCF * CFrame.new(0, height - 5.1, frontZ - 0.2),
		Color = COL_EXTERIOR_METAL,
		Material = Enum.Material.Metal,
	}, gym)

	-- Sharp red geometric accent bar on the facade
	makePart({
		Name = "FacadeRedAccent",
		Size = Vector3.new(width + 3.2, 0.85, 0.45),
		CFrame = gymCF * CFrame.new(0, 18.6, frontZ - 1.55),
		Color = COL_ACCENT_RED,
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, gym)

	-- Corner piers
	for _, px in ipairs({ -width * 0.5, -12, 12, width * 0.5 }) do
		makePart({
			Name = "StorefrontPier",
			Size = Vector3.new(2.8, height, 2.8),
			CFrame = gymCF * CFrame.new(px, height * 0.5, frontZ - 0.2),
			Color = COL_EXTERIOR_TRIM,
			Material = Enum.Material.Metal,
		}, gym)
	end

	-- Floor-to-ceiling clear glass windows on both sides showing the lit gym interior
	for _, wx in ipairs({ -31.5, 31.5 }) do
		makePart({
			Name = "GlassWindowPane",
			Size = Vector3.new(36.5, 17.2, 0.45),
			CFrame = gymCF * CFrame.new(wx, 9.6, frontZ - 0.2),
			Color = Color3.fromRGB(205, 228, 244),
			Material = Enum.Material.Glass,
			Transparency = 0.72,
			CanCollide = true,
		}, gym)
		-- Low dark knee-wall curb
		makePart({
			Name = "WindowCurb",
			Size = Vector3.new(37.2, 1.4, 1.8),
			CFrame = gymCF * CFrame.new(wx, 0.7, frontZ - 0.2),
			Color = COL_EXTERIOR_TRIM,
			Material = Enum.Material.Metal,
		}, gym)
		-- Slim black window mullions
		for m = -1, 1 do
			makePart({
				Name = "WindowMullion",
				Size = Vector3.new(0.45, 17.4, 0.85),
				CFrame = gymCF * CFrame.new(wx + m * 12, 9.6, frontZ - 0.2),
				Color = COL_EXTERIOR_TRIM,
				Material = Enum.Material.Metal,
				CanCollide = false,
			}, gym)
		end
	end

	-- Entrance canopy projecting outward with warm downlights
	local canopy = makePart({
		Name = "EntranceCanopy",
		Size = Vector3.new(28, 1.3, 8.5),
		CFrame = gymCF * CFrame.new(0, 15.2, frontZ - 4.4),
		Color = COL_EXTERIOR_TRIM,
		Material = Enum.Material.Metal,
	}, gym)
	for _, lx in ipairs({ -7, 0, 7 }) do
		local bulb = makePart({
			Name = "CanopyLight",
			Size = Vector3.new(1.8, 0.2, 1.8),
			CFrame = gymCF * CFrame.new(lx, 14.48, frontZ - 4.6),
			Color = COL_LED_WARM,
			Material = Enum.Material.Neon,
			CanCollide = false,
		}, gym)
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Bottom
		spot.Color = COL_LED_WARM
		spot.Brightness = 2.0
		spot.Range = 22
		spot.Angle = 90
		spot.Parent = bulb
	end

	-- Illuminated main exterior sign
	local signBacking = makePart({
		Name = "ExteriorCruxSign",
		Size = Vector3.new(44, 7.6, 0.9),
		CFrame = gymCF * CFrame.new(0, 24.4, frontZ - 1.9),
		Color = COL_CEILING_BLACK,
		Material = Enum.Material.Metal,
	}, gym)
	local sGui = Instance.new("SurfaceGui")
	sGui.Face = Enum.NormalId.Front
	sGui.CanvasSize = Vector2.new(960, 180)
	sGui.LightInfluence = 0.0
	sGui.Parent = signBacking
	makeLabel(sGui, "CRUX CLIMBING GYM", UDim2.new(0.94, 0, 0.56, 0), UDim2.new(0.03, 0, 0.08, 0), Color3.fromRGB(255, 255, 255), true)
	makeLabel(sGui, "BOULDERING  •  TRAINING  •  FIRST 3 SESSIONS FREE", UDim2.new(0.92, 0, 0.24, 0), UDim2.new(0.04, 0, 0.68, 0), Color3.fromRGB(255, 86, 86), true)

	-- Keep canopy/fascia referenced clearly
	assert(fascia ~= nil and canopy ~= nil)

	-- Smooth exterior concrete apron connecting Basecamp trail to gym entrance threshold
	makePart({
		Name = "EntranceConcreteApron",
		Size = Vector3.new(28, 0.4, 12),
		CFrame = gymCF * CFrame.new(0, 0.2, frontZ - 6.0),
		Color = COL_CONCRETE_FLOOR,
		Material = Enum.Material.Concrete,
	}, gym)
	makeWedge({
		Name = "EntranceRamp",
		Size = Vector3.new(22, FLOOR_Y, 2.8),
		CFrame = gymCF * CFrame.new(0, FLOOR_Y * 0.5, frontZ - 1.6),
		Color = COL_CONCRETE_FLOOR,
		Material = Enum.Material.Concrete,
	}, gym)
end

-- Sleek modern walnut + matte-black reception / ticket desk
local function buildReceptionDesk(gym: Model, gymCF: CFrame): ProximityPrompt
	local rec = Instance.new("Model")
	rec.Name = "ReceptionDesk"
	rec.Parent = gym

	local rCF = gymCF * CFrame.new(24, FLOOR_Y, -31)

	-- Main L-shaped matte-black & walnut front counter
	local desk = makePart({
		Name = "TicketDesk",
		Size = Vector3.new(15, 3.6, 3.2),
		CFrame = rCF * CFrame.new(0, 1.8, 0),
		Color = COL_BENCH_BLACK,
		Material = Enum.Material.SmoothPlastic,
	}, rec)
	-- Walnut slatted front cladding
	for i = -6, 6 do
		makePart({
			Name = "WalnutSlat_" .. tostring(i),
			Size = Vector3.new(0.55, 3.0, 0.28),
			CFrame = rCF * CFrame.new(i * 1.05, 1.9, -1.68),
			Color = COL_WOOD_WALNUT,
			Material = Enum.Material.Wood,
			CanCollide = false,
		}, rec)
	end
	-- Warm LED toe-kick glow strip
	makePart({
		Name = "ToeKickGlow",
		Size = Vector3.new(14.4, 0.16, 0.18),
		CFrame = rCF * CFrame.new(0, 0.12, -1.64),
		Color = COL_LED_WARM,
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, rec)
	-- Stone countertop
	makePart({
		Name = "CounterTop",
		Size = Vector3.new(15.6, 0.35, 3.8),
		CFrame = rCF * CFrame.new(0, 3.72, 0),
		Color = Color3.fromRGB(228, 226, 220),
		Material = Enum.Material.Concrete,
	}, rec)
	-- Return wing
	makePart({
		Name = "ReturnWing",
		Size = Vector3.new(3.0, 3.6, 7.5),
		CFrame = rCF * CFrame.new(6.1, 1.8, 4.5),
		Color = COL_BENCH_BLACK,
		Material = Enum.Material.SmoothPlastic,
	}, rec)
	-- Check-in monitor
	makePart({
		Name = "MonitorStand",
		Size = Vector3.new(0.4, 1.0, 0.4),
		CFrame = rCF * CFrame.new(-2.8, 4.35, 0.4),
		Color = COL_TRUSS_STEEL,
		Material = Enum.Material.Metal,
	}, rec)
	makePart({
		Name = "MonitorScreen",
		Size = Vector3.new(2.2, 1.35, 0.14),
		CFrame = rCF * CFrame.new(-2.8, 4.85, 0.3) * CFrame.Angles(math.rad(-10), 0, 0),
		Color = Color3.fromRGB(48, 128, 188),
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, rec)

	-- Clean suspended modern reception sign
	makeStationSign(rec, rCF * CFrame.new(0, 7.8, 1.8), 14, "RECEPTION", "GYM PASSES • WELCOME PASS", COL_LED_WARM)

	local prompt = makePrompt(desk, "Open Ticket Desk", "Gym Passes", 15)
	return prompt
end

-- 1. Campus Board (Reach) — Front-Left Bay
local function buildCampusStation(gym: Model, gymCF: CFrame): BuiltStation
	local def = Stats.DEFINITIONS.Reach
	local accent = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
	local model = Instance.new("Model")
	model.Name = "GymStation_Reach"
	model.Parent = gym

	-- Local -Z faces East (+X) across walkway toward central island
	local stationCF = gymCF * CFrame.new(-46.5, MAT_TOP_Y, -16) * CFrame.Angles(0, -math.pi * 0.5, 0)
	local tilt = math.rad(-15)
	local boardCF = stationCF * CFrame.new(0, 8.2, 0.6) * CFrame.Angles(tilt, 0, 0)

	-- Charcoal architectural surround frame + birch campus face
	makePart({
		Name = "CampusFrame",
		Size = Vector3.new(13.6, 16.4, 1.6),
		CFrame = boardCF * CFrame.new(0, 0, 0.9),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	makePart({
		Name = "CampusBirchFace",
		Size = Vector3.new(11.4, 14.8, 0.5),
		CFrame = boardCF,
		Color = COL_WOOD_BIRCH,
		Material = Enum.Material.Wood,
	}, model)
	addRedStripe(model, boardCF * CFrame.new(-6.2, 0, -0.26), 15.6, 0.45, 0)
	addRedStripe(model, boardCF * CFrame.new(6.2, 0, -0.26), 15.6, 0.45, 0)

	-- 8 staggered wooden campus rungs inside InteractiveNodes
	local nodes = Instance.new("Folder")
	nodes.Name = "InteractiveNodes"
	nodes.Parent = model

	local rungLayout = {
		{ x = -2.2, y = -4.8 },
		{ x = 2.2, y = -3.4 },
		{ x = -1.6, y = -1.9 },
		{ x = 2.4, y = -0.3 },
		{ x = -2.8, y = 1.2 },
		{ x = 1.8, y = 2.8 },
		{ x = -1.2, y = 4.4 },
		{ x = 0.0, y = 5.9 },
	}
	for i, pos in ipairs(rungLayout) do
		local rung = makePart({
			Name = "Rung_" .. tostring(i),
			Size = Vector3.new(3.6, 0.58, 0.95),
			CFrame = boardCF * CFrame.new(pos.x, pos.y, -0.68),
			Color = Color3.fromRGB(238, 214, 174),
			Material = Enum.Material.Wood,
			CanCollide = false,
		}, nodes)
		rung:SetAttribute("NodeIndex", i)
		rung:SetAttribute("LocalX", pos.x)
		rung:SetAttribute("BaseColor", rung.Color)
	end

	local mountCF = boardCF * CFrame.new(0, -3.6, -2.1) * CFrame.Angles(0, math.pi, 0)
	local dismountCF = stationCF * CFrame.new(0, 3.2, -9.5) * CFrame.Angles(0, math.pi, 0)
	local camPos = stationCF * Vector3.new(0, 9.2, -16.5)
	local camTarget = stationCF * Vector3.new(0, 8.6, 0)

	makeAnchor("MountAnchor", mountCF, model)
	makeAnchor("DismountAnchor", dismountCF, model)
	makeAnchor("CameraAnchor", CFrame.lookAt(camPos, camTarget), model)

	local padTrigger = makeAnchor("PromptAnchor", stationCF * CFrame.new(0, 1.5, -5.0), model)
	local prompt = makePrompt(padTrigger, "Train +Reach & +Grip", "Campus Board (osu! • 45s)", 16)
	makeStationSign(
		model,
		stationCF * CFrame.new(0, 18.2, -0.8),
		15.5,
		"CAMPUS BOARD",
		"+REACH & +GRIP  •  OSU! AIM",
		accent,
		"Campus Board — +Reach & +Grip"
	)
	addChalkBucket(model, gymCF * CFrame.new(-40, FLOOR_Y, -24.5), accent)

	return {
		statId = "Reach",
		name = def.stationName,
		position = padTrigger.CFrame.Position,
		prompt = prompt,
		model = model,
		mountCFrame = mountCF,
		dismountCFrame = dismountCF,
	}
end

-- 2. Dyno Pads (Jump) — Back-Left Overhang Bay
local function buildDynoStation(gym: Model, gymCF: CFrame): BuiltStation
	local def = Stats.DEFINITIONS.Jump
	local accent = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
	local model = Instance.new("Model")
	model.Name = "GymStation_Jump"
	model.Parent = gym

	local stationCF = gymCF * CFrame.new(-46.5, MAT_TOP_Y, 16) * CFrame.Angles(0, -math.pi * 0.5, 0)
	local overhangCF = stationCF * CFrame.new(0, 9.2, 0.8) * CFrame.Angles(math.rad(-20), 0, 0)

	makePart({
		Name = "DynoWallMain",
		Size = Vector3.new(20, 18.5, 1.8),
		CFrame = overhangCF * CFrame.new(0, 0, 1.0),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	makePart({
		Name = "DynoUpperPanel",
		Size = Vector3.new(19.6, 8.2, 0.4),
		CFrame = overhangCF * CFrame.new(0, 5.2, -0.05),
		Color = COL_WALL_WHITE,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	addRedStripe(model, overhangCF * CFrame.new(-4.5, -1.0, -0.25), 14.0, 0.65, 22)
	addRedStripe(model, overhangCF * CFrame.new(4.5, -1.0, -0.25), 14.0, 0.65, -22)

	-- Twin start holds down low
	for _, sx in ipairs({ -2.2, 2.2 }) do
		addDecorHold(model, overhangCF * CFrame.new(sx, -5.2, -0.25), Color3.fromRGB(242, 196, 44), 1.45, true)
	end

	local nodes = Instance.new("Folder")
	nodes.Name = "InteractiveNodes"
	nodes.Parent = model

	-- 3 high target triangular catch volumes
	local targets = {
		{ x = -5.6, y = 4.6, col = Color3.fromRGB(255, 152, 48) },
		{ x = 0.0, y = 6.2, col = Color3.fromRGB(238, 62, 62) },
		{ x = 5.6, y = 4.6, col = Color3.fromRGB(255, 152, 48) },
	}
	for i, t in ipairs(targets) do
		local tCF = overhangCF * CFrame.new(t.x, t.y, -0.25)
		addTriangleVolume(model, tCF, 4.2, 3.6, 1.4, COL_WALL_MID, 0)
		local jug = makePart({
			Name = "Target_" .. tostring(i),
			Size = Vector3.new(3.2, 1.25, 1.55),
			CFrame = tCF * CFrame.new(0, 0.4, -1.55),
			Color = t.col,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
		}, nodes)
		jug:SetAttribute("NodeIndex", i)
		jug:SetAttribute("BaseColor", t.col)
	end

	-- 12 glowing parabolic arc preview dots (hidden until charging)
	for i = 1, 12 do
		local dot = makePart({
			Name = "ArcDot_" .. tostring(i),
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.65, 0.65, 0.65),
			CFrame = stationCF * CFrame.new(0, 4 + i * 0.5, -2.5),
			Color = Color3.fromRGB(255, 212, 72),
			Material = Enum.Material.Neon,
			Transparency = 1,
			CanCollide = false,
		}, nodes)
		dot:SetAttribute("ArcIndex", i)
	end

	local mountCF = overhangCF * CFrame.new(0, -4.4, -2.4) * CFrame.Angles(0, math.pi, 0)
	local dismountCF = stationCF * CFrame.new(0, 3.2, -10.5) * CFrame.Angles(0, math.pi, 0)
	local camPos = stationCF * Vector3.new(2.5, 8.8, -20.0)
	local camTarget = stationCF * Vector3.new(0, 9.2, 0.0)

	makeAnchor("MountAnchor", mountCF, model)
	makeAnchor("DismountAnchor", dismountCF, model)
	makeAnchor("CameraAnchor", CFrame.lookAt(camPos, camTarget), model)

	local padTrigger = makeAnchor("PromptAnchor", stationCF * CFrame.new(0, 1.5, -5.5), model)
	local prompt = makePrompt(padTrigger, "Train +Jump & +Reach", "Dyno Pads (Charge • 45s)", 16)
	makeStationSign(
		model,
		stationCF * CFrame.new(0, 19.6, -1.6),
		16.5,
		"DYNO PADS",
		"+JUMP & +REACH  •  CHARGE & LAUNCH",
		accent,
		"Dyno Pads — +Jump & +Reach"
	)
	addChalkBucket(model, gymCF * CFrame.new(-38, FLOOR_Y, 27.5), accent)

	return {
		statId = "Jump",
		name = def.stationName,
		position = padTrigger.CFrame.Position,
		prompt = prompt,
		model = model,
		mountCFrame = mountCF,
		dismountCFrame = dismountCF,
	}
end

-- 3. Hangboard (Grip) — Back-Left-Center Bay
local function buildHangboardStation(gym: Model, gymCF: CFrame): BuiltStation
	local def = Stats.DEFINITIONS.Grip
	local accent = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
	local model = Instance.new("Model")
	model.Name = "GymStation_Grip"
	model.Parent = gym

	local stationCF = gymCF * CFrame.new(-14, MAT_TOP_Y, 37.5)

	-- Walnut & charcoal training alcove
	makePart({
		Name = "HangBackPanel",
		Size = Vector3.new(13.5, 16.5, 1.6),
		CFrame = stationCF * CFrame.new(0, 8.25, 0.8),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	makePart({
		Name = "WalnutMountFrame",
		Size = Vector3.new(9.2, 6.2, 0.5),
		CFrame = stationCF * CFrame.new(0, 10.6, -0.15),
		Color = COL_WOOD_WALNUT,
		Material = Enum.Material.Wood,
	}, model)

	local nodes = Instance.new("Folder")
	nodes.Name = "InteractiveNodes"
	nodes.Parent = model

	-- Detailed 3D wooden Fingerboard with carved pockets/edges
	local fb = makePart({
		Name = "Fingerboard",
		Size = Vector3.new(6.8, 1.9, 1.15),
		CFrame = stationCF * CFrame.new(0, 10.9, -0.78),
		Color = COL_WOOD_BIRCH,
		Material = Enum.Material.Wood,
		CanCollide = false,
	}, nodes)
	fb:SetAttribute("BaseColor", COL_WOOD_BIRCH)

	-- Pocket cutouts represented by recessed dark wood bars
	for _, px in ipairs({ -2.4, -1.2, 0, 1.2, 2.4 }) do
		makePart({
			Name = "Pocket_" .. tostring(px),
			Size = Vector3.new(0.85, 0.34, 0.3),
			CFrame = stationCF * CFrame.new(px, 11.2, -1.25),
			Color = Color3.fromRGB(58, 42, 28),
			Material = Enum.Material.Wood,
			CanCollide = false,
		}, model)
		makePart({
			Name = "Edge_" .. tostring(px),
			Size = Vector3.new(0.88, 0.28, 0.26),
			CFrame = stationCF * CFrame.new(px, 10.45, -1.25),
			Color = Color3.fromRGB(58, 42, 28),
			Material = Enum.Material.Wood,
			CanCollide = false,
		}, model)
	end

	-- Overhead status light bar driven live by Hangboard minigame (red tension / green shake-out)
	local statusBar = makePart({
		Name = "GripStatusBar",
		Size = Vector3.new(8.2, 0.48, 0.4),
		CFrame = stationCF * CFrame.new(0, 13.0, -0.45),
		Color = accent,
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, nodes)
	statusBar:SetAttribute("BaseColor", accent)

	local mountCF = stationCF * CFrame.new(0, 7.2, -1.55) * CFrame.Angles(0, math.pi, 0)
	local dismountCF = stationCF * CFrame.new(0, 3.2, -7.2) * CFrame.Angles(0, math.pi, 0)
	local camPos = stationCF * Vector3.new(2.2, 8.8, -13.2)
	local camTarget = stationCF * Vector3.new(0, 9.4, -0.5)

	makeAnchor("MountAnchor", mountCF, model)
	makeAnchor("DismountAnchor", dismountCF, model)
	makeAnchor("CameraAnchor", CFrame.lookAt(camPos, camTarget), model)

	local padTrigger = makeAnchor("PromptAnchor", stationCF * CFrame.new(0, 1.5, -4.2), model)
	local prompt = makePrompt(padTrigger, "Train +Grip & +Technique", "Hangboard (Tension • 45s)", 15)
	makeStationSign(
		model,
		stationCF * CFrame.new(0, 15.8, -0.6),
		15.5,
		"HANGBOARD",
		"+GRIP & +TECHNIQUE  •  TENSION ZONE",
		accent,
		"Hangboard — +Grip & +Technique"
	)
	addChalkBucket(model, gymCF * CFrame.new(-21.5, FLOOR_Y, 31.5), accent)

	return {
		statId = "Grip",
		name = def.stationName,
		position = padTrigger.CFrame.Position,
		prompt = prompt,
		model = model,
		mountCFrame = mountCF,
		dismountCFrame = dismountCF,
	}
end

-- 4. Slab Route (Technique) — Back-Right-Center Bay
local function buildSlabStation(gym: Model, gymCF: CFrame): BuiltStation
	local def = Stats.DEFINITIONS.Technique
	local accent = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
	local model = Instance.new("Model")
	model.Name = "GymStation_Technique"
	model.Parent = gym

	local stationCF = gymCF * CFrame.new(18, MAT_TOP_Y, 37.5)
	-- Positive 12-degree balance slab leaning slightly back
	local slabCF = stationCF * CFrame.new(0, 8.8, 0.8) * CFrame.Angles(math.rad(12), 0, 0)

	makePart({
		Name = "SlabPanel",
		Size = Vector3.new(18.5, 18.0, 1.8),
		CFrame = slabCF * CFrame.new(0, 0, 0.9),
		Color = COL_WALL_WHITE,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	makePart({
		Name = "SlabLeftMid",
		Size = Vector3.new(5.6, 17.6, 0.35),
		CFrame = slabCF * CFrame.new(-6.4, 0, -0.1),
		Color = COL_WALL_MID,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	addRedStripe(model, slabCF * CFrame.new(-3.2, 0, -0.18), 16.8, 0.52, 16)
	addTriangleVolume(model, slabCF * CFrame.new(3.8, -1.8, -0.18), 3.6, 3.8, 1.1, COL_WALL_MID, 14)

	local nodes = Instance.new("Folder")
	nodes.Name = "InteractiveNodes"
	nodes.Parent = model

	local slabCoords = {
		{ x = -3.8, y = -6.2 },
		{ x = -1.2, y = -4.7 },
		{ x = 2.0, y = -3.3 },
		{ x = -0.8, y = -1.7 },
		{ x = -3.4, y = -0.2 },
		{ x = 0.6, y = 1.2 },
		{ x = 3.4, y = 2.6 },
		{ x = 0.8, y = 4.2 },
		{ x = -1.8, y = 5.6 },
		{ x = 0.4, y = 7.0 },
	}
	for i, xy in ipairs(slabCoords) do
		local hold = makePart({
			Name = "SlabHold_" .. tostring(i),
			Size = Vector3.new(1.55, 1.05, 0.95),
			CFrame = slabCF * CFrame.new(xy.x, xy.y, -0.58),
			Color = Color3.fromRGB(92, 214, 138),
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
		}, nodes)
		hold:SetAttribute("NodeIndex", i)
		hold:SetAttribute("BaseColor", hold.Color)
	end

	local mountCF = slabCF * CFrame.new(-3.8, -5.2, -2.0) * CFrame.Angles(0, math.pi, 0)
	local dismountCF = stationCF * CFrame.new(0, 3.2, -8.5) * CFrame.Angles(0, math.pi, 0)
	local camPos = stationCF * Vector3.new(0, 9.6, -18.5)
	local camTarget = stationCF * Vector3.new(0, 8.8, 0.5)

	makeAnchor("MountAnchor", mountCF, model)
	makeAnchor("DismountAnchor", dismountCF, model)
	makeAnchor("CameraAnchor", CFrame.lookAt(camPos, camTarget), model)

	local padTrigger = makeAnchor("PromptAnchor", stationCF * CFrame.new(0, 1.5, -5.0), model)
	local prompt = makePrompt(padTrigger, "Train +Technique & +Endurance", "Slab Route (Rhythm • 45s)", 16)
	makeStationSign(
		model,
		stationCF * CFrame.new(0, 18.8, 0.2),
		17.0,
		"SLAB ROUTE",
		"+TECHNIQUE & +ENDURANCE  •  4-LANE RHYTHM",
		accent,
		"Slab Route — +Technique & +Endurance"
	)
	addChalkBucket(model, gymCF * CFrame.new(29.0, FLOOR_Y, 31.5), accent)

	return {
		statId = "Technique",
		name = def.stationName,
		position = padTrigger.CFrame.Position,
		prompt = prompt,
		model = model,
		mountCFrame = mountCF,
		dismountCFrame = dismountCF,
	}
end

-- 5. Traverse Wall (Endurance) — Long 38-stud Horizontal Wall on Right Perimeter
local function buildTraverseStation(gym: Model, gymCF: CFrame): BuiltStation
	local def = Stats.DEFINITIONS.Endurance
	local accent = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
	local model = Instance.new("Model")
	model.Name = "GymStation_Endurance"
	model.Parent = gym

	-- Faces -X (West) across the gym toward central island
	local stationCF = gymCF * CFrame.new(46.5, MAT_TOP_Y, 8) * CFrame.Angles(0, math.pi * 0.5, 0)

	makePart({
		Name = "TraverseMainWall",
		Size = Vector3.new(38, 15.5, 1.8),
		CFrame = stationCF * CFrame.new(0, 7.75, 0.9),
		Color = COL_WALL_CHARCOAL,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	makePart({
		Name = "TraverseCenterLightPanel",
		Size = Vector3.new(14, 15.2, 0.35),
		CFrame = stationCF * CFrame.new(0, 7.6, -0.05),
		Color = COL_WALL_WHITE,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	makePart({
		Name = "TraverseRightGreyPanel",
		Size = Vector3.new(12, 15.2, 0.35),
		CFrame = stationCF * CFrame.new(13, 7.6, -0.05),
		Color = COL_WALL_MID,
		Material = Enum.Material.SmoothPlastic,
	}, model)
	addRedStripe(model, stationCF * CFrame.new(-7.0, 7.5, -0.18), 14.8, 0.62, 14)
	addRedStripe(model, stationCF * CFrame.new(7.2, 7.5, -0.18), 14.8, 0.62, -16)
	addTriangleVolume(model, stationCF * CFrame.new(-10.5, 4.5, -0.18), 3.6, 3.8, 1.2, COL_WALL_MID, -10)
	addTriangleVolume(model, stationCF * CFrame.new(10.5, 10.2, -0.18), 3.8, 4.0, 1.3, COL_WALL_WHITE, 20)

	local nodes = Instance.new("Folder")
	nodes.Name = "InteractiveNodes"
	nodes.Parent = model

	local restIndices = { [1] = true, [5] = true, [10] = true, [14] = true }
	for i = 1, 14 do
		local lx = -16.2 + (i - 1) * 2.48
		local isRest = restIndices[i] == true
		local ly = if isRest then 7.2 else (6.0 + (i % 3) * 1.15)
		local col = if isRest then Color3.fromRGB(78, 224, 134) else Color3.fromRGB(184, 128, 255)
		local sz = if isRest then Vector3.new(2.2, 1.35, 1.35) else Vector3.new(1.35, 1.0, 1.05)

		local hold = makePart({
			Name = "TraverseHold_" .. tostring(i),
			Size = sz,
			CFrame = stationCF * CFrame.new(lx, ly, -0.78),
			Color = col,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
		}, nodes)
		hold:SetAttribute("NodeIndex", i)
		hold:SetAttribute("IsRestJug", isRest)
		hold:SetAttribute("BaseColor", col)
	end

	local mountCF = stationCF * CFrame.new(-16.2, 6.2, -2.2) * CFrame.Angles(0, math.pi, 0)
	local dismountCF = stationCF * CFrame.new(0, 3.2, -9.2) * CFrame.Angles(0, math.pi, 0)
	local camPos = stationCF * Vector3.new(0, 9.2, -23.5)
	local camTarget = stationCF * Vector3.new(0, 7.2, 0)

	makeAnchor("MountAnchor", mountCF, model)
	makeAnchor("DismountAnchor", dismountCF, model)
	makeAnchor("CameraAnchor", CFrame.lookAt(camPos, camTarget), model)

	local padTrigger = makeAnchor("PromptAnchor", stationCF * CFrame.new(0, 1.5, -5.5), model)
	local prompt = makePrompt(padTrigger, "Train +Endurance & +Jump", "Traverse Wall (Combo • 45s)", 18)
	makeStationSign(
		model,
		stationCF * CFrame.new(0, 17.6, -0.8),
		17.5,
		"TRAVERSE WALL",
		"+ENDURANCE & +JUMP  •  COMBO & PACING",
		accent,
		"Traverse Wall — +Endurance & +Jump"
	)
	addChalkBucket(model, gymCF * CFrame.new(40.0, FLOOR_Y, -13.5), accent)

	return {
		statId = "Endurance",
		name = def.stationName,
		position = padTrigger.CFrame.Position,
		prompt = prompt,
		model = model,
		mountCFrame = mountCF,
		dismountCFrame = dismountCF,
	}
end

function GymBuilder.build(root: Folder): GymBuildResult
	local gym = Instance.new("Model")
	gym.Name = "ClimbingGym"
	gym.Parent = root

	local center = Vector3.new(-114, 0, 10)
	local width = 104
	local depth = 84
	local height = 30
	-- Local -Z points East toward Basecamp Plaza
	local gymCF = CFrame.lookAt(center, Vector3.new(0, 0, 10))

	-- 1. Polished light-grey concrete floor slab (ZERO grass inside!)
	makePart({
		Name = "GymFloor",
		Size = Vector3.new(width, FLOOR_Y, depth),
		CFrame = gymCF * CFrame.new(0, FLOOR_Y * 0.5, 0),
		Color = COL_CONCRETE_FLOOR,
		Material = Enum.Material.Concrete,
	}, gym)

	-- Subtle concrete expansion-joint grid lines
	for gx = -36, 36, 18 do
		makePart({
			Name = "FloorJointX",
			Size = Vector3.new(0.14, 0.03, depth - 2),
			CFrame = gymCF * CFrame.new(gx, FLOOR_Y + 0.015, 0),
			Color = COL_CONCRETE_JOINT,
			Material = Enum.Material.Concrete,
			CanCollide = false,
		}, gym)
	end
	for gz = -24, 24, 16 do
		makePart({
			Name = "FloorJointZ",
			Size = Vector3.new(width - 2, 0.03, 0.14),
			CFrame = gymCF * CFrame.new(0, FLOOR_Y + 0.015, gz),
			Color = COL_CONCRETE_JOINT,
			Material = Enum.Material.Concrete,
			CanCollide = false,
		}, gym)
	end

	-- 2. Thick raised modular grey crash mats underneath all perimeter climbing walls
	addCrashMat(gym, gymCF, -42.5, 2, 17, 74, { front = true, right = true }, "LeftWallCrashMat")
	addCrashMat(gym, gymCF, 0, 32, 70, 18, { front = true }, "BackWallCrashMat")
	addCrashMat(gym, gymCF, 42.5, 8, 17, 50, { front = true, back = true, left = true }, "RightWallCrashMat")

	-- 3. Shell, glass storefront, matte-black ceiling, steel trusses & linear white LEDs
	buildStorefrontAndShell(gym, gymCF, width, depth, height)

	for _, tz in ipairs({ -28, -14, 0, 14, 28 }) do
		addRoofTruss(gym, gymCF, tz, width - 2)
	end

	-- 4 padded black interior structural columns
	for _, cx in ipairs({ -21, 21 }) do
		for _, cz in ipairs({ -18, 17 }) do
			makePart({
				Name = "SteelColumn",
				Size = Vector3.new(1.5, height, 1.5),
				CFrame = gymCF * CFrame.new(cx, height * 0.5, cz),
				Color = COL_CEILING_BLACK,
				Material = Enum.Material.Metal,
			}, gym)
			makePart({
				Name = "ColumnSafetyPad",
				Size = Vector3.new(2.2, 7.2, 2.2),
				CFrame = gymCF * CFrame.new(cx, FLOOR_Y + 3.6, cz),
				Color = COL_COLUMN_PAD,
				Material = Enum.Material.Fabric,
			}, gym)
		end
	end

	-- 15 bright white linear LED strip fixtures across the industrial ceiling
	local ledRows = { -26, -8, 10, 26 }
	for _, lz in ipairs(ledRows) do
		addLinearLED(gym, gymCF, -32, lz, 14, false, 1.25)
		addLinearLED(gym, gymCF, 0, lz, 16, false, 1.5)
		addLinearLED(gym, gymCF, 32, lz, 14, false, 1.25)
	end
	for _, lx in ipairs({ -24, 0, 24 }) do
		addLinearLED(gym, gymCF, lx, -2, 12, true, 1.15)
	end

	-- Warm architectural SpotLights washing the central boulder prow and reception counter
	local spotSpecs = {
		{ x = 0, y = 24.8, z = -10, pitch = -42, range = 34, brightness = 1.85 },
		{ x = 24, y = 24.6, z = -34, pitch = -72, range = 30, brightness = 1.65 },
	}
	for i, sp in ipairs(spotSpecs) do
		local can = makePart({
			Name = "AccentSpot_" .. tostring(i),
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.8, 1.2, 1.2),
			CFrame = gymCF * CFrame.new(sp.x, sp.y, sp.z) * CFrame.Angles(math.rad(sp.pitch), 0, math.pi * 0.5),
			Color = COL_CEILING_BLACK,
			Material = Enum.Material.Metal,
			CanCollide = false,
		}, gym)
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Bottom
		spot.Color = COL_LED_WARM
		spot.Brightness = sp.brightness
		spot.Range = sp.range
		spot.Angle = 70
		spot.Shadows = true
		spot.Parent = can
	end

	-- 4. Freestanding Central Bouldering Island + architectural faceted backdrop walls
	buildCentralIsland(gym, gymCF)
	buildFacetedPerimeterBackdrop(gym, gymCF)

	-- 5. Modern Reception / Ticket Desk
	local ticketPrompt = buildReceptionDesk(gym, gymCF)

	-- 6. Black cubby benches along the polished concrete walkways
	addCubbyBench(gym, gymCF * CFrame.new(-16, FLOOR_Y, -16), 9.0)
	addCubbyBench(gym, gymCF * CFrame.new(16, FLOOR_Y, -16), 9.0)
	addCubbyBench(gym, gymCF * CFrame.new(-26, FLOOR_Y, -2), 8.5)
	addCubbyBench(gym, gymCF * CFrame.new(26, FLOOR_Y, -2), 8.5)
	addCubbyBench(gym, gymCF * CFrame.new(-12, FLOOR_Y, 17), 8.0)
	addCubbyBench(gym, gymCF * CFrame.new(12, FLOOR_Y, 17), 8.0)

	-- 7. Five interactive physical training stations
	local stations: { [Stats.StatId]: BuiltStation } = {
		Reach = buildCampusStation(gym, gymCF),
		Jump = buildDynoStation(gym, gymCF),
		Grip = buildHangboardStation(gym, gymCF),
		Technique = buildSlabStation(gym, gymCF),
		Endurance = buildTraverseStation(gym, gymCF),
	}

	-- 8. Invisible interior zone for accurate inside-gym ticket countdown
	local zoneSize = Vector3.new(width - 2, height + 2, depth - 2)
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

	local entranceWorldPos = (gymCF * CFrame.new(0, 0, -depth * 0.5)).Position

	return {
		gymModel = gym,
		gymInteriorCFrame = zoneCF,
		gymInteriorSize = zoneSize,
		gymInteriorZone = zonePart,
		gymStations = stations,
		ticketDeskPrompt = ticketPrompt,
		entranceWorldPos = entranceWorldPos,
	}
end

return GymBuilder
