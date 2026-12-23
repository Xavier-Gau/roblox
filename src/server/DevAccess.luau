--!strict
-- This module stays in ServerScriptService. Add approved numeric user IDs here.
local DEV_USER_IDS: { [number]: boolean } = {}
local DevAccess = {}

function DevAccess.allowed(inStudio: boolean, userId: number, ids: { [number]: boolean }?): boolean
	return inStudio or (ids or DEV_USER_IDS)[userId] == true
end

function DevAccess.dispatch(allowed: boolean, actions, action: any, player, value: any, stat: any)
	if not allowed or type(action) ~= "string" then return false end
	local handler = actions[action]
	if not handler then return false end
	return handler(player, value, stat)
end

return DevAccess
