-- ESP + ROLES + NOMBRES + TP + JUGADOR (v6)
local Players    = game:GetService("Players")
local UIS        = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local lp         = Players.LocalPlayer

local GUI_NAME = "ESPRoles"

------------------------------------------------------------
-- Configuración
------------------------------------------------------------
local CFG = {
	esp = true,
	roles = true,
	nombres = true,
	distancia = true,
	maxDist = 500,
}
local ALCANCES = {250, 500, 1000, 2000, math.huge}

local COLOR_TODOS    = Color3.fromRGB(255, 40, 40)
local COLOR_ASESINO  = Color3.fromRGB(255, 0, 0)
local COLOR_SHERIFF  = Color3.fromRGB(40, 120, 255)
local COLOR_INOCENTE = Color3.fromRGB(255, 255, 255)

local NOMBRES_ASESINO = {"knife", "cuchillo", "blade", "dagger"}
local NOMBRES_SHERIFF = {"gun", "revolver", "pistol", "pistola"}

------------------------------------------------------------
-- Utilidades
------------------------------------------------------------
local function mk(cls, props, parent)
	local o = Instance.new(cls)
	for k, v in pairs(props) do o[k] = v end
	if parent then o.Parent = parent end
	return o
end

local function obtenerPadre()
	local p
	pcall(function() if gethui then p = gethui() end end)
	if p then return p end
	pcall(function()
		local cg = game:GetService("CoreGui")
		local t = Instance.new("Folder")
		t.Parent = cg
		t:Destroy()
		p = cg
	end)
	if p then return p end
	return lp:WaitForChild("PlayerGui")
end
local guiParent = obtenerPadre()

for _, par in ipairs({guiParent, lp:FindFirstChild("PlayerGui")}) do
	pcall(function()
		local o = par:FindFirstChild(GUI_NAME)
		if o then o:Destroy() end
	end)
end

local gui = mk("ScreenGui", {
	Name = GUI_NAME, ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 998, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, guiParent)
local folder = mk("Folder", {Name = "Marcas"}, gui)

local function getHRP()
	local c = lp.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

------------------------------------------------------------
-- Estado y conexiones
------------------------------------------------------------
local corriendo = true
local globalConns = {}
local function track(c) table.insert(globalConns, c); return c end

local datos = {}        -- datos[p] = {conns, charConns, char, v}
local rolesVistos = {}  -- rolesVistos[p] = "asesino" | "sheriff"  (pegajoso)

local function desconectar(lista)
	for _, c in ipairs(lista) do pcall(function() c:Disconnect() end) end
	table.clear(lista)
end

------------------------------------------------------------
-- Detección de roles (por eventos, rol pegajoso)
------------------------------------------------------------
local function coincide(nombre, lista)
	nombre = nombre:lower()
	for _, k in ipairs(lista) do
		if nombre:find(k, 1, true) then return true end
	end
	return false
end

local function setRol(p, rol)
	if rol == "asesino" or not rolesVistos[p] then
		rolesVistos[p] = rol
	end
end

local function revisarTool(p, t)
	if not t:IsA("Tool") then return end
	if coincide(t.Name, NOMBRES_ASESINO) then
		setRol(p, "asesino")
	elseif coincide(t.Name, NOMBRES_SHERIFF) then
		setRol(p, "sheriff")
	end
end

local function revisarContenedor(p, cont)
	if not cont then return end
	for _, t in ipairs(cont:GetChildren()) do revisarTool(p, t) end
end

local function revisarAtributo(p)
	local role = p:GetAttribute("Role")
	if type(role) ~= "string" then return end
	role = role:lower()
	if role == "asesino" or role == "murderer" then
		setRol(p, "asesino")
	elseif role == "sheriff" then
		setRol(p, "sheriff")
	end
end

------------------------------------------------------------
-- Visuales (todo vive en tu GUI, nada dentro del personaje)
------------------------------------------------------------
local function quitarVisual(p)
	local d = datos[p]
	if not d or not d.v then return end
	for _, i in ipairs({d.v.hl, d.v.bb}) do
		pcall(function() i:Destroy() end)
	end
	d.v = nil
end

local function crearVisual(p, char)
	quitarVisual(p)
	local d = datos[p]
	if not d then return end
	local head = char:WaitForChild("Head", 5) or char:FindFirstChild("HumanoidRootPart")
	if not head or not corriendo or d.char ~= char then return end

	local hl = mk("Highlight", {
		Name = "ESP_" .. p.UserId, Adornee = char,
		DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
		FillTransparency = 0.55, OutlineTransparency = 0,
	}, folder)
	local bb = mk("BillboardGui", {
		Name = "ESPNombre_" .. p.UserId, Adornee = head,
		AlwaysOnTop = true, Size = UDim2.fromOffset(180, 34),
		StudsOffset = Vector3.new(0, 3, 0),
	}, folder)
	local lbl = mk("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 13,
		TextStrokeTransparency = 0.3, TextColor3 = COLOR_TODOS,
	}, bb)
	d.v = {hl = hl, bb = bb, lbl = lbl}
end

local function alCargarPersonaje(p, char)
	local d = datos[p]
	if not d then return end
	desconectar(d.charConns)
	rolesVistos[p] = nil          -- personaje nuevo = ronda nueva
	d.char = char
	quitarVisual(p)

	revisarAtributo(p)
	revisarContenedor(p, char)
	table.insert(d.charConns, char.ChildAdded:Connect(function(t) revisarTool(p, t) end))
	task.spawn(crearVisual, p, char)
end

local function quitarJugador(p)
	local d = datos[p]
	if d then
		desconectar(d.conns)
		desconectar(d.charConns)
		quitarVisual(p)
	end
	datos[p] = nil
	rolesVistos[p] = nil
end

local function seguirJugador(p)
	if p == lp or datos[p] then return end
	datos[p] = {conns = {}, charConns = {}, char = nil, v = nil}
	local d = datos[p]

	table.insert(d.conns, p.CharacterAdded:Connect(function(c) alCargarPersonaje(p, c) end))
	table.insert(d.conns, p:GetAttributeChangedSignal("Role"):Connect(function() revisarAtributo(p) end))

	-- Backpack (si el juego lo replica al cliente)
	local function engancharBackpack(bp)
		revisarContenedor(p, bp)
		table.insert(d.conns, bp.ChildAdded:Connect(function(t) revisarTool(p, t) end))
	end
	local bp = p:FindFirstChildOfClass("Backpack")
	if bp then engancharBackpack(bp) end
	table.insert(d.conns, p.ChildAdded:Connect(function(c)
		if c:IsA("Backpack") then engancharBackpack(c) end
	end))

	if p.Character then alCargarPersonaje(p, p.Character) end
end

track(Players.PlayerAdded:Connect(seguirJugador))
track(Players.PlayerRemoving:Connect(quitarJugador))
for _, p in ipairs(Players:GetPlayers()) do seguirJugador(p) end

------------------------------------------------------------
-- Actualización (solo color, texto y visibilidad)
------------------------------------------------------------
local function actualizar()
	local mine = getHRP()
	for p, d in pairs(datos) do
		local v = d.v
		if v and v.hl.Parent then
			local char = d.char
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local dist = (mine and hrp) and (mine.Position - hrp.Position).Magnitude
			local vivo = hum and hum.Health > 0
			local enRango = (not dist) or dist <= CFG.maxDist
			local visible = CFG.esp and vivo and enRango

			v.hl.Enabled = visible
			v.bb.Enabled = visible and CFG.nombres

			if visible then
				local color, etiqueta = COLOR_TODOS, ""
				if CFG.roles then
					local rol = rolesVistos[p]
					if rol == "asesino" then
						color, etiqueta = COLOR_ASESINO, " | ASESINO"
					elseif rol == "sheriff" then
						color, etiqueta = COLOR_SHERIFF, " | SHERIFF"
					else
						color = COLOR_INOCENTE
					end
				end
				v.hl.FillColor = color
				v.hl.OutlineColor = color
				v.lbl.TextColor3 = color
				v.lbl.Text = p.DisplayName .. etiqueta
					.. ((CFG.distancia and dist) and (" [" .. math.floor(dist) .. " studs]") or "")
			end
		end
	end
end

------------------------------------------------------------
-- Cerrar todo
------------------------------------------------------------
local function limpiar()
	if not corriendo then return end
	corriendo = false
	desconectar(globalConns)
	for p in pairs(datos) do quitarJugador(p) end
end

local function cerrarTodo()
	limpiar()
	pcall(function() gui:Destroy() end)
end
gui.Destroying:Connect(limpiar)

------------------------------------------------------------
-- Botón circular arrastrable + panel con pestañas
------------------------------------------------------------
local FAB = 44
local fab = mk("TextButton", {
	Size = UDim2.fromOffset(FAB, FAB), Position = UDim2.new(0, 10, 0.5, -22),
	BackgroundColor3 = Color3.fromRGB(150, 20, 20),
	Text = "ESP", TextColor3 = Color3.new(1, 1, 1),
	TextSize = 13, Font = Enum.Font.GothamBold,
	BorderSizePixel = 0, ZIndex = 30, AutoButtonColor = false,
}, gui)
mk("UICorner", {CornerRadius = UDim.new(1, 0)}, fab)
mk("UIStroke", {Thickness = 2, Color = Color3.fromRGB(200, 0, 0)}, fab)

local PANEL_W = 220
local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(800, 600)
local PANEL_H = math.clamp(vp.Y - 40, 220, 270)

local panel = mk("Frame", {
	Size = UDim2.fromOffset(PANEL_W, PANEL_H),
	BackgroundColor3 = Color3.fromRGB(12, 10, 10), BorderSizePixel = 0,
	Active = true, Visible = false, ZIndex = 20,
}, gui)
mk("UICorner", {CornerRadius = UDim.new(0, 10)}, panel)
mk("UIStroke", {Color = Color3.fromRGB(180, 0, 0), Thickness = 1.5}, panel)

local function colocarPanel()
	local sc = gui.AbsoluteSize
	local x = fab.AbsolutePosition.X + FAB + 6
	if x + PANEL_W > sc.X then x = fab.AbsolutePosition.X - PANEL_W - 6 end
	local y = math.clamp(fab.AbsolutePosition.Y, 0, math.max(0, sc.Y - PANEL_H))
	panel.Position = UDim2.fromOffset(math.max(0, x), y)
end

local function setPanel(v)
	panel.Visible = v
	fab.BackgroundColor3 = v and Color3.fromRGB(150, 20, 20) or Color3.fromRGB(80, 0, 0)
	if v then colocarPanel() end
end
setPanel(false)

-- Toque corto abre/cierra, arrastrar mueve
local fDrag, fStart, fOrigin, fMoved = false, nil, nil, false
fab.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.Touch
		or i.UserInputType == Enum.UserInputType.MouseButton1 then
		fDrag, fMoved = true, false
		fStart, fOrigin = i.Position, fab.AbsolutePosition
	end
end)
track(UIS.InputChanged:Connect(function(i)
	if not fDrag then return end
	if i.UserInputType ~= Enum.UserInputType.Touch
		and i.UserInputType ~= Enum.UserInputType.MouseMovement then return end
	local d = i.Position - fStart
	if d.Magnitude > 8 then fMoved = true end
	if fMoved then
		local sc = gui.AbsoluteSize
		fab.Position = UDim2.fromOffset(
			math.clamp(fOrigin.X + d.X, 0, math.max(0, sc.X - FAB)),
			math.clamp(fOrigin.Y + d.Y, 0, math.max(0, sc.Y - FAB)))
		if panel.Visible then colocarPanel() end
	end
end))
track(UIS.InputEnded:Connect(function(i)
	if not fDrag then return end
	if i.UserInputType == Enum.UserInputType.Touch
		or i.UserInputType == Enum.UserInputType.MouseButton1 then
		fDrag = false
		if not fMoved then setPanel(not panel.Visible) end
	end
end))

------------------------------------------------------------
-- Pestañas
------------------------------------------------------------
local COLOR_ON  = Color3.fromRGB(150, 20, 20)
local COLOR_OFF = Color3.fromRGB(50, 40, 40)
local C_ROW     = Color3.fromRGB(22, 14, 14)
local C_TEXT    = Color3.fromRGB(235, 235, 245)

local tabBar = mk("Frame", {
	Size = UDim2.new(1, -12, 0, 28), Position = UDim2.fromOffset(6, 6),
	BackgroundTransparency = 1, ZIndex = 21,
}, panel)
mk("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder,
}, tabBar)

local pages, tabBtns = {}, {}
local function showTab(nombre)
	for n, pg in pairs(pages) do pg.Visible = (n == nombre) end
	for n, b in pairs(tabBtns) do
		b.BackgroundColor3 = (n == nombre) and COLOR_ON or COLOR_OFF
	end
end
local function mkTab(orden, nombre, texto)
	local b = mk("TextButton", {
		LayoutOrder = orden, Size = UDim2.new(1/3, -3, 1, 0),
		BackgroundColor3 = COLOR_OFF, Text = texto,
		TextColor3 = Color3.new(1, 1, 1), TextSize = 11,
		Font = Enum.Font.GothamBold, BorderSizePixel = 0, ZIndex = 22,
	}, tabBar)
	mk("UICorner", {CornerRadius = UDim.new(0, 7)}, b)
	b.Activated:Connect(function() showTab(nombre) end)
	tabBtns[nombre] = b
end
mkTab(1, "esp", "👁 ESP")
mkTab(2, "tp", "🌀 TP")
mkTab(3, "jug", "⚡ JUG")

------------------------------------------------------------
-- Pestaña ESP
------------------------------------------------------------
local espPage = mk("ScrollingFrame", {
	Size = UDim2.new(1, -12, 1, -44), Position = UDim2.fromOffset(6, 38),
	BackgroundTransparency = 1, BorderSizePixel = 0,
	ScrollBarThickness = 4, ScrollBarImageColor3 = Color3.fromRGB(180, 0, 0),
	CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ElasticBehavior = Enum.ElasticBehavior.Never, ZIndex = 21,
}, panel)
mk("UIListLayout", {Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder}, espPage)
mk("UIPadding", {PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 4)}, espPage)
pages.esp = espPage

local function mkBtn(orden, texto, color, onClick)
	local b = mk("TextButton", {
		LayoutOrder = orden, Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = color, Text = texto,
		TextColor3 = Color3.new(1, 1, 1), TextSize = 11,
		Font = Enum.Font.GothamBold, BorderSizePixel = 0, ZIndex = 22,
	}, espPage)
	mk("UICorner", {CornerRadius = UDim.new(0, 7)}, b)
	b.Activated:Connect(function() onClick(b) end)
	return b
end

local function mkToggle(orden, nombre, clave)
	local function pintar(b)
		b.Text = nombre .. ": " .. (CFG[clave] and "ON" or "OFF")
		b.BackgroundColor3 = CFG[clave] and COLOR_ON or COLOR_OFF
	end
	local b = mkBtn(orden, "", COLOR_OFF, function(btn)
		CFG[clave] = not CFG[clave]
		pintar(btn)
		pcall(actualizar)
	end)
	pintar(b)
end

mkToggle(1, "ESP", "esp")
mkToggle(2, "ROLES", "roles")
mkToggle(3, "NOMBRES", "nombres")
mkToggle(4, "DISTANCIA", "distancia")

local function textoAlcance()
	return "ALCANCE: " .. (CFG.maxDist == math.huge and "∞" or tostring(CFG.maxDist))
end
mkBtn(5, textoAlcance(), Color3.fromRGB(70, 30, 30), function(btn)
	local idx = table.find(ALCANCES, CFG.maxDist) or 1
	CFG.maxDist = ALCANCES[idx % #ALCANCES + 1]
	btn.Text = textoAlcance()
	pcall(actualizar)
end)

mkBtn(6, "CERRAR TODO", Color3.fromRGB(65, 35, 35), cerrarTodo)

------------------------------------------------------------
-- Pestaña TP
------------------------------------------------------------
local tpPage = mk("Frame", {
	Size = UDim2.new(1, -12, 1, -44), Position = UDim2.fromOffset(6, 38),
	BackgroundTransparency = 1, Visible = false, ZIndex = 21,
}, panel)
pages.tp = tpPage

local statusLbl = mk("TextLabel", {
	Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 1, -18),
	BackgroundTransparency = 1, Text = "",
	TextColor3 = Color3.fromRGB(200, 150, 150),
	TextSize = 11, Font = Enum.Font.Gotham,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 22,
}, tpPage)
local statusToken = 0
local function setStatus(txt)
	statusToken += 1
	local my = statusToken
	statusLbl.Text = txt
	task.delay(4, function()
		if my == statusToken and statusLbl.Parent then statusLbl.Text = "" end
	end)
end

local plScroll = mk("ScrollingFrame", {
	Size = UDim2.new(1, 0, 1, -84), Position = UDim2.fromOffset(0, 0),
	BackgroundColor3 = Color3.fromRGB(16, 10, 10), BorderSizePixel = 0,
	ScrollBarThickness = 5, ScrollBarImageColor3 = Color3.fromRGB(180, 0, 0),
	CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ElasticBehavior = Enum.ElasticBehavior.Never, ZIndex = 22,
}, tpPage)
mk("UICorner", {CornerRadius = UDim.new(0, 7)}, plScroll)
mk("UIListLayout", {Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder}, plScroll)
mk("UIPadding", {PaddingTop = UDim.new(0, 3), PaddingLeft = UDim.new(0, 3),
	PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 3)}, plScroll)

local function tpA(p)
	local root = getHRP()
	local targetRoot = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if root and targetRoot then
		root.CFrame = targetRoot.CFrame * CFrame.new(3, 0, 0)
		setStatus("✅ Teletransportado a " .. p.Name)
	else
		setStatus("⚠️ No se pudo ir a " .. p.Name)
	end
end

local function refreshPlayers()
	if not plScroll.Parent then return 0 end
	for _, c in ipairs(plScroll:GetChildren()) do
		if c:IsA("TextButton") or c:IsA("TextLabel") then c:Destroy() end
	end

	local list = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= lp and p.Parent == Players then table.insert(list, p) end
	end
	table.sort(list, function(a, b) return a.Name:lower() < b.Name:lower() end)

	if #list == 0 then
		mk("TextLabel", {
			Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1,
			Text = "Sin otros jugadores",
			TextColor3 = Color3.fromRGB(120, 120, 140),
			TextSize = 11, Font = Enum.Font.Gotham, ZIndex = 24,
		}, plScroll)
		return 0
	end

	for idx, p in ipairs(list) do
		local label = (p.DisplayName ~= p.Name)
			and (p.DisplayName .. " (@" .. p.Name .. ")") or p.Name
		local pb = mk("TextButton", {
			LayoutOrder = idx, Size = UDim2.new(1, 0, 0, 32),
			BackgroundColor3 = C_ROW,
			Text = "  🌀 " .. label, TextColor3 = C_TEXT,
			TextSize = 11, Font = Enum.Font.Gotham,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			BorderSizePixel = 0, ZIndex = 24,
		}, plScroll)
		mk("UICorner", {CornerRadius = UDim.new(0, 5)}, pb)
		pb.Activated:Connect(function() tpA(p) end)
	end
	return #list
end

local refreshBtn = mk("TextButton", {
	Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 1, -50),
	BackgroundColor3 = Color3.fromRGB(50, 20, 20),
	Text = "🔄  Actualizar lista", TextColor3 = C_TEXT,
	TextSize = 11, Font = Enum.Font.GothamBold,
	BorderSizePixel = 0, ZIndex = 22,
}, tpPage)
mk("UICorner", {CornerRadius = UDim.new(0, 7)}, refreshBtn)
refreshBtn.Activated:Connect(function()
	local n = refreshPlayers()
	setStatus("✅ Lista actualizada — " .. n .. " jugador(es)")
end)

refreshPlayers()
track(Players.PlayerAdded:Connect(function() task.defer(refreshPlayers) end))
track(Players.PlayerRemoving:Connect(function() task.wait(0.2); refreshPlayers() end))

------------------------------------------------------------
-- Pestana JUGADOR (aislada: si falla, ESP y TP siguen funcionando)
------------------------------------------------------------
local JUG_SRC = [==[
local mk, track, panel, pages, COLOR_ON, COLOR_OFF, lp, UIS, RunService, gui = ...

------------------------------------------------------------
-- Pestana JUGADOR (velocidad, salto-vuelo, noclip)
------------------------------------------------------------
local JUG = {
	speed = false, extra = 4, base = 16, baseHum = nil,  -- extra = puntos sobre la velocidad normal (1-100)
	vuelo = false, subida = 50,                          -- subida = velocidad de ascenso (studs/s)
	noclip = false,
}

local jugPage = mk("ScrollingFrame", {
	Size = UDim2.new(1, -12, 1, -44), Position = UDim2.fromOffset(6, 38),
	BackgroundTransparency = 1, BorderSizePixel = 0,
	ScrollBarThickness = 4, ScrollBarImageColor3 = Color3.fromRGB(180, 0, 0),
	CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ElasticBehavior = Enum.ElasticBehavior.Never, ZIndex = 21,
}, panel)
mk("UIListLayout", {Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder}, jugPage)
mk("UIPadding", {PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 4)}, jugPage)
pages.jug = jugPage

local function mkJugBtn(orden, texto, color, onClick)
	local b = mk("TextButton", {
		LayoutOrder = orden, Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = color, Text = texto,
		TextColor3 = Color3.new(1, 1, 1), TextSize = 11,
		Font = Enum.Font.GothamBold, BorderSizePixel = 0, ZIndex = 22,
	}, jugPage)
	mk("UICorner", {CornerRadius = UDim.new(0, 7)}, b)
	b.Activated:Connect(function() onClick(b) end)
	return b
end

local function mkJugToggle(orden, nombre, clave, alCambiar)
	local function pintar(b)
		b.Text = nombre .. ": " .. (JUG[clave] and "ON" or "OFF")
		b.BackgroundColor3 = JUG[clave] and COLOR_ON or COLOR_OFF
	end
	local b = mkJugBtn(orden, "", COLOR_OFF, function(btn)
		JUG[clave] = not JUG[clave]
		pintar(btn)
		if alCambiar then alCambiar(JUG[clave]) end
	end)
	pintar(b)
end

local function getHum()
	local c = lp.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

-- Vuelo: sin estados de salto/caida el personaje mantiene la pose normal (brazos abajo)
local function estadosVuelo(hum, activo)
	pcall(function()
		hum:SetStateEnabled(Enum.HumanoidStateType.Freefall, not activo)
		hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, not activo)
	end)
end

local function restaurarColision()
	local char = lp.Character
	if not char then return end
	for _, n in ipairs({"HumanoidRootPart", "Head", "Torso", "UpperTorso", "LowerTorso"}) do
		local p = char:FindFirstChild(n)
		if p and p:IsA("BasePart") then p.CanCollide = true end
	end
end

-- Detectar el boton de saltar mantenido (movil)
local saltoBtn = false
task.spawn(function()
	local ok, btn = pcall(function()
		return lp:WaitForChild("PlayerGui"):WaitForChild("TouchGui", 5)
			:WaitForChild("TouchControlFrame", 5):WaitForChild("JumpButton", 5)
	end)
	if not ok or not btn then return end
	track(btn.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.Touch then
			saltoBtn = true
			local c
			c = i.Changed:Connect(function()
				if i.UserInputState == Enum.UserInputState.End then
					saltoBtn = false
					c:Disconnect()
				end
			end)
		end
	end))
	track(btn.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.Touch then saltoBtn = false end
	end))
end)

-- Boton VELOCIDAD (ON/OFF)
mkJugToggle(1, "VELOCIDAD", "speed", function(on)
	local hum = getHum()
	if not hum then return end
	if on then
		JUG.base, JUG.baseHum = hum.WalkSpeed, hum
	else
		hum.WalkSpeed = JUG.base
	end
end)

-- Barra 1-100 (puntos extra sobre la velocidad normal)
local sliderBox = mk("Frame", {
	LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 58),
	BackgroundColor3 = Color3.fromRGB(50, 20, 20), BorderSizePixel = 0, ZIndex = 22,
}, jugPage)
mk("UICorner", {CornerRadius = UDim.new(0, 7)}, sliderBox)

local sliderLbl = mk("TextLabel", {
	Size = UDim2.new(1, -12, 0, 18), Position = UDim2.fromOffset(6, 4),
	BackgroundTransparency = 1, Text = "", TextColor3 = Color3.new(1, 1, 1),
	TextSize = 11, Font = Enum.Font.GothamBold,
	TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 23,
}, sliderBox)

local barra = mk("Frame", {
	Position = UDim2.fromOffset(36, 28), Size = UDim2.new(1, -72, 0, 24),
	BackgroundColor3 = Color3.fromRGB(20, 10, 10), BorderSizePixel = 0, ZIndex = 23,
}, sliderBox)
mk("UICorner", {CornerRadius = UDim.new(0, 6)}, barra)
local fill = mk("Frame", {
	Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Color3.fromRGB(170, 25, 25),
	BorderSizePixel = 0, ZIndex = 24,
}, barra)
mk("UICorner", {CornerRadius = UDim.new(0, 6)}, fill)

local function pintarSlider()
	fill.Size = UDim2.new((JUG.extra - 1) / 99, 0, 1, 0)
	sliderLbl.Text = "VELOCIDAD EXTRA: +" .. JUG.extra
end
local function setExtra(n)
	JUG.extra = math.clamp(math.floor(n + 0.5), 1, 100)
	pintarSlider()
end
pintarSlider()

local function mkMini(texto, pos, delta)
	local b = mk("TextButton", {
		Position = pos, Size = UDim2.fromOffset(26, 24),
		BackgroundColor3 = Color3.fromRGB(80, 25, 25), Text = texto,
		TextColor3 = Color3.new(1, 1, 1), TextSize = 14,
		Font = Enum.Font.GothamBold, BorderSizePixel = 0, ZIndex = 23,
	}, sliderBox)
	mk("UICorner", {CornerRadius = UDim.new(0, 6)}, b)
	b.Activated:Connect(function() setExtra(JUG.extra + delta) end)
end
mkMini("-", UDim2.fromOffset(6, 28), -1)
mkMini("+", UDim2.new(1, -32, 0, 28), 1)

local arrastrandoBarra = false
local function desdeX(x)
	local w = barra.AbsoluteSize.X
	if w <= 0 then return end
	setExtra(1 + math.clamp((x - barra.AbsolutePosition.X) / w, 0, 1) * 99)
end
barra.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.Touch
		or i.UserInputType == Enum.UserInputType.MouseButton1 then
		arrastrandoBarra = true
		desdeX(i.Position.X)
	end
end)
track(UIS.InputChanged:Connect(function(i)
	if not arrastrandoBarra then return end
	if i.UserInputType == Enum.UserInputType.Touch
		or i.UserInputType == Enum.UserInputType.MouseMovement then
		desdeX(i.Position.X)
	end
end))
track(UIS.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.Touch
		or i.UserInputType == Enum.UserInputType.MouseButton1 then
		arrastrandoBarra = false
	end
end))

-- Salto infinito y noclip
mkJugToggle(3, "SALTO INFINITO", "vuelo")

mkJugToggle(4, "NOCLIP", "noclip", function(on)
	if not on then restaurarColision() end
end)

-- Bucles
local volando, volandoHum = false, nil
track(RunService.Heartbeat:Connect(function()
	local char = lp.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp then return end

	if JUG.speed then
		if JUG.baseHum ~= hum then JUG.baseHum, JUG.base = hum, hum.WalkSpeed end
		hum.WalkSpeed = JUG.base + JUG.extra
	end

	if volando and volandoHum ~= hum then volando = false end  -- reaparecio

	local presionado = saltoBtn or hum.Jump or UIS:IsKeyDown(Enum.KeyCode.Space)
	local quiere = JUG.vuelo and hum.Health > 0 and presionado

	if quiere then
		if not volando then
			volando, volandoHum = true, hum
			estadosVuelo(hum, true)
			pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
		end
		local v = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(v.X, JUG.subida, v.Z)
	elseif volando then
		volando = false
		estadosVuelo(hum, false)
	end
end))

track(RunService.Stepped:Connect(function()
	if not JUG.noclip then return end
	local char = lp.Character
	if not char then return end
	for _, p in ipairs(char:GetDescendants()) do
		if p:IsA("BasePart") then p.CanCollide = false end
	end
end))

-- Al cerrar todo: dejar el personaje como estaba
gui.Destroying:Connect(function()
	local hum = getHum()
	if hum then
		if JUG.speed then hum.WalkSpeed = JUG.base end
		estadosVuelo(hum, false)
	end
	if JUG.noclip then restaurarColision() end
end)
]==]

local okJug, errJug = pcall(function()
	local f, cerr = loadstring(JUG_SRC)
	if not f then error("compilacion: " .. tostring(cerr), 0) end
	f(mk, track, panel, pages, COLOR_ON, COLOR_OFF, lp, UIS, RunService, gui)
end)
if not okJug then
	warn("[JUG] " .. tostring(errJug))
	if pages.jug then pcall(function() pages.jug:Destroy() end) end
	pages.jug = mk("Frame", {
		Size = UDim2.new(1, -12, 1, -44), Position = UDim2.fromOffset(6, 38),
		BackgroundTransparency = 1, Visible = false, ZIndex = 21,
	}, panel)
	mk("TextLabel", {
		Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
		Text = "Error al cargar JUG:\n" .. tostring(errJug),
		TextColor3 = Color3.fromRGB(255, 120, 120), TextSize = 10,
		Font = Enum.Font.Gotham, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 22,
	}, pages.jug)
end

showTab("esp")

------------------------------------------------------------
-- Inicio
------------------------------------------------------------
task.spawn(function()
	while corriendo do
		local ok, err = pcall(actualizar)
		if not ok then warn("[ESP] " .. tostring(err)) end
		task.wait(0.3)
	end
end)

print("[ESP+TP+JUG] v6 cargado | toca ESP para abrir")
