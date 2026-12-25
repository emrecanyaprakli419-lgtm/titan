--!strict
--[[
	DevQA_ClientOnly/Core/Logger.luau
	Yerel ring-buffer günlüğü + LogService.MessageOut / ScriptContext.Error
	hata yakalayıcısı (tamamen istemci tarafı, sunucuya veri göndermez).
]]

local LogService = game:GetService("LogService")
local ScriptContext = game:GetService("ScriptContext")

local Config = require(script.Parent:WaitForChild("Config"))
local Types = require(script.Parent:WaitForChild("Types"))

type LogLevel = Types.LogLevel
type LogEntry = Types.LogEntry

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

return Logger
