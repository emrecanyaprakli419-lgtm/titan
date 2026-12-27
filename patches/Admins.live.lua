-- Admins.live.lua
-- Replace the existing Common/Admins.lua ModuleScript with this code.
-- Live access is restricted to the configured Roblox username.
-- Studio access remains unchanged (all Studio testers are allowed).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ADMIN_USERNAME = "herseyburayakadarmis"

local cachedAdminUserId: number? = nil
local lookupAttempted = false

local Admins = {
	USERS = {},
}

local function getAdminUserId(): number?
	if lookupAttempted then
		return cachedAdminUserId
	end

	lookupAttempted = true

	local ok, result = pcall(function()
		return Players:GetUserIdFromNameAsync(ADMIN_USERNAME)
	end)

	if ok and typeof(result) == "number" then
		cachedAdminUserId = result
		Admins.USERS[result] = true
	else
		warn(("[Admins] Could not resolve admin username %q: %s"):format(
			ADMIN_USERNAME,
			tostring(result)
		))
	end

	return cachedAdminUserId
end

function Admins.check(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end

	-- This allowlist must be evaluated by the server.
	if not RunService:IsServer() or not player or not player:IsA("Player") then
		return false
	end

	local adminUserId = getAdminUserId()
	return adminUserId ~= nil and player.UserId == adminUserId
end

return Admins
