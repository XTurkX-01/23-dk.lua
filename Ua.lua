--[[ X Anti Menü | By Rip-XTurkX Koruma menüsü (istemci tarafı). Kullanım: - Executor: loadstring(game:HttpGet("https://raw.githubusercontent.com/KULLANICI_ADI/REPO_ADI/main/XAntiMenu.lua"))() - Studio/kendi oyunun: LocalScript olarak StarterPlayer > StarterPlayerScripts içine koy. Görseller/video GitHub'dan inen dosyalardır (BASE_URL). Dosya sistemi yoksa menü yine çalışır, sadece görseller çıkmaz. Menü konumu, top konumu, açık/kapalı, kategori, anahtarlar ve ayarlar XAntiMenu/state.json içine kaydedilir. ]]

------------------------------------------------------------
-- AYARLAR
------------------------------------------------------------
local VERSION  = "v1" -- görselleri güncellersen bunu v2 yap (önbellek yenilenir)
local BASE_URL = "https://raw.githubusercontent.com/KULLANICI_ADI/REPO_ADI/main/assets/"
local ASSETS = {
	logo  = "x_logo.png",   -- kırmızı X (top + başlık logosu)
	bg    = "bg.jpg",       -- menü arka planı (kara delik)
	btn   = "btn.jpg",      -- buton arka planı (jet)
	intro = "intro.mp4",    -- açılış videosu (kuş)
}

------------------------------------------------------------
-- ÖNCEKİ KOPYAYI TEMİZLE (tekrar çalıştırınca çift olmasın)
------------------------------------------------------------
if type(shared) == "table" and type(shared.XAntiMenu) == "table" and shared.XAntiMenu.destroy then
	pcall(shared.XAntiMenu.destroy)
end

local alive = true
local conns = {}
local function bind(sig, fn)
	local c = sig:Connect(fn)
	conns[#conns + 1] = c
	return c
end

------------------------------------------------------------
-- SERVİSLER / ORTAM
------------------------------------------------------------
local function svc(n)
	local s = game:GetService(n)
	if type(cloneref) == "function" then
		local ok, c = pcall(cloneref, s)
		if ok and c then return c end
	end
	return s
end
local Players  = svc("Players")
local RS       = svc("RunService")
local UIS      = svc("UserInputService")
local TS       = svc("TeleportService")
local Lighting = svc("Lighting")
local Tween    = svc("TweenService")
local Http     = svc("HttpService")
local VU       = svc("VirtualUser")
local lp = Players.LocalPlayer

local hasFS = type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
local getAsset = (type(getcustomasset) == "function" and getcustomasset)
	or (type(getsynasset) == "function" and getsynasset) or nil

local function httpGet(url)
	local ok, res = pcall(function() return game:HttpGet(url) end)
	if ok and type(res) == "string" then return res end
	local req = (type(request) == "function" and request) or (type(http_request) == "function" and http_request) or nil
	if req then
		local ok2, r = pcall(req, { Url = url, Method = "GET" })
		if ok2 and type(r) == "table" and r.StatusCode == 200 then return r.Body end
	end
	return nil
end

local DIR = "XAntiMenu"
local STATE_FILE = DIR .. "/state.json"
if hasFS and type(makefolder) == "function" then
	pcall(function()
		if type(isfolder) ~= "function" or not isfolder(DIR) then makefolder(DIR) end
	end)
end

local canAssets = hasFS and getAsset ~= nil and not string.find(BASE_URL, "KULLANICI_ADI", 1, true)
local assetCache = {}
-- Dosyayı indirir (yoksa), yerel asset yolunu döndürür. Bekleyebilir (thread içinde çağır).
local function assetUrl(key)
	if assetCache[key] ~= nil then return assetCache[key] or nil end
	local result = false
	if canAssets then
		local path = DIR .. "/" .. VERSION .. "_" .. ASSETS[key]
		local ok = pcall(function()
			if not isfile(path) then
				local data = httpGet(BASE_URL .. ASSETS[key])
				if not data or #data < 500 then error("indirilemedi") end -- 404 metni önbelleğe girmesin
				writefile(path, data)
			end
			result = getAsset(path)
		end)
		if not ok then result = false end
	end
	assetCache[key] = result
	return result or nil
end

------------------------------------------------------------
-- KAYITLI DURUM
------------------------------------------------------------
local state = {}
if hasFS then
	pcall(function()
		if isfile(STATE_FILE) then state = Http:JSONDecode(readfile(STATE_FILE)) end
	end)
end
if type(state) ~= "table" then state = {} end
for _, k in ipairs({ "toggles", "cfg", "menuPos", "orbPos" }) do
	if type(state[k]) ~= "table" then state[k] = {} end
end

local dirty = false
local function mark() dirty = true end
local function flush()
	if dirty and hasFS then
		dirty = false
		pcall(function() writefile(STATE_FILE, Http:JSONEncode(state)) end)
	end
end

local CFG_DEF = {
	flingLin = 120, flingUp = 150, flingAng = 50, tpDist = 60,
	giantY = 12, carRadius = 45, carSpeed = 90, spamRate = 120, shieldFps = 12,
}
local CFG = {}
for k, v in pairs(CFG_DEF) do
	local saved = state.cfg[k]
	CFG[k] = (type(saved) == "number") and saved or v
end

------------------------------------------------------------
-- ÇALIŞMA ANI DEĞİŞKENLERİ
------------------------------------------------------------
local S = { notifs = true, intro = true }
local T = {} -- T[key](bool, silent) = anahtarı koddan aç/kapat
local blocked = 0
local lastSafe, savedCF, prevCF
local tpGrace = 0
local base = {}
local startT = os.clock()
local toast -- aşağıda tanımlanır

local function root() local c = lp.Character return c and c:FindFirstChild("HumanoidRootPart") end
local function hum()  local c = lp.Character return c and c:FindFirstChildOfClass("Humanoid") end
-- Engelleme sayacı + (nadir) uyarı. Aynı türden uyarı en fazla 8 sn'de bir, açık bildirimi ezmez.
local function flag(key, label)
	blocked = blocked + 1
	if label and toast then toast("Engellendi: " .. label, "al_" .. key, true) end
end

local weak = { __mode = "k" }
local colOrig = setmetatable({}, weak)
local carOff  = setmetatable({}, weak)
local dimmed  = setmetatable({}, weak)
local fxOff   = setmetatable({}, weak)
local sndOff  = setmetatable({}, weak)
local scrOff  = setmetatable({}, weak)
local spamHit = setmetatable({}, weak)

-- Sadece BİZİM kapattığımız durumları açarız; oyunun kendi ayarlarına dokunmayız
local disabledByUs = {}
local function applyStates(h)
	pcall(function()
		local function sync(st, wantOff)
			if wantOff then
				h:SetStateEnabled(st, false)
				disabledByUs[st] = true
			elseif disabledByUs[st] then
				h:SetStateEnabled(st, true)
				disabledByUs[st] = nil
			end
		end
		sync(Enum.HumanoidStateType.Ragdoll, S.antiragdoll)
		sync(Enum.HumanoidStateType.FallingDown, S.antiragdoll)
		sync(Enum.HumanoidStateType.Seated, S.antisit)
	end)
end

------------------------------------------------------------
-- DİĞER OYUNCULAR: parça önbelleği
------------------------------------------------------------
local cache = {} -- [Player] = {parts, fx, snd, joints, char, giant}
local function isFx(d)
	return d:IsA("ParticleEmitter") or d:IsA("Smoke") or d:IsA("Fire")
		or d:IsA("Sparkles") or d:IsA("Trail") or d:IsA("Beam") or d:IsA("Light")
end
local function scan(p)
	if not p.Parent then return end
	local parts, fx, snd, joints = {}, {}, {}, {}
	local c = p.Character
	if c then
		for _, d in ipairs(c:GetDescendants()) do
			if d:IsA("BasePart") then parts[#parts + 1] = d
			elseif d:IsA("Sound") then snd[#snd + 1] = d
			elseif d:IsA("Weld") or d:IsA("WeldConstraint") then joints[#joints + 1] = d
			elseif isFx(d) then fx[#fx + 1] = d end
		end
	end
	local old = cache[p]
	cache[p] = { parts = parts, fx = fx, snd = snd, joints = joints, char = c, giant = old and old.giant or false }
end
local pconn = {}
local function watch(p)
	if p == lp then return end
	pconn[p] = p.CharacterAdded:Connect(function() task.wait(0.4) scan(p) end)
	scan(p)
end
for _, p in ipairs(Players:GetPlayers()) do watch(p) end
bind(Players.PlayerAdded, watch)
bind(Players.PlayerRemoving, function(p)
	cache[p] = nil
	if pconn[p] then pconn[p]:Disconnect() pconn[p] = nil end
end)

------------------------------------------------------------
-- GERİ YÜKLEME
------------------------------------------------------------
local function restoreCol()
	for p in pairs(colOrig) do if p.Parent then p.CanCollide = true end colOrig[p] = nil end
end
local function restoreCars()
	for p in pairs(carOff) do if p.Parent then p.CanCollide = true end carOff[p] = nil end
end
local function restoreDev()
	for p in pairs(dimmed) do if p.Parent then p.LocalTransparencyModifier = 0 end dimmed[p] = nil end
	for _, d in pairs(cache) do d.giant = false end
end
local function restoreFx()
	for f in pairs(fxOff) do if f.Parent then f.Enabled = true end fxOff[f] = nil end
end
local function restoreSnd()
	for s, v in pairs(sndOff) do if s.Parent then s.Volume = v end sndOff[s] = nil end
end
local function restoreScr()
	for e in pairs(scrOff) do if e.Parent then e.Enabled = true end scrOff[e] = nil end
end

local function isScreenFx(i)
	return i:IsA("BlurEffect") or i:IsA("DepthOfFieldEffect") or i:IsA("SunRaysEffect") or i:IsA("BloomEffect")
end
local function killScreenFx(holder)
	if not holder then return end
	for _, e in ipairs(holder:GetChildren()) do
		if isScreenFx(e) and e.Enabled then e.Enabled = false scrOff[e] = true end
	end
end

-- Mobil performans modu
local gfxOrig
local function lowGfx(on)
	if on then
		if gfxOrig then return end
		gfxOrig = {}
		pcall(function()
			gfxOrig.q = settings().Rendering.QualityLevel
			settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
		end)
		gfxOrig.shadows = Lighting.GlobalShadows
		Lighting.GlobalShadows = false
		pcall(function()
			gfxOrig.deco = workspace.Terrain.Decoration
			workspace.Terrain.Decoration = false
		end)
		killScreenFx(Lighting)
	elseif gfxOrig then
		local g = gfxOrig
		gfxOrig = nil
		pcall(function() if g.q then settings().Rendering.QualityLevel = g.q end end)
		if g.shadows ~= nil then Lighting.GlobalShadows = g.shadows end
		pcall(function() if g.deco ~= nil then workspace.Terrain.Decoration = g.deco end end)
		if not S.antifx then restoreScr() end
	end
end

-- Part-spam kalkanı: kısa sürede çok sayıda hareketli (anchorsız) parça belirirse etkisizleştirir
local spamConn
local spamWinStart, spamCount, spamUntil = 0, 0, 0
local function ownedByPlayer(d)
	local m = d
	while m and m ~= workspace do
		if m:IsA("Model") and Players:GetPlayerFromCharacter(m) then return true end
		m = m.Parent
	end
	return false
end
local function restoreSpam()
	for d, o in pairs(spamHit) do
		if d.Parent then
			d.CanCollide, d.CanTouch, d.CanQuery = o[1], o[2], o[3]
			d.LocalTransparencyModifier = 0
		end
		spamHit[d] = nil
	end
end
local function onDesc(d)
	if not S.antispam then return end
	if not d:IsA("BasePart") or d.Anchored or ownedByPlayer(d) then return end
	local now = os.clock()
	if now - spamWinStart > 1 then spamWinStart = now spamCount = 0 end
	spamCount = spamCount + 1
	if spamCount > CFG.spamRate and now > spamUntil then
		spamUntil = now + 8
		flag("spam", "part yağmuru")
	end
	if now < spamUntil then
		spamHit[d] = { d.CanCollide, d.CanTouch, d.CanQuery }
		d.CanCollide = false
		d.CanTouch = false
		d.CanQuery = false
		d.LocalTransparencyModifier = 1
	end
end

------------------------------------------------------------
-- ARAYÜZ YARDIMCILARI
------------------------------------------------------------
local C = {
	bg     = Color3.fromRGB(10, 6, 9),
	panel  = Color3.fromRGB(26, 15, 19),
	panel2 = Color3.fromRGB(38, 22, 28),
	red    = Color3.fromRGB(225, 32, 52),
	dark   = Color3.fromRGB(30, 0, 6),
	on     = Color3.fromRGB(46, 176, 96),
	text   = Color3.fromRGB(246, 238, 240),
	dim    = Color3.fromRGB(178, 150, 156),
	white  = Color3.new(1, 1, 1),
	black  = Color3.new(0, 0, 0),
}

local function new(class, props, children)
	local o = Instance.new(class)
	local parent
	for k, v in pairs(props or {}) do
		if k == "Parent" then parent = v else o[k] = v end
	end
	for _, ch in ipairs(children or {}) do ch.Parent = o end
	if parent then o.Parent = parent end
	return o
end
local function tw(o, t, props)
	local tween = Tween:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	tween:Play()
	return tween
end

local touch = UIS.TouchEnabled
local gui = new("ScreenGui", {
	Name = "XAntiMenu", ResetOnSpawn = false, DisplayOrder = 9999,
	IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
do
	local parent
	if type(gethui) == "function" then
		local ok, h = pcall(gethui)
		if ok and h then parent = h end
	end
	if not parent then parent = lp:WaitForChild("PlayerGui") end
	for _, g in ipairs(parent:GetChildren()) do
		if g.Name == "XAntiMenu" and g ~= gui then g:Destroy() end
	end
	gui.Parent = parent
end

local function vp()
	local s = gui.AbsoluteSize
	if s.X < 50 or s.Y < 50 then
		local cam = workspace.CurrentCamera
		if cam then return cam.ViewportSize end
		return Vector2.new(1280, 720)
	end
	return s
end
local function placeFrac(frame, w, h, fx, fy)
	local v = vp()
	frame.Position = UDim2.fromOffset(
		math.floor(math.max(0, v.X - w) * math.clamp(fx, 0, 1)),
		math.floor(math.max(0, v.Y - h) * math.clamp(fy, 0, 1)))
end
local function toFrac(frame, w, h)
	local v = vp()
	return math.clamp(frame.Position.X.Offset / math.max(1, v.X - w), 0, 1),
		math.clamp(frame.Position.Y.Offset / math.max(1, v.Y - h), 0, 1)
end

-- Sürükleme: kısa dokunuş = onTap, sürükleme = onDone
local function makeDraggable(handle, target, dims, onDone, onTap)
	local dragging, moved, startIn, startPos, dragInput = false, false, nil, nil, nil
	bind(handle.InputBegan, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, moved = true, false
			startIn = i.Position
			startPos = Vector2.new(target.Position.X.Offset, target.Position.Y.Offset)
			dragInput = i
			local ch
			ch = i.Changed:Connect(function()
				if i.UserInputState == Enum.UserInputState.End then
					dragging = false
					if ch then ch:Disconnect() end
					if moved then
						if onDone then onDone() end
					elseif onTap then
						onTap()
					end
				end
			end)
		end
	end)
	bind(UIS.InputChanged, function(i)
		if not dragging then return end
		local t = i.UserInputType
		if t == Enum.UserInputType.MouseMovement or (t == Enum.UserInputType.Touch and i == dragInput) then
			local d = i.Position - startIn
			if not moved and d.Magnitude > 6 then moved = true end
			if moved then
				local w, h = dims()
				local v = vp()
				target.Position = UDim2.fromOffset(
					math.clamp(startPos.X + d.X, 0, math.max(0, v.X - w)),
					math.clamp(startPos.Y + d.Y, 0, math.max(0, v.Y - h)))
			end
		end
	end)
end

------------------------------------------------------------
-- BİLDİRİM (tek kutu, üst üste binmez, aynı mesaj hızlı tekrarlanmaz)
------------------------------------------------------------
local toastFrame = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24),
	Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X,
	BackgroundColor3 = C.panel, BackgroundTransparency = 1, Visible = false, ZIndex = 80, Parent = gui,
})
new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = toastFrame })
local toastStroke = new("UIStroke", { Color = C.red, Thickness = 1.2, Transparency = 1, Parent = toastFrame })
new("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), Parent = toastFrame })
local toastLbl = new("TextLabel", {
	Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
	Text = "", TextColor3 = C.text, TextTransparency = 1, Font = Enum.Font.GothamMedium, TextSize = 14,
	ZIndex = 81, Parent = toastFrame,
})
local toastToken, lastKey, lastKeyT = 0, nil, 0
toast = function(text, key, soft)
	if not S.notifs or not alive then return end
	local now = os.clock()
	if soft and toastFrame.Visible then return end
	if key and key == lastKey and now - lastKeyT < (soft and 8 or 0.5) then return end
	lastKey, lastKeyT = key, now
	toastToken = toastToken + 1
	local my = toastToken
	toastLbl.Text = text
	if not toastFrame.Visible then
		toastFrame.Position = UDim2.new(0.5, 0, 1, -4)
		toastFrame.Visible = true
	end
	tw(toastFrame, 0.18, { BackgroundTransparency = 0.1, Position = UDim2.new(0.5, 0, 1, -24) })
	tw(toastLbl, 0.18, { TextTransparency = 0 })
	tw(toastStroke, 0.18, { Transparency = 0.2 })
	task.delay(1.7, function()
		if my ~= toastToken or not alive then return end
		tw(toastFrame, 0.25, { BackgroundTransparency = 1 })
		tw(toastLbl, 0.25, { TextTransparency = 1 })
		tw(toastStroke, 0.25, { Transparency = 1 })
		task.delay(0.28, function()
			if my == toastToken then toastFrame.Visible = false end
		end)
	end)
end

------------------------------------------------------------
-- TOP (orb): sürekli dönen, sürüklenebilir, dokununca menüyü açar
------------------------------------------------------------
local ORB = touch and 60 or 52
local orb = new("ImageButton", {
	Name = "Orb", Size = UDim2.fromOffset(ORB, ORB), BackgroundColor3 = C.black,
	AutoButtonColor = false, Image = "", Visible = false, ZIndex = 50, Parent = gui,
})
new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = orb })
local ring = new("UIStroke", {
	Thickness = 3, Color = C.white, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = orb,
})
local ringGrad = new("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, C.red), ColorSequenceKeypoint.new(0.5, C.dark), ColorSequenceKeypoint.new(1, C.red),
	}),
	Parent = ring,
})
local orbFallback = new("TextLabel", {
	Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "X", TextColor3 = C.red,
	Font = Enum.Font.GothamBlack, TextScaled = true, ZIndex = 51, Parent = orb,
})
local logo = new("ImageLabel", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.84, 0.84),
	BackgroundTransparency = 1, Image = "", ScaleType = Enum.ScaleType.Crop, ZIndex = 52, Parent = orb,
})
new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = logo })
local spinAcc = 0
bind(RS.RenderStepped, function(dt)
	if not orb.Visible then return end
	spinAcc = spinAcc + dt
	if spinAcc < 0.04 then return end -- ~25 Hz: pil/FPS dostu
	ringGrad.Rotation = (ringGrad.Rotation + 220 * spinAcc) % 360
	logo.Rotation = (logo.Rotation + 40 * spinAcc) % 360
	spinAcc = 0
end)

------------------------------------------------------------
-- MENÜ İSKELETİ
------------------------------------------------------------
local function menuDims()
	local v = vp()
	return math.floor(math.min(540, v.X * 0.94)), math.floor(math.min(430, v.Y * 0.84))
end
local mw, mh = menuDims()
local main = new("Frame", {
	Name = "Main", Size = UDim2.fromOffset(mw, mh), BackgroundColor3 = C.bg, BorderSizePixel = 0,
	ClipsDescendants = true, Visible = false, Active = true, ZIndex = 10, Parent = gui,
})
new("UICorner", { CornerRadius = UDim.new(0, 14), Parent = main })
new("UIStroke", { Color = C.red, Thickness = 1.5, Parent = main })
local scaleObj = new("UIScale", { Scale = 1, Parent = main })

local bgImg = new("ImageLabel", {
	Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = "", ImageTransparency = 0.45,
	ScaleType = Enum.ScaleType.Crop, ZIndex = 1, Parent = main,
})
new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.black, BackgroundTransparency = 0.45,
	BorderSizePixel = 0, ZIndex = 2, Parent = main })
local content = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 3, Parent = main })

-- Başlık
local header = new("Frame", {
	Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1, Active = true, ZIndex = 4, Parent = content,
})
local titleRow = new("Frame", {
	Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -56, 1, 0), BackgroundTransparency = 1, ZIndex = 4, Parent = header,
})
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
	VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder, Parent = titleRow,
})
local miniHolder = new("Frame", { Size = UDim2.fromOffset(30, 30), BackgroundColor3 = C.black, LayoutOrder = 1, ZIndex = 4, Parent = titleRow })
new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = miniHolder })
local miniFallback = new("TextLabel", {
	Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "X", TextColor3 = C.red,
	Font = Enum.Font.GothamBlack, TextScaled = true, ZIndex = 5, Parent = miniHolder,
})
local miniLogo = new("ImageLabel", {
	Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = "", ScaleType = Enum.ScaleType.Crop, ZIndex = 6, Parent = miniHolder,
})
new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = miniLogo })
new("TextLabel", {
	Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
	RichText = true, Text = '<font color="#E12034">X</font> Anti Menü', TextColor3 = C.text,
	Font = Enum.Font.GothamBlack, TextSize = 19, LayoutOrder = 2, ZIndex = 4, Parent = titleRow,
})
new("TextLabel", {
	Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
	Text = "By Rip-XTurkX", TextColor3 = C.red, Font = Enum.Font.GothamBold, TextSize = 12,
	LayoutOrder = 3, ZIndex = 4, Parent = titleRow,
})
local closeBtn = new("TextButton", {
	AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(30, 30),
	BackgroundColor3 = C.panel2, AutoButtonColor = true, Text = "✕", TextColor3 = C.text,
	Font = Enum.Font.GothamBold, TextSize = 15, ZIndex = 5, Parent = header,
})
new("UICorner", { CornerRadius = UDim.new(0, 8), Parent = closeBtn })

-- Arama
local searchBox = new("TextBox", {
	Position = UDim2.fromOffset(10, 48), Size = UDim2.new(1, -20, 0, 32), BackgroundColor3 = C.panel2,
	BackgroundTransparency = 0.1, Text = "", PlaceholderText = "Ara... (fling, araç, lag, ses)",
	PlaceholderColor3 = C.dim, TextColor3 = C.text, Font = Enum.Font.Gotham, TextSize = 14,
	TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, ZIndex = 4, Parent = content,
})
new("UICorner", { CornerRadius = UDim.new(0, 8), Parent = searchBox })
new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), Parent = searchBox })

-- Kategori çipleri
local chipBar = new("ScrollingFrame", {
	Position = UDim2.fromOffset(10, 85), Size = UDim2.new(1, -20, 0, 30), BackgroundTransparency = 1,
	BorderSizePixel = 0, ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X,
	CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ZIndex = 4, Parent = content,
})
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
	VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder, Parent = chipBar,
})

-- Liste
local list = new("ScrollingFrame", {
	Position = UDim2.fromOffset(8, 120), Size = UDim2.new(1, -16, 1, -150), BackgroundTransparency = 1,
	BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.red, CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 4, Parent = content,
})
new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
new("UIPadding", { PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 4), PaddingBottom = UDim.new(0, 6), Parent = list })

-- Alt bilgi
local footer = new("Frame", {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 26),
	BackgroundTransparency = 1, ZIndex = 4, Parent = content,
})
new("TextLabel", {
	Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.45, 0, 1, 0), BackgroundTransparency = 1,
	Text = "By Rip-XTurkX", TextColor3 = C.red, Font = Enum.Font.GothamBold, TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 5, Parent = footer,
})
local statsLbl = new("TextLabel", {
	AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0.55, 0, 1, 0),
	BackgroundTransparency = 1, Text = "", TextColor3 = C.dim, Font = Enum.Font.Gotham, TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 5, Parent = footer,
})

------------------------------------------------------------
-- SATIRLAR / KATEGORİLER / ARAMA
------------------------------------------------------------
local catOrder = { "Fling", "Karakter", "Lag & Crash", "Araçlar", "Ayarlar" }
local catIndex = {}
for i, c in ipairs(catOrder) do catIndex[c] = i end
local items, headers, counters, chips = {}, {}, {}, {}
local activeCat = "Tümü"
local btnImage

for i, c in ipairs(catOrder) do
	headers[c] = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, Text = "— " .. string.upper(c) .. " —",
		TextColor3 = C.red, Font = Enum.Font.GothamBold, TextSize = 12, LayoutOrder = i * 1000, ZIndex = 5, Parent = list,
	})
end
local noRes = new("TextLabel", {
	Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Text = "Sonuç yok", TextColor3 = C.dim,
	Font = Enum.Font.Gotham, TextSize = 14, LayoutOrder = 99999, Visible = false, ZIndex = 5, Parent = list,
})

-- Türkçe karakterleri sadeleştirip küçültür (ç->c, ş->s, ğ->g, ı/İ->i, ö->o, ü->u)
local TRMAP = {
	{ "Ç", "c" }, { "ç", "c" }, { "Ş", "s" }, { "ş", "s" }, { "Ğ", "g" }, { "ğ", "g" },
	{ "İ", "i" }, { "ı", "i" }, { "Ö", "o" }, { "ö", "o" }, { "Ü", "u" }, { "ü", "u" },
}
local function norm(s)
	for _, m in ipairs(TRMAP) do s = string.gsub(s, m[1], m[2]) end
	return string.lower(s)
end

local function refresh()
	local q = norm(searchBox.Text or "")
	local shown, total = {}, 0
	for _, it in ipairs(items) do
		local ok = (activeCat == "Tümü" or it.cat == activeCat)
			and (q == "" or string.find(it.search, q, 1, true) ~= nil)
		it.row.Visible = ok
		if ok then shown[it.cat] = true total = total + 1 end
	end
	for c, h in pairs(headers) do
		h.Visible = (activeCat == "Tümü") and shown[c] == true
	end
	noRes.Visible = total == 0
end
bind(searchBox:GetPropertyChangedSignal("Text"), refresh)

local function makeRow(cat, name, desc)
	counters[cat] = (counters[cat] or 0) + 1
	local height = desc and 46 or 38
	local row = new("TextButton", {
		Size = UDim2.new(1, 0, 0, height), BackgroundColor3 = C.panel, BackgroundTransparency = 0.12,
		AutoButtonColor = false, Text = "", ClipsDescendants = true,
		LayoutOrder = catIndex[cat] * 1000 + counters[cat], ZIndex = 5, Parent = list,
	})
	new("UICorner", { CornerRadius = UDim.new(0, 9), Parent = row })
	local bgi = new("ImageLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = btnImage or "", ImageTransparency = 0.3,
		ScaleType = Enum.ScaleType.Crop, ZIndex = 5, Parent = row,
	})
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.4, 0.85), NumberSequenceKeypoint.new(1, 0),
		}),
		Parent = bgi,
	})
	local bar = new("Frame", {
		Size = UDim2.new(0, 4, 1, 0), BackgroundColor3 = C.panel2, BorderSizePixel = 0, ZIndex = 7, Parent = row,
	})
	local nameLbl = new("TextLabel", {
		Position = UDim2.fromOffset(14, desc and 5 or 0), Size = UDim2.new(1, -112, 0, desc and 18 or height),
		BackgroundTransparency = 1, Text = name, TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7, Parent = row,
	})
	if desc then
		new("TextLabel", {
			Position = UDim2.fromOffset(14, 24), Size = UDim2.new(1, -112, 0, 16), BackgroundTransparency = 1,
			Text = desc, TextColor3 = C.dim, Font = Enum.Font.Gotham, TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7, Parent = row,
		})
	end
	local status = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(88, 22),
		BackgroundTransparency = 1, Text = "", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 7, Parent = row,
	})
	bind(row.MouseEnter, function() tw(row, 0.12, { BackgroundTransparency = 0 }) end)
	bind(row.MouseLeave, function() tw(row, 0.12, { BackgroundTransparency = 0.12 }) end)
	local it = {
		row = row, bg = bgi, cat = cat, nameLbl = nameLbl, status = status,
		search = norm(name .. " " .. (desc or "") .. " " .. cat),
	}
	items[#items + 1] = it
	return it, bar
end

local function addToggle(cat, key, name, desc, onChange, default)
	local it, bar = makeRow(cat, name, desc)
	local function set(v, silent, transient)
		v = v and true or false
		S[key] = v
		if not transient then -- otomatik (kalkan) açılışlar diske yazılmaz
			state.toggles[key] = v
			mark()
		end
		it.status.Text = v and "AÇIK" or "KAPALI"
		it.status.TextColor3 = v and C.on or C.dim
		bar.BackgroundColor3 = v and C.on or C.panel2
		if onChange then
			local ok, err = pcall(onChange, v)
			if not ok then warn("[XAnti] " .. key .. ": " .. tostring(err)) end
		end
		if not silent then toast(name .. (v and " açıldı" or " kapandı"), key) end
	end
	T[key] = set
	bind(it.row.Activated, function() set(not S[key]) end)
	local init = state.toggles[key]
	if init == nil then init = default or false end
	set(init, true)
end

local function addAction(cat, name, desc, run)
	local it = makeRow(cat, name, desc)
	it.status.Text = "▶"
	it.status.TextColor3 = C.red
	bind(it.row.Activated, function()
		local ok, err = pcall(run)
		if not ok then warn("[XAnti] " .. name .. ": " .. tostring(err)) end
	end)
end

local stepRefresh = {}
local function addStep(cat, name, key, lo, hi, step)
	local it = makeRow(cat, name, nil)
	local function paint() it.status.Text = tostring(CFG[key]) it.status.TextColor3 = C.text end
	stepRefresh[#stepRefresh + 1] = paint
	paint()
	bind(it.row.Activated, function()
		local nv = CFG[key] + step
		if nv > hi then nv = lo end
		CFG[key] = nv
		state.cfg[key] = nv
		mark()
		paint()
		toast(name .. ": " .. nv, key)
	end)
end

------------------------------------------------------------
-- ÖZELLİKLER
------------------------------------------------------------
-- FLING
addToggle("Fling", "antifling", "Anti-Fling", "Hız/dönüş sınırı + başkalarının çarpışması kapanır", function(on)
	if not on and not S.antidev then restoreCol() end
end, true)
addToggle("Fling", "anticar", "Anti-Araç Fling", "Üstüne sürülen hızlı araçlar içinden geçer", function(on)
	if not on then restoreCars() end
end, true)
addToggle("Fling", "antidev", "Anti-Dev Boy", "Dev avatarlar silikleşir ve çarpmaz", function(on)
	if not on then
		restoreDev()
		if not S.antifling then restoreCol() end
	end
end, true)
addToggle("Fling", "antiattach", "Anti-Attach/Weld/Güç", "Karaktere eklenen BodyMover, weld, constraint silinir")
addToggle("Fling", "antitp", "Anti-Çekme/TP", "Ani ışınlamayı geri alır (oyun ışınlamalarını da bozabilir)")
addToggle("Fling", "antivoid", "Anti-Void", "Boşluğa düşünce son güvenli noktaya döner")
-- KARAKTER
addToggle("Karakter", "antiragdoll", "Anti-Ragdoll/Trip", "Düşme ve ragdoll durumlarını kapatır", function()
	local h = hum() if h then applyStates(h) end
end)
addToggle("Karakter", "antisit", "Anti-Sit", "Zorla oturtmayı keser (araca binmeyi de keser)", function()
	local h = hum() if h then applyStates(h) end
end)
addToggle("Karakter", "antifreeze", "Anti-Freeze/Anchor", "Karakterini dondurmayı geri alır")
addToggle("Karakter", "antislow", "Anti-Yavaşlatma", "Yürüme hızı ve zıplama düşürülürse geri yükler")
-- LAG & CRASH
addToggle("Lag & Crash", "autoshield", "Anti-Crash Kalkanı", "FPS çökerse otomatik performans modu açar", nil, true)
addToggle("Lag & Crash", "antispam", "Anti-Part-Spam", "Ani parça yağmurunu etkisiz hale getirir", function(on)
	if spamConn then spamConn:Disconnect() spamConn = nil end
	if on then spamConn = workspace.DescendantAdded:Connect(onDesc) else restoreSpam() end
end, true)
addToggle("Lag & Crash", "antilag", "Anti-Lag (parçacık/ışık)", "Diğer oyuncuların efektleri kapanır", function(on)
	if not on then restoreFx() end
end)
addToggle("Lag & Crash", "antisound", "Anti-Ses Spam", "Diğer oyuncuların sesleri susar", function(on)
	if not on then restoreSnd() end
end)
addToggle("Lag & Crash", "antifx", "Anti-Blur/Flash", "Ekranı bozan blur/bloom efektleri kapanır", function(on)
	if not on and not S.lowgfx then restoreScr() end
end)
addToggle("Lag & Crash", "lowgfx", "Mobil Performans Modu", "Kalite, gölge, dekor düşer", function(on) lowGfx(on) end)
-- ARAÇLAR
addToggle("Araçlar", "antiafk", "Anti-AFK", "Boşta kalınca atılmayı engeller")
addAction("Araçlar", "Konum Kaydet", nil, function()
	local r = root()
	if r then savedCF = r.CFrame toast("Konum kaydedildi", "savepos") else toast("Karakter yok", "savepos") end
end)
addAction("Araçlar", "Kayıtlı Konuma Dön", nil, function()
	local r = root()
	if r and savedCF then
		tpGrace = 0.5
		r.CFrame = savedCF
		toast("Kayıtlı konuma dönüldü", "gopos")
	else
		toast("Kayıtlı konum yok", "gopos")
	end
end)
addAction("Araçlar", "Son Güvenli Noktaya Dön", nil, function()
	local r = root()
	if r and lastSafe then
		tpGrace = 0.5
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = lastSafe + Vector3.new(0, 3, 0)
		toast("Güvenli noktaya dönüldü", "gosafe")
	else
		toast("Henüz güvenli nokta yok", "gosafe")
	end
end)
addAction("Araçlar", "Rejoin (aynı sunucu)", nil, function()
	local ok = pcall(function() TS:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp) end)
	toast(ok and "Yeniden bağlanılıyor..." or "Rejoin başarısız", "rejoin")
end)
addAction("Araçlar", "Server Hop", nil, function()
	local ok = pcall(function() TS:Teleport(game.PlaceId, lp) end)
	toast(ok and "Sunucu aranıyor..." or "Server Hop başarısız", "hop")
end)
addAction("Araçlar", "Karakteri Sıfırla", nil, function()
	local h = hum()
	if h then h.Health = 0 toast("Karakter sıfırlandı", "reset") end
end)

local ALL_ON = {
	"antifling", "anticar", "antidev", "antiattach", "antivoid", "antiragdoll", "antifreeze", "antislow",
	"autoshield", "antispam", "antilag", "antisound", "antifx", "antiafk",
}
addAction("Araçlar", "Tüm Anti: AÇ", "Anti-TP, Anti-Sit ve Performans Modu hariç", function()
	for _, k in ipairs(ALL_ON) do if T[k] then T[k](true, true) end end
	toast("Tüm koruma açıldı", "allon")
end)
addAction("Araçlar", "Tüm Anti: KAPAT", nil, function()
	for _, k in ipairs(ALL_ON) do if T[k] then T[k](false, true) end end
	for _, k in ipairs({ "antitp", "antisit", "lowgfx" }) do if T[k] then T[k](false, true) end end
	toast("Tüm koruma kapandı", "alloff")
end)
addAction("Araçlar", "PANİK", "Hepsini aç + güvenli noktaya dön + hızı sıfırla", function()
	for _, k in ipairs(ALL_ON) do if T[k] then T[k](true, true) end end
	local r = root()
	if r then
		r.AssemblyLinearVelocity = Vector3.zero
		r.AssemblyAngularVelocity = Vector3.zero
		if lastSafe then tpGrace = 0.5 r.CFrame = lastSafe + Vector3.new(0, 3, 0) end
	end
	toast("PANİK: tüm koruma açıldı", "panic")
end)
-- AYARLAR
addToggle("Ayarlar", "notifs", "Bildirimler", "Alttan çıkan küçük bildirimler", nil, true)
addToggle("Ayarlar", "intro", "Açılış Videosu", "Script başlarken kuş videosu oynar", nil, true)
addStep("Ayarlar", "Fling Hız Limiti", "flingLin", 60, 300, 20)
addStep("Ayarlar", "Fling Yukarı Limiti", "flingUp", 80, 300, 20)
addStep("Ayarlar", "Fling Dönüş Limiti", "flingAng", 20, 120, 10)
addStep("Ayarlar", "TP Mesafesi", "tpDist", 20, 200, 20)
addStep("Ayarlar", "Dev Boy Eşiği (boy)", "giantY", 8, 30, 2)
addStep("Ayarlar", "Araç Tarama Yarıçapı", "carRadius", 25, 100, 15)
addStep("Ayarlar", "Tehlikeli Araç Hızı", "carSpeed", 50, 200, 10)
addStep("Ayarlar", "Part-Spam Eşiği (parça/sn)", "spamRate", 60, 300, 30)
addStep("Ayarlar", "Kalkan FPS Eşiği", "shieldFps", 6, 24, 2)
addAction("Ayarlar", "Eşikleri Sıfırla", nil, function()
	for k, v in pairs(CFG_DEF) do CFG[k] = v state.cfg[k] = v end
	for _, p in ipairs(stepRefresh) do p() end
	mark()
	toast("Eşikler sıfırlandı", "cfgreset")
end)
addAction("Ayarlar", "Konumları Sıfırla", "Menü ve top ortaya/başlangıca döner", function()
	state.menuPos, state.orbPos = {}, {}
	mark()
	local w, h = menuDims()
	placeFrac(main, w, h, 0.5, 0.5)
	placeFrac(orb, ORB, ORB, 0.02, 0.45)
	toast("Konumlar sıfırlandı", "posreset")
end)

------------------------------------------------------------
-- KATEGORİ ÇİPLERİ
------------------------------------------------------------
local function setCat(c)
	activeCat = c
	state.cat = c
	mark()
	for name, b in pairs(chips) do
		local on = (name == c)
		b.BackgroundColor3 = on and C.red or C.panel2
		b.TextColor3 = on and C.white or C.dim
	end
	refresh()
end
do
	local all = { "Tümü" }
	for _, c in ipairs(catOrder) do all[#all + 1] = c end
	for i, name in ipairs(all) do
		local b = new("TextButton", {
			Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = C.panel2,
			Text = name, TextColor3 = C.dim, Font = Enum.Font.GothamBold, TextSize = 13, AutoButtonColor = false,
			LayoutOrder = i, ZIndex = 5, Parent = chipBar,
		})
		new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = b })
		new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), Parent = b })
		chips[name] = b
		bind(b.Activated, function()
			setCat(name)
			toast("Kategori: " .. name, "cat")
		end)
	end
	local want = state.cat
	if type(want) ~= "string" or not chips[want] then want = "Tümü" end
	setCat(want)
end

------------------------------------------------------------
-- AÇ / KAPAT / KONUM
------------------------------------------------------------
local menuOpen = false
local function openMenu()
	if menuOpen then return end
	menuOpen = true
	state.open = true
	mark()
	local w, h = menuDims()
	main.Size = UDim2.fromOffset(w, h)
	placeFrac(main, w, h, state.menuPos.fx or 0.5, state.menuPos.fy or 0.5)
	scaleObj.Scale = 0.88
	main.Visible = true
	tw(scaleObj, 0.18, { Scale = 1 })
end
local function closeMenu()
	if not menuOpen then return end
	menuOpen = false
	state.open = false
	mark()
	tw(scaleObj, 0.14, { Scale = 0.88 })
	task.delay(0.15, function()
		if not menuOpen then main.Visible = false end
	end)
	flush()
end
local function toggleMenu() if menuOpen then closeMenu() else openMenu() end end
bind(closeBtn.Activated, closeMenu)
bind(UIS.InputBegan, function(i, gp)
	if gp then return end
	if i.KeyCode == Enum.KeyCode.RightShift then toggleMenu() end
end)

makeDraggable(header, main, menuDims, function()
	local w, h = menuDims()
	state.menuPos.fx, state.menuPos.fy = toFrac(main, w, h)
	mark()
end, nil)
makeDraggable(orb, orb, function() return ORB, ORB end, function()
	state.orbPos.fx, state.orbPos.fy = toFrac(orb, ORB, ORB)
	mark()
end, toggleMenu)

placeFrac(orb, ORB, ORB, state.orbPos.fx or 0.02, state.orbPos.fy or 0.45)
placeFrac(main, mw, mh, state.menuPos.fx or 0.5, state.menuPos.fy or 0.5)
bind(gui:GetPropertyChangedSignal("AbsoluteSize"), function()
	local w, h = menuDims()
	main.Size = UDim2.fromOffset(w, h)
	placeFrac(main, w, h, state.menuPos.fx or 0.5, state.menuPos.fy or 0.5)
	placeFrac(orb, ORB, ORB, state.orbPos.fx or 0.02, state.orbPos.fy or 0.45)
end)
bind(list:GetPropertyChangedSignal("CanvasPosition"), function()
	state.scroll = list.CanvasPosition.Y
	mark()
end)

------------------------------------------------------------
-- KARAKTER OLAYLARI
------------------------------------------------------------
local function onChar(c)
	local h = c:WaitForChild("Humanoid", 10)
	if not h then return end
	task.wait(0.2)
	base.ws, base.jp, base.jh = h.WalkSpeed, h.JumpPower, h.JumpHeight
	tpGrace = 1.5
	prevCF = nil
	lastSafe = nil
	for k in pairs(disabledByUs) do disabledByUs[k] = nil end -- yeni Humanoid: durumlar varsayılana döndü
	applyStates(h)
end
bind(lp.CharacterAdded, onChar)
if lp.Character then task.spawn(onChar, lp.Character) end

bind(lp.Idled, function()
	if S.antiafk then
		pcall(function()
			VU:CaptureController()
			VU:ClickButton2(Vector2.new())
		end)
	end
end)

------------------------------------------------------------
-- STEPPED: çarpışma işleri (fizikten önce)
------------------------------------------------------------
bind(RS.Stepped, function()
	if not (S.antifling or S.antidev) then return end
	for _, d in pairs(cache) do
		if S.antifling or (S.antidev and d.giant) then
			for _, part in ipairs(d.parts) do
				if part.Parent and part.CanCollide then
					colOrig[part] = true
					part.CanCollide = false
				end
			end
		end
	end
end)

------------------------------------------------------------
-- HEARTBEAT: ana koruma döngüsü
------------------------------------------------------------
local slowAcc, carAcc = 0, 0
local fpsN, fpsT = 0, 0
local op = OverlapParams.new()
op.FilterType = Enum.RaycastFilterType.Exclude
op.MaxParts = 300

bind(RS.Heartbeat, function(dt)
	fpsN = fpsN + 1
	fpsT = fpsT + dt
	tpGrace = math.max(0, tpGrace - dt)

	local c, r, h = lp.Character, root(), hum()
	if not (c and r and h) or h.Health <= 0 then
		prevCF = nil
		return
	end

	local v, w = r.AssemblyLinearVelocity, r.AssemblyAngularVelocity
	local flat = Vector3.new(v.X, 0, v.Z).Magnitude
	local seated = h.SeatPart ~= nil
	local hit = false
	local fd = workspace.FallenPartsDestroyHeight
	local voidY = -450
	if fd > -1e5 then voidY = fd + 80 end

	-- ANTI-YAVAŞLATMA
	if S.antislow then
		if base.ws and h.WalkSpeed < base.ws then h.WalkSpeed = base.ws end
		if h.UseJumpPower then
			if base.jp and h.JumpPower < base.jp then h.JumpPower = base.jp end
		else
			if base.jh and h.JumpHeight < base.jh then h.JumpHeight = base.jh end
		end
	end

	-- ANTI-TP / ANTI-ÇEKME
	if S.antitp and prevCF and tpGrace <= 0 and not seated then
		local allowed = CFG.tpDist + v.Magnitude * dt * 2
		if (r.Position - prevCF.Position).Magnitude > allowed then
			r.CFrame = prevCF
			r.AssemblyLinearVelocity = Vector3.zero
			hit = true
			flag("tp", "çekme/ışınlama")
		end
	end

	-- ANTI-FLING
	if S.antifling and not hit and not seated then
		if flat > math.max(CFG.flingLin, h.WalkSpeed * 2 + 40) or v.Y > CFG.flingUp or w.Magnitude > CFG.flingAng then
			r.AssemblyLinearVelocity = Vector3.zero
			r.AssemblyAngularVelocity = Vector3.zero
			if lastSafe then
				r.CFrame = lastSafe
				tpGrace = 0.3
			end
			hit = true
			flag("fling", "fling")
		end
	end

	-- ANTI-VOID
	if S.antivoid and not hit and lastSafe and r.Position.Y < voidY then
		r.AssemblyLinearVelocity = Vector3.zero
		r.AssemblyAngularVelocity = Vector3.zero
		r.CFrame = lastSafe + Vector3.new(0, 3, 0)
		tpGrace = 0.3
		hit = true
		flag("void", "boşluğa düşme")
	end

	-- ANTI-SIT
	if S.antisit and h.Sit then
		h.Sit = false
		flag("sit", "zorla oturma")
	end

	-- ANTI-RAGDOLL / TRIP
	if S.antiragdoll then
		local st = h:GetState()
		if st == Enum.HumanoidStateType.Ragdoll
			or st == Enum.HumanoidStateType.FallingDown
			or st == Enum.HumanoidStateType.PlatformStanding then
			h:ChangeState(Enum.HumanoidStateType.GettingUp)
			flag("ragdoll", "ragdoll")
		end
		if h.PlatformStand then h.PlatformStand = false end
	end

	-- ANTI-ARAÇ FLING (10 Hz)
	if S.anticar then
		carAcc = carAcc + dt
		if carAcc >= 0.1 then
			carAcc = 0
			op.FilterDescendantsInstances = { c }
			local mineSet = {} -- bindiğim aracın tüm bağlı parçaları (tekerlekler dahil)
			if h.SeatPart then
				local okc, conn = pcall(function() return h.SeatPart:GetConnectedParts(true) end)
				if okc then for _, mp in ipairs(conn) do mineSet[mp] = true end end
			end
			local any = false
			for _, p in ipairs(workspace:GetPartBoundsInRadius(r.Position, CFG.carRadius, op)) do
				if not p.Anchored and p.CanCollide and not mineSet[p]
					and p.AssemblyLinearVelocity.Magnitude > CFG.carSpeed then
					p.CanCollide = false
					carOff[p] = true
					any = true
				end
			end
			if any then flag("car", "hızlı araç/cisim") end
		end
	end

	-- YAVAŞ TARAMA (10 Hz): attach / freeze
	slowAcc = slowAcc + dt
	if slowAcc >= 0.1 then
		slowAcc = 0

		if S.antiattach then
			for _, d in ipairs(c:GetDescendants()) do
				if d:IsA("BodyMover") or d:IsA("AlignPosition") or d:IsA("AlignOrientation")
					or d:IsA("LinearVelocity") or d:IsA("AngularVelocity") or d:IsA("VectorForce")
					or d:IsA("Torque") or d:IsA("LineForce") then
					d:Destroy()
					flag("attach", "yapışan güç")
				elseif not seated and d.Name ~= "SeatWeld" and (d:IsA("Weld") or d:IsA("WeldConstraint")) then
					local a, b = d.Part0, d.Part1
					if (a and not a:IsDescendantOf(c)) or (b and not b:IsDescendantOf(c)) then
						d:Destroy()
						flag("attach", "yapışan güç")
					end
				elseif d:IsA("RopeConstraint") or d:IsA("RodConstraint") or d:IsA("SpringConstraint") then
					local a, b = d.Attachment0, d.Attachment1
					if (a and not a:IsDescendantOf(c)) or (b and not b:IsDescendantOf(c)) then
						d:Destroy()
						flag("attach", "yapışan güç")
					end
				end
			end
		end

		if S.antifreeze then
			for _, p in ipairs(c:GetDescendants()) do
				if p:IsA("BasePart") and p.Anchored then
					p.Anchored = false
					flag("freeze", "dondurma")
				end
			end
		end
	end

	-- GÜVENLİ NOKTA KAYDI
	if not hit and not seated and h.FloorMaterial ~= Enum.Material.Air
		and flat < 80 and math.abs(v.Y) < 120 and w.Magnitude < 30 and r.Position.Y > voidY then
		lastSafe = r.CFrame
	end
	prevCF = r.CFrame
end)

------------------------------------------------------------
-- YAVAŞ DÖNGÜ (0.5 sn): diğer oyuncular + efektler + istatistik + kalkan
------------------------------------------------------------
local lowCount, lastShield = 0, 0
task.spawn(function()
	local n = 0
	while alive do
		n = n + 1
		local needScan = S.antifling or S.antidev or S.antilag or S.antisound or S.antiattach
		if needScan and n % 2 == 0 then
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= lp then scan(p) end
			end
		end

		local myc, myr = lp.Character, root()

		for _, d in pairs(cache) do
			if d.char then
				if S.antidev then
					local ok, size = pcall(function() return d.char:GetExtentsSize() end)
					local was = d.giant
					d.giant = ok and size.Y > CFG.giantY
					if was and not d.giant then -- küçüldü: eski haline döndür
						for _, part in ipairs(d.parts) do
							if part.Parent then
								part.LocalTransparencyModifier = 0
								dimmed[part] = nil
								if not S.antifling and colOrig[part] then
									part.CanCollide = true
									colOrig[part] = nil
								end
							end
						end
					end
					if d.giant then
						for _, part in ipairs(d.parts) do
							if part.Parent then
								part.LocalTransparencyModifier = 0.85
								dimmed[part] = true
							end
						end
					end
				end
				if S.antilag then
					for _, f in ipairs(d.fx) do
						if f.Parent and f.Enabled then
							f.Enabled = false
							fxOff[f] = true
						end
					end
				end
				if S.antisound then
					for _, s in ipairs(d.snd) do
						if s.Parent and s.Volume > 0 then
							if not sndOff[s] then sndOff[s] = s.Volume end
							s.Volume = 0
						end
					end
				end
				if S.antiattach and myc then
					for _, j in ipairs(d.joints) do
						if j.Parent then
							local a, b = j.Part0, j.Part1
							if (a and a:IsDescendantOf(myc)) or (b and b:IsDescendantOf(myc)) then
								j:Destroy()
								flag("attach", "yapışan güç")
							end
						end
					end
				end
			end
		end

		if S.antifx or S.lowgfx then
			killScreenFx(Lighting)
			killScreenFx(workspace.CurrentCamera)
		end

		-- araç çarpışmasını geri yükle
		for p in pairs(carOff) do
			if not p.Parent then
				carOff[p] = nil
			elseif not myr
				or p.AssemblyLinearVelocity.Magnitude < CFG.carSpeed * 0.5
				or (p.Position - myr.Position).Magnitude > CFG.carRadius + 15 then
				p.CanCollide = true
				carOff[p] = nil
			end
		end

		-- FPS / ping
		local fps = 0
		if fpsT > 0 then fps = math.floor(fpsN / fpsT + 0.5) end
		fpsN, fpsT = 0, 0
		local ok, ping = pcall(function() return math.floor(lp:GetNetworkPing() * 1000) end)
		if not ok then ping = 0 end
		if main.Visible then
			statsLbl.Text = ("FPS %d · Ping %dms · Engellenen %d"):format(fps, ping, blocked)
		end

		-- ANTI-CRASH KALKANI
		if S.autoshield and os.clock() - startT > 25 then
			if fps > 0 and fps < CFG.shieldFps then lowCount = lowCount + 1 else lowCount = 0 end
			if lowCount >= 4 and os.clock() - lastShield > 30 then
				lastShield = os.clock()
				lowCount = 0
				if T.lowgfx and not S.lowgfx then T.lowgfx(true, true, true) end
				if T.antilag and not S.antilag then T.antilag(true, true, true) end
				if T.antisound and not S.antisound then T.antisound(true, true, true) end
				toast("Aşırı yük algılandı: performans kalkanı açıldı", "shield")
			end
		else
			lowCount = 0
		end

		task.wait(0.5)
	end
end)

task.spawn(function()
	while alive do
		task.wait(2)
		flush()
	end
end)

------------------------------------------------------------
-- GÖRSELLER (arka planda iner, gelince uygulanır)
------------------------------------------------------------
local introLogo, logoUrl
local function loadInto(key, apply)
	task.spawn(function()
		local u = assetUrl(key)
		if u and alive then
			local ok, err = pcall(apply, u)
			if not ok then warn("[XAnti] görsel: " .. tostring(err)) end
		end
	end)
end
loadInto("logo", function(u)
	logoUrl = u
	logo.Image = u
	miniLogo.Image = u
	orbFallback.Visible = false
	miniFallback.Visible = false
	if introLogo then introLogo.Image = u end
end)
loadInto("bg", function(u) bgImg.Image = u end)
loadInto("btn", function(u)
	btnImage = u
	for _, it in ipairs(items) do it.bg.Image = u end
end)

------------------------------------------------------------
-- AÇILIŞ VİDEOSU
------------------------------------------------------------
local introDone = false
local intro, video
local function finishIntro()
	if introDone then return end
	introDone = true
	if intro then
		local i = intro
		intro = nil
		pcall(function() video:Pause() end)
		pcall(function() video.Visible = false end)
		tw(i, 0.35, { BackgroundTransparency = 1 })
		task.delay(0.4, function() pcall(function() i:Destroy() end) end)
	end
	if not alive then return end
	orb.Visible = true
	if state.open then
		menuOpen = false
		openMenu()
		task.delay(0.35, function()
			if alive then list.CanvasPosition = Vector2.new(0, tonumber(state.scroll) or 0) end
		end)
	end
	if not state.seen then
		state.seen = true
		mark()
		toast("X Anti Menü hazır. Topa dokun, menü açılır", "ready")
	end
end

if S.intro and canAssets then
	intro = new("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.black, BorderSizePixel = 0, Active = true,
		ZIndex = 200, Parent = gui,
	})
	video = new("VideoFrame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1, Looped = false, Volume = 0.6, Visible = true, ZIndex = 201, Parent = intro,
	})
	new("UIAspectRatioConstraint", {
		AspectRatio = 720 / 576, AspectType = Enum.AspectType.FitWithinMaxSize, DominantAxis = Enum.DominantAxis.Width,
		Parent = video,
	})
	introLogo = new("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.45), Size = UDim2.fromOffset(110, 110),
		BackgroundTransparency = 1, Image = "", ZIndex = 202, Parent = intro,
	})
	new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = introLogo })
	if logoUrl then introLogo.Image = logoUrl end
	local loadLbl = new("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.45, 70), Size = UDim2.fromOffset(300, 24),
		BackgroundTransparency = 1, Text = "X Anti Menü yükleniyor...", TextColor3 = C.dim,
		Font = Enum.Font.GothamMedium, TextSize = 14, ZIndex = 202, Parent = intro,
	})
	local skip = new("TextButton", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16), Size = UDim2.fromOffset(84, 34),
		BackgroundColor3 = C.panel2, Text = "Geç ▸", TextColor3 = C.text, Font = Enum.Font.GothamBold,
		TextSize = 14, ZIndex = 210, Parent = intro,
	})
	new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = skip })
	bind(skip.Activated, finishIntro)
	bind(video.Ended, finishIntro)

	task.spawn(function()
		local url = assetUrl("intro")
		if not url or introDone or not alive then finishIntro() return end
		video.Video = url
		local t0 = os.clock()
		while not video.IsLoaded and os.clock() - t0 < 8 and not introDone and alive do task.wait(0.1) end
		if introDone or not alive then return end
		if not video.IsLoaded then finishIntro() return end
		introLogo.Visible = false
		loadLbl.Visible = false
		video.Visible = true
		video:Play()
		task.delay(math.max(video.TimeLength, 1) + 1.5, finishIntro)
	end)
	-- ne olursa olsun 25 sn sonra kapat (takılma koruması)
	task.delay(25, finishIntro)
else
	task.defer(finishIntro)
end

------------------------------------------------------------
-- TEMİZLİK
------------------------------------------------------------
local API = {}
function API.destroy()
	if not alive then return end
	alive = false
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	if spamConn then pcall(function() spamConn:Disconnect() end) end
	for _, c in pairs(pconn) do pcall(function() c:Disconnect() end) end
	for k in pairs(S) do if k ~= "notifs" and k ~= "intro" then S[k] = false end end
	pcall(restoreSpam) pcall(restoreCol) pcall(restoreCars) pcall(restoreDev) pcall(restoreFx) pcall(restoreSnd) pcall(restoreScr)
	pcall(lowGfx, false)
	local h = hum()
	if h then applyStates(h) end
	flush()
	pcall(function() gui:Destroy() end)
	if type(shared) == "table" and shared.XAntiMenu == API then shared.XAntiMenu = nil end
end
if type(shared) == "table" then shared.XAntiMenu = API end
