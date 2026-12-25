--!strict
--[[
	DevQA_ClientOnly/UI/Components.luau
]]

local Theme = require(script.Parent:WaitForChild("Theme"))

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

return Components
