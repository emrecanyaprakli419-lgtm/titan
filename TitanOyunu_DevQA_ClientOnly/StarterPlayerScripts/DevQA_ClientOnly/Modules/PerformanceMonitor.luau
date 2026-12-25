--!strict
--[[
	DevQA_ClientOnly/Modules/PerformanceMonitor.luau
	Client-Side FPS, Ping, Bellek, karakter parça sayısı ve AI tarama maliyeti ölçer.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local PerformanceMonitor = {}

local localPlayer = Players.LocalPlayer
local samples: { number } = {}
local maxSamples = 60
local conn: RBXScriptConnection? = nil
local fps = 60
local minFps = 60

function PerformanceMonitor.Start()
	if conn then return end
	conn = RunService.Heartbeat:Connect(function(dt)
		table.insert(samples, dt)
		if #samples > maxSamples then
			table.remove(samples, 1)
		end
		local total = 0
		for _, t in ipairs(samples) do total += t end
		if total > 0 then
			fps = #samples / total
			if fps < minFps then minFps = fps end
		end
	end)
end

function PerformanceMonitor.Stop()
	if conn then
		conn:Disconnect()
		conn = nil
	end
end

function PerformanceMonitor.ResetMinFPS()
	minFps = fps
end

function PerformanceMonitor.GetMetrics(titanCount: number, aiScanMs: number)
	local pingMs = 0
	pcall(function() pingMs = localPlayer:GetNetworkPing() * 1000 end)
	local memMB = 0
	pcall(function() memMB = Stats:GetTotalMemoryUsageMb() end)
	local char = localPlayer.Character
	local parts = 0
	if char then
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") then parts += 1 end
		end
	end
	return {
		fps = fps,
		minFps = minFps,
		pingMs = pingMs,
		memoryMB = memMB,
		characterParts = parts,
		titanCount = titanCount,
		aiScanMs = aiScanMs,
	}
end

return PerformanceMonitor
