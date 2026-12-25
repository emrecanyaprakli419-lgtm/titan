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

local Config = require(script.Parent:WaitForChild("Config"))
local Types = require(script.Parent:WaitForChild("Types"))

type TitanSnapshot = Types.TitanSnapshot
type TitanClass = Types.TitanClass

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
	for _, inst in ipairs(CollectionService:GetTagged(Config.GameBaselines.TitanTag)) do
		if inst:IsA("Model") and inst.Parent ~= nil then
			table.insert(out, inst)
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
	return (titan:FindFirstChild("HumanoidRootPart") or titan.PrimaryPart or titan:FindFirstChild("Torso")) :: BasePart?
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

function GameAdapter.ScanRemotesReadOnly(): { Types.RemoteInventoryItem }
	local known: { [string]: boolean } = {}
	for _, n in ipairs(Config.KnownGameRemotes) do
		known[n] = true
	end

	local out: { Types.RemoteInventoryItem } = {}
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

return GameAdapter
