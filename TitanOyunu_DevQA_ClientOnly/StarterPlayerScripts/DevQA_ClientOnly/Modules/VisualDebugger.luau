--!strict
--[[
	DevQA_ClientOnly/Modules/VisualDebugger.luau
	Tamamen Client-Side Highlight/Chams, Bilgi BillboardGui, Nape/Gövde hitbox,
	saldırı/algılama menzil halkaları, hedef çizgisi (TargetLines) ve MapShape
	güvenli bölge sınır görselleştiricisi.
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Config = require(Core:WaitForChild("Config"))
local Types = require(Core:WaitForChild("Types"))
local GameAdapter = require(Core:WaitForChild("GameAdapter"))

type VisualLayers = Types.VisualLayers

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

return VisualDebugger
