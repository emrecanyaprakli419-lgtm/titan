--!strict
--[[
	DevQA_ClientOnly/Core/Config.luau
	%100 Client-Side geliştirici paneli yapılandırması.
	ServerScript veya DevQARemotes bağımlılığı yoktur.
]]

local Config = {}

Config.Version = "2.0.0-client"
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

return Config
