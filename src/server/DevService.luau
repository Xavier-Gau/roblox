--!strict
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Stats = require(Shared.Config.Stats)
local Remotes = require(Shared.Remotes)
local Access = require(script.Parent.DevAccess)

local DevService = {}

function DevService.allowed(player: Player): boolean
	return Access.allowed(RunService:IsStudio(), player.UserId)
end

function DevService.init(data, gym, yard, climb)
	local actions = {}

	function actions.AddCoins(player, value)
		if type(value) ~= "number" or not (value >= 1 and value <= 1000000000) or value % 1 ~= 0 then return false end
		data.getProfile(player).coins += value
		return true
	end

	function actions.ZeroCoins(player)
		data.getProfile(player).coins = 0
		return true
	end

	function actions.Stat(player, delta, stat)
		if not Stats.isValidStatId(stat) or not (delta == -1 or delta == 1 or delta == 5) then return false end
		local profile = data.getProfile(player)
		profile.stats[stat] = math.clamp(profile.stats[stat] + delta, Stats.MIN_LEVEL, Stats.MAX_LEVEL)
		profile.xp[stat] = 0
		return true
	end

	function actions.AllStats(player, level)
		if not (level == 1 or level == 10 or level == 20 or level == 40) then return false end
		local profile = data.getProfile(player)
		for _, stat in ipairs(Stats.STAT_ORDER) do
			profile.stats[stat] = level
			profile.xp[stat] = 0
		end
		return true
	end

	function actions.Refill(player)
		local session = climb.getSession(player)
		if not session then
			data.sendToast(player, "Stamina", "Start a climb to refill stamina.", "info")
			return false
		end
		session.stamina = session.maxStamina
		return true
	end

	function actions.Ticket(player)
		data.getProfile(player).gymTicketSeconds += 1800
		return true
	end

	function actions.Welcome(player)
		data.getProfile(player).welcomePassesUsed = 0
		return true
	end

	function actions.Reset(player)
		gym.cancelRound(player)
		climb.dropOff(player)
		yard.stopTraining(player)
		data.resetProfile(player)
		return true
	end

	Remotes.getEvent("DevAction").OnServerEvent:Connect(function(player, action, value, stat)
		if Access.dispatch(DevService.allowed(player) and data.getProfile(player) ~= nil, actions, action, player, value, stat) then
			data.markDirty(player)
			data.sendState(player)
		end
	end)
end

return DevService
