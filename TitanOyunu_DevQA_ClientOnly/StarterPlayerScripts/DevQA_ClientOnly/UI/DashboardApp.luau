--!strict
--[[
	DevQA_ClientOnly/UI/DashboardApp.luau
	%100 Client-Side, 10 sekmeli, mobil uyumlu geliştirici paneli.
	Sunucuya hiçbir istek göndermez.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Core = script.Parent.Parent:WaitForChild("Core")
local Config = require(Core:WaitForChild("Config"))
local Logger = require(Core:WaitForChild("Logger"))
local GameAdapter = require(Core:WaitForChild("GameAdapter"))
local LocalTestRunner = require(Core:WaitForChild("LocalTestRunner"))

local Theme = require(script.Parent:WaitForChild("Theme"))
local C = require(script.Parent:WaitForChild("Components"))
local P = Theme.Palette

local TABS = {
	{ id = "dashboard", label = "Dashboard" },
	{ id = "visual", label = "Visual Debugger" },
	{ id = "npc", label = "NPC Inspector" },
	{ id = "combat", label = "Combat QA" },
	{ id = "movement", label = "Movement" },
	{ id = "equipment", label = "Equipment" },
	{ id = "network", label = "Network (RO)" },
	{ id = "performance", label = "Performance" },
	{ id = "logs", label = "Logs" },
	{ id = "settings", label = "Settings" },
}

local DashboardApp = {}

export type Context = {
	visual: any,
	npc: any,
	combat: any,
	movement: any,
	equipment: any,
	performance: any,
}

function DashboardApp.Mount(ctx: Context)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "TitanQA_ClientOnly"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 95
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local fab = Instance.new("TextButton")
	fab.Name = "ToggleFAB"
	fab.AnchorPoint = Vector2.new(1, 0)
	fab.Position = UDim2.new(1, -14, 0, 62)
	fab.Size = UDim2.fromOffset(if Theme.IsMobile() then 66 else 92, 34)
	fab.BackgroundColor3 = P.Bg
	fab.BackgroundTransparency = 0.08
	fab.FontFace = Theme.FontBold
	fab.TextSize = 11
	fab.TextColor3 = P.Accent
	fab.Text = "QA CLIENT"
	fab.Parent = gui
	Theme.Corner(fab, 17)
	Theme.Stroke(fab, P.AccentDim, 1.5)

	local main = Instance.new("Frame")
	main.Name = "MainWindow"
	main.AnchorPoint = Vector2.new(0.5, 0.5)
	main.Position = UDim2.fromScale(0.5, 0.5)
	main.Size = if Theme.IsMobile() then UDim2.fromScale(0.95, 0.86) else UDim2.fromScale(0.76, 0.8)
	main.BackgroundColor3 = P.Bg
	main.BackgroundTransparency = 0.04
	main.BorderSizePixel = 0
	main.Visible = false
	main.Parent = gui
	Theme.Corner(main, 12)
	Theme.Stroke(main, P.Border, 1.5)

	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MinSize = Vector2.new(320, 360)
	sizeLimit.MaxSize = Vector2.new(980, 680)
	sizeLimit.Parent = main

	local topbar = Instance.new("Frame")
	topbar.Size = UDim2.new(1, 0, 0, 44)
	topbar.BackgroundColor3 = P.Panel
	topbar.BorderSizePixel = 0
	topbar.Parent = main
	Theme.Corner(topbar, 12)

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(14, 0)
	title.Size = UDim2.new(1, -60, 1, 0)
	title.FontFace = Theme.FontBold
	title.TextSize = 14
	title.TextColor3 = P.Accent
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = string.format("%s  •  v%s  [100%% LOCAL]", Config.FrameworkName, Config.Version)
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.Parent = topbar

	local closeBtn = Instance.new("TextButton")
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -10, 0.5, 0)
	closeBtn.Size = UDim2.fromOffset(30, 30)
	closeBtn.BackgroundColor3 = P.Card
	closeBtn.FontFace = Theme.FontBold
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = P.Text
	closeBtn.Text = "×"
	closeBtn.Parent = topbar
	Theme.Corner(closeBtn, 8)

	local tabBar = Instance.new("ScrollingFrame")
	tabBar.Position = UDim2.fromOffset(10, 50)
	tabBar.Size = UDim2.new(1, -20, 0, 36)
	tabBar.BackgroundTransparency = 1
	tabBar.BorderSizePixel = 0
	tabBar.ScrollingDirection = Enum.ScrollingDirection.X
	tabBar.ScrollBarThickness = 0
	tabBar.AutomaticCanvasSize = Enum.AutomaticSize.X
	tabBar.CanvasSize = UDim2.new(0, 0, 0, 0)
	tabBar.Parent = main

	local tl = Instance.new("UIListLayout")
	tl.FillDirection = Enum.FillDirection.Horizontal
	tl.Padding = UDim.new(0, 6)
	tl.SortOrder = Enum.SortOrder.LayoutOrder
	tl.Parent = tabBar

	local contentHost = Instance.new("Frame")
	contentHost.Position = UDim2.fromOffset(10, 92)
	contentHost.Size = UDim2.new(1, -20, 1, -102)
	contentHost.BackgroundTransparency = 1
	contentHost.Parent = main

	local pages: { [string]: ScrollingFrame } = {}
	local tabButtons: { [string]: TextButton } = {}
	local activeTab = "dashboard"

	local function selectTab(id: string)
		activeTab = id
		for tid, page in pairs(pages) do
			page.Visible = (tid == id)
		end
		for tid, btn in pairs(tabButtons) do
			local on = (tid == id)
			btn.BackgroundColor3 = if on then P.Accent else P.Card
			btn.TextColor3 = if on then P.Bg else P.TextMuted
		end
	end

	for i, def in ipairs(TABS) do
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = i
		btn.AutomaticSize = Enum.AutomaticSize.X
		btn.Size = UDim2.fromOffset(0, 32)
		btn.BackgroundColor3 = P.Card
		btn.BorderSizePixel = 0
		btn.FontFace = Theme.FontBold
		btn.TextSize = 11
		btn.TextColor3 = P.TextMuted
		btn.Text = def.label
		btn.Parent = tabBar
		Theme.Corner(btn, 8)
		Theme.Pad(btn, 10)
		btn.Activated:Connect(function() selectTab(def.id) end)
		tabButtons[def.id] = btn

		local page = Instance.new("ScrollingFrame")
		page.Name = "Page_" .. def.id
		page.Size = UDim2.fromScale(1, 1)
		page.BackgroundTransparency = 1
		page.BorderSizePixel = 0
		page.ScrollBarThickness = 4
		page.ScrollBarImageColor3 = P.AccentDim
		page.AutomaticCanvasSize = Enum.AutomaticSize.Y
		page.CanvasSize = UDim2.new(0, 0, 0, 0)
		page.Visible = false
		page.Parent = contentHost

		local pl = Instance.new("UIListLayout")
		pl.SortOrder = Enum.SortOrder.LayoutOrder
		pl.Padding = UDim.new(0, 8)
		pl.Parent = page
		Theme.Pad(page, 2)
		pages[def.id] = page
	end

	local function showLocalResult(scenarioId: string, out: TextLabel)
		local r = LocalTestRunner.Run(scenarioId)
		local lines = { string.format("[%s] %s (%.2f ms)", if r.passed then "PASS" else "WARN", r.summary, r.durationMs) }
		for _, d in ipairs(r.details) do
			table.insert(lines, " • " .. d)
		end
		out.Text = table.concat(lines, "\n")
		out.TextColor3 = if r.passed then P.Success else P.Warning
	end

	-- 1. DASHBOARD
	local pDash = pages.dashboard
	local dashCard = C.Card(pDash, "CANLI İSTEMCİ ÖZETİ", 1)
	local dg = C.MetricGrid(dashCard)
	local mFPS = C.MetricTile(dg, "FPS", "60", P.Success)
	local mPing = C.MetricTile(dg, "PING", "0 ms", P.Info)
	local mTitans = C.MetricTile(dg, "TİTAN NPC", "0", P.Accent)
	local mErrs = C.MetricTile(dg, "YEREL HATA", "0", P.Success)

	local quickCard = C.Card(pDash, "YEREL TEST PAKETİ (SUNUCU BAĞIMSIZ)", 2)
	local quickOut = C.MonoBox(quickCard, "Henüz test çalıştırılmadı.")
	C.Button(quickCard, "Tüm Yerel Testleri Çalıştır (7 Senaryo)", true, function()
		local passCount = 0
		local lines: { string } = {}
		for _, sc in ipairs(Config.LocalScenarios) do
			local r = LocalTestRunner.Run(sc.id)
			if r.passed then passCount += 1 end
			table.insert(lines, string.format("[%s] %s - %s", if r.passed then "PASS" else "WARN", sc.label, r.summary))
		end
		quickOut.Text = string.format("Sonuç: %d/%d PASS\n%s", passCount, #Config.LocalScenarios, table.concat(lines, "\n"))
		quickOut.TextColor3 = if passCount == #Config.LocalScenarios then P.Success else P.Warning
	end)

	-- 2. VISUAL DEBUGGER
	local pVis = pages.visual
	local visCard = C.Card(pVis, "GÖRSEL KATMANLAR (CHAMS & DEBUG)", 1)
	C.Toggle(visCard, "Visual Debugger Ana Şalter", ctx.visual.IsEnabled(), function(on)
		ctx.visual.SetEnabled(on)
	end)
	local curLayers = ctx.visual.GetLayers()
	for _, item in ipairs({
		{ "TitanHighlights", "Titan Highlight / Chams (Sınıf Renkli)" },
		{ "PlayerHighlights", "Oyuncu Highlight" },
		{ "InfoBillboards", "Bilgi Etiketi (Sınıf / Mesafe / HP / Hedef)" },
		{ "NapeHitboxes", "Nape (Zayıf Nokta) Hitbox" },
		{ "BodyHitboxes", "Gövde (Root) Hitbox" },
		{ "AttackRanges", "Saldırı Menzil Halkası" },
		{ "DetectRanges", "Algılama Menzil Halkası" },
		{ "TargetLines", "Hedef Çizgileri (TargetLines)" },
		{ "SafeZoneBoundary", "MapShape Güvenli Bölge Sınırları" },
	}) do
		C.Toggle(visCard, item[2], (curLayers :: any)[item[1]] == true, function(on)
			ctx.visual.SetLayer(item[1], on)
		end)
	end

	-- 3. NPC INSPECTOR
	local pNpc = pages.npc
	local npcStatsCard = C.Card(pNpc, "SINIFLANDIRMA & AI GÖZLEMİ", 1)
	local npcSummaryLabel = C.MonoBox(npcStatsCard, "Taranıyor...")
	local npcOut = C.MonoBox(npcStatsCard, "-")
	C.Button(npcStatsCard, "AI Durum Gözlemi", true, function() showLocalResult("ai_state_audit", npcOut) end)
	C.Button(npcStatsCard, "Hedefleme Algoritması Karşılaştırması", false, function() showLocalResult("targeting_sim", npcOut) end)
	C.Button(npcStatsCard, "Güvenli Bölge Sınır Testi", false, function() showLocalResult("safezone_boundary", npcOut) end)
	local npcListCard = C.Card(pNpc, "AKTİF TİTAN LİSTESİ", 2)
	local npcListLabel = C.MonoBox(npcListCard, "-")

	-- 4. COMBAT QA
	local pCombat = pages.combat
	local combatCard = C.Card(pCombat, "SAVAŞ & HITBOX GÖZLEMİ", 1)
	local combatOut = C.MonoBox(combatCard, "-")
	C.Button(combatCard, "En Yakın Nape Görüş/Mesafe Testi", true, function()
		local r = ctx.combat.CheckNearestNape()
		combatOut.Text = r.summary or r.reason or "-"
		combatOut.TextColor3 = if r.ok then P.Success else P.Warning
	end)
	C.Button(combatCard, "Hitbox & Nape Denetimi", false, function() showLocalResult("combat_hitbox_audit", combatOut) end)
	C.Button(combatCard, "Hasar Matrisi Simülasyonu", false, function() showLocalResult("combat_damage_matrix", combatOut) end)
	C.Button(combatCard, "Hasar Simülasyonu (100 | ODM Bonus)", false, function()
		local d = ctx.combat.SimulateDamage(100, true, false, false)
		combatOut.Text = string.format("Simüle Hasar: %.1f", d)
		combatOut.TextColor3 = P.Accent
	end)
	local combatLogCard = C.Card(pCombat, "OLAY KAYDI", 2)
	local combatLogLabel = C.MonoBox(combatLogCard, "Kayıt yok.")

	-- 5. MOVEMENT
	local pMove = pages.movement
	local moveCard = C.Card(pMove, "HAREKET & YEREL TELEPORT TESTİ", 1)
	local moveStats = C.MonoBox(moveCard, "-")
	local tpOut = C.MonoBox(moveCard, "Not: Yerel CFrame testleri canlı sunucuda anti-cheat/replikasyon tarafından düzeltilebilir.")
	C.Button(moveCard, "Yerel Offset Testi (+4 stud & Geri Dön)", true, function()
		task.spawn(function()
			local ok, msg = ctx.movement.LocalTeleportOffsetTest()
			tpOut.Text = (if ok then "PASS: " else "WARN: ") .. msg
			tpOut.TextColor3 = if ok then P.Success else P.Warning
		end)
	end)
	C.Button(moveCard, "Yerel Işınlan: CASTLE", false, function()
		local _, msg = ctx.movement.LocalTeleportPreset("CASTLE")
		tpOut.Text = msg
	end)
	C.Button(moveCard, "Yerel Işınlan: GATE", false, function()
		local _, msg = ctx.movement.LocalTeleportPreset("GATE")
		tpOut.Text = msg
	end)
	C.Button(moveCard, "Yerel Işınlan: Duvar Dışı Test", false, function()
		local _, msg = ctx.movement.LocalTeleportPreset("OUTSIDE_TEST")
		tpOut.Text = msg
	end)
	local anomCard = C.Card(pMove, "ANOMALİLER", 2)
	local anomLabel = C.MonoBox(anomCard, "Anomali yok.")
	C.Button(anomCard, "Peak & Anomali Sıfırla", false, function()
		ctx.movement.ResetPeak()
		ctx.movement.ClearAnomalies()
	end)

	-- 6. EQUIPMENT
	local pEq = pages.equipment
	local eqCard = C.Card(pEq, "EKİPMAN & KILIÇ DURUMU", 1)
	local eqLabel = C.MonoBox(eqCard, "-")
	local eqOut = C.MonoBox(eqCard, "-")
	C.Button(eqCard, "Ekipman Kontrol Testi", true, function() showLocalResult("equipment_check", eqOut) end)
	local eqHistCard = C.Card(pEq, "YENİLEME GEÇMİŞİ", 2)
	local eqHistLabel = C.MonoBox(eqHistCard, "Henüz yenileme gözlenmedi.")

	-- 7. NETWORK (SALT-OKUNUR)
	local pNet = pages.network
	local netInfo = C.Card(pNet, "SALT-OKUNUR REMOTE ENVANTERİ", 1)
	C.Label(netInfo, "Client-Side mimaride sunucu tarafı yetki doğrulaması ve diğer oyuncuların çağrıları gözlenemez; yalnızca ReplicatedStorage altındaki Remote envanteri salt-okunur taranır.", 11, P.TextMuted, false)
	local invLabel = C.MonoBox(netInfo, "Taramak için düğmeye basın.")
	C.Button(netInfo, "Remote Envanterini Tara", true, function()
		local list = GameAdapter.ScanRemotesReadOnly()
		local lines: { string } = {}
		for _, it in ipairs(list) do
			table.insert(lines, string.format("%s [%s] (%s)", it.name, it.className, if it.isKnown then "Bilinen" else "Yeni"))
		end
		invLabel.Text = string.format("Toplam %d Remote:\n%s", #list, table.concat(lines, "\n"))
	end)

	-- 8. PERFORMANCE
	local pPerf = pages.performance
	local perfCard = C.Card(pPerf, "PERFORMANS METRİKLERİ", 1)
	local pg = C.MetricGrid(perfCard)
	local pmFPS = C.MetricTile(pg, "FPS / MIN", "60 / 60", P.Success)
	local pmPing = C.MetricTile(pg, "PING", "0 ms", P.Info)
	local pmMem = C.MetricTile(pg, "CLIENT RAM", "0 MB", P.Accent)
	local pmScan = C.MetricTile(pg, "AI TARAMA", "0 ms", P.Security)
	local perfDetail = C.MonoBox(perfCard, "-")
	C.Button(perfCard, "Min FPS Sıfırla", false, function() ctx.performance.ResetMinFPS() end)

	-- 9. LOGS
	local pLogs = pages.logs
	local logFilter = "ALL"
	local logCard = C.Card(pLogs, "CANLI YEREL GÜNLÜK & HATA YAKALAYICI", 1)
	local filterRow = Instance.new("Frame")
	filterRow.BackgroundTransparency = 1
	filterRow.Size = UDim2.new(1, 0, 0, 32)
	filterRow.Parent = logCard
	local fl = Instance.new("UIListLayout")
	fl.FillDirection = Enum.FillDirection.Horizontal
	fl.Padding = UDim.new(0, 6)
	fl.Parent = filterRow

	for _, lvl in ipairs({ "ALL", "INFO", "WARN", "ERROR", "EVENT", "QA" }) do
		local fb = Instance.new("TextButton")
		fb.AutomaticSize = Enum.AutomaticSize.X
		fb.Size = UDim2.fromOffset(0, 28)
		fb.BackgroundColor3 = P.Panel
		fb.FontFace = Theme.FontBold
		fb.TextSize = 10
		fb.TextColor3 = P.Text
		fb.Text = lvl
		fb.Parent = filterRow
		Theme.Corner(fb, 6)
		Theme.Pad(fb, 8)
		fb.Activated:Connect(function() logFilter = lvl end)
	end
	local logText = C.MonoBox(logCard, "Günlük boş.")
	C.Button(logCard, "Günlüğü Temizle", false, function() Logger.Clear() end)

	-- 10. SETTINGS
	local pSet = pages.settings
	local setCard = C.Card(pSet, "AYARLAR & BİLGİ", 1)
	local autoVisual = false
	C.Toggle(setCard, "Panel açılınca Visual Debugger otomatik açılsın", autoVisual, function(on) autoVisual = on end)
	C.Label(setCard, "Mod: %100 Client-Side (Zero Server / Zero Remote)", 11, P.Success, true)
	C.Label(setCard, "PC/Studio Kısayol: F8  |  Mobil: Sağ üst QA CLIENT düğmesi", 11, P.TextMuted, false)
	C.Button(setCard, "Tüm Görsel Katmanları Temizle", false, function() ctx.visual.ClearAll() end)

	local function setOpen(open: boolean)
		main.Visible = open
		if open and autoVisual then
			ctx.visual.SetEnabled(true)
		end
	end
	fab.Activated:Connect(function() setOpen(not main.Visible) end)
	closeBtn.Activated:Connect(function() setOpen(false) end)
	UserInputService.InputBegan:Connect(function(input, gpe)
		if not gpe and input.KeyCode == Config.ToggleKey then
			setOpen(not main.Visible)
		end
	end)

	selectTab("dashboard")

	local function refreshUI()
		if not main.Visible then return end
		local npcSum = ctx.npc.GetSummary()
		local perf = ctx.performance.GetMetrics(npcSum.total, npcSum.scanMs)
		local move = ctx.movement.GetData()

		if activeTab == "dashboard" then
			mFPS.Text = string.format("%.0f", perf.fps)
			mFPS.TextColor3 = if perf.fps >= 45 then P.Success elseif perf.fps >= 25 then P.Warning else P.Danger
			mPing.Text = string.format("%.0f ms", perf.pingMs)
			mTitans.Text = string.format("%d (%d aktif)", npcSum.total, npcSum.active)
			local ec = Logger.GetErrorCount()
			mErrs.Text = tostring(ec)
			mErrs.TextColor3 = if ec == 0 then P.Success else P.Danger
		elseif activeTab == "npc" then
			local cl = npcSum.classes
			npcSummaryLabel.Text = string.format(
				"Toplam:%d | Aktif:%d | Saldırıda:%d | Charge:%d | Stagger:%d | Bölge İçi:%d\nSınıflar -> Normal:%d Shifter:%d Boss:%d Crawling:%d Limbless:%d Dead:%d",
				npcSum.total, npcSum.active, npcSum.attacking, npcSum.charging, npcSum.staggered, npcSum.insideSafeZone,
				cl.Normal or 0, cl.Shifter or 0, cl.Boss or 0, cl.Crawling or 0, cl.Limbless or 0, cl.Dead or 0
			)
			local lines: { string } = {}
			local snaps = ctx.npc.GetSnapshots()
			for i = 1, math.min(20, #snaps) do
				local s = snaps[i]
				table.insert(lines, string.format(
					"[%s] %s | %.0fm | HP %d/%d | %s (%s) | Hedef:%s | SZ:%.0f",
					s.titanClass, s.name, s.distance, math.floor(s.napeHP), math.floor(s.napeMax), s.action, s.attackType, s.targetName, s.safeZoneMargin
				))
			end
			npcListLabel.Text = if #lines > 0 then table.concat(lines, "\n") else "Sahada 'Titan' etiketli NPC yok."
		elseif activeTab == "combat" then
			local evs = ctx.combat.GetEvents(15)
			local lines: { string } = {}
			for i = #evs, 1, -1 do
				table.insert(lines, string.format("[%s] %s: %s", evs[i].kind, evs[i].actor, evs[i].detail))
			end
			combatLogLabel.Text = if #lines > 0 then table.concat(lines, "\n") else "Kayıt yok."
		elseif activeTab == "movement" then
			moveStats.Text = string.format(
				"Konum: (%.1f, %.1f, %.1f)\nHız: %.1f | Yatay: %.1f | Dikey: %.1f | Peak: %.1f\nState: %s | ODM: %s | Gaz: %.0f/%.0f | Kanca: %d | Aksiyon: %s\nGüvenli Bölge: %s (margin=%.1f)",
				move.position.X, move.position.Y, move.position.Z,
				move.speed, move.horizontalSpeed, move.verticalSpeed, move.peakSpeed,
				move.humanoidState, tostring(move.odmActive), move.gas, move.gasMax, move.hooksCount, move.odmAction,
				if move.inSafeZone then "İÇERİDE" else "DIŞARIDA", move.safeZoneMargin
			)
			local an = ctx.movement.GetAnomalies()
			anomLabel.Text = if #an > 0 then table.concat(an, "\n") else "Anomali yok."
		elseif activeTab == "equipment" then
			local eq = ctx.equipment.GetSnapshot()
			eqLabel.Text = string.format(
				"BladeDurability: %s\nSheathed: %s | ReverseGrip: %s\nODMActive: %s | NoGear: %s\nThunderSpears: %s (L:%s R:%s Spare:%s)\nFlareUsed: %s | FireBladesAllowed: %s",
				tostring(eq.bladeDurability), tostring(eq.sheathed), tostring(eq.reverseGrip),
				tostring(eq.odmActive), tostring(eq.noGear),
				tostring(eq.thunderSpears), tostring(eq.spearLeft), tostring(eq.spearRight), tostring(eq.spearSpare),
				tostring(eq.flareUsed), tostring(eq.fireBladesAllowed)
			)
			local h = ctx.equipment.GetReloadHistory()
			eqHistLabel.Text = if #h > 0 then table.concat(h, "\n") else "Henüz yenileme gözlenmedi."
		elseif activeTab == "performance" then
			pmFPS.Text = string.format("%.0f / %.0f", perf.fps, perf.minFps)
			pmPing.Text = string.format("%.0f ms", perf.pingMs)
			pmMem.Text = string.format("%.1f MB", perf.memoryMB)
			pmScan.Text = string.format("%.2f ms", perf.aiScanMs)
			perfDetail.Text = string.format("Karakter Parça: %d | Titan: %d | Yerel Hata: %d", perf.characterParts, perf.titanCount, Logger.GetErrorCount())
		elseif activeTab == "logs" then
			local list = Logger.GetEntries(80)
			local lines: { string } = {}
			for i = #list, 1, -1 do
				local e = list[i]
				if logFilter == "ALL" or e.level == logFilter then
					table.insert(lines, string.format("[%s][%s][%s] %s", e.timeText, e.level, e.category, e.message))
				end
			end
			logText.Text = if #lines > 0 then table.concat(lines, "\n") else "Filtreye uyan kayıt yok."
		end
	end

	return {
		Gui = gui,
		Refresh = refreshUI,
		SetOpen = setOpen,
		IsOpen = function() return main.Visible end,
	}
end

return DashboardApp
