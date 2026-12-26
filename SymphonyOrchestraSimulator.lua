--[[=========================================================
  Orchestra AutoPlay v0.1 | R_kurd99 | Symphony Orchestra Simulator

  يعتمد على ما أظهره الفحص:
   - النوتات عناصر Frame اسمها "Note" داخل OrchestraGui.Highway
     (المُعاد استخدامها لها Attribute: Pooled=true وهي مركونة)
   - الهولد = عنصر "Tail" يمتد للأعلى من رأس النوتة
   - خط الضرب = HitLine
   - الأعمدة Lane1..Lane4 ومفاتيحها (حسب الفحص): D F J K
  الضغط يتم عبر VirtualInputManager (أحداث لوحة مفاتيح) فتمر على نفس
  ربط ContextActionService الذي تستعمله اللعبة.
  لا يرسل أي Remote ولا يلمس SubmitResult: النتيجة تحسبها اللعبة بنفسها.
=========================================================]]

local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local env = (typeof(getgenv) == "function" and getgenv()) or _G
if env.__OrchAutoKill then pcall(env.__OrchAutoKill) end

local S = {
	on = false, offMs = 0, jitter = 0, speed = 300, count = 0,
	held = {}, st = setmetatable({}, { __mode = "k" }),
}
local KEYS = { Enum.KeyCode.D, Enum.KeyCode.F, Enum.KeyCode.J, Enum.KeyCode.K }
local JITTERS = { 0, 15, 30 }
local jIdx = 1

local VIM = nil
do
	local ok, v = pcall(function() return game:GetService("VirtualInputManager") end)
	if ok then VIM = v end
end

local function press(lane, down)
	if not VIM then return end
	pcall(function() VIM:SendKeyEvent(down, KEYS[lane], false, game) end)
end

local function releaseAll()
	for lane = 1, 4 do
		if S.held[lane] then press(lane, false) S.held[lane] = nil end
	end
end

-- إذا كان نص Receptor.Key حرفاً واحداً (على الكمبيوتر) نستعمله بدل الافتراضي
local function learnKeys(hw)
	for i = 1, 4 do
		local ln = hw and hw:FindFirstChild("Lane" .. i)
		local rc = ln and ln:FindFirstChild("Receptor")
		local kl = rc and rc:FindFirstChild("Key")
		if kl and kl:IsA("TextLabel") and #kl.Text == 1 and kl.Text:match("%a") then
			local ok, kc = pcall(function() return Enum.KeyCode[kl.Text:upper()] end)
			if ok and kc then KEYS[i] = kc end
		end
	end
end

--------------------------------------------------------------
-- الحلقة الرئيسية
--------------------------------------------------------------
local hwCache = nil
local function getHW()
	if hwCache and hwCache.Parent then return hwCache end
	local pg = LP:FindFirstChildOfClass("PlayerGui")
	local og = pg and pg:FindFirstChild("OrchestraGui")
	hwCache = og and og:FindFirstChild("Highway") or nil
	return hwCache
end

local lastT = os.clock()
local conn = RS.Heartbeat:Connect(function()
	local now = os.clock()
	local dt = math.min(now - lastT, 0.1)
	lastT = now
	if not S.on then return end
	local hw = getHW()
	if not hw then return end

	local hl = hw:FindFirstChild("HitLine")
	if not hl then return end
	local hitY = hl.AbsolutePosition.Y + hl.AbsoluteSize.Y / 2

	local centers = {}
	for i = 1, 4 do
		local ln = hw:FindFirstChild("Lane" .. i)
		centers[i] = ln and (ln.AbsolutePosition.X + ln.AbsoluteSize.X / 2) or nil
	end
	local function laneOf(cx)
		local best, bd = nil, nil
		for i = 1, 4 do
			if centers[i] then
				local d = math.abs(cx - centers[i])
				if not bd or d < bd then best, bd = i, d end
			end
		end
		if best and bd < 80 then return best end
		return nil
	end

	local notes, tails = {}, {}
	for _, c in ipairs(hw:GetChildren()) do
		if c:IsA("Frame") and c:GetAttribute("Pooled") ~= true then
			if c.Name == "Note" then
				notes[#notes + 1] = c
			elseif c.Name == "Tail" and c.AbsoluteSize.Y > 4 then
				tails[#tails + 1] = c
			end
		end
	end

	local baseLead = S.offMs / 1000 + dt * 0.5

	-- 1) إنهاء الهولدات
	for lane = 1, 4 do
		local h = S.held[lane]
		if h then
			local t = h.tail
			local gone = (not t.Parent) or t:GetAttribute("Pooled") == true or t.AbsoluteSize.Y <= 4
			if gone or (t.AbsolutePosition.Y + S.speed * baseLead >= hitY) or (now - h.t > 12) then
				press(lane, false)
				S.held[lane] = nil
			end
		end
	end

	-- 2) النوتات
	for _, n in ipairs(notes) do
		local cy = n.AbsolutePosition.Y + n.AbsoluteSize.Y / 2
		local s = S.st[n]
		if not s then
			s = { pressed = false, jit = (math.random() * 2 - 1) * S.jitter / 1000 }
			S.st[n] = s
		end
		if s.pressed then
			if cy < hitY - 120 then S.st[n] = nil end -- أعيد استخدام العنصر لنوتة جديدة
		else
			if s.pY and now > s.pT then
				local v = (cy - s.pY) / (now - s.pT)
				if v > 80 and v < 3000 then S.speed = S.speed * 0.9 + v * 0.1 end
			end
			s.pY, s.pT = cy, now
			if cy + S.speed * (baseLead + s.jit) >= hitY then
				s.pressed = true
				if cy <= hitY + 45 then -- أبعد من هذا = فاتت، لا نضغط متأخراً
					local lane = laneOf(n.AbsolutePosition.X + n.AbsoluteSize.X / 2)
					if lane then
						local tail = nil
						for _, t in ipairs(tails) do
							local tl = laneOf(t.AbsolutePosition.X + t.AbsoluteSize.X / 2)
							local bottom = t.AbsolutePosition.Y + t.AbsoluteSize.Y
							if tl == lane and math.abs(bottom - cy) < 35 then tail = t break end
						end
						if S.held[lane] then press(lane, false) S.held[lane] = nil end
						press(lane, true)
						S.count = S.count + 1
						if tail then
							S.held[lane] = { tail = tail, t = now }
						else
							task.delay(0.035, function() press(lane, false) end)
						end
					end
				end
			end
		end
	end
end)

--------------------------------------------------------------
-- الواجهة
--------------------------------------------------------------
local host
if typeof(gethui) == "function" then
	local okH, h = pcall(gethui)
	if okH then host = h end
end
host = host or LP:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "ORCHAUTO_R_kurd99"
gui.ResetOnSpawn = false
gui.DisplayOrder = 9999
gui.Parent = host

local fr = Instance.new("Frame")
fr.Size = UDim2.fromOffset(250, 204)
fr.Position = UDim2.new(1, -262, 0, 60)
fr.BackgroundColor3 = Color3.fromRGB(22, 22, 26)
fr.BorderSizePixel = 0
fr.Active = true
fr.Parent = gui
Instance.new("UICorner", fr).CornerRadius = UDim.new(0, 10)

local hd = Instance.new("TextLabel")
hd.Size = UDim2.new(1, -34, 0, 24)
hd.Position = UDim2.fromOffset(8, 0)
hd.BackgroundTransparency = 1
hd.Text = "Orchestra AutoPlay v0.1 | R_kurd99"
hd.TextColor3 = Color3.fromRGB(120, 220, 120)
hd.Font = Enum.Font.GothamBold
hd.TextSize = 11
hd.TextXAlignment = Enum.TextXAlignment.Left
hd.Active = true
hd.Parent = fr

local info = Instance.new("TextLabel")
info.Size = UDim2.fromOffset(234, 44)
info.Position = UDim2.fromOffset(8, 28)
info.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
info.BorderSizePixel = 0
info.TextColor3 = Color3.fromRGB(160, 200, 255)
info.Font = Enum.Font.Code
info.TextSize = 11
info.TextXAlignment = Enum.TextXAlignment.Left
info.TextYAlignment = Enum.TextYAlignment.Top
info.TextWrapped = true
info.Text = ""
info.Parent = fr
Instance.new("UICorner", info).CornerRadius = UDim.new(0, 6)

local function mkb(x, y, w, txt, col, cb)
	local b = Instance.new("TextButton")
	b.Position = UDim2.fromOffset(x, y)
	b.Size = UDim2.fromOffset(w, 28)
	b.BackgroundColor3 = col
	b.BorderSizePixel = 0
	b.Text = txt
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 12
	b.Parent = fr
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
	b.MouseButton1Click:Connect(function() cb(b) end)
	return b
end

local function refreshInfo()
	info.Text = ("%s | ضربات: %d | سرعة: %d px/s\nOffset: %+dms (+ = أبكر) | Jitter: %dms%s"):format(
		S.on and "ON" or "OFF", S.count, math.floor(S.speed), S.offMs, S.jitter,
		VIM and "" or "\n!! VirtualInputManager غير متاح")
end

mkb(8, 76, 234, "AutoPlay: OFF", Color3.fromRGB(46, 50, 64), function(b)
	S.on = not S.on
	b.Text = "AutoPlay: " .. (S.on and "ON" or "OFF")
	b.BackgroundColor3 = S.on and Color3.fromRGB(35, 120, 70) or Color3.fromRGB(46, 50, 64)
	if S.on then learnKeys(getHW()) else releaseAll() end
	refreshInfo()
end)

mkb(8, 108, 70, "Offset -5", Color3.fromRGB(58, 84, 128), function() S.offMs = S.offMs - 5 refreshInfo() end)
mkb(84, 108, 70, "Offset +5", Color3.fromRGB(58, 84, 128), function() S.offMs = S.offMs + 5 refreshInfo() end)
mkb(160, 108, 82, "Jitter", Color3.fromRGB(100, 70, 150), function()
	jIdx = jIdx % #JITTERS + 1
	S.jitter = JITTERS[jIdx]
	refreshInfo()
end)

for i = 1, 4 do
	mkb(8 + (i - 1) * 59, 142, 55, "Test " .. i, Color3.fromRGB(90, 110, 60), function()
		learnKeys(getHW())
		press(i, true)
		task.delay(0.08, function() press(i, false) end)
	end)
end

local uconns = {}

local function kill()
	S.on = false
	releaseAll()
	for _, c in ipairs(uconns) do pcall(function() c:Disconnect() end) end
	pcall(function() conn:Disconnect() end)
	pcall(function() gui:Destroy() end)
	if env.__OrchAutoKill == kill then env.__OrchAutoKill = nil end
end
env.__OrchAutoKill = kill

mkb(8, 168, 234, "إغلاق", Color3.fromRGB(150, 50, 50), function() kill() end)

-- سحب النافذة
do
	local dragging, dStart, fStart = false, nil, nil
	hd.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, dStart, fStart = true, i.Position, fr.Position
		end
	end)
	uconns[#uconns + 1] = UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - dStart
			fr.Position = UDim2.new(fStart.X.Scale, fStart.X.Offset + d.X, fStart.Y.Scale, fStart.Y.Offset + d.Y)
		end
	end)
	uconns[#uconns + 1] = UIS.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

task.spawn(function()
	while gui.Parent do
		refreshInfo()
		task.wait(0.3)
	end
end)
refreshInfo()
print("[OrchAutoPlay] v0.1 ready | R_kurd99")
