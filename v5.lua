-- blockwars_android_v5_FINAL.lua
-- Gabungan: v3 FULLFIX (360, Wall, ESP, Silent, Aimbot) + No Recoil + Tracer + Hitbox.

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local Workspace        = game:GetService("Workspace")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local Camera           = Workspace.CurrentCamera
local LocalPlayer      = Players.LocalPlayer

local parentGui = LocalPlayer:WaitForChild("PlayerGui")
local oldGui = parentGui:FindFirstChild("BW_Android_v5")
if oldGui then oldGui:Destroy() end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "BW_Android_v5"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.DisplayOrder = 99999
ScreenGui.Parent = parentGui

local HAS_HOOK = (type(hookmetamethod) == "function") and (type(getrawmetatable) == "function") and (type(checkcaller) == "function")
local IS_MOBILE = UserInputService.TouchEnabled and not UserInputService.MouseEnabled

-- ==== CONFIG ====
local CONFIG = {
    silentAim          = HAS_HOOK,
    silentAimFOV       = IS_MOBILE and 120 or 150,
    aimbot             = true,
    aimbotFOV          = IS_MOBILE and 80 or 100,
    aimbotSmooth       = 0.20,
    aimPart            = "Head",
    autoEngage         = false,
    engageSmooth       = 0.35,
    engageMaxRange     = 250,
    engageAutoFire     = true,
    engageFireDelay    = 0.12,
    engageFaceChar     = true,
    engageLockDuration = 1.2,
    engageWallCheck    = true,
    esp                = true,
    espBox             = true,
    espName            = true,
    espHealth          = true,
    espTracer          = true,
    teamCheck          = true,
    noRecoil           = true,
    hitboxExpander     = false,
    hitboxSize         = 2.5,
}

-- ==== HELPERS & WALL CHECK ====
local function getCharParts(plr)
    local char = plr.Character
    if not char then return nil end
    local hrp  = char:FindFirstChild("HumanoidRootPart")
    local head = char:FindFirstChild("Head")
    local hum  = char:FindFirstChildOfClass("Humanoid")
    if not hrp or not head or not hum or hum.Health <= 0 then return nil end
    return hrp, head, hum
end

local function isTeammate(plr)
    if not CONFIG.teamCheck then return false end
    if not plr.Team or not LocalPlayer.Team then return false end
    return plr.Team == LocalPlayer.Team
end

local function worldToScreen(pos)
    local sp, onScreen = Camera:WorldToViewportPoint(pos)
    if not onScreen or sp.Z <= 0 then return nil end
    return Vector2.new(sp.X, sp.Y)
end

local function getAimPart(plr)
    local char = plr.Character
    if not char then return nil end
    return char:FindFirstChild(CONFIG.aimPart)
end

local losCache = {}
local function hasLineOfSightCached(plr, now)
    local c = losCache[plr]
    if c and (now - c.t) < 0.08 then return c.v end
    local myChar = LocalPlayer.Character
    local targetChar = plr.Character
    local v = false
    if myChar and targetChar then
        local targetPart = targetChar:FindFirstChild(CONFIG.aimPart) or targetChar:FindFirstChild("Head")
        if targetPart then
            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = {myChar, targetChar, Camera}
            params.IgnoreWater = true
            local camPos = Camera.CFrame.Position
            local dir = targetPart.Position - camPos
            local result = Workspace:Raycast(camPos, dir, params)
            v = (result == nil)
        end
    end
    losCache[plr] = {v = v, t = now}
    return v
end

-- ==== FITUR: NO RECOIL ====
local cameraRot = Camera.CFrame.Rotation
Camera:GetPropertyChangedSignal("CFrame"):Connect(function()
    if CONFIG.noRecoil then
        local diff = (Camera.CFrame.Rotation * cameraRot:Inverse()).LookVector
        if math.abs(diff.Y) > 0.05 or math.abs(diff.X) > 0.05 then
            Camera.CFrame = CFrame.new(Camera.CFrame.Position) * cameraRot
        else
            cameraRot = Camera.CFrame.Rotation
        end
    else
        cameraRot = Camera.CFrame.Rotation
    end
end)

-- ==== FITUR: HITBOX EXPANDER ====
local function applyHitbox(plr)
    if not CONFIG.hitboxExpander then return end
    local char = plr.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    
    local old = char:FindFirstChild("ExpandedHitbox")
    if old then old:Destroy() end

    local box = Instance.new("Part")
    box.Name = "ExpandedHitbox"
    box.Size = hrp.Size * CONFIG.hitboxSize
    box.Transparency = 1
    box.CanCollide = false
    box.Massless = true
    box.Parent = char
    
    local weld = Instance.new("WeldConstraint")
    weld.Part0 = hrp
    weld.Part1 = box
    weld.Parent = box
end

local function removeHitbox(plr)
    local char = plr.Character
    if char then
        local old = char:FindFirstChild("ExpandedHitbox")
        if old then old:Destroy() end
    end
end

local function updateAllHitboxes()
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and not isTeammate(plr) then
            if CONFIG.hitboxExpander then
                local char = plr.Character
                if char and not char:FindFirstChild("ExpandedHitbox") then applyHitbox(plr) end
            else
                removeHitbox(plr)
            end
        end
    end
end

-- ==== CORE LOGIC (360, Fire) ====
local engage = { active = false, target = nil, targetUntil = 0, lastFire = 0 }

local function fireActiveTool()
    local char = LocalPlayer.Character
    if not char then return end
    local tool = char:FindFirstChildOfClass("Tool")
    if not tool then return end
    local activate = tool:FindFirstChild("Activate")
    if activate and activate:IsA("RemoteEvent") then pcall(function() activate:FireServer() end); return end
    local remote = tool:FindFirstChild("Fire")
    if remote and remote:IsA("RemoteEvent") then pcall(function() remote:FireServer() end); return end
    pcall(function() tool:Activate() end)
end

local function findEngageTarget()
    local char = LocalPlayer.Character
    if not char then return nil end
    local myHRP = char:FindFirstChild("HumanoidRootPart")
    if not myHRP then return nil end
    local now = tick()
    local best, bestScore = nil, math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr == LocalPlayer or isTeammate(plr) then continue end
        local hrp, head = getCharParts(plr)
        if not hrp or not head then continue end
        local dist = (myHRP.Position - hrp.Position).Magnitude
        if dist > CONFIG.engageMaxRange then continue end
        if CONFIG.engageWallCheck and not hasLineOfSightCached(plr, now) then continue end
        if dist < bestScore then best, bestScore = plr, dist end
    end
    return best
end

local function turnToTarget(plr, dt)
    local char = LocalPlayer.Character
    if not char then return end
    local myHRP = char:FindFirstChild("HumanoidRootPart")
    if not myHRP then return end
    local ap = getAimPart(plr) or (plr.Character and plr.Character:FindFirstChild("Head"))
    if not ap then return end
    local camPos = Camera.CFrame.Position
    local targetCF = CFrame.new(camPos, ap.Position)
    local a = 1 - math.exp(-dt / math.max(CONFIG.engageSmooth, 0.001))
    Camera.CFrame = Camera.CFrame:Lerp(targetCF, a)
    if CONFIG.engageFaceChar then
        local look = CFrame.new(myHRP.Position, Vector3.new(ap.Position.X, myHRP.Position.Y, ap.Position.Z))
        myHRP.CFrame = myHRP.CFrame:Lerp(look, a)
    end
end

local function updateAutoEngage(dt)
    if not CONFIG.autoEngage then engage.active = false; engage.target = nil; return end
    local now = tick()
    if engage.target and now < engage.targetUntil then
        local hrp, head = getCharParts(engage.target)
        if not hrp or not head then engage.target = nil
        elseif CONFIG.engageWallCheck and not hasLineOfSightCached(engage.target, now) then engage.target = nil end
    else
        engage.target = nil
    end
    if not engage.target then
        local t = findEngageTarget()
        if t then engage.target = t; engage.targetUntil = now + CONFIG.engageLockDuration end
    end
    if not engage.target then engage.active = false; return end
    engage.active = true
    turnToTarget(engage.target, dt)
    if CONFIG.engageAutoFire then
        local canFire = true
        if CONFIG.engageWallCheck then canFire = hasLineOfSightCached(engage.target, now) end
        if canFire and (now - engage.lastFire) >= CONFIG.engageFireDelay then
            engage.lastFire = now
            fireActiveTool()
        end
    end
end

-- ==== GUI ====
local PANEL_W, PANEL_H = 380, 45
local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.Position = UDim2.new(0.5, -PANEL_W/2, 0, 15)
panel.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
panel.BackgroundTransparency = 0.05
panel.BorderSizePixel = 0
panel.ClipsDescendants = true
panel.Active = true
panel.Draggable = true
panel.Parent = ScreenGui
local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0, 10); pc.Parent = panel
local pstroke = Instance.new("UIStroke"); pstroke.Color = Color3.fromRGB(0, 255, 180); pstroke.Thickness = 2; pstroke.Parent = panel

local header = Instance.new("TextButton")
header.Size = UDim2.fromOffset(60, PANEL_H)
header.BackgroundColor3 = Color3.fromRGB(0, 255, 180)
header.BorderSizePixel = 0
header.Text = "BUKA"
header.TextColor3 = Color3.fromRGB(0, 0, 0)
header.Font = Enum.Font.GothamBold
header.TextSize = 14
header.AutoButtonColor = false
header.Parent = panel
local hc = Instance.new("UICorner"); hc.CornerRadius = UDim.new(0, 10); hc.Parent = header

local body = Instance.new("ScrollingFrame")
body.Size = UDim2.new(1, -60, 1, 0)
body.Position = UDim2.fromOffset(60, 0)
body.BackgroundTransparency = 1; body.BorderSizePixel = 0
body.ScrollBarThickness = 3; body.ScrollBarImageColor3 = Color3.fromRGB(0, 255, 180)
body.CanvasSize = UDim2.new(0, 0, 1, 0)
body.AutomaticCanvasSize = Enum.AutomaticSize.X
body.ScrollingDirection = Enum.ScrollingDirection.X
body.Visible = false
body.Parent = panel

local bl = Instance.new("UIListLayout")
bl.Padding = UDim.new(0, 8)
bl.FillDirection = Enum.FillDirection.Horizontal
bl.VerticalAlignment = Enum.VerticalAlignment.Center
bl.Parent = body

local bp = Instance.new("UIPadding")
bp.PaddingLeft = UDim.new(0, 10); bp.PaddingRight = UDim.new(0, 10)
bp.Parent = body

local isOpen = false
header.MouseButton1Click:Connect(function()
    isOpen = not isOpen
    body.Visible = isOpen
    header.Text = isOpen and "TUTUP" or "BUKA"
    local targetW = isOpen and math.min(PANEL_W + 250, 650) or PANEL_W
    TweenService:Create(panel, TweenInfo.new(0.25, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {Size = UDim2.fromOffset(targetW, PANEL_H)}):Play()
end)

local function makeToggle(text, getter, setter, order, color)
    local c = color or Color3.fromRGB(0, 255, 180)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(110, 32); btn.BackgroundColor3 = Color3.fromRGB(45, 48, 58)
    btn.BorderSizePixel = 0; btn.Text = ""; btn.LayoutOrder = order; btn.Parent = body
    local ic = Instance.new("UICorner"); ic.CornerRadius = UDim.new(0, 6); ic.Parent = btn
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -40, 1, 0); lbl.Position = UDim2.fromOffset(8, 0)
    lbl.BackgroundTransparency = 1; lbl.Text = text; lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    lbl.Font = Enum.Font.GothamMedium; lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.Parent = btn
    local ind = Instance.new("Frame")
    ind.Size = UDim2.fromOffset(24, 12); ind.Position = UDim2.new(1, -32, 0.5, -6)
    ind.BackgroundColor3 = getter() and c or Color3.fromRGB(80, 80, 80); ind.BorderSizePixel = 0; ind.Parent = btn
    local indc = Instance.new("UICorner"); indc.CornerRadius = UDim.new(1, 0); indc.Parent = ind
    local dot = Instance.new("Frame")
    dot.Size = UDim2.fromOffset(8, 8)
    dot.Position = getter() and UDim2.new(1, -10, 0.5, -4) or UDim2.new(0, 2, 0.5, -4)
    dot.BackgroundColor3 = Color3.new(1, 1, 1); dot.BorderSizePixel = 0; dot.Parent = ind
    local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(1, 0); dc.Parent = dot
    btn.MouseButton1Click:Connect(function()
        setter(not getter())
        local on = getter()
        ind.BackgroundColor3 = on and c or Color3.fromRGB(80, 80, 80)
        dot.Position = on and UDim2.new(1, -10, 0.5, -4) or UDim2.new(0, 2, 0.5, -4)
        if text == "📦 Hitbox" then updateAllHitboxes() end
    end)
end

local function makeSlider(text, minV, maxV, getter, setter, order)
    local c = Instance.new("Frame")
    c.Size = UDim2.fromOffset(130, 32); c.BackgroundColor3 = Color3.fromRGB(45, 48, 58)
    c.BorderSizePixel = 0; c.LayoutOrder = order; c.Parent = body
    local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0, 6); cc.Parent = c
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -12, 0, 16); lbl.Position = UDim2.fromOffset(8, 0)
    lbl.BackgroundTransparency = 1; lbl.Text = text; lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    lbl.Font = Enum.Font.GothamMedium; lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.Parent = c
    local vl = Instance.new("TextLabel")
    vl.Size = UDim2.fromOffset(40, 16); vl.Position = UDim2.new(1, -48, 0, 0)
    vl.BackgroundTransparency = 1; vl.Text = tostring(getter()); vl.TextColor3 = Color3.fromRGB(0, 255, 180)
    vl.Font = Enum.Font.GothamBold; vl.TextSize = 11
    vl.TextXAlignment = Enum.TextXAlignment.Right; vl.Parent = c
    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(1, -16, 0, 6); bar.Position = UDim2.new(0, 8, 1, -10)
    bar.BackgroundColor3 = Color3.fromRGB(60, 62, 72); bar.BorderSizePixel = 0; bar.Parent = c
    local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(1, 0); bc.Parent = bar
    local fill = Instance.new("Frame")
    fill.Size = UDim2.new((getter() - minV) / (maxV - minV), 0, 1, 0)
    fill.BackgroundColor3 = Color3.fromRGB(0, 255, 180); fill.BorderSizePixel = 0; fill.Parent = bar
    local fc = Instance.new("UICorner"); fc.CornerRadius = UDim.new(1, 0); fc.Parent = fill
    local thumb = Instance.new("Frame")
    thumb.Size = UDim2.fromOffset(12, 12); thumb.AnchorPoint = Vector2.new(0.5, 0.5)
    thumb.Position = UDim2.new((getter() - minV) / (maxV - minV), 0, 0.5, 0)
    thumb.BackgroundColor3 = Color3.new(1, 1, 1); thumb.BorderSizePixel = 0; thumb.Parent = bar
    local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(1, 0); tc.Parent = thumb
    local drag = false
    local function upd(x)
        local aX = bar.AbsolutePosition.X; local aW = bar.AbsoluteSize.X
        local r = math.clamp((x - aX) / aW, 0, 1)
        local v = math.floor(minV + r * (maxV - minV) + 0.5)
        setter(v); vl.Text = tostring(v)
        fill.Size = UDim2.new(r, 0, 1, 0); thumb.Position = UDim2.new(r, 0, 0.5, 0)
    end
    bar.InputBegan:Connect(function(i) if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then drag = true; upd(i.Position.X) end end)
    UserInputService.InputChanged:Connect(function(i) if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then upd(i.Position.X) end end)
    UserInputService.InputEnded:Connect(function(i) if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then drag = false end end)
end

makeToggle("⚡ 360 Auto",    function() return CONFIG.autoEngage     end, function(v) CONFIG.autoEngage = v     end, 1, Color3.fromRGB(255, 90, 90))
makeToggle("⚡ Wall Check",  function() return CONFIG.engageWallCheck end, function(v) CONFIG.engageWallCheck = v end, 2, Color3.fromRGB(255, 90, 90))
makeSlider("Range", 30, 500, function() return CONFIG.engageMaxRange end, function(v) CONFIG.engageMaxRange = v end, 3)
makeSlider("Delay", 50, 500, function() return math.floor(CONFIG.engageFireDelay * 1000) end, function(v) CONFIG.engageFireDelay = v / 1000 end, 4)
makeToggle("Silent Aim",    function() return CONFIG.silentAim  end, function(v) CONFIG.silentAim = v  end, 5)
makeToggle("Aimbot",        function() return CONFIG.aimbot     end, function(v) CONFIG.aimbot = v     end, 6)
makeToggle("ESP Box",       function() return CONFIG.espBox     end, function(v) CONFIG.espBox = v     end, 7)
makeToggle("ESP Name",      function() return CONFIG.espName    end, function(v) CONFIG.espName = v    end, 8)
makeToggle("ESP HP",        function() return CONFIG.espHealth  end, function(v) CONFIG.espHealth = v  end, 9)
makeToggle("👁️ Tracer",     function() return CONFIG.espTracer  end, function(v) CONFIG.espTracer = v  end, 10)
makeToggle("🔫 No Recoil",  function() return CONFIG.noRecoil   end, function(v) CONFIG.noRecoil = v   end, 11)
makeToggle("📦 Hitbox",     function() return CONFIG.hitboxExpander end, function(v) CONFIG.hitboxExpander = v end, 12, Color3.fromRGB(255, 160, 60))
makeToggle("Team Check",    function() return CONFIG.teamCheck  end, function(v) CONFIG.teamCheck = v  end, 13)

-- Trigger button
local triggerBtn = Instance.new("TextButton")
triggerBtn.Size = UDim2.fromOffset(64, 64)
triggerBtn.Position = UDim2.new(1, -78, 1, -150)
triggerBtn.BackgroundColor3 = Color3.fromRGB(0, 255, 180)
triggerBtn.BackgroundTransparency = 0.35
triggerBtn.BorderSizePixel = 0; triggerBtn.Text = "🎯"; triggerBtn.TextSize = 30
triggerBtn.AutoButtonColor = false; triggerBtn.Parent = ScreenGui
local tbc = Instance.new("UICorner"); tbc.CornerRadius = UDim.new(1, 0); tbc.Parent = triggerBtn
local tbs = Instance.new("UIStroke"); tbs.Color = Color3.fromRGB(0, 255, 180); tbs.Thickness = 2; tbs.Parent = triggerBtn

local holdingAim = false
triggerBtn.MouseButton1Down:Connect(function() holdingAim = true;  triggerBtn.BackgroundTransparency = 0.15 end)
triggerBtn.MouseButton1Up:Connect(function()   holdingAim = false; triggerBtn.BackgroundTransparency = 0.35 end)
triggerBtn.MouseLeave:Connect(function()       holdingAim = false; triggerBtn.BackgroundTransparency = 0.35 end)

-- ESP & Tracer Loop
local espCache = {}
local function createESP(plr)
    if plr == LocalPlayer or espCache[plr] then return end
    local box = Instance.new("Frame"); box.BackgroundTransparency = 1; box.BorderSizePixel = 0; box.Parent = ScreenGui
    local bs = Instance.new("UIStroke"); bs.Color = Color3.fromRGB(255, 60, 60); bs.Thickness = 1.2; bs.Parent = box
    local nm = Instance.new("TextLabel"); nm.BackgroundTransparency = 1; nm.TextColor3 = Color3.new(1,1,1)
    nm.TextStrokeTransparency = 0; nm.TextStrokeColor3 = Color3.new(0,0,0); nm.Font = Enum.Font.Code; nm.TextSize = 11; nm.Parent = ScreenGui
    local hpBG = Instance.new("Frame"); hpBG.BackgroundColor3 = Color3.new(0,0,0); hpBG.BorderSizePixel = 0; hpBG.Parent = ScreenGui
    local hpFill = Instance.new("Frame"); hpFill.BorderSizePixel = 0; hpFill.Parent = hpBG
    local tracer = Instance.new("Frame"); tracer.BackgroundColor3 = Color3.fromRGB(0, 255, 180); tracer.BorderSizePixel = 0; tracer.Parent = ScreenGui
    espCache[plr] = {box=box, name=nm, hpBG=hpBG, hpFill=hpFill, tracer=tracer}
end
local function removeESP(plr)
    local d = espCache[plr]; if not d then return end
    for _, v in pairs(d) do if v and v.Destroy then v:Destroy() end end
    espCache[plr] = nil
end

for _, plr in ipairs(Players:GetPlayers()) do createESP(plr) end
Players.PlayerAdded:Connect(createESP)
Players.PlayerRemoving:Connect(removeESP)

local function updateESP()
    local vs = Camera.ViewportSize
    local bottomCenter = Vector2.new(vs.X / 2, vs.Y)
    for plr, d in pairs(espCache) do
        local hrp, head, hum = getCharParts(plr)
        if not hrp or isTeammate(plr) then
            d.box.Visible=false; d.name.Visible=false; d.hpBG.Visible=false; d.tracer.Visible=false; continue
        end
        local hs = worldToScreen(head.Position + Vector3.new(0, 0.6, 0))
        local fs = worldToScreen(hrp.Position - Vector3.new(0, 3, 0))
        if not hs or not fs then
            d.box.Visible=false; d.name.Visible=false; d.hpBG.Visible=false; d.tracer.Visible=false; continue
        end
        local h = fs.Y - hs.Y; local w = h * 0.55; local x = hs.X - w/2; local y = hs.Y
        
        d.box.Visible = CONFIG.espBox
        d.box.Position = UDim2.fromOffset(x, y); d.box.Size = UDim2.fromOffset(w, h)
        
        d.name.Visible = CONFIG.espName
        d.name.Text = plr.Name
        d.name.Position = UDim2.fromOffset(x + w/2 - 60, y - 16); d.name.Size = UDim2.fromOffset(120, 14)
        
        local r = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
        d.hpBG.Visible = CONFIG.espHealth
        d.hpBG.Position = UDim2.fromOffset(x - 6, y); d.hpBG.Size = UDim2.fromOffset(3, h)
        d.hpFill.Position = UDim2.fromOffset(0, h * (1 - r)); d.hpFill.Size = UDim2.fromOffset(3, h * r)
        d.hpFill.BackgroundColor3 = Color3.fromRGB(255*(1-r), 255*r, 0)
        
        -- TRACER LOGIC
        d.tracer.Visible = CONFIG.espTracer
        if CONFIG.espTracer then
            local headPos = Vector2.new(hs.X, hs.Y)
            local diff = headPos - bottomCenter
            local length = diff.Magnitude
            local angle = math.deg(math.atan2(diff.Y, diff.X))
            d.tracer.Size = UDim2.fromOffset(length, 1)
            d.tracer.Position = UDim2.fromOffset(bottomCenter.X, bottomCenter.Y)
            d.tracer.Rotation = angle
        end
    end
end

local function findBestTarget(fovPx)
    local center = Camera.ViewportSize / 2
    local now = tick()
    local best, bestDist = nil, fovPx
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr == LocalPlayer or isTeammate(plr) then continue end
        local hrp, head = getCharParts(plr)
        if not hrp or not head then continue end
        if CONFIG.engageWallCheck and not hasLineOfSightCached(plr, now) then continue end
        local ap = getAimPart(plr) or head
        local scr = worldToScreen(ap.Position)
        if not scr then continue end
        local dd = (scr - center).Magnitude
        if dd < bestDist then best, bestDist = plr, dd end
    end
    return best
end

local function updateAimbot(dt)
    if not CONFIG.aimbot or not holdingAim then return end
    local t = findBestTarget(CONFIG.aimbotFOV)
    if not t then return end
    local ap = getAimPart(t); if not ap then return end
    local targetCF = CFrame.new(Camera.CFrame.Position, ap.Position)
    local alpha = 1 - math.exp(-dt / math.max(CONFIG.aimbotSmooth, 0.001))
    Camera.CFrame = Camera.CFrame:Lerp(targetCF, alpha)
end

if HAS_HOOK then
    local oldIndex
    oldIndex = hookmetamethod(game, "__index", function(self, key)
        if CONFIG.silentAim and not checkcaller() then
            if (self == LocalPlayer:GetMouse() or self == UserInputService) and (key == "Hit" or key == "Target" or key == "UnitRay") then
                local t = findBestTarget(CONFIG.silentAimFOV)
                if t then
                    local ap = getAimPart(t)
                    if ap then
                        if key == "Hit" then return CFrame.new(ap.Position)
                        elseif key == "Target" then return ap
                        elseif key == "UnitRay" then
                            local o = Camera.CFrame.Position
                            local d = (ap.Position - o).Unit
                            return Ray.new(o, d * 1000)
                        end
                    end
                end
            end
        end
        return oldIndex(self, key)
    end)
end

LocalPlayer.CharacterAdded:Connect(function()
    task.wait(2); updateAllHitboxes()
end)
Players.PlayerAdded:Connect(function(plr)
    plr.CharacterAdded:Connect(function()
        task.wait(1.5)
        if CONFIG.hitboxExpander then applyHitbox(plr) end
    end)
end)

RunService.RenderStepped:Connect(function(dt)
    updateESP()
    updateAimbot(dt)
    updateAutoEngage(dt)
end)

print("✅ v5 FINAL LOADED! Fitur: 360, Wall, Silent, Aimbot, Tracer, Recoil, Hitbox.")
