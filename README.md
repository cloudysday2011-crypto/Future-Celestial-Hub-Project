-- ============================================================================
-- CELESTIAL HUB — OPENING DIAGNOSTICS (standalone)
-- Independiente de Celestial Hub: no lo ejecuta, solo lo descarga y lo COMPILA
-- (loadstring únicamente compila; nada del Hub se ejecuta) para explicar por
-- qué no abre. Pega un loadstring(game:HttpGet("...")) o la URL raw de GitHub.
-- Si la descarga y la compilación salen bien, debajo del cuadro aparece: Stable
-- ============================================================================

local Players = game:GetService("Players")

local GUI_NAME = "CelestialOpeningDiagnosticsGui"
local LOCAL_LIMIT = 200      -- límite de variables locales por función en Luau
local LOCAL_WARN_AT = 170    -- aviso temprano (estimación aproximada)

local COLOR = {
	bg = Color3.fromRGB(24, 16, 40),
	panel = Color3.fromRGB(36, 24, 60),
	accent = Color3.fromRGB(150, 90, 255),
	text = Color3.fromRGB(240, 235, 255),
	muted = Color3.fromRGB(170, 155, 205),
	ok = Color3.fromRGB(90, 220, 140),
	bad = Color3.fromRGB(255, 95, 110),
	warn = Color3.fromRGB(255, 200, 90),
}

-- ---------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------
local function getGuiParents()
	local parents = {}
	local okHui, hui = pcall(function() return gethui and gethui() end)
	if okHui and hui then parents[#parents + 1] = hui end
	local okCore, core = pcall(function() return game:GetService("CoreGui") end)
	if okCore and core then parents[#parents + 1] = core end
	local okPlayer, playerGui = pcall(function() return Players.LocalPlayer:WaitForChild("PlayerGui", 5) end)
	if okPlayer and playerGui then parents[#parents + 1] = playerGui end
	return parents
end

local function make(class, props, parent)
	local inst = Instance.new(class)
	for key, value in pairs(props) do inst[key] = value end
	inst.Parent = parent
	return inst
end

local function trimLine(line, maxLen)
	line = line:gsub("\r", "")
	if #line > maxLen then return line:sub(1, maxLen) .. " …" end
	return line
end

local function excerpt(lines, center, radius)
	local out = {}
	local first = math.max(1, center - radius)
	local last = math.min(#lines, center + radius)
	for i = first, last do
		out[#out + 1] = string.format("%s %6d | %s", i == center and ">>" or "  ", i, trimLine(lines[i], 160))
	end
	return table.concat(out, "\n")
end

local function normalizeUrl(input)
	local url = tostring(input or ""):match("https?://[^%s\"'%)]+")
	if not url then return nil end
	url = url:gsub("[%.,;]+$", "")
	url = url:gsub("%?raw=true$", "")
	local user, repo, ref, path = url:match("^https?://github%.com/([^/]+)/([^/]+)/blob/([^/]+)/(.+)$")
	if user then
		url = string.format("https://raw.githubusercontent.com/%s/%s/%s/%s", user, repo, ref, path)
	end
	return url
end

-- ---------------------------------------------------------------------------
-- Análisis (no ejecuta el Hub: solo descarga y compila)
-- Devuelve: textoDelLog, estado ("stable" | "syntax" | "download" | "invalid" | "empty")
-- ---------------------------------------------------------------------------
local function analyze(input)
	local report = {}
	local function add(line) report[#report + 1] = line end

	add("CELESTIAL HUB — OPENING DIAGNOSTICS")
	add("Fecha: " .. os.date("!%Y-%m-%d %H:%M:%S") .. " UTC")

	if tostring(input or ""):match("^%s*$") then
		return "Pega primero el loadstring o la URL raw.", "empty"
	end

	local url = normalizeUrl(input)
	if not url then
		add("RESULTADO: URL no encontrada en el texto pegado.")
		return table.concat(report, "\n"), "invalid"
	end

	add("URL analizada: " .. url)
	local host = url:match("^https?://([^/]+)") or "?"
	if host ~= "raw.githubusercontent.com" then
		add("AVISO: el host es '" .. host .. "', no raw.githubusercontent.com.")
	end
	local ref = url:match("raw%.githubusercontent%.com/[^/]+/[^/]+/([^/]+)/")
	if ref then
		if #ref == 40 and not ref:find("[^%x]") then
			add("Referencia: commit fijo " .. ref:sub(1, 10) .. " (el contenido no cambia).")
		else
			add("Referencia: '" .. ref .. "' (rama móvil: el contenido puede cambiar entre ejecuciones).")
		end
	end

	-- 1) Descarga
	local okGet, body = pcall(function() return game:HttpGet(url) end)
	if not okGet then
		add("")
		add("RESULTADO: FALLÓ LA DESCARGA")
		add("Detalle: " .. tostring(body))
		local requester = (syn and syn.request) or http_request or request or (http and http.request)
		if type(requester) == "function" then
			local okReq, res = pcall(requester, {Url = url, Method = "GET"})
			if okReq and type(res) == "table" then
				add("Código HTTP: " .. tostring(res.StatusCode) .. " " .. tostring(res.StatusMessage or ""))
				if res.StatusCode == 404 then add("Causa probable: la ruta, el commit o el nombre del archivo no existen (o el repo es privado).") end
				if res.StatusCode == 429 then add("Causa probable: límite de peticiones de GitHub; espera unos minutos.") end
			end
		else
			add("Este ejecutor no expone request/http_request, no puedo obtener el código HTTP.")
		end
		return table.concat(report, "\n"), "download"
	end

	body = tostring(body)
	if body:sub(1, 3) == "\239\187\191" then
		body = body:sub(4)
		add("Nota: el archivo tenía BOM UTF-8 (ignorado).")
	end
	add("Tamaño descargado: " .. #body .. " bytes")

	if #body < 200 then
		add("")
		add("RESULTADO: RESPUESTA DEMASIADO CORTA PARA SER EL HUB")
		add("Contenido recibido: " .. body)
		return table.concat(report, "\n"), "invalid"
	end
	local head = body:sub(1, 300):lower()
	if head:find("<!doctype html", 1, true) or head:find("<html", 1, true) then
		add("")
		add("RESULTADO: LA URL DEVOLVIÓ UNA PÁGINA HTML, NO CÓDIGO LUA")
		add("Causa probable: enlace de github.com sin /raw/, o página de error.")
		return table.concat(report, "\n"), "invalid"
	end

	local lines = {}
	for line in (body .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
	add("Líneas: " .. #lines)

	-- 2) Estimación de locals del chunk principal (aviso temprano)
	local localCount = 0
	for _, line in ipairs(lines) do
		if line:match("^local%s+function%s+[%w_]+") then
			localCount = localCount + 1
		else
			local names = line:match("^local%s+([%a_][%w_%s,]*)")
			if names then localCount = localCount + select(2, names:gsub(",", "")) + 1 end
		end
	end
	add(string.format("Locals sin sangría (estimación aprox. del chunk principal): %d / %d", localCount, LOCAL_LIMIT))
	if localCount >= LOCAL_WARN_AT then
		add("AVISO: cerca del límite de Luau. Añadir más locals al chunk principal puede impedir que el Hub compile.")
	end

	-- 3) Compilación (solo compila, no ejecuta)
	local compiler = loadstring or load
	if type(compiler) ~= "function" then
		add("")
		add("RESULTADO: este ejecutor no tiene loadstring/load, no puedo compilar.")
		return table.concat(report, "\n"), "invalid"
	end

	local okCompile, fn, compileErr = pcall(compiler, body, "=CelestialHub")
	if okCompile and type(fn) == "function" then
		add("")
		add("RESULTADO: STABLE — descarga correcta y el archivo compila sin errores de sintaxis.")
		add("Si el Hub aun así no abre, el fallo ocurre al EJECUTARSE (error de runtime), no al compilar.")
		return table.concat(report, "\n"), "stable"
	end

	local message = tostring(okCompile and compileErr or fn)
	add("")
	add("RESULTADO: ERROR DE SINTAXIS / COMPILACIÓN")
	add("Mensaje: " .. message)

	local errLine = tonumber(message:match(":(%d+):"))
	if errLine then
		add("")
		add("Contexto (línea " .. errLine .. "):")
		add(excerpt(lines, errLine, 4))
	end
	local openedAt = tonumber(message:match("at line (%d+)"))
	if openedAt and openedAt ~= errLine then
		add("")
		add("Bloque abierto en la línea " .. openedAt .. ":")
		add(excerpt(lines, openedAt, 3))
	end
	if message:find("<eof>", 1, true) then
		add("")
		add("Pista: el archivo termina con un bloque sin cerrar; puede estar truncado o faltar un 'end'.")
	end
	if message:lower():find("local", 1, true) and message:lower():find("200", 1, true) then
		add("")
		add("Pista: se superó el límite de 200 variables locales; mueve locals a tablas o a bloques do ... end.")
	end
	return table.concat(report, "\n"), "syntax"
end

-- ---------------------------------------------------------------------------
-- Interfaz
-- ---------------------------------------------------------------------------
for _, parent in ipairs(getGuiParents()) do
	pcall(function()
		local old = parent:FindFirstChild(GUI_NAME)
		if old then old:Destroy() end
	end)
end

local parents = getGuiParents()
local gui = make("ScreenGui", {Name = GUI_NAME, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999}, nil)
local parented = false
for _, parent in ipairs(parents) do
	if pcall(function() gui.Parent = parent end) then parented = true break end
end
if not parented then
	warn("[Celestial Diagnostics] No pude crear la ventana en ningún contenedor de GUI.")
	return
end

local panel = make("Frame", {
	Name = "Panel", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(0.92, 0, 0.82, 0), BackgroundColor3 = COLOR.bg, BorderSizePixel = 0,
	Active = true, Draggable = true,
}, gui)
make("UISizeConstraint", {MaxSize = Vector2.new(460, 540)}, panel)
make("UICorner", {CornerRadius = UDim.new(0, 12)}, panel)
make("UIStroke", {Color = COLOR.accent, Thickness = 1.5}, panel)

make("TextLabel", {
	Position = UDim2.new(0, 12, 0, 8), Size = UDim2.new(1, -56, 0, 26), BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = COLOR.text, Text = "CELESTIAL HUB — OPENING DIAGNOSTICS",
}, panel)

local closeButton = make("TextButton", {
	Position = UDim2.new(1, -40, 0, 8), Size = UDim2.new(0, 28, 0, 26), BackgroundColor3 = COLOR.panel,
	Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = COLOR.text, Text = "X", AutoButtonColor = true,
}, panel)
make("UICorner", {CornerRadius = UDim.new(0, 6)}, closeButton)

local input = make("TextBox", {
	Position = UDim2.new(0, 12, 0, 44), Size = UDim2.new(1, -24, 0, 84), BackgroundColor3 = COLOR.panel,
	Font = Enum.Font.Code, TextSize = 13, TextColor3 = COLOR.text, PlaceholderColor3 = COLOR.muted,
	PlaceholderText = 'Pega aquí: loadstring(game:HttpGet("https://raw.githubusercontent.com/..."))()',
	Text = "", MultiLine = true, TextWrapped = true, ClearTextOnFocus = false,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
}, panel)
make("UICorner", {CornerRadius = UDim.new(0, 8)}, input)
make("UIPadding", {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6)}, input)

-- Estado: aparece justo debajo del cuadro de la URL ("Stable" cuando todo está bien)
local status = make("TextLabel", {
	Position = UDim2.new(0, 12, 0, 134), Size = UDim2.new(1, -24, 0, 24), BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = COLOR.muted, Text = "Esperando URL",
}, panel)

local analyzeButton = make("TextButton", {
	Position = UDim2.new(0, 12, 0, 164), Size = UDim2.new(0.5, -18, 0, 32), BackgroundColor3 = COLOR.accent,
	Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.new(1, 1, 1), Text = "Analizar",
}, panel)
make("UICorner", {CornerRadius = UDim.new(0, 8)}, analyzeButton)

local copyButton = make("TextButton", {
	Position = UDim2.new(0.5, 6, 0, 164), Size = UDim2.new(0.5, -18, 0, 32), BackgroundColor3 = COLOR.panel,
	Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = COLOR.text, Text = "Copiar LOG",
}, panel)
make("UICorner", {CornerRadius = UDim.new(0, 8)}, copyButton)

local logScroll = make("ScrollingFrame", {
	Position = UDim2.new(0, 12, 0, 206), Size = UDim2.new(1, -24, 1, -218), BackgroundColor3 = COLOR.panel,
	BorderSizePixel = 0, ScrollBarThickness = 5, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.XY,
}, panel)
make("UICorner", {CornerRadius = UDim.new(0, 8)}, logScroll)

local logBox = make("TextBox", {
	Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
	Font = Enum.Font.Code, TextSize = 12, TextColor3 = COLOR.text, TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true, MultiLine = true, ClearTextOnFocus = false,
	TextEditable = false, Text = "El LOG aparecerá aquí.",
}, logScroll)
make("UIPadding", {PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6)}, logBox)

-- ---------------------------------------------------------------------------
-- Lógica de botones
-- ---------------------------------------------------------------------------
local STATUS_VIEW = {
	stable = {"Stable", COLOR.ok},
	syntax = {"Error de sintaxis", COLOR.bad},
	download = {"Error de descarga", COLOR.bad},
	invalid = {"Archivo inválido", COLOR.bad},
	empty = {"Esperando URL", COLOR.muted},
}

local lastReport = ""
local busy = false

analyzeButton.MouseButton1Click:Connect(function()
	if busy then return end
	busy = true
	status.Text = "Analizando…"
	status.TextColor3 = COLOR.warn
	analyzeButton.Text = "Analizando…"
	task.spawn(function()
		local ok, reportOrErr, state = pcall(analyze, input.Text)
		if ok then
			lastReport = reportOrErr
			logBox.Text = reportOrErr
			local view = STATUS_VIEW[state] or STATUS_VIEW.invalid
			status.Text, status.TextColor3 = view[1], view[2]
		else
			lastReport = "El analizador falló: " .. tostring(reportOrErr)
			logBox.Text = lastReport
			status.Text, status.TextColor3 = "Error del analizador", COLOR.bad
		end
		analyzeButton.Text = "Analizar"
		busy = false
	end)
end)

copyButton.MouseButton1Click:Connect(function()
	local clip = setclipboard or toclipboard
	if lastReport == "" then return end
	if type(clip) == "function" and pcall(clip, lastReport) then
		copyButton.Text = "Copiado ✓"
	else
		copyButton.Text = "Selecciona el LOG y copia"
	end
	task.delay(1.8, function() copyButton.Text = "Copiar LOG" end)
end)

closeButton.MouseButton1Click:Connect(function() gui:Destroy() end)
