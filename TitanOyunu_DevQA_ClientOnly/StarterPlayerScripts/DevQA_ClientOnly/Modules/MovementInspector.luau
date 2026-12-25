--!strict
--[[
	DevQA_ClientOnly/Modules/MovementInspector.luau
	Yerel konum, hız, ODMShared durumu, anomali tespiti, güvenli bölge geçiş takibi
	ve istemci tarafı teleport testi (not: canlı sunucuda anti-cheat/replikasyon düzeltme yapabilir).
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Config = require(Core:WaitForChild("Config"))
local Logger = require(Core:WaitForChild("Logger"))
local GameAdapter = require(Core:WaitForChild("GameAdapter"))

local MovementInspector = {}

local localPlayer = Players.LocalPlayer
local lastPos: Vector3? = nil
local lastTime = os.clock()
local lastSafeState: boolean? = nil
local peakSpeed = 0
local anomalies: { string } = {}

local current = {
	position = Vector3.zero,
	speed = 0,
	horizontalSpeed = 0,
	verticalSpeed = 0,
	peakSpeed = 0,
	inSafeZone = true,
	safeZoneMargin = 0,
	odmActive = false,
	gas = 0,
	gasMax = 100,
	odmAction = "-",
	hooksCount = 0,
	humanoidState = "-",
}

local function addAnomaly(msg: string)
	table.insert(anomalies, string.format("[%s] %s", os.date("!%H:%M:%S"), msg))
	while #anomalies > Config.Telemetry.MaxMovementAnomalies do
		table.remove(anomalies, 1)
	end
	Logger.Warn("MOVEMENT", msg)
end

function MovementInspector.Update()
	local char = localPlayer.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not hrp then return end

	local now = os.clock()
	local dt = math.max(0.016, now - lastTime)
	local pos = hrp.Position
	local vel = hrp.AssemblyLinearVelocity
	local spd = vel.Magnitude
	local hSpd = Vector3.new(vel.X, 0, vel.Z).Magnitude

	if pos.X ~= pos.X or vel.X ~= vel.X then
		addAnomaly("NaN konum/hız algılandı!")
	end
	if spd > peakSpeed then peakSpeed = spd end
	if spd > Config.GameBaselines.SpeedAnomalyThreshold then
		addAnomaly(string.format("Yüksek hız: %.1f stud/sn", spd))
	end
	if lastPos and (pos - lastPos).Magnitude > Config.GameBaselines.TeleportDetectDistance and dt < 0.6 then
		addAnomaly(string.format("Ani sıçrama: %.1f stud / %.2fs", (pos - lastPos).Magnitude, dt))
	end

	local margin = GameAdapter.SafeZoneMargin(pos)
	local inSafe = margin >= 0
	if lastSafeState ~= nil and lastSafeState ~= inSafe then
		Logger.Event("SAFEZONE", if inSafe then "Güvenli bölgeye GİRİLDİ" else "Güvenli bölgeden ÇIKILDI")
	end
	lastSafeState = inSafe

	local odm = GameAdapter.GetODMShared()
	local st = if odm and type(odm.state) == "table" then odm.state else nil

	current = {
		position = pos,
		speed = spd,
		horizontalSpeed = hSpd,
		verticalSpeed = vel.Y,
		peakSpeed = peakSpeed,
		inSafeZone = inSafe,
		safeZoneMargin = margin,
		odmActive = (if char then char:GetAttribute("ODMActive") == true else false) or (st ~= nil and st.odm == true),
		gas = if st and type(st.gas) == "number" then st.gas else 0,
		gasMax = if st and type(st.gasMax) == "number" then st.gasMax else 100,
		odmAction = if st and st.action then tostring(st.action) else "-",
		hooksCount = if st and type(st.hooks) == "table" then #st.hooks else 0,
		humanoidState = if hum then hum:GetState().Name else "-",
	}

	lastPos = pos
	lastTime = now
end

function MovementInspector.LocalTeleportOffsetTest(): (boolean, string)
	local char = localPlayer.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if not hrp then
		return false, "HumanoidRootPart bulunamadı."
	end
	local origin = hrp.CFrame
	hrp.CFrame = origin + Vector3.new(0, 4, 0)
	task.wait(0.05)
	local moved = (hrp.Position - origin.Position).Magnitude
	hrp.CFrame = origin
	task.wait(0.05)
	local err = (hrp.Position - origin.Position).Magnitude
	local msg = string.format("Yerel Teleport: offset=%.2f stud | geri dönüş sapma=%.2f stud", moved, err)
	Logger.QA("TELEPORT", msg)
	return moved >= 2.0 and err <= 6.0, msg
end

function MovementInspector.LocalTeleportPreset(presetKey: string): (boolean, string)
	local sz = Config.GameBaselines.SafeZone
	local map: { [string]: Vector3 } = {
		CASTLE = sz.Castle + Vector3.new(0, 10, 0),
		GATE = sz.Gate + Vector3.new(0, 10, 0),
		NORTH_GATE = sz.NorthGate + Vector3.new(0, 10, 0),
		OUTSIDE_TEST = Vector3.new(0, 12, sz.R + 200),
	}
	local target = map[presetKey]
	if not target then
		return false, "Geçersiz nokta."
	end
	local char = localPlayer.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if not hrp then
		return false, "Karakter yok."
	end
	hrp.CFrame = CFrame.new(target)
	Logger.Event("TELEPORT", "Yerel ışınlanma: " .. presetKey .. " (sunucu doğrulamasına tabidir)")
	return true, presetKey .. " (yerel CFrame uygulandı)"
end

function MovementInspector.GetData() return current end
function MovementInspector.GetAnomalies(): { string } return table.clone(anomalies) end
function MovementInspector.ResetPeak() peakSpeed = 0 end
function MovementInspector.ClearAnomalies() table.clear(anomalies) end

return MovementInspector
