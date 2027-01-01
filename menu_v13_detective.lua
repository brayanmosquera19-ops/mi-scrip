--[[
	Detective V13 · DIAGNÓSTICO
	Teclas: P = iniciar, O = finalizar, L = cancelar, K = detector, T = prueba
	Mira el contador "latido" del título: si no sube, RenderStepped no corre.
	Mira "hb" en la prueba: si no sube, Heartbeat no corre en tu ejecutor.
]]

print("[Detective V13] script cargado OK", os.date("%H:%M:%S"))

if getgenv then
	pcall(function()
		for _, k in ipairs({"DetectiveV13","DetectiveV12","DetectiveV11","DetectiveV10"}) do
			if getgenv()[k] then getgenv()[k]:Destroy() end
		end
	end)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

local TELEPORT_THRESHOLD = 20
local DETECTOR_MIN = 1.0
local LIVE_RENDER_DELAY = 0.3

local STATE = {
	interval = 0.1,
	includeSelf = true,
	active = false,
	entries = {},
	accumulator = 0,
	connection = nil,
	startedAt = 0,
	detector = false,
	highlighted = nil,
	highlights = {},
	lastLive = 0,
}

local aliveCount = 0
local hbCount = 0
local debugLines = {}

local function getRoot(char)
	if not char then return nil end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp then return hrp end
	if char.PrimaryPart then return char.PrimaryPart end
	return char:FindFirstChildWhichIsA("BasePart")
end

local function labelFor(player)
	local display = player.DisplayName
	if display and display ~= "" and display ~= player.Name then
		return ("%s / %s"):format(display, player.Name)
	end
	return player.Name
end

local function sample(player)
	if not player or player.Parent ~= Players then return nil, "fuera" end
	local char = player.Character
	if not char or not char.Parent then return nil, "sin personaje" end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = getRoot(char)
	if not root then return nil, "sin personaje" end
	if hum and hum.HumanoidStateType == Enum.HumanoidStateType.Dead then return nil, "muerto" end
	if hum and hum.Health <= 0 then return nil, "muerto" end
	return {char = char, position = root.Position}
end

-- ===================== RESALTADO =====================

local function removeHighlightFor(uid)
	local data = STATE.highlights[uid]
	if data then
		if data.highlight then data.highlight:Destroy() end
		if data.billboard then data.billboard:Destroy() end
		STATE.highlights[uid] = nil
	end
end

local function clearHighlight()
	for uid in pairs(STATE.highlights) do
		removeHighlightFor(uid)
	end
	STATE.highlights = {}
	STATE.highlighted = nil
end

local hooked = {}

local function applyHighlight(player)
	if not player or player.Parent ~= Players then return end
	local char = player.Character
	if not char or not char.Parent then return end
	local data = STATE.highlights[player.UserId]
	if data and data.character == char then return end
	removeHighlightFor(player.UserId)

	local hl = Instance.new("Highlight")
	hl.FillColor = Color3.fromRGB(255, 40, 40)
	hl.OutlineColor = Color3.fromRGB(255, 130, 130)
	hl.FillTransparency = 0.4
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Adornee = char
	hl.Parent = char

	local head = char:FindFirstChild("Head")
	local bb
	if head then
		bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(220, 34)
		bb.StudsOffset = Vector3.new(0, 2.6, 0)
		bb.AlwaysOnTop = true
		bb.Parent = head
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 14
		lbl.TextColor3 = Color3.fromRGB(255, 80, 80)
		lbl.TextStrokeTransparency = 0.3
		lbl.Text = "▶ " .. labelFor(player)
		lbl.Parent = bb
	end

	STATE.highlights[player.UserId] = {highlight = hl, billboard = bb, character = char}

	if not hooked[player.UserId] then
		hooked[player.UserId] = true
		player.CharacterAdded:Connect(function()
			task.wait(0.6)
			if STATE.highlighted == player.UserId then
				applyHighlight(player)
			end
		end)
	end
end

local function focusPlayer(uid)
	local player = Players:GetPlayerByUserId(uid)
	if not player then return end
	clearHighlight()
	STATE.highlighted = uid
	applyHighlight(player)
end

-- ===================== MUESTREO =====================

local function tick()
	for _, entry in pairs(STATE.entries) do
		if entry.invalid then
			local current = sample(entry.player)
			if current then
				entry.invalid = nil
				entry.character = current.char
				entry.first = current.position
				entry.last = current.position
				entry.samples = 1
			end
		else
			local current, reason = sample(entry.player)
			if not current or current.char ~= entry.character then
				entry.invalid = reason or "cambió de personaje"
			else
				local step = (current.position - entry.last).Magnitude
				entry.travel += step
				if step > TELEPORT_THRESHOLD then
					entry.teleports += 1
				end
				entry.last = current.position
				entry.samples += 1
			end
		end
	end
end

local function addEntry(player)
	if not player or STATE.entries[player.UserId] then return end
	local first, reason = sample(player)
	STATE.entries[player.UserId] = {
		player = player, name = player.Name, display = player.DisplayName,
		label = labelFor(player),
		character = first and first.char,
		first = first and first.position,
		last = first and first.position,
		travel = 0, teleports = 0, samples = first and 1 or 0,
		invalid = first and nil or reason,
	}
end

local function detectorPass()
	if not STATE.detector or not STATE.active then return end
	local best, bestTravel = nil, DETECTOR_MIN
	for _, entry in pairs(STATE.entries) do
		if not entry.invalid and entry.travel > bestTravel then
			best, bestTravel = entry, entry.travel
		end
	end
	if not best then
		if STATE.highlighted then clearHighlight() end
		return
	end
	if STATE.highlighted == best.player.UserId then
		applyHighlight(best.player)
		return
	end
	clearHighlight()
	STATE.highlighted = best.player.UserId
	applyHighlight(best.player)
end

local refresh
local renderLive
local dbg

local function begin()
	if STATE.active then dbg("ya estaba activo") return end
	clearHighlight()
	STATE.entries = {}
	STATE.accumulator = 0
	STATE.lastLive = 0
	STATE.startedAt = os.clock()
	local total = 0
	for _, player in ipairs(Players:GetPlayers()) do
		total += 1
		if player ~= LocalPlayer or STATE.includeSelf then
			addEntry(player)
		end
	end
	dbg(("begin(): %d jugadores en sala, %d entradas creadas"):format(total, (function()
		local n = 0 for _ in pairs(STATE.entries) do n += 1 end return n end)()))
	STATE.active = true
	STATE.connection = RunService.Heartbeat:Connect(function(dt)
		hbCount += 1
		if not STATE.active then return end
		STATE.accumulator += dt
		if STATE.accumulator >= STATE.interval then
			STATE.accumulator %= STATE.interval
			tick()
			detectorPass()
		end
	end)
	renderLive()
	refresh()
end

local function cancel()
	STATE.active = false
	if STATE.connection then STATE.connection:Disconnect() STATE.connection = nil end
	clearHighlight()
	STATE.entries = {}
	STATE.accumulator = 0
	dbg("cancelado")
	refresh()
end

local function finish()
	if not STATE.active then dbg("finish() ignorado: no está activo") return end
	STATE.active = false
	if STATE.connection then STATE.connection:Disconnect() STATE.connection = nil end
	tick()
	local report = {duration = os.clock() - STATE.startedAt, compared = {}, incomplete = {}}
	for uid, entry in pairs(STATE.entries) do
		if entry.invalid then
			table.insert(report.incomplete, {userId = uid, label = entry.label,
				reason = entry.invalid, samples = entry.samples})
		else
			table.insert(report.compared, {userId = uid, label = entry.label,
				displacement = (entry.last - entry.first).Magnitude,
				distanceTravelled = entry.travel, teleports = entry.teleports,
				samples = entry.samples})
		end
	end
	table.sort(report.compared, function(a, b)
		if a.distanceTravelled == b.distanceTravelled then return a.label < b.label end
		return a.distanceTravelled > b.distanceTravelled
	end)
	table.sort(report.incomplete, function(a, b) return a.label < b.label end)
	STATE.entries = {}
	STATE.accumulator = 0
	if report.compared[1] then focusPlayer(report.compared[1].userId) end
	dbg(("finish(): %d comparados, %d incompletos"):format(#report.compared, #report.incomplete))
	refresh()
	return report
end

local function printReport(report)
	print(("[V13] informe | %.2f s | %d comparados | %d incompletos")
		:format(report.duration, #report.compared, #report.incomplete))
	for i, row in ipairs(report.compared) do
		print(("%s%s | Δ %.2f | recorrido %.2f | saltos %d"):format(
			i == 1 and "▶ " or "", row.label, row.displacement, row.distanceTravelled, row.teleports))
	end
	for _, row in ipairs(report.incomplete) do
		warn(("[V13] %s: %s"):format(row.label, row.reason))
	end
end

-- ===================== INTERFAZ =====================

local function new(class, props, parent)
	local inst = Instance.new(class)
	for k, v in pairs(props) do inst[k] = v end
	inst.Parent = parent
	return inst
end

local parentGui = (gethui and gethui()) or LocalPlayer:WaitForChild("PlayerGui")
print("[Detective V13] gui parent =", tostring(parentGui))

local gui = new("ScreenGui", {
	Name = "DetectiveV13", ResetOnSpawn = false,
	IgnoreGuiInset = true, DisplayOrder = 5000,
}, parentGui)

local frame = new("Frame", {
	Size = UDim2.fromOffset(400, 540),
	Position = UDim2.new(0, 24, 0, 90),
	BackgroundColor3 = Color3.fromRGB(22, 22, 26),
	BorderSizePixel = 0, Active = true, ZIndex = 2,
}, gui)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, frame)
new("UIStroke", {Color = Color3.fromRGB(58, 58, 68), Thickness = 1}, frame)

local bar = new("Frame", {
	Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = Color3.fromRGB(32, 32, 38),
	BorderSizePixel = 0, ZIndex = 3,
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, bar)

local title = new("TextLabel", {
	Size = UDim2.new(1, -70, 1, 0), Position = UDim2.new(0, 12, 0, 0),
	BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13,
	TextColor3 = Color3.fromRGB(235, 235, 240),
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "Detective V13 · latido 0",
	ZIndex = 3,
}, bar)

local closeBtn = new("TextButton", {
	Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -32, 0, 4),
	BackgroundColor3 = Color3.fromRGB(52, 52, 60), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 16, Text = "×",
	TextColor3 = Color3.fromRGB(235, 235, 240), ZIndex = 3,
}, bar)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, closeBtn)

local status = new("TextLabel", {
	Size = UDim2.new(1, -24, 0, 20), Position = UDim2.new(0, 12, 0, 42),
	BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 13,
	TextColor3 = Color3.fromRGB(170, 170, 180),
	TextXAlignment = Enum.TextXAlignment.Left, Text = "Inactivo",
}, frame)

local btnRow = new("Frame", {
	Size = UDim2.new(1, -24, 0, 32), Position = UDim2.new(0, 12, 0, 66),
	BackgroundTransparency = 1,
}, frame)
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 5),
}, btnRow)

local function makeBtn(text, color)
	local b = new("TextButton", {
		Size = UDim2.new(0.25, -4, 1, 0), BackgroundColor3 = color,
		BorderSizePixel = 0, Font = Enum.Font.GothamBold, TextSize = 12,
		Text = text, TextColor3 = Color3.fromRGB(245, 245, 250),
	}, btnRow)
	new("UICorner", {CornerRadius = UDim.new(0, 6)}, b)
	return b
end

local startBtn = makeBtn("Iniciar", Color3.fromRGB(38, 110, 60))
local finishBtn = makeBtn("Final", Color3.fromRGB(40, 80, 150))
local cancelBtn = makeBtn("Cancel", Color3.fromRGB(120, 45, 45))
local testBtn = makeBtn("Test", Color3.fromRGB(90, 70, 130))

local optRow = new("Frame", {
	Size = UDim2.new(1, -24, 0, 24), Position = UDim2.new(0, 12, 0, 108),
	BackgroundTransparency = 1,
}, frame)

local selfBtn = new("TextButton", {
	Size = UDim2.fromOffset(140, 24), BackgroundColor3 = Color3.fromRGB(34, 34, 40),
	BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 12,
	Text = "Incluirme: sí", TextColor3 = Color3.fromRGB(220, 220, 230),
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, selfBtn)

local intBox = new("TextBox", {
	Size = UDim2.fromOffset(110, 24), Position = UDim2.fromOffset(148, 0),
	BackgroundColor3 = Color3.fromRGB(34, 34, 40), BorderSizePixel = 0,
	Font = Enum.Font.Gotham, TextSize = 12, Text = "0.1 s",
	TextColor3 = Color3.fromRGB(220, 220, 230), ClearTextOnFocus = false,
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, intBox)

local detBtn = new("TextButton", {
	Size = UDim2.fromOffset(104, 24), Position = UDim2.fromOffset(266, 0),
	BackgroundColor3 = Color3.fromRGB(34, 34, 40), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 12, Text = "Detector: no",
	TextColor3 = Color3.fromRGB(220, 220, 230),
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, detBtn)

local results = new("ScrollingFrame", {
	Size = UDim2.new(1, -24, 0, 250), Position = UDim2.new(0, 12, 0, 142),
	BackgroundColor3 = Color3.fromRGB(28, 28, 33), BorderSizePixel = 0,
	CanvasSize = UDim2.new(0, 0, 0, 0), ScrollBarThickness = 4,
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, results)
new("UIListLayout", {Padding = UDim.new(0, 4)}, results)
new("UIPadding", {
	PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6),
}, results)

local debugLabel = new("TextLabel", {
	Size = UDim2.new(1, -24, 0, 96), Position = UDim2.new(0, 12, 0, 400),
	BackgroundColor3 = Color3.fromRGB(14, 14, 16), BorderSizePixel = 0,
	Font = Enum.Font.Code, TextSize = 11, TextWrapped = true,
	TextColor3 = Color3.fromRGB(255, 140, 140),
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	Text = "",
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, debugLabel)
new("UIPadding", {PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 6)}, debugLabel)

local copyBtn = new("TextButton", {
	Size = UDim2.new(1, -24, 0, 30), Position = UDim2.new(0, 12, 0, 502),
	BackgroundColor3 = Color3.fromRGB(45, 45, 52), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 13, Text = "Copiar informe",
	TextColor3 = Color3.fromRGB(235, 235, 240),
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, copyBtn)

local lastReport = nil

dbg = function(msg)
	local line = ("%s  %s"):format(os.date("%H:%M:%S"), tostring(msg))
	print("[Detective V13]", line)
	table.insert(debugLines, line)
	while #debugLines > 7 do table.remove(debugLines, 1) end
	if debugLabel then
		debugLabel.Text = table.concat(debugLines, "\n")
	end
end

local function safe(name, fn)
	local ok, err = pcall(fn)
	if not ok then
		dbg("ERROR en " .. name .. ": " .. tostring(err))
	end
end

local function clearRows()
	for _, child in ipairs(results:GetChildren()) do
		if child:IsA("TextLabel") or child:IsA("TextButton") then child:Destroy() end
	end
end

local function makeRow(text, color, uid, bold)
	local lbl = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1,
		AutoButtonColor = false, BorderSizePixel = 0,
		Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
		TextSize = 12, TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Text = text,
	}, results)
	if uid then
		lbl.MouseButton1Click:Connect(function() focusPlayer(uid) end)
	end
	return lbl
end

local function renderReport(report)
	clearRows()
	for i, row in ipairs(report.compared) do
		local isTop = (i == 1)
		local color = isTop and Color3.fromRGB(255, 85, 85)
			or (row.teleports > 0 and Color3.fromRGB(240, 190, 90) or Color3.fromRGB(120, 210, 150))
		makeRow(("%s%s\nrecorrido %.1f · Δ %.1f · saltos %d")
			:format(isTop and "▶ " or "", row.label, row.distanceTravelled, row.displacement, row.teleports),
			color, row.userId, isTop)
	end
	for _, row in ipairs(report.incomplete) do
		makeRow(("%s · incompleto: %s"):format(row.label, row.reason),
			Color3.fromRGB(170, 130, 130), row.userId, false)
	end
end

local function liveLists()
	local valid, invalid = {}, {}
	for _, entry in pairs(STATE.entries) do
		if entry.invalid then table.insert(invalid, entry) else table.insert(valid, entry) end
	end
	table.sort(valid, function(a, b)
		if a.travel == b.travel then return a.label < b.label end
		return a.travel > b.travel
	end)
	table.sort(invalid, function(a, b) return a.label < b.label end)
	return valid, invalid
end

renderLive = function()
	if not STATE.active then return end
	clearRows()
	local valid, invalid = liveLists()
	local hasLeader = STATE.detector and valid[1] and valid[1].travel >= DETECTOR_MIN

	if #valid == 0 and #invalid == 0 then
		new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1,
			Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Color3.fromRGB(150, 150, 160),
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
			Text = "Sala vacía.",
		}, results)
		return
	end
	if #valid == 0 then
		new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Color3.fromRGB(240, 190, 90),
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
			Text = "Nadie con personaje. Reintentando…",
		}, results)
	end
	for i, entry in ipairs(valid) do
		local isTop = hasLeader and i == 1
		local color = isTop and Color3.fromRGB(255, 85, 85)
			or (entry.teleports > 0 and Color3.fromRGB(240, 190, 90) or Color3.fromRGB(190, 190, 200))
		makeRow(("%s%s\nrecorrido %.1f · Δ %.1f · saltos %d")
			:format(isTop and "▶ " or "", entry.label, entry.travel,
				(entry.last - entry.first).Magnitude, entry.teleports),
			color, entry.player.UserId, isTop)
	end
	for _, entry in ipairs(invalid) do
		makeRow(("%s · %s"):format(entry.label, entry.invalid),
			Color3.fromRGB(140, 120, 120), entry.player.UserId, false)
	end
end

refresh = function()
	if STATE.active then
		local valid, invalid = liveLists()
		local total = #Players:GetPlayers()
		if #valid == 0 then
			status.Text = ("Esperando… %.1f s · %d en sala"):format(os.clock() - STATE.startedAt, total)
			status.TextColor3 = Color3.fromRGB(240, 190, 90)
		else
			status.Text = ("Registrando… %.1f s · %d midiendo / %d en sala"):format(
				os.clock() - STATE.startedAt, #valid, total)
			status.TextColor3 = Color3.fromRGB(120, 210, 150)
		end
	else
		status.Text = "Inactivo"
		status.TextColor3 = Color3.fromRGB(170, 170, 180)
	end
	startBtn.BackgroundColor3 = STATE.active and Color3.fromRGB(30, 70, 42) or Color3.fromRGB(38, 110, 60)
	selfBtn.Text = "Incluirme: " .. (STATE.includeSelf and "sí" or "no")
	detBtn.Text = "Detector: " .. (STATE.detector and "sí" or "no")
	detBtn.BackgroundColor3 = STATE.detector and Color3.fromRGB(140, 40, 40) or Color3.fromRGB(34, 34, 40)
	if STATE.active then
		local now = os.clock()
		if now - STATE.lastLive >= LIVE_RENDER_DELAY then
			STATE.lastLive = now
			renderLive()
		end
	end
end

local function selfTest()
	local total, withChar, withRoot = 0, 0, 0
	for _, p in ipairs(Players:GetPlayers()) do
		total += 1
		if p.Character then
			withChar += 1
			if getRoot(p.Character) then withRoot += 1 end
		end
	end
	dbg(("TEST · hb=%d · jugadores=%d · conChar=%d · conRoot=%d · activo=%s")
		:format(hbCount, total, withChar, withRoot, tostring(STATE.active)))
	local myChar = LocalPlayer.Character
	dbg(("TEST · miChar=%s · guiParent=%s"):format(
		tostring(myChar ~= nil), tostring(gui.Parent)))
end

startBtn.MouseButton1Click:Connect(function() dbg("clic Iniciar") safe("begin", begin) end)
finishBtn.MouseButton1Click:Connect(function()
	dbg("clic Final")
	safe("finish", function()
		local r = finish()
		if r then lastReport = r printReport(r) renderReport(r) end
	end)
end)
cancelBtn.MouseButton1Click:Connect(function() dbg("clic Cancelar") safe("cancel", function() cancel() clearRows() end) end)
testBtn.MouseButton1Click:Connect(function() dbg("clic Test") safe("test", selfTest) end)
selfBtn.MouseButton1Click:Connect(function()
	STATE.includeSelf = not STATE.includeSelf refresh()
end)
detBtn.MouseButton1Click:Connect(function()
	STATE.detector = not STATE.detector
	if not STATE.detector then clearHighlight() end
	refresh()
end)
intBox.FocusLost:Connect(function()
	local v = tonumber((intBox.Text:gsub("[^%d%.]", "")))
	if v and v >= 0.05 and v <= 1 then STATE.interval = v else v = STATE.interval end
	intBox.Text = ("%.2f s"):format(v)
end)
copyBtn.MouseButton1Click:Connect(function()
	if not lastReport or not setclipboard then return end
	pcall(setclipboard, ("[V13] %d comparados"):format(#lastReport.compared))
end)
closeBtn.MouseButton1Click:Connect(function()
	if getgenv and getgenv().DetectiveV13 then getgenv().DetectiveV13:Destroy() end
end)

local dragging, dragStart, startPos
bar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true dragStart = input.Position startPos = frame.Position
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if not dragging then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch then
		local delta = input.Position - dragStart
		frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
			startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
	if UserInputService:GetFocusedTextBox() then return end
	local k = input.KeyCode
	if k == Enum.KeyCode.P then dbg("tecla P") safe("begin", begin)
	elseif k == Enum.KeyCode.O then dbg("tecla O") safe("finish", function()
		local r = finish() if r then lastReport = r printReport(r) renderReport(r) end end)
	elseif k == Enum.KeyCode.L then safe("cancel", function() cancel() clearRows() end)
	elseif k == Enum.KeyCode.K then STATE.detector = not STATE.detector refresh()
	elseif k == Enum.KeyCode.T then safe("test", selfTest)
	end
end)

RunService.RenderStepped:Connect(function()
	aliveCount += 1
	title.Text = ("Detective V13 · latido %d"):format(aliveCount)
	if STATE.active then refresh() end
end)

RunService.Heartbeat:Connect(function() hbCount += 1 end)

Players.PlayerAdded:Connect(function(p)
	if STATE.active and (p ~= LocalPlayer or STATE.includeSelf) then addEntry(p) end
end)
Players.PlayerRemoving:Connect(function(p)
	local entry = STATE.entries[p.UserId]
	if entry then entry.invalid = "fuera" end
	removeHighlightFor(p.UserId)
	if STATE.highlighted == p.UserId then STATE.highlighted = nil end
end)

local function setDetector(v)
	STATE.detector = v and true or false
	if not STATE.detector then clearHighlight() end
	refresh()
end

local API = {
	Begin = function() safe("begin", begin) end,
	Finish = function() return finish() end,
	Print = printReport,
	Cancel = cancel,
	Test = selfTest,
	Detect = setDetector,
	Destroy = function()
		cancel() clearHighlight() gui:Destroy()
		if getgenv then getgenv().DetectiveV13 = nil end
	end,
}
if getgenv then getgenv().DetectiveV13 = API end

dbg("GUI creada. Usa el botón Iniciar o la tecla P.")
refresh()
