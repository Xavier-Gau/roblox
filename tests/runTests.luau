--!strict
-- Automated unit test suite for CRUX shared config modules and progression formulas.
-- Run with: luau tests/runTests.luau

local Stats = require("../src/shared/Config/Stats")
local Mountains = require("../src/shared/Config/Mountains")
local Gear = require("../src/shared/Config/Gear")
local GymTiers = require("../src/shared/Config/GymTiers")

local passed = 0
local failed = 0

local function assertEq(actual: any, expected: any, label: string)
	if actual == expected then
		passed += 1
	else
		failed += 1
		print(string.format("[FAIL] %s: expected %s, got %s", label, tostring(expected), tostring(actual)))
	end
end

local function assertClose(actual: number, expected: number, eps: number, label: string)
	if math.abs(actual - expected) <= eps then
		passed += 1
	else
		failed += 1
		print(string.format("[FAIL] %s: expected %.6f (+/- %.6f), got %.6f", label, expected, eps, actual))
	end
end

local function assertTrue(cond: boolean, label: string)
	if cond then
		passed += 1
	else
		failed += 1
		print(string.format("[FAIL] %s", label))
	end
end

print("=== CRUX Config & Formula Unit Tests ===")

-- 1. XP cumulative milestones (closed-form geometric series) & per-level cost formula
assertEq(Stats.getCumulativeXP(1), 0, "Cumulative XP L1")
assertEq(Stats.getCumulativeXP(10), 679, "Cumulative XP L10 == 679")
assertEq(Stats.getCumulativeXP(20), 2558, "Cumulative XP L20 == 2558")
assertEq(Stats.getCumulativeXP(30), 7432, "Cumulative XP L30 == 7432")
assertEq(Stats.getCumulativeXP(40), 20072, "Cumulative XP L40 == 20072")

assertEq(Stats.getXPForNextLevel(1), 50, "XP(1 -> 2) == 50")
assertEq(Stats.getXPForNextLevel(2), 55, "XP(2 -> 3) == 55")
assertEq(Stats.getXPForNextLevel(10), math.floor(50 * (1.10 ^ 9)), "XP(10 -> 11) matches formula")
assertEq(Stats.getXPForNextLevel(39), math.floor(50 * (1.10 ^ 38)), "XP(39 -> 40) matches formula")

-- Discrete floored sum documented sanity check
assertEq(Stats.getDiscreteCumulativeXP(10), 676, "Discrete sum L10 == 676")
assertEq(Stats.getDiscreteCumulativeXP(20), 2547, "Discrete sum L20 == 2547")
assertEq(Stats.getDiscreteCumulativeXP(30), 7416, "Discrete sum L30 == 7416")
assertEq(Stats.getDiscreteCumulativeXP(40), 20053, "Discrete sum L40 == 20053")

-- 2. Climber Rating & all 5 stat formulas
assertEq(Stats.getClimberRating({ Reach = 1, Jump = 1, Grip = 1, Technique = 1, Endurance = 1 }), 5, "Min CR == 5")
assertEq(Stats.getClimberRating({ Reach = 40, Jump = 40, Grip = 40, Technique = 40, Endurance = 40 }), 200, "Max CR == 200")
assertEq(Stats.getClimberRating({ Reach = 4, Jump = 4, Grip = 4, Technique = 4, Endurance = 4 }), 20, "Granite Gate CR == 20")

assertClose(Stats.getReach(1), 6.2, 1e-6, "Reach L1")
assertClose(Stats.getReach(4), 6.8, 1e-6, "Reach L4")
assertClose(Stats.getReach(9), 7.8, 1e-6, "Reach L9")
assertClose(Stats.getReach(40), 14.0, 1e-6, "Reach L40")

assertClose(Stats.getJump(1), 7.25, 1e-6, "Jump L1")
assertClose(Stats.getJump(4), 8.0, 1e-6, "Jump L4")
assertClose(Stats.getJump(9), 9.25, 1e-6, "Jump L9")
assertClose(Stats.getJump(40), 17.0, 1e-6, "Jump L40")

assertEq(Stats.getStaminaPool(1), 105, "Grip stamina pool L1")
assertEq(Stats.getStaminaPool(4), 120, "Grip stamina pool L4")
assertEq(Stats.getStaminaPool(9), 145, "Grip stamina pool L9")
assertEq(Stats.getStaminaPool(40), 300, "Grip stamina pool L40")

assertClose(Stats.getMoveCost(1), 5.928, 1e-6, "MoveCost L1")
assertClose(Stats.getMoveCost(40), 3.12, 1e-6, "MoveCost L40")
assertClose(Stats.getMoveCost(100), 3.0, 1e-6, "MoveCost clamped >= 3.0")

assertClose(Stats.getPerfectWindow(1), 0.155, 1e-6, "PerfectWindow L1")
assertClose(Stats.getPerfectWindow(40), 0.35, 1e-6, "PerfectWindow L40")

assertClose(Stats.getEnduranceRecovery(1), 4.15, 1e-6, "Endurance L1")
assertClose(Stats.getEnduranceRecovery(40), 10.0, 1e-6, "Endurance L40")

-- Rest ledge spacing rule: N = floor(0.8 * staminaPool / moveCost)
assertEq(Stats.getRestLedgeInterval(1), 14, "Rest ledge interval L1 (Pebble Hill has 10 moves -> none needed)")
assertEq(Stats.getRestLedgeInterval(4), 16, "Rest ledge interval L4 == 16 (Granite Ridge)")
assertEq(Stats.getRestLedgeInterval(9), 21, "Rest ledge interval L9 == 21 (Pine Crag)")

-- 3. Gym ticket pricing formulas & Welcome Pass
local testCRs = { 5, 20, 45, 100, 200 }
for _, cr in ipairs(testCRs) do
	local base = 100 + 6 * cr
	assertEq(GymTiers.getTicketPrice(10, cr), base, "Gym 10m CR " .. tostring(cr))
	assertEq(GymTiers.getTicketPrice(30, cr), math.floor(base * 2.5 + 0.5), "Gym 30m CR " .. tostring(cr))
	assertEq(GymTiers.getTicketPrice(60, cr), base * 4, "Gym 60m CR " .. tostring(cr))
end
assertEq(GymTiers.getTicketPrice(10, 5), 130, "CR 5 10m == 130")
assertEq(GymTiers.getTicketPrice(30, 5), 325, "CR 5 30m == 325")
assertEq(GymTiers.getTicketPrice(60, 5), 520, "CR 5 60m == 520")
assertEq(GymTiers.getTicketPrice(10, 45), 370, "CR 45 10m == 370")
assertEq(GymTiers.getTicketPrice(30, 45), 925, "CR 45 30m == 925")
assertEq(GymTiers.getTicketPrice(60, 45), 1480, "CR 45 60m == 1480")

-- Welcome Pass first 3 sessions free
for used = 0, 2 do
	local price, isFree = GymTiers.getEffectivePrice(60, 100, used)
	assertEq(price, 0, "Welcome pass free when used=" .. tostring(used))
	assertTrue(isFree, "isFree true when used=" .. tostring(used))
end
local paidPrice, paidFree = GymTiers.getEffectivePrice(60, 100, 3)
assertEq(paidPrice, 2800, "Paid 60m after 3 welcome passes at CR 100")
assertTrue(not paidFree, "isFree false after 3 welcome passes")

-- Round XP bounds (45 * 0.6..1.5 => 27..68)
local minXP, minPerf = GymTiers.calculateRoundXP(0)
local maxXP, maxPerf = GymTiers.calculateRoundXP(1)
assertEq(minXP, 27, "Min round XP == 27")
assertClose(minPerf, 0.6, 1e-6, "Min performance == 0.6")
assertEq(maxXP, 68, "Max round XP == 68")
assertClose(maxPerf, 1.5, 1e-6, "Max performance == 1.5")

-- 4. Mountains config & deterministic route plan geometry
assertEq(#Mountains.LIST, 3, "Exactly 3 launch mountains")
local expectedM = {
	PebbleHill = { h = 60, m = 10, ledge = 0, cr = 5, cR = 6.0, cJ = 7.0, first = 100, rep = 30 },
	GraniteRidge = { h = 120, m = 20, ledge = 16, cr = 20, cR = 6.8, cJ = 8.0, first = 400, rep = 100 },
	PineCrag = { h = 200, m = 33, ledge = 21, cr = 45, cR = 7.8, cJ = 9.3, first = 1200, rep = 300 },
}

for id, exp in pairs(expectedM) do
	local cfg = Mountains.getById(id)
	assertTrue(cfg ~= nil, "Mountain exists: " .. id)
	if cfg then
		assertEq(cfg.height, exp.h, id .. " height")
		assertEq(cfg.moves, exp.m, id .. " moves")
		assertEq(cfg.restLedgeEvery, exp.ledge, id .. " restLedgeEvery")
		assertEq(cfg.gateCR, exp.cr, id .. " gateCR")
		assertClose(cfg.cruxReach, exp.cR, 1e-6, id .. " cruxReach")
		assertClose(cfg.cruxJump, exp.cJ, 1e-6, id .. " cruxJump")
		assertEq(cfg.firstClearCoins, exp.first, id .. " firstClearCoins")
		assertEq(cfg.repeatCoins, exp.rep, id .. " repeatCoins")

		local plan = Mountains.generateRoutePlan(cfg)
		local mainCount = 0
		local topY = 0
		local ledgeCount = 0
		local foundReachCrux = false
		local foundDynoCrux = false

		for _, hd in ipairs(plan) do
			if not hd.isAlternate then
				mainCount += 1
				if hd.index == cfg.moves then
					topY = hd.localY
				end
				if hd.isRestLedge then
					ledgeCount += 1
					assertEq(hd.index % cfg.restLedgeEvery, 0, id .. " rest ledge index multiple")
				end
				if hd.kind == "CruxReach" then
					foundReachCrux = true
					assertClose(hd.stepDistance, cfg.cruxReach, 1e-5, id .. " Reach crux exact distance")
				elseif hd.kind == "Dyno" then
					foundDynoCrux = true
					assertClose(hd.stepDistance, cfg.cruxJump, 1e-5, id .. " Dyno crux exact distance")
				elseif hd.index > 0 then
					assertTrue(hd.stepDistance < 6.0, id .. " non-crux move < 6.0 at #" .. tostring(hd.index))
				end
			else
				assertTrue(hd.stepDistance < 6.0, id .. " alt hold step distance < 6.0 at " .. hd.holdId)
			end
		end

		assertEq(mainCount, cfg.moves + 1, id .. " main hold count == moves + 1 (H_0..H_M)")
		assertClose(topY, cfg.height, 1e-5, id .. " summit lip localY == height")
		assertTrue(foundReachCrux, id .. " has Reach crux")
		assertTrue(foundDynoCrux, id .. " has Dyno crux")
		if cfg.restLedgeEvery == 0 then
			assertEq(ledgeCount, 0, id .. " has 0 rest ledges")
		else
			assertTrue(ledgeCount >= 1, id .. " has >= 1 rest ledge")
		end
	end
end

-- Whole-hold boundaries: only switch after crossing the previous fifth.
local segmentEnds = {
	PebbleHill = {2, 4, 6, 8, 10},
	GraniteRidge = {4, 8, 12, 16, 20},
	PineCrag = {7, 14, 20, 27, 33},
}
for _, cfg in ipairs(Mountains.LIST) do
	local first = 1
	for segment, last in ipairs(segmentEnds[cfg.id]) do
		for hold = first, last do
			local index, station = Mountains.nextSegment(cfg, hold - 1)
			assertEq(index, segment, cfg.id .. " segment at move " .. hold)
			assertEq(station, Mountains.DEFAULT_SEGMENTS[segment], cfg.id .. " station at move " .. hold)
		end
		first = last + 1
	end
	assertEq(Mountains.segmentForMove(0, cfg.moves), 1, "Base hold")
	assertEq(Mountains.segmentForMove(cfg.moves, cfg.moves), 5, "Summit hold")
	local _, dyno = Mountains.getCruxIndices(cfg)
	assertEq(Mountains.segmentForMove(dyno, cfg.moves), 5, "Dyno gap in summit push")
end
local custom = table.clone(Mountains.LIST[1])
custom.segmentOrder = {"Jump", "Grip", "Technique", "Reach", "Endurance"}
for i, station in ipairs(custom.segmentOrder) do
	local _, actual = Mountains.nextSegment(custom, (i - 1) * 2)
	assertEq(actual, station, "Custom segment " .. i)
end

-- Server judge checks actual aim/timing and input edges.
local Challenge = require("../src/shared/ClimbChallenge")
local aim = Challenge.new(1, "Reach", 0, 10)
local beat = 10 + 1.55 * 0.8
assertEq(Challenge.judge(aim, "Aim", false, 9.9, aim.x, aim.y), "ignore", "Banner locks aim")
assertEq(Challenge.judge(aim, "Aim", false, 10, aim.x, aim.y), "miss", "Correct aim, wrong time")
assertEq(Challenge.judge(aim, "Z", false, beat, 0, 0), "miss", "Correct time, wrong aim")
assertEq(Challenge.judge(aim, "Z", false, beat, 0/0, aim.y), "miss", "Reject invalid aim coordinate")
assertEq(Challenge.judge(aim, "Aim", false, beat, aim.x, aim.y), "move", "Timed on-target aim")
local slab = Challenge.new(2, "Technique", 1, 0)
slab.lane = 3
assertEq(Challenge.judge(slab, "F", false, 0.64), "miss", "Adjacent lane misses")
assertEq(Challenge.judge(slab, "Up", false, 0.64), "move", "Matching arrow hits slab lane")
local dyno = Challenge.new(3, "Jump", 1, 0)
assertEq(Challenge.judge(dyno, "Space", true, 0.7), "ignore", "Release requires charge")
assertEq(Challenge.judge(dyno, "Space", false, 1), "update", "Charge starts")
assertEq(Challenge.judge(dyno, "Space", false, 1.2), "ignore", "Repeated press cannot restart charge")
assertEq(Challenge.judge(dyno, "Space", true, 1.21), "miss", "Undercharged launch misses")
local combo = Challenge.new(4, "Endurance", 0, 0)
combo.directions = {"LEFT", "RIGHT", "UP"}
assertEq(Challenge.judge(combo, "A", false, 1), "update", "Traverse first arrow")
assertEq(Challenge.judge(combo, "W", false, 1.2), "miss", "Out-of-order arrow")
assertEq(combo.step, 1, "Miss resets traverse combo")
local grip = Challenge.new(5, "Grip", 0.5, 0)
Challenge.judge(grip, "Space", false, 0)
assertEq(Challenge.judge(grip, "Space", true, 0.1), "update", "Shake before balancing cannot advance")

-- 5. Gear catalog: 5 unique slots, 4 tiers (+2/+4/+6/+8 @ 1500/6000/20000/60000)
assertEq(#Gear.SLOTS, 5, "5 gear slots")
local seenStats: { [string]: boolean } = {}
for _, slot in ipairs(Gear.SLOTS) do
	assertTrue(not seenStats[slot.stat], "Unique gear stat mapping: " .. slot.stat)
	seenStats[slot.stat] = true
end
assertEq(#Gear.TIERS, 4, "4 gear tiers")
local expectedBonus = { 2, 4, 6, 8 }
local expectedCosts = { 1500, 6000, 20000, 60000 }
for t = 1, 4 do
	assertEq(Gear.TIERS[t].bonusLevels, expectedBonus[t], "Gear tier " .. tostring(t) .. " bonus")
	assertEq(Gear.TIERS[t].cost, expectedCosts[t], "Gear tier " .. tostring(t) .. " cost")
end
assertEq(Gear.getStatBonus({ ReachGloves = 3 }, "Reach"), 6, "Tier 3 Reach Gloves bonus == +6")
assertEq(Gear.getItemDisplayName("ChalkBag", 4), "Master Chalk Bag", "Generic item display name")

-- 6. Dual-Attribute Gym Training (100% Primary + 50% Secondary)
local expectedPairings = {
	Reach = "Grip",         -- Campus Board (osu!)
	Jump = "Reach",         -- Dyno Pads (Charge & Launch)
	Grip = "Technique",     -- Hangboard (Tension Balance)
	Technique = "Endurance", -- Slab Route (Project Sekai)
	Endurance = "Jump",     -- Traverse Wall (Combo & Pacing)
}
for primary, expectedSec in pairs(expectedPairings) do
	assertEq(GymTiers.getSecondaryStat(primary), expectedSec, "GymTiers secondary stat for " .. primary)
	assertEq(Stats.DEFINITIONS[primary :: any].secondaryStat, expectedSec, "Stats secondaryStat for " .. primary)
	assertTrue(primary ~= expectedSec, "Primary and secondary differ for " .. primary)
end
local dMin = GymTiers.calculateDualRoundXP(0)
local dMax = GymTiers.calculateDualRoundXP(1)
local dMid = GymTiers.calculateDualRoundXP(0.5)
assertEq(dMin.primaryXP, 27, "Dual min primary XP == 27")
assertEq(dMin.secondaryXP, 14, "Dual min secondary XP == 14 (50% of 27 rounded)")
assertEq(dMin.totalXP, 41, "Dual min total XP == 41")
assertEq(dMax.primaryXP, 68, "Dual max primary XP == 68")
assertEq(dMax.secondaryXP, 34, "Dual max secondary XP == 34 (50% of 68)")
assertEq(dMax.totalXP, 102, "Dual max total XP == 102")
assertEq(dMid.primaryXP, 47, "Dual mid primary XP == 47")
assertEq(dMid.secondaryXP, 24, "Dual mid secondary XP == 24")

-- 7. Strict Input Validation (InputValidator)
local InputValidator = require("../src/shared/InputValidator")

assertEq(InputValidator.validateSingleDirectionKey("A", "LEFT"), "match", "A matches LEFT")
assertEq(InputValidator.validateSingleDirectionKey("Left", "LEFT"), "match", "LeftArrow matches LEFT")
assertEq(InputValidator.validateSingleDirectionKey("D", "LEFT"), "mistake", "D rejected for LEFT")
assertEq(InputValidator.validateSingleDirectionKey("Space", "LEFT"), "mistake", "Space rejected for LEFT")
assertEq(InputValidator.validateSingleDirectionKey("E", "UP"), "mistake", "E rejected for UP")
assertEq(InputValidator.validateSingleDirectionKey("Q", "RIGHT"), "mistake", "Q rejected for RIGHT")
assertEq(InputValidator.validateSingleDirectionKey("F", "DOWN"), "mistake", "F rejected for DOWN")
assertEq(InputValidator.validateSingleDirectionKey("LeftShift", "LEFT"), "ignore", "LeftShift ignored")
assertEq(InputValidator.validateSingleDirectionKey("Escape", "UP"), "ignore", "Escape ignored")

local allowedLeftOnly = { LEFT = true }
local r1, d1 = InputValidator.validateMultiDirectionKey("A", allowedLeftOnly)
assertEq(r1, "match", "Multi A matches LEFT")
assertEq(d1, "LEFT", "Multi returned dir LEFT")
local r2, d2 = InputValidator.validateMultiDirectionKey("D", allowedLeftOnly)
assertEq(r2, "mistake", "Multi D fails when only LEFT allowed")
assertEq(d2, nil, "Multi returned nil on mistake")
local r3, _ = InputValidator.validateMultiDirectionKey("Space", allowedLeftOnly)
assertEq(r3, "mistake", "Multi Space fails strict validation")
local t1, td1 = InputValidator.validateDirectionToken("LEFT", allowedLeftOnly)
assertEq(t1, "match", "Mobile token LEFT matches")
assertEq(td1, "LEFT", "Mobile token returns LEFT")
local t2, td2 = InputValidator.validateDirectionToken("RIGHT", allowedLeftOnly)
assertEq(t2, "mistake", "Mobile token RIGHT rejected")
assertEq(td2, nil, "Mobile token nil on mistake")

-- Project Sekai 4-lane mapping
local l1, s1 = InputValidator.getSekaiLaneForKey("D")
local l2, s2 = InputValidator.getSekaiLaneForKey("F")
local l3, s3 = InputValidator.getSekaiLaneForKey("J")
local l4, s4 = InputValidator.getSekaiLaneForKey("K")
local la, sa = InputValidator.getSekaiLaneForKey("Left")
local lbad, sbad = InputValidator.getSekaiLaneForKey("Space")
assertEq(l1, 1, "Sekai D -> Lane 1")
assertEq(s1, "lane", "Sekai D status lane")
assertEq(l2, 2, "Sekai F -> Lane 2")
assertEq(s2, "lane", "Sekai F status lane")
assertEq(l3, 3, "Sekai J -> Lane 3")
assertEq(s3, "lane", "Sekai J status lane")
assertEq(l4, 4, "Sekai K -> Lane 4")
assertEq(s4, "lane", "Sekai K status lane")
assertEq(la, 1, "Sekai Left -> Lane 1")
assertEq(sa, "lane", "Sekai Left status lane")
assertEq(lbad, nil, "Sekai Space has no lane")
assertEq(sbad, "mistake", "Sekai Space is mistake")

-- Hold/release keys (Dyno Pads & Hangboard)
assertEq(InputValidator.validateHoldReleaseKey("Space"), "valid", "Space valid for hold/release")
assertEq(InputValidator.validateHoldReleaseKey("A"), "mistake", "A mistake for hold/release")
assertEq(InputValidator.validateHoldReleaseKey("LeftShift"), "ignore", "LeftShift ignored for hold/release")

-- Climb offset direction classification
assertEq(InputValidator.classifyClimbOffset(-1.5, 4.0), "LEFT", "Offset left classified LEFT")
assertEq(InputValidator.classifyClimbOffset(1.5, 4.0), "RIGHT", "Offset right classified RIGHT")
assertEq(InputValidator.classifyClimbOffset(0.1, 4.5), "UP", "Offset center-up classified UP")
assertEq(InputValidator.classifyClimbOffset(0.0, -1.5), "DOWN", "Offset down classified DOWN")

-- Primary skill, burst tiers, and early-exit boundaries.
for level = 1, 40 do
	assertClose(GymTiers.difficulty(level), (level - 1) / 39, 1e-10, "Difficulty at level " .. level)
end
local easy = GymTiers.stationSettings(0)
local hard = GymTiers.stationSettings(1)
for _, key in ipairs({"slabTravelSeconds", "slabIntervalScale", "circlePixels", "approachTimeScale", "dynoZoneWidth", "gripZoneWidth"}) do
	assertEq(hard[key] < easy[key] and hard[key] > 0, true, "Hard decreases " .. key)
end
for _, key in ipairs({"dynoTargetSpeed", "chargeSpeed", "gripTargetSpeed", "comboLength"}) do
	assertEq(hard[key] > easy[key], true, "Hard increases " .. key)
end
assertEq(GymTiers.difficulty(-5), 0, "Difficulty lower clamp")
assertEq(GymTiers.difficulty(48), 1, "Difficulty upper clamp")
for _, case in ipairs({{0, "Easy", 3}, {0.5, "Medium", 5}, {1, "Hard", 6}}) do
	assertEq(GymTiers.tier(case[1]), case[2], "Tier " .. case[2])
	assertEq(GymTiers.comboLength(case[1]), case[3], "Traverse length " .. case[2])
end
for _, case in ipairs({{9.999, 0, 0}, {10, 10, 5}, {22.5, 23, 11}, {50, 45, 23}}) do
	local primary, _, secondary = GymTiers.calculateRoundXP(4/9, GymTiers.leaveFraction(case[1]))
	assertEq(primary, case[2], "Early exit primary at " .. case[1])
	assertEq(secondary, case[3], "Early exit secondary at " .. case[1])
end

-- Exercise the same gate used by the server remote with a mutation spy.
local Access = require("../src/server/DevAccess")
local ids = {[123] = true}
local actions = {}
local calls = 0
for _, action in ipairs({"Reset", "Ticket", "Refill", "Welcome", "Stat", "AllStats", "AddCoins", "ZeroCoins"}) do
	actions[action] = function()
		calls += 1
		return true
	end
	assertEq(Access.dispatch(Access.allowed(false, 456, ids), actions, action, 456, 123, true), false, "Non-dev denied " .. action)
end
assertEq(calls, 0, "Denied calls cannot mutate state")
assertEq(Access.dispatch(Access.allowed(false, 123, ids), actions, "Stat", 123, 1, "Grip"), true, "Live allowlist")
assertEq(Access.dispatch(Access.allowed(true, 456, ids), actions, "Reset", 456, nil, nil), true, "Studio permits testing")
assertEq(Access.dispatch(true, actions, {}, 456, nil, nil), false, "Reject malformed action")
assertEq(Access.dispatch(true, actions, "Unknown", 456, nil, nil), false, "Reject unknown action")
assertEq(calls, 2, "Only authorized known actions reached handlers")

print(string.format("Results: %d passed, %d failed", passed, failed))
if failed > 0 then
	error(string.format("%d unit test(s) failed!", failed))
end
