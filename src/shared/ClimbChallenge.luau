--!strict
-- The client draws these cues against the synchronized clock. Only the server
-- calls judge and chooses the next cue. Inputs never contain a score or time.
local Input = if script then require(script.Parent.InputValidator) else require("./InputValidator")
local Gym = if script then require(script.Parent.Config.GymTiers) else require("./Config/GymTiers")
local Challenge = {}

export type Cue = {
	id: number, station: string, difficulty: number, readyAt: number,
	x: number, y: number, lane: number, directions: {string}, step: number,
	pressedAt: number?, tension: number, sampledAt: number, balanced: number,
}

function Challenge.new(id: number, station: string, difficulty: number, readyAt: number): Cue
	local directions = {}
	local tokens = {"LEFT", "UP", "DOWN", "RIGHT"}
	if station == "Endurance" then
		for _ = 1, Gym.comboLength(difficulty) do
			table.insert(directions, tokens[math.random(1, 4)])
		end
	end
	return {
		id = id, station = station, difficulty = difficulty, readyAt = readyAt,
		x = math.random(18, 82) / 100, y = math.random(22, 78) / 100,
		lane = math.random(1, 4), directions = directions, step = 1,
		pressedAt = nil, tension = 0.25, sampledAt = readyAt, balanced = 0,
	}
end

function Challenge.beat(c: Cue, now: number): (number, number)
	local period = if c.station == "Technique" then 1.25 - 0.45 * c.difficulty else 1.55 - 0.48 * c.difficulty
	local phase = (math.max(0, now - c.readyAt) % period) / period
	return phase, math.abs(phase - 0.8) * period
end

function Challenge.radius(c: Cue): number
	return 0.14 - 0.05 * c.difficulty
end

function Challenge.zone(c: Cue, now: number): (number, number)
	if c.station == "Grip" then return 0.56, 0.17 - 0.07 * c.difficulty end
	return 0.66 + 0.11 * math.sin((now - c.readyAt) * (1.1 + c.difficulty)), 0.14 - 0.065 * c.difficulty
end

function Challenge.charge(c: Cue, now: number): number
	return if c.pressedAt then math.clamp((now - c.pressedAt) * (0.75 + 0.38 * c.difficulty), 0, 1) else 0
end

-- Integrate time spent crossing the tension zone between press/release edges.
function Challenge.grip(c: Cue, now: number): (number, number)
	local dt = math.max(0, now - c.sampledAt)
	local velocity = (if c.pressedAt then 0.48 else -0.36) * (1 + 0.55 * c.difficulty)
	local tension = math.clamp(c.tension + velocity * dt, 0, 1)
	local center, half = Challenge.zone(c, now)
	local low = math.max(math.min(tension, c.tension), center - half)
	local high = math.min(math.max(tension, c.tension), center + half)
	return tension, c.balanced + math.max(0, high - low) / math.abs(velocity)
end

function Challenge.gripGoal(c: Cue): number
	return 0.65 + 0.25 * c.difficulty
end

function Challenge.judge(c: Cue, key: string, release: boolean, now: number, x: any, y: any): (string, number?)
	if now < c.readyAt or Input.isIgnoredKey(key) then return "ignore", nil end
	local station = c.station
	if station == "Grip" or station == "Jump" then
		if key ~= "Space" then return if release then "ignore" else "miss", nil end
		if release ~= (c.pressedAt ~= nil) then return "ignore", nil end
		if station == "Grip" then
			c.tension, c.balanced = Challenge.grip(c, now)
			c.sampledAt = now
			c.pressedAt = if release then nil else now
			if release and c.balanced >= Challenge.gripGoal(c) then
				return "move", math.abs(c.tension - 0.56)
			end
			if c.tension >= 1 then
				c.balanced = 0
				return "miss", nil
			end
			return "update", nil
		end
		if not release then
			c.pressedAt = now
			return "update", nil
		end
		local center, half = Challenge.zone(c, now)
		local err = math.abs(Challenge.charge(c, now) - center)
		c.pressedAt = nil
		return if err <= half then "move" else "miss", err
	end

	if release then return "ignore", nil end
	if station == "Endurance" then
		if Input.getDirectionForKey(key) ~= c.directions[c.step] then
			c.step = 1
			return "miss", nil
		end
		c.step += 1
		if c.step > #c.directions then
			c.step = 1
			return "move", nil
		end
		return "update", nil
	end
	if station == "Reach" then
		if key ~= "Aim" and key ~= "Z" and key ~= "X" then return "miss", nil end
		if type(x) ~= "number" or type(y) ~= "number"
			or not ((x - c.x)^2 + (y - c.y)^2 <= Challenge.radius(c)^2) then
			return "miss", nil
		end
	elseif station == "Technique" then
		if Input.getSekaiLaneForKey(key) ~= c.lane then return "miss", nil end
	else
		return "ignore", nil
	end
	local _, err = Challenge.beat(c, now)
	return if err <= 0.24 - 0.09 * c.difficulty then "move" else "miss", err
end

return Challenge
