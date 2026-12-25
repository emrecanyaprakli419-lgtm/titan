--!strict
--[[
	DevQA_ClientOnly/Modules/CombatQA.luau
	Client-Side savaş olayı kaydedicisi, Nape (zayıf nokta) raycast görüş testi
	ve yerel hasar hesaplama simülasyonu.
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Config = require(Core:WaitForChild("Config"))
local Types = require(Core:WaitForChild("Types"))
local Logger = require(Core:WaitForChild("Logger"))
local GameAdapter = require(Core:WaitForChild("GameAdapter"))

type CombatEvent = Types.CombatEvent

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

return CombatQA
