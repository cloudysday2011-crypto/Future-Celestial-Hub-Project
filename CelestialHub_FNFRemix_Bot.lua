--[[
	Celestial Hub | FNF Remix Bot V6
	V6 (cambios sobre V5), SIN PROBAR en el juego:
	- El auto-ajuste ya no usa donde desaparece la nota (en el log se quedaba pegado en -15 ms).
	  Ahora solo cambia el adelanto si lee la calificacion del juego (Sick/Good/Bad/Miss); si no, queda en 46.5.
	- "Soltar" se calcula solo segun los FPS.
	- Se prefieren los receptores grandes (en el log primero tomo una fila pequena de 34 px).
	- Lado y ajuste se guardan en FNFRemix_Auto.txt (si el executor tiene writefile).
	V5 (cambios sobre V4):
	- SIN NOTAS PERDIDAS AL DETECTAR EL LADO: mientras no se sabe tu lado se juegan los dos lados (no se pierde ninguna
	  nota tuya; puede haber algun toque de mas en notas del enemigo durante ~1 s). El lado se decide al instante por
	  los nombres de los contenedores (Opponent/Player...) o con un sondeo: se pulsa una tecla en un carril tranquilo y
	  se mira que receptor reacciona (solo reaccionan los tuyos). Luego solo se pulsa tu lado.
	- El campo se usa en cuanto aparecen los receptores (antes esperaba a que llegara la primera nota).
	- AUTO-AJUSTE del adelanto (opcional, +-15 ms): centra el momento en que la nota desaparece sobre el receptor.
	- Notas largas: una nota normal despues de la cola de una larga ya no se salta; las cadenas exigen 4+ segmentos
	  realmente pegados (antes 3 notas seguidas se confundian con una larga).
	- Receptores quietos se revisan cada 50 ms (antes 200 ms) y la pulsacion dura segun los FPS.
	V4 (cambios sobre V3):
	- LADO: funciona jugando a izquierda o derecha. Solo se pulsan las notas de TU lado (las del enemigo se ignoran).
	  Boton "Tu lado": Auto / Izquierda / Derecha. En Auto el bot no pulsa hasta ver que notas se pasan de largo sin
	  desaparecer en el receptor (son las tuyas) y cuales desaparecen justo en el receptor (son del enemigo).
	  Si no puede decidir en 10 s usa Derecha. Si te equivoca, elige el lado a mano.
	- PRECISION: ya no se pierde una nota si otra del mismo carril se pulso hace menos de 30 ms (se reintenta en el
	  siguiente frame), pulsa con retraso (hasta ~90 ms) en vez de dejar pasar la nota, fija la velocidad de las notas
	  nuevas en 2 frames usando la velocidad global del campo, y reutiliza antes los objetos que el juego recicla.
	Cambios de V3 sobre V2 (que ya funcionaba bien):
	- NOTAS LARGAS: mantiene la tecla apretada mientras la nota larga pasa por el receptor y la suelta
	  cuando la cola llega (barras alargadas o cadenas de segmentos pegados). Antes solo daba un toque corto.
	- Adelanto en ms con cualquier decimal (se puede escribir, ej. 47.5, o usar -/+ de 0.5). Por defecto 46.5, maximo 60.
	- "Soltar +ms": cuanto despues del momento exacto se suelta una nota larga (por defecto 25 ms).
	- Escaneo mas liviano (los descartados se revisan con retardo escalonado).
	Teclas: Left = Z | Down = X | Up = Comma (,) | Right = Period (.)
	VERSION EXPERIMENTAL: la deteccion de notas largas no esta probada en el juego; el log dice que ve.
]]

if _G.CelestialFNF and type(_G.CelestialFNF.Destroy) == "function" then
	pcall(_G.CelestialFNF.Destroy)
end

local FNF = {Enabled = false, SpoofPC = false, LeadMs = 46.5, ReleaseMs = 40, EnabledAt = 0, Page = "menu", Open = false, Running = true, LogDirty = true, Side = "auto", AutoTrim = true, TrimMs = 0}
_G.CelestialFNF = FNF

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local lp = Players.LocalPlayer
local pg = lp:WaitForChild("PlayerGui")
local VIM
pcall(function() VIM = game:GetService("VirtualInputManager") end)

local T0 = os.clock()
local conns = {}
local function track(c) conns[#conns + 1] = c return c end

local BUBBLE_ID = "rbxassetid://118869628234830"
local C = {
	Dark = Color3.fromRGB(11, 10, 23), Purple = Color3.fromRGB(26, 21, 56), MoonBlue = Color3.fromRGB(155, 190, 255),
	Lilac = Color3.fromRGB(185, 166, 255), Silver = Color3.fromRGB(211, 213, 223), White = Color3.fromRGB(248, 248, 255),
	Green = Color3.fromRGB(93, 255, 157), Red = Color3.fromRGB(255, 107, 129), Button = Color3.fromRGB(14, 13, 29),
	Gray = Color3.fromRGB(145, 147, 160),
}

-- Orden de carriles = orden de izquierda a derecha en pantalla.
local LANES = {
	{Name = "Left", Key = Enum.KeyCode.Z, Label = "Z", VK = 0x5A},
	{Name = "Down", Key = Enum.KeyCode.X, Label = "X", VK = 0x58},
	{Name = "Up", Key = Enum.KeyCode.Comma, Label = ",", VK = 0xBC},
	{Name = "Right", Key = Enum.KeyCode.Period, Label = ".", VK = 0xBE},
}
local LANE_BY_KEY = {}
for _, lane in ipairs(LANES) do LANE_BY_KEY[lane.Key] = lane end

-- ============================ LOG ============================
local Log = {Lines = {}, Max = 300}
local lastLogAt = {}
local function addLog(kind, msg)
	local line = string.format("[%6.1f] %-6s %s", os.clock() - T0, kind, msg)
	local L = Log.Lines
	L[#L + 1] = line
	if #L > Log.Max then table.remove(L, 1) end
	FNF.LogDirty = true
end
local function logEvery(key, secs, kind, msg)
	local now = os.clock()
	if now - (lastLogAt[key] or -1e9) >= secs then
		lastLogAt[key] = now
		addLog(kind, msg)
	end
end

addLog("INFO", string.format("V6 | VIM=%s keypress=%s Teclado=%s Touch=%s", tostring(VIM ~= nil),
	tostring(typeof(keypress) == "function"), tostring(UIS.KeyboardEnabled), tostring(UIS.TouchEnabled)))

-- ============================ TECLAS ============================
local pendingDown = {}
local Keys = {Sent = 0, Confirmed = 0, Failures = 0, Streak = 0, Backend = "-", Latency = 0.026, LatencyN = 0}

local function rawKey(down, kc, vk)
	if VIM then
		local ok = pcall(function() VIM:SendKeyEvent(down, kc, false, game) end)
		if ok then return true, "VIM" end
	end
	local fn = down and keypress or keyrelease
	if typeof(fn) == "function" and vk then
		local ok = pcall(fn, vk)
		if ok then return true, "keypress" end
	end
	return false, "ninguno"
end

-- Pulsacion corta (nota normal)
function Keys.Tap(lane, holdTime)
	local kc = lane.Key
	lane.Token = (lane.Token or 0) + 1
	local tok = lane.Token
	if lane.Held then rawKey(false, kc, lane.VK) end
	local ok, backend = rawKey(true, kc, lane.VK)
	if not ok then
		Keys.Failures += 1
		addLog("KEYERR", "No se pudo enviar " .. lane.Label .. " (" .. lane.Name .. "): ningun backend de teclado disponible")
		return false
	end
	Keys.Backend = backend
	Keys.Sent += 1
	lane.Held = true
	pendingDown[kc] = os.clock()
	task.delay(holdTime or 0.05, function()
		if lane.Token == tok then
			rawKey(false, kc, lane.VK)
			lane.Held = false
		end
	end)
	return true
end

-- Mantener apretada (nota larga). Se suelta con Keys.Release o por seguridad tras maxSecs.
function Keys.Hold(lane, maxSecs)
	local kc = lane.Key
	lane.Token = (lane.Token or 0) + 1
	local tok = lane.Token
	if lane.Held then rawKey(false, kc, lane.VK) end
	local ok, backend = rawKey(true, kc, lane.VK)
	if not ok then
		Keys.Failures += 1
		addLog("KEYERR", "No se pudo mantener " .. lane.Label .. " (" .. lane.Name .. "): ningun backend de teclado disponible")
		return false
	end
	Keys.Backend = backend
	Keys.Sent += 1
	lane.Held = true
	pendingDown[kc] = os.clock()
	task.delay(maxSecs or 10, function()
		if lane.Token == tok then
			rawKey(false, kc, lane.VK)
			lane.Held = false
		end
	end)
	return true
end

function Keys.Release(lane)
	lane.Token = (lane.Token or 0) + 1
	rawKey(false, lane.Key, lane.VK)
	lane.Held = false
end

local function releaseAll()
	for _, lane in ipairs(LANES) do Keys.Release(lane) end
end

track(UIS.InputBegan:Connect(function(input)
	local kc = input.KeyCode
	local sentAt = pendingDown[kc]
	if sentAt then
		pendingDown[kc] = nil
		-- Latencia real entre enviar la tecla y que el juego la recibe (mismo evento que ve el juego).
		local lat = math.clamp(os.clock() - sentAt, 0, 0.25)
		Keys.Latency = Keys.LatencyN == 0 and lat or (Keys.Latency * 0.8 + lat * 0.2)
		Keys.LatencyN += 1
		Keys.Confirmed += 1
		if Keys.Streak > 0 then addLog("KEYOK", "Teclas confirmadas de nuevo") end
		Keys.Streak = 0
		if Keys.Confirmed == 1 then addLog("KEYOK", "Primera tecla confirmada por UserInputService (backend " .. Keys.Backend .. ")") end
	end
end))

-- Modo PC opcional: un hook global de __index cuesta FPS, por eso solo se instala si lo activas.
local function installPCSpoof()
	if FNF.SpoofInstalled then return true end
	local ok, err = pcall(function()
		assert(typeof(hookmetamethod) == "function" and typeof(checkcaller) == "function", "hookmetamethod/checkcaller no disponibles")
		local old
		local wrap = typeof(newcclosure) == "function" and newcclosure or function(f) return f end
		old = hookmetamethod(game, "__index", wrap(function(self, key)
			if FNF.SpoofPC and self == UIS and not checkcaller() then
				if key == "TouchEnabled" then return false end
				if key == "KeyboardEnabled" or key == "MouseEnabled" then return true end
			end
			return old(self, key)
		end))
	end)
	if ok then
		FNF.SpoofInstalled = true
		addLog("PC", "Modo PC instalado (TouchEnabled=false, KeyboardEnabled=true para los scripts del juego)")
	else
		addLog("PC", "Modo PC no disponible en este executor: " .. tostring(err))
	end
	return ok
end

-- ============================ GUI BASE ============================
local function mk(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	if parent then o.Parent = parent end
	return o
end
local function corner(o, r) return mk("UICorner", {CornerRadius = r == "full" and UDim.new(1, 0) or UDim.new(0, r)}, o) end
local function stroke(o, color, th, tr)
	return mk("UIStroke", {Color = color, Thickness = th, Transparency = tr or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, o)
end
local function text(parent, str, size, color, font, xa)
	return mk("TextLabel", {BackgroundTransparency = 1, Text = str, TextSize = size, TextColor3 = color,
		Font = font or Enum.Font.GothamMedium, TextXAlignment = xa or Enum.TextXAlignment.Left}, parent)
end
local function tween(o, t, props) TweenService:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), props):Play() end

local function fmtNum(v)
	local s = string.format("%.2f", v)
	s = s:gsub("0+$", ""):gsub("%.$", "")
	return s
end

local parentGui
if typeof(gethui) == "function" then pcall(function() parentGui = gethui() end) end
if not parentGui then pcall(function() parentGui = game:GetService("CoreGui") end) end
local gui = mk("ScreenGui", {Name = "CelestialFNF", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling})
if not (parentGui and pcall(function() gui.Parent = parentGui end)) then gui.Parent = pg end

-- ============================ AUTOAJUSTE ============================
local BASE_LEAD, MAX_TRIM, STEP_MS, WINDOW = 46.5, 18, 3, 12
local SAVE_FILE = "FNFRemix_Auto.txt"
local Auto = {sum = 0, count = 0, dir = 1, prev = nil, read = 0, lastPress = -1e9, lastJudge = -1e9, seen = {}, seenN = 0}

local function saveAuto()
	if typeof(writefile) == "function" then pcall(writefile, SAVE_FILE, FNF.Side .. ";" .. tostring(FNF.TrimMs)) end
end
pcall(function()
	if typeof(readfile) ~= "function" then return end
	local side, trim = string.match(readfile(SAVE_FILE), "^(%a+);(-?[%d%.]+)")
	if side == "left" or side == "right" or side == "auto" then FNF.Side = side end
	FNF.TrimMs = math.clamp(tonumber(trim) or 0, -MAX_TRIM, MAX_TRIM)
end)

local WORDS = {marvelous = 1, sick = 1, perfect = 1, great = 0.8, good = 0.6, ok = 0.4, bad = 0.2, shit = 0, miss = 0}

local function judge(score, word)
	local now = os.clock()
	-- Solo cuenta si el bot acaba de pulsar (o es un Miss) y no es un duplicado.
	if not FNF.Enabled or not FNF.AutoTrim or now - Auto.lastPress > 0.6 or now - Auto.lastJudge < 0.05 then return end
	Auto.lastJudge = now
	Auto.read += 1
	if Auto.read <= 8 then addLog("JUDGE", "Calificacion leida: " .. word) end
	Auto.sum += score
	Auto.count += 1
	if Auto.count < WINDOW then return end
	local avg = Auto.sum / Auto.count
	Auto.sum, Auto.count = 0, 0
	-- Casi perfecto: no tocar nada. Si empeoro respecto al bloque anterior: probar en sentido contrario.
	if avg >= 0.95 then Auto.prev = avg return end
	if Auto.prev and avg < Auto.prev - 0.03 then Auto.dir = -Auto.dir end
	Auto.prev = avg
	if math.abs(FNF.TrimMs + Auto.dir * STEP_MS) > MAX_TRIM then Auto.dir = -Auto.dir end
	FNF.TrimMs += Auto.dir * STEP_MS
	addLog("TRIM", string.format("Puntaje %d%% -> adelanto base %s ms", math.floor(avg * 100), fmtNum(BASE_LEAD + FNF.TrimMs)))
	saveAuto()
end

local function readText(o)
	local str = string.lower((o.Text:gsub("<[^>]->", "")))
	if #str > 24 or not o.Visible then return end
	local word = string.match(str, "^%s*(%a+)[%s!%.]*$")
	if word and WORDS[word] then judge(WORDS[word], word) end
end

local watched = setmetatable({}, {__mode = "k"})
local function watch(o, isNew)
	if watched[o] or o:IsDescendantOf(gui) then return end
	if o:IsA("TextLabel") then
		watched[o] = true
		track(o:GetPropertyChangedSignal("Text"):Connect(function() readText(o) end))
		track(o:GetPropertyChangedSignal("Visible"):Connect(function() readText(o) end))
		if isNew then task.defer(readText, o) end
	elseif isNew and o:IsA("ImageLabel") then
		task.defer(function()
			local parent = o.Parent
			if not parent or not FNF.Enabled then return end
			local name = string.lower(o.Name)
			if WORDS[name] then judge(WORDS[name], name) return end
			-- Diagnostico: imagenes que aparecen justo tras pulsar (posible calificacion por imagen).
			local key = o.Name .. "|" .. parent.Name .. "|" .. o.Image
			if os.clock() - Auto.lastPress < 0.3 and Auto.seenN < 20 and not Auto.seen[key]
				and parent.Name ~= "Notes" and not string.find(name, "hold") then
				Auto.seen[key] = true
				Auto.seenN += 1
				addLog("JUDGE?", string.format("nombre=%s padre=%s imagen=%s", o.Name, parent.Name, o.Image))
			end
		end)
	end
end

-- ============================ DETECTOR ============================
local MIN_SZ, MAX_SZ = 24, 260
local cands, frameCand, tracks, rejectUntil = {}, {}, {}, {}
local Rows, Field = {}, nil
local Stats = {Pressed = 0, Hits = 0, Misses = 0, Moving = 0, Statics = 0, Holds = 0, Bars = 0, Chains = 0, BarsSeen = 0, ChainsSeen = 0}
local Perf = {dt = 1 / 60}
local Pend = {}
local Hold = {}
local lastMovingAt, lastFieldCalc, lastStepAt = 0, 0, 0
local lastLanePress = {0, 0, 0, 0}
local everMoved = setmetatable({}, {__mode = "k"})
local Probe = {votes = {0, 0}, n = 0, phase = nil, nextAt = 0, start = nil, nearAt = {}, lane = 0, nameDone = false}
local function resetCalib()
	Probe.votes, Probe.n, Probe.phase, Probe.nextAt = {0, 0}, 0, nil, 0
	Probe.start, Probe.nearAt, Probe.lane, Probe.nameDone = nil, {}, 0, false
end

local function addCand(o)
	if o:IsA("ImageLabel") or o:IsA("ImageButton") then
		if not o:IsDescendantOf(gui) then cands[o] = o:FindFirstAncestorWhichIsA("ScreenGui") or false end
	elseif o:IsA("Frame") then
		-- Los Frame solo cuentan como posibles barras de notas largas (nunca como notas/receptores).
		if not o:IsDescendantOf(gui) then
			cands[o] = o:FindFirstAncestorWhichIsA("ScreenGui") or false
			frameCand[o] = true
		end
	end
end
pcall(function() for _, d in ipairs(pg:GetDescendants()) do addCand(d) end end)
track(pg.DescendantAdded:Connect(addCand))
pcall(function() for _, d in ipairs(pg:GetDescendants()) do watch(d, false) end end)
track(pg.DescendantAdded:Connect(function(o) watch(o, true) end))
track(pg.DescendantRemoving:Connect(function(o) cands[o] = nil frameCand[o] = nil tracks[o] = nil rejectUntil[o] = nil end))

local function resetTrack(t, cx, cy, now, top, bot)
	t.prevY = t.y
	t.n, t.vx, t.vy = 1, 0, 0
	t.hist = {{now, cx, cy, top, bot}}
	t.pressed, t.scored, t.static = false, false, false
	t.x0, t.y0 = cx, cy
	t.x, t.y, t.t = cx, cy, now
	t.resets += 1
end

local function rejectFor(o, now)
	if everMoved[o] then
		-- Objeto que ya fue nota: el juego lo recicla, se revisa pronto para no perder la nota siguiente.
		rejectUntil[o] = now + 0.08 + math.random() * 0.07
	else
		rejectUntil[o] = now + 0.4 + math.random() * 0.3
	end
	tracks[o] = nil
end

-- Revisa un candidato: notas (cuadradas) van a `moving`, barras alargadas a `bars`.
local function process(o, g, t, now, moving, bars)
	if not (g and g.Enabled and o.Visible) then
		rejectFor(o, now)
		return
	end
	local s = o.AbsoluteSize
	local sx, sy = s.X, s.Y
	local isSquare = (not frameCand[o]) and sx >= MIN_SZ and sx <= MAX_SZ and sy >= MIN_SZ and sy <= MAX_SZ and sx / sy > 0.6 and sx / sy < 1.6
	local isBar = (not isSquare) and sx >= 8 and sx <= 220 and sy >= sx * 1.8 and sy <= 3000
	if not (isSquare or isBar) then
		rejectFor(o, now)
		return
	end
	local p = o.AbsolutePosition
	local top, bot = p.Y, p.Y + sy
	local cx, cy = p.X + sx * 0.5, p.Y + sy * 0.5
	if not t then
		tracks[o] = {o = o, x = cx, y = cy, x0 = cx, y0 = cy, prevY = cy, t = now, n = 1, size = sx, vx = 0, vy = 0,
			hist = {{now, cx, cy, top, bot}}, resets = 0, pressed = false, scored = false, static = false,
			top = top, bot = bot, w = sx, h = sy, bar = isBar}
		return
	end
	t.size, t.top, t.bot, t.w, t.h, t.bar = sx, top, bot, sx, sy, isBar
	if t.static then
		if math.abs(cy - t.y) + math.abs(cx - t.x) > 1.5 then
			resetTrack(t, cx, cy, now, top, bot)
		else
			t.x, t.y, t.t = cx, cy, now
		end
		return
	end
	if now - t.t > 0.25 or math.abs(cy - t.y) > sy * 3 or math.abs(cx - t.x) > sx * 3 then
		resetTrack(t, cx, cy, now, top, bot)
		return
	end
	local h = t.hist
	h[#h + 1] = {now, cx, cy, top, bot}
	if #h > 10 then table.remove(h, 1) end
	t.x, t.y, t.t = cx, cy, now
	t.n += 1
	if #h >= 3 then
		local a, b = h[1], h[#h]
		local span = b[1] - a[1]
		if span >= 0.04 then
			t.vx = (b[2] - a[2]) / span
			if isBar then
				-- Una barra puede achicarse al ser golpeada: se usa el borde que mas se mueve.
				local vt, vb = (b[4] - a[4]) / span, (b[5] - a[5]) / span
				t.vy = math.abs(vt) >= math.abs(vb) and vt or vb
			else
				t.vy = (b[3] - a[3]) / span
			end
		end
	end
	local avy, avx = math.abs(t.vy), math.abs(t.vx)
	local measured = #h >= 4 and avy >= 150 and avy <= 8000 and avx <= avy * 0.3
	local isMoving = measured
	if not isMoving and not isBar and #h >= 2 and Field and Field.v then
		-- Via rapida: con 2 frames basta si la nota avanza a la velocidad global del campo.
		local a, b = h[1], h[#h]
		local span = b[1] - a[1]
		local dy = (b[3] - a[3]) * Field.dirv
		local dx = math.abs(b[2] - a[2])
		if span >= 0.008 and dy >= Field.v * span * 0.6 and dy <= Field.v * span * 1.6 and dx <= dy * 0.3 then
			t.vy, t.vx = Field.v * Field.dirv, 0
			isMoving = true
		end
	end
	t.measured = measured
	if isMoving then
		everMoved[o] = true
		if isBar then
			bars[#bars + 1] = t
			if not t.logged then
				t.logged = true
				Stats.BarsSeen += 1
				if Stats.BarsSeen <= 4 then
					addLog("BAR", string.format("Barra larga detectada: %s [%s] ancho=%d alto=%d padre=%s", o.Name, o.ClassName,
						math.floor(sx), math.floor(sy), o.Parent and o.Parent.Name or "?"))
				end
			end
		else
			moving[#moving + 1] = t
		end
	elseif t.n >= 12 and avx < 8 and avy < 8 then
		t.static = true
		t.hist = {}
	end
end

-- Agrupa receptores estaticos en filas y mantiene el puntaje de llegadas de cada fila.
local function rebuildRows(now)
	local statics = {}
	for _, t in pairs(tracks) do
		if t.static and not t.bar then statics[#statics + 1] = t end
	end
	Stats.Statics = #statics
	table.sort(statics, function(a, b) return a.y < b.y end)
	local groups, cur = {}, nil
	for _, s in ipairs(statics) do
		if cur and math.abs(s.y - cur.y) <= cur.size * 0.4 then
			if math.abs(s.size - cur.size) <= cur.size * 0.2 then cur.items[#cur.items + 1] = s end
		else
			cur = {y = s.y, size = s.size, items = {s}}
			groups[#groups + 1] = cur
		end
	end
	for _, grp in ipairs(groups) do
		if #grp.items >= 4 then
			table.sort(grp.items, function(a, b) return a.x < b.x end)
			local cols = {}
			for _, it in ipairs(grp.items) do
				local last = cols[#cols]
				if not last or it.x - last.x > grp.size * 0.3 then cols[#cols + 1] = it end
			end
			if #cols >= 4 then
				local entry
				for _, e in ipairs(Rows) do
					if math.abs(e.y - grp.y) <= grp.size * 0.4 and math.abs(e.size - grp.size) <= grp.size * 0.2 then
						entry = e
						break
					end
				end
				if not entry then
					entry = {y = grp.y, size = grp.size, score = 0}
					Rows[#Rows + 1] = entry
				end
				entry.y, entry.size, entry.seen, entry.cols = grp.y, grp.size, now, cols
			end
		end
	end
	for i = #Rows, 1, -1 do
		if now - (Rows[i].seen or 0) > 20 then
			if Field == Rows[i] then Field = nil end
			table.remove(Rows, i)
		end
	end
	if Field and now - Field.seen > 3 then
		Field = nil
		addLog("FIELD", "Campo perdido (receptores no visibles por 3 s)")
		FNF.SideMemo = nil
		resetCalib()
	end
	-- Receptores grandes primero; no hace falta esperar una llegada.
	local function rank(e)
		return (#e.cols >= 8 and 100000 or 0) + (e.size >= 50 and 10000 or 0) + math.min(e.score, 50) * 100 + e.size
	end
	local best
	for _, e in ipairs(Rows) do
		if (e.score >= 1 or e.size >= 50) and e.cols and now - e.seen <= 3 and (not best or rank(e) > rank(best)) then best = e end
	end
	if best and best ~= Field and (not Field or rank(best) >= rank(Field) + 300) then
		Field = best
		FNF.SideMemo = nil
		resetCalib()
		addLog("FIELD", string.format("Campo: y=%d tamano=%d columnas=%d llegadas=%d", math.floor(best.y), math.floor(best.size), #best.cols, best.score))
	end
end

-- Carril (1..4) de una coordenada x, o nil si no esta alineada con ninguna de las 4 columnas del jugador.
-- base = 0 (jugador a la izquierda) o nc - 4 (jugador a la derecha).
local function laneFor(cols, base, x, tol)
	local bi, bd
	for i = 1, 4 do
		local d = math.abs(x - cols[base + i].x)
		if not bd or d < bd then bi, bd = i, d end
	end
	if bi and bd <= cols[base + bi].size * tol then return bi end
	return nil
end

local function byDn(a, b) return a.dn < b.dn end

-- Nota normal que es la cabeza de una nota larga (barra o cadena), o nil.
local function holdForHead(n, hb)
	for _, o in ipairs(hb) do
		if o.lane == n.lane then
			if o.kind == "chain" then
				if o.first == n then return o end
			elseif math.abs(n.dn - o.dLead) <= n.size * 1.4 and n.dn <= o.dTail then
				return o
			end
		end
	end
	return nil
end

-- Tapa del final de una barra (no se pulsa).
local function isEndCap(n, hb)
	for _, o in ipairs(hb) do
		if o.kind == "bar" and o.lane == n.lane and n.dn >= o.dTail - n.size * 0.3 and n.dn <= o.dTail + n.size * 1.2 then
			return true
		end
	end
	return false
end

local function headNear(o, moving)
	for _, n in ipairs(moving) do
		if n.lane == o.lane and math.abs(n.dn - o.dLead) <= n.size * 1.4 then return true end
	end
	return false
end

local curBase = 0
local function startHold(bi, o, now, sendLead)
	local lane = LANES[bi]
	local est = math.clamp(o.dTail / math.max(o.v, 1), 0.05, 15)
	if Keys.Hold(lane, est + 2) then
		Stats.Holds += 1
		Hold[bi] = {since = now, est = est, endAt = now + est - sendLead, idx = Stats.Holds, base = curBase}
		if Stats.Holds <= 12 or Stats.Holds % 10 == 0 then
			addLog("HOLD", string.format("#%d %s inicio (%s) largo=%dpx est=%.2fs", Stats.Holds, lane.Name, o.kind, math.floor(o.dTail - o.dLead), est))
		end
		return true
	end
	return false
end

-- ====================== DETECCION DEL LADO (V5) ======================
-- Mientras el lado no se conoce se juegan LOS DOS lados (play(0) y play(nc - 4)): no se pierde ninguna nota tuya.
-- Pistas en orden: 1) nombres de los contenedores, 2) sondeo de receptores (solo reaccionan los del jugador).
local CTX = {both = false}
local PROBE_PROPS = {"Image", "ImageRectOffset", "ImageRectSize", "ImageColor3", "ImageTransparency", "BackgroundColor3",
	"BackgroundTransparency", "Rotation", "AbsoluteSize", "Visible"}
local ENEMY_TOK = {"opponent", "enemy", "opp", "cpu", "dad", "rival", "villain"}
local PLAYER_TOK = {"player", "boyfriend", "localplayer"}
local BF_PAT = {"^bf$", "^bf[%W%d]", "[%W]bf$", "[%W]bf[%W%d]"}

-- Grupo (1 = izquierda, 2 = derecha) y carril (1..4) de una coordenada x, o nil si es ambiguo / fuera de columnas.
local function groupOf(cols, nc, x)
	local bi, bd
	for i = 1, nc do
		local d = math.abs(x - cols[i].x)
		if not bd or d < bd then bi, bd = i, d end
	end
	if not bi or bd > cols[bi].size * 0.45 then return nil end
	local inL, inR = bi <= 4, bi >= nc - 3
	if inL and not inR then return 1, bi end
	if inR and not inL then return 2, bi - (nc - 4) end
	return nil
end

local function chainNames(o)
	local t, cur, depth = {}, o, 0
	while cur and cur ~= game and depth < 25 do
		t[#t + 1] = cur.Name:lower()
		cur = cur.Parent
		depth += 1
	end
	return t
end

local function classify(list)
	local enemy, player = false, false
	for _, nm in ipairs(list) do
		for _, tk in ipairs(ENEMY_TOK) do if nm:find(tk, 1, true) then enemy = true end end
		for _, tk in ipairs(PLAYER_TOK) do if nm:find(tk, 1, true) then player = true end end
		for _, pt in ipairs(BF_PAT) do if nm:find(pt) then player = true end end
	end
	if enemy then return "enemy" end
	if player then return "player" end
	return nil
end

-- Lado del jugador segun los nombres de los contenedores que NO comparten los dos grupos de receptores.
local function nameSideOf(cols, nc)
	local A, B = chainNames(cols[1].o), chainNames(cols[nc].o)
	local setA, setB, dA, dB = {}, {}, {}, {}
	for _, n in ipairs(A) do setA[n] = true end
	for _, n in ipairs(B) do setB[n] = true end
	for _, n in ipairs(A) do if not setB[n] then dA[#dA + 1] = n end end
	for _, n in ipairs(B) do if not setA[n] then dB[#dB + 1] = n end end
	local ca, cb = classify(dA), classify(dB)
	local side
	if ca == "enemy" and cb ~= "enemy" then side = "right"
	elseif cb == "enemy" and ca ~= "enemy" then side = "left"
	elseif ca == "player" and cb ~= "player" then side = "left"
	elseif cb == "player" and ca ~= "player" then side = "right" end
	return side, dA, dB
end

local function snapObj(o)
	local s = {}
	pcall(function()
		for i = 1, #PROBE_PROPS do s[i] = o[PROBE_PROPS[i]] end
		local k = #PROBE_PROPS
		local kids = o:GetChildren()
		for ci = 1, math.min(#kids, 6) do
			local c = kids[ci]
			if c:IsA("GuiObject") then
				k += 1 s[k] = c.Visible
				if c:IsA("ImageLabel") or c:IsA("ImageButton") then
					k += 1 s[k] = c.ImageTransparency
					k += 1 s[k] = c.Image
				end
			end
		end
		s.n = k
	end)
	return s
end

local function diffSnap(a, b)
	local n = math.max(a.n or 0, b.n or 0)
	for i = 1, n do
		if a[i] ~= b[i] then return i <= #PROBE_PROPS and PROBE_PROPS[i] or "hijo" end
	end
	return nil
end

local function decideSide(side, why)
	FNF.SideMemo = side
	addLog("SIDE", string.format("Tu lado: %s (%s). Desde ahora solo se pulsan tus notas.", side == "left" and "Izquierda" or "Derecha", why))
end

-- Devuelve la base de las 4 columnas del jugador (0 = izquierda, nc - 4 = derecha) o nil si aun no se sabe
-- (entonces step() juega los dos lados). Tambien hace el sondeo de receptores.
local function resolveBase(cols, nc, moving, fy, now)
	if nc <= 4 then return 0 end
	if FNF.Side == "left" then return 0 end
	if FNF.Side == "right" then return nc - 4 end
	local memo = FNF.SideMemo
	if memo then return memo == "left" and 0 or nc - 4 end
	local P = Probe
	if not P.start then P.start = now end

	-- 1) Nombres (instantaneo)
	if not P.nameDone then
		P.nameDone = true
		local side, dA, dB = nameSideOf(cols, nc)
		addLog("SIDE", "Nombres izq=[" .. table.concat(dA, ",", 1, math.min(#dA, 4)) .. "] der=[" .. table.concat(dB, ",", 1, math.min(#dB, 4)) .. "]")
		if side then
			decideSide(side, "por los nombres")
			return side == "left" and 0 or nc - 4
		end
	end

	-- Carriles con notas cerca del receptor (no sirven para sondear)
	for _, n in ipairs(moving) do
		local g, ln = groupOf(cols, nc, n.x)
		if g then
			local dirv = n.vy > 0 and 1 or -1
			local dn = (fy - n.y) * dirv
			if math.abs(dn) < math.max(n.size * 4, math.abs(n.vy) * 0.35) then P.nearAt[g * 10 + ln] = now end
		end
	end

	-- 2) Sondeo: pulsar una tecla en un carril tranquilo y ver que receptor reacciona
	if P.phase == "wait" then
		if now - P.at >= 0.14 then
			P.phase = nil
			P.nextAt = now + 0.3
			local li = P.lane
			local clean = (P.nearAt[10 + li] or -9) < P.at and (P.nearAt[20 + li] or -9) < P.at
			local d1 = diffSnap(P.b1, snapObj(cols[li].o))
			local d2 = diffSnap(P.b2, snapObj(cols[nc - 4 + li].o))
			if P.n < 8 then
				addLog("PROBE", string.format("tecla %s%s: izq %s | der %s", LANES[li].Label, clean and "" or " (descartado, habia notas)",
					d1 or "sin cambio", d2 or "sin cambio"))
			end
			if clean then
				P.n += 1
				if d1 and not d2 then P.votes[1] += 1 elseif d2 and not d1 then P.votes[2] += 1 end
			end
		end
	elseif now >= P.nextAt and now - P.start >= 0.15 then
		for k = 0, 3 do
			local li = (P.lane + k) % 4 + 1
			if now - (P.nearAt[10 + li] or -9) >= 0.45 and now - (P.nearAt[20 + li] or -9) >= 0.45
				and not LANES[li].Held and Hold[li] == nil then
				P.lane = li
				P.b1, P.b2 = snapObj(cols[li].o), snapObj(cols[nc - 4 + li].o)
				Keys.Tap(LANES[li], 0.06)
				P.phase, P.at = "wait", now
				break
			end
		end
	end

	local v = P.votes
	if v[1] >= 2 and v[2] == 0 or (v[1] >= 1 and v[2] == 0 and P.n >= 4) then
		decideSide("left", "sondeo de receptores")
		return 0
	elseif v[2] >= 2 and v[1] == 0 or (v[2] >= 1 and v[1] == 0 and P.n >= 4) then
		decideSide("right", "sondeo de receptores")
		return nc - 4
	end
	if P.n >= 10 then
		addLog("WARN", "No pude detectar tu lado (los receptores no reaccionan de forma distinguible). Se pulsan ambos lados; elige 'Tu lado' a mano.")
		P.n, P.votes, P.nextAt = 0, {0, 0}, now + 5
	end
	return nil
end

local function sideText()
	local f = Field
	if not f or not f.cols then return "-" end
	if #f.cols <= 4 then return "unico" end
	if FNF.Side == "left" then return "Izq" end
	if FNF.Side == "right" then return "Der" end
	if FNF.SideMemo then return (FNF.SideMemo == "left" and "Izq" or "Der") .. "(auto)" end
	return string.format("ambos %d/%d", Probe.votes[1], Probe.votes[2])
end

-- Una nota nueva despues de la cola de una barra larga no es parte de ella.
local function insideBar(n, hb)
	for _, o in ipairs(hb) do
		if o.kind == "bar" and o.lane == n.lane and n.dn <= o.dTail + n.size * 0.3 then return true end
	end
	return false
end

-- Juega un lado (base = 0 izquierda, nc - 4 derecha) con los datos del frame en CTX.
local function play(base)
	local cols, fy, moving, bars, now = CTX.cols, CTX.fy, CTX.moving, CTX.bars, CTX.now
	local leadTotal, sendLead = CTX.leadTotal, CTX.sendLead
	local refSize = cols[base + 4].size
	curBase = base

	-- Objetos "largos" de este frame: barras alargadas y cadenas de segmentos pegados (3 o mas).
	local hb = {}
	for _, b in ipairs(bars) do
		local bi = laneFor(cols, base, b.x, 0.6)
		if bi then
			local dirv = b.vy > 0 and 1 or -1
			local lead = dirv > 0 and b.bot or b.top
			local trail = dirv > 0 and b.top or b.bot
			hb[#hb + 1] = {kind = "bar", lane = bi, v = math.abs(b.vy), dirv = dirv, dLead = (fy - lead) * dirv, dTail = (fy - trail) * dirv, ref = b}
		end
	end
	local byLane = {{}, {}, {}, {}}
	for _, n in ipairs(moving) do
		n.lane, n.inChain, n.chainObj = nil, false, nil
		local bi = laneFor(cols, base, n.x, 0.45)
		if bi then
			n.lane = bi
			n.dirv = n.vy > 0 and 1 or -1
			n.dn = (fy - n.y) * n.dirv
			local L = byLane[bi]
			L[#L + 1] = n
		end
	end
	local chains = 0
	for bi = 1, 4 do
		local L = byLane[bi]
		if #L >= 3 then
			table.sort(L, byDn)
			local i = 1
			while i <= #L do
				local j = i
				while j < #L and (L[j + 1].dn - L[j].dn) <= L[j].size * 1.05 do j += 1 end
				if j - i >= 3 then
					local first, last = L[i], L[j]
					local o = {kind = "chain", lane = bi, first = first, v = math.abs(first.vy), dirv = first.dirv,
						dLead = first.dn - first.size * 0.5, dTail = last.dn + last.size * 0.5}
					hb[#hb + 1] = o
					chains += 1
					for k = i, j do L[k].inChain, L[k].chainObj = true, o end
					if not first.chainLogged then
						first.chainLogged = true
						Stats.ChainsSeen += 1
						if Stats.ChainsSeen <= 4 then
							addLog("CHAIN", string.format("Cadena de %d segmentos pegados en %s (posible nota larga)", j - i + 1, LANES[bi].Name))
						end
					end
				end
				i = j + 1
			end
		end
	end
	Stats.Chains = chains

	-- 1) Mantener o soltar las notas largas en curso
	for bi = 1, 4 do
		local h = Hold[bi]
		if h and h.base == base then
			local lane = LANES[bi]
			if not lane.Held then
				Hold[bi] = nil
			else
				local keep = false
				for _, o in ipairs(hb) do
					if o.lane == bi and o.dLead <= o.v * leadTotal + refSize * 0.6 and o.dTail > o.v * sendLead then
						keep = true
						break
					end
				end
				if not keep and now < h.endAt and now - h.since < h.est * 0.85 then
					keep = true -- la barra desaparecio antes de tiempo: se sigue la estimacion del inicio
				end
				if not keep then
					Keys.Release(lane)
					Hold[bi] = nil
					if h.idx <= 12 or h.idx % 10 == 0 then
						addLog("HOLD", string.format("#%d %s fin tras %.2fs (est %.2fs)", h.idx, lane.Name, now - h.since, h.est))
					end
				end
			end
		end
	end

	-- 2) Notas largas sin cabeza separada: la propia barra dispara el inicio
	for _, o in ipairs(hb) do
		if o.kind == "bar" and not Hold[o.lane] and o.dLead <= o.v * leadTotal and o.dLead >= -refSize * 0.9 and o.dTail > o.v * sendLead then
			if not headNear(o, moving) then startHold(o.lane, o, now, sendLead) end
		end
	end

	-- 3) Notas normales y cabezas de notas largas
	for _, n in ipairs(moving) do
		if not n.pressed and n.lane then
			local bi = n.lane
			local v = math.abs(n.vy)
			if n.dn <= v * leadTotal then
				local skip = n.inChain and n.chainObj.first ~= n
				local ho = nil
				if not skip then
					ho = holdForHead(n, hb)
					if not ho and isEndCap(n, hb) then skip = true end
				end
				if not skip and Hold[bi] ~= nil then
					-- Con una larga en curso solo se omiten las notas que forman parte de ella; una nota nueva
					-- despues de su cola SI se pulsa (Keys.Tap suelta la tecla antes de volver a pulsar).
					if Hold[bi].base ~= base then skip = true
					elseif not ho and insideBar(n, hb) then skip = true
					else Hold[bi] = nil end
				end
				-- Modo "ambos lados": una nota pulsada hace <30 ms en el mismo carril ya queda cubierta por esa tecla.
				if not skip and CTX.both and now - lastLanePress[bi] < 0.03 then skip = true end
				-- Pulsa con retraso (hasta ~90 ms o 0.9 del tamano) antes que dejar pasar la nota.
				local lateLimit = -math.max(n.size * 0.9, v * 0.09)
				if skip or n.dn < lateLimit then
					n.pressed = true
				elseif now - lastLanePress[bi] >= 0.03 then
					-- (si el carril se pulso hace <30 ms NO se marca: se reintenta en el siguiente frame)
					n.pressed = true
					lastLanePress[bi] = now
					Auto.lastPress = now
					local ok
					if ho then ok = startHold(bi, ho, now, sendLead) else ok = Keys.Tap(LANES[bi], math.max(0.05, Perf.dt * 2.5)) end
					if ok then
						Stats.Pressed += 1
						if not CTX.both and #Pend < 40 then
							Pend[#Pend + 1] = {t = n, lane = bi, at = now, dist = n.dn, v = v, dirv = n.dirv, ry = fy, size = n.size, resets = n.resets}
						end
						if Stats.Pressed <= 15 or Stats.Pressed % 25 == 0 then
							addLog("NOTE", string.format("#%d %s (%s)%s vel=%d dist=%d adelanto=%dms", Stats.Pressed, LANES[bi].Name, LANES[bi].Label,
								ho and " LARGA" or "", math.floor(v), math.floor(n.dn), math.floor(leadTotal * 1000)))
						end
					end
				end
			end
		end
	end
end

local function step()
	local now = os.clock()
	local dtf = math.min(now - lastStepAt, 0.2)
	lastStepAt = now
	if dtf > 0 then Perf.dt = Perf.dt * 0.9 + dtf * 0.1 end

	-- Verificacion de teclas enviadas (siempre activa)
	for kc, sentAt in pairs(pendingDown) do
		if now - sentAt > 0.35 then
			pendingDown[kc] = nil
			Keys.Failures += 1
			Keys.Streak += 1
			local lane = LANE_BY_KEY[kc]
			addLog("KEYERR", "Tecla " .. (lane and lane.Label or "?") .. " (" .. (lane and lane.Name or "?") .. ") enviada pero NO confirmada por UserInputService")
			if Keys.Streak == 3 or Keys.Streak % 10 == 0 then
				addLog("KEYERR", string.format("%d teclas seguidas sin confirmar (backend %s): el emulado de teclado puede no estar llegando al juego", Keys.Streak, Keys.Backend))
			end
		end
	end

	if not FNF.Enabled then return end

	local moving, bars = {}, {}
	for o, g in pairs(cands) do
		local rej = rejectUntil[o]
		if not (rej and now < rej) then
			local t = tracks[o]
			if not (t and t.static and now - t.t < 0.05) then
				if o.Parent == nil then
					cands[o], frameCand[o], tracks[o], rejectUntil[o] = nil, nil, nil, nil
				else
					process(o, g, t, now, moving, bars)
				end
			end
		end
	end

	Stats.Moving, Stats.Bars = #moving, #bars
	if #moving > 0 then lastMovingAt = now end

	if now - lastFieldCalc >= 0.25 then
		lastFieldCalc = now
		rebuildRows(now)
		if not Field and #moving > 0 then
			logEvery("nofield", 8, "WARN", string.format("%d notas en movimiento; calibrando campo (filas candidatas=%d, aun sin llegadas validas)", #moving, #Rows))
		elseif #moving == 0 and now - math.max(lastMovingAt, FNF.EnabledAt) > 10 then
			logEvery("nomove", 15, "WARN", "Sin notas en movimiento detectadas (cancion no iniciada, o las flechas no son ImageLabel/ImageButton)")
		end
	end

	-- Puntaje de llegadas: la fila correcta es a la que las notas llegan (no la que solo tiene muchos objetos).
	for _, n in ipairs(moving) do
		if not n.scored and math.abs(n.y - n.y0) > n.size * 3 then
			local dirv = n.vy > 0 and 1 or -1
			for _, e in ipairs(Rows) do
				local dist = (e.y - n.y) * dirv
				if dist >= 0 and dist < n.size * 0.9 and e.cols then
					for _, c in ipairs(e.cols) do
						if math.abs(n.x - c.x) <= c.size * 0.45 then
							e.score += 1
							n.scored = true
							break
						end
					end
				end
				if n.scored then break end
			end
		end
	end

	-- Resultado de cada pulsacion (inferido: la nota desaparece cerca del receptor = acierto)
	for i = #Pend, 1, -1 do
		local p = Pend[i]
		local t = p.t
		local o = t.o
		local gone = o.Parent == nil or not o.Visible or tracks[o] ~= t or t.resets ~= p.resets
		local elapsed = now - p.at
		if gone then
			table.remove(Pend, i)
			local ly = (t.resets ~= p.resets) and t.prevY or t.y
			if elapsed <= 0.6 and math.abs(p.ry - ly) <= p.size * 1.3 then
				Stats.Hits += 1
				if Stats.Hits <= 10 or Stats.Hits % 20 == 0 then
					addLog("HIT", string.format("%s dist al pulsar=%d | al recibir el juego la tecla=%d px", LANES[p.lane].Name, math.floor(p.dist), math.floor(p.dist - p.v * Keys.Latency)))
				end
			else
				Stats.Misses += 1
				logEvery("miss", 0.25, "MISS", string.format("%s salio de pantalla lejos del receptor (dist al pulsar=%d)", LANES[p.lane].Name, math.floor(p.dist)))
			end
		elseif elapsed > 0.35 then
			table.remove(Pend, i)
			Stats.Misses += 1
			local dnow = (p.ry - t.y) * p.dirv
			logEvery("miss", 0.25, "MISS", string.format("%s la nota sigue visible | dist al pulsar=%d | al recibir=%d | ahora=%d px (negativo = ya paso)",
				LANES[p.lane].Name, math.floor(p.dist), math.floor(p.dist - p.v * Keys.Latency), math.floor(dnow)))
		end
	end

	if not Field or not Field.cols then return end
	local cols, nc = Field.cols, #Field.cols
	if nc < 4 then return end
	local fy = Field.y

	-- Velocidad global de scroll del campo (media movil de notas ya medidas).
	local sampled = 0
	for _, n in ipairs(moving) do
		if n.measured and sampled < 3 then
			sampled += 1
			local av = math.abs(n.vy)
			if not Field.v or (av > Field.v * 0.5 and av < Field.v * 2) then
				Field.v = Field.v and (Field.v * 0.9 + av * 0.1) or av
				Field.dirv = n.vy > 0 and 1 or -1
				Field.vmiss = 0
			else
				Field.vmiss = (Field.vmiss or 0) + 1
				if Field.vmiss > 20 then Field.v, Field.vmiss = av, 0 end
			end
		end
	end

	-- Lado del jugador: nil = aun sin decidir -> se juegan los dos lados para no perder ninguna nota.
	local base = resolveBase(cols, nc, moving, fy, now)
	local leadTotal = FNF.LeadMs / 1000 + Keys.Latency + Perf.dt * 0.5 + (FNF.AutoTrim and FNF.TrimMs or 0) / 1000
	FNF.ReleaseMs = math.clamp(Perf.dt * 2000 + 10, 35, 70)
	local sendLead = leadTotal - FNF.ReleaseMs / 1000
	CTX.cols, CTX.fy, CTX.moving, CTX.bars, CTX.now = cols, fy, moving, bars, now
	CTX.leadTotal, CTX.sendLead = leadTotal, sendLead
	if base then
		CTX.both = false
		play(base)
	else
		CTX.both = true
		play(0)
		play(nc - 4)
	end
end
track(RunService.RenderStepped:Connect(step))

function FNF.SetEnabled(v)
	FNF.Enabled = v
	if v then
		FNF.EnabledAt = os.clock()
		addLog("BOT", string.format("Bot ACTIVADO (adelanto %s ms, soltar +%s ms)", fmtNum(FNF.LeadMs), fmtNum(FNF.ReleaseMs)))
	else
		releaseAll()
		Pend = {}
		Hold = {}
		addLog("BOT", "Bot desactivado")
	end
end

-- ============================ UI ============================
local win = mk("Frame", {Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(300, 340), BackgroundColor3 = C.Dark, Visible = false}, gui)
corner(win, 18)
stroke(win, C.Lilac, 1.5, 0.2)
mk("UIGradient", {Color = ColorSequence.new(C.Dark, C.Purple), Rotation = 90}, win)
local winScale = mk("UIScale", {Scale = 1}, win)

local header = mk("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40)}, win)
local title = text(header, "FNF Remix", 13, C.White, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
title.Position, title.Size, title.TextTruncate = UDim2.fromOffset(42, 0), UDim2.new(1, -84, 1, 0), Enum.TextTruncate.AtEnd

local function smallBtn(str, xScale, xOff)
	local b = mk("TextButton", {AnchorPoint = Vector2.new(xScale, 0.5), Position = UDim2.new(xScale, xOff, 0.5, 0), Size = UDim2.fromOffset(30, 30),
		BackgroundColor3 = C.Button, AutoButtonColor = false, Text = str, TextColor3 = C.White, TextSize = 16, Font = Enum.Font.GothamBold}, header)
	corner(b, "full")
	stroke(b, C.Lilac, 1, 0.55)
	return b
end
local backBtn = smallBtn("<", 0, 8)
local closeBtn = smallBtn("X", 1, -8)

local content = mk("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 1, -40), ClipsDescendants = true}, win)
local function page() return mk("Frame", {BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false}, content) end
local menuPage, botPage, logPage = page(), page(), page()

local function button(parent, str, size, pos, cb, textSize)
	local b = mk("TextButton", {Size = size, Position = pos, BackgroundColor3 = C.Button, AutoButtonColor = false, Text = str,
		TextColor3 = C.White, TextSize = textSize or 14, Font = Enum.Font.GothamBold, TextWrapped = true}, parent)
	corner(b, 12)
	stroke(b, C.Lilac, 1, 0.45)
	b.Activated:Connect(cb)
	return b
end

local function showPage(name)
	menuPage.Visible, botPage.Visible, logPage.Visible = name == "menu", name == "bot", name == "log"
	backBtn.Visible = name ~= "menu"
	title.Text = ({menu = "FNF Remix", bot = "FNF Bot", log = "FNF REMIX KEYS ERROR LOG"})[name]
	FNF.Page = name
	FNF.LogDirty = true
end

-- Menu
button(menuPage, "FNF Bot", UDim2.new(1, -28, 0, 64), UDim2.fromOffset(14, 14), function() showPage("bot") end, 17)
button(menuPage, "FNF REMIX KEYS ERROR LOG", UDim2.new(1, -28, 0, 64), UDim2.fromOffset(14, 90), function() showPage("log") end, 15)
local menuHint = text(menuPage, "", 12, C.Gray)
menuHint.Position, menuHint.Size, menuHint.TextWrapped = UDim2.fromOffset(16, 164), UDim2.new(1, -32, 0, 40), true

-- Toggle
local function toggle(parent, y, str, init, cb)
	local row = mk("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 0, 30)}, parent)
	local l = text(row, str, 14, C.White)
	l.Size = UDim2.new(1, -56, 1, 0)
	local pill = mk("TextButton", {AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(46, 24),
		BackgroundColor3 = C.Button, Text = "", AutoButtonColor = false}, row)
	corner(pill, "full")
	stroke(pill, C.Lilac, 1, 0.5)
	local knob = mk("Frame", {AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(18, 18), BackgroundColor3 = C.Silver}, pill)
	corner(knob, "full")
	local state = init
	local function render(animate)
		local props = {Position = state and UDim2.new(1, -21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0), BackgroundColor3 = state and C.Green or C.Silver}
		if animate then tween(knob, 0.2, props) else for k, v in pairs(props) do knob[k] = v end end
	end
	pill.Activated:Connect(function() state = not state render(true) cb(state) end)
	render(false)
end

-- Pagina Bot
toggle(botPage, 6, "FNF Bot", false, function(v) FNF.SetEnabled(v) end)
toggle(botPage, 38, "Modo PC (avanzado)", false, function(v)
	if v and not installPCSpoof() then FNF.SpoofPC = false return end
	FNF.SpoofPC = v
	addLog("PC", v and "Modo PC ACTIVADO" or "Modo PC desactivado")
end)
toggle(botPage, 70, "Auto-ajuste adelanto", FNF.AutoTrim, function(v)
	FNF.AutoTrim = v
	if not v then FNF.TrimMs = 0 end
	saveAuto()
	addLog("TRIM", v and "Auto-ajuste ACTIVADO (+-18 ms, segun calificacion)" or "Auto-ajuste desactivado")
end)
local autoLabel = text(botPage, "", 12, C.MoonBlue, Enum.Font.GothamBold)
autoLabel.Position, autoLabel.Size, autoLabel.TextWrapped = UDim2.fromOffset(14, 108), UDim2.new(1, -28, 0, 52), true

-- Selector de lado: Auto / Izquierda / Derecha
local SIDE_LABEL = {auto = "Auto", left = "Izquierda", right = "Derecha"}
do
	local row = mk("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 168), Size = UDim2.new(1, -24, 0, 30)}, botPage)
	local lbl = text(row, "Tu lado", 13, C.White)
	lbl.Size = UDim2.new(0, 104, 1, 0)
	local sideBtn
	sideBtn = button(row, SIDE_LABEL[FNF.Side], UDim2.fromOffset(130, 28), UDim2.new(1, -130, 0, 1), function()
		local nxt = FNF.Side == "auto" and "left" or (FNF.Side == "left" and "right" or "auto")
		FNF.Side = nxt
		FNF.SideMemo = nil
		resetCalib()
		sideBtn.Text = SIDE_LABEL[nxt]
		saveAuto()
		addLog("SIDE", "Lado: " .. SIDE_LABEL[nxt])
	end, 13)
end

local statsLabel = text(botPage, "", 12, C.Silver, Enum.Font.Code)
statsLabel.Position, statsLabel.Size, statsLabel.TextWrapped, statsLabel.TextYAlignment = UDim2.fromOffset(14, 202), UDim2.new(1, -28, 0, 96), true, Enum.TextYAlignment.Top

-- Pagina Log
local keyStatus = text(logPage, "", 12, C.Gray, Enum.Font.GothamBold)
keyStatus.Position, keyStatus.Size, keyStatus.TextTruncate = UDim2.fromOffset(12, 2), UDim2.new(1, -24, 0, 22), Enum.TextTruncate.AtEnd
local scroll = mk("ScrollingFrame", {Position = UDim2.fromOffset(8, 26), Size = UDim2.new(1, -16, 1, -68), BackgroundColor3 = C.Button,
	BorderSizePixel = 0, ScrollBarThickness = 3, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y}, logPage)
corner(scroll, 10)
local logText = text(scroll, "", 11, C.Silver, Enum.Font.Code)
logText.Position, logText.Size, logText.AutomaticSize = UDim2.fromOffset(6, 4), UDim2.new(1, -12, 0, 0), Enum.AutomaticSize.Y
logText.TextWrapped, logText.TextYAlignment, logText.RichText = true, Enum.TextYAlignment.Top, false

local function testKeys()
	if FNF.Testing then return end
	FNF.Testing = true
	addLog("TEST", "Probando Z X , . (se enviara cada tecla una vez)")
	task.spawn(function()
		for _, lane in ipairs(LANES) do
			local before = Keys.Confirmed
			local ok = Keys.Tap(lane, 0.08)
			task.wait(0.45)
			if ok and Keys.Confirmed > before then
				addLog("TEST", lane.Label .. " (" .. lane.Name .. ") OK")
			else
				addLog("TEST", lane.Label .. " (" .. lane.Name .. ") FALLA: sin confirmacion")
			end
		end
		addLog("TEST", string.format("Latencia de tecla medida: %d ms", math.floor(Keys.Latency * 1000)))
		FNF.Testing = false
	end)
end

local function saveLog()
	local str = table.concat(Log.Lines, "\n")
	local saved, copied = false, false
	if typeof(writefile) == "function" then saved = pcall(writefile, "FNFRemix_Log.txt", str) end
	if typeof(setclipboard) == "function" then copied = pcall(setclipboard, str) end
	addLog("LOG", string.format("Guardado=%s Copiado=%s (FNFRemix_Log.txt)", tostring(saved), tostring(copied)))
end

button(logPage, "Probar", UDim2.new(0.31, -8, 0, 32), UDim2.new(0, 8, 1, -38), testKeys, 12)
button(logPage, "Guardar/Copiar", UDim2.new(0.38, -4, 0, 32), UDim2.new(0.31, 0, 1, -38), saveLog, 12)
button(logPage, "Limpiar", UDim2.new(0.31, -8, 0, 32), UDim2.new(0.69, 0, 1, -38), function() Log.Lines = {} FNF.LogDirty = true end, 12)

-- Abrir / cerrar
local function setOpen(v)
	FNF.Open = v
	if v then
		win.Visible = true
		winScale.Scale = 0.88
		tween(winScale, 0.25, {Scale = 1})
		showPage(FNF.Page)
	else
		tween(winScale, 0.18, {Scale = 0.88})
		task.delay(0.2, function() if not FNF.Open then win.Visible = false end end)
	end
end
backBtn.Activated:Connect(function() showPage("menu") end)
closeBtn.Activated:Connect(function() setOpen(false) end)
showPage("menu")

-- Burbuja (arrastrable; un toque abre/cierra)
local bubble = mk("ImageButton", {Name = "Bubble", Size = UDim2.fromOffset(62, 62), Position = UDim2.new(0, 16, 0.5, -31),
	BackgroundColor3 = C.Lilac, AutoButtonColor = false, Image = "", ZIndex = 2}, gui)
corner(bubble, "full")
mk("UIGradient", {Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(214, 208, 255)),
	ColorSequenceKeypoint.new(0.48, Color3.fromRGB(187, 160, 253)), ColorSequenceKeypoint.new(1, Color3.fromRGB(152, 128, 246))}), Rotation = 35}, bubble)
stroke(bubble, C.Lilac, 1.5, 0.1)
local logo = mk("ImageLabel", {BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Image = BUBBLE_ID, ScaleType = Enum.ScaleType.Crop, ZIndex = 3}, bubble)
corner(logo, "full")

do
	local dragging, moved, startPt, startPos = false, false, nil, nil
	bubble.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging, moved, startPt, startPos = true, false, input.Position, bubble.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					if not moved then setOpen(not FNF.Open) end
				end
			end)
		end
	end)
	track(UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
			local d = input.Position - startPt
			if d.Magnitude > 6 then moved = true end
			if moved then
				bubble.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end
	end))
end

-- Refresco de textos (4 Hz)
task.spawn(function()
	while FNF.Running do
		task.wait(0.25)
		if FNF.Open then
			if FNF.Page == "menu" then
				menuHint.Text = string.format("Bot: %s\nTeclas: Z=Left X=Down ,=Up .=Right", FNF.Enabled and "ON" or "OFF")
			elseif FNF.Page == "bot" then
				local total = FNF.LeadMs + (FNF.AutoTrim and FNF.TrimMs or 0) + Keys.Latency * 1000 + Perf.dt * 500
				local active = 0
				for _ in pairs(Hold) do active += 1 end
				autoLabel.Text = string.format("AUTO base %s ms | soltar %d ms\nCalificaciones leidas: %d%s", fmtNum(FNF.LeadMs + FNF.TrimMs),
					math.floor(FNF.ReleaseMs), Auto.read, Auto.read == 0 and " (sin ajuste)" or "")
				statsLabel.Text = string.format("%s | Campo %s | Lado %s\nPulsadas %d | Acierto* %d Fallo* %d\nLargas %d (act %d) bar %d cad %d\nMov %d Estat %d | Trim %+.1f ms\nTeclas %d env %d conf %d fallas\nAdelanto total %d ms (tecla %d + frame %d)",
		FNF.Enabled and "ON" or "OFF", Field and "OK" or "calibrando", sideText(), Stats.Pressed, Stats.Hits, Stats.Misses,
		Stats.Holds, active, Stats.Bars, Stats.Chains, Stats.Moving, Stats.Statics, FNF.AutoTrim and FNF.TrimMs or 0,
		Keys.Sent, Keys.Confirmed, Keys.Failures, math.floor(total), math.floor(Keys.Latency * 1000), math.floor(Perf.dt * 500))
			elseif FNF.Page == "log" then
				local good = Keys.Confirmed > 0 and Keys.Streak == 0
				keyStatus.TextColor3 = Keys.Streak > 0 and C.Red or (good and C.Green or C.Gray)
				keyStatus.Text = string.format("Teclas: %d env | %d conf | %d fallas | %s", Keys.Sent, Keys.Confirmed, Keys.Failures, Keys.Backend)
				if FNF.LogDirty then
					FNF.LogDirty = false
					local L, first = Log.Lines, math.max(1, #Log.Lines - 149)
					logText.Text = table.concat(L, "\n", first, #L)
					task.defer(function() scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteSize.Y)) end)
				end
			end
		end
	end
end)

function FNF.Destroy()
	FNF.Running = false
	FNF.Enabled = false
	FNF.SpoofPC = false
	pcall(releaseAll)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	if _G.CelestialFNF == FNF then _G.CelestialFNF = nil end
end

addLog("INFO", "FNF Bot V6 cargado. Toca la burbuja para abrir la ventana.")
