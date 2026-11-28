--[[
	Celestial Hub | FNF Remix Bot V5
	Cambios sobre V4 (a partir del log de 145 s):

	PRECISION ("Perfect")
	- PULSACION EXACTA: el bot calcula el instante preciso en que cada nota llega al receptor (promedio de varios muestreos)
	  y envia la tecla en ese instante, no en "el primer frame despues". Antes el error era de +-1 frame (10-20 ms).
	  Se puede apagar con "Pulsacion exacta" si tu dispositivo va justo de FPS.
	- AUTO-AJUSTE: lee el rating que muestra el juego (Perfect / Sick / Good / Bad) y prueba varios "Adelanto" (ms) para
	  quedarse con el que da mejor rating. Primero un barrido (5 valores x 20 notas), luego un refinado (+-4 ms) y lo fija.
	  El valor fijado se recuerda mientras no cierres el juego. Apagar/encender "Auto-ajuste" lo repite.
	  Si el juego no usa texto para el rating, el log lo dira (lineas NEWTXT / "no se detecta rating").

	FALLAS INVENTADAS
	- Se ignoran objetos que se mueven a otra velocidad que las notas (efectos del juego, splash...). Eran los "MISS" de
	  v=1531 / v=2697 / dist=173 del log anterior.
	- Una nota solo cuenta como fallo si paso el receptor sin ser consumida. Ya no cuentan los objetos que desaparecen lejos.
	- Se muestran las fallas REALES leidas del juego (Misses) junto a las estimadas.
	- El reintento solo ocurre cuando la nota esta en el receptor o muy cerca (antes reintentaba hasta 140 px antes).

	CAMPO
	- Hace falta ver 3 llegadas de notas para aceptar un campo (antes 1). En el log anterior las 4 primeras notas se perdieron
	  porque se eligio un campo equivocado (y=525) durante 5 s.
	- El log de FIELD muestra las posiciones x de las columnas y las escapadas muestran por que no se pulso la nota.

	Teclas: Left = Z | Down = X | Up = Comma (,) | Right = Period (.)
]]

if _G.CelestialFNF and type(_G.CelestialFNF.Destroy) == "function" then
	pcall(_G.CelestialFNF.Destroy)
end

local FNF = {Enabled = false, SpoofPC = false, LeadMs = 46.5, ReleaseMs = 40, Retry = true, Side = "Auto", Spin = true, AutoTune = true,
	EnabledAt = 0, Page = "menu", Open = false, Running = true, LogDirty = true}
if type(_G.CelestialFNF_Tuned) == "number" then FNF.LeadMs = _G.CelestialFNF_Tuned end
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
local Log = {Lines = {}, Max = 4000}
local lastLogAt = {}
local function addLog(kind, msg)
	local line = string.format("[%6.1f] %-6s %s", os.clock() - T0, kind, msg)
	local L = Log.Lines
	L[#L + 1] = line
	if #L > Log.Max + 400 then
		Log.Lines = table.move(L, #L - Log.Max + 1, #L, 1, {})
	end
	FNF.LogDirty = true
end
local function logEvery(key, secs, kind, msg)
	local now = os.clock()
	if now - (lastLogAt[key] or -1e9) >= secs then
		lastLogAt[key] = now
		addLog(kind, msg)
	end
end

local function saveLogFile()
	if typeof(writefile) ~= "function" then return false end
	return (pcall(writefile, "FNFRemix_Log.txt", table.concat(Log.Lines, "\n")))
end

local function fmtNum(v)
	local s = string.format("%.2f", v)
	s = s:gsub("0+$", ""):gsub("%.$", "")
	return s
end

addLog("INFO", string.format("V5 | VIM=%s keypress=%s Teclado=%s Touch=%s | adelanto inicial %s ms%s", tostring(VIM ~= nil),
	tostring(typeof(keypress) == "function"), tostring(UIS.KeyboardEnabled), tostring(UIS.TouchEnabled), fmtNum(FNF.LeadMs),
	type(_G.CelestialFNF_Tuned) == "number" and " (recordado del auto-ajuste)" or ""))

-- ============================ TECLAS ============================
local pendingDown = {}
local Keys = {Sent = 0, Confirmed = 0, Failures = 0, Streak = 0, Backend = "-", Latency = 0.03, LatencyN = 0}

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

local function doPress(lane, now)
	local ok, backend = rawKey(true, lane.Key, lane.VK)
	if not ok then
		Keys.Failures += 1
		addLog("KEYERR", "No se pudo enviar " .. lane.Label .. " (" .. lane.Name .. "): ningun backend de teclado disponible")
		lane.Held = false
		return false
	end
	Keys.Backend = backend
	Keys.Sent += 1
	lane.Held = true
	pendingDown[lane.Key] = now
	return true
end

-- Planificador de teclas por lane: Held (tecla abajo), pressAt (pulsacion pendiente), releaseAt (soltar un toque),
-- holdUntil (seguridad para notas largas).
local function startPress(lane, kind, holdTime, maxSecs, delay)
	local now = os.clock()
	lane.holdUntil = (kind == "hold") and (now + (maxSecs or 10)) or nil
	lane.releaseAt = nil
	lane.pressKind = kind
	lane.pressHold = holdTime or 0.045
	if lane.Held then
		rawKey(false, lane.Key, lane.VK)
		lane.Held = false
		delay = math.max(delay or 0, 0.012)
	end
	if delay and delay > 0 then
		lane.pressAt = now + delay
		return true
	end
	lane.pressAt = nil
	if not doPress(lane, now) then
		lane.holdUntil = nil
		return false
	end
	if kind == "tap" then lane.releaseAt = now + lane.pressHold end
	return true
end

function Keys.Tap(lane, holdTime, delay) return startPress(lane, "tap", holdTime, nil, delay) end
function Keys.Hold(lane, maxSecs, delay) return startPress(lane, "hold", nil, maxSecs, delay) end

function Keys.Release(lane)
	lane.pressAt, lane.releaseAt, lane.holdUntil = nil, nil, nil
	rawKey(false, lane.Key, lane.VK)
	lane.Held = false
end

local function releaseAll()
	for _, lane in ipairs(LANES) do Keys.Release(lane) end
end

local function pumpKeys(now)
	for _, lane in ipairs(LANES) do
		local pa = lane.pressAt
		if pa and now >= pa then
			lane.pressAt = nil
			if doPress(lane, now) then
				if lane.pressKind == "tap" then lane.releaseAt = now + (lane.pressHold or 0.045) end
			else
				lane.holdUntil = nil
			end
		end
		if lane.Held then
			if lane.releaseAt and now >= lane.releaseAt then
				rawKey(false, lane.Key, lane.VK)
				lane.Held = false
				lane.releaseAt = nil
			elseif lane.holdUntil and now >= lane.holdUntil then
				rawKey(false, lane.Key, lane.VK)
				lane.Held = false
				lane.holdUntil = nil
			end
		end
	end
end
track(RunService.Heartbeat:Connect(function() pumpKeys(os.clock()) end))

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

local parentGui
if typeof(gethui) == "function" then pcall(function() parentGui = gethui() end) end
if not parentGui then pcall(function() parentGui = game:GetService("CoreGui") end) end
local gui = mk("ScreenGui", {Name = "CelestialFNF", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling})
if not (parentGui and pcall(function() gui.Parent = parentGui end)) then gui.Parent = pg end

-- ============================ ESTADO DEL DETECTOR ============================
local MIN_SZ, MAX_SZ = 24, 260
local cands, frameCand, tracks, rejectUntil = {}, {}, {}, {}
local textCands = {}
local Rows, Field = {}, nil
local Stats = {Pressed = 0, Hits = 0, Misses = 0, Escaped = 0, Retries = 0, Ghost = 0, Moving = 0, Statics = 0, Holds = 0, Bars = 0,
	Chains = 0, BarsSeen = 0, ChainsSeen = 0, ConsumeAvg = nil}
local Perf = {dt = 1 / 60}
local Scroll = {v = nil, off = 0, ini = {}}
local Pend, Hold, Watch = {}, {}, {}
local Auto = {Side = "R", surv = {}, van = {}, lastFlip = 0}
local Game = {Text = "", Misses = nil, Acc = nil}
local lastMovingAt, lastFieldCalc, lastStepAt = 0, 0, 0
local lastLanePress = {0, 0, 0, 0}

-- ============================ RATING + AUTO-AJUSTE ============================
-- El juego muestra un rating por nota (Perfect / Sick / Good / Bad). Se lee y se empareja con la pulsacion que lo causo.
local Rate = {Perfect = 0, Sick = 0, Good = 0, Bad = 0, Total = 0, Unmatched = 0}
local PressLog = {}
local RateSeen, lastTT, newTxtSeen = {}, {}, {}
local newTxtN = 0
local Tune = {phase = "off", list = {}, idx = 1, sum = {}, cnt = {}, results = {}, need = 20, recent = {}, lockedScore = nil, refined = false}

local function ratingOf(s)
	if type(s) ~= "string" or #s == 0 or #s > 30 then return nil end
	local low = s:lower()
	if low:find("perfect", 1, true) or low:find("marvel", 1, true) then return 3, "Perfect" end
	if low:find("sick", 1, true) then return 2, "Sick" end
	if low:find("good", 1, true) then return 1, "Good" end
	if low:find("bad", 1, true) or low:find("shit", 1, true) or low:find("awful", 1, true) then return 0, "Bad" end
	return nil
end

local function setLead(v)
	v = math.clamp(math.floor(v * 2 + 0.5) / 2, 0, 60)
	FNF.LeadMs = v
	if FNF.RefreshLead then FNF.RefreshLead() end
end

local function tuneStart(center)
	local raw = {center, center - 10, center - 20, center - 30, center + 10}
	local list, seen = {}, {}
	for _, x in ipairs(raw) do
		x = math.clamp(math.floor(x * 2 + 0.5) / 2, 0, 60)
		if not seen[x] then
			seen[x] = true
			list[#list + 1] = x
		end
	end
	Tune.phase, Tune.list, Tune.idx, Tune.sum, Tune.cnt, Tune.results, Tune.refined, Tune.recent = "scan", list, 1, {}, {}, {}, false, {}
	setLead(list[1])
	addLog("TUNE", string.format("Auto-ajuste: barrido de adelanto %s ms (%d notas con rating por valor)", table.concat((function()
		local t = {}
		for i, x in ipairs(list) do t[i] = fmtNum(x) end
		return t
	end)(), " / "), Tune.need))
end

local function tuneLock()
	local best, bs
	for l, m in pairs(Tune.results) do
		if not bs or m > bs or (m == bs and l > best) then best, bs = l, m end
	end
	if not best then return end
	setLead(best)
	Tune.phase, Tune.lockedScore, Tune.recent = "locked", bs, {}
	_G.CelestialFNF_Tuned = best
	addLog("TUNE", string.format("FIJADO: adelanto %s ms (rating medio %.2f de 3.00)", fmtNum(best), bs))
end

local function tuneAdvance()
	local lead = Tune.list[Tune.idx]
	local mean = Tune.sum[lead] / Tune.cnt[lead]
	Tune.results[lead] = mean
	addLog("TUNE", string.format("adelanto %s ms -> rating medio %.2f (%d notas)", fmtNum(lead), mean, Tune.cnt[lead]))
	if Tune.idx < #Tune.list then
		Tune.idx += 1
		setLead(Tune.list[Tune.idx])
		return
	end
	if not Tune.refined then
		local best, bs
		for l, m in pairs(Tune.results) do
			if not bs or m > bs then best, bs = l, m end
		end
		local nl = {}
		for _, d in ipairs({-4, 4}) do
			local x = math.clamp(best + d, 0, 60)
			if Tune.results[x] == nil and x ~= best then nl[#nl + 1] = x end
		end
		if #nl > 0 then
			Tune.refined = true
			Tune.phase, Tune.list, Tune.idx, Tune.sum, Tune.cnt = "refine", nl, 1, {}, {}
			setLead(nl[1])
			addLog("TUNE", string.format("Refinando alrededor de %s ms", fmtNum(best)))
			return
		end
	end
	tuneLock()
end

local function tuneFeed(lead, r)
	if not (FNF.AutoTune and FNF.Enabled) then return end
	if Tune.phase == "scan" or Tune.phase == "refine" then
		local cur = Tune.list[Tune.idx]
		if cur and math.abs(lead - cur) < 0.01 then
			Tune.sum[cur] = (Tune.sum[cur] or 0) + r
			Tune.cnt[cur] = (Tune.cnt[cur] or 0) + 1
			if Tune.cnt[cur] >= Tune.need then tuneAdvance() end
		end
	elseif Tune.phase == "locked" then
		local rc = Tune.recent
		rc[#rc + 1] = r
		if #rc > 40 then table.remove(rc, 1) end
		if #rc >= 40 and Tune.lockedScore then
			local s = 0
			for _, x in ipairs(rc) do s += x end
			if s / #rc < Tune.lockedScore - 0.7 then
				addLog("TUNE", "El rating bajo mucho respecto al ajuste fijado: se vuelve a ajustar")
				tuneStart(FNF.LeadMs)
			end
		end
	end
end

local function handleRating(r, name, src)
	Rate[name] += 1
	Rate.Total += 1
	local now = os.clock()
	local match
	for i = 1, #PressLog do
		local p = PressLog[i]
		if not p.r and now - p.at <= 0.5 and now >= p.at - 0.005 then
			match = p
			break
		end
	end
	if match then
		match.r = r
		tuneFeed(match.lead, r)
		if Rate.Total <= 40 then
			addLog("RATE", string.format("%s | adelanto=%s ms | llego %+d ms respecto a la nota (%s)", name, fmtNum(match.lead), math.floor(match.e), tostring(src)))
		end
	else
		Rate.Unmatched += 1
	end
end

local function onTextEvent(o)
	if not (FNF.Running and FNF.Enabled) then return end
	local ok, s = pcall(function() return o.Text end)
	if not ok then return end
	local r, nm = ratingOf(s)
	if not r then return end
	local now = os.clock()
	if RateSeen[o] and now - RateSeen[o] < 0.08 then return end
	RateSeen[o] = now
	handleRating(r, nm, o.Name)
end

local function watchText(o)
	pcall(function()
		o:GetPropertyChangedSignal("Text"):Connect(function() onTextEvent(o) end)
		o:GetPropertyChangedSignal("TextTransparency"):Connect(function()
			local tt = o.TextTransparency
			local prev = lastTT[o] or 1
			lastTT[o] = tt
			if tt <= 0.5 and prev > 0.5 then onTextEvent(o) end
		end)
		o:GetPropertyChangedSignal("Visible"):Connect(function() if o.Visible then onTextEvent(o) end end)
	end)
end

-- ============================ CANDIDATOS ============================
local function addCand(o)
	if o:IsA("ImageLabel") or o:IsA("ImageButton") then
		if not o:IsDescendantOf(gui) then
			cands[o] = o:FindFirstAncestorWhichIsA("ScreenGui") or false
			if FNF.Enabled then
				local r, nm = ratingOf(o.Name)
				if r then handleRating(r, nm, "imagen " .. o.Name) end
			end
		end
	elseif o:IsA("Frame") then
		-- Los Frame solo cuentan como posibles barras de notas largas (nunca como notas/receptores).
		if not o:IsDescendantOf(gui) then
			cands[o] = o:FindFirstAncestorWhichIsA("ScreenGui") or false
			frameCand[o] = true
		end
	elseif o:IsA("TextLabel") then
		if not o:IsDescendantOf(gui) then
			textCands[o] = true
			watchText(o)
			if FNF.Enabled then
				onTextEvent(o)
				local ok, s = pcall(function() return o.Text end)
				if ok and type(s) == "string" and #s > 0 and #s <= 24 and not newTxtSeen[s] and newTxtN < 25 then
					newTxtSeen[s] = true
					newTxtN += 1
					addLog("NEWTXT", string.format("texto nuevo en pantalla: '%s' (%s)", s, o.Name))
				end
			end
		end
	end
end
pcall(function() for _, d in ipairs(pg:GetDescendants()) do addCand(d) end end)
track(pg.DescendantAdded:Connect(addCand))
track(pg.DescendantRemoving:Connect(function(o) cands[o] = nil frameCand[o] = nil tracks[o] = nil rejectUntil[o] = nil textCands[o] = nil RateSeen[o] = nil lastTT[o] = nil end))

local function resetTrack(t, cx, cy, now, top, bot)
	t.prevY = t.y
	t.n, t.vx, t.vy = 1, 0, 0
	t.hist = {{now, cx, cy, top, bot}}
	t.pressed, t.scored, t.static = false, false, false
	t.sent, t.legit, t.escaped, t.watched, t.seenDn = false, false, false, false, nil
	t.lf, t.rl, t.lastTp = 0, 0, nil
	t.wasBar = false
	t.x0, t.y0 = cx, cy
	t.x, t.y, t.t = cx, cy, now
	t.resets += 1
end

local function rejectFor(o, now)
	rejectUntil[o] = now + 0.4 + math.random() * 0.3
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
	-- Una barra ya conocida sigue siendo barra aunque se achique al ser golpeada.
	local known = t ~= nil and t.wasBar and sy <= (t.hMax or sy) * 1.05 + 2
	local isSquare = (not frameCand[o]) and (not known) and sx >= MIN_SZ and sx <= MAX_SZ and sy >= MIN_SZ and sy <= MAX_SZ and sx / sy > 0.6 and sx / sy < 1.6
	local isBar = (not isSquare) and sx >= 8 and sx <= 220 and ((known and sy >= 2) or (sy >= sx * 1.8 and sy <= 30000))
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
			top = top, bot = bot, w = sx, h = sy, hMax = sy, bar = isBar, wasBar = isBar and sy >= sx * 1.8,
			sent = false, legit = false, escaped = false, watched = false, lf = 0, rl = 0}
		return
	end
	t.size, t.top, t.bot, t.w, t.h, t.bar = sx, top, bot, sx, sy, isBar
	if isBar and sy >= sx * 1.8 then t.wasBar = true end
	if sy > (t.hMax or 0) then t.hMax = sy end
	if t.static then
		if math.abs(cy - t.y) + math.abs(cx - t.x) > 1.5 then
			resetTrack(t, cx, cy, now, top, bot)
		else
			t.x, t.y, t.t = cx, cy, now
		end
		return
	end
	if now - t.t > 0.25 or math.abs(cy - t.y) > math.max(sy, 8) * 3 or math.abs(cx - t.x) > sx * 3 then
		resetTrack(t, cx, cy, now, top, bot)
		return
	end
	local h = t.hist
	h[#h + 1] = {now, cx, cy, top, bot}
	-- Historial por TIEMPO (0.12 s), asi funciona igual a 30, 60 o 240 fps.
	while #h > 2 and now - h[1][1] > 0.12 do table.remove(h, 1) end
	if #h > 40 then table.remove(h, 1) end
	t.x, t.y, t.t = cx, cy, now
	t.n += 1
	if #h >= 3 then
		local a, b = h[1], h[#h]
		local span = b[1] - a[1]
		if span >= 0.03 then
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
	if #h >= 3 and avy >= 150 and avy <= 8000 and avx <= avy * 0.3 then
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

-- Agrupa receptores estaticos en filas. Los receptores de las dos mitades (aunque tengan distinto tamano)
-- se unen en un solo campo con todas sus columnas.
local function rebuildRows(now)
	local statics = {}
	for _, t in pairs(tracks) do
		if t.static and not t.bar then statics[#statics + 1] = t end
	end
	Stats.Statics = #statics
	table.sort(statics, function(a, b) return a.y < b.y end)
	local groups, cur = {}, nil
	for _, s in ipairs(statics) do
		if cur and math.abs(s.y - cur.y) <= math.max(cur.size, s.size) * 0.4 then
			cur.items[#cur.items + 1] = s
		else
			cur = {y = s.y, size = s.size, items = {s}}
			groups[#groups + 1] = cur
		end
	end
	for _, grp in ipairs(groups) do
		if #grp.items >= 4 then
			-- Agrupar por tamano parecido (los dos lados pueden tener distinta escala).
			table.sort(grp.items, function(a, b) return a.size < b.size end)
			local clusters, cl = {}, nil
			for _, it in ipairs(grp.items) do
				if cl and it.size <= cl.maxs * 1.2 then
					cl.items[#cl.items + 1] = it
					cl.maxs = it.size
				else
					cl = {maxs = it.size, items = {it}}
					clusters[#clusters + 1] = cl
				end
			end
			local use = {}
			for _, c in ipairs(clusters) do
				if #c.items >= 4 then use[#use + 1] = c end
			end
			if #use > 2 then
				table.sort(use, function(a, b) return #a.items > #b.items end)
				use = {use[1], use[2]}
			end
			if #use >= 1 then
				local all, sz = {}, 0
				for _, c in ipairs(use) do
					for _, it in ipairs(c.items) do all[#all + 1] = it end
					sz = math.max(sz, c.maxs)
				end
				table.sort(all, function(a, b) return a.x < b.x end)
				local cols = {}
				for _, it in ipairs(all) do
					local last = cols[#cols]
					if not last or it.x - last.x > math.min(last.size, it.size) * 0.3 then cols[#cols + 1] = it end
				end
				if #cols >= 4 then
					local entry
					for _, e in ipairs(Rows) do
						if math.abs(e.y - grp.y) <= sz * 0.4 and math.abs(e.size - sz) <= sz * 0.35 then
							entry = e
							break
						end
					end
					if not entry then
						entry = {y = grp.y, size = sz, score = 0}
						Rows[#Rows + 1] = entry
					end
					entry.y, entry.size, entry.seen, entry.cols = grp.y, sz, now, cols
				end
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
	end
	local best
	local minScore = Field and 1 or 3
	for _, e in ipairs(Rows) do
		if e.score >= minScore and now - e.seen <= 3 and (not best or e.score > best.score) then best = e end
	end
	if best and best ~= Field and (not Field or best.score >= Field.score + 3) then
		Field = best
		local nc = #best.cols
		local xs = {}
		for i, c in ipairs(best.cols) do xs[i] = math.floor(c.x) end
		addLog("FIELD", string.format("Campo: y=%d tamano=%d columnas=%d llegadas=%d x=[%s]%s", math.floor(best.y), math.floor(best.size), nc,
			best.score, table.concat(xs, ","), nc >= 8 and " (el lado se decide en 'Lado')" or ""))
	end
end

-- Columna (indice en cols) mas cercana a una x, o nil si no esta alineada con ninguna.
local function locate(cols, nc, x, tol)
	local bi, bd
	for i = 1, nc do
		local d = math.abs(x - cols[i].x)
		if not bd or d < bd then bi, bd = i, d end
	end
	if bi and bd <= cols[bi].size * tol then return bi end
	return nil
end

-- Indice de la primera de las 4 columnas del jugador.
local function playerStart(nc)
	if nc < 8 then return nc - 3 end
	local side = FNF.Side
	if side == "Auto" then side = Auto.Side end
	return side == "L" and 1 or (nc - 3)
end

local function sideLabel()
	if FNF.Side == "Auto" then return "Auto-" .. Auto.Side end
	return FNF.Side
end

local function byDn(a, b) return a.dn < b.dn end

-- Velocidad estable de una nota: mezcla su velocidad con la velocidad global del scroll.
local function noteSpeed(t)
	local v = math.abs(t.vy)
	local sv = Scroll.v
	if sv and math.abs(v - sv) <= sv * 0.2 then return sv * 0.6 + v * 0.4 end
	return v
end

-- Instante (os.clock) en que la nota llega al receptor: promedio de las estimaciones de cada muestreo reciente.
local function arrivalTime(n)
	local h = n.hist
	local v = math.max(n.v, 1)
	local k = #h
	if k < 2 then return os.clock() + n.dn / v end
	local sum = 0
	for i = 1, k do
		local e = h[i]
		sum += e[1] + ((n.ry - e[3]) * n.dirv) / v
	end
	return sum / k
end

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

local function startHold(bi, o, now, delay)
	local lane = LANES[bi]
	local est = math.clamp(math.max(o.dTail, 0) / math.max(o.v, 1), 0.05, 60)
	if Keys.Hold(lane, est + 3, delay) then
		Stats.Holds += 1
		Hold[bi] = {since = now, est = est, tailT = now + est, idx = Stats.Holds, ref = o.ref, kind = o.kind}
		addLog("HOLD", string.format("#%d %s inicio (%s) largo=%dpx est=%.2fs", Stats.Holds, lane.Name, o.kind, math.floor(o.dTail - o.dLead), est))
		return true
	end
	return false
end

local function markEscape(n, reason)
	if n.escaped then return end
	n.escaped = true
	n.pressed = true
	Stats.Escaped += 1
	if Stats.Escaped <= 80 or Stats.Escaped % 5 == 0 then
		addLog("ESC", string.format("#%d %s no se pulso (%s) | visto a %d px | v=%d | frames con carril=%d limitador=%d | ult. margen=%s ms",
			Stats.Escaped, LANES[n.lane].Name, reason, math.floor(n.seenDn or 0), math.floor(n.v or 0), n.lf or 0, n.rl or 0,
			n.lastTp and tostring(math.floor(n.lastTp * 1000)) or "-"))
	end
end

-- Lee textos del juego (Misses / Accuracy / Sick...) para compararlos con lo que estima el bot.
local function gameInfo()
	local parts, seen = {}, {}
	local misses, acc
	for o in pairs(textCands) do
		if o.Parent == nil then
			textCands[o] = nil
		elseif o.Visible then
			local ok, s = pcall(function() return o.Text end)
			if ok and type(s) == "string" and #s > 0 and #s <= 90 and s:find("%d") then
				local low = s:lower()
				if low:find("miss") or low:find("fall") or low:find("accur") or low:find("precis") or low:find("sick")
					or low:find("perfect") or low:find("good") or low:find("bad") then
					local clean = s:gsub("[\r\n]+", " / ")
					if not seen[clean] and #parts < 8 then
						seen[clean] = true
						parts[#parts + 1] = clean
					end
					if low:find("miss") or low:find("fall") then
						local n = tonumber(s:match("(%d+)"))
						if n and (not misses or n > misses) then misses = n end
					elseif low:find("accur") or low:find("precis") then
						local a = tonumber(s:match("([%d%.]+)%s*%%"))
						if a and (not acc or a < acc) then acc = a end
					end
				end
			end
		end
	end
	Game.Misses, Game.Acc = misses, acc
	Game.Text = table.concat(parts, " | ")
	return Game.Text
end

local function precisionText()
	if Game.Acc then return string.format("%.1f%% (juego)", Game.Acc) end
	local tot = Stats.Hits + Stats.Misses + Stats.Escaped
	if tot <= 0 then return "100%" end
	return string.format("%d%% (est.)", math.floor(Stats.Hits / tot * 100))
end

local function rateText()
	return string.format("Perfect %d | Sick %d | Good %d | Bad %d", Rate.Perfect, Rate.Sick, Rate.Good, Rate.Bad)
end

-- ============================ PASO PRINCIPAL ============================
local function step()
	local now = os.clock()
	local dtf = math.min(now - lastStepAt, 0.2)
	lastStepAt = now
	if dtf > 0 then Perf.dt = Perf.dt * 0.9 + dtf * 0.1 end

	pumpKeys(now)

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
			if not (t and t.static and now - t.t < 0.2) then
				if o.Parent == nil then
					cands[o], frameCand[o], tracks[o], rejectUntil[o] = nil, nil, nil, nil
				else
					process(o, g, t, now, moving, bars)
				end
			end
		end
	end

	-- Velocidad global del scroll (todas las notas suben/bajan igual de rapido). Mediana para no fiarse de un objeto raro.
	local inl, outs = 0, {}
	for _, t in ipairs(moving) do
		if t.n >= 6 then
			local av = math.abs(t.vy)
			if Scroll.v then
				if math.abs(av - Scroll.v) <= Scroll.v * 0.25 then
					Scroll.v = Scroll.v * 0.99 + av * 0.01
					inl += 1
				else
					outs[#outs + 1] = av
				end
			else
				Scroll.ini[#Scroll.ini + 1] = av
			end
		end
	end
	if not Scroll.v then
		if #Scroll.ini >= 12 then
			table.sort(Scroll.ini)
			Scroll.v = Scroll.ini[math.floor(#Scroll.ini / 2) + 1]
			Scroll.ini = {}
			addLog("SCROLL", string.format("Velocidad de las notas: %d px/s (los objetos que se mueven distinto se ignoran)", math.floor(Scroll.v)))
		end
	elseif inl == 0 and #outs > 0 then
		Scroll.off += 1
		if Scroll.off >= 15 then
			table.sort(outs)
			Scroll.v, Scroll.off = outs[math.floor(#outs / 2) + 1], 0
			addLog("SCROLL", string.format("Cambio de velocidad de las notas: %d px/s", math.floor(Scroll.v)))
		end
	else
		Scroll.off = 0
	end
	-- Filtro: solo cuentan los objetos que van a la velocidad de las notas (fuera efectos, splash, iconos...).
	if Scroll.v then
		local f = {}
		for _, t in ipairs(moving) do
			local av = math.abs(t.vy)
			if av >= Scroll.v * 0.6 and av <= Scroll.v * 1.6 then f[#f + 1] = t end
		end
		moving = f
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
				if e.cols then
					for _, c in ipairs(e.cols) do
						if math.abs(n.x - c.x) <= c.size * 0.45 then
							local dist = (c.y - n.y) * dirv
							if dist >= 0 and dist < n.size * 0.9 then
								e.score += 1
								n.scored = true
							end
							break
						end
					end
				end
				if n.scored then break end
			end
		end
	end

	-- Resultado de cada pulsacion (inferido: la nota desaparece cerca del receptor = acierto) + reintentos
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
				if elapsed <= 0.3 then Stats.ConsumeAvg = Stats.ConsumeAvg and (Stats.ConsumeAvg * 0.9 + elapsed * 0.1) or elapsed end
				if Stats.Hits <= 10 or Stats.Hits % 20 == 0 then
					addLog("HIT", string.format("%s llego %+d ms respecto a la nota | dist al pulsar=%d px", LANES[p.lane].Name, math.floor(p.e), math.floor(p.dist)))
				end
			else
				-- Desaparecio lejos del receptor: era un objeto reciclado o un efecto, no una nota fallada.
				Stats.Ghost += 1
				if Stats.Ghost <= 20 then
					addLog("GHOST", string.format("%s: objeto desaparecido lejos del receptor (dist al pulsar=%d); no se cuenta como fallo", LANES[p.lane].Name, math.floor(p.dist)))
				end
			end
		else
			local dnow = (p.ry - t.y) * p.dirv
			if FNF.Retry and not p.hold and p.retries < 2 and elapsed >= p.nextRetry and Hold[p.lane] == nil
				and dnow >= -p.v * 0.11 and dnow <= p.v * 0.06 then
				local lane = LANES[p.lane]
				if not lane.pressAt then
					p.retries += 1
					p.nextRetry = elapsed + 0.075
					Stats.Retries += 1
					Keys.Tap(lane, 0.04)
					if Stats.Retries <= 30 or Stats.Retries % 10 == 0 then
						addLog("RETRY", string.format("#%d %s la nota seguia visible a %d px (intento %d)", Stats.Retries, lane.Name, math.floor(dnow), p.retries))
					end
				end
			end
			if elapsed > 0.35 then
				table.remove(Pend, i)
				if dnow < -p.size * 0.9 then
					Stats.Misses += 1
					addLog("MISS", string.format("%s la nota sigue visible y ya paso el receptor | llego %+d ms | ahora=%d px | reintentos=%d",
						LANES[p.lane].Name, math.floor(p.e), math.floor(dnow), p.retries))
				end
			end
		end
	end

	if not Field or not Field.cols then return end
	local cols, nc = Field.cols, #Field.cols
	if nc < 4 then return end
	local s0 = playerStart(nc)
	local refSize = cols[s0 + 3].size
	local leadTotal = FNF.LeadMs / 1000 + Keys.Latency + Perf.dt * 0.5
	local relDelay = math.max(FNF.ReleaseMs / 1000 - Keys.Latency, -0.01)

	-- Objetos "largos" de este frame: barras alargadas y cadenas de segmentos pegados.
	local hb = {}
	for _, b in ipairs(bars) do
		local ci = locate(cols, nc, b.x, 0.7)
		local bi = ci and (ci - s0 + 1)
		if bi and bi >= 1 and bi <= 4 then
			local dirv = b.vy > 0 and 1 or -1
			local lead = dirv > 0 and b.bot or b.top
			local trail = dirv > 0 and b.top or b.bot
			local ry = cols[ci].y
			hb[#hb + 1] = {kind = "bar", lane = bi, v = noteSpeed(b), dirv = dirv, dLead = (ry - lead) * dirv, dTail = (ry - trail) * dirv, ref = b}
		end
	end

	local byLane = {{}, {}, {}, {}}
	local others = {}
	local otherLo = (s0 == 1) and (nc - 3) or 1
	for _, n in ipairs(moving) do
		n.lane = nil
		local ci = locate(cols, nc, n.x, 0.6)
		if ci then
			n.dirv = n.vy > 0 and 1 or -1
			n.ry = cols[ci].y
			n.dn = (n.ry - n.y) * n.dirv
			n.v = noteSpeed(n)
			n.dup, n.inChain, n.chainObj = false, false, nil
			local bi = ci - s0 + 1
			if bi >= 1 and bi <= 4 then
				n.lane = bi
				n.lf = (n.lf or 0) + 1
				local L = byLane[bi]
				L[#L + 1] = n
			elseif nc >= 8 and ci >= otherLo and ci <= otherLo + 3 then
				others[#others + 1] = n
			end
		end
	end

	-- Aprendizaje del lado: las notas del lado del jugador se quedan sin consumir si no se pulsan,
	-- las del enemigo las consume el juego al llegar al receptor.
	if nc >= 8 then
		for _, n in ipairs(others) do
			n.wdn = n.dn
			if not n.watched and #Watch < 80 then
				n.watched = true
				Watch[#Watch + 1] = {t = n, resets = n.resets, lastDn = n.dn, size = n.size}
			end
		end
		for i = #Watch, 1, -1 do
			local w = Watch[i]
			local t = w.t
			local o = t.o
			local gone = o.Parent == nil or not o.Visible or tracks[o] ~= t or t.resets ~= w.resets
			if not gone and t.wdn then w.lastDn = t.wdn end
			if gone then
				table.remove(Watch, i)
				if w.lastDn > -w.size * 1.3 and w.lastDn < w.size * 1.6 then Auto.van[#Auto.van + 1] = now end
			elseif w.lastDn < -w.size * 1.8 then
				table.remove(Watch, i)
				Auto.surv[#Auto.surv + 1] = now
			end
		end
		if FNF.Side == "Auto" and now - Auto.lastFlip > 4 then
			while #Auto.surv > 0 and now - Auto.surv[1] > 12 do table.remove(Auto.surv, 1) end
			while #Auto.van > 0 and now - Auto.van[1] > 12 do table.remove(Auto.van, 1) end
			local sv, vn = #Auto.surv, #Auto.van
			if sv >= 6 and sv > vn * 2 then
				Auto.Side = Auto.Side == "R" and "L" or "R"
				Auto.surv, Auto.van = {}, {}
				Auto.lastFlip = now
				releaseAll()
				Hold, Pend, Watch = {}, {}, {}
				addLog("SIDE", string.format("Lado cambiado a %s: las notas del otro lado pasaban sin ser consumidas (sin consumir=%d, consumidas=%d)",
					Auto.Side == "R" and "DERECHA" or "IZQUIERDA", sv, vn))
				return
			end
		end
	end

	-- Duplicados, separacion entre notas del mismo carril y cadenas de notas largas.
	local chains = 0
	for bi = 1, 4 do
		local L = byLane[bi]
		if #L >= 2 then
			table.sort(L, byDn)
			local live, prev = {}, nil
			for _, n in ipairs(L) do
				if prev and (n.dn - prev.dn) < n.size * 0.22 then
					n.dup = true
					n.legit = true
				else
					live[#live + 1] = n
					prev = n
				end
			end
			for k = 1, #live - 1 do
				live[k].nextGap = (live[k + 1].dn - live[k].dn) / math.max(live[k].v, 1)
			end
			if #live >= 4 then
				local i = 1
				while i <= #live do
					local j = i
					local gmin, gmax = 1e9, 0
					while j < #live do
						local g = live[j + 1].dn - live[j].dn
						local hh = live[j].h
						if g >= hh * 0.85 and g <= hh * 1.1 then
							gmin, gmax = math.min(gmin, g), math.max(gmax, g)
							j += 1
						else
							break
						end
					end
					if j - i >= 3 and (gmax - gmin) <= live[i].h * 0.08 then
						local first, last = live[i], live[j]
						local o = {kind = "chain", lane = bi, first = first, v = first.v, dirv = first.dirv,
							dLead = first.dn - first.size * 0.5, dTail = last.dn + last.size * 0.5}
						hb[#hb + 1] = o
						chains += 1
						for k = i, j do live[k].inChain, live[k].chainObj = true, o end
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
	end
	Stats.Chains = chains

	-- 1) Mantener o soltar las notas largas en curso
	for bi = 1, 4 do
		local h = Hold[bi]
		if h then
			local lane = LANES[bi]
			if not lane.Held and not lane.pressAt then
				Hold[bi] = nil
			else
				-- Corrige el instante en que la cola llega al receptor mientras la barra/cadena activa sea visible.
				for _, o in ipairs(hb) do
					if o.lane == bi and o.dLead <= o.v * leadTotal + refSize * 0.8 and o.dLead >= -refSize * 3 and o.dTail > -refSize * 0.5 then
						local newT = now + math.max(o.dTail, 0) / math.max(o.v, 1)
						local grow = o.kind == "chain" or (o.ref ~= nil and o.ref == h.ref)
						if math.abs(newT - h.tailT) <= 0.2 then
							h.tailT = h.tailT * 0.5 + newT * 0.5
						elseif grow and newT > h.tailT then
							h.tailT = newT
						end
						break
					end
				end
				if now >= h.tailT + relDelay then
					Keys.Release(lane)
					Hold[bi] = nil
					addLog("HOLD", string.format("#%d %s fin tras %.2fs (est inicial %.2fs, cola real %+dms)", h.idx, lane.Name, now - h.since, h.est,
						math.floor((now - h.tailT) * 1000)))
				else
					lane.holdUntil = h.tailT + 2.5
				end
			end
		end
	end

	-- 2) Notas largas sin cabeza separada: la propia barra dispara el inicio
	for _, o in ipairs(hb) do
		if o.kind == "bar" and not Hold[o.lane] and o.dLead <= o.v * leadTotal and o.dLead >= -refSize * 0.9 and o.dTail > o.v * 0.03 then
			if not headNear(o, moving) then startHold(o.lane, o, now) end
		end
	end

	-- 3) Notas normales y cabezas de notas largas: se decide aqui y se pulsa en el instante exacto.
	local sendAhead = FNF.LeadMs / 1000 + Keys.Latency   -- la tecla se envia asi de antes de que la nota llegue al receptor
	local horizon = FNF.Spin and Perf.dt * 1.05 or Perf.dt * 0.5
	local actions = {}
	for _, n in ipairs(moving) do
		local bi = n.lane
		if bi and not n.pressed then
			if n.seenDn == nil then n.seenDn = n.dn end
			if not n.sent and not n.legit and not n.escaped and n.dn < -n.size * 1.3 then
				markEscape(n, "paso el receptor sin pulsar")
			elseif not n.dup then
				n.tArr = arrivalTime(n)
				local tPress = n.tArr - sendAhead
				n.lastTp = tPress - now
				if tPress <= now + horizon then
					local h = Hold[bi]
					local skip, ho, delay = false, nil, nil
					if h then
						if n.inChain or n.tArr <= h.tailT + 0.09 then
							-- parte de la nota larga activa (segmento o tapa de la cola)
							n.legit, n.pressed, skip = true, true, true
						else
							-- nota posterior: se corta la larga y se pulsa la nota
							Keys.Release(LANES[bi])
							Hold[bi] = nil
							delay = 0.012
							addLog("HOLD", string.format("#%d %s cortada por la nota siguiente (cola real %+dms)", h.idx, LANES[bi].Name,
								math.floor((now - h.tailT) * 1000)))
						end
					end
					if not skip then
						ho = holdForHead(n, hb)
						if not ho and isEndCap(n, hb) then
							n.legit, n.pressed, skip = true, true, true
						end
					end
					if not skip then
						if n.dn < -n.size * 0.9 then
							markEscape(n, string.format("detectada tarde, a %d px", math.floor(n.seenDn or 0)))
						else
							actions[#actions + 1] = {n = n, ho = ho, delay = delay, tp = tPress}
						end
					end
				end
			end
		end
	end

	table.sort(actions, function(a, b) return a.tp < b.tp end)
	for _, a in ipairs(actions) do
		local n = a.n
		local bi = n.lane
		if os.clock() - lastLanePress[bi] >= 0.015 then
			if FNF.Spin then
				-- Espera activa hasta el instante exacto (maximo 30 ms).
				local tp = math.min(a.tp, now + 0.03)
				while os.clock() < tp do end
			end
			local t = os.clock()
			lastLanePress[bi] = t
			n.pressed = true
			local ok
			if a.ho then
				ok = startHold(bi, a.ho, now, a.delay)
			else
				local holdT = n.nextGap and math.clamp(n.nextGap * 0.5, 0.02, 0.05) or 0.05
				ok = Keys.Tap(LANES[bi], holdT, a.delay)
			end
			if ok then
				n.sent = true
				Stats.Pressed += 1
				local e = (n.tArr - (t + Keys.Latency)) * 1000   -- ms de adelanto con que el juego recibe la tecla
				PressLog[#PressLog + 1] = {at = t, lead = FNF.LeadMs, e = e, lane = bi}
				while #PressLog > 0 and t - PressLog[1].at > 1 do table.remove(PressLog, 1) end
				if #Pend < 60 then
					Pend[#Pend + 1] = {t = n, lane = bi, at = t, dist = n.dn, v = n.v, dirv = n.dirv, ry = n.ry, size = n.size,
						resets = n.resets, hold = a.ho ~= nil, retries = 0, e = e,
						nextRetry = math.clamp((Stats.ConsumeAvg or 0.04) * 1.8 + 0.02, 0.07, 0.13)}
				end
				if Stats.Pressed <= 15 or Stats.Pressed % 25 == 0 then
					addLog("NOTE", string.format("#%d %s (%s)%s vel=%d llego %+d ms | adelanto=%s ms", Stats.Pressed, LANES[bi].Name, LANES[bi].Label,
						a.ho and " LARGA" or "", math.floor(n.v), math.floor(e), fmtNum(FNF.LeadMs)))
				end
			end
		else
			-- carril ocupado: se reintenta el siguiente frame
			n.rl = (n.rl or 0) + 1
		end
	end
end
track(RunService.RenderStepped:Connect(function()
	local ok, err = pcall(step)
	if not ok then logEvery("steperr", 2, "ERROR", tostring(err)) end
end))

function FNF.SetEnabled(v)
	FNF.Enabled = v
	if v then
		FNF.EnabledAt = os.clock()
		if FNF.AutoTune and Tune.phase == "off" then
			if type(_G.CelestialFNF_Tuned) == "number" then
				Tune.phase = "locked"
				addLog("TUNE", string.format("Se usa el adelanto ya ajustado: %s ms (apaga y enciende 'Auto-ajuste' para repetirlo)", fmtNum(FNF.LeadMs)))
			else
				tuneStart(FNF.LeadMs)
			end
		end
		addLog("BOT", string.format("Bot ACTIVADO (adelanto %s ms, soltar +%s ms, lado %s, reintento %s, exacta %s)", fmtNum(FNF.LeadMs), fmtNum(FNF.ReleaseMs),
			sideLabel(), tostring(FNF.Retry), tostring(FNF.Spin)))
	else
		releaseAll()
		Pend, Hold, Watch = {}, {}, {}
		addLog("BOT", "Bot desactivado")
		gameInfo()
		addLog("RESUMEN", string.format("FINAL pulsadas=%d hit~=%d miss~=%d escapadas=%d reint=%d | %s | fallas juego=%s | prec=%s | juego: %s",
			Stats.Pressed, Stats.Hits, Stats.Misses, Stats.Escaped, Stats.Retries, rateText(), Game.Misses and tostring(Game.Misses) or "?",
			precisionText(), Game.Text ~= "" and Game.Text or "-"))
		saveLogFile()
	end
end

-- Hilo lento: textos del juego, resumen cada 20 s y guardado automatico del log cada 60 s.
task.spawn(function()
	local lastSummary, lastSave, lastPressed = os.clock(), os.clock(), 0
	local warnedRate = false
	while FNF.Running do
		task.wait(1)
		pcall(gameInfo)
		local now = os.clock()
		if FNF.Enabled and not warnedRate and Stats.Pressed >= 40 and Rate.Total == 0 then
			warnedRate = true
			addLog("WARN", "No se detecta el rating del juego como texto (Perfect/Sick/Good): el auto-ajuste no puede trabajar. Revisa las lineas NEWTXT y ajusta el adelanto a mano.")
		end
		if FNF.Enabled and now - lastSummary >= 20 then
			local dtS = now - lastSummary
			lastSummary = now
			local rate = (Stats.Pressed - lastPressed) / dtS
			lastPressed = Stats.Pressed
			addLog("RESUMEN", string.format("pulsadas=%d hit~=%d miss~=%d escapadas=%d reint=%d | %s | fallas juego=%s | prec=%s | adelanto=%s ms | lado=%s | %.1f notas/s | fps=%d | juego: %s",
				Stats.Pressed, Stats.Hits, Stats.Misses, Stats.Escaped, Stats.Retries, rateText(), Game.Misses and tostring(Game.Misses) or "?",
				precisionText(), fmtNum(FNF.LeadMs), sideLabel(), rate, math.floor(1 / math.max(Perf.dt, 0.001)), Game.Text ~= "" and Game.Text or "-"))
		end
		if FNF.Enabled and now - lastSave >= 60 then
			lastSave = now
			saveLogFile()
		end
	end
end)

-- ============================ UI ============================
local win = mk("Frame", {Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(300, 330), BackgroundColor3 = C.Dark, Visible = false}, gui)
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
local menuPage, logPage = page(), page()
local botPage = mk("ScrollingFrame", {BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, BorderSizePixel = 0,
	ScrollBarThickness = 3, CanvasSize = UDim2.fromOffset(0, 480)}, content)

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

-- Fila numerica: [etiqueta] ... [-] [caja editable] [+]. Acepta cualquier decimal (46.5, 47.25, ...).
-- Devuelve una funcion que refresca la caja (para cuando el auto-ajuste cambia el valor).
local function numberRow(parent, y, label, getv, setv, minv, maxv, step)
	local row = mk("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 0, 30)}, parent)
	local lbl = text(row, label, 13, C.White)
	lbl.Size = UDim2.new(0, 104, 1, 0)
	local box = mk("TextBox", {AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -36, 0, 1), Size = UDim2.fromOffset(62, 28),
		BackgroundColor3 = C.Button, TextColor3 = C.MoonBlue, Font = Enum.Font.GothamBold, TextSize = 14, ClearTextOnFocus = false,
		Text = "", PlaceholderText = "ms", TextXAlignment = Enum.TextXAlignment.Center}, row)
	corner(box, 8)
	stroke(box, C.Lilac, 1, 0.5)
	local function apply(v)
		v = math.clamp(math.floor(v * 100 + 0.5) / 100, minv, maxv)
		setv(v)
		box.Text = fmtNum(v)
	end
	button(row, "-", UDim2.fromOffset(32, 28), UDim2.new(1, -136, 0, 1), function() apply(getv() - step) end, 18)
	button(row, "+", UDim2.fromOffset(32, 28), UDim2.new(1, -32, 0, 1), function() apply(getv() + step) end, 18)
	box.FocusLost:Connect(function()
		local n = tonumber((box.Text:gsub(",", ".")))
		if n then apply(n) else box.Text = fmtNum(getv()) end
	end)
	apply(getv())
	return function() box.Text = fmtNum(getv()) end
end

-- Pagina Bot
toggle(botPage, 10, "FNF Bot", false, function(v) FNF.SetEnabled(v) end)
toggle(botPage, 44, "Modo PC (avanzado)", false, function(v)
	if v and not installPCSpoof() then FNF.SpoofPC = false return end
	FNF.SpoofPC = v
	addLog("PC", v and "Modo PC ACTIVADO" or "Modo PC desactivado")
end)
toggle(botPage, 78, "Reintentar fallos", true, function(v)
	FNF.Retry = v
	addLog("BOT", v and "Reintento de notas ACTIVADO" or "Reintento de notas desactivado")
end)
toggle(botPage, 112, "Pulsacion exacta", true, function(v)
	FNF.Spin = v
	addLog("BOT", v and "Pulsacion exacta ACTIVADA" or "Pulsacion exacta desactivada")
end)
toggle(botPage, 146, "Auto-ajuste (Perfect)", true, function(v)
	FNF.AutoTune = v
	if v then
		_G.CelestialFNF_Tuned = nil
		tuneStart(FNF.LeadMs)
	else
		Tune.phase = "off"
		addLog("TUNE", "Auto-ajuste desactivado")
	end
end)

-- Lado: Auto -> Derecha -> Izquierda
do
	local SIDE_NEXT = {Auto = "R", R = "L", L = "Auto"}
	local SIDE_TXT = {Auto = "Auto", R = "Derecha", L = "Izquierda"}
	local row = mk("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 180), Size = UDim2.new(1, -24, 0, 30)}, botPage)
	local sl = text(row, "Lado (tu BF)", 14, C.White)
	sl.Size = UDim2.new(1, -120, 1, 0)
	local sideBtn
	sideBtn = button(row, SIDE_TXT[FNF.Side], UDim2.fromOffset(110, 28), UDim2.new(1, -110, 0, 1), function()
		FNF.Side = SIDE_NEXT[FNF.Side]
		sideBtn.Text = SIDE_TXT[FNF.Side]
		releaseAll()
		Hold, Pend, Watch = {}, {}, {}
		Auto.surv, Auto.van = {}, {}
		addLog("SIDE", "Lado: " .. SIDE_TXT[FNF.Side] .. (FNF.Side == "Auto" and (" (actual " .. Auto.Side .. ")") or ""))
	end, 13)
end

FNF.RefreshLead = numberRow(botPage, 216, "Adelanto (ms)", function() return FNF.LeadMs end, function(v) FNF.LeadMs = v end, 0, 60, 0.5)
numberRow(botPage, 250, "Soltar + (ms)", function() return FNF.ReleaseMs end, function(v) FNF.ReleaseMs = v end, 0, 150, 5)

local statsLabel = text(botPage, "", 12, C.Silver, Enum.Font.Code)
statsLabel.Position, statsLabel.Size, statsLabel.TextWrapped, statsLabel.TextYAlignment = UDim2.fromOffset(14, 290), UDim2.new(1, -28, 0, 180), true, Enum.TextYAlignment.Top

-- Pagina Log
local keyStatus = text(logPage, "", 11, C.Gray, Enum.Font.GothamBold)
keyStatus.Position, keyStatus.Size, keyStatus.TextWrapped, keyStatus.TextYAlignment = UDim2.fromOffset(12, 2), UDim2.new(1, -24, 0, 34), true, Enum.TextYAlignment.Top
local scroll = mk("ScrollingFrame", {Position = UDim2.fromOffset(8, 38), Size = UDim2.new(1, -16, 1, -80), BackgroundColor3 = C.Button,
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
	local saved, copied = saveLogFile(), false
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
				local active = 0
				for _ in pairs(Hold) do active += 1 end
				local gtxt = Game.Text ~= "" and Game.Text or "-"
				if #gtxt > 44 then gtxt = gtxt:sub(1, 44) .. "..." end
				local tuneTxt = Tune.phase
				if Tune.phase == "scan" or Tune.phase == "refine" then
					tuneTxt = string.format("%s %d/%d", Tune.phase, Tune.cnt[Tune.list[Tune.idx]] or 0, Tune.need)
				end
				statsLabel.Text = string.format("Estado: %s | Campo: %s | Lado: %s\nPulsadas: %d | Acierto~: %d | Fallo~: %d\nFallas JUEGO: %s | Escapadas: %d | Reint: %d\nPrecision: %s\n%s\nAuto-ajuste: %s\nLargas: %d (activas %d) | barras %d cadenas %d\nNotas mov: %d | Estaticos: %d | Cols: %d\nTeclas: %d env %d conf %d fallas de envio (%s)\nJuego: %s",
					FNF.Enabled and "ON" or "OFF", Field and "OK" or "calibrando", sideLabel(), Stats.Pressed, Stats.Hits, Stats.Misses,
					Game.Misses and tostring(Game.Misses) or "?", Stats.Escaped, Stats.Retries, precisionText(), rateText(), tuneTxt,
					Stats.Holds, active, Stats.Bars, Stats.Chains,
					Stats.Moving, Stats.Statics, (Field and Field.cols) and #Field.cols or 0, Keys.Sent, Keys.Confirmed, Keys.Failures, Keys.Backend, gtxt)
			elseif FNF.Page == "log" then
				local good = Keys.Confirmed > 0 and Keys.Streak == 0
				keyStatus.TextColor3 = Keys.Streak > 0 and C.Red or (good and C.Green or C.Gray)
				keyStatus.Text = string.format("Teclas: %d env | %d conf | %d fallas de envio | %s\nFallas JUEGO: %s | ~%d estimadas | %d escapadas | prec %s",
					Keys.Sent, Keys.Confirmed, Keys.Failures, Keys.Backend, Game.Misses and tostring(Game.Misses) or "?", Stats.Misses, Stats.Escaped, precisionText())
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

addLog("INFO", "FNF Bot V5 cargado. Toca la burbuja para abrir la ventana.")
