--[[
	Detective V15 — versión CLIENTE, pensada para MÓVIL (funciona igual en PC)
	Mide el recorrido de cada jugador durante la ronda de oscuridad.

	· Cada jugador se muestra como "DisplayName / UserName".
	· Detector: resalta en ROJO al que más se mueve (cuerpo + etiqueta).
	· Panel escalado a tu pantalla, se puede arrastrar y plegar con "–".
	· Clic/tap en una fila para resaltar a ese jugador a mano.
]]

if getgenv then
	pcall(function()
		for _, k in ipairs({"DetectiveV15","DetectiveV14","DetectiveV13",
			"DetectiveV12","DetectiveV11","DetectiveV10"}) do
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
local LIVE_DELAY = 0.3
local BASE_W, BASE_H = 400, 452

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
	compact = false,
}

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
	if not player or player.Parent ~= Players then return nil, "salió de la partida" end
	local char = player.Character
	if not char or not char.Parent then return nil, "personaje no disponible" end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = getRoot(char)
	if not root then return nil, "personaje no disponible" end
	if hum and hum.Health <= 0 then return nil, "personaje no disponible" end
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
		bb.Size = UDim2.fromOffset(240, 38)
		bb.StudsOffset = Vector3.new(0, 2.6, 0)
		bb.AlwaysOnTop = true
		bb.Parent = head
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 15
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

local function begin()
	if STATE.active then return end
	clearHighlight()
	STATE.entries = {}
	STATE.accumulator = 0
	STATE.lastLive = 0
	STATE.startedAt = os.clock()
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer or STATE.includeSelf then
			addEntry(player)
		end
	end
	STATE.active = true
	STATE.connection = RunService.Heartbeat:Connect(function(dt)
		if not STATE.active then return end
		STATE.accumulator += dt
		if STATE.accumulator >= STATE.interval then
			STATE.accumulator %= STATE.interval
			tick()
			detectorPass()
		end
	end)
	print("[Detective V15] inicio")
	refresh()
end

local function cancel()
	STATE.active = false
	if STATE.connection then
		STATE.connection:Disconnect()
		STATE.connection = nil
	end
	clearHighlight()
	STATE.entries = {}
	STATE.accumulator = 0
	refresh()
end

local function finish()
	if not STATE.active then return end
	STATE.active = false
	if STATE.connection then
		STATE.connection:Disconnect()
		STATE.connection = nil
	end
	tick()
	local report = {duration = os.clock() - STATE.startedAt, compared = {}, incomplete = {}}
	for uid, entry in pairs(STATE.entries) do
		if entry.invalid then
			table.insert(report.incomplete, {
				userId = uid, label = entry.label, reason = entry.invalid, samples = entry.samples,
			})
		else
			table.insert(report.compared, {
				userId = uid, label = entry.label,
				displacement = (entry.last - entry.first).Magnitude,
				distanceTravelled = entry.travel, teleports = entry.teleports,
				samples = entry.samples,
			})
		end
	end
	table.sort(report.compared, function(a, b)
		if a.distanceTravelled == b.distanceTravelled then return a.label < b.label end
		return a.distanceTravelled > b.distanceTravelled
	end)
	table.sort(report.incomplete, function(a, b) return a.label < b.label end)
	STATE.entries = {}
	STATE.accumulator = 0
	if report.compared[1] then
		focusPlayer(report.compared[1].userId)
	end
	refresh()
	return report
end

local function buildText(report)
	local out = {("V15 | %.2f s | %d comparados | %d incompletos")
		:format(report.duration, #report.compared, #report.incomplete)}
	for i, row in ipairs(report.compared) do
		table.insert(out, ("%s%s | recorrido %.1f | Δ %.1f | saltos %d")
			:format(i == 1 and "▶ " or "", row.label, row.distanceTravelled,
				row.displacement, row.teleports))
	end
	for _, row in ipairs(report.incomplete) do
		table.insert(out, ("%s | incompleto: %s"):format(row.label, row.reason))
	end
	return table.concat(out, "\n")
end

local function printReport(report)
	print(("V15 | %.2f s | %d comparados | %d incompletos")
		:format(report.duration, #report.compared, #report.incomplete))
	for i, row in ipairs(report.compared) do
		print(("%s%s | recorrido %.2f | Δ %.2f | saltos %d")
			:format(i == 1 and "▶ " or "", row.label, row.distanceTravelled,
				row.displacement, row.teleports))
	end
	for _, row in ipairs(report.incomplete) do
		warn(("V15 | %s: %s"):format(row.label, row.reason))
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
local gui = new("ScreenGui", {
	Name = "DetectiveV15", ResetOnSpawn = false,
	IgnoreGuiInset = false, DisplayOrder = 999,
}, parentGui)

local frame = new("Frame", {
	Size = UDim2.fromOffset(BASE_W, BASE_H),
	Position = UDim2.new(0.5, 0, 0, 8),
	AnchorPoint = Vector2.new(0.5, 0),
	BackgroundColor3 = Color3.fromRGB(22, 22, 26),
	BorderSizePixel = 0,
}, gui)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, frame)
new("UIStroke", {Color = Color3.fromRGB(58, 58, 68), Thickness = 1}, frame)

local uiScale = new("UIScale", {Scale = 1}, frame)

local bar = new("Frame", {
	Size = UDim2.new(1, 0, 0, 40),
	BackgroundColor3 = Color3.fromRGB(32, 32, 38),
	BorderSizePixel = 0,
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, bar)

new("TextLabel", {
	Size = UDim2.new(1, -100, 1, 0), Position = UDim2.new(0, 12, 0, 0),
	BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 14,
	TextColor3 = Color3.fromRGB(235, 235, 240),
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "Detective V15 · móvil",
}, bar)

local compactBtn = new("TextButton", {
	Size = UDim2.fromOffset(32, 30), Position = UDim2.new(1, -72, 0, 5),
	BackgroundColor3 = Color3.fromRGB(52, 52, 60), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 18, Text = "–",
	TextColor3 = Color3.fromRGB(235, 235, 240),
}, bar)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, compactBtn)

local closeBtn = new("TextButton", {
	Size = UDim2.fromOffset(32, 30), Position = UDim2.new(1, -36, 0, 5),
	BackgroundColor3 = Color3.fromRGB(52, 52, 60), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 18, Text = "×",
	TextColor3 = Color3.fromRGB(235, 235, 240),
}, bar)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, closeBtn)

local status = new("TextLabel", {
	Size = UDim2.new(1, -24, 0, 22), Position = UDim2.new(0, 12, 0, 46),
	BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 13,
	TextColor3 = Color3.fromRGB(170, 170, 180),
	TextXAlignment = Enum.TextXAlignment.Left, Text = "Inactivo",
}, frame)

local btnRow = new("Frame", {
	Size = UDim2.new(1, -24, 0, 40), Position = UDim2.new(0, 12, 0, 70),
	BackgroundTransparency = 1,
}, frame)
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
}, btnRow)

local function makeBtn(text, color)
	local b = new("TextButton", {
		Size = UDim2.new(1/3, -4, 1, 0), BackgroundColor3 = color,
		BorderSizePixel = 0, Font = Enum.Font.GothamBold, TextSize = 14,
		Text = text, TextColor3 = Color3.fromRGB(245, 245, 250),
	}, btnRow)
	new("UICorner", {CornerRadius = UDim.new(0, 8)}, b)
	return b
end

local startBtn = makeBtn("Iniciar", Color3.fromRGB(38, 110, 60))
local finishBtn = makeBtn("Finalizar", Color3.fromRGB(40, 80, 150))
local cancelBtn = makeBtn("Cancelar", Color3.fromRGB(120, 45, 45))

local optRow = new("Frame", {
	Size = UDim2.new(1, -24, 0, 32), Position = UDim2.new(0, 12, 0, 116),
	BackgroundTransparency = 1,
}, frame)

local selfBtn = new("TextButton", {
	Size = UDim2.fromOffset(140, 32), BackgroundColor3 = Color3.fromRGB(34, 34, 40),
	BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 13,
	Text = "Incluirme: sí", TextColor3 = Color3.fromRGB(220, 220, 230),
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, selfBtn)

local intBox = new("TextBox", {
	Size = UDim2.fromOffset(110, 32), Position = UDim2.fromOffset(148, 0),
	BackgroundColor3 = Color3.fromRGB(34, 34, 40), BorderSizePixel = 0,
	Font = Enum.Font.Gotham, TextSize = 13, Text = "0.1 s",
	TextColor3 = Color3.fromRGB(220, 220, 230), ClearTextOnFocus = false,
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, intBox)

local detBtn = new("TextButton", {
	Size = UDim2.fromOffset(104, 32), Position = UDim2.fromOffset(266, 0),
	BackgroundColor3 = Color3.fromRGB(34, 34, 40), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 13, Text = "Detector: no",
	TextColor3 = Color3.fromRGB(220, 220, 230),
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, detBtn)

local results = new("ScrollingFrame", {
	Size = UDim2.new(1, -24, 0, 242), Position = UDim2.new(0, 12, 0, 154),
	BackgroundColor3 = Color3.fromRGB(28, 28, 33), BorderSizePixel = 0,
	CanvasSize = UDim2.new(0, 0, 0, 0), ScrollBarThickness = 6,
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, results)
new("UIListLayout", {Padding = UDim.new(0, 4)}, results)
new("UIPadding", {
	PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6),
}, results)

local copyBtn = new("TextButton", {
	Size = UDim2.new(1, -24, 0, 38), Position = UDim2.new(0, 12, 0, 402),
	BackgroundColor3 = Color3.fromRGB(45, 45, 52), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 13, Text = "Copiar último informe",
	TextColor3 = Color3.fromRGB(235, 235, 240),
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, copyBtn)

local lastReport = nil

-- escala al tamaño de la pantalla
local camera = workspace.CurrentCamera
local function fit()
	local v = camera and camera.ViewportSize or Vector2.new(1280, 720)
	if v.X <= 0 or v.Y <= 0 then v = Vector2.new(1280, 720) end
	local scale = math.min(1, (v.X * 0.92) / BASE_W, (v.Y * 0.86) / BASE_H)
	uiScale.Scale = math.max(scale, 0.5)
	frame.Position = UDim2.new(0.5, 0, 0, 8)
	frame.AnchorPoint = Vector2.new(0.5, 0)
end
fit()
if camera then
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
end
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	camera = workspace.CurrentCamera
	fit()
end)

local function clearRows()
	for _, child in ipairs(results:GetChildren()) do
		if child:IsA("Frame") or child:IsA("TextLabel") or child:IsA("TextButton") then
			child:Destroy()
		end
	end
end

local function makeRow(text, color, uid, bold)
	local lbl = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1,
		AutoButtonColor = false, BorderSizePixel = 0,
		Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
		TextSize = 13, TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
		Text = text,
	}, results)
	if uid then
		lbl.Activated:Connect(function() focusPlayer(uid) end)
	end
	return lbl
end

local function renderReport(report)
	clearRows()
	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 12,
		TextColor3 = Color3.fromRGB(200, 200, 210),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = ("%.1f s · %d comparados · %d incompletos")
			:format(report.duration, #report.compared, #report.incomplete),
	}, results)
	for i, row in ipairs(report.compared) do
		local isTop = (i == 1)
		local color = isTop and Color3.fromRGB(255, 85, 85)
			or (row.teleports > 0 and Color3.fromRGB(240, 190, 90) or Color3.fromRGB(120, 210, 150))
		makeRow(("%s%s\nrecorrido %.1f · Δ %.1f · saltos %d")
			:format(isTop and "▶ " or "", row.label, row.distanceTravelled,
				row.displacement, row.teleports),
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
		if entry.invalid then
			table.insert(invalid, entry)
		else
			table.insert(valid, entry)
		end
	end
	table.sort(valid, function(a, b)
		if a.travel == b.travel then return a.label < b.label end
		return a.travel > b.travel
	end)
	table.sort(invalid, function(a, b) return a.label < b.label end)
	return valid, invalid
end

local function renderLive()
	if not STATE.active then return end
	clearRows()
	local valid, invalid = liveLists()
	local hasLeader = STATE.detector and valid[1] ~= nil and valid[1].travel >= DETECTOR_MIN

	if #valid == 0 and #invalid == 0 then
		new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1,
			Font = Enum.Font.Gotham, TextSize = 13,
			TextColor3 = Color3.fromRGB(150, 150, 160),
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
			Text = "Sala vacía.",
		}, results)
		return
	end
	if #valid == 0 then
		new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold, TextSize = 13,
			TextColor3 = Color3.fromRGB(240, 190, 90),
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
			Text = "Nadie con personaje todavía. Se medirá en cuanto aparezcan.",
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
		local valid = liveLists()
		local total = #Players:GetPlayers()
		if #valid > 0 then
			status.Text = ("Registrando… %.1f s · %d midiendo / %d en sala")
				:format(os.clock() - STATE.startedAt, #valid, total)
			status.TextColor3 = Color3.fromRGB(120, 210, 150)
		else
			status.Text = ("Esperando personajes… %.1f s · %d en sala")
				:format(os.clock() - STATE.startedAt, total)
			status.TextColor3 = Color3.fromRGB(240, 190, 90)
		end
	else
		status.Text = "Inactivo"
		status.TextColor3 = Color3.fromRGB(170, 170, 180)
	end
	startBtn.BackgroundColor3 = STATE.active and Color3.fromRGB(30, 70, 42) or Color3.fromRGB(38, 110, 60)
	finishBtn.BackgroundColor3 = STATE.active and Color3.fromRGB(40, 80, 150) or Color3.fromRGB(34, 52, 85)
	selfBtn.Text = "Incluirme: " .. (STATE.includeSelf and "sí" or "no")
	detBtn.Text = "Detector: " .. (STATE.detector and "sí" or "no")
	detBtn.BackgroundColor3 = STATE.detector and Color3.fromRGB(140, 40, 40) or Color3.fromRGB(34, 34, 40)

	if STATE.active then
		local now = os.clock()
		if now - STATE.lastLive >= LIVE_DELAY then
			STATE.lastLive = now
			renderLive()
		end
	end
end

local function doFinish()
	local report = finish()
	if not report then return end
	lastReport = report
	printReport(report)
	renderReport(report)
end

local function toggleDetector()
	STATE.detector = not STATE.detector
	if not STATE.detector then clearHighlight() end
	refresh()
end

local function setCompact(value)
	STATE.compact = value
	status.Visible = not value
	btnRow.Visible = not value
	optRow.Visible = not value
	results.Visible = not value
	copyBtn.Visible = not value
	compactBtn.Text = value and "+" or "–"
	frame.Size = UDim2.fromOffset(BASE_W, value and 40 or BASE_H)
end

startBtn.Activated:Connect(begin)
finishBtn.Activated:Connect(doFinish)
cancelBtn.Activated:Connect(function()
	cancel()
	clearRows()
end)
selfBtn.Activated:Connect(function()
	STATE.includeSelf = not STATE.includeSelf
	refresh()
end)
detBtn.Activated:Connect(toggleDetector)
compactBtn.Activated:Connect(function() setCompact(not STATE.compact) end)
intBox.FocusLost:Connect(function()
	local value = tonumber((intBox.Text:gsub("[^%d%.]", "")))
	if value and value >= 0.05 and value <= 1 then
		STATE.interval = value
	else
		value = STATE.interval
	end
	intBox.Text = ("%.2f s"):format(value)
end)
copyBtn.Activated:Connect(function()
	if not lastReport or not setclipboard then return end
	pcall(setclipboard, buildText(lastReport))
end)
closeBtn.Activated:Connect(function()
	if getgenv().DetectiveV15 then getgenv().DetectiveV15:Destroy() end
end)

UserInputService.InputBegan:Connect(function(input, _)
	if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
	if UserInputService:GetFocusedTextBox() then return end
	local k = input.KeyCode
	if k == Enum.KeyCode.P then
		begin()
	elseif k == Enum.KeyCode.O then
		doFinish()
	elseif k == Enum.KeyCode.L then
		cancel()
		clearRows()
	elseif k == Enum.KeyCode.K then
		toggleDetector()
	end
end)

-- arrastre por la barra superior (ratón o dedo)
local dragging, dragStart, startPos
bar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = frame.Position
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if not dragging then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch then
		local delta = input.Position - dragStart
		frame.Position = UDim2.new(0.5, startPos.X.Offset + delta.X, 0, startPos.Y.Offset + delta.Y)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

RunService.RenderStepped:Connect(function()
	if STATE.active then refresh() end
end)

Players.PlayerAdded:Connect(function(p)
	if STATE.active and (p ~= LocalPlayer or STATE.includeSelf) then
		addEntry(p)
	end
end)
Players.PlayerRemoving:Connect(function(p)
	local entry = STATE.entries[p.UserId]
	if entry then entry.invalid = "salió de la partida" end
	removeHighlightFor(p.UserId)
	if STATE.highlighted == p.UserId then STATE.highlighted = nil end
end)

local API = {
	Begin = begin,
	Finish = doFinish,
	Print = printReport,
	Cancel = cancel,
	Detect = toggleDetector,
	Destroy = function()
		cancel()
		clearHighlight()
		gui:Destroy()
		if getgenv then getgenv().DetectiveV15 = nil end
	end,
}

if getgenv then getgenv().DetectiveV15 = API end

refresh()
print("[Detective V15] cargado. Escala", uiScale.Scale)
