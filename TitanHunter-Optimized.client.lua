--!strict
-- Titan Hunter | lightweight read-only client monitor
-- No combat remotes, attacks, teleportation, or physics changes.
-- Client runtime with loadstring + game:HttpGet required.
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then return end

local FLUENT_URL = "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua"
local function fetchFluent()
    local source = game:HttpGet(FLUENT_URL)
    local chunk = loadstring(source)
    assert(chunk, "Fluent compile failed")
    return chunk()
end
local ok, Fluent = pcall(fetchFluent)
if not ok or type(Fluent) ~= "table" then
    warn("[TitanHunter] Fluent could not load:", Fluent)
    return
end

local CONFIG = {
    ScanInterval = 5,
    MaxTargets = 80,
    MaxVisuals = 10,
    ESP = false,
    NPCs = true,
    PlayerTitans = true,
    MaxDistance = 700,
}
local alive = true
local records = {}
local visuals = {}
local gui = LocalPlayer:WaitForChild("PlayerGui")
local old = gui:FindFirstChild("TitanHunterOverlay")
if old then old:Destroy() end
local overlay = Instance.new("Folder")
overlay.Name = "TitanHunterOverlay"
overlay.Parent = gui

local function getRoot(model: Model): BasePart?
    local root = model:FindFirstChild("HumanoidRootPart", true)
    if root and root:IsA("BasePart") then return root end
    if model.PrimaryPart then return model.PrimaryPart end
    return model:FindFirstChildWhichIsA("BasePart", true)
end

local function getHumanoid(model: Model): Humanoid?
    return model:FindFirstChildOfClass("Humanoid") or model:FindFirstChildWhichIsA("Humanoid", true)
end

local function clearVisual(model: Model)
    local v = visuals[model]
    if not v then return end
    if v.Highlight then v.Highlight:Destroy() end
    if v.Billboard then v.Billboard:Destroy() end
    visuals[model] = nil
end

local function clearAll()
    alive = false
    for model in pairs(visuals) do clearVisual(model) end
    if overlay.Parent then overlay:Destroy() end
    Fluent:Destroy()
end

local function scan()
    table.clear(records)
    local char = LocalPlayer.Character
    local localRoot = char and char:FindFirstChild("HumanoidRootPart")
    if not localRoot or not localRoot:IsA("BasePart") then return end

    local seen = {}
    local function add(model: Model, owner: Player?)
        if #records >= CONFIG.MaxTargets or seen[model] or not model:IsDescendantOf(workspace) then return end
        seen[model] = true
        local isPlayer = owner ~= nil
        if (isPlayer and not CONFIG.PlayerTitans) or (not isPlayer and not CONFIG.NPCs) then return end
        local root = getRoot(model)
        if not root then return end
        local hum = getHumanoid(model)
        local distance = (root.Position - localRoot.Position).Magnitude
        if distance > CONFIG.MaxDistance then return end
        table.insert(records, {
            Model = model, Root = root, Humanoid = hum, Owner = owner,
            Distance = distance, IsPlayer = isPlayer,
            Health = hum and hum.MaxHealth > 0 and math.floor(hum.Health / hum.MaxHealth * 100) or 0,
        })
    end

    for _, tagged in ipairs(CollectionService:GetTagged("Titan")) do
        local model = tagged:IsA("Model") and tagged or tagged:FindFirstAncestorOfClass("Model")
        if model then add(model, Players:GetPlayerFromCharacter(model)) end
    end
    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        if character and character:GetAttribute("PlayerTitan") == true then add(character, player) end
    end
    table.sort(records, function(a, b) return a.Distance < b.Distance end)
end

local function updateVisuals()
    if not CONFIG.ESP then
        for model in pairs(visuals) do clearVisual(model) end
        return
    end
    local keep = {}
    for i = 1, math.min(#records, CONFIG.MaxVisuals) do
        local r = records[i]
        keep[r.Model] = true
        local v = visuals[r.Model]
        if not v then
            local h = Instance.new("Highlight")
            h.Adornee = r.Model
            h.DepthMode = Enum.HighlightDepthMode.Occluded
            h.FillTransparency = 0.9
            h.Parent = overlay
            local b = Instance.new("BillboardGui")
            b.Adornee = r.Root
            b.Size = UDim2.fromOffset(160, 34)
            b.StudsOffsetWorldSpace = Vector3.new(0, 6, 0)
            b.MaxDistance = CONFIG.MaxDistance
            b.AlwaysOnTop = false
            b.Parent = overlay
            local t = Instance.new("TextLabel")
            t.Size = UDim2.fromScale(1, 1)
            t.BackgroundTransparency = 0.25
            t.TextColor3 = Color3.new(1, 1, 1)
            t.TextScaled = true
            t.Font = Enum.Font.GothamSemibold
            t.Parent = b
            v = { Highlight = h, Billboard = b, Label = t }
            visuals[r.Model] = v
        end
        local color = r.IsPlayer and Color3.fromRGB(70, 220, 235) or Color3.fromRGB(255, 166, 74)
        v.Highlight.FillColor = color
        v.Highlight.OutlineColor = color
        v.Billboard.Adornee = r.Root
        v.Label.Text = string.format("%s | %s | %d%% HP | %dm",
            r.IsPlayer and "PLAYER" or "NPC",
            r.Owner and r.Owner.Name or r.Model.Name, r.Health, math.floor(r.Distance))
    end
    for model in pairs(visuals) do if not keep[model] then clearVisual(model) end end
end

local Window = Fluent:CreateWindow({
    Title = "Titan Hunter", SubTitle = "Lightweight Client Monitor",
    TabWidth = 150, Size = UDim2.fromOffset(540, 420), Acrylic = false, Theme = "Dark",
})
local Tabs = {
    Main = Window:AddTab({ Title = "Monitor", Icon = "eye" }),
    Settings = Window:AddTab({ Title = "Settings", Icon = "settings" }),
}
local status = Tabs.Main:AddParagraph({ Title = "Status", Content = "Waiting for first scan..." })
local targetList = Tabs.Main:AddParagraph({ Title = "Nearest Titans", Content = "No scan yet." })
Tabs.Main:AddButton({ Title = "Scan now", Callback = function()
    scan()
    updateVisuals()
end })
Tabs.Main:AddButton({ Title = "Unload", Callback = clearAll })
Tabs.Settings:AddToggle({ Title = "ESP overlay", Default = false, Callback = function(v)
    CONFIG.ESP = v
    updateVisuals()
end })
Tabs.Settings:AddToggle({ Title = "NPC Titans", Default = true, Callback = function(v)
    CONFIG.NPCs = v
    scan()
    updateVisuals()
end })
Tabs.Settings:AddToggle({ Title = "Player Titans", Default = true, Callback = function(v)
    CONFIG.PlayerTitans = v
    scan()
    updateVisuals()
end })
Tabs.Settings:AddSlider({ Title = "Scan interval", Default = 5, Min = 3, Max = 20, Rounding = 0,
    Callback = function(v) CONFIG.ScanInterval = v end })
Tabs.Settings:AddSlider({ Title = "Maximum distance", Default = 700, Min = 100, Max = 1500, Rounding = 0,
    Callback = function(v) CONFIG.MaxDistance = v end })

local function refreshUI()
    local lines = {}
    for i = 1, math.min(#records, 12) do
        local r = records[i]
        table.insert(lines, string.format("%d. %s — %dm — %d%% HP",
            i, r.Owner and r.Owner.Name or r.Model.Name, math.floor(r.Distance), r.Health))
    end
    status:SetDesc(string.format("Tracked: %d | ESP: %s | Interval: %ds",
        #records, CONFIG.ESP and "ON" or "OFF", CONFIG.ScanInterval))
    targetList:SetDesc(#lines > 0 and table.concat(lines, "\n") or "No titan in range.")
end

local function step()
    if not alive then return end
    local okScan, err = pcall(scan)
    if not okScan then warn("[TitanHunter] Scan error:", err) return end
    updateVisuals()
    pcall(refreshUI)
end

step()
task.spawn(function()
    while alive and not Fluent.Unloaded do
        task.wait(CONFIG.ScanInterval)
        step()
    end
    if alive then clearAll() end
end)
print("[TitanHunter] Lightweight monitor loaded.")
