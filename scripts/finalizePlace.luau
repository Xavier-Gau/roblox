--!strict
-- Post-processes CRUX.rbxl after `rojo build`:
--  * Guarantees Baseplate (top at Y=0) and BasecampSpawn (Y=0.5, Z=32) CFrames
--  * Creates & assigns Workspace.CurrentCamera overlooking Basecamp and all 3 mountains
--  * Verifies CruxWorld hierarchy and Script/LocalScript Source round-trip integrity

local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local PLACE_PATH = "CRUX.rbxl"

local rawBytes = fs.readFile(PLACE_PATH)
local dm = roblox.deserializePlace(rawBytes)

local workspace = dm:GetService("Workspace")
local serverInitBefore = dm:GetService("ServerScriptService"):FindFirstChild("Server"):FindFirstChild("Init")
local clientInitBefore = dm:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("Init")
assert(serverInitBefore and #serverInitBefore.Source > 0, "Missing Server.Init.Source before finalize")
assert(clientInitBefore and #clientInitBefore.Source > 0, "Missing Client.Init.Source before finalize")
local expectedServerLen = #serverInitBefore.Source
local expectedClientLen = #clientInitBefore.Source

local baseplate = workspace:FindFirstChild("Baseplate")
assert(baseplate, "Missing Workspace.Baseplate")
baseplate.CFrame = roblox.CFrame.new(0, -4, 0)

local spawnLoc = workspace:FindFirstChild("BasecampSpawn")
assert(spawnLoc, "Missing Workspace.BasecampSpawn")
spawnLoc.CFrame = roblox.CFrame.new(0, 0.5, 32)

local cruxWorld = workspace:FindFirstChild("CruxWorld")
assert(cruxWorld, "Missing Workspace.CruxWorld")
local requiredWorldChildren = {
	"Basecamp",
	"SummitBoard",
	"ClimbingGym",
	"TrainingYard",
	"GearShop",
	"Trails",
	"ScenicScenery",
	"Mountain_PebbleHill",
	"Mountain_GraniteRidge",
	"Mountain_PineCrag",
}
for _, childName in ipairs(requiredWorldChildren) do
	assert(cruxWorld:FindFirstChild(childName), "Missing CruxWorld child: " .. childName)
end

local lighting = dm:GetService("Lighting")
lighting.Technology = roblox.Enum.Technology.Future
assert(lighting:FindFirstChild("GymBloom"), "Missing Lighting.GymBloom")
assert(lighting:FindFirstChild("GymColorGrading"), "Missing Lighting.GymColorGrading")

local gymModel = cruxWorld:FindFirstChild("ClimbingGym")
for _, statName in ipairs({ "Reach", "Jump", "Grip", "Technique", "Endurance" }) do
	local st = gymModel:FindFirstChild("GymStation_" .. statName)
	assert(st, "Missing GymStation_" .. statName)
	assert(st:FindFirstChild("CameraAnchor"), "Missing CameraAnchor on " .. statName)
	assert(st:FindFirstChild("MountAnchor"), "Missing MountAnchor on " .. statName)
	assert(st:FindFirstChild("DismountAnchor"), "Missing DismountAnchor on " .. statName)
	assert(st:FindFirstChild("InteractiveNodes"), "Missing InteractiveNodes on " .. statName)
end

local worldDescCount = #cruxWorld:GetDescendants()
assert(worldDescCount > 300, string.format("CruxWorld descendant count too small: %d", worldDescCount))

-- Set Studio Edit-Mode camera overlooking Basecamp Plaza, Gym, Yard, Gear Shop, and all 3 mountains
local cam = workspace:FindFirstChild("Camera")
if not cam or cam.ClassName ~= "Camera" then
	cam = roblox.Instance.new("Camera")
	cam.Name = "Camera"
	cam.Parent = workspace
end
local camPos = roblox.Vector3.new(0, 68, 125)
local camTarget = roblox.Vector3.new(0, 24, -120)
cam.CFrame = roblox.CFrame.lookAt(camPos, camTarget)
cam.Focus = roblox.CFrame.new(camTarget)
cam.FieldOfView = 70
workspace.CurrentCamera = cam

local outBytes = roblox.serializePlace(dm)
fs.writeFile(PLACE_PATH, outBytes)

-- Re-deserialize to verify round-trip integrity (including Script/LocalScript Source!)
local checkDm = roblox.deserializePlace(fs.readFile(PLACE_PATH))
local checkServerInit = checkDm:GetService("ServerScriptService"):FindFirstChild("Server"):FindFirstChild("Init")
local checkClientInit = checkDm:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("Init")
assert(checkServerInit and #checkServerInit.Source == expectedServerLen, "Server.Init.Source altered during serializePlace!")
assert(checkClientInit and #checkClientInit.Source == expectedClientLen, "Client.Init.Source altered during serializePlace!")

local checkWs = checkDm:GetService("Workspace")
local checkBp = checkWs:FindFirstChild("Baseplate")
local checkSp = checkWs:FindFirstChild("BasecampSpawn")
local checkCam = checkWs.CurrentCamera
local checkWorld = checkWs:FindFirstChild("CruxWorld")

print(string.format("[finalizePlace] Wrote %s (%d bytes)", PLACE_PATH, #outBytes))
print("  Baseplate CFrame.Position:", checkBp.CFrame.Position)
print("  BasecampSpawn CFrame.Position:", checkSp.CFrame.Position)
print("  CurrentCamera:", if checkCam then checkCam:GetFullName() else "nil")
print("  CurrentCamera CFrame.Position:", if checkCam then checkCam.CFrame.Position else "nil")
print("  CruxWorld descendants:", if checkWorld then #checkWorld:GetDescendants() else 0)
print(string.format("  Server.Init.Source bytes: %d (OK)", #checkServerInit.Source))
print(string.format("  Client.Init.Source bytes: %d (OK)", #checkClientInit.Source))
