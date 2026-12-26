--!strict
-- TITAN QA CLIENT-ONLY | Single-file build
-- Install as ONE LocalScript in StarterPlayer > StarterPlayerScripts.
-- All former ModuleScripts are statically bundled below; no loadstring/HttpGet is used.
-- Client-only observations and local simulations; not authoritative server validation.

--!strict
--[[
	DevQA_ClientOnly/Core/Types.luau
	%100 Client-Side tip tanımları.
]]

type LogLevel = "INFO" | "WARN" | "ERROR" | "EVENT" | "QA"

type LogEntry = {
	id: number,
	timestamp: number,
	timeText: string,
	level: LogLevel,
	category: string,
	message: string,
}

type QAResult = {
	scenarioId: string,
	passed: boolean,
	durationMs: number,
	summary: string,
	details: { string },
	timestamp: number,
}

type TitanClass = "Normal" | "Shifter" | "Boss" | "Crawling" | "Limbless" | "Dead"

type TitanSnapshot = {
	name: string,
	model: Model,
	titanClass: TitanClass,
	distance: number,
	position: Vector3,
	napeHP: number,
	napeMax: number,
	napeGuard: boolean,
	dead: boolean,
	action: string,
	attackType: string,
	attackWindup: boolean,
	attackRecover: boolean,
	charging: boolean,
	crawling: boolean,
	staggered: boolean,
	limbless: boolean,
	steaming: boolean,
	targetUserId: number,
	targetName: string,
	scale: number,
	shifterType: string,
	safeZoneMargin: number,
	inSafeZone: boolean,
	hasNapePart: boolean,
}

type CombatEvent = {
	timestamp: number,
	kind: string,
	actor: string,
	detail: string,
	value: number?,
}

type RemoteInventoryItem = {
	name: string,
	className: string,
	path: string,
	isKnown: boolean,
}

type VisualLayers = {
	TitanHighlights: boolean,
	PlayerHighlights: boolean,
	InfoBillboards: boolean,
	NapeHitboxes: boolean,
	BodyHitboxes: boolean,
	AttackRanges: boolean,
	DetectRanges: boolean,
	SafeZoneBoundary: boolean,
	TargetLines: boolean,
}


local M_Config
local M_Logger
local M_GameAdapter
local M_LocalTestRunner
local M_Theme
local M_Components
local M_NPCInspector
local M_PerformanceMonitor
local M_CombatQA
local M_AutoAttack
local M_EquipmentQA
local M_MovementInspector
local M_VisualDebugger
local M_DashboardApp

-- ===== Config =====
do
--!strict
--[[
	DevQA_ClientOnly/Core/Config.luau
	%100 Client-Side geliştirici paneli yapılandırması.
	ServerScript veya DevQARemotes bağımlılığı yoktur.
]]

local Config = {}

Config.Version = "2.1.0-client"
Config.FrameworkName = "TitanQA ClientOnly"
Config.ToggleKey = Enum.KeyCode.F8

-- Örnekleme ve bellek sınırları (mobil / düşük CPU için optimize)
Config.Telemetry = {
	SampleInterval = 0.25, -- sn (aktif UI yenileme aralığı)
	IdleSampleInterval = 0.75, -- sn (panel kapalıyken hafif tarama aralığı)
	MaxLogEntries = 350,
	MaxCombatEvents = 120,
	MaxMovementAnomalies = 80,
	MaxReloadHistory = 30,
	MaxErrorEntries = 100,
}

-- Mevcut oyun mekaniklerinden (ODMClient / ODMShared / TitanShared / MapShape) referans eşikler
Config.GameBaselines = {
	TitanTag = "Titan",
	VillagerTag = "Villager",
	RemotesFolder = "TitanRemotes",
	HookRange = 650,
	HookSpeed = 1300,
	MaxODMSpeed = 250,
	BoostSpeed = 190,
	PullSpeed = 120,
	DashCooldown = 0.5,
	SlashCooldown = 0.28,
	EatTime = 3.6,
	EscapeHits = 3,
	SpeedAnomalyThreshold = 340,
	TeleportDetectDistance = 95,
	SafeZone = {
		R = 1300,
		L = 520,
		T = 36,
		H = 178,
		EdgeX = 2048,
		ZMin = -1664,
		ZMax = 1792,
		Gate = Vector3.new(0, 0, 1300),
		NorthGate = Vector3.new(0, 0, -520),
		Castle = Vector3.new(0, 0, 100),
		CanalX = 520,
	},
	DefaultDetectRange = 220,
	DefaultAttackRange = 36,
}

-- Bilinen oyun Remote envanteri (yalnızca ReplicatedStorage salt-okunur taraması için referans)
Config.KnownGameRemotes = {
	"ODMHook", "ODMSlash", "ODMReload", "ODMFeedback", "ODMExpert",
	"TitanGrab", "TitanGrabResult", "TitanPlayerAttack",
	"ThunderSpear", "Flare", "CartCannon", "CartCannonAim",
	"ItemAction", "PassAction", "AdminAction", "ModAction", "ModMessage",
	"TitanGuardAdmin", "ShifterTransform", "AckermanMove", "FritzMove",
	"APG", "MapTravel", "ResetMe", "Rumbling", "Customize",
	"BloodlineRoll", "BloodlineRobuxRoll", "FamilyRoll", "FamilyRobuxRoll",
	"FamilySlot", "Progress", "SavePref", "Trade", "Tutorial",
	"BossAlert", "Knockback",
}

-- Visual Debugger varsayılan katmanları
Config.DefaultVisualLayers = {
	TitanHighlights = true,
	PlayerHighlights = false,
	InfoBillboards = true,
	NapeHitboxes = true,
	BodyHitboxes = false,
	AttackRanges = true,
	DetectRanges = false,
	SafeZoneBoundary = false,
	TargetLines = true,
}

-- Tamamen yerel (Client-Side) test senaryoları
Config.LocalScenarios = {
	{ id = "ai_state_audit", label = "AI Durum Gözlemi", desc = "Replike edilen Titan NPC attribute ve hedef tutarlılığını yerel inceler." },
	{ id = "targeting_sim", label = "Hedefleme Algoritması Testi", desc = "En yakın/dış-bölge oyuncu simülasyonunu mevcut TargetUserId ile karşılaştırır." },
	{ id = "safezone_boundary", label = "Güvenli Bölge Testi", desc = "MapShape.inside() sınır matematiğini ve bölge içi NPC'leri doğrular." },
	{ id = "combat_damage_matrix", label = "Hasar Matrisi Simülasyonu", desc = "Nape/göz/NapeGuard/ODM hız çarpanı formüllerini yerel test eder." },
	{ id = "combat_hitbox_audit", label = "Hitbox & Nape Denetimi", desc = "Sahnede replike edilen Titan Nape/gövde parçalarının varlık ve boyutunu inceler." },
	{ id = "equipment_check", label = "Ekipman & Kılıç Kontrolü", desc = "BladeDurability, Sheathed, ThunderSpears ve ODMShared.state tutarlılığını ölçer." },
	{ id = "remote_inventory_audit", label = "Remote Envanter Taraması", desc = "ReplicatedStorage altındaki RemoteEvent/RemoteFunction nesnelerini salt-okunur tarar." },
}

-- ModPanelClient ile uyumlu koyu tema renk paleti
Config.Palette = {
	Bg = Color3.fromRGB(16, 15, 18),
	Panel = Color3.fromRGB(24, 22, 27),
	Card = Color3.fromRGB(32, 29, 36),
	CardHover = Color3.fromRGB(42, 38, 48),
	Border = Color3.fromRGB(58, 53, 66),
	Accent = Color3.fromRGB(255, 205, 95),
	AccentDim = Color3.fromRGB(122, 95, 42),
	Text = Color3.fromRGB(242, 240, 245),
	TextMuted = Color3.fromRGB(162, 157, 172),
	Success = Color3.fromRGB(88, 214, 141),
	Warning = Color3.fromRGB(245, 176, 65),
	Danger = Color3.fromRGB(236, 112, 99),
	Info = Color3.fromRGB(93, 173, 226),
	Security = Color3.fromRGB(187, 143, 206),
}

M_Config = Config
end

-- ===== Logger =====
do
--!strict
--[[
	DevQA_ClientOnly/Core/Logger.luau
	Yerel ring-buffer günlüğü + LogService.MessageOut / ScriptContext.Error
	hata yakalayıcısı (tamamen istemci tarafı, sunucuya veri göndermez).
]]

local LogService = game:GetService("LogService")
local ScriptContext = game:GetService("ScriptContext")

local Config = M_Config



local Logger = {}

local entries: { LogEntry } = {}
local errorCount = 0
local nextId = 1
local connections: { RBXScriptConnection } = {}
local listeners: { (LogEntry) -> () } = {}

local function formatClock(ts: number): string
	local t = os.date("!*t", math.floor(ts))
	if type(t) == "table" then
		return string.format("%02d:%02d:%02d", t.hour, t.min, t.sec)
	end
	return "00:00:00"
end

function Logger.Log(level: LogLevel, category: string, message: string): LogEntry
	local now = os.time()
	local entry: LogEntry = {
		id = nextId,
		timestamp = now,
		timeText = formatClock(now),
		level = level,
		category = category,
		message = message,
	}
	nextId += 1
	if level == "ERROR" then
		errorCount += 1
	end

	table.insert(entries, entry)
	while #entries > Config.Telemetry.MaxLogEntries do
		table.remove(entries, 1)
	end

	for _, cb in ipairs(listeners) do
		task.spawn(cb, entry)
	end

	return entry
end

function Logger.Info(cat: string, msg: string): LogEntry return Logger.Log("INFO", cat, msg) end
function Logger.Warn(cat: string, msg: string): LogEntry return Logger.Log("WARN", cat, msg) end
function Logger.Error(cat: string, msg: string): LogEntry return Logger.Log("ERROR", cat, msg) end
function Logger.Event(cat: string, msg: string): LogEntry return Logger.Log("EVENT", cat, msg) end
function Logger.QA(cat: string, msg: string): LogEntry return Logger.Log("QA", cat, msg) end

function Logger.StartErrorCapture()
	if #connections > 0 then
		return
	end
	pcall(function()
		table.insert(connections, LogService.MessageOut:Connect(function(msg, msgType)
			if msgType == Enum.MessageType.MessageError then
				Logger.Log("ERROR", "CLIENT_ERR", string.sub(msg, 1, 240))
			elseif msgType == Enum.MessageType.MessageWarning then
				Logger.Log("WARN", "CLIENT_WARN", string.sub(msg, 1, 220))
			end
		end))
	end)
	pcall(function()
		table.insert(connections, ScriptContext.Error:Connect(function(msg, _trace, scriptInst)
			local src = if scriptInst then scriptInst.Name else "Unknown"
			Logger.Log("ERROR", "SCRIPT_ERR", string.format("%s: %s", src, string.sub(tostring(msg), 1, 220)))
		end))
	end)
end

function Logger.StopErrorCapture()
	for _, c in ipairs(connections) do
		c:Disconnect()
	end
	table.clear(connections)
end

function Logger.GetErrorCount(): number
	return errorCount
end

function Logger.GetEntries(limit: number?): { LogEntry }
	if not limit or limit >= #entries then
		return table.clone(entries)
	end
	local out: { LogEntry } = {}
	local startIdx = math.max(1, #entries - limit + 1)
	for i = startIdx, #entries do
		table.insert(out, entries[i])
	end
	return out
end

function Logger.Clear()
	table.clear(entries)
	errorCount = 0
end

function Logger.OnEntry(callback: (LogEntry) -> ()): () -> ()
	table.insert(listeners, callback)
	return function()
		local idx = table.find(listeners, callback)
		if idx then
			table.remove(listeners, idx)
		end
	end
end

M_Logger = Logger
end

-- ===== GameAdapter =====
do
--!strict
--[[
	DevQA_ClientOnly/Core/GameAdapter.luau
	[Güncelleme!] Titan oyunu için %100 Client-Side salt-okunur entegrasyon köprüsü.
	Mevcut oyun mekaniklerini DEĞİŞTİRMEZ; yalnızca replike edilen Attribute'ları,
	CollectionService etiketlerini ve ReplicatedStorage paylaşımlı modüllerini okur.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = M_Config



local GameAdapter = {}

local cachedMapShape: any = nil
local cachedODMShared: any = nil
local cachedTitanShared: any = nil

local function safeRequireChild(name: string): any
	local inst = ReplicatedStorage:FindFirstChild(name)
	if inst and inst:IsA("ModuleScript") then
		local ok, mod = pcall(require, inst)
		if ok then
			return mod
		end
	end
	return nil
end

function GameAdapter.GetMapShape(): any
	if cachedMapShape == nil then
		cachedMapShape = safeRequireChild("MapShape") or false
	end
	return if cachedMapShape == false then nil else cachedMapShape
end

function GameAdapter.GetODMShared(): any
	if cachedODMShared == nil then
		cachedODMShared = safeRequireChild("ODMShared") or false
	end
	return if cachedODMShared == false then nil else cachedODMShared
end

function GameAdapter.GetTitanShared(): any
	if cachedTitanShared == nil then
		cachedTitanShared = safeRequireChild("TitanShared") or false
	end
	return if cachedTitanShared == false then nil else cachedTitanShared
end

function GameAdapter.SafeZoneMargin(pos: Vector3): number
	local mapShape = GameAdapter.GetMapShape()
	if mapShape and type(mapShape.inside) == "function" then
		local ok, val = pcall(mapShape.inside, pos.X, pos.Z)
		if ok and type(val) == "number" then
			return val
		end
	end
	local sz = Config.GameBaselines.SafeZone
	if pos.Z > 0 then
		return sz.R - math.sqrt(pos.X * pos.X + pos.Z * pos.Z)
	end
	return math.min(sz.R - math.abs(pos.X), pos.Z + sz.L)
end

function GameAdapter.IsInsideSafeZone(pos: Vector3): boolean
	return GameAdapter.SafeZoneMargin(pos) >= 0
end

function GameAdapter.GetTitans(): { Model }
	local out: { Model } = {}
	local seen: { [Model]: boolean } = {}

	local function addModel(inst: Instance)
		local model: Model?
		if inst:IsA("Model") then
			model = inst
		else
			model = inst:FindFirstAncestorOfClass("Model") :: Model?
		end
		if model and model:IsDescendantOf(workspace) and not seen[model] then
			seen[model] = true
			table.insert(out, model)
		end
	end

	for _, inst in ipairs(CollectionService:GetTagged(Config.GameBaselines.TitanTag)) do
		addModel(inst)
	end

	-- Player transformations may not be registered with the Titan tag.
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		if character and character:GetAttribute("PlayerTitan") == true then
			addModel(character)
		end
	end
	return out
end

function GameAdapter.GetVillagers(): { Model }
	local out: { Model } = {}
	for _, inst in ipairs(CollectionService:GetTagged(Config.GameBaselines.VillagerTag)) do
		if inst:IsA("Model") and inst.Parent ~= nil then
			table.insert(out, inst)
		end
	end
	return out
end

function GameAdapter.GetTitanRoot(titan: Model): BasePart?
	local root = titan:FindFirstChild("HumanoidRootPart", true)
		or titan.PrimaryPart
		or titan:FindFirstChild("Torso", true)
		or titan:FindFirstChild("UpperTorso", true)
	if root and root:IsA("BasePart") then
		return root
	end
	return titan:FindFirstChildWhichIsA("BasePart", true) :: BasePart?
end

function GameAdapter.GetNapePart(titan: Model): BasePart?
	local direct = titan:FindFirstChild("Nape") or titan:FindFirstChild("FounderNape")
	if direct and direct:IsA("BasePart") then
		return direct
	end
	local deep = titan:FindFirstChild("Nape", true)
	if deep and deep:IsA("BasePart") then
		return deep
	end
	return nil
end

function GameAdapter.ClassifyTitan(titan: Model): TitanClass
	if titan:GetAttribute("Dead") == true then
		return "Dead"
	end
	if titan:GetAttribute("RodReiss") == true or tostring(titan:GetAttribute("BossName") or "") ~= "" then
		return "Boss"
	end
	if tostring(titan:GetAttribute("ShifterType") or "") ~= "" then
		return "Shifter"
	end
	if titan:GetAttribute("Limbless") == true then
		return "Limbless"
	end
	if titan:GetAttribute("Crawling") == true then
		return "Crawling"
	end
	return "Normal"
end

function GameAdapter.GetPlayerNameByUserId(userId: number): string
	if userId <= 0 then
		return "-"
	end
	local plr = Players:GetPlayerByUserId(userId)
	if plr then
		return plr.Name
	end
	return "UID:" .. tostring(userId)
end

function GameAdapter.InspectTitan(titan: Model, refPos: Vector3?): TitanSnapshot?
	local root = GameAdapter.GetTitanRoot(titan)
	if not root then
		return nil
	end
	local pos = root.Position
	local dist = if refPos then (pos - refPos).Magnitude else 0
	local now = workspace:GetServerTimeNow()
	local targetUid = tonumber(titan:GetAttribute("TargetUserId")) or 0
	local staggerUntil = tonumber(titan:GetAttribute("StaggerUntil")) or 0
	local margin = GameAdapter.SafeZoneMargin(pos)

	return {
		name = titan.Name,
		model = titan,
		titanClass = GameAdapter.ClassifyTitan(titan),
		distance = dist,
		position = pos,
		napeHP = tonumber(titan:GetAttribute("NapeHP")) or 0,
		napeMax = tonumber(titan:GetAttribute("NapeMax")) or 0,
		napeGuard = titan:GetAttribute("NapeGuard") == true,
		dead = titan:GetAttribute("Dead") == true,
		action = tostring(titan:GetAttribute("Action") or "Idle"),
		attackType = tostring(titan:GetAttribute("AttackType") or "-"),
		attackWindup = titan:GetAttribute("AttackWindup") == true,
		attackRecover = titan:GetAttribute("AttackRecover") == true,
		charging = titan:GetAttribute("Charging") == true,
		crawling = titan:GetAttribute("Crawling") == true,
		staggered = staggerUntil > now,
		limbless = titan:GetAttribute("Limbless") == true,
		steaming = titan:GetAttribute("Steaming") == true,
		targetUserId = targetUid,
		targetName = GameAdapter.GetPlayerNameByUserId(targetUid),
		scale = tonumber(titan:GetAttribute("Scale")) or 1,
		shifterType = tostring(titan:GetAttribute("ShifterType") or ""),
		safeZoneMargin = margin,
		inSafeZone = margin >= 0,
		hasNapePart = GameAdapter.GetNapePart(titan) ~= nil,
	}
end

function GameAdapter.GetEquipmentSnapshot(player: Player): { [string]: any }
	local char = player.Character
	local odmShared = GameAdapter.GetODMShared()
	local odmState = if odmShared and type(odmShared.state) == "table" then odmShared.state else nil

	local function attr(name: string, defaultVal: any): any
		local v = if char then char:GetAttribute(name) else nil
		if v == nil then
			v = player:GetAttribute(name)
		end
		return if v == nil then defaultVal else v
	end

	return {
		bladeDurability = attr("BladeDurability", nil),
		sheathed = attr("Sheathed", false) == true,
		reverseGrip = attr("ReverseGrip", false) == true,
		odmActive = attr("ODMActive", false) == true,
		noGear = attr("NoGear", false) == true,
		thunderSpears = attr("ThunderSpears", 0),
		spearLeft = attr("SpearLeft", false),
		spearRight = attr("SpearRight", false),
		spearSpare = attr("SpearSpare", 0),
		flareUsed = attr("FlareUsed", false) == true,
		grabbed = attr("Grabbed", false) == true,
		playerTitan = attr("PlayerTitan", false) == true,
		gas = if odmState then odmState.gas else nil,
		gasMax = if odmState then odmState.gasMax else nil,
		odmAction = if odmState then odmState.action else nil,
		hooksCount = if odmState and type(odmState.hooks) == "table" then #odmState.hooks else 0,
		fireBladesAllowed = attr("FireBladesAllowed", false) == true,
		noCooldown = attr("NoCooldown", false) == true,
	}
end

function GameAdapter.ScanRemotesReadOnly(): { RemoteInventoryItem }
	local known: { [string]: boolean } = {}
	for _, n in ipairs(Config.KnownGameRemotes) do
		known[n] = true
	end

	local out: { RemoteInventoryItem } = {}
	local seen: { [string]: boolean } = {}

	local function scan(container: Instance)
		for _, inst in ipairs(container:GetDescendants()) do
			if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent") then
				local path = inst:GetFullName()
				if not seen[path] then
					seen[path] = true
					table.insert(out, {
						name = inst.Name,
						className = inst.ClassName,
						path = path,
						isKnown = known[inst.Name] == true,
					})
				end
			end
		end
	end

	local tr = ReplicatedStorage:FindFirstChild(Config.GameBaselines.RemotesFolder)
	if tr then
		scan(tr)
	end
	scan(ReplicatedStorage)

	table.sort(out, function(a, b)
		return a.name < b.name
	end)
	return out
end

M_GameAdapter = GameAdapter
end

-- ===== LocalTestRunner =====
do
--!strict
--[[
	DevQA_ClientOnly/Core/LocalTestRunner.luau
	Tamamen istemci üzerinde çalışan yerel gözlem, analiz ve simülasyon test çalıştırıcısı.
	Sunucudan doğrulama iddiasında BULUNMAZ; replike edilmeyen verileri uydurmaz.
]]

local Players = game:GetService("Players")

local Config = M_Config

local Logger = M_Logger
local GameAdapter = M_GameAdapter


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

M_LocalTestRunner = LocalTestRunner
end

-- ===== Theme =====
do
--!strict
--[[
	DevQA_ClientOnly/UI/Theme.luau
]]

local UserInputService = game:GetService("UserInputService")
local Config = M_Config

local Theme = {}

Theme.Palette = Config.Palette
Theme.FontRegular = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
Theme.FontBold = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
Theme.FontMono = Enum.Font.Code

function Theme.IsMobile(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

function Theme.TouchHeight(): number
	return if Theme.IsMobile() then 42 else 34
end

function Theme.Corner(parent: Instance, radius: number?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = parent
	return c
end

function Theme.Stroke(parent: Instance, color: Color3?, thickness: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color or Theme.Palette.Border
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

function Theme.Pad(parent: Instance, pad: number): UIPadding
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, pad)
	p.PaddingBottom = UDim.new(0, pad)
	p.PaddingLeft = UDim.new(0, pad)
	p.PaddingRight = UDim.new(0, pad)
	p.Parent = parent
	return p
end

M_Theme = Theme
end

-- ===== Components =====
do
--!strict
--[[
	DevQA_ClientOnly/UI/Components.luau
]]

local Theme = M_Theme

local Components = {}
local P = Theme.Palette

function Components.Label(parent: Instance, text: string, size: number?, color: Color3?, bold: boolean?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextSize = size or 13
	lbl.TextColor3 = color or P.Text
	lbl.FontFace = if bold then Theme.FontBold else Theme.FontRegular
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.TextWrapped = true
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.Size = UDim2.new(1, 0, 0, 0)
	lbl.Parent = parent
	return lbl
end

function Components.Card(parent: Instance, title: string?, order: number?): Frame
	local card = Instance.new("Frame")
	card.BackgroundColor3 = P.Card
	card.BorderSizePixel = 0
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.Size = UDim2.new(1, 0, 0, 0)
	card.LayoutOrder = order or 0
	card.Parent = parent
	Theme.Corner(card, 10)
	Theme.Stroke(card, P.Border, 1)
	Theme.Pad(card, 10)

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 6)
	layout.Parent = card

	if title and #title > 0 then
		local t = Components.Label(card, title, 12, P.Accent, true)
		t.LayoutOrder = 0
	end
	return card
end

function Components.Button(parent: Instance, text: string, accent: boolean?, onClick: (() -> ())?): TextButton
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, Theme.TouchHeight())
	btn.BackgroundColor3 = if accent then P.Accent else P.Panel
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = true
	btn.FontFace = Theme.FontBold
	btn.TextSize = 12
	btn.TextColor3 = if accent then P.Bg else P.Text
	btn.Text = text
	btn.Parent = parent
	Theme.Corner(btn, 8)
	if not accent then
		Theme.Stroke(btn, P.Border, 1)
	end
	if onClick then
		btn.Activated:Connect(onClick)
	end
	return btn
end

function Components.Toggle(parent: Instance, label: string, initial: boolean, onChange: (boolean) -> ()): Frame
	local state = initial
	local row = Instance.new("Frame")
	row.BackgroundColor3 = P.Panel
	row.BorderSizePixel = 0
	row.Size = UDim2.new(1, 0, 0, Theme.TouchHeight())
	row.Parent = parent
	Theme.Corner(row, 8)
	Theme.Pad(row, 8)

	local txt = Instance.new("TextLabel")
	txt.BackgroundTransparency = 1
	txt.Size = UDim2.new(1, -68, 1, 0)
	txt.FontFace = Theme.FontRegular
	txt.TextSize = 12
	txt.TextColor3 = P.Text
	txt.TextXAlignment = Enum.TextXAlignment.Left
	txt.Text = label
	txt.Parent = row

	local pill = Instance.new("TextButton")
	pill.AnchorPoint = Vector2.new(1, 0.5)
	pill.Position = UDim2.new(1, 0, 0.5, 0)
	pill.Size = UDim2.fromOffset(56, 24)
	pill.BorderSizePixel = 0
	pill.FontFace = Theme.FontBold
	pill.TextSize = 11
	pill.Parent = row
	Theme.Corner(pill, 12)

	local function refresh()
		pill.BackgroundColor3 = if state then P.Accent else P.CardHover
		pill.TextColor3 = if state then P.Bg else P.TextMuted
		pill.Text = if state then "AÇIK" else "KAPALI"
	end
	refresh()

	pill.Activated:Connect(function()
		state = not state
		refresh()
		onChange(state)
	end)
	return row
end

function Components.MetricGrid(parent: Instance): Frame
	local grid = Instance.new("Frame")
	grid.BackgroundTransparency = 1
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.Size = UDim2.new(1, 0, 0, 0)
	grid.Parent = parent
	local gl = Instance.new("UIGridLayout")
	gl.CellSize = UDim2.new(0.5, -4, 0, 56)
	gl.CellPadding = UDim2.fromOffset(8, 8)
	gl.SortOrder = Enum.SortOrder.LayoutOrder
	gl.Parent = grid
	return grid
end

function Components.MetricTile(parent: Instance, title: string, value: string, color: Color3?): TextLabel
	local tile = Instance.new("Frame")
	tile.BackgroundColor3 = P.Panel
	tile.BorderSizePixel = 0
	tile.Parent = parent
	Theme.Corner(tile, 8)
	Theme.Stroke(tile, P.Border, 1)
	Theme.Pad(tile, 8)

	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.new(1, 0, 0, 14)
	t.FontFace = Theme.FontRegular
	t.TextSize = 10
	t.TextColor3 = P.TextMuted
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Text = title
	t.Parent = tile

	local v = Instance.new("TextLabel")
	v.BackgroundTransparency = 1
	v.Position = UDim2.fromOffset(0, 16)
	v.Size = UDim2.new(1, 0, 0, 24)
	v.FontFace = Theme.FontBold
	v.TextSize = 16
	v.TextColor3 = color or P.Text
	v.TextXAlignment = Enum.TextXAlignment.Left
	v.TextTruncate = Enum.TextTruncate.AtEnd
	v.Text = value
	v.Parent = tile
	return v
end

function Components.MonoBox(parent: Instance, initialText: string?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundColor3 = P.Bg
	lbl.BorderSizePixel = 0
	lbl.Size = UDim2.new(1, 0, 0, 0)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.Font = Theme.FontMono
	lbl.TextSize = 11
	lbl.TextColor3 = P.Text
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextYAlignment = Enum.TextYAlignment.Top
	lbl.TextWrapped = true
	lbl.RichText = false
	lbl.Text = initialText or "-"
	lbl.Parent = parent
	Theme.Corner(lbl, 6)
	Theme.Pad(lbl, 8)
	return lbl
end

M_Components = Components
end

-- ===== NPCInspector =====
do
--!strict
--[[
	DevQA_ClientOnly/Modules/NPCInspector.luau
	Client-Side Titan algılama, sınıflandırma (Normal/Shifter/Boss/Crawling/Limbless/Dead),
	AI durum izleme ve tarama maliyeti ölçümü.
]]

local Players = game:GetService("Players")



local GameAdapter = M_GameAdapter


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

M_NPCInspector = NPCInspector
end

-- ===== PerformanceMonitor =====
do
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

M_PerformanceMonitor = PerformanceMonitor
end

-- ===== CombatQA =====
do
--!strict
--[[
	DevQA_ClientOnly/Modules/CombatQA.luau
	Client-Side savaş olayı kaydedicisi, Nape (zayıf nokta) raycast görüş testi
	ve yerel hasar hesaplama simülasyonu.
]]

local Players = game:GetService("Players")


local Config = M_Config

local Logger = M_Logger
local GameAdapter = M_GameAdapter


local CombatQA = {}

local events: { CombatEvent } = {}
local connections: { RBXScriptConnection } = {}
local localPlayer = Players.LocalPlayer

function CombatQA.RecordEvent(kind: string, actor: string, detail: string, value: number?)
	table.insert(events, {
		timestamp = os.time(),
		kind = kind,
		actor = actor,
		detail = detail,
		value = value,
	})
	while #events > Config.Telemetry.MaxCombatEvents do
		table.remove(events, 1)
	end
end

function CombatQA.GetEvents(limit: number?): { CombatEvent }
	local n = limit or 40
	local out: { CombatEvent } = {}
	local startIdx = math.max(1, #events - n + 1)
	for i = startIdx, #events do
		table.insert(out, events[i])
	end
	return out
end

function CombatQA.Clear()
	table.clear(events)
end

function CombatQA.CheckNearestNape(): { [string]: any }
	local char = localPlayer.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if not hrp then
		return { ok = false, reason = "Karakter yok" }
	end

	local bestTitan: Model? = nil
	local bestNape: BasePart? = nil
	local bestDist = math.huge

	for _, t in ipairs(GameAdapter.GetTitans()) do
		if t:GetAttribute("Dead") == true then continue end
		local nape = GameAdapter.GetNapePart(t)
		if nape then
			local d = (nape.Position - hrp.Position).Magnitude
			if d < bestDist then
				bestDist = d
				bestTitan = t
				bestNape = nape
			end
		end
	end

	if not (bestTitan and bestNape) then
		return { ok = false, reason = "Aktif Nape bulunamadı" }
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(hrp.Position, bestNape.Position - hrp.Position, params)
	local directLOS = hit ~= nil and hit.Instance:IsDescendantOf(bestTitan)

	local summary = string.format(
		"%s | Nape: %.1f stud | Guard: %s | Görüş: %s",
		bestTitan.Name,
		bestDist,
		tostring(bestTitan:GetAttribute("NapeGuard") == true),
		if directLOS then "Açık" else "Engelli"
	)
	CombatQA.RecordEvent("NAPE_CHECK", localPlayer.Name, summary, bestDist)
	Logger.QA("COMBAT", summary)

	return { ok = true, summary = summary }
end

function CombatQA.SimulateDamage(baseDamage: number, speedBonus: boolean, napeGuard: boolean, eyeCut: boolean): number
	local dmg = baseDamage
	if speedBonus then dmg *= 1.5 end
	if napeGuard then dmg *= 0.25 end
	if eyeCut then dmg *= 0.4 end
	local msg = string.format("Simülasyon: Baz=%.0f -> Sonuç=%.1f", baseDamage, dmg)
	CombatQA.RecordEvent("DMG_SIM", "LOCAL", msg, dmg)
	return dmg
end

function CombatQA.BindCharacter(char: Model)
	for _, c in ipairs(connections) do
		c:Disconnect()
	end
	table.clear(connections)

	local watchAttrs = { "Blocking", "Grabbed", "AttackType", "StaggerUntil", "BladeDurability", "Sheathed" }
	for _, name in ipairs(watchAttrs) do
		table.insert(connections, char:GetAttributeChangedSignal(name):Connect(function()
			CombatQA.RecordEvent("ATTR", localPlayer.Name, string.format("%s = %s", name, tostring(char:GetAttribute(name))))
		end))
	end
end

function CombatQA.Start()
	if localPlayer.Character then
		CombatQA.BindCharacter(localPlayer.Character)
	end
	localPlayer.CharacterAdded:Connect(CombatQA.BindCharacter)
end

M_CombatQA = CombatQA
end


-- ===== AutoAttack =====
do
-- Authorized development helper. The game server remains authoritative.
-- This uses only the experience's existing ODMSlash and ODMReload remotes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local expectedPlaceId = 82502097382164
local attackInterval = 0.52
local scanInterval = 0.12
local reloadRetryDelay = 3
local moveSet = { "SlashRight", "SlashLeft", "SlashCross", "SlashOverhead", "SlashChop", "SlashCorkscrew" }

local enabled = false
local slashRemote: RemoteEvent? = nil
local reloadRemote: RemoteEvent? = nil
local nextAttackAt = 0
local nextScanAt = 0
local nextReloadAt = 0
local moveIndex = 0
local pendingReload = false
local cachedTarget: { model: Model, nape: BasePart, distance: number }? = nil
local status = "Kapalı"

local function isAuthorizedRuntime(): (boolean, string)
	if game.PlaceId ~= expectedPlaceId and not RunService:IsStudio() then
		return false, "PlaceId eşleşmiyor; otomatik saldırı kapatıldı."
	end
	if RunService:IsStudio() then
		return true, "Studio geliştirme oturumu."
	end
	local ownedPrivateServer = game.PrivateServerId ~= ""
		and game.PrivateServerOwnerId == localPlayer.UserId
	if not ownedPrivateServer then
		return false, "Yalnızca Studio veya sahibi olduğun private server'da kullanılabilir."
	end
	return true, "Sahibi olduğun private server."
end

local function resolveRemotes(): (boolean, string)
	local folder = ReplicatedStorage:FindFirstChild("TitanRemotes")
	if not folder then return false, "ReplicatedStorage.TitanRemotes bulunamadı." end
	local slash = folder:FindFirstChild("ODMSlash")
	local reload = folder:FindFirstChild("ODMReload")
	if not slash or not slash:IsA("RemoteEvent") then return false, "ODMSlash RemoteEvent bulunamadı." end
	if not reload or not reload:IsA("RemoteEvent") then return false, "ODMReload RemoteEvent bulunamadı." end
	slashRemote = slash
	reloadRemote = reload
	return true, "Oyun RemoteEvent bağlantıları hazır."
end

local function getCharacterState(): (Model?, Humanoid?, BasePart?)
	local character = localPlayer.Character
	if not character or not character.Parent then return nil, nil, nil end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil, nil
	end
	return character, humanoid, root
end

local function getModelFromTaggedInstance(inst: Instance): Model?
	if inst:IsA("Model") then return inst end
	return inst:FindFirstAncestorOfClass("Model") :: Model?
end

local function getNape(model: Model): BasePart?
	local direct = model:FindFirstChild("Nape")
	if direct and direct:IsA("BasePart") then return direct end
	local descendant = model:FindFirstChild("Nape", true)
	if descendant and descendant:IsA("BasePart") then return descendant end
	return nil
end

local function getNapeDistance(nape: BasePart, origin: Vector3): number
	local localPoint = nape.CFrame:PointToObjectSpace(origin)
	local half = nape.Size * 0.5
	local clamped = Vector3.new(
		math.clamp(localPoint.X, -half.X, half.X),
		math.clamp(localPoint.Y, -half.Y, half.Y),
		math.clamp(localPoint.Z, -half.Z, half.Z)
	)
	return (nape.CFrame:PointToWorldSpace(clamped) - origin).Magnitude
end

local function getNpcTitans(): { Model }
	local models: { Model } = {}
	local seen: { [Model]: boolean } = {}
	for _, tagged in ipairs(CollectionService:GetTagged("Titan")) do
		local model = getModelFromTaggedInstance(tagged)
		if model and model:IsDescendantOf(workspace)
			and model:GetAttribute("PlayerTitan") ~= true and not seen[model] then
			seen[model] = true
			table.insert(models, model)
		end
	end
	return models
end

local function isValidTarget(model: Model): (boolean, BasePart?)
	if not model.Parent or not model:IsDescendantOf(workspace)
		or model:GetAttribute("PlayerTitan") == true
		or model:GetAttribute("Dead") == true
		or model:GetAttribute("Invincible") == true
		or model:GetAttribute("Transforming") == true
		or model:GetAttribute("InCrystal") == true
		or model:GetAttribute("Grabbed") == true then
		return false, nil
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then return false, nil end
	local nape = getNape(model)
	return nape ~= nil, nape
end

local function findBestTarget(character: Model, root: BasePart): { model: Model, nape: BasePart, distance: number }?
	local origin = root.Position + root.CFrame.LookVector * 2
	local baseRange = localPlayer:GetAttribute("Build") == "Ackerman" and 14 or 9.5
	local velocityBonus = math.min(root.AssemblyLinearVelocity.Magnitude * 0.05, 8)
	local best: { model: Model, nape: BasePart, distance: number }? = nil
	for _, model in ipairs(getNpcTitans()) do
		if model ~= character then
			local valid, nape = isValidTarget(model)
			if valid and nape then
				local distance = getNapeDistance(nape, origin)
				local scale = tonumber(model:GetAttribute("Scale")) or 1
				local allowedRange = baseRange + velocityBonus + math.max(scale, 0) * 1.3
				local torso = model:FindFirstChild("Torso", true)
				local facingPart = if torso and torso:IsA("BasePart") then torso else nape
				local direction = origin - nape.Position
				local wrongSide = direction.Magnitude > 0.01
					and direction.Unit:Dot(facingPart.CFrame.LookVector) > 0.3
					and distance > 2.5
				if distance <= allowedRange and not wrongSide
					and (not best or distance < best.distance) then
					best = { model = model, nape = nape, distance = distance }
				end
			end
		end
	end
	return best
end

local function isActionLocked(character: Model): boolean
	if character:GetAttribute("NoGear") == true
		or character:GetAttribute("PlayerTitan") == true
		or character:GetAttribute("Transforming") == true
		or character:GetAttribute("Sheathed") == true
		or character:GetAttribute("Grabbed") == true then return true end
	local serverNow = workspace:GetServerTimeNow()
	if (tonumber(character:GetAttribute("RoarStunUntil")) or 0) > serverNow then return true end
	local leftArm = tonumber(character:GetAttribute("Limb_LeftArm")) or 0
	local rightArm = tonumber(character:GetAttribute("Limb_RightArm")) or 0
	if leftArm > 0 and rightArm > 0 then return true end
	local action = character:GetAttribute("Action")
	local elapsed = serverNow - (tonumber(character:GetAttribute("ActionStart")) or 0)
	return (action == "Reload" and elapsed < 1.05) or (action == "Refuel" and elapsed < 1.6)
end

local function requestReload(character: Model): boolean
	local durability = tonumber(character:GetAttribute("BladeDurability"))
	if durability == nil or durability > 0 then
		if durability and durability > 0 then pendingReload = false end
		return false
	end
	if pendingReload and os.clock() - nextReloadAt < reloadRetryDelay then return true end
	pendingReload = false
	if reloadRemote and not character:GetAttribute("NoGear") then
		pendingReload = true
		nextReloadAt = os.clock()
		local ok, err = pcall(function() reloadRemote:FireServer() end)
		status = if ok then "Bıçak yenileme isteği gönderildi; sunucu onayı bekleniyor."
			else "Yenileme isteği başarısız: " .. tostring(err)
		if not ok then pendingReload = false end
	end
	return true
end

local AutoAttack = {}

function AutoAttack.IsEnabled(): boolean
	return enabled
end

function AutoAttack.GetStatus(): string
	return status
end

function AutoAttack.SetEnabled(state: boolean): (boolean, string)
	if not state then
		enabled = false
		cachedTarget = nil
		pendingReload = false
		status = "Durduruldu."
		return true, status
	end
	local authorized, reason = isAuthorizedRuntime()
	if not authorized then
		enabled = false
		status = reason
		return false, status
	end
	local remotesOk, remoteMessage = resolveRemotes()
	if not remotesOk then
		enabled = false
		status = remoteMessage
		return false, status
	end
	enabled = true
	nextAttackAt = 0
	nextScanAt = 0
	status = "Aktif; menzilde NPC Titan aranıyor. " .. reason
	return true, status
end

function AutoAttack.Update()
	if not enabled then return end
	local character, humanoid, root = getCharacterState()
	if not character or not humanoid or not root then
		status = "Canlı oyuncu karakteri bekleniyor."
		cachedTarget = nil
		return
	end
	if isActionLocked(character) then
		status = "Saldırı kilidi: ekipman, stun veya karakter durumu."
		return
	end
	if requestReload(character) then return end
	local now = os.clock()
	if now >= nextScanAt or not cachedTarget
		or not cachedTarget.model.Parent or not cachedTarget.nape.Parent then
		cachedTarget = findBestTarget(character, root)
		nextScanAt = now + scanInterval
	end
	local target = cachedTarget
	if not target then
		status = "Menzilde uygun NPC Titan yok; Nape mesafesine yaklaş."
		return
	end
	local valid, currentNape = isValidTarget(target.model)
	if not valid or currentNape ~= target.nape then
		cachedTarget = nil
		status = "Hedef artık geçerli değil; yeniden taranıyor."
		return
	end
	if now >= nextAttackAt and slashRemote then
		moveIndex = moveIndex % #moveSet + 1
		local moveName = moveSet[moveIndex]
		local ok, err = pcall(function()
			slashRemote:FireServer(moveName, target.nape)
		end)
		nextAttackAt = now + attackInterval
		status = if ok
			then string.format("Saldırı isteği gönderildi: %s | %s | %.1f stud. Hasarı sunucu doğrular.", target.model.Name, moveName, target.distance)
			else "ODMSlash çağrısı başarısız: " .. tostring(err)
	else
		status = string.format("Hedef: %s | Nape: %.1f stud", target.model.Name, target.distance)
	end
end

M_AutoAttack = AutoAttack
end

-- ===== EquipmentQA =====
do
--!strict
--[[
	DevQA_ClientOnly/Modules/EquipmentQA.luau
	Client-Side ekipman ve kılıç durumu takip modülü.
]]

local Players = game:GetService("Players")


local Config = M_Config
local Logger = M_Logger
local GameAdapter = M_GameAdapter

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

M_EquipmentQA = EquipmentQA
end

-- ===== MovementInspector =====
do
--!strict
--[[
	DevQA_ClientOnly/Modules/MovementInspector.luau
	Yerel konum, hız, ODMShared durumu, anomali tespiti, güvenli bölge geçiş takibi
	ve istemci tarafı teleport testi (not: canlı sunucuda anti-cheat/replikasyon düzeltme yapabilir).
]]

local Players = game:GetService("Players")


local Config = M_Config
local Logger = M_Logger
local GameAdapter = M_GameAdapter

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

M_MovementInspector = MovementInspector
end

-- ===== VisualDebugger =====
do
--!strict
--[[
	DevQA_ClientOnly/Modules/VisualDebugger.luau
	Tamamen Client-Side Highlight/Chams, Bilgi BillboardGui, Nape/Gövde hitbox,
	saldırı/algılama menzil halkaları, hedef çizgisi (TargetLines) ve MapShape
	güvenli bölge sınır görselleştiricisi.
]]

local Players = game:GetService("Players")


local Config = M_Config

local GameAdapter = M_GameAdapter


local VisualDebugger = {}

local localPlayer = Players.LocalPlayer
local layers: VisualLayers = table.clone(Config.DefaultVisualLayers)
local enabled = false

local debugFolder: Folder? = nil
local tracked: { [Instance]: { [string]: Instance } } = {}
local safeZoneParts: { BasePart } = {}

local function getFolder(): Folder
	if debugFolder and debugFolder.Parent then
		return debugFolder
	end
	local f = workspace:FindFirstChild("_DevQA_ClientVisuals")
	if f and f:IsA("Folder") then
		debugFolder = f
		return f
	end
	local nf = Instance.new("Folder")
	nf.Name = "_DevQA_ClientVisuals"
	nf.Parent = workspace
	debugFolder = nf
	return nf
end

local function clearInstanceVisuals(key: Instance)
	local bucket = tracked[key]
	if bucket then
		for _, inst in pairs(bucket) do
			if inst and inst.Parent then
				inst:Destroy()
			end
		end
		tracked[key] = nil
	end
end

local function clearSafeZone()
	for _, p in ipairs(safeZoneParts) do
		if p and p.Parent then
			p:Destroy()
		end
	end
	table.clear(safeZoneParts)
end

local function buildSafeZoneVisual()
	clearSafeZone()
	if not (enabled and layers.SafeZoneBoundary) then
		return
	end
	local f = getFolder()
	local sz = Config.GameBaselines.SafeZone
	local segments = 48
	for i = 0, segments - 1 do
		local a1 = math.pi * (i / segments)
		local a2 = math.pi * ((i + 1) / segments)
		local p1 = Vector3.new(math.cos(a1) * sz.R, 8, math.sin(a1) * sz.R)
		local p2 = Vector3.new(math.cos(a2) * sz.R, 8, math.sin(a2) * sz.R)
		local mid = (p1 + p2) * 0.5
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		part.Color = Config.Palette.Success
		part.Transparency = 0.65
		part.Size = Vector3.new(2.5, 6, (p2 - p1).Magnitude)
		part.CFrame = CFrame.lookAt(mid, p2)
		part.Parent = f
		table.insert(safeZoneParts, part)
	end
	local north = Instance.new("Part")
	north.Anchored = true
	north.CanCollide = false
	north.CanQuery = false
	north.CanTouch = false
	north.CastShadow = false
	north.Material = Enum.Material.Neon
	north.Color = Config.Palette.Info
	north.Transparency = 0.65
	north.Size = Vector3.new(sz.R * 2, 6, 2.5)
	north.CFrame = CFrame.new(0, 8, -sz.L)
	north.Parent = f
	table.insert(safeZoneParts, north)
end

local function ensureBucket(target: Instance): { [string]: Instance }
	local b = tracked[target]
	if not b then
		b = {}
		tracked[target] = b
	end
	return b
end

local function removeKey(target: Instance, key: string)
	local b = tracked[target]
	if b and b[key] then
		b[key]:Destroy()
		b[key] = nil
	end
end

local function ensureHighlight(target: Model, color: Color3)
	local b = ensureBucket(target)
	local ex = b["Highlight"]
	if ex and ex:IsA("Highlight") and ex.Parent then
		ex.FillColor = color
		ex.OutlineColor = color
		return
	end
	local hl = Instance.new("Highlight")
	hl.Name = "_DevQA_HL"
	hl.Adornee = target
	hl.FillTransparency = 0.72 -- Chams benzeri net görünüm
	hl.OutlineTransparency = 0.05
	hl.FillColor = color
	hl.OutlineColor = color
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Parent = getFolder()
	b["Highlight"] = hl
end

local function ensureBillboard(target: Instance, adornee: BasePart, text: string, color: Color3)
	local b = ensureBucket(target)
	local ex = b["Billboard"]
	if ex and ex:IsA("BillboardGui") and ex.Parent then
		ex.Adornee = adornee
		local lbl = ex:FindFirstChild("Info") :: TextLabel?
		if lbl then
			lbl.Text = text
			lbl.TextColor3 = color
		end
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "_DevQA_BB"
	bb.Adornee = adornee
	bb.Size = UDim2.fromOffset(188, 58)
	bb.StudsOffset = Vector3.new(0, adornee.Size.Y * 0.5 + 3.5, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 2500

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Info"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Config.Palette.Bg
	lbl.BackgroundTransparency = 0.32
	lbl.BorderSizePixel = 0
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.TextColor3 = color
	lbl.TextWrapped = true
	lbl.Text = text
	lbl.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = lbl

	bb.Parent = getFolder()
	b["Billboard"] = bb
end

local function ensureBox(target: Instance, part: BasePart, key: string, color: Color3, transparency: number)
	local b = ensureBucket(target)
	local ex = b[key]
	if ex and ex:IsA("BoxHandleAdornment") and ex.Parent then
		ex.Adornee = part
		ex.Size = part.Size
		ex.Color3 = color
		ex.Transparency = transparency
		return
	end
	local box = Instance.new("BoxHandleAdornment")
	box.Name = "_DevQA_" .. key
	box.Adornee = part
	box.Size = part.Size
	box.Color3 = color
	box.Transparency = transparency
	box.AlwaysOnTop = true
	box.ZIndex = 2
	box.Parent = getFolder()
	b[key] = box
end

local function ensureRangeDisc(target: Instance, part: BasePart, key: string, radius: number, color: Color3)
	local b = ensureBucket(target)
	local ex = b[key]
	if ex and ex:IsA("CylinderHandleAdornment") and ex.Parent then
		ex.Adornee = part
		ex.Radius = radius
		ex.Color3 = color
		return
	end
	local cyl = Instance.new("CylinderHandleAdornment")
	cyl.Name = "_DevQA_" .. key
	cyl.Adornee = part
	cyl.Radius = radius
	cyl.Height = 0.35
	cyl.CFrame = CFrame.Angles(math.rad(90), 0, 0)
	cyl.Color3 = color
	cyl.Transparency = 0.78
	cyl.Parent = getFolder()
	b[key] = cyl
end

local function ensureTargetLine(target: Instance, fromPos: Vector3, toPos: Vector3, color: Color3)
	local b = ensureBucket(target)
	local dist = (toPos - fromPos).Magnitude
	if dist < 1 then
		removeKey(target, "TargetLine")
		return
	end
	local ex = b["TargetLine"]
	if not (ex and ex:IsA("Part") and ex.Parent) then
		local line = Instance.new("Part")
		line.Name = "_DevQA_TargetLine"
		line.Anchored = true
		line.CanCollide = false
		line.CanQuery = false
		line.CanTouch = false
		line.CastShadow = false
		line.Material = Enum.Material.Neon
		line.Transparency = 0.45
		line.Parent = getFolder()
		b["TargetLine"] = line
		ex = line
	end
	local p = ex :: Part
	p.Color = color
	p.Size = Vector3.new(0.28, 0.28, dist)
	p.CFrame = CFrame.lookAt((fromPos + toPos) * 0.5, toPos)
end

function VisualDebugger.SetEnabled(state: boolean)
	enabled = state
	if not enabled then
		VisualDebugger.ClearAll()
	else
		buildSafeZoneVisual()
	end
end

function VisualDebugger.IsEnabled(): boolean
	return enabled
end

function VisualDebugger.SetLayer(layerName: string, state: boolean)
	if (layers :: any)[layerName] ~= nil then
		(layers :: any)[layerName] = state
		if layerName == "SafeZoneBoundary" then
			buildSafeZoneVisual()
		end
	end
end

function VisualDebugger.GetLayers(): VisualLayers
	return table.clone(layers)
end

function VisualDebugger.ClearAll()
	enabled = false
	for key in pairs(tracked) do
		clearInstanceVisuals(key)
	end
	clearSafeZone()
	if debugFolder and debugFolder.Parent then
		debugFolder:Destroy()
	end
	debugFolder = nil
end

function VisualDebugger.Update()
	if not enabled then
		return
	end
	local char = localPlayer.Character
	local myHrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local refPos = if myHrp then myHrp.Position else nil

	local alive: { [Instance]: boolean } = {}

	for _, titan in ipairs(GameAdapter.GetTitans()) do
		alive[titan] = true
		local snap = GameAdapter.InspectTitan(titan, refPos)
		local root = GameAdapter.GetTitanRoot(titan)
		if not (snap and root) then
			clearInstanceVisuals(titan)
			continue
		end

		local color = if snap.dead
			then Config.Palette.TextMuted
			elseif snap.titanClass == "Boss" then Config.Palette.Danger
			elseif snap.titanClass == "Shifter" then Config.Palette.Security
			elseif snap.attackWindup or snap.charging then Config.Palette.Danger
			elseif snap.staggered then Config.Palette.Warning
			else Config.Palette.Accent

		if layers.TitanHighlights then
			ensureHighlight(titan, color)
		else
			removeKey(titan, "Highlight")
		end

		if layers.InfoBillboards then
			local hp = if snap.napeMax > 0
				then string.format("%d/%d", math.floor(snap.napeHP), math.floor(snap.napeMax))
				else tostring(math.floor(snap.napeHP))
			local txt = string.format(
				"[%s] %s | %.0fm\nHP: %s | %s\nHedef: %s%s",
				snap.titanClass,
				snap.name,
				snap.distance,
				hp,
				snap.action,
				snap.targetName,
				if snap.napeGuard then " [GUARD]" else ""
			)
			ensureBillboard(titan, root, txt, color)
		else
			removeKey(titan, "Billboard")
		end

		local nape = GameAdapter.GetNapePart(titan)
		if layers.NapeHitboxes and nape then
			ensureBox(titan, nape, "NapeBox", Config.Palette.Danger, 0.35)
		else
			removeKey(titan, "NapeBox")
		end

		if layers.BodyHitboxes then
			ensureBox(titan, root, "BodyBox", Config.Palette.Info, 0.65)
		else
			removeKey(titan, "BodyBox")
		end

		if layers.AttackRanges and not snap.dead then
			ensureRangeDisc(titan, root, "AttackRange", Config.GameBaselines.DefaultAttackRange * math.max(1, snap.scale * 0.5), Config.Palette.Danger)
		else
			removeKey(titan, "AttackRange")
		end

		if layers.DetectRanges and not snap.dead then
			ensureRangeDisc(titan, root, "DetectRange", Config.GameBaselines.DefaultDetectRange, Config.Palette.Warning)
		else
			removeKey(titan, "DetectRange")
		end

		if layers.TargetLines and not snap.dead and snap.targetUserId > 0 then
			local tgtPlr = Players:GetPlayerByUserId(snap.targetUserId)
			local tgtHrp = if tgtPlr and tgtPlr.Character then tgtPlr.Character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if tgtHrp then
				ensureTargetLine(titan, root.Position, tgtHrp.Position, color)
			else
				removeKey(titan, "TargetLine")
			end
		else
			removeKey(titan, "TargetLine")
		end
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr == localPlayer then continue end
		local pChar = plr.Character
		if not pChar then continue end
		alive[pChar] = true
		local pRoot = pChar:FindFirstChild("HumanoidRootPart") :: BasePart?
		local pHum = pChar:FindFirstChildOfClass("Humanoid")
		if not pRoot then continue end

		if layers.PlayerHighlights then
			ensureHighlight(pChar, Config.Palette.Info)
			if layers.InfoBillboards then
				local d = if refPos then (pRoot.Position - refPos).Magnitude else 0
				local hp = if pHum then string.format("%d/%d", math.floor(pHum.Health), math.floor(pHum.MaxHealth)) else "-"
				ensureBillboard(pChar, pRoot, string.format("%s | %.0fm\nHP: %s", plr.Name, d, hp), Config.Palette.Info)
			else
				removeKey(pChar, "Billboard")
			end
		else
			removeKey(pChar, "Highlight")
			removeKey(pChar, "Billboard")
		end
	end

	for key in pairs(tracked) do
		if not alive[key] then
			clearInstanceVisuals(key)
		end
	end
end

M_VisualDebugger = VisualDebugger
end

-- ===== DashboardApp =====
do
--!strict
--[[
	DevQA_ClientOnly/UI/DashboardApp.luau
	%100 Client-Side, 10 sekmeli, mobil uyumlu geliştirici paneli.
	Arayüz ve görsel katmanlar istemcidedir; otomatik saldırı yalnızca oyunun mevcut RemoteEvent'ine istek gönderir ve sunucu tarafından doğrulanır.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")


local Config = M_Config
local Logger = M_Logger
local GameAdapter = M_GameAdapter
local LocalTestRunner = M_LocalTestRunner

local Theme = M_Theme
local C = M_Components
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
	autoAttack: any,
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
	title.Text = string.format("%s  •  v%s  [CLIENT DEV]", Config.FrameworkName, Config.Version)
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
	local autoAttackStatus = C.MonoBox(combatCard, ctx.autoAttack.GetStatus())
	local autoAttackButton: TextButton? = nil
	autoAttackButton = C.Button(combatCard, "OTOMATİK NPC NAPE SALDIRISI: KAPALI", true, function()
		local nextState = not ctx.autoAttack.IsEnabled()
		local ok, message = ctx.autoAttack.SetEnabled(nextState)
		if autoAttackButton then
			autoAttackButton.Text = if ctx.autoAttack.IsEnabled() then "OTOMATİK NPC NAPE SALDIRISI: AÇIK" else "OTOMATİK NPC NAPE SALDIRISI: KAPALI"
		end
		autoAttackStatus.Text = message
		autoAttackStatus.TextColor3 = if ok then P.Success else P.Warning
	end)
	C.Label(combatCard, "Yalnızca Studio veya sahibi olduğun private server. ODMSlash isteğini kullanır; hasarı sunucu doğrular.", 11, P.TextMuted, false)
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
	C.Label(setCard, "Mod: Client UI + Local Visuals / Server-Validated Combat Requests", 11, P.Success, true)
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
			autoAttackStatus.Text = ctx.autoAttack.GetStatus()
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

M_DashboardApp = DashboardApp
end

-- ===== Client bootstrap =====
do
--!strict
--[[
	DevQA_ClientOnly/ClientBootstrap.client.luau
	%100 Client-Side bağımsız başlatıcı.
	Yeni ServerScript veya RemoteEvent oluşturmaz; otomatik saldırı için oyunun mevcut TitanRemotes.ODMSlash ve ODMReload nesnelerini kullanır.
]]


local Config = M_Config
local Logger = M_Logger


local VisualDebugger = M_VisualDebugger
local NPCInspector = M_NPCInspector
local CombatQA = M_CombatQA
local AutoAttack = M_AutoAttack
local MovementInspector = M_MovementInspector
local EquipmentQA = M_EquipmentQA
local PerformanceMonitor = M_PerformanceMonitor


local DashboardApp = M_DashboardApp

Logger.StartErrorCapture()
PerformanceMonitor.Start()
CombatQA.Start()

local app = DashboardApp.Mount({
	visual = VisualDebugger,
	npc = NPCInspector,
	combat = CombatQA,
	autoAttack = AutoAttack,
	movement = MovementInspector,
	equipment = EquipmentQA,
	performance = PerformanceMonitor,
})

Logger.Info("BOOT", string.format("%s v%s hazır. Görseller istemcide; saldırı istekleri mevcut oyun RemoteEvent'i üzerinden sunucu doğrulamasına gönderilir.", Config.FrameworkName, Config.Version))

-- Panel ve görselleştirme kapalıyken CPU tasarrufu için adaptif örnekleme aralığı
task.spawn(function()
	local lastLoopError = ""
	while true do
		local active = app.IsOpen() or VisualDebugger.IsEnabled() or AutoAttack.IsEnabled()
		if active then
			local ok, err = xpcall(function()
				NPCInspector.Scan()
				MovementInspector.Update()
				VisualDebugger.Update()
				AutoAttack.Update()
				app.Refresh()
			end, debug.traceback)
			if not ok then
				local message = tostring(err)
				if message ~= lastLoopError then
					Logger.Error("MAIN_LOOP", message)
					lastLoopError = message
				end
			else
				lastLoopError = ""
			end
		end
		task.wait(if active then Config.Telemetry.SampleInterval else Config.Telemetry.IdleSampleInterval)
	end
end)
end
