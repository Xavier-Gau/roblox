--!strict
-- Pure Luau launch mountain definitions and deterministic wall route generator.
-- Compact map (~1500 x 1500 studs) with 3 mountains radiating from Basecamp (0, 0, 0).

export type Vec3Table = {
	x: number,
	y: number,
	z: number,
}

export type SegmentStation = "Reach" | "Technique" | "Endurance" | "Grip" | "Jump"

export type MountainConfig = {
	id: string,
	name: string,
	height: number,
	moves: number,
	segmentOrder: {SegmentStation}?,
	restLedgeEvery: number,
	gateCR: number,
	cruxReach: number,
	cruxJump: number,
	firstClearCoins: number,
	repeatCoins: number,
	wallWidth: number,
	basePosition: Vec3Table,
	rockColor: { number },
	accentColor: { number },
	holdColor: { number },
	description: string,
}

export type HoldKind = "Start" | "Standard" | "Alternate" | "RestLedge" | "CruxReach" | "Dyno" | "SummitLip"

export type PlannedHold = {
	holdId: string,
	index: number,
	localX: number,
	localY: number,
	kind: HoldKind,
	isDyno: boolean,
	isRestLedge: boolean,
	isAlternate: boolean,
	stepDistance: number,
}

local Mountains = {}

Mountains.DEFAULT_SEGMENTS = {"Reach", "Technique", "Endurance", "Grip", "Jump"} :: {SegmentStation}
Mountains.TRANSITION_SECONDS = 0.9

-- A move belongs to the segment in which it starts. A fractional boundary
-- takes effect after the first whole hold that reaches that percentage.
function Mountains.segmentForMove(move: number, total: number): number
	assert(total > 0, "A route needs at least one move")
	return 1 + math.floor(5 * (math.clamp(move, 1, total) - 1) / total)
end

function Mountains.nextSegment(mountain: MountainConfig, completed: number): (number, string)
	local index = Mountains.segmentForMove(completed + 1, mountain.moves)
	return index, (mountain.segmentOrder or Mountains.DEFAULT_SEGMENTS)[index]
end

Mountains.MAP_SIZE = 1500
Mountains.START_HOLD_Y = 5.0
Mountains.MAX_STANDARD_DISTANCE = 5.92

Mountains.LIST = {
	{
		id = "PebbleHill",
		name = "Pebble Hill",
		height = 60,
		moves = 10,
		restLedgeEvery = 0,
		gateCR = 5,
		cruxReach = 6.0,
		cruxJump = 7.0,
		firstClearCoins = 100,
		repeatCoins = 30,
		wallWidth = 28,
		basePosition = { x = -280, y = 0, z = -260 },
		rockColor = { 148, 134, 118 },
		accentColor = { 112, 148, 92 },
		holdColor = { 244, 198, 68 },
		description = "Warm-up sandstone hill overlooking Basecamp. No rest ledges needed.",
	},
	{
		id = "GraniteRidge",
		name = "Granite Ridge",
		height = 120,
		moves = 20,
		restLedgeEvery = 16,
		gateCR = 20,
		cruxReach = 6.8,
		cruxJump = 8.0,
		firstClearCoins = 400,
		repeatCoins = 100,
		wallWidth = 32,
		basePosition = { x = 0, y = 0, z = -420 },
		rockColor = { 118, 122, 132 },
		accentColor = { 86, 114, 146 },
		holdColor = { 88, 206, 255 },
		description = "Steep granite ridge with a wide rest ledge at move 16 and an airy Dyno.",
	},
	{
		id = "PineCrag",
		name = "Pine Crag",
		height = 200,
		moves = 33,
		restLedgeEvery = 21,
		gateCR = 45,
		cruxReach = 7.8,
		cruxJump = 9.3,
		firstClearCoins = 1200,
		repeatCoins = 300,
		wallWidth = 36,
		basePosition = { x = 340, y = 0, z = -280 },
		rockColor = { 92, 96, 108 },
		accentColor = { 62, 102, 74 },
		holdColor = { 255, 116, 86 },
		description = "Towering alpine crag requiring big reach, committed Dyno timing, and ledge recovery.",
	},
} :: { MountainConfig }

Mountains.BY_ID = {} :: { [string]: MountainConfig }
for _, mountain in ipairs(Mountains.LIST) do
	Mountains.BY_ID[mountain.id] = mountain
end

function Mountains.getById(mountainId: string): MountainConfig?
	return Mountains.BY_ID[mountainId]
end

local function distance2D(ax: number, ay: number, bx: number, by: number): number
	local dx = bx - ax
	local dy = by - ay
	return math.sqrt(dx * dx + dy * dy)
end

function Mountains.getCruxIndices(mountain: MountainConfig): (number, number)
	local reachMove = math.max(2, math.floor(mountain.moves / 2))
	local dynoMove = math.max(reachMove + 2, mountain.moves - 2, math.ceil(mountain.moves * 0.8) + 1)
	return reachMove, dynoMove
end

-- Generates deterministic wall-local coordinates (localX across face, localY height above base)
-- for main-line holds (0..moves) plus optional lateral side-holds that never bypass crux gaps.
function Mountains.generateRoutePlan(mountain: MountainConfig): { PlannedHold }
	local moves = mountain.moves
	local startY = Mountains.START_HOLD_Y
	local totalDy = mountain.height - startY

	local reachMove, dynoMove = Mountains.getCruxIndices(mountain)

	local dxReach = 1.6
	local dyReach = math.sqrt(mountain.cruxReach * mountain.cruxReach - dxReach * dxReach)
	local dxDyno = 1.8
	local dyDyno = math.sqrt(mountain.cruxJump * mountain.cruxJump - dxDyno * dxDyno)

	local remainingMoves = moves - 2
	local remainingDy = totalDy - dyReach - dyDyno
	local stepDy = remainingDy / remainingMoves

	local holds: { PlannedHold } = {
		{
			holdId = "H_0",
			index = 0,
			localX = 0,
			localY = startY,
			kind = "Start",
			isDyno = false,
			isRestLedge = false,
			isAlternate = false,
			stepDistance = 0,
		},
	}

	local mainByIndex: { [number]: PlannedHold } = { [0] = holds[1] }
	local prevX = 0.0
	local prevY = startY

	for i = 1, moves do
		local isLedge = mountain.restLedgeEvery > 0 and i < moves and (i % mountain.restLedgeEvery == 0)
		local nx: number
		local ny: number
		local kind: HoldKind
		local isDyno = false

		if i == reachMove then
			local sign = if prevX <= 0 then 1 else -1
			nx = prevX + sign * dxReach
			ny = prevY + dyReach
			kind = "CruxReach"
		elseif i == dynoMove then
			local sign = if prevX <= 0 then 1 else -1
			nx = prevX + sign * dxDyno
			ny = prevY + dyDyno
			kind = "Dyno"
			isDyno = true
		else
			local maxDxSq = math.max(0, Mountains.MAX_STANDARD_DISTANCE * Mountains.MAX_STANDARD_DISTANCE - stepDy * stepDy)
			local maxDx = math.sqrt(maxDxSq)
			local weave = math.min(1.2, maxDx * 0.85)
			local sign = if (i % 2 == 1) then 1 else -1
			nx = math.clamp(prevX + sign * weave, -5.0, 5.0)
			if math.abs(nx - prevX) > maxDx then
				nx = prevX + sign * maxDx * 0.8
			end
			ny = prevY + stepDy
			if i == moves then
				kind = "SummitLip"
			elseif isLedge then
				kind = "RestLedge"
			else
				kind = "Standard"
			end
		end

		local stepDist = distance2D(prevX, prevY, nx, ny)
		local hold: PlannedHold = {
			holdId = "H_" .. tostring(i),
			index = i,
			localX = nx,
			localY = ny,
			kind = kind,
			isDyno = isDyno,
			isRestLedge = isLedge,
			isAlternate = false,
			stepDistance = stepDist,
		}
		table.insert(holds, hold)
		mainByIndex[i] = hold
		prevX = nx
		prevY = ny
	end

	-- Add optional lateral side-holds strictly outside crux bands so directional input
	-- lets climbers pick left/right lines without ever bypassing the Reach or Dyno cruxes.
	local protected = {
		[0] = true,
		[reachMove - 1] = true,
		[reachMove] = true,
		[reachMove + 1] = true,
		[dynoMove - 1] = true,
		[dynoMove] = true,
		[dynoMove + 1] = true,
		[moves] = true,
	}

	local altCount = 0
	for i = 2, moves - 1 do
		if not protected[i] and altCount < 4 and (i % 4 == 2) then
			local baseHold = mainByIndex[i]
			local prevHold = mainByIndex[i - 1]
			local nextHold = mainByIndex[i + 1]
			if baseHold and prevHold and nextHold and not baseHold.isRestLedge then
				local offsetSign = if baseHold.localX >= 0 then -1 else 1
				local altX = baseHold.localX + offsetSign * 2.6
				local altY = baseHold.localY
				local dPrev = distance2D(prevHold.localX, prevHold.localY, altX, altY)
				local dNext = distance2D(altX, altY, nextHold.localX, nextHold.localY)
				if dPrev <= Mountains.MAX_STANDARD_DISTANCE and dNext <= Mountains.MAX_STANDARD_DISTANCE then
					altCount += 1
					table.insert(holds, {
						holdId = "ALT_" .. tostring(i),
						index = i,
						localX = altX,
						localY = altY,
						kind = "Alternate",
						isDyno = false,
						isRestLedge = false,
						isAlternate = true,
						stepDistance = dPrev,
					})
				end
			end
		end
	end

	return holds
end

return Mountains
