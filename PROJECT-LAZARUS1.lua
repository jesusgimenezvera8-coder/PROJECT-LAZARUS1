if getgenv then
    if getgenv().PL_UNLOAD then pcall(getgenv().PL_UNLOAD) end
    getgenv().PL_LOADED = true
end

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")

local LP     = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local CFG = {
    Aim        = false,
    Esp        = false,
    NoRecoil   = true,
    InfAmmo    = true,
    AutoFire   = true,
    FOV        = 220,
    ScanRate   = 0.08,
    FireCD     = 0.07,
    MaxZombies = 24,
    Blue       = Color3.fromRGB(47, 107, 255),
    BlueSoft   = Color3.fromRGB(130, 175, 255),
    Dark       = Color3.fromRGB(11, 17, 30),
    Row        = Color3.fromRGB(24, 34, 54),
    RowOff     = Color3.fromRGB(40, 55, 82),
    Red        = Color3.fromRGB(255, 24, 24),
    RedSoft    = Color3.fromRGB(255, 90, 90),
}

Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    if Workspace.CurrentCamera then Camera = Workspace.CurrentCamera end
end)

local function new(class, props, children)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do o[k] = v end
    for _, c in ipairs(children or {}) do c.Parent = o end
    return o
end

local function zFolder()
    return Workspace:FindFirstChild("Baddies") or Workspace:FindFirstChild("Zombies")
end

local function headOf(model)
    return model:FindFirstChild("Head") or model:FindFirstChild("HeadBox")
end

local function alive(model)
    local hum = model:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end

--==================== CACHÉ DE ZOMBIS ====================
local zCache = {}

local function refreshZombies()
    local out = {}
    local folder = zFolder()
    if folder then
        for _, d in ipairs(folder:GetDescendants()) do
            if d:IsA("Model") and headOf(d) and alive(d) then
                table.insert(out, d)
            end
        end
    end
    zCache = out
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function canSee(model, pos)
    if not Camera then return false end
    local ignore = { model }
    if LP.Character then table.insert(ignore, LP.Character) end
    rayParams.FilterDescendantsInstances = ignore
    local dir = pos - Camera.CFrame.Position
    return Workspace:Raycast(Camera.CFrame.Position, dir, rayParams) == nil
end

--==================== ESP (SOLO ZOMBIS) ====================
local esp = {}

local function clearEsp(inst)
    local h = esp[inst]
    if h then pcall(function() h:Destroy() end) end
    esp[inst] = nil
end

local function makeEsp(model)
    if not model or not model.Parent or esp[model] then return end
    local h = Instance.new("Highlight")
    h.Name                = "PL_ESP"
    h.FillColor           = CFG.Red
    h.FillTransparency    = 0.3
    h.OutlineColor        = CFG.RedSoft
    h.OutlineTransparency = 0
    h.DepthMode           = Enum.HighlightDepthMode.AlwaysOnTop
    h.Adornee             = model
    h.Parent              = model
    esp[model] = h
end

local function espRefresh()
    if not CFG.Esp then
        for inst in pairs(esp) do clearEsp(inst) end
        return
    end

    for i = 1, math.min(#zCache, CFG.MaxZombies) do
        makeEsp(zCache[i])
    end

    for inst in pairs(esp) do
        if not inst.Parent then clearEsp(inst) end
    end
end

local function setEsp(on)
    CFG.Esp = on
    if not on then
        for inst in pairs(esp) do clearEsp(inst) end
    end
end

--==================== ARMAS ====================
local modCache = {}

local function weaponMods()
    local list = {}
    local containers = { LP:FindFirstChild("Backpack") }
    if LP.Character then table.insert(containers, LP.Character) end

    for _, c in ipairs(containers) do
        if c then
            for _, d in ipairs(c:GetDescendants()) do
                if d:IsA("ModuleScript") then
                    local m = modCache[d]
                    if m == nil then
                        local ok, res = pcall(require, d)
                        if ok and type(res) == "table"
                        and (res.Ammo ~= nil or res.ViewKick ~= nil or res.Spread ~= nil) then
                            m = res
                        else
                            m = false
                        end
                        modCache[d] = m
                    end
                    if m then table.insert(list, m) end
                end
            end
        end
    end
    return list
end

local function applyWeapons()
    for _, m in ipairs(weaponMods()) do
        if CFG.InfAmmo then
            if type(m.Ammo) == "number" and type(m.MagSize) == "number" then
                m.Ammo = m.MagSize
            end
            if type(m.Reserve) == "number" then m.Reserve = m.MaxReserve or 999 end
            if type(m.StoredAmmo) == "number" then m.StoredAmmo = 999 end
        end

        if CFG.NoRecoil then
            local vk = m.ViewKick
            if type(vk) == "table" then
                for _, axis in ipairs({ "Pitch", "Yaw" }) do
                    local a = vk[axis]
                    if type(a) == "table" then
                        if type(a.Min) == "number" then a.Min = 0 end
                        if type(a.Max) == "number" then a.Max = 0 end
                    end
                end
            end
            local sp = m.Spread
            if type(sp) == "table" then
                if type(sp.Min) == "number" then sp.Min = 0 end
                if type(sp.Max) == "number" then sp.Max = 0 end
            end
        end
    end
end

--==================== AIMBOT ====================
local target, lastScan, lastShot = nil, 0, 0

local function scan()
    target = nil
    if not Camera or #zCache == 0 then return end

    local vp     = Camera.ViewportSize
    local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    local cands  = {}

    for _, z in ipairs(zCache) do
        local head = headOf(z)
        if head then
            local sp, onScreen = Camera:WorldToViewportPoint(head.Position)
            if onScreen and sp.Z > 0 then
                local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                if d <= CFG.FOV then
                    table.insert(cands, { z = z, d = d, head = head })
                end
            end
        end
    end

    if #cands == 0 then return end
    table.sort(cands, function(a, b) return a.d < b.d end)

    for i = 1, math.min(#cands, 4) do
        local c = cands[i]
        if canSee(c.z, c.head.Position) then
            target = c.z
            return
        end
    end
end

local function shoot()
    local now = os.clock()
    if now - lastShot < CFG.FireCD then return end
    lastShot = now
    local char = LP.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then
        pcall(function() tool:Activate() end)
    else
        pcall(function() mouse1click() end)
    end
end

local function aimStep()
    if not CFG.Aim or not Camera then return end

    local now = os.clock()
    if now - lastScan >= CFG.ScanRate then
        lastScan = now
        scan()
    end
    if not target or not target.Parent then return end

    local head = headOf(target)
    if not head then return end

    local camCF = Camera.CFrame
    local delta = head.Position - camCF.Position
    if delta.Magnitude < 0.05 then return end

    Camera.CFrame = CFrame.lookAt(camCF.Position, head.Position, camCF.UpVector)

    if CFG.AutoFire then shoot() end
end

local function pitchOf(cf)
    return math.asin(math.clamp(cf.LookVector.Y, -1, 1))
end

local prevCam = nil

local function noRecoilStep()
    if not Camera then return end
    local cur = Camera.CFrame
    local prev = prevCam
    prevCam = cur
    if prev == nil then return end
    if CFG.Aim and target then return end

    local dp = pitchOf(cur) - pitchOf(prev)
    if dp > 0.02 and dp < 0.12 then
        local pitch, _, roll = prev:ToEulerAnglesYXZ()
        local _, yaw, _     = cur:ToEulerAnglesYXZ()
        Camera.CFrame = CFrame.new(cur.Position) * CFrame.fromEulerAnglesYXZ(pitch, yaw, roll)
    end
end

local function setAim(on)
    CFG.Aim = on
    pcall(function() RunService:UnbindFromRenderStep("PL_AIM") end)
    target = nil
    if on then
        RunService:BindToRenderStep("PL_AIM", Enum.RenderPriority.Camera.Value + 1, aimStep)
    end
end

local function setNoRecoil(on)
    CFG.NoRecoil = on
    prevCam = nil
    pcall(function() RunService:UnbindFromRenderStep("PL_NORECOIL") end)
    if on then
        RunService:BindToRenderStep("PL_NORECOIL", Enum.RenderPriority.Camera.Value + 2, noRecoilStep)
    end
end

--==================== UI ====================
local gui = new("ScreenGui", {
    Name = "PL_UI",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 999,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    Parent = LP:WaitForChild("PlayerGui"),
})

local ring = new("Frame", {
    Name = "FOV",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
    Size = UDim2.fromOffset(CFG.FOV * 2, CFG.FOV * 2),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Visible = false,
    Parent = gui,
}, {
    new("UICorner", { CornerRadius = UDim.new(1, 0) }),
    new("UIStroke", { Color = CFG.BlueSoft, Thickness = 1, Transparency = 0.5 }),
})

local main = new("Frame", {
    Name = "Menu",
    Position = UDim2.new(1, -178, 0, 100),
    Size = UDim2.fromOffset(166, 202),
    BackgroundColor3 = CFG.Dark,
    BorderSizePixel = 0,
    Parent = gui,
}, {
    new("UICorner", { CornerRadius = UDim.new(0, 9) }),
    new("UIStroke", { Color = CFG.Blue, Thickness = 1, Transparency = 0.3 }),
    new("UIGradient", {
        Rotation = 90,
        Color = ColorSequence.new(Color3.fromRGB(22, 40, 84), Color3.fromRGB(9, 14, 26)),
    }),
})

local bar = new("Frame", {
    Name = "Bar",
    Size = UDim2.new(1, 0, 0, 22),
    BackgroundTransparency = 1,
    Parent = main,
})

new("TextLabel", {
    Text = "PL",
    Font = Enum.Font.GothamBold,
    TextSize = 12,
    TextColor3 = CFG.BlueSoft,
    BackgroundTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    Position = UDim2.fromOffset(9, 0),
    Size = UDim2.new(1, -70, 1, 0),
    Parent = bar,
})

local btnMin = new("TextButton", {
    Text = "–",
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = Color3.fromRGB(215, 225, 245),
    BackgroundColor3 = CFG.RowOff,
    AutoButtonColor = false,
    Position = UDim2.new(1, -48, 0, 4),
    Size = UDim2.fromOffset(19, 14),
    Parent = bar,
}, { new("UICorner", { CornerRadius = UDim.new(0, 4) }) })

local btnClose = new("TextButton", {
    Text = "×",
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextColor3 = Color3.fromRGB(215, 225, 245),
    BackgroundColor3 = CFG.RowOff,
    AutoButtonColor = false,
    Position = UDim2.new(1, -25, 0, 4),
    Size = UDim2.fromOffset(19, 14),
    Parent = bar,
}, { new("UICorner", { CornerRadius = UDim.new(0, 4) }) })

local circle = new("TextButton", {
    Text = "PL",
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextColor3 = Color3.new(1, 1, 1),
    BackgroundColor3 = CFG.Blue,
    AutoButtonColor = false,
    Visible = false,
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, -14, 0, 104),
    Size = UDim2.fromOffset(40, 40),
    Parent = gui,
}, {
    new("UICorner", { CornerRadius = UDim.new(1, 0) }),
    new("UIStroke", { Color = CFG.BlueSoft, Thickness = 1.5 }),
})

local function makeRow(y, label, apply, startOn)
    local row = new("Frame", {
        Position = UDim2.fromOffset(8, y),
        Size = UDim2.new(1, -16, 0, 24),
        BackgroundColor3 = CFG.Row,
        BorderSizePixel = 0,
        Parent = main,
    }, { new("UICorner", { CornerRadius = UDim.new(0, 6) }) })

    new("TextLabel", {
        Text = label,
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextColor3 = Color3.fromRGB(228, 236, 250),
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(9, 0),
        Size = UDim2.new(1, -58, 1, 0),
        Parent = row,
    })

    local btn = new("TextButton", {
        Text = "OFF",
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextColor3 = Color3.fromRGB(200, 212, 232),
        BackgroundColor3 = CFG.RowOff,
        AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -5, 0.5, 0),
        Size = UDim2.fromOffset(38, 17),
        Parent = row,
    }, { new("UICorner", { CornerRadius = UDim.new(0, 5) }) })

    local state = false
    local function paint()
        btn.Text = state and "ON" or "OFF"
        btn.BackgroundColor3 = state and CFG.Blue or CFG.RowOff
        btn.TextColor3 = state and Color3.new(1, 1, 1) or Color3.fromRGB(200, 212, 232)
        row.BackgroundColor3 = state and Color3.fromRGB(30, 52, 100) or CFG.Row
    end

    btn.MouseButton1Click:Connect(function()
        state = not state
        paint()
        apply(state)
    end)

    local function set(v)
        state = v
        paint()
    end

    if startOn then set(true) end
    return set
end

makeRow(26, "Aimbot", function(v)
    setAim(v)
    ring.Visible = v
end)

makeRow(54, "ESP", function(v)
    setEsp(v)
end)

makeRow(82, "No recoil", function(v)
    setNoRecoil(v)
end, true)

makeRow(110, "Balas inf.", function(v)
    CFG.InfAmmo = v
end, true)

makeRow(138, "Auto fire", function(v)
    CFG.AutoFire = v
end, true)

-- Slider FOV
local sRow = new("Frame", {
    Position = UDim2.fromOffset(8, 166),
    Size = UDim2.new(1, -16, 0, 26),
    BackgroundColor3 = CFG.Row,
    BorderSizePixel = 0,
    Parent = main,
}, { new("UICorner", { CornerRadius = UDim.new(0, 6) }) })

new("TextLabel", {
    Text = "FOV",
    Font = Enum.Font.GothamMedium,
    TextSize = 11,
    TextColor3 = Color3.fromRGB(228, 236, 250),
    BackgroundTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    Position = UDim2.fromOffset(9, 0),
    Size = UDim2.fromOffset(34, 26),
    Parent = sRow,
})

local fovLabel = new("TextLabel", {
    Text = tostring(CFG.FOV),
    Font = Enum.Font.GothamBold,
    TextSize = 10,
    TextColor3 = CFG.BlueSoft,
    BackgroundTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Right,
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, -8, 0, 6),
    Size = UDim2.fromOffset(30, 14),
    Parent = sRow,
})

local track = new("Frame", {
    Position = UDim2.new(0, 46, 0.5, -2),
    Size = UDim2.new(1, -84, 0, 4),
    BackgroundColor3 = CFG.RowOff,
    BorderSizePixel = 0,
    Parent = sRow,
}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })

local knob = new("TextButton", {
    Text = "",
    BackgroundColor3 = CFG.Blue,
    AutoButtonColor = false,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Size = UDim2.fromOffset(13, 13),
    Parent = sRow,
}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })

local function paintFov()
    local rel = math.clamp((CFG.FOV - 40) / 360, 0, 1)
    knob.Position = UDim2.new(0, 46, 0.5, 0) + UDim2.fromOffset((track.AbsoluteSize.X) * rel, 0)
    fovLabel.Text = tostring(CFG.FOV)
    ring.Size = UDim2.fromOffset(CFG.FOV * 2, CFG.FOV * 2)
end

task.defer(paintFov)

-- Drag del menú
do
    local dragging, startPos, startFrame
    bar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging   = true
            startPos   = input.Position
            startFrame = main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch then
            local d = input.Position - startPos
            main.Position = UDim2.new(
                startFrame.X.Scale, startFrame.X.Offset + d.X,
                startFrame.Y.Scale, startFrame.Y.Offset + d.Y
            )
        end
    end)
end

-- Drag del slider
do
    local draggingFov = false
    knob.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            draggingFov = true
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            draggingFov = false
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if not draggingFov then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local rel = (input.Position.X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)
        CFG.FOV = math.floor(40 + math.clamp(rel, 0, 1) * 360)
        paintFov()
    end)
end

btnMin.MouseButton1Click:Connect(function()
    main.Visible = false
    circle.Visible = true
end)

circle.MouseButton1Click:Connect(function()
    circle.Visible = false
    main.Visible = true
end)

--==================== LOOPS ====================
setNoRecoil(true)

local running = true

task.spawn(function()
    while running do
        pcall(refreshZombies)
        task.wait(0.2)
    end
end)

task.spawn(function()
    while running do
        pcall(applyWeapons)
        task.wait(0.15)
    end
end)

task.spawn(function()
    while running do
        pcall(espRefresh)
        task.wait(0.5)
    end
end)

local function unload()
    running = false
    pcall(setAim, false)
    pcall(setEsp, false)
    pcall(setNoRecoil, false)
    pcall(function() RunService:UnbindFromRenderStep("PL_AIM") end)
    pcall(function() RunService:UnbindFromRenderStep("PL_NORECOIL") end)
    if gui then pcall(function() gui:Destroy() end) end
    if getgenv then
        getgenv().PL_UNLOAD = nil
        getgenv().PL_LOADED = nil
    end
end

btnClose.MouseButton1Click:Connect(unload)
getgenv().PL_UNLOAD = unload
