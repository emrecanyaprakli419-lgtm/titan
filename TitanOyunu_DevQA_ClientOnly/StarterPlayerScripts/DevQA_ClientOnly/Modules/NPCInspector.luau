--!strict
--[[
	DevQA_ClientOnly/Modules/NPCInspector.luau
	Client-Side Titan algılama, sınıflandırma (Normal/Shifter/Boss/Crawling/Limbless/Dead),
	AI durum izleme ve tarama maliyeti ölçümü.
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Types = require(Core:WaitForChild("Types"))
local GameAdapter = require(Core:WaitForChild("GameAdapter"))

type TitanSnapshot = Types.TitanSnapshot

local NPCInspector = {}

local lastSnapshots: { TitanSnapshot } = {}
local lastScanMs = 0

function NPCInspector.Scan(): { TitanSnapshot }
	local t0 = os.clock()
	local char = Players.LocalPlayer.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local refPos = if hrp then hrp.Position else nil

	local list: { TitanSnapshot } = {}
	for _, titan in ipairs(GameAdapter.GetTitans()) do
		local snap = GameAdapter.InspectTitan(titan, refPos)
		if snap then
			table.insert(list, snap)
		end
	end

	table.sort(list, function(a, b)
		if a.dead ~= b.dead then
			return not a.dead
		end
		return a.distance < b.distance
	end)

	lastSnapshots = list
	lastScanMs = (os.clock() - t0) * 1000
	return list
end

function NPCInspector.GetSnapshots(): { TitanSnapshot }
	return lastSnapshots
end

function NPCInspector.GetSummary()
	local active, attacking, charging, staggered, dead, insideSafe = 0, 0, 0, 0, 0, 0
	local classes: { [string]: number } = { Normal = 0, Shifter = 0, Boss = 0, Crawling = 0, Limbless = 0, Dead = 0 }

	for _, s in ipairs(lastSnapshots) do
		classes[s.titanClass] = (classes[s.titanClass] or 0) + 1
		if s.dead then
			dead += 1
		else
			active += 1
			if s.attackWindup or s.attackRecover then attacking += 1 end
			if s.charging then charging += 1 end
			if s.staggered then staggered += 1 end
			if s.inSafeZone then insideSafe += 1 end
		end
	end

	return {
		total = #lastSnapshots,
		active = active,
		attacking = attacking,
		charging = charging,
		staggered = staggered,
		dead = dead,
		insideSafeZone = insideSafe,
		classes = classes,
		scanMs = lastScanMs,
	}
end

return NPCInspector
