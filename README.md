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
	local text = tostring(input or "")
	-- Acepta tanto una URL pegada directamente como la URL dentro de
	-- loadstring(game:HttpGet("..."))(), incluyendo comillas simples.
	local url = text:match("[Hh][Tt][Tt][Pp][Gg][Ee][Tt]%s*%(%s*\"([^\"]+)\"%s*%)")
		or text:match("[Hh][Tt][Tt][Pp][Gg][Ee][Tt]%s*%(%s*'([^']+)'%s*%)")
		or text:match("[Hh][Tt][Tt][Pp][Gg][Ee][Tt][Aa][Ss][Yy][Nn][Cc]%s*%(%s*\"([^\"]+)\"%s*%)")
		or text:match("[Hh][Tt][Tt][Pp][Gg][Ee][Tt][Aa][Ss][Yy][Nn][Cc]%s*%(%s*'([^']+)'%s*%)")
	if not url then url = text:match("https?://[^%s\"'%)]+") end
	if not url then return nil end
	url = url:gsub("[%.,;]+$", "")
	url = url:gsub("[%)]+$", "")
	url = url:gsub("%?raw=true$", "")
	local user, repo, ref, path = url:match("^https?://github%.com/([^/]+)/([^/]+)/blob/([^/]+)/(.+)$")
	if not user then
		user, repo, ref, path = url:match("^https?://github%.com/([^/]+)/([^/]+)/raw/([^/]+)/(.+)$")
	end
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
		add("RESULTADO: URL no encontrada. Se acepta una URL directa o loadstring(game:HttpGet(\"URL\"))().")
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
-- ===========================================================================
-- CELESTIAL AI + CODE OBFUSCATOR
-- Add-on aislado: no modifica analyze(), normalizeUrl(), ni el arranque del GUI.
-- Motor experto local (sin APIs). La base de conocimiento es dato, nunca código.
-- ===========================================================================
do
	local AI_VERSION = "1.0.0"
	local KNOWLEDGE_FILE = "CelestialAI_Knowledge.json"
	local KNOWLEDGE_MANIFEST = "" -- URL RAW opcional a un JSON de reglas, no ejecutable.
	local knowledge = {
		{pattern = "<eof>", title = "Bloque o expresión incompleta", explanation = "El compilador llegó al final del archivo mientras todavía esperaba completar una estructura o expresión.", fix = "Revisa primero el bloque señalado por 'at line'. Comprueba que cada function, if, do, for y while tenga su end correspondiente, y que las cadenas o tablas estén cerradas."},
		{pattern = "expected 'end'", title = "Falta un end", explanation = "Una estructura de control o función quedó abierta.", fix = "Localiza la línea de apertura indicada por el compilador y añade únicamente el end que falta en el nivel correcto. No agregues ends al final sin comprobar el anidamiento."},
		{pattern = "expected 'then'", title = "Condición if incompleta", explanation = "Una condición if no contiene el separador then esperado por Luau.", fix = "Comprueba la condición if indicada y coloca then después de la expresión booleana."},
		{pattern = "expected 'do'", title = "Bucle incompleto", explanation = "Un for o while no contiene el do requerido.", fix = "Añade do después de la cabecera del bucle, sin cambiar el cuerpo ni las variables del bucle."},
		{pattern = "expected identifier", title = "Falta un identificador", explanation = "El compilador esperaba un nombre de variable, función, propiedad o tipo y encontró otro token.", fix = "Revisa la línea indicada y la anterior. Comprueba comas, puntos, dos puntos, asignaciones y nombres que hayan quedado vacíos."},
		{pattern = "local", title = "Posible límite de variables locales", explanation = "El mensaje menciona variables locales. Luau limita la cantidad de registros locales activos por función/chunk.", fix = "Confirma el mensaje exacto y el ámbito afectado. Reduce únicamente los locals simultáneamente activos o agrúpalos en una tabla; no renombres ni muevas funciones que no estén relacionadas."},
		{pattern = "unexpected symbol", title = "Token inesperado", explanation = "Hay un símbolo que no encaja en la gramática en ese punto.", fix = "Inspecciona el token señalado y las líneas inmediatamente anteriores. Busca separadores duplicados, operadores incompletos o un cierre colocado demasiado pronto."},
		{pattern = "malformed number", title = "Número mal formado", explanation = "Una constante numérica contiene caracteres o separadores no válidos.", fix = "Reescribe únicamente la constante numérica de la línea indicada usando una forma numérica válida de Luau."},
		{pattern = "unfinished string", title = "Cadena sin cerrar", explanation = "Una cadena entre comillas no tiene su delimitador de cierre o contiene un escape incompleto.", fix = "Comprueba las comillas de apertura/cierre y las barras invertidas de esa cadena. Conserva literalmente su contenido."},
		{pattern = "cannot use ...", title = "Uso inválido de varargs", explanation = "El operador ... aparece en un contexto que no acepta argumentos variables.", fix = "Comprueba si el código está dentro de una función declarada con ... y limita el cambio a esa función."}
	}
	local manifestStatus = "Base integrada v" .. AI_VERSION .. " · sin descarga externa configurada"

	local function sourceFromInput(value)
		local url = normalizeUrl(value)
		if url then
			local okFetch, body = pcall(function() return game:HttpGet(url) end)
			if not okFetch then return nil, "No se pudo descargar el RAW: " .. tostring(body) end
			body = tostring(body)
			if body:sub(1, 3) == "\239\187\191" then body = body:sub(4) end
			if body:lower():find("<html", 1, true) then return nil, "La URL devolvió HTML, no código Luau." end
			return body, url
		end
		local raw = tostring(value or "")
		if raw:match("^%s*$") then return nil, "Pega una URL, un loadstring con URL o código RAW." end
		if raw:find("loadstring", 1, true) or raw:find("HttpGet", 1, true) then
			return nil, "No encontré la URL dentro del loadstring. Formato admitido: loadstring(game:HttpGet(\"https://...\"))()."
		end
		return raw, "Código RAW pegado"
	end

	local function lzwEncode(source)
		local dict = {}
		for i = 0, 255 do dict[string.char(i)] = i end
		local nextCode, result, current = 256, {}, ""
		for i = 1, #source do
			local ch = source:sub(i, i)
			local joined = current .. ch
			if dict[joined] then
				current = joined
			else
				if current ~= "" then result[#result + 1] = dict[current] end
				if nextCode <= 65535 then dict[joined] = nextCode; nextCode = nextCode + 1 end
				current = ch
			end
		end
		if current ~= "" then result[#result + 1] = dict[current] end
		local bytes = {}
		for _, code in ipairs(result) do
			bytes[#bytes + 1] = string.char(math.floor(code / 256), code % 256)
		end
		return table.concat(bytes)
	end

	local function base64Encode(data)
		local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
		local out = {}
		for i = 1, #data, 3 do
			local a = data:byte(i) or 0
			local b = data:byte(i + 1) or 0
			local c = data:byte(i + 2) or 0
			local value = a * 65536 + b * 256 + c
			out[#out + 1] = alphabet:sub(math.floor(value / 262144) % 64 + 1, math.floor(value / 262144) % 64 + 1)
			out[#out + 1] = alphabet:sub(math.floor(value / 4096) % 64 + 1, math.floor(value / 4096) % 64 + 1)
			out[#out + 1] = i + 1 <= #data and alphabet:sub(math.floor(value / 64) % 64 + 1, math.floor(value / 64) % 64 + 1) or "="
			out[#out + 1] = i + 2 <= #data and alphabet:sub(value % 64 + 1, value % 64 + 1) or "="
		end
		return table.concat(out)
	end

	local function makeObfuscatedLoader(source)
		-- Modo conservador: no reescribe ni renombra el fuente; comprime los bytes originales.
		local compact = source
		local compressed = lzwEncode(compact)
		local payload = base64Encode(compressed)
		local loader = "local p=\"" .. payload .. "\";local a='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';local t={};for i=1,#a do t[a:sub(i,i)]=i-1 end;local b=p:gsub('[^'..a..'=]','');local q={};for i=1,#b,4 do local c1=t[b:sub(i,i)] or 0;local c2=t[b:sub(i+1,i+1)] or 0;local c3=t[b:sub(i+2,i+2)] or 0;local c4=t[b:sub(i+3,i+3)] or 0;local v=c1*262144+c2*4096+c3*64+c4;q[#q+1]=string.char(math.floor(v/65536)%256);if b:sub(i+2,i+2)~='=' then q[#q+1]=string.char(math.floor(v/256)%256) end;if b:sub(i+3,i+3)~='=' then q[#q+1]=string.char(v%256) end end;local z=table.concat(q);local d={};for i=0,255 do d[i]=string.char(i) end;local n=256;local prev=nil;local o={};for i=1,#z,2 do local code=string.byte(z,i)*256+string.byte(z,i+1);local e=d[code];if not e and prev then e=prev..prev:sub(1,1) end;if not e then error('Celestial loader: invalid compressed payload') end;o[#o+1]=e;if prev and n<=65535 then d[n]=prev..e:sub(1,1);n=n+1 end;prev=e end;local s=table.concat(o);local f,err=(loadstring or load)(s,'=CelestialObfuscated');if not f then error(err) end;return f()"
		return loader, #source, #compressed, #loader
	end

	local function diagnoseSource(source)
		local lines, report = {}, {}
		for line in (source .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
		local function add(value) report[#report + 1] = value end
		local compiler = loadstring or load
		if type(compiler) ~= "function" then
			add("El ejecutor no ofrece loadstring/load; no es posible validar la sintaxis localmente.")
			return table.concat(report, "\n")
		end
		local okCompile, fn, compileError = pcall(compiler, source, "=CelestialAI")
		if okCompile and type(fn) == "function" then
			add("COMPILACIÓN: CORRECTA")
			add("El código compila. Esto no demuestra que su ejecución o la apertura de CH funcionen.")
		else
			local message = tostring(okCompile and compileError or fn)
			add("COMPILACIÓN: ERROR")
			add("Mensaje: " .. message)
			local lineNumber = tonumber(message:match(":(%d+):") or message:match("at line (%d+)"))
			if lineNumber then
				add("Línea detectada: " .. lineNumber)
				local first = math.max(1, lineNumber - 3)
				local last = math.min(#lines, lineNumber + 3)
				for index = first, last do add(string.format("%s %d | %s", index == lineNumber and ">>" or "  ", index, trimLine(lines[index], 140))) end
			end
			local lower = message:lower()
			local matched = false
			for _, rule in ipairs(knowledge) do
				if lower:find(rule.pattern, 1, true) then
					add("")
					add("DIAGNÓSTICO: " .. rule.title)
					add("Explicación: " .. rule.explanation)
					add("Reparación sugerida: " .. rule.fix)
					matched = true
					break
				end
			end
			if not matched then
				add("DIAGNÓSTICO: patrón no reconocido por la base local.")
				add("Revisa el token y el contexto mostrados. El motor no inventará un parche cuando no tenga evidencia suficiente.")
			end
		end
		local count = 0
		for _, line in ipairs(lines) do
			local names = line:match("^%s*local%s+([%a_][%w_%s,]*)")
			if names then count = count + select(2, names:gsub(",", "")) + 1 end
		end
		add("")
		add("Estimación de locals al inicio de línea: " .. count .. " (aproximada; no sustituye al parser de Luau).")
		add("Alcance: análisis estático. El código nunca se ejecutó.")
		return table.concat(report, "\n")
	end

	local function loadKnowledgeFromDisk()
		local reader = readfile
		if type(reader) ~= "function" then return false end
		local okRead, content = pcall(reader, KNOWLEDGE_FILE)
		if not okRead or type(content) ~= "string" then return false end
		local okDecode, decoded = pcall(function() return game:GetService("HttpService"):JSONDecode(content) end)
		if not okDecode or type(decoded) ~= "table" or type(decoded.rules) ~= "table" then return false end
		for _, rule in ipairs(decoded.rules) do
			if type(rule) == "table" and type(rule.pattern) == "string" and type(rule.title) == "string" and type(rule.explanation) == "string" and type(rule.fix) == "string" then
				knowledge[#knowledge + 1] = rule
			end
		end
		manifestStatus = "Base local + reglas guardadas · " .. tostring(decoded.version or "sin versión")
		return true
	end
	loadKnowledgeFromDisk()

	local function downloadKnowledge(url)
		local normalized = normalizeUrl(url)
		if not normalized then return false, "Introduce una URL RAW válida para un manifiesto JSON." end
		local okGet, content = pcall(function() return game:HttpGet(normalized) end)
		if not okGet then return false, "Falló la descarga: " .. tostring(content) end
		local okDecode, decoded = pcall(function() return game:GetService("HttpService"):JSONDecode(tostring(content)) end)
		if not okDecode or type(decoded) ~= "table" or type(decoded.rules) ~= "table" then return false, "El manifiesto no es JSON válido o no contiene rules." end
		local valid = {}
		for _, rule in ipairs(decoded.rules) do
			if type(rule) == "table" and type(rule.pattern) == "string" and type(rule.title) == "string" and type(rule.explanation) == "string" and type(rule.fix) == "string" then
				valid[#valid + 1] = rule
			end
		end
		if #valid == 0 then return false, "El manifiesto no contiene reglas válidas." end
		local writer = writefile
		if type(writer) ~= "function" then return false, "Descarga correcta, pero este ejecutor no ofrece writefile para guardar la base." end
		local encoded = game:GetService("HttpService"):JSONEncode({version = tostring(decoded.version or "custom"), rules = valid})
		local okWrite, writeErr = pcall(writer, KNOWLEDGE_FILE, encoded)
		if not okWrite then return false, "No se pudo guardar la base: " .. tostring(writeErr) end
		for _, rule in ipairs(valid) do knowledge[#knowledge + 1] = rule end
		manifestStatus = "Base actualizada · " .. tostring(decoded.version or "custom") .. " · " .. #valid .. " reglas"
		return true, manifestStatus
	end

	-- Ventanas independientes: el panel de diagnóstico y sus funciones originales no se tocan.
	local dock = make("Frame", {Name = "CelestialModulesDock", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 4), Size = UDim2.new(0, 300, 0, 34), BackgroundColor3 = COLOR.panel, BorderSizePixel = 0}, gui)
	make("UICorner", {CornerRadius = UDim.new(0, 8)}, dock)
	make("UIStroke", {Color = COLOR.accent, Thickness = 1}, dock)
	local aiOpen = make("TextButton", {Position = UDim2.new(0, 5, 0, 4), Size = UDim2.new(0.5, -8, 1, -8), BackgroundColor3 = COLOR.accent, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Color3.new(1, 1, 1), Text = "Celestial AI"}, dock)
	local obOpen = make("TextButton", {Position = UDim2.new(0.5, 3, 0, 4), Size = UDim2.new(0.5, -8, 1, -8), BackgroundColor3 = COLOR.bg, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = COLOR.text, Text = "Code Obfuscator"}, dock)
	make("UICorner", {CornerRadius = UDim.new(0, 6)}, aiOpen)
	make("UICorner", {CornerRadius = UDim.new(0, 6)}, obOpen)

	local function createWindow(name, title, size)
		local frame = make("Frame", {Name = name, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = size, BackgroundColor3 = COLOR.bg, BorderSizePixel = 0, Active = true, Draggable = true, Visible = false}, gui)
		make("UICorner", {CornerRadius = UDim.new(0, 12)}, frame)
		make("UIStroke", {Color = COLOR.accent, Thickness = 1.5}, frame)
		make("TextLabel", {Position = UDim2.new(0, 12, 0, 8), Size = UDim2.new(1, -52, 0, 26), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.text, Text = title}, frame)
		local close = make("TextButton", {Position = UDim2.new(1, -38, 0, 7), Size = UDim2.new(0, 27, 0, 25), BackgroundColor3 = COLOR.panel, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = COLOR.text, Text = "X"}, frame)
		make("UICorner", {CornerRadius = UDim.new(0, 6)}, close)
		close.MouseButton1Click:Connect(function() frame.Visible = false end)
		return frame
	end

	local aiWindow = createWindow("CelestialAIWindow", "CELESTIAL AI — LOCAL ASSISTANT", UDim2.new(0.92, 0, 0.78, 0))
	make("UISizeConstraint", {MaxSize = Vector2.new(500, 560), MinSize = Vector2.new(290, 330)}, aiWindow)
	local aiStatus = make("TextLabel", {Position = UDim2.new(0, 12, 0, 38), Size = UDim2.new(1, -24, 0, 30), BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted, TextWrapped = true, Text = "Motor experto local · sin APIs"}, aiWindow)
	local manifestInput = make("TextBox", {Position = UDim2.new(0, 12, 0, 70), Size = UDim2.new(1, -24, 0, 34), BackgroundColor3 = COLOR.panel, Font = Enum.Font.Code, TextSize = 10, TextColor3 = COLOR.text, PlaceholderColor3 = COLOR.muted, PlaceholderText = "URL RAW opcional del manifiesto JSON de reglas", Text = KNOWLEDGE_MANIFEST, ClearTextOnFocus = false}, aiWindow)
	make("UICorner", {CornerRadius = UDim.new(0, 6)}, manifestInput)
	local updateKnowledge = make("TextButton", {Position = UDim2.new(0, 12, 0, 110), Size = UDim2.new(1, -24, 0, 28), BackgroundColor3 = COLOR.panel, Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = COLOR.text, Text = "Descargar / actualizar base de conocimiento"}, aiWindow)
	make("UICorner", {CornerRadius = UDim.new(0, 6)}, updateKnowledge)
	local aiRun = make("TextButton", {Position = UDim2.new(0, 12, 0, 144), Size = UDim2.new(1, -24, 0, 32), BackgroundColor3 = COLOR.accent, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.new(1, 1, 1), Text = "Analizar código pegado arriba"}, aiWindow)
	make("UICorner", {CornerRadius = UDim.new(0, 7)}, aiRun)
	local aiOutput = make("TextBox", {Position = UDim2.new(0, 12, 0, 184), Size = UDim2.new(1, -24, 1, -196), BackgroundColor3 = COLOR.panel, BorderSizePixel = 0, Font = Enum.Font.Code, TextSize = 11, TextColor3 = COLOR.text, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true, MultiLine = true, ClearTextOnFocus = false, TextEditable = false, Text = "Pega un loadstring, URL RAW o código fuente en el cuadro principal y pulsa Analizar."}, aiWindow)
	make("UICorner", {CornerRadius = UDim.new(0, 7)}, aiOutput)
	make("UIPadding", {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 7)}, aiOutput)
	updateKnowledge.MouseButton1Click:Connect(function()
		local okUpdate, message = downloadKnowledge(manifestInput.Text)
		aiStatus.Text = okUpdate and message or ("Actualización: " .. tostring(message))
		aiStatus.TextColor3 = okUpdate and COLOR.ok or COLOR.warn
	end)
	aiRun.MouseButton1Click:Connect(function()
		aiRun.Text = "Analizando…"
		local okRun, result = pcall(function()
			local source, origin = sourceFromInput(input.Text)
			if not source then return origin end
			return "ORIGEN: " .. tostring(origin) .. "\nBASE: " .. manifestStatus .. "\n\n" .. diagnoseSource(source)
		end)
		aiOutput.Text = okRun and result or ("El asistente encontró un error interno: " .. tostring(result))
		aiStatus.Text = manifestStatus
		aiStatus.TextColor3 = COLOR.muted
		aiRun.Text = "Analizar código pegado arriba"
	end)

	local obWindow = createWindow("CelestialObfuscatorWindow", "CELESTIAL — LUAU CODE OBFUSCATOR", UDim2.new(0.92, 0, 0.78, 0))
	make("UISizeConstraint", {MaxSize = Vector2.new(500, 560), MinSize = Vector2.new(290, 330)}, obWindow)
	make("TextLabel", {Position = UDim2.new(0, 12, 0, 38), Size = UDim2.new(1, -24, 0, 32), BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted, TextWrapped = true, Text = "Pega loadstring / URL RAW / código Luau en el cuadro principal. Solo se descarga y transforma; nunca se ejecuta durante el proceso."}, obWindow)
	local obRun = make("TextButton", {Position = UDim2.new(0, 12, 0, 74), Size = UDim2.new(1, -24, 0, 32), BackgroundColor3 = COLOR.accent, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.new(1, 1, 1), Text = "Ofuscar y comprimir"}, obWindow)
	make("UICorner", {CornerRadius = UDim.new(0, 7)}, obRun)
	local obStatus = make("TextLabel", {Position = UDim2.new(0, 12, 0, 110), Size = UDim2.new(1, -24, 0, 36), BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted, TextWrapped = true, Text = "Esperando código."}, obWindow)
	local obOutput = make("TextBox", {Position = UDim2.new(0, 12, 0, 148), Size = UDim2.new(1, -24, 1, -194), BackgroundColor3 = COLOR.panel, BorderSizePixel = 0, Font = Enum.Font.Code, TextSize = 10, TextColor3 = COLOR.text, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true, MultiLine = true, ClearTextOnFocus = false, TextEditable = true, Text = "El código ofuscado aparecerá aquí."}, obWindow)
	make("UICorner", {CornerRadius = UDim.new(0, 7)}, obOutput)
	make("UIPadding", {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 7)}, obOutput)
	local obCopy = make("TextButton", {Position = UDim2.new(0, 12, 1, -38), Size = UDim2.new(1, -24, 0, 30), BackgroundColor3 = COLOR.panel, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = COLOR.text, Text = "Copiar RAW ofuscado"}, obWindow)
	make("UICorner", {CornerRadius = UDim.new(0, 6)}, obCopy)
	obRun.MouseButton1Click:Connect(function()
		obRun.Text = "Procesando…"
		local okRun, result, originalSize, compactSize, outputSize, origin = pcall(function()
			local source, origin = sourceFromInput(input.Text)
			if not source then error(origin) end
			local output, before, compact, after = makeObfuscatedLoader(source)
			return output, before, compact, after, origin
		end)
		if okRun then
			obOutput.Text = result
			local ratio = originalSize > 0 and (1 - (compactSize / originalSize)) * 100 or 0
			obStatus.Text = string.format("%s · original %d B · comprimido %d B (%.1f%%) · loader %d B. La ofuscación no es cifrado.", tostring(origin), originalSize, compactSize, ratio, outputSize)
			obStatus.TextColor3 = COLOR.ok
		else
			obOutput.Text = "No se pudo transformar el código: " .. tostring(result)
			obStatus.Text = "Error de procesamiento."
			obStatus.TextColor3 = COLOR.bad
		end
		obRun.Text = "Ofuscar y comprimir"
	end)
	obCopy.MouseButton1Click:Connect(function()
		local clip = setclipboard or toclipboard
		if obOutput.Text == "" or obOutput.Text == "El código ofuscado aparecerá aquí." then return end
		if type(clip) == "function" and pcall(clip, obOutput.Text) then obCopy.Text = "Copiado ✓" else obCopy.Text = "Selecciona y copia el RAW" end
		task.delay(1.8, function() if obCopy and obCopy.Parent then obCopy.Text = "Copiar RAW ofuscado" end end)
	end)

	aiOpen.MouseButton1Click:Connect(function() aiWindow.Visible = not aiWindow.Visible; obWindow.Visible = false end)
	obOpen.MouseButton1Click:Connect(function() obWindow.Visible = not obWindow.Visible; aiWindow.Visible = false end)
end

