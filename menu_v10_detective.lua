--[[
	Detective V10 — versión CLIENTE para ejecutores (Delta, Fluxus, etc.)
	Mide el recorrido de cada jugador durante la ronda de oscuridad.
	Ejecuta el script, pulsa "Iniciar" justo antes de que apaguen la luz
	y "Finalizar" antes de que la devuelvan.

	API (opcional, desde la barra de comandos del ejecutor):
		getgenv().DetectiveV10:Begin()
		local informe = getgenv().DetectiveV10:Finish()
		getgenv().DetectiveV10:Print(informe)
]]

if getgenv then
	pcall(function()
		if getgenv().DetectiveV10 then getgenv().DetectiveV10:Destroy() end
	end)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

local TELEPORT_THRESHOLD = 20 -- studs en una sola muestra

local STATE = {
	interval = 0.1,
	includeSelf = true,
	active = false,
	entries = {},
	accumulator = 0,
	connection = nil,
	startedAt = 0,
}

local function getRoot(char)
	if not char then return nil end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp then return hrp end
	if char.PrimaryPart then return char.PrimaryPart end
	return char:FindFirstChildWhichIsA("BasePart")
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

local function tick()
	for _, entry in pairs(STATE.entries) do
		if not entry.invalid then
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
		player = player,
		name = player.Name,
		displayName = player.DisplayName,
		character = first and first.char,
		first = first and first.position,
		last = first and first.position,
		travel = 0,
		teleports = 0,
		samples = first and 1 or 0,
		invalid = first and nil or reason,
	}
end

local refresh

local function begin()
	if STATE.active then return end
	STATE.entries = {}
	STATE.accumulator = 0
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
		end
	end)
	refresh()
end

local function cancel()
	STATE.active = false
	if STATE.connection then
		STATE.connection:Disconnect()
		STATE.connection = nil
	end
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
	local report = {
		duration = os.clock() - STATE.startedAt,
		compared = {},
		incomplete = {},
	}
	for uid, entry in pairs(STATE.entries) do
		if entry.invalid then
			table.insert(report.incomplete, {
				userId = uid, name = entry.name, displayName = entry.displayName,
				reason = entry.invalid, samples = entry.samples,
			})
		else
			table.insert(report.compared, {
				userId = uid, name = entry.name, displayName = entry.displayName,
				displacement = (entry.last - entry.first).Magnitude,
				distanceTravelled = entry.travel,
				teleports = entry.teleports,
				samples = entry.samples,
			})
		end
	end
	table.sort(report.compared, function(a, b)
		if a.distanceTravelled == b.distanceTravelled then return a.name < b.name end
		return a.distanceTravelled > b.distanceTravelled
	end)
	table.sort(report.incomplete, function(a, b) return a.name < b.name end)
	STATE.entries = {}
	STATE.accumulator = 0
	refresh()
	return report
end

local function fullName(row)
	return ("%s / %s"):format(row.name, row.displayName or row.name)
end

local function buildText(report)
	local out = {
		("V10 QA | Duración: %.2f s | Comparados: %d | Incompletos: %d")
			:format(report.duration, #report.compared, #report.incomplete),
	}
	for _, row in ipairs(report.compared) do
		table.insert(out, ("%s | Δ final: %.2f | recorrido: %.2f | teleports: %d | muestras: %d")
			:format(fullName(row), row.displacement, row.distanceTravelled, row.teleports, row.samples))
	end
	for _, row in ipairs(report.incomplete) do
		table.insert(out, ("%s | INCOMPLETO: %s"):format(fullName(row), row.reason))
	end
	return table.concat(out, "\n")
end

local function printReport(report)
	print(("V10 QA | Duración: %.2f s | Comparados: %d | Incompletos: %d")
		:format(report.duration, #report.compared, #report.incomplete))
	for _, row in ipairs(report.compared) do
		print(("%s | Δ final: %.2f studs | recorrido: %.2f studs | teleports: %d | muestras: %d")
			:format(fullName(row), row.displacement, row.distanceTravelled, row.teleports, row.samples))
	end
	for _, row in ipairs(report.incomplete) do
		warn(("V10 QA | %s: %s"):format(fullName(row), row.reason))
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
	Name = "DetectiveV10", ResetOnSpawn = false,
	IgnoreGuiInset = true, DisplayOrder = 999,
}, parentGui)

local frame = new("Frame", {
	Size = UDim2.fromOffset(400, 440),
	Position = UDim2.new(0, 24, 0, 90),
	BackgroundColor3 = Color3.fromRGB(22, 22, 26),
	BorderSizePixel = 0, Active = true,
}, gui)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, frame)
new("UIStroke", {Color = Color3.fromRGB(58, 58, 68), Thickness = 1}, frame)

local bar = new("Frame", {
	Size = UDim2.new(1, 0, 0, 34),
	BackgroundColor3 = Color3.fromRGB(32, 32, 38),
	BorderSizePixel = 0,
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 8)}, bar)

new("TextLabel", {
	Size = UDim2.new(1, -70, 1, 0), Position = UDim2.new(0, 12, 0, 0),
	BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 14,
	TextColor3 = Color3.fromRGB(235, 235, 240),
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "Detective V10 · cliente",
}, bar)

local closeBtn = new("TextButton", {
	Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -32, 0, 4),
	BackgroundColor3 = Color3.fromRGB(52, 52, 60), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 16, Text = "×",
	TextColor3 = Color3.fromRGB(235, 235, 240),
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
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 6),
}, btnRow)

local function makeBtn(text, color)
	local b = new("TextButton", {
		Size = UDim2.new(1/3, -4, 1, 0),
		BackgroundColor3 = color, BorderSizePixel = 0,
		Font = Enum.Font.GothamBold, TextSize = 13, Text = text,
		TextColor3 = Color3.fromRGB(245, 245, 250),
	}, btnRow)
	new("UICorner", {CornerRadius = UDim.new(0, 6)}, b)
	return b
end

local startBtn = makeBtn("Iniciar", Color3.fromRGB(38, 110, 60))
local finishBtn = makeBtn("Finalizar", Color3.fromRGB(40, 80, 150))
local cancelBtn = makeBtn("Cancelar", Color3.fromRGB(120, 45, 45))

local optRow = new("Frame", {
	Size = UDim2.new(1, -24, 0, 24), Position = UDim2.new(0, 12, 0, 108),
	BackgroundTransparency = 1,
}, frame)

local selfBtn = new("TextButton", {
	Size = UDim2.fromOffset(140, 24), Position = UDim2.fromOffset(0, 0),
	BackgroundColor3 = Color3.fromRGB(34, 34, 40), BorderSizePixel = 0,
	Font = Enum.Font.Gotham, TextSize = 12, Text = "Incluirme: sí",
	TextColor3 = Color3.fromRGB(220, 220, 230),
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, selfBtn)

local intBox = new("TextBox", {
	Size = UDim2.fromOffset(110, 24), Position = UDim2.fromOffset(148, 0),
	BackgroundColor3 = Color3.fromRGB(34, 34, 40), BorderSizePixel = 0,
	Font = Enum.Font.Gotham, TextSize = 12, Text = "0.1 s",
	TextColor3 = Color3.fromRGB(220, 220, 230), ClearTextOnFocus = false,
}, optRow)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, intBox)

local results = new("ScrollingFrame", {
	Size = UDim2.new(1, -24, 0, 246), Position = UDim2.new(0, 12, 0, 142),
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

local copyBtn = new("TextButton", {
	Size = UDim2.new(1, -24, 0, 30), Position = UDim2.new(0, 12, 0, 396),
	BackgroundColor3 = Color3.fromRGB(45, 45, 52), BorderSizePixel = 0,
	Font = Enum.Font.GothamBold, TextSize = 13, Text = "Copiar último informe",
	TextColor3 = Color3.fromRGB(235, 235, 240),
}, frame)
new("UICorner", {CornerRadius = UDim.new(0, 6)}, copyBtn)

local lastReport = nil

local function renderReport(report)
	for _, child in ipairs(results:GetChildren()) do
		if child:IsA("Frame") or child:IsA("TextLabel") then child:Destroy() end
	end
	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 12,
		TextColor3 = Color3.fromRGB(200, 200, 210),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = ("Duración %.2f s · %d comparados · %d incompletos")
			:format(report.duration, #report.compared, #report.incomplete),
	}, results)
	for _, row in ipairs(report.compared) do
		local color = row.teleports > 0 and Color3.fromRGB(240, 190, 90)
			or Color3.fromRGB(120, 210, 150)
		new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 30), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
			Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = color,
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
			Text = ("%s\nrecorrido %.1f · Δ %.1f · saltos %d")
				:format(fullName(row), row.distanceTravelled, row.displacement, row.teleports),
		}, results)
	end
	for _, row in ipairs(report.incomplete) do
		new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 26), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
			Font = Enum.Font.Gotham, TextSize = 12,
			TextColor3 = Color3.fromRGB(170, 130, 130),
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
			Text = ("%s · incompleto: %s"):format(fullName(row), row.reason),
		}, results)
	end
end

refresh = function()
	status.Text = STATE.active
		and ("Registrando… %.1f s · %d jugadores"):format(os.clock() - STATE.startedAt, #Players:GetPlayers())
		or "Inactivo"
	status.TextColor3 = STATE.active and Color3.fromRGB(120, 210, 150) or Color3.fromRGB(170, 170, 180)
	startBtn.BackgroundColor3 = STATE.active and Color3.fromRGB(30, 70, 42) or Color3.fromRGB(38, 110, 60)
	finishBtn.BackgroundColor3 = STATE.active and Color3.fromRGB(40, 80, 150) or Color3.fromRGB(34, 52, 85)
	selfBtn.Text = "Incluirme: " .. (STATE.includeSelf and "sí" or "no")
end

startBtn.MouseButton1Click:Connect(function() begin() end)
finishBtn.MouseButton1Click:Connect(function()
	local report = finish()
	if not report then return end
	lastReport = report
	printReport(report)
	renderReport(report)
end)
cancelBtn.MouseButton1Click:Connect(cancel)
selfBtn.MouseButton1Click:Connect(function()
	STATE.includeSelf = not STATE.includeSelf
	refresh()
end)
intBox.FocusLost:Connect(function()
	local value = tonumber((intBox.Text:gsub("[^%d%.]", "")))
	if value and value >= 0.05 and value <= 1 then
		STATE.interval = value
	else
		value = STATE.interval
	end
	intBox.Text = ("%.2f s"):format(value)
end)
copyBtn.MouseButton1Click:Connect(function()
	if not lastReport then return end
	if setclipboard then
		pcall(setclipboard, buildText(lastReport))
	end
end)
closeBtn.MouseButton1Click:Connect(function()
	if getgenv().DetectiveV10 then getgenv().DetectiveV10:Destroy() end
end)

-- arrastre de la ventana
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
		frame.Position = UDim2.new(
			startPos.X.Scale, startPos.X.Offset + delta.X,
			startPos.Y.Scale, startPos.Y.Offset + delta.Y
		)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

-- actualizar el cronómetro en vivo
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
end)

local API = {
	Begin = begin,
	Finish = function() return finish() end,
	Print = printReport,
	Cancel = cancel,
	Destroy = function()
		cancel()
		gui:Destroy()
		if getgenv then getgenv().DetectiveV10 = nil end
	end,
}

if getgenv then getgenv().DetectiveV10 = API end

refresh()
