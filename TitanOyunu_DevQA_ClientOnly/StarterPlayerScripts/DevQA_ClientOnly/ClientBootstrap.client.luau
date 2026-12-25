--!strict
--[[
	DevQA_ClientOnly/ClientBootstrap.client.luau
	%100 Client-Side bağımsız başlatıcı.
	Hiçbir ServerScript, RemoteEvent veya RemoteFunction beklemez/oluşturmaz.
]]

local Core = script.Parent:WaitForChild("Core")
local Config = require(Core:WaitForChild("Config"))
local Logger = require(Core:WaitForChild("Logger"))

local Modules = script.Parent:WaitForChild("Modules")
local VisualDebugger = require(Modules:WaitForChild("VisualDebugger"))
local NPCInspector = require(Modules:WaitForChild("NPCInspector"))
local CombatQA = require(Modules:WaitForChild("CombatQA"))
local MovementInspector = require(Modules:WaitForChild("MovementInspector"))
local EquipmentQA = require(Modules:WaitForChild("EquipmentQA"))
local PerformanceMonitor = require(Modules:WaitForChild("PerformanceMonitor"))

local UI = script.Parent:WaitForChild("UI")
local DashboardApp = require(UI:WaitForChild("DashboardApp"))

Logger.StartErrorCapture()
PerformanceMonitor.Start()
CombatQA.Start()

local app = DashboardApp.Mount({
	visual = VisualDebugger,
	npc = NPCInspector,
	combat = CombatQA,
	movement = MovementInspector,
	equipment = EquipmentQA,
	performance = PerformanceMonitor,
})

Logger.Info("BOOT", string.format("%s v%s hazır (100%% Client-Side).", Config.FrameworkName, Config.Version))

-- Panel ve görselleştirme kapalıyken CPU tasarrufu için adaptif örnekleme aralığı
task.spawn(function()
	while true do
		local active = app.IsOpen() or VisualDebugger.IsEnabled()
		if active then
			NPCInspector.Scan()
			MovementInspector.Update()
			VisualDebugger.Update()
			app.Refresh()
		end
		task.wait(if active then Config.Telemetry.SampleInterval else Config.Telemetry.IdleSampleInterval)
	end
end)
