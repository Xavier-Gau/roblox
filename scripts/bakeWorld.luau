--!strict
-- Offline world baker executed via Lune: runs src/shared/WallGenerator.luau against
-- @lune/roblox and serializes Workspace.CruxWorld to assets/CruxWorld.rbxm so
-- CRUX.rbxl opens with the full 3D world already visible in Roblox Studio Edit Mode.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

roblox.implementMethod("Instance", "WaitForChild", function(self: any, name: string)
	local child = self:FindFirstChild(name)
	if not child then
		error("WaitForChild missing child '" .. tostring(name) .. "' on " .. self:GetFullName())
	end
	return child
end)

local dm = roblox.Instance.new("DataModel")
local workspace = dm:GetService("Workspace")
local replicatedStorage = dm:GetService("ReplicatedStorage")

local sharedFolder = roblox.Instance.new("Folder")
sharedFolder.Name = "Shared"
sharedFolder.Parent = replicatedStorage

local configFolder = roblox.Instance.new("Folder")
configFolder.Name = "Config"
configFolder.Parent = sharedFolder

local function addModule(name: string, path: string, parent: any): any
	local ms = roblox.Instance.new("ModuleScript")
	ms.Name = name
	ms.Source = fs.readFile(path)
	ms.Parent = parent
	return ms
end

addModule("Stats", "src/shared/Config/Stats.luau", configFolder)
addModule("Mountains", "src/shared/Config/Mountains.luau", configFolder)
addModule("Gear", "src/shared/Config/Gear.luau", configFolder)
addModule("GymTiers", "src/shared/Config/GymTiers.luau", configFolder)
addModule("GymBuilder", "src/shared/GymBuilder.luau", sharedFolder)
local wallGenModule = addModule("WallGenerator", "src/shared/WallGenerator.luau", sharedFolder)

local moduleCache: { [any]: any } = {}
local function loadRbxModule(inst: any): any
	if moduleCache[inst] ~= nil then
		return moduleCache[inst]
	end
	local env = setmetatable({
		game = dm,
		workspace = workspace,
		script = inst,
		Instance = roblox.Instance,
		Vector3 = roblox.Vector3,
		Vector2 = roblox.Vector2,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		UDim2 = roblox.UDim2,
		UDim = roblox.UDim,
		Enum = roblox.Enum,
		BrickColor = roblox.BrickColor,
		Font = roblox.Font,
		NumberRange = roblox.NumberRange,
		NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		ColorSequence = roblox.ColorSequence,
		ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		require = function(target: any)
			return loadRbxModule(target)
		end,
	}, { __index = _G })

	local bytecode = luau.compile(inst.Source)
	local fn = luau.load(bytecode, {
		debugName = inst:GetFullName(),
		environment = env,
	})
	local result = fn()
	moduleCache[inst] = result
	return result
end

local WallGenerator = loadRbxModule(wallGenModule)
WallGenerator.buildWorld()

local cruxWorld = workspace:FindFirstChild("CruxWorld")
assert(cruxWorld ~= nil, "WallGenerator did not create Workspace.CruxWorld")

if not fs.isDir("assets") then
	fs.writeDir("assets")
end

local rbxmBytes = roblox.serializeModel({ cruxWorld })
fs.writeFile("assets/CruxWorld.rbxm", rbxmBytes)

local descendants = cruxWorld:GetDescendants()
print(string.format("[bakeWorld] Wrote assets/CruxWorld.rbxm (%d bytes, %d descendants)", #rbxmBytes, #descendants))
for _, child in ipairs(cruxWorld:GetChildren()) do
	print(string.format("  - %s (%s): %d descendants", child.Name, child.ClassName, #child:GetDescendants()))
end
