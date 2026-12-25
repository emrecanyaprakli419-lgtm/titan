--!strict
--[[
	DevQA_ClientOnly/Modules/EquipmentQA.luau
	Client-Side ekipman ve kılıç durumu takip modülü.
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Config = require(Core:WaitForChild("Config"))
local Logger = require(Core:WaitForChild("Logger"))
local GameAdapter = require(Core:WaitForChild("GameAdapter"))

local EquipmentQA = {}

local localPlayer = Players.LocalPlayer
local reloadHistory: { string } = {}
local lastDur: number? = nil
local lastReloadAt: number? = nil

function EquipmentQA.GetSnapshot(): { [string]: any }
	local snap = GameAdapter.GetEquipmentSnapshot(localPlayer)
	local dur = tonumber(snap.bladeDurability)
	if lastDur ~= nil and dur ~= nil and dur > lastDur then
		local now = os.clock()
		local delta = if lastReloadAt then now - lastReloadAt else 0
		lastReloadAt = now
		local entry = string.format("[%s] Kılıç yenilendi: %.0f -> %.0f (aralık: %.2fs)", os.date("!%H:%M:%S"), lastDur, dur, delta)
		table.insert(reloadHistory, entry)
		while #reloadHistory > Config.Telemetry.MaxReloadHistory do
			table.remove(reloadHistory, 1)
		end
		Logger.QA("EQUIPMENT", entry)
	end
	lastDur = dur
	return snap
end

function EquipmentQA.GetReloadHistory(): { string } return table.clone(reloadHistory) end
function EquipmentQA.ClearHistory() table.clear(reloadHistory) end

return EquipmentQA
