--!strict
-- Pure Luau strict input validation helpers for climbing walls and all 5 Gym minigames.
-- Free of Roblox globals so standalone Luau unit tests can verify every branch directly.

export type Direction = "LEFT" | "RIGHT" | "UP" | "DOWN"
export type ValidationResult = "match" | "mistake" | "ignore"
export type LaneResult = "lane" | "mistake" | "ignore"
export type HoldKeyResult = "valid" | "mistake" | "ignore"

local InputValidator = {}

local IGNORE_KEYS: { [string]: boolean } = {
	LeftShift = true,
	RightShift = true,
	LeftControl = true,
	RightControl = true,
	LeftAlt = true,
	RightAlt = true,
	Escape = true,
	Tab = true,
	CapsLock = true,
	Slash = true,
	Backquote = true,
	F9 = true,
	F11 = true,
	F12 = true,
	Unknown = true,
}

local KEY_TO_DIRECTION: { [string]: Direction } = {
	A = "LEFT",
	Left = "LEFT",
	D = "RIGHT",
	Right = "RIGHT",
	W = "UP",
	Up = "UP",
	S = "DOWN",
	Down = "DOWN",
}

local DIRECTION_PROMPTS: { [Direction]: string } = {
	LEFT = "LEFT [A / ←]",
	RIGHT = "RIGHT [D / →]",
	UP = "UP [W / ↑]",
	DOWN = "DOWN [S / ↓]",
}

local DIRECTION_ARROWS: { [Direction]: string } = {
	LEFT = "←",
	RIGHT = "→",
	UP = "↑",
	DOWN = "↓",
}

local SEKAI_KEY_TO_LANE: { [string]: number } = {
	D = 1,
	Left = 1,
	F = 2,
	Down = 2,
	J = 3,
	Up = 3,
	K = 4,
	Right = 4,
}

function InputValidator.isIgnoredKey(keyName: string): boolean
	return IGNORE_KEYS[keyName] == true
end

function InputValidator.getDirectionForKey(keyName: string): Direction?
	return KEY_TO_DIRECTION[keyName]
end

function InputValidator.getDirectionPromptLabel(dir: Direction): string
	return DIRECTION_PROMPTS[dir] or dir
end

function InputValidator.getDirectionArrow(dir: Direction): string
	return DIRECTION_ARROWS[dir] or dir
end

function InputValidator.validateSingleDirectionKey(keyName: string, requiredDir: Direction): ValidationResult
	if IGNORE_KEYS[keyName] then
		return "ignore"
	end
	local dir = KEY_TO_DIRECTION[keyName]
	if dir == requiredDir then
		return "match"
	end
	return "mistake"
end

function InputValidator.validateMultiDirectionKey(keyName: string, allowedDirs: { [Direction]: any }): (ValidationResult, Direction?)
	if IGNORE_KEYS[keyName] then
		return "ignore", nil
	end
	local dir = KEY_TO_DIRECTION[keyName]
	if dir and allowedDirs[dir] ~= nil then
		return "match", dir
	end
	return "mistake", nil
end

function InputValidator.validateDirectionToken(pressedDir: string, allowedDirs: { [Direction]: any }): ("match" | "mistake", Direction?)
	if pressedDir == "LEFT" or pressedDir == "RIGHT" or pressedDir == "UP" or pressedDir == "DOWN" then
		local d = pressedDir :: Direction
		if allowedDirs[d] ~= nil then
			return "match", d
		end
	end
	return "mistake", nil
end

function InputValidator.getSekaiLaneForKey(keyName: string): (number?, LaneResult)
	if IGNORE_KEYS[keyName] then
		return nil, "ignore"
	end
	local lane = SEKAI_KEY_TO_LANE[keyName]
	if lane then
		return lane, "lane"
	end
	return nil, "mistake"
end

function InputValidator.validateHoldReleaseKey(keyName: string): HoldKeyResult
	if IGNORE_KEYS[keyName] then
		return "ignore"
	end
	if keyName == "Space" then
		return "valid"
	end
	return "mistake"
end

function InputValidator.classifyClimbOffset(climberRightDx: number, climberUpDy: number): Direction
	if climberRightDx < -0.65 then
		return "LEFT"
	elseif climberRightDx > 0.65 then
		return "RIGHT"
	elseif climberUpDy < -0.5 then
		return "DOWN"
	end
	return "UP"
end

return InputValidator
