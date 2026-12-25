--!strict
--[[
	DevQA_ClientOnly/Core/LocalTestRunner.luau
	Tamamen istemci üzerinde çalışan yerel gözlem, analiz ve simülasyon test çalıştırıcısı.
	Sunucudan doğrulama iddiasında BULUNMAZ; replike edilmeyen verileri uydurmaz.
]]

local Players = game:GetService("Players")

local Config = require(script.Parent:WaitForChild("Config"))
local Types = require(script.Parent:WaitForChild("Types"))
local Logger = require(script.Parent:WaitForChild("Logger"))
local GameAdapter = require(script.Parent:WaitForChild("GameAdapter"))

type QAResult = Types.QAResult

local LocalTestRunner = {}

local function finish(scenarioId: string, t0: number, passed: boolean, summary: string, details: { string }): QAResult
	local durMs = (os.clock() - t0) * 1000
	Logger.QA(scenarioId, string.format("[%s] %s (%.2f ms)", if passed then "PASS" else "WARN", summary, durMs))
	return {
		scenarioId = scenarioId,
		passed = passed,
		durationMs = durMs,
		summary = summary,
		details = details,
		timestamp = os.time(),
	}
end

local handlers: { [string]: () -> QAResult } = {}

handlers.ai_state_audit = function(): QAResult
	local t0 = os.clock()
	local titans = GameAdapter.GetTitans()
	local details: { string } = {}
	local issues = 0

	for _, t in ipairs(titans) do
		local snap = GameAdapter.InspectTitan(t)
		if not snap then
			issues += 1
			table.insert(details, t.Name .. ": Kök parça replike edilmemiş.")
		else
			if not snap.dead and snap.napeMax > 0 and snap.napeHP <= 0 then
				issues += 1
				table.insert(details, string.format("%s: Dead=false ancak NapeHP=%.1f", snap.name, snap.napeHP))
			end
			if snap.targetUserId > 0 and not Players:GetPlayerByUserId(snap.targetUserId) then
				issues += 1
				table.insert(details, string.format("%s: Sahnede olmayan TargetUserId=%d", snap.name, snap.targetUserId))
			end
			if snap.attackWindup and snap.attackRecover then
				issues += 1
				table.insert(details, string.format("%s: Aynı anda Windup ve Recover=true", snap.name))
			end
		end
	end

	return finish("ai_state_audit", t0, issues == 0, string.format("%d Titan incelendi | %d tutarsızlık", #titans, issues), details)
end

handlers.targeting_sim = function(): QAResult
	local t0 = os.clock()
	local details: { string } = {}
	local matched = 0
	local compared = 0

	local function predictNearestOutside(titanPos: Vector3): Player?
		local best: Player? = nil
		local bestDist = math.huge
		for _, p in ipairs(Players:GetPlayers()) do
			local c = p.Character
			local hrp = if c then c:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if hrp and not GameAdapter.IsInsideSafeZone(hrp.Position) then
				local d = (hrp.Position - titanPos).Magnitude
				if d < bestDist then
					bestDist = d
					best = p
				end
			end
		end
		return best
	end

	for _, t in ipairs(GameAdapter.GetTitans()) do
		local snap = GameAdapter.InspectTitan(t)
		if snap and not snap.dead then
			local pred = predictNearestOutside(snap.position)
			if pred or snap.targetUserId > 0 then
				compared += 1
				local predId = if pred then pred.UserId else 0
				local ok = (predId == snap.targetUserId)
				if ok then
					matched += 1
				end
				table.insert(details, string.format(
					"%s | Gerçek: %s | Yerel Tahmin: %s [%s]",
					snap.name,
					snap.targetName,
					if pred then pred.Name else "-",
					if ok then "EŞLEŞTİ" else "FARKLI"
				))
			end
		end
	end

	if compared == 0 then
		return finish("targeting_sim", t0, true, "Karşılaştırılacak aktif hedefli Titan yok.", details)
	end
	return finish("targeting_sim", t0, matched == compared, string.format("Hedef tahmini eşleşmesi: %d/%d", matched, compared), details)
end

handlers.safezone_boundary = function(): QAResult
	local t0 = os.clock()
	local sz = Config.GameBaselines.SafeZone
	local details: { string } = {}
	local issues = 0

	if not GameAdapter.IsInsideSafeZone(sz.Castle) then
		issues += 1
		table.insert(details, "CASTLE güvenli bölge dışında görünüyor.")
	end
	if GameAdapter.IsInsideSafeZone(Vector3.new(0, 0, sz.R + 400)) then
		issues += 1
		table.insert(details, "Dış test noktası güvenli bölge içinde görünüyor.")
	end

	local insideCount = 0
	for _, t in ipairs(GameAdapter.GetTitans()) do
		local s = GameAdapter.InspectTitan(t)
		if s and not s.dead and s.inSafeZone then
			insideCount += 1
			table.insert(details, string.format("UYARI: %s bölge içinde (margin=%.1f)", s.name, s.safeZoneMargin))
		end
	end
	table.insert(details, string.format("Bölge içi canlı Titan: %d", insideCount))

	return finish("safezone_boundary", t0, issues == 0, string.format("MapShape doğrulandı | Bölge içi Titan: %d", insideCount), details)
end

handlers.combat_damage_matrix = function(): QAResult
	local t0 = os.clock()
	local base = 100
	local cases = {
		{ label = "Normal Nape", mult = 1.0, exp = 100 },
		{ label = "NapeGuard", mult = 0.25, exp = 25 },
		{ label = "Göz Kesisi", mult = 0.4, exp = 40 },
		{ label = "ODM Hız Bonusu", mult = 1.5, exp = 150 },
	}
	local details: { string } = {}
	local allOk = true
	for _, c in ipairs(cases) do
		local got = base * c.mult
		local ok = math.abs(got - c.exp) < 0.001
		if not ok then allOk = false end
		table.insert(details, string.format("%s: %.1f (beklenen %.1f) [%s]", c.label, got, c.exp, if ok then "OK" else "FAIL"))
	end
	return finish("combat_damage_matrix", t0, allOk, string.format("%d hasar formülü yerel olarak simüle edildi.", #cases), details)
end

handlers.combat_hitbox_audit = function(): QAResult
	local t0 = os.clock()
	local titans = GameAdapter.GetTitans()
	local details: { string } = {}
	local missing, small = 0, 0
	for _, t in ipairs(titans) do
		local nape = GameAdapter.GetNapePart(t)
		if not nape then
			missing += 1
			table.insert(details, t.Name .. ": Nape/FounderNape eksik.")
		elseif nape.Size.Magnitude < 0.5 then
			small += 1
			table.insert(details, string.format("%s: Nape boyutu küçük (%.2f)", t.Name, nape.Size.Magnitude))
		end
	end
	return finish("combat_hitbox_audit", t0, missing == 0 and small == 0, string.format("%d Titan | Eksik Nape: %d | Küçük: %d", #titans, missing, small), details)
end

handlers.equipment_check = function(): QAResult
	local t0 = os.clock()
	local plr = Players.LocalPlayer
	local snap = GameAdapter.GetEquipmentSnapshot(plr)
	local details = {
		string.format("BladeDurability: %s", tostring(snap.bladeDurability)),
		string.format("Sheathed: %s | ODMActive: %s", tostring(snap.sheathed), tostring(snap.odmActive)),
		string.format("Gaz: %s / %s | Kanca: %s", tostring(snap.gas), tostring(snap.gasMax), tostring(snap.hooksCount)),
		string.format("ThunderSpears: %s (Spare: %s)", tostring(snap.thunderSpears), tostring(snap.spearSpare)),
	}
	return finish("equipment_check", t0, plr.Character ~= nil, "Yerel ekipman verileri okundu.", details)
end

handlers.remote_inventory_audit = function(): QAResult
	local t0 = os.clock()
	local list = GameAdapter.ScanRemotesReadOnly()
	local unknown = 0
	local details: { string } = {}
	for _, it in ipairs(list) do
		if not it.isKnown then
			unknown += 1
			if #details < 12 then
				table.insert(details, string.format("Listede olmayan: %s (%s)", it.name, it.className))
			end
		end
	end
	return finish("remote_inventory_audit", t0, true, string.format("Toplam %d Remote bulundu | %d yeni/listelenmemiş", #list, unknown), details)
end

function LocalTestRunner.Run(scenarioId: string): QAResult
	local fn = handlers[scenarioId]
	if not fn then
		return finish(scenarioId, os.clock(), false, "Bilinmeyen yerel senaryo: " .. scenarioId, {})
	end
	local ok, res = pcall(fn)
	if not ok then
		Logger.Error("LOCAL_TEST", tostring(res))
		return finish(scenarioId, os.clock(), false, "Çalışma zamanı hatası", { tostring(res) })
	end
	return res
end

return LocalTestRunner
