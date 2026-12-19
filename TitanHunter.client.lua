--!nonstrict
-- Titan Hunter / Studio Titan Monitor
-- Client-only monitoring and diagnostics tool for the owner's Roblox Studio tests.
-- Requires a sibling ModuleScript named "SypseUI" containing Sypse UI v1.1.0.
--
-- This build intentionally monitors entities only: it does not automate weapon use,
-- send combat RemoteEvents, alter character physics, or teleport the player.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

if not RunService:IsStudio() then
	warn("[TitanHunter] This development monitor is restricted to Roblox Studio play tests.")
	return
end

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	warn("[TitanHunter] LocalPlayer is unavailable. Run this as a LocalScript.")
	return
end

local moduleScript = script.Parent:FindFirstChild("SypseUI")
if not moduleScript or not moduleScript:IsA("ModuleScript") then
	warn("[TitanHunter] Add SypseUI.lua as a ModuleScript beside this LocalScript.")
	return
end

local Sypse
local requireOK, requireResult = pcall(require, moduleScript)
if not requireOK then
	warn("[TitanHunter] Could not load SypseUI: " .. tostring(requireResult))
	return
end
Sypse = requireResult

if type(Sypse) ~= "table" or type(Sypse.CreateWindow) ~= "function" then
	warn("[TitanHunter] The SypseUI module did not return the expected library API.")
	return
end

--=============================================================================
-- Configuration and state
--=============================================================================

local CONFIG = {
	WindowTitle = "TITAN MONITOR",
	Version = "STUDIO",
	ScanInterval = 0.75,
	TableRefreshInterval = 1.0,
	RadarRange = 500,
	MaxTableRows = 250,
	EnableRadar = true,
}

local alive = true
local scanRequested = true
local nextSessionId = 0
local idByModel = setmetatable({}, { __mode = "k" }) :: {[Instance]: number}
local recordsByKey: {[string]: any} = {}
local records: {any} = {}
local selectedKey: string? = nil
local lastTableRefresh = 0
local lastScanAt = 0
local scanCount = 0
local lastError = ""
local connections: {RBXScriptConnection} = {}

local function safeConnect(signal: RBXScriptSignal, callback: (...any) -> ())
	local connection = signal:Connect(function(...)
		local ok, err = xpcall(callback, debug.traceback, ...)
		if not ok then
			lastError = tostring(err)
			warn("[TitanHunter] Event callback failed: " .. lastError)
		end
	end)
	table.insert(connections, connection)
	return connection
end

local function getSessionId(model: Instance): number
	local existing = idByModel[model]
	if existing then
		return existing
	end
	nextSessionId += 1
	idByModel[model] = nextSessionId
	return nextSessionId
end

local function findModel(instance: Instance): Model?
	if instance:IsA("Model") then
		return instance
	end
	local ancestor = instance:FindFirstAncestorOfClass("Model")
	if ancestor and ancestor:IsA("Model") then
		return ancestor
	end
	return nil
end

local function findHumanoid(model: Model): Humanoid?
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		return humanoid
	end
	return model:FindFirstChildWhichIsA("Humanoid", true)
end

local function findRoot(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	if model.PrimaryPart then
		return model.PrimaryPart
	end
	local torso = model:FindFirstChild("Torso") or model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso
	end
	return model:FindFirstChildWhichIsA("BasePart", true)
end

local function getLocalRoot(): BasePart?
	local character = LocalPlayer.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return root and root:IsA("BasePart") and root or nil
end

local function getOwner(model: Model): Player?
	return Players:GetPlayerFromCharacter(model)
end

local function getEntityType(model: Model, owner: Player?): string
	if owner or model:GetAttribute("PlayerTitan") == true then
		return "PLAYER"
	end
	return "NPC"
end

local function getStatus(model: Model, humanoid: Humanoid?): string
	if model:GetAttribute("Dead") == true or (humanoid and humanoid.Health <= 0) then
		return "DEAD"
	end
	if model:GetAttribute("Transforming") == true then
		return "TRANSFORMING"
	end
	if model:GetAttribute("InCrystal") == true then
		return "CRYSTAL"
	end
	if model:GetAttribute("Invincible") == true then
		return "INVINCIBLE"
	end
	if humanoid then
		return "ACTIVE"
	end
	return "NO HUMANOID"
end

local function makeRecord(model: Model, owner: Player?): any?
	if not model:IsDescendantOf(Workspace) then
		return nil
	end

	local humanoid = findHumanoid(model)
	local root = findRoot(model)
	if not root then
		return nil
	end

	local entityType = getEntityType(model, owner)
	local sessionId = getSessionId(model)
	local key = if owner then ("PLAYER:" .. tostring(owner.UserId)) else ("NPC:" .. tostring(sessionId))
	local typeName = model:GetAttribute("ShifterType") or model:GetAttribute("TitanForm") or "Pure"
	local health = humanoid and humanoid.Health or tonumber(model:GetAttribute("Health")) or 0
	local maxHealth = humanoid and humanoid.MaxHealth or tonumber(model:GetAttribute("MaxHealth")) or math.max(health, 1)
	local localRoot = getLocalRoot()
	local distance = localRoot and (root.Position - localRoot.Position).Magnitude or math.huge
	local height = tonumber(model:GetAttribute("HeightMeters"))
	local scale = tonumber(model:GetAttribute("Scale"))

	return {
		Key = key,
		Label = string.format("%s  ·  %s  ·  #%d", entityType, owner and owner.DisplayName or model.Name, sessionId),
		Model = model,
		Owner = owner,
		OwnerName = owner and owner.Name or nil,
		DisplayName = owner and owner.DisplayName or model.Name,
		EntityType = entityType,
		Form = tostring(typeName),
		Humanoid = humanoid,
		Root = root,
		Health = math.max(0, health),
		MaxHealth = math.max(1, maxHealth),
		HealthPercent = math.clamp((maxHealth > 0 and health / maxHealth or 0) * 100, 0, 100),
		Distance = distance,
		Status = getStatus(model, humanoid),
		HeightMeters = height,
		Scale = scale,
		SessionId = sessionId,
	}
end

local function collectCandidates(): {[Model]: any}
	local candidates: {[Model]: any} = {}

	-- The uploaded game client uses CollectionService's "Titan" tag for NPC titans.
	local ok, tagged = pcall(CollectionService.GetTagged, CollectionService, "Titan")
	if ok and type(tagged) == "table" then
		for _, instance in ipairs(tagged) do
			local model = findModel(instance)
			if model then
				candidates[model] = getOwner(model) or false
			end
		end
	end

	-- The uploaded PlayerTitanClient marks player titan characters with this attribute.
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		if character and character:GetAttribute("PlayerTitan") == true then
			candidates[character] = player
		end
	end

	return candidates
end

local function scanNow()
	local nextRecords = {}
	local nextByKey = {}
	local candidates = collectCandidates()

	for model, ownerValue in pairs(candidates) do
		local owner = if ownerValue == false then nil else ownerValue
		local ok, record = pcall(makeRecord, model, owner)
		if ok and record then
			table.insert(nextRecords, record)
			nextByKey[record.Key] = record
		elseif not ok then
			lastError = tostring(record)
		end
	end

	table.sort(nextRecords, function(a, b)
		if a.Distance == b.Distance then
			return a.EntityType < b.EntityType
		end
		return a.Distance < b.Distance
	end)

	records = nextRecords
	recordsByKey = nextByKey
	lastScanAt = os.clock()
	scanCount += 1

	if selectedKey and not recordsByKey[selectedKey] then
		selectedKey = nil
	end
end

local function getSelectedRecord(): any?
	return selectedKey and recordsByKey[selectedKey] or nil
end

local function formatDistance(distance: number): string
	if distance == math.huge then
		return "—"
	end
	return string.format("%.0f studs", distance)
end

local function buildRows(): {any}
	local rows = {}
	for index, record in ipairs(records) do
		if index > CONFIG.MaxTableRows then
			break
		end
		table.insert(rows, {
			key = record.Key,
			name = record.DisplayName,
			kind = record.EntityType,
			form = record.Form,
			health = string.format("%.0f%%", record.HealthPercent),
			distance = record.Distance == math.huge and 0 or math.floor(record.Distance + 0.5),
			status = record.Status,
		})
	end
	return rows
end

--=============================================================================
-- Theme and window
--=============================================================================

pcall(function()
	Sypse:RegisterTheme("Titan Cyan", {
		Base = "Acrylic",
		Accent = Color3.fromRGB(38, 218, 224),
		AccentFg = Color3.fromRGB(5, 24, 28),
		AccentSoft = Color3.fromRGB(38, 218, 224),
		AccentSoftTransparency = 0.86,
		AccentLine = Color3.fromRGB(38, 218, 224),
		CornerRadius = 11,
		CornerRadiusSmall = 7,
	})
end)

local viewport = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
local isSmallTouch = UserInputService.TouchEnabled and viewport.X < 600
-- A compact logical canvas keeps text readable while the scale fits portrait phones.
local windowSize = if isSmallTouch then UDim2.fromOffset(500, 700) else UDim2.fromOffset(980, 650)
local scale = if isSmallTouch then math.clamp((viewport.X - 20) / 500, 0.60, 0.74) else 0.92

local window = Sypse:CreateWindow({
	Title = CONFIG.WindowTitle,
	Version = CONFIG.Version,
	Subtitle = "LIVE ENTITY REGISTRY  ·  STUDIO CLIENT",
	Theme = "Titan Cyan",
	Size = windowSize,
	Scale = scale,
	ToggleKey = Enum.KeyCode.RightShift,
	LiveStats = false,
	ConfirmClose = true,
	ConfigFolder = "TitanHunterStudio",
	Profile = "default.json",
	User = { Name = LocalPlayer.DisplayName, Sub = "Studio developer tools", Initials = string.upper(string.sub(LocalPlayer.DisplayName, 1, 2)) },
	Status = "monitor ready",
	Watermark = true,
	Blur = false,
	OnClose = function()
		alive = false
	end,
})

if not window then
	warn("[TitanHunter] Sypse failed to create the window.")
	return
end

local function log(level: string, message: string)
	pcall(function()
		Sypse:Log(level, message)
	end)
end

local function notify(title: string, body: string, kind: string?)
	pcall(function()
		Sypse:Notify({ Title = title, Body = body, Kind = kind or "info", Duration = 4 })
	end)
end

--=============================================================================
-- Tabs
--=============================================================================

local dashboardTab = window:AddTab({ Name = "Dashboard", Icon = "square" })
local targetsTab = window:AddTab({ Name = "Titans", Icon = "circle", Count = 0 })
local playersTab = window:AddTab({ Name = "Players", Icon = "diamond" })
local radarTab = window:AddTab({ Name = "Radar", Icon = "circle" })
local statsTab = window:AddTab({ Name = "Statistics", Icon = "square" })
local settingsTab = window:AddTab({ Name = "Settings", Icon = "diamond" })
local debugTab = window:AddTab({ Name = "Diagnostics", Icon = "square" })

-- Dashboard
local dashOverview = dashboardTab:AddSegment("Overview")
dashOverview:AddParagraph({ Title = "Studio Titan Monitor", Body = "Monitors tagged NPC titans and player characters whose PlayerTitan attribute is true. This client tool only reads replicated state and displays diagnostics." })
local dashboardCards = dashOverview:AddStatCards({
	{ Label = "TOTAL TITANS", Value = "0", Note = "registered" },
	{ Label = "NPC TITANS", Value = "0", Note = "Titan tag" },
	{ Label = "PLAYER TITANS", Value = "0", Note = "PlayerTitan attr" },
	{ Label = "ACTIVE", Value = "0", Note = "health > 0" },
})
local dashboardStatus = dashOverview:AddParagraph({ Title = "System status", Body = "Waiting for first scan…" })
dashOverview:AddButtonRow({
	{ Name = "SCAN NOW", Variant = "Primary", Callback = function()
		scanRequested = true
		notify("Scan queued", "The titan registry will refresh on the next update.", "accent")
	end },
	{ Name = "CLEAR SELECTION", Variant = "Secondary", Callback = function()
		selectedKey = nil
		notify("Selection cleared", "No titan is currently selected.", "info")
	end },
})
local liveSegment = dashboardTab:AddSegment("Client")
liveSegment:AddLiveStats({ TargetFPS = 60, WarnFPS = 45, WarnPing = 180 })

-- Titan registry
local targetSegment = targetsTab:AddSegment("Registry")
targetSegment:AddParagraph({ Title = "Entity registry", Body = "Select a row to inspect a titan. NPCs are sourced from CollectionService tag 'Titan'; player titans are sourced from Character attribute 'PlayerTitan'." })
local registryTable = targetSegment:AddTable({
	Name = "Titan entities",
	Height = 330,
	Columns = {
		{ Key = "name", Label = "ENTITY", Width = "2fr" },
		{ Key = "kind", Label = "TYPE", Width = 50 },
		{ Key = "health", Label = "HP", Width = 48, Align = "right" },
		{ Key = "distance", Label = "STUDS", Width = 52, Numeric = true, Align = "right" },
		{ Key = "status", Label = "STATE", Width = 75 },
	},
	Rows = {},
	Sort = { Key = "distance", Dir = "asc" },
	OnSelect = function(row)
		if row and row.key then
			selectedKey = row.key
			log("INFO", "Selected entity: " .. tostring(row.name) .. " [" .. tostring(row.kind) .. "]")
		end
	end,
})
targetSegment:AddSearchBar({ Placeholder = "Filter by name / type / status…", Target = registryTable })
local selectedInfo = targetSegment:AddParagraph({ Title = "Selected titan", Body = "No titan selected. Select a row in the registry." })

-- Player titans
local playerSegment = playersTab:AddSegment("Player forms")
playerSegment:AddParagraph({ Title = "Player titan monitor", Body = "This page lists player characters with PlayerTitan = true. No player controls or actions are exposed." })
local playerTable = playerSegment:AddTable({
	Name = "Player titans",
	Height = 300,
	Columns = {
		{ Key = "name", Label = "PLAYER", Width = "2fr" },
		{ Key = "form", Label = "FORM", Width = 105 },
		{ Key = "health", Label = "HP", Width = 60, Align = "right" },
		{ Key = "distance", Label = "STUDS", Width = 70, Numeric = true, Align = "right" },
	},
	Rows = {},
	OnSelect = function(row)
		if row and row.key then
			selectedKey = row.key
			log("INFO", "Selected player titan: " .. tostring(row.name))
		end
	end,
})
playerSegment:AddSearchBar({ Placeholder = "Search player / form…", Target = playerTable })

-- Radar
local radarSegment = radarTab:AddSegment("Nearby")
radarSegment:AddParagraph({ Title = "Titan proximity map", Body = "Blips show relative horizontal positions. NPC and player titan blips use separate colours." })
local radar = radarSegment:AddRadar({
	Name = "Titan proximity",
	Range = CONFIG.RadarRange,
	Ranges = { 100, 250, 500, 800, 1200 },
	Rotate = true,
	SweepTime = 4.2,
})

-- Statistics
local statsSegment = statsTab:AddSegment("Health")
statsSegment:AddParagraph({ Title = "Selected entity telemetry", Body = "The graph samples the selected titan's current Humanoid health percentage. It is a read-only diagnostic signal." })
local healthGraph = statsSegment:AddGraph({
	Name = "Selected titan health (%)",
	Window = 60,
	Interval = 1,
	Height = 150,
	Series = {
		{
			Name = "Health %",
			Color = "Accent",
			Get = function()
				local record = getSelectedRecord()
				return record and record.HealthPercent or 0
			end,
		},
	},
})
local distanceGraph = statsSegment:AddGraph({
	Name = "Selected titan distance (studs)",
	Window = 60,
	Interval = 1,
	Height = 150,
	Series = {
		{
			Name = "Distance",
			Color = "Accent2",
			Get = function()
				local record = getSelectedRecord()
				return record and (record.Distance == math.huge and 0 or record.Distance) or 0
			end,
		},
	},
})
local statSummary = statsSegment:AddParagraph({ Title = "Session summary", Body = "No data yet." })

-- Settings
local settingsSegment = settingsTab:AddSegment("General")
settingsSegment:AddSlider({
	Name = "Scan interval",
	Description = "How often the local registry is refreshed.",
	Min = 0.25,
	Max = 3,
	Step = 0.25,
	Default = CONFIG.ScanInterval,
	Suffix = "s",
	Flag = "scan_interval",
	Callback = function(value)
		CONFIG.ScanInterval = math.clamp(tonumber(value) or 0.75, 0.25, 3)
	end,
})
settingsSegment:AddSlider({
	Name = "Radar range",
	Description = "Horizontal radar display range in studs.",
	Min = 100,
	Max = 1200,
	Step = 50,
	Default = CONFIG.RadarRange,
	Suffix = " studs",
	Flag = "radar_range",
	Callback = function(value)
		CONFIG.RadarRange = math.clamp(tonumber(value) or 500, 100, 1200)
		if radar then radar:SetRange(CONFIG.RadarRange) end
	end,
})
settingsSegment:AddDropdown({
	Name = "UI theme",
	Options = Sypse:GetThemeNames(),
	Default = "Titan Cyan",
	Flag = "ui_theme",
	Callback = function(value)
		if type(value) == "string" then
			Sypse:SetTheme(value)
		end
	end,
})
settingsSegment:AddToggle({
	Name = "Radar enabled",
	Description = "Keep the proximity radar updating.",
	Default = true,
	Flag = "radar_enabled",
	Callback = function(value)
		CONFIG.EnableRadar = value == true
		if radar and radar.Root then
			radar.Root.Visible = CONFIG.EnableRadar
		end
	end,
})
settingsTab:AddSegment("Profiles"):AddConfigManager({ Folder = "TitanHunterStudio" })

-- Diagnostics
local diagnosticsSegment = debugTab:AddSegment("Runtime")
local diagnosticsParagraph = diagnosticsSegment:AddParagraph({ Title = "Diagnostics", Body = "Starting…" })
local console = diagnosticsSegment:AddConsole({ Height = 240, HookLogService = false, MaxLines = 300 })
diagnosticsSegment:AddButtonRow({
	{ Name = "LOG SELECTED ENTITY", Variant = "Secondary", Callback = function()
		local record = getSelectedRecord()
		if not record then
			notify("Nothing selected", "Select a titan in the registry first.", "warn")
			return
		end
		log("INFO", string.format("%s | %s | HP %.0f/%.0f | %.0f studs | %s", record.DisplayName, record.Form, record.Health, record.MaxHealth, record.Distance, record.Status))
	end },
	{ Name = "RUN DIAGNOSTICS", Variant = "Primary", Callback = function()
		scanRequested = true
		local remotes = ReplicatedStorage:FindFirstChild("TitanRemotes")
		log("INFO", "Studio=" .. tostring(RunService:IsStudio()))
		log("INFO", "Titan tag count=" .. tostring(#CollectionService:GetTagged("Titan")))
		log("INFO", "TitanRemotes folder present=" .. tostring(remotes ~= nil))
		log("INFO", "Local character present=" .. tostring(LocalPlayer.Character ~= nil))
	end },
})

--=============================================================================
-- UI update helpers
--=============================================================================

local dashboardStats = dashboardCards

local function updateSelectedInfo()
	local record = getSelectedRecord()
	if not record then
		selectedInfo:Set("No titan selected. Select a row in the registry.", "Selected titan")
		return
	end

	local ownerLine = record.Owner and (record.Owner.DisplayName .. "  (@" .. record.Owner.Name .. ")") or "NPC entity"
	local heightLine = record.HeightMeters and string.format("%.1f m", record.HeightMeters) or "unknown"
	local scaleLine = record.Scale and string.format("%.2fx", record.Scale) or "unknown"
	local body = table.concat({
		"Name: " .. record.DisplayName,
		"Category: " .. record.EntityType,
		"Form: " .. record.Form,
		"Owner: " .. ownerLine,
		string.format("Health: %.0f / %.0f (%.0f%%)", record.Health, record.MaxHealth, record.HealthPercent),
		"Distance: " .. formatDistance(record.Distance),
		"Height: " .. heightLine .. "  ·  Scale: " .. scaleLine,
		"State: " .. record.Status,
	}, "\n")
	selectedInfo:Set(body, "Selected titan")
end

local function updateUI(forceTable: boolean)
	local npcCount = 0
	local playerCount = 0
	local activeCount = 0
	for _, record in ipairs(records) do
		if record.EntityType == "PLAYER" then
			playerCount += 1
		else
			npcCount += 1
		end
		if record.Status == "ACTIVE" then
			activeCount += 1
		end
	end

	dashboardStats:Update(1, { Value = tostring(#records), Note = "registered" })
	dashboardStats:Update(2, { Value = tostring(npcCount), Note = "Titan tag" })
	dashboardStats:Update(3, { Value = tostring(playerCount), Note = "PlayerTitan attr" })
	dashboardStats:Update(4, { Value = tostring(activeCount), Note = "health > 0" })
	targetsTab:SetCount(#records)

	if forceTable or (os.clock() - lastTableRefresh) >= CONFIG.TableRefreshInterval then
		registryTable:SetRows(buildRows())
		local playerRows = {}
		for _, record in ipairs(records) do
			if record.EntityType == "PLAYER" then
				table.insert(playerRows, {
					key = record.Key,
					name = record.DisplayName,
					form = record.Form,
					health = string.format("%.0f%%", record.HealthPercent),
					distance = record.Distance == math.huge and 0 or math.floor(record.Distance + 0.5),
				})
			end
		end
		playerTable:SetRows(playerRows)
		lastTableRefresh = os.clock()
	end

	local selected = getSelectedRecord()
	local statusText = string.format(
		"Registry: %d entities  ·  NPC: %d  ·  Player: %d\nScan #%d completed %.2fs ago\nSelected: %s",
		#records,
		npcCount,
		playerCount,
		scanCount,
		os.clock() - lastScanAt,
		selected and selected.DisplayName or "none"
	)
	dashboardStatus:Set(statusText, "System status")
	updateSelectedInfo()

	local nearest = records[1]
	if nearest then
		statSummary:Set(string.format(
			"Nearest: %s (%s), %s\nSelected: %s\nTracked entities: %d\nRefresh interval: %.2fs",
			nearest.DisplayName,
			nearest.EntityType,
			formatDistance(nearest.Distance),
			selected and selected.DisplayName or "none",
			#records,
			CONFIG.ScanInterval
		), "Session summary")
	else
		statSummary:Set("No titan entities detected. Check the Titan tag and PlayerTitan attribute.", "Session summary")
	end

	local points = {}
	local localRoot = getLocalRoot()
	if localRoot then
		for _, record in ipairs(records) do
			if record.Root and record.Root.Parent then
				local offset = record.Root.Position - localRoot.Position
				table.insert(points, {
					Position = Vector2.new(offset.X, offset.Z),
					Kind = record.EntityType == "PLAYER" and "accent" or "warn",
					Label = record.DisplayName,
				})
			end
		end
	end
	if radar and radar.SetPoints and CONFIG.EnableRadar then
		pcall(radar.SetPoints, radar, points)
	end
end

--=============================================================================
-- Lifecycle and event-driven refresh hints
--=============================================================================

safeConnect(CollectionService:GetInstanceAddedSignal("Titan"), function()
	scanRequested = true
end)
safeConnect(CollectionService:GetInstanceRemovedSignal("Titan"), function()
	scanRequested = true
end)
safeConnect(Players.PlayerAdded, function(player)
	safeConnect(player.CharacterAdded, function(character)
		character:GetAttributeChangedSignal("PlayerTitan"):Connect(function()
			scanRequested = true
		end)
		scanRequested = true
	end)
end)
safeConnect(Players.PlayerRemoving, function()
	scanRequested = true
end)

for _, player in ipairs(Players:GetPlayers()) do
	if player.Character then
		safeConnect(player.Character:GetAttributeChangedSignal("PlayerTitan"), function()
			scanRequested = true
		end)
	end
	safeConnect(player.CharacterAdded, function(character)
		safeConnect(character:GetAttributeChangedSignal("PlayerTitan"), function()
			scanRequested = true
		end)
		scanRequested = true
	end)
end

log("OK", "Titan Monitor initialised in Studio.")
notify("Titan Monitor ready", "NPC and player titan registry started.", "ok")

-- One bounded polling loop; no per-frame scanner is created.
task.spawn(function()
	while alive do
		local startedAt = os.clock()
		if scanRequested or (startedAt - lastScanAt) >= CONFIG.ScanInterval then
			scanRequested = false
			local ok, err = xpcall(scanNow, debug.traceback)
			if not ok then
				lastError = tostring(err)
				log("ERR", "Scan failed: " .. lastError)
			else
				updateUI(false)
			end
		end
		task.wait(math.max(0.1, CONFIG.ScanInterval))
	end
end)

safeConnect(script.Destroying, function()
	alive = false
	for _, connection in ipairs(connections) do
		if connection.Connected then
			connection:Disconnect()
		end
	end
	pcall(function() Sypse:Destroy() end)
end)

-- Initial synchronous scan so the registry is populated as soon as the UI opens.
local initialOK, initialErr = xpcall(scanNow, debug.traceback)
if initialOK then
	updateUI(true)
else
	lastError = tostring(initialErr)
	log("ERR", "Initial scan failed: " .. lastError)
end

diagnosticsParagraph:Set(
	"Studio guard: PASS\nSypse API: loaded\nTitan tag source: " .. tostring(#CollectionService:GetTagged("Titan")) .. " tagged instance(s)\nTracked records: " .. tostring(#records) .. "\nLast error: " .. (lastError ~= "" and lastError or "none"),
	"Diagnostics"
)

log("INFO", "Ready. This client monitor does not issue gameplay remotes or modify character movement.")
