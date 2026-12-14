-- VBL Visual Catalog, Enemy Auto Corner, Goal FX Scanner & Low-Lag Hitbox (Luau) - v3
-- Optimized for Mobile + PC (zero GetDescendants loops, UIScale for small screens, floating VBL button)

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local function getGuiParent()
    local ok, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and coreGui then
        local testOk = pcall(function()
            local f = Instance.new("Folder")
            f.Parent = coreGui
            f:Destroy()
        end)
        if testOk then
            return coreGui
        end
    end
    return PlayerGui
end

local UI_NAME = "VBLVisualCatalogUI"
local guiParent = getGuiParent()
if guiParent:FindFirstChild(UI_NAME) then
    guiParent[UI_NAME]:Destroy()
end

---------------------------------------------------------------------
-- State & Config
---------------------------------------------------------------------
local State = {
    SelectedSkin = nil,
    SelectedAura = nil,
    SelectedTrail = nil,
    SelectedBallFX = nil,
    SelectedGameGoalFX = nil,
    SelectedGameBallSkin = nil,

    HeadlessEnabled = false,
    KorbloxRightEnabled = false,
    KorbloxLeftEnabled = false,
    GhostBodyEnabled = false,
    HaloEnabled = false,
    JumpBurstEnabled = false,

    AutoCornerEnabled = false,
    AutoSetEnabled = false,
    AutoFaceEnabled = true,
    CameraFaceEnabled = false,
    ShowCourtBounds = true,
    CornerMode = "Enemy Far", -- "Enemy Far" | "Enemy Left" | "Enemy Right" | "Enemy Field"
    SplitAxis = "Z",          -- "Z" or "X" (axis perpendicular to the net)
    SpreadAngle = 30,
    FieldWidth = 56,
    FieldLength = 104,
    FieldCenter = Vector3.new(0, 0, 0),

    HitboxEnabled = false,
    HitboxSize = 10,
    HitboxTransparency = 0.7,
    ReachSphereEnabled = false,
    ReachRadius = 12,

    -- Safe Guard / Low-Lag
    SmoothAimGuard = true,
    SafeHitboxCap = true,
    LowLagMode = false,

    ToggleKey = Enum.KeyCode.RightShift,
    CornerKey = Enum.KeyCode.G,
    SetKey = Enum.KeyCode.F,
}

local ActiveVisuals = {
    Skin = {},
    Aura = {},
    Trail = {},
    BallFX = {},
    Avatar = {},
}

local OriginalColors = {}
local OriginalAvatarProps = {}
local TrackedBallBoxes = {}
local MarkersDirty = true

---------------------------------------------------------------------
-- Built-in Catalog Library
---------------------------------------------------------------------
local CatalogItems = {
    -- Avatar Cosmetics
    { Id = "avatar_headless", Name = "Headless", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(210, 220, 255), Action = "Headless" },
    { Id = "avatar_korblox_r", Name = "Korblox (Right)", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(70, 95, 215), Action = "KorbloxRight" },
    { Id = "avatar_korblox_l", Name = "Korblox (Left)", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(95, 75, 225), Action = "KorbloxLeft" },
    { Id = "avatar_halo", Name = "Neon Halo", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(255, 220, 80), Action = "Halo" },
    { Id = "avatar_ghost", Name = "Ghost ForceField", Category = "Avatar", Rarity = "Legendary", Primary = Color3.fromRGB(120, 240, 255), Action = "GhostBody" },
    { Id = "avatar_jumpburst", Name = "Jump Spike Burst", Category = "Avatar", Rarity = "Secret", Primary = Color3.fromRGB(0, 245, 200), Action = "JumpBurst" },

    -- Skins
    { Id = "skin_cyber", Name = "Cyber Cyan", Category = "Skin", Rarity = "Mythic", Primary = Color3.fromRGB(0, 230, 255), Secondary = Color3.fromRGB(160, 250, 255) },
    { Id = "skin_crimson", Name = "Crimson Flame", Category = "Skin", Rarity = "Legendary", Primary = Color3.fromRGB(255, 65, 65), Secondary = Color3.fromRGB(255, 175, 80) },
    { Id = "skin_void", Name = "Void Violet", Category = "Skin", Rarity = "Epic", Primary = Color3.fromRGB(165, 85, 255), Secondary = Color3.fromRGB(225, 180, 255) },
    { Id = "skin_emerald", Name = "Emerald Pulse", Category = "Skin", Rarity = "Rare", Primary = Color3.fromRGB(45, 235, 145), Secondary = Color3.fromRGB(175, 255, 215) },
    { Id = "skin_solar", Name = "Solar Gold", Category = "Skin", Rarity = "Mythic", Primary = Color3.fromRGB(255, 205, 55), Secondary = Color3.fromRGB(255, 242, 165) },
    { Id = "skin_obsidian", Name = "Obsidian Neon", Category = "Skin", Rarity = "Secret", Primary = Color3.fromRGB(25, 25, 35), Secondary = Color3.fromRGB(0, 255, 180) },

    -- Auras
    { Id = "aura_spark", Name = "Spark Aura", Category = "Aura", Rarity = "Legendary", Primary = Color3.fromRGB(255, 185, 55), Rate = 26, Speed = NumberRange.new(3, 6), Size = 0.55 },
    { Id = "aura_shadow", Name = "Shadow Mist", Category = "Aura", Rarity = "Epic", Primary = Color3.fromRGB(145, 70, 255), Rate = 22, Speed = NumberRange.new(1, 3), Size = 0.8 },
    { Id = "aura_inferno", Name = "Inferno Ring", Category = "Aura", Rarity = "Mythic", Primary = Color3.fromRGB(255, 80, 40), Rate = 32, Speed = NumberRange.new(4, 8), Size = 0.6 },
    { Id = "aura_godspeed", Name = "Godspeed Bolt", Category = "Aura", Rarity = "Secret", Primary = Color3.fromRGB(255, 240, 95), Rate = 36, Speed = NumberRange.new(6, 10), Size = 0.45 },

    -- Trails
    { Id = "trail_neon", Name = "Neon Streak", Category = "Trail", Rarity = "Rare", Primary = Color3.fromRGB(0, 225, 255), Secondary = Color3.fromRGB(255, 255, 255), Lifetime = 0.45 },
    { Id = "trail_plasma", Name = "Plasma Ribbon", Category = "Trail", Rarity = "Epic", Primary = Color3.fromRGB(210, 75, 255), Secondary = Color3.fromRGB(80, 220, 255), Lifetime = 0.5 },
    { Id = "trail_ace", Name = "Ace Gold", Category = "Trail", Rarity = "Mythic", Primary = Color3.fromRGB(255, 210, 55), Secondary = Color3.fromRGB(255, 110, 40), Lifetime = 0.55 },

    -- Ball FX
    { Id = "ball_meteor", Name = "Meteor Ball", Category = "BallFX", Rarity = "Mythic", Primary = Color3.fromRGB(255, 105, 45), Secondary = Color3.fromRGB(255, 220, 90) },
    { Id = "ball_cyber", Name = "Cyber Ball", Category = "BallFX", Rarity = "Legendary", Primary = Color3.fromRGB(0, 235, 255), Secondary = Color3.fromRGB(190, 255, 255) },
    { Id = "ball_phantom", Name = "Phantom Ball", Category = "BallFX", Rarity = "Epic", Primary = Color3.fromRGB(165, 75, 255), Secondary = Color3.fromRGB(235, 190, 255) },
}

---------------------------------------------------------------------
-- Fast, Zero-Lag Ball Detection (Only checks workspace:GetChildren())
---------------------------------------------------------------------
local function isBallModel(obj)
    if not obj or not obj:IsA("Model") then return false end
    local lower = string.lower(obj.Name)
    return string.find(lower, "client_ball", 1, true) ~= nil
        or string.find(lower, "ball", 1, true) ~= nil
        or string.find(lower, "volley", 1, true) ~= nil
end

local function getBallRootFromModel(model)
    return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
end

local function getTopLevelBalls()
    local list = {}
    for _, child in ipairs(workspace:GetChildren()) do
        if isBallModel(child) then
            local root = getBallRootFromModel(child)
            if root then
                table.insert(list, root)
            end
        elseif child:IsA("BasePart") and string.sub(child.Name, 1, 3) ~= "VBL" then
            local lower = string.lower(child.Name)
            if string.find(lower, "client_ball", 1, true) or string.find(lower, "ball", 1, true) then
                table.insert(list, child)
            end
        end
    end
    return list
end

---------------------------------------------------------------------
-- Visuals Engine (Client-side + Game Goal FX & Ball Skins)
---------------------------------------------------------------------
local function clearCategory(category)
    local list = ActiveVisuals[category]
    if not list then return end
    for _, inst in ipairs(list) do
        pcall(function()
            if inst and inst.Parent then inst:Destroy() end
        end)
    end
    ActiveVisuals[category] = {}

    if category == "Skin" then
        for part, color in pairs(OriginalColors) do
            if part and part.Parent then part.Color = color end
        end
        OriginalColors = {}
    elseif category == "Avatar" then
        for inst, props in pairs(OriginalAvatarProps) do
            if inst and inst.Parent then
                if props.Transparency ~= nil then inst.Transparency = props.Transparency end
                if props.Material ~= nil then inst.Material = props.Material end
            end
        end
        OriginalAvatarProps = {}
    end
end

local function clearAllVisuals()
    for cat in pairs(ActiveVisuals) do
        clearCategory(cat)
    end
    State.SelectedSkin = nil
    State.SelectedAura = nil
    State.SelectedTrail = nil
    State.SelectedBallFX = nil
    State.SelectedGameGoalFX = nil
    State.SelectedGameBallSkin = nil
    State.HeadlessEnabled = false
    State.KorbloxRightEnabled = false
    State.KorbloxLeftEnabled = false
    State.GhostBodyEnabled = false
    State.HaloEnabled = false
    State.JumpBurstEnabled = false
end

local function playGoalFXAt(position)
    local tmpl = State.SelectedGameGoalFX
    if not tmpl then return end
    pcall(function()
        local anchor = Instance.new("Part")
        anchor.Name = "VBLGoalFXAnchor"
        anchor.Anchored = true
        anchor.CanCollide = false
        anchor.Transparency = 1
        anchor.Size = Vector3.new(1, 1, 1)
        anchor.Position = position
        anchor.Parent = workspace

        local clone = tmpl:Clone()
        if clone:IsA("BasePart") then
            clone.Anchored = true
            clone.CanCollide = false
            clone.CFrame = CFrame.new(position)
            clone.Parent = anchor
        elseif clone:IsA("Model") then
            clone:PivotTo(CFrame.new(position))
            clone.Parent = anchor
        else
            clone.Parent = anchor
        end

        for _, d in ipairs(anchor:GetDescendants()) do
            if d:IsA("ParticleEmitter") then
                d:Emit(math.max(d.Rate, 24))
            elseif d:IsA("Sound") then
                d:Play()
            end
        end

        task.delay(2.5, function()
            if anchor and anchor.Parent then anchor:Destroy() end
        end)
    end)
end

local function applyGameBallSkinToPart(ballPart, template)
    if not ballPart or not template then return end
    pcall(function()
        if ballPart:FindFirstChild("VBLGameBallSkin") then
            ballPart.VBLGameBallSkin:Destroy()
        end
        local clone = template:Clone()
        clone.Name = "VBLGameBallSkin"
        if clone:IsA("BasePart") then
            clone.CanCollide = false
            clone.Massless = true
            clone.Anchored = false
            clone.CFrame = ballPart.CFrame
            local weld = Instance.new("WeldConstraint")
            weld.Part0 = ballPart
            weld.Part1 = clone
            weld.Parent = clone
            clone.Parent = ballPart
        else
            clone.Parent = ballPart
        end
        table.insert(ActiveVisuals.BallFX, clone)
    end)
end

local function applySkin(item)
    clearCategory("Skin")
    State.SelectedSkin = item
    local character = LocalPlayer.Character
    if not character then return end

    local highlight = Instance.new("Highlight")
    highlight.Name = "VBLCatalogHighlight"
    highlight.FillColor = item.Primary
    highlight.OutlineColor = item.Secondary
    highlight.FillTransparency = 0.62
    highlight.OutlineTransparency = 0.05
    highlight.Adornee = character
    highlight.Parent = character
    table.insert(ActiveVisuals.Skin, highlight)

    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
            OriginalColors[part] = part.Color
            part.Color = part.Color:Lerp(item.Primary, 0.35)
        end
    end
end

local function applyAura(item)
    clearCategory("Aura")
    State.SelectedAura = item
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local emitter = Instance.new("ParticleEmitter")
    emitter.Name = "VBLCatalogAura"
    emitter.Color = ColorSequence.new(item.Primary, Color3.new(1, 1, 1))
    emitter.Rate = item.Rate or 26
    emitter.Lifetime = NumberRange.new(0.45, 0.9)
    emitter.Speed = item.Speed or NumberRange.new(2, 5)
    emitter.Size = NumberSequence.new({
        NumberSequenceKeypoint.new(0, item.Size or 0.55),
        NumberSequenceKeypoint.new(1, 0),
    })
    emitter.LightEmission = 0.65
    emitter.SpreadAngle = Vector2.new(180, 180)
    emitter.Parent = root
    table.insert(ActiveVisuals.Aura, emitter)
end

local function applyTrail(item)
    clearCategory("Trail")
    State.SelectedTrail = item
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local a0 = Instance.new("Attachment")
    a0.Position = Vector3.new(0, 1.35, 0)
    a0.Parent = root
    local a1 = Instance.new("Attachment")
    a1.Position = Vector3.new(0, -1.35, 0)
    a1.Parent = root

    local trail = Instance.new("Trail")
    trail.Name = "VBLCatalogTrail"
    trail.Attachment0 = a0
    trail.Attachment1 = a1
    trail.Color = ColorSequence.new(item.Primary, item.Secondary or Color3.new(1, 1, 1))
    trail.Lifetime = item.Lifetime or 0.5
    trail.LightEmission = 0.7
    trail.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 1) })
    trail.Parent = root

    table.insert(ActiveVisuals.Trail, trail)
    table.insert(ActiveVisuals.Trail, a0)
    table.insert(ActiveVisuals.Trail, a1)
end

local function attachBallFXToPart(ballPart, item)
    if not ballPart or not ballPart:IsA("BasePart") or ballPart:FindFirstChild("VBLBallHighlight") then return end
    local hl = Instance.new("Highlight")
    hl.Name = "VBLBallHighlight"
    hl.FillColor = item.Primary
    hl.OutlineColor = item.Secondary
    hl.FillTransparency = 0.55
    hl.OutlineTransparency = 0
    hl.Adornee = ballPart
    hl.Parent = ballPart

    local a0 = Instance.new("Attachment")
    a0.Position = Vector3.new(0, 0.8, 0)
    a0.Parent = ballPart
    local a1 = Instance.new("Attachment")
    a1.Position = Vector3.new(0, -0.8, 0)
    a1.Parent = ballPart

    local trail = Instance.new("Trail")
    trail.Name = "VBLBallTrail"
    trail.Attachment0 = a0
    trail.Attachment1 = a1
    trail.Color = ColorSequence.new(item.Primary, item.Secondary)
    trail.Lifetime = 0.45
    trail.LightEmission = 0.8
    trail.Parent = ballPart

    table.insert(ActiveVisuals.BallFX, hl)
    table.insert(ActiveVisuals.BallFX, trail)
    table.insert(ActiveVisuals.BallFX, a0)
    table.insert(ActiveVisuals.BallFX, a1)
end

local function applyBallFX(item)
    clearCategory("BallFX")
    State.SelectedBallFX = item
    for _, ball in ipairs(getTopLevelBalls()) do
        attachBallFXToPart(ball, item)
    end
end

local function saveOriginalAvatarProp(inst)
    if not OriginalAvatarProps[inst] then
        OriginalAvatarProps[inst] = {
            Transparency = (inst:IsA("BasePart") or inst:IsA("Decal")) and inst.Transparency or nil,
            Material = inst:IsA("BasePart") and inst.Material or nil,
        }
    end
end

local function attachKorbloxStump(upperLeg)
    if not upperLeg or not upperLeg:IsA("BasePart") then return end
    local stump = Instance.new("Part")
    stump.Name = "VBLKorbloxStump"
    stump.Size = Vector3.new(0.55, 1.05, 0.55)
    stump.Color = Color3.fromRGB(32, 36, 58)
    stump.Material = Enum.Material.SmoothPlastic
    stump.CanCollide = false
    stump.Massless = true
    stump.CFrame = upperLeg.CFrame * CFrame.new(0, -0.35, 0)
    stump.Parent = upperLeg

    local mesh = Instance.new("SpecialMesh")
    mesh.MeshType = Enum.MeshType.Cylinder
    mesh.Scale = Vector3.new(1.15, 0.75, 0.75)
    mesh.Parent = stump

    local weld = Instance.new("WeldConstraint")
    weld.Part0 = upperLeg
    weld.Part1 = stump
    weld.Parent = stump
    table.insert(ActiveVisuals.Avatar, stump)
end

local function attachHalo(head)
    if not head or not head:IsA("BasePart") then return end
    local halo = Instance.new("Part")
    halo.Name = "VBLNeonHalo"
    halo.Size = Vector3.new(1.7, 0.14, 1.7)
    halo.Color = Color3.fromRGB(255, 225, 90)
    halo.Material = Enum.Material.Neon
    halo.CanCollide = false
    halo.Massless = true
    halo.CFrame = head.CFrame * CFrame.new(0, 1.15, 0) * CFrame.Angles(0, 0, math.rad(90))
    halo.Parent = head

    local mesh = Instance.new("SpecialMesh")
    mesh.MeshType = Enum.MeshType.Cylinder
    mesh.Scale = Vector3.new(0.2, 1, 1)
    mesh.Parent = halo

    local weld = Instance.new("WeldConstraint")
    weld.Part0 = head
    weld.Part1 = halo
    weld.Parent = halo
    table.insert(ActiveVisuals.Avatar, halo)
end

local function applyAvatarCosmetics()
    clearCategory("Avatar")
    local character = LocalPlayer.Character
    if not character then return end

    if State.HeadlessEnabled then
        local head = character:FindFirstChild("Head")
        if head and head:IsA("BasePart") then
            saveOriginalAvatarProp(head)
            head.Transparency = 1
            for _, child in ipairs(head:GetChildren()) do
                if child:IsA("Decal") then
                    saveOriginalAvatarProp(child)
                    child.Transparency = 1
                end
            end
        end
    end

    if State.HaloEnabled then
        local head = character:FindFirstChild("Head")
        if head then attachHalo(head) end
    end

    local function hideKorbloxSide(side)
        for _, name in ipairs({ side .. "UpperLeg", side .. "LowerLeg", side .. "Foot" }) do
            local p = character:FindFirstChild(name)
            if p and p:IsA("BasePart") then
                saveOriginalAvatarProp(p)
                p.Transparency = 1
            end
        end
        local r6Leg = character:FindFirstChild(side .. " Leg")
        if r6Leg and r6Leg:IsA("BasePart") then
            saveOriginalAvatarProp(r6Leg)
            r6Leg.Transparency = 1
            attachKorbloxStump(r6Leg)
        else
            local upper = character:FindFirstChild(side .. "UpperLeg")
            if upper then attachKorbloxStump(upper) end
        end
    end

    if State.KorbloxRightEnabled then hideKorbloxSide("Right") end
    if State.KorbloxLeftEnabled then hideKorbloxSide("Left") end

    if State.GhostBodyEnabled then
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                saveOriginalAvatarProp(part)
                part.Material = Enum.Material.ForceField
                part.Transparency = math.max(part.Transparency, 0.35)
            end
        end
    end
end

local function bindJumpBurst(character)
    local hum = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not hum or not root then return end
    hum.Jumping:Connect(function(isJumping)
        if isJumping and State.JumpBurstEnabled and root and root.Parent then
            local burst = Instance.new("ParticleEmitter")
            burst.Color = ColorSequence.new(Color3.fromRGB(0, 245, 200), Color3.fromRGB(255, 255, 255))
            burst.Lifetime = NumberRange.new(0.25, 0.45)
            burst.Speed = NumberRange.new(10, 18)
            burst.SpreadAngle = Vector2.new(180, 180)
            burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
            burst.LightEmission = 0.8
            burst.Rate = 0
            burst.Parent = root
            burst:Emit(18)
            task.delay(0.55, function()
                if burst and burst.Parent then burst:Destroy() end
            end)
        end
    end)
end

if LocalPlayer.Character then bindJumpBurst(LocalPlayer.Character) end

LocalPlayer.CharacterAdded:Connect(function(char)
    task.wait(0.5)
    bindJumpBurst(char)
    if State.SelectedSkin then applySkin(State.SelectedSkin) end
    if State.SelectedAura then applyAura(State.SelectedAura) end
    if State.SelectedTrail then applyTrail(State.SelectedTrail) end
    if State.HeadlessEnabled or State.KorbloxRightEnabled or State.KorbloxLeftEnabled or State.GhostBodyEnabled or State.HaloEnabled then
        applyAvatarCosmetics()
    end
end)

local function applyCatalogItem(item)
    if item.Category == "Skin" then
        applySkin(item)
    elseif item.Category == "Aura" then
        applyAura(item)
    elseif item.Category == "Trail" then
        applyTrail(item)
    elseif item.Category == "BallFX" then
        applyBallFX(item)
    elseif item.Category == "Avatar" then
        if item.Action == "Headless" then State.HeadlessEnabled = not State.HeadlessEnabled
        elseif item.Action == "KorbloxRight" then State.KorbloxRightEnabled = not State.KorbloxRightEnabled
        elseif item.Action == "KorbloxLeft" then State.KorbloxLeftEnabled = not State.KorbloxLeftEnabled
        elseif item.Action == "GhostBody" then State.GhostBodyEnabled = not State.GhostBodyEnabled
        elseif item.Action == "Halo" then State.HaloEnabled = not State.HaloEnabled
        elseif item.Action == "JumpBurst" then State.JumpBurstEnabled = not State.JumpBurstEnabled
        end
        applyAvatarCosmetics()
    elseif item.Category == "GoalFX" and item.Template then
        State.SelectedGameGoalFX = item.Template
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then playGoalFXAt(root.Position + Vector3.new(0, 2, 0)) end
    elseif item.Category == "GameSkin" and item.Template then
        State.SelectedGameBallSkin = item.Template
        for _, ball in ipairs(getTopLevelBalls()) do
            applyGameBallSkinToPart(ball, item.Template)
        end
    end
end

---------------------------------------------------------------------
-- Zero-Lag Ball Hitbox Expander (Single Shared Loop, No GetDescendants)
---------------------------------------------------------------------
local function getEffectiveHitboxSize()
    if State.SafeHitboxCap then
        return math.min(State.HitboxSize, 16)
    end
    return State.HitboxSize
end

local function clearBallBoxes()
    for ball, box in pairs(TrackedBallBoxes) do
        pcall(function()
            if box and box.Parent then box:Destroy() end
        end)
        TrackedBallBoxes[ball] = nil
    end
end

local function refreshExistingBoxProps()
    local sz = getEffectiveHitboxSize()
    local vec = Vector3.new(sz, sz, sz)
    for _, box in pairs(TrackedBallBoxes) do
        if box and box.Parent then
            box.Size = vec
            box.Transparency = State.HitboxTransparency
        end
    end
end

local function attachHitboxToBall(ballPart)
    if not ballPart or not ballPart.Parent or TrackedBallBoxes[ballPart] then return end
    local sz = getEffectiveHitboxSize()
    local parentTarget = (ballPart.Parent and ballPart.Parent:IsA("Model")) and ballPart.Parent or workspace

    local box = Instance.new("Part")
    box.Name = "VBLBallHitbox"
    box.Shape = Enum.PartType.Ball
    box.Size = Vector3.new(sz, sz, sz)
    box.CFrame = ballPart.CFrame
    box.Color = Color3.fromRGB(0, 225, 255)
    box.Material = Enum.Material.ForceField
    box.Transparency = State.HitboxTransparency
    box.CanCollide = false
    box.CanTouch = true
    box.CanQuery = true
    box.Anchored = false
    box.Massless = true
    box.Parent = parentTarget

    TrackedBallBoxes[ballPart] = box
end

local function syncBallHitboxesNow()
    if not State.HitboxEnabled then
        clearBallBoxes()
        return
    end
    for _, ball in ipairs(getTopLevelBalls()) do
        attachHitboxToBall(ball)
        if State.SelectedBallFX then attachBallFXToPart(ball, State.SelectedBallFX) end
        if State.SelectedGameBallSkin then applyGameBallSkinToPart(ball, State.SelectedGameBallSkin) end
    end
end

workspace.ChildAdded:Connect(function(child)
    if isBallModel(child) then
        task.delay(0.06, function()
            local root = getBallRootFromModel(child)
            if root then
                if State.HitboxEnabled then attachHitboxToBall(root) end
                if State.SelectedBallFX then attachBallFXToPart(root, State.SelectedBallFX) end
                if State.SelectedGameBallSkin then applyGameBallSkinToPart(root, State.SelectedGameBallSkin) end
            end
        end)
    end
end)

workspace.ChildRemoved:Connect(function(child)
    if State.SelectedGameGoalFX and isBallModel(child) then
        local root = getBallRootFromModel(child)
        if root then
            playGoalFXAt(root.Position)
        end
    end
end)

---------------------------------------------------------------------
-- Enemy-Half Auto Corner & Auto Set Logic
---------------------------------------------------------------------
local function getEnemyAndOwnCorners(originPos)
    local c = State.FieldCenter
    local hw = State.FieldWidth * 0.5
    local hl = State.FieldLength * 0.5

    local enemyCorners, ownCorners = {}, {}
    if State.SplitAxis == "Z" then
        local playerSide = (originPos.Z >= c.Z) and 1 or -1
        local enemyZ = c.Z - playerSide * hl
        local ownZ = c.Z + playerSide * hl
        enemyCorners = {
            Vector3.new(c.X - hw, c.Y, enemyZ), -- Left
            Vector3.new(c.X + hw, c.Y, enemyZ), -- Right
        }
        ownCorners = {
            Vector3.new(c.X - hw, c.Y, ownZ),
            Vector3.new(c.X + hw, c.Y, ownZ),
        }
    else
        local playerSide = (originPos.X >= c.X) and 1 or -1
        local enemyX = c.X - playerSide * hw
        local ownX = c.X + playerSide * hw
        enemyCorners = {
            Vector3.new(enemyX, c.Y, c.Z - hl), -- Left
            Vector3.new(enemyX, c.Y, c.Z + hl), -- Right
        }
        ownCorners = {
            Vector3.new(ownX, c.Y, c.Z - hl),
            Vector3.new(ownX, c.Y, c.Z + hl),
        }
    end
    return enemyCorners, ownCorners
end

local function detectCourtInWorkspace()
    local keywords = { "court", "arena", "net", "field", "floor" }
    local bestPart, bestArea = nil, 0
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") then
            local lower = string.lower(obj.Name)
            for _, kw in ipairs(keywords) do
                if string.find(lower, kw, 1, true) and obj.Size.X >= 20 and obj.Size.Z >= 20 then
                    local area = obj.Size.X * obj.Size.Z
                    if area > bestArea and area < 50000 then
                        bestArea = area
                        bestPart = obj
                    end
                end
            end
        end
    end
    if bestPart then
        State.FieldCenter = bestPart.Position
        State.FieldWidth = math.clamp(math.floor(bestPart.Size.X), 20, 160)
        State.FieldLength = math.clamp(math.floor(bestPart.Size.Z), 20, 200)
        State.SplitAxis = (State.FieldLength >= State.FieldWidth) and "Z" or "X"
        MarkersDirty = true
        return true, bestPart.Name
    end
    return false, nil
end

local function findNearestTeammatePos(originPos)
    local bestPos, bestDist = nil, math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and (not LocalPlayer.Team or plr.Team == LocalPlayer.Team) then
            local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
            if r then
                local d = (r.Position - originPos).Magnitude
                if d < bestDist and d > 3 then
                    bestDist = d
                    bestPos = r.Position
                end
            end
        end
    end
    return bestPos
end

local function computeEnemyTargetDir(originPos)
    local enemyCorners = getEnemyAndOwnCorners(originPos)
    local targetPos

    if State.CornerMode == "Enemy Left" then
        targetPos = enemyCorners[1]
    elseif State.CornerMode == "Enemy Right" then
        targetPos = enemyCorners[2]
    elseif State.CornerMode == "Enemy Field" then
        -- Aim at center of enemy half with alternating spread angle
        local mid = (enemyCorners[1] + enemyCorners[2]) * 0.5
        local toMid = Vector3.new(mid.X - originPos.X, 0, mid.Z - originPos.Z)
        local baseDir = (toMid.Magnitude > 0.1) and toMid.Unit or Vector3.new(0, 0, -1)
        local side = (os.clock() % 2 < 1) and -1 or 1
        local rad = math.rad(State.SpreadAngle * side)
        local cosA, sinA = math.cos(rad), math.sin(rad)
        return Vector3.new(baseDir.X * cosA - baseDir.Z * sinA, 0, baseDir.X * sinA + baseDir.Z * cosA).Unit
    else
        -- "Enemy Far": pick whichever enemy corner is farther from player
        local d1 = (enemyCorners[1] - originPos).Magnitude
        local d2 = (enemyCorners[2] - originPos).Magnitude
        targetPos = (d1 >= d2) and enemyCorners[1] or enemyCorners[2]
    end

    local diff = Vector3.new(targetPos.X - originPos.X, 0, targetPos.Z - originPos.Z)
    return (diff.Magnitude > 0.1) and diff.Unit or Vector3.new(0, 0, -1)
end

local previewPart, setPreviewPart, reachPart
local cornerMarkers = {}

local function clearCornerMarkers()
    for _, m in ipairs(cornerMarkers) do
        if m and m.Parent then m:Destroy() end
    end
    cornerMarkers = {}
end

local function refreshCourtMarkers(originPos)
    if not (State.AutoCornerEnabled and State.ShowCourtBounds) then
        clearCornerMarkers()
        return
    end
    local enemyCorners, ownCorners = getEnemyAndOwnCorners(originPos)
    local all = {
        { Pos = enemyCorners[1], Color = Color3.fromRGB(255, 75, 85) }, -- Enemy Red
        { Pos = enemyCorners[2], Color = Color3.fromRGB(255, 75, 85) },
        { Pos = ownCorners[1],   Color = Color3.fromRGB(65, 145, 255) }, -- Own Blue
        { Pos = ownCorners[2],   Color = Color3.fromRGB(65, 145, 255) },
    }
    for i = 1, 4 do
        local m = cornerMarkers[i]
        if not m or not m.Parent then
            m = Instance.new("Part")
            m.Name = "VBLCornerMarker_" .. i
            m.Anchored = true
            m.CanCollide = false
            m.Material = Enum.Material.Neon
            m.Transparency = 0.45
            m.Size = Vector3.new(1.5, 6, 1.5)
            m.Parent = workspace
            cornerMarkers[i] = m
        end
        m.Color = all[i].Color
        m.Position = all[i].Pos + Vector3.new(0, 3, 0)
    end
end

local function applyShiftLockStyleFace(root, hum, dir)
    if hum then hum.AutoRotate = false end
    local targetCF = CFrame.lookAt(root.Position, root.Position + Vector3.new(dir.X, 0, dir.Z))
    if State.SmoothAimGuard then
        root.CFrame = root.CFrame:Lerp(targetCF, 0.3)
    else
        root.CFrame = targetCF
    end
    if State.CameraFaceEnabled then
        local cam = workspace.CurrentCamera
        if cam then
            local camPos = cam.CFrame.Position
            local camTarget = CFrame.lookAt(camPos, camPos + Vector3.new(dir.X, -0.15, dir.Z))
            cam.CFrame = State.SmoothAimGuard and cam.CFrame:Lerp(camTarget, 0.25) or camTarget
        end
    end
end

---------------------------------------------------------------------
-- UI Builder (Mobile-Friendly UIScale + Floating VBL Button)
---------------------------------------------------------------------
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = UI_NAME
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = guiParent

local function addCorner(inst, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 10)
    c.Parent = inst
    return c
end

local function addStroke(inst, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or Color3.fromRGB(60, 70, 95)
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0.35
    s.Parent = inst
    return s
end

local function makeDraggable(dragHandle, targetFrame)
    local dragging, dragStart, startPos, dragInput
    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = targetFrame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    dragHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
end

-- Floating Reopen Button
local FloatingToggle = Instance.new("TextButton")
FloatingToggle.Name = "VBLFloatingToggle"
FloatingToggle.Size = UDim2.fromOffset(54, 54)
FloatingToggle.Position = UDim2.new(0, 14, 0.5, -27)
FloatingToggle.BackgroundColor3 = Color3.fromRGB(20, 26, 44)
FloatingToggle.Font = Enum.Font.GothamBlack
FloatingToggle.Text = "VBL"
FloatingToggle.TextColor3 = Color3.fromRGB(0, 230, 255)
FloatingToggle.TextSize = 14
FloatingToggle.ZIndex = 10
FloatingToggle.Parent = ScreenGui
addCorner(FloatingToggle, 27)
addStroke(FloatingToggle, Color3.fromRGB(80, 145, 255), 2, 0.15)
makeDraggable(FloatingToggle, FloatingToggle)

-- Main Window (auto-scaled for phones)
local MainFrame = Instance.new("Frame")
MainFrame.Size = UDim2.fromOffset(580, 405)
MainFrame.Position = UDim2.new(0.5, -290, 0.5, -202)
MainFrame.BackgroundColor3 = Color3.fromRGB(13, 15, 24)
MainFrame.BorderSizePixel = 0
MainFrame.ClipsDescendants = true
MainFrame.Parent = ScreenGui
addCorner(MainFrame, 14)
addStroke(MainFrame, Color3.fromRGB(95, 140, 255), 1.4, 0.35)

local uiScale = Instance.new("UIScale")
local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
uiScale.Scale = (vp.X < 750) and 0.78 or 1
uiScale.Parent = MainFrame

local BgGrad = Instance.new("UIGradient")
BgGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(24, 30, 52)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(15, 18, 30)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(28, 18, 46)),
})
BgGrad.Rotation = 135
BgGrad.Parent = MainFrame

-- Lightweight Animated Background (6 orbs, throttled to 20fps)
local BgLayer = Instance.new("Frame")
BgLayer.Size = UDim2.fromScale(1, 1)
BgLayer.BackgroundTransparency = 1
BgLayer.ZIndex = 0
BgLayer.Parent = MainFrame

local Orbs = {}
local orbPalette = {
    Color3.fromRGB(65, 125, 255),
    Color3.fromRGB(155, 75, 255),
    Color3.fromRGB(0, 220, 255),
}

for i = 1, 6 do
    local size = math.random(44, 96)
    local orb = Instance.new("Frame")
    orb.Size = UDim2.fromOffset(size, size)
    orb.Position = UDim2.fromScale(math.random() * 0.9, math.random() * 0.9)
    orb.BackgroundColor3 = orbPalette[(i % #orbPalette) + 1]
    orb.BackgroundTransparency = 0.87
    orb.BorderSizePixel = 0
    orb.ZIndex = 0
    orb.Parent = BgLayer
    addCorner(orb, size)
    table.insert(Orbs, { Frame = orb, SpeedX = (math.random() - 0.5) * 0.03, SpeedY = -0.025, Phase = i })
end

local TopBar = Instance.new("Frame")
TopBar.Size = UDim2.new(1, 0, 0, 46)
TopBar.BackgroundColor3 = Color3.fromRGB(20, 24, 38)
TopBar.BackgroundTransparency = 0.2
TopBar.BorderSizePixel = 0
TopBar.ZIndex = 2
TopBar.Parent = MainFrame
addCorner(TopBar, 14)
makeDraggable(TopBar, MainFrame)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -100, 1, 0)
Title.Position = UDim2.fromOffset(16, 0)
Title.BackgroundTransparency = 1
Title.Font = Enum.Font.GothamBold
Title.Text = "VBL HUB v3  •  ENEMY CORNER & GOAL FX"
Title.TextColor3 = Color3.fromRGB(238, 244, 255)
Title.TextSize = 14
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.ZIndex = 2
Title.Parent = TopBar

local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.fromOffset(32, 28)
MinBtn.Position = UDim2.new(1, -40, 0.5, -14)
MinBtn.BackgroundColor3 = Color3.fromRGB(38, 45, 66)
MinBtn.Font = Enum.Font.GothamBold
MinBtn.Text = "—"
MinBtn.TextColor3 = Color3.fromRGB(220, 228, 245)
MinBtn.TextSize = 15
MinBtn.ZIndex = 2
MinBtn.Parent = TopBar
addCorner(MinBtn, 8)

local function toggleMenu()
    MainFrame.Visible = not MainFrame.Visible
    FloatingToggle.BackgroundColor3 = MainFrame.Visible and Color3.fromRGB(20, 26, 44) or Color3.fromRGB(55, 105, 240)
    FloatingToggle.TextColor3 = MainFrame.Visible and Color3.fromRGB(0, 230, 255) or Color3.fromRGB(255, 255, 255)
end

MinBtn.MouseButton1Click:Connect(toggleMenu)
FloatingToggle.MouseButton1Click:Connect(toggleMenu)

-- Tabs
local TabBar = Instance.new("Frame")
TabBar.Size = UDim2.new(0, 136, 1, -60)
TabBar.Position = UDim2.fromOffset(10, 52)
TabBar.BackgroundColor3 = Color3.fromRGB(19, 22, 34)
TabBar.BackgroundTransparency = 0.25
TabBar.BorderSizePixel = 0
TabBar.ZIndex = 2
TabBar.Parent = MainFrame
addCorner(TabBar, 10)
addStroke(TabBar, Color3.fromRGB(50, 60, 90), 1, 0.4)

local TabList = Instance.new("UIListLayout")
TabList.Padding = UDim.new(0, 7)
TabList.Parent = TabBar

local TabPad = Instance.new("UIPadding")
TabPad.PaddingTop = UDim.new(0, 10)
TabPad.PaddingLeft = UDim.new(0, 8)
TabPad.PaddingRight = UDim.new(0, 8)
TabPad.Parent = TabBar

local ContentHolder = Instance.new("Frame")
ContentHolder.Size = UDim2.new(1, -164, 1, -60)
ContentHolder.Position = UDim2.fromOffset(154, 52)
ContentHolder.BackgroundTransparency = 1
ContentHolder.ZIndex = 2
ContentHolder.Parent = MainFrame

local Pages = {}
local TabButtons = {}

local function switchTab(name)
    for pageName, frame in pairs(Pages) do
        frame.Visible = (pageName == name)
    end
    for btnName, btn in pairs(TabButtons) do
        local active = (btnName == name)
        TweenService:Create(btn, TweenInfo.new(0.16), {
            BackgroundColor3 = active and Color3.fromRGB(65, 115, 255) or Color3.fromRGB(30, 34, 48),
            TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(175, 185, 210),
        }):Play()
    end
end

local function createTab(name)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 34)
    btn.BackgroundColor3 = Color3.fromRGB(30, 34, 48)
    btn.Font = Enum.Font.GothamSemibold
    btn.Text = name
    btn.TextColor3 = Color3.fromRGB(175, 185, 210)
    btn.TextSize = 12
    btn.ZIndex = 2
    btn.Parent = TabBar
    addCorner(btn, 8)

    local page = Instance.new("ScrollingFrame")
    page.Size = UDim2.fromScale(1, 1)
    page.BackgroundTransparency = 1
    page.ScrollBarThickness = 4
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.ZIndex = 2
    page.Parent = ContentHolder

    TabButtons[name] = btn
    Pages[name] = page
    btn.MouseButton1Click:Connect(function() switchTab(name) end)
    return page
end

local function addToggleRow(parentPage, labelText, initial, callback)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 42)
    row.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    row.BackgroundTransparency = 0.15
    row.BorderSizePixel = 0
    row.Parent = parentPage
    addCorner(row, 10)
    addStroke(row, Color3.fromRGB(50, 62, 90), 1, 0.45)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -94, 1, 0)
    lbl.Position = UDim2.fromOffset(12, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamSemibold
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(230, 236, 250)
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(68, 26)
    btn.Position = UDim2.new(1, -78, 0.5, -13)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 11
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Parent = row
    addCorner(btn, 7)

    local value = initial
    local function refresh()
        btn.Text = value and "ON" or "OFF"
        btn.BackgroundColor3 = value and Color3.fromRGB(45, 195, 120) or Color3.fromRGB(65, 72, 95)
    end
    refresh()

    btn.MouseButton1Click:Connect(function()
        value = not value
        refresh()
        callback(value)
    end)

    return function(newVal)
        value = newVal
        refresh()
    end
end

local function addSliderRow(parentPage, labelText, minVal, maxVal, initialVal, callback)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 52)
    row.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    row.BackgroundTransparency = 0.15
    row.BorderSizePixel = 0
    row.Parent = parentPage
    addCorner(row, 10)
    addStroke(row, Color3.fromRGB(50, 62, 90), 1, 0.45)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -24, 0, 20)
    lbl.Position = UDim2.fromOffset(12, 5)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamSemibold
    lbl.Text = string.format("%s: %d", labelText, initialVal)
    lbl.TextColor3 = Color3.fromRGB(230, 236, 250)
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -24, 0, 12)
    track.Position = UDim2.fromOffset(12, 30)
    track.BackgroundColor3 = Color3.fromRGB(38, 44, 62)
    track.BorderSizePixel = 0
    track.Parent = row
    addCorner(track, 6)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.fromScale((initialVal - minVal) / (maxVal - minVal), 1)
    fill.BackgroundColor3 = Color3.fromRGB(65, 115, 255)
    fill.BorderSizePixel = 0
    fill.Parent = track
    addCorner(fill, 6)

    local sliding = false
    local function updateFromX(x)
        local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local val = math.floor(minVal + (maxVal - minVal) * rel + 0.5)
        fill.Size = UDim2.fromScale(rel, 1)
        lbl.Text = string.format("%s: %d", labelText, val)
        callback(val)
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            sliding = true
            updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            sliding = false
        end
    end)
end

---------------------------------------------------------------------
-- Page 1: Visual Catalog (with Game Goal FX & Game Ball Skin Scanner)
---------------------------------------------------------------------
local CatalogPage = createTab("Visual Catalog")

local SearchBox = Instance.new("TextBox")
SearchBox.Size = UDim2.new(1, -116, 0, 32)
SearchBox.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
SearchBox.PlaceholderText = "Search Goal FX, skins, Headless..."
SearchBox.PlaceholderColor3 = Color3.fromRGB(120, 130, 155)
SearchBox.Text = ""
SearchBox.TextColor3 = Color3.fromRGB(235, 240, 255)
SearchBox.Font = Enum.Font.Gotham
SearchBox.TextSize = 12
SearchBox.ClearTextOnFocus = false
SearchBox.Parent = CatalogPage
addCorner(SearchBox, 8)
addStroke(SearchBox, Color3.fromRGB(50, 60, 85), 1, 0.4)

local ResetAllBtn = Instance.new("TextButton")
ResetAllBtn.Size = UDim2.fromOffset(102, 32)
ResetAllBtn.Position = UDim2.new(1, -108, 0, 0)
ResetAllBtn.BackgroundColor3 = Color3.fromRGB(190, 55, 65)
ResetAllBtn.Font = Enum.Font.GothamBold
ResetAllBtn.Text = "Reset All"
ResetAllBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
ResetAllBtn.TextSize = 11
ResetAllBtn.Parent = CatalogPage
addCorner(ResetAllBtn, 8)
ResetAllBtn.MouseButton1Click:Connect(clearAllVisuals)

local FilterBar = Instance.new("ScrollingFrame")
FilterBar.Size = UDim2.new(1, -8, 0, 32)
FilterBar.Position = UDim2.fromOffset(0, 38)
FilterBar.BackgroundTransparency = 1
FilterBar.ScrollBarThickness = 0
FilterBar.AutomaticCanvasSize = Enum.AutomaticSize.X
FilterBar.CanvasSize = UDim2.new(0, 0, 0, 0)
FilterBar.Parent = CatalogPage

local FilterLayout = Instance.new("UIListLayout")
FilterLayout.FillDirection = Enum.FillDirection.Horizontal
FilterLayout.Padding = UDim.new(0, 5)
FilterLayout.Parent = FilterBar

local GridHolder = Instance.new("Frame")
GridHolder.Size = UDim2.new(1, 0, 0, 0)
GridHolder.Position = UDim2.fromOffset(0, 76)
GridHolder.AutomaticSize = Enum.AutomaticSize.Y
GridHolder.BackgroundTransparency = 1
GridHolder.Parent = CatalogPage

local CatalogGrid = Instance.new("UIGridLayout")
CatalogGrid.CellSize = UDim2.fromOffset(196, 102)
CatalogGrid.CellPadding = UDim2.fromOffset(8, 8)
CatalogGrid.Parent = GridHolder

local CatalogCards = {}
local ActiveFilter = "All"

local function refreshCatalogVisibility()
    local q = string.lower(SearchBox.Text)
    for _, entry in ipairs(CatalogCards) do
        local matchFilter = (ActiveFilter == "All" or entry.Category == ActiveFilter)
        local matchSearch = (q == "" or string.find(entry.SearchText, q, 1, true) ~= nil)
        entry.Frame.Visible = (matchFilter and matchSearch)
    end
end

local FilterButtons = {}
local function createFilterPill(label, catKey)
    local pill = Instance.new("TextButton")
    pill.Size = UDim2.fromOffset(64, 26)
    pill.BackgroundColor3 = (catKey == "All") and Color3.fromRGB(65, 115, 255) or Color3.fromRGB(28, 32, 46)
    pill.Font = Enum.Font.GothamSemibold
    pill.Text = label
    pill.TextColor3 = Color3.fromRGB(235, 240, 255)
    pill.TextSize = 11
    pill.Parent = FilterBar
    addCorner(pill, 7)

    FilterButtons[catKey] = pill
    pill.MouseButton1Click:Connect(function()
        ActiveFilter = catKey
        for k, b in pairs(FilterButtons) do
            b.BackgroundColor3 = (k == catKey) and Color3.fromRGB(65, 115, 255) or Color3.fromRGB(28, 32, 46)
        end
        refreshCatalogVisibility()
    end)
end

createFilterPill("All", "All")
createFilterPill("Goal FX", "GoalFX")
createFilterPill("Game Skin", "GameSkin")
createFilterPill("Avatar", "Avatar")
createFilterPill("Skins", "Skin")
createFilterPill("Auras", "Aura")
createFilterPill("Trails", "Trail")
createFilterPill("Ball FX", "BallFX")

local function addCatalogCard(item)
    local card = Instance.new("Frame")
    card.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    card.BackgroundTransparency = 0.12
    card.BorderSizePixel = 0
    card.Parent = GridHolder
    addCorner(card, 10)
    addStroke(card, item.Primary or Color3.fromRGB(80, 130, 255), 1, 0.45)

    local swatch = Instance.new("Frame")
    swatch.Size = UDim2.fromOffset(9, 78)
    swatch.Position = UDim2.fromOffset(9, 12)
    swatch.BackgroundColor3 = item.Primary or Color3.fromRGB(80, 130, 255)
    swatch.BorderSizePixel = 0
    swatch.Parent = card
    addCorner(swatch, 5)

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Size = UDim2.new(1, -28, 0, 20)
    nameLbl.Position = UDim2.fromOffset(25, 10)
    nameLbl.BackgroundTransparency = 1
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.Text = item.Name
    nameLbl.TextColor3 = Color3.fromRGB(240, 245, 255)
    nameLbl.TextSize = 13
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left
    nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    nameLbl.Parent = card

    local subLbl = Instance.new("TextLabel")
    subLbl.Size = UDim2.new(1, -28, 0, 16)
    subLbl.Position = UDim2.fromOffset(25, 31)
    subLbl.BackgroundTransparency = 1
    subLbl.Font = Enum.Font.Gotham
    subLbl.Text = item.Category .. " • " .. (item.Rarity or "Game")
    subLbl.TextColor3 = Color3.fromRGB(155, 165, 190)
    subLbl.TextSize = 11
    subLbl.TextXAlignment = Enum.TextXAlignment.Left
    subLbl.Parent = card

    local applyBtn = Instance.new("TextButton")
    applyBtn.Size = UDim2.new(1, -34, 0, 26)
    applyBtn.Position = UDim2.fromOffset(25, 64)
    applyBtn.BackgroundColor3 = Color3.fromRGB(50, 95, 220)
    applyBtn.Font = Enum.Font.GothamSemibold
    applyBtn.Text = (item.Category == "GoalFX") and "Equip & Test" or "Equip Visual"
    applyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    applyBtn.TextSize = 11
    applyBtn.Parent = card
    addCorner(applyBtn, 7)

    applyBtn.MouseButton1Click:Connect(function()
        applyCatalogItem(item)
        applyBtn.Text = "Applied ✓"
        task.delay(1.0, function()
            if applyBtn and applyBtn.Parent then
                applyBtn.Text = (item.Category == "GoalFX") and "Equip & Test" or "Equip Visual"
            end
        end)
    end)

    table.insert(CatalogCards, {
        Frame = card,
        Category = item.Category,
        SearchText = string.lower(item.Name .. " " .. item.Category .. " " .. (item.Rarity or "")),
    })
end

for _, item in ipairs(CatalogItems) do
    addCatalogCard(item)
end

-- One-time lightweight scan of ReplicatedStorage for Game Goal FX & Game Ball Skins
task.spawn(function()
    local seenGoal, seenSkin = {}, {}
    local goalCount, skinCount = 0, 0
    for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
        local lname = string.lower(obj.Name)
        local pname = obj.Parent and string.lower(obj.Parent.Name) or ""

        if goalCount < 20 and not seenGoal[obj.Name] then
            if (string.find(lname, "goal", 1, true) or string.find(lname, "score", 1, true) or string.find(pname, "goal", 1, true) or string.find(pname, "score", 1, true) or string.find(pname, "vfx", 1, true))
                and (obj:IsA("ParticleEmitter") or obj:IsA("Model") or obj:IsA("BasePart") or obj:IsA("Attachment")) then
                seenGoal[obj.Name] = true
                goalCount += 1
                addCatalogCard({
                    Id = "goalfx_" .. obj.Name,
                    Name = obj.Name,
                    Category = "GoalFX",
                    Rarity = "In-Game",
                    Primary = Color3.fromRGB(255, 165, 55),
                    Template = obj,
                })
            end
        end

        if skinCount < 20 and not seenSkin[obj.Name] then
            if (string.find(pname, "ball", 1, true) or string.find(pname, "skin", 1, true))
                and (obj:IsA("MeshPart") or obj:IsA("SpecialMesh") or obj:IsA("Texture") or obj:IsA("Trail")) then
                seenSkin[obj.Name] = true
                skinCount += 1
                addCatalogCard({
                    Id = "gameskin_" .. obj.Name,
                    Name = obj.Name,
                    Category = "GameSkin",
                    Rarity = obj.ClassName,
                    Primary = Color3.fromRGB(95, 220, 255),
                    Template = obj,
                })
            end
        end
        if goalCount >= 20 and skinCount >= 20 then break end
    end
end)

SearchBox:GetPropertyChangedSignal("Text"):Connect(refreshCatalogVisibility)

---------------------------------------------------------------------
-- Page 2: Enemy Corner & Auto Set
---------------------------------------------------------------------
local CornerPage = createTab("Corner & Set")
local CornerLayout = Instance.new("UIListLayout")
CornerLayout.Padding = UDim.new(0, 8)
CornerLayout.Parent = CornerPage

local setAutoCornerUI = addToggleRow(CornerPage, "Enemy Auto Corner (Key: G)", State.AutoCornerEnabled, function(v)
    State.AutoCornerEnabled = v
    MarkersDirty = true
end)

local setAutoSetUI = addToggleRow(CornerPage, "Auto Set Teammate (Key: F)", State.AutoSetEnabled, function(v)
    State.AutoSetEnabled = v
end)

addToggleRow(CornerPage, "Auto-Face Target (ShiftLock)", State.AutoFaceEnabled, function(v)
    State.AutoFaceEnabled = v
end)

addToggleRow(CornerPage, "Also Aim Camera", State.CameraFaceEnabled, function(v)
    State.CameraFaceEnabled = v
end)

addToggleRow(CornerPage, "Show Court Markers (Red=Enemy)", State.ShowCourtBounds, function(v)
    State.ShowCourtBounds = v
    MarkersDirty = true
end)

-- Mode & Axis Selector Row
do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 42)
    row.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    row.BackgroundTransparency = 0.15
    row.BorderSizePixel = 0
    row.Parent = CornerPage
    addCorner(row, 10)
    addStroke(row, Color3.fromRGB(50, 62, 90), 1, 0.45)

    local modes = { "Enemy Far", "Enemy Left", "Enemy Right", "Enemy Field" }
    local modeIdx = 1

    local modeBtn = Instance.new("TextButton")
    modeBtn.Size = UDim2.new(0.55, -8, 0, 28)
    modeBtn.Position = UDim2.fromOffset(8, 7)
    modeBtn.BackgroundColor3 = Color3.fromRGB(65, 115, 255)
    modeBtn.Font = Enum.Font.GothamBold
    modeBtn.Text = "Mode: " .. State.CornerMode
    modeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    modeBtn.TextSize = 11
    modeBtn.Parent = row
    addCorner(modeBtn, 7)

    local axisBtn = Instance.new("TextButton")
    axisBtn.Size = UDim2.new(0.45, -10, 0, 28)
    axisBtn.Position = UDim2.new(0.55, 2, 0, 7)
    axisBtn.BackgroundColor3 = Color3.fromRGB(130, 80, 225)
    axisBtn.Font = Enum.Font.GothamBold
    axisBtn.Text = "Net Axis: " .. State.SplitAxis
    axisBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    axisBtn.TextSize = 11
    axisBtn.Parent = row
    addCorner(axisBtn, 7)

    modeBtn.MouseButton1Click:Connect(function()
        modeIdx = (modeIdx % #modes) + 1
        State.CornerMode = modes[modeIdx]
        modeBtn.Text = "Mode: " .. State.CornerMode
    end)

    axisBtn.MouseButton1Click:Connect(function()
        State.SplitAxis = (State.SplitAxis == "Z") and "X" or "Z"
        axisBtn.Text = "Net Axis: " .. State.SplitAxis
        MarkersDirty = true
    end)
end

do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 38)
    row.BackgroundTransparency = 1
    row.Parent = CornerPage

    local setBtn = Instance.new("TextButton")
    setBtn.Size = UDim2.new(0.5, -4, 1, 0)
    setBtn.BackgroundColor3 = Color3.fromRGB(45, 90, 200)
    setBtn.Font = Enum.Font.GothamBold
    setBtn.Text = "Set Net Center = Me"
    setBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    setBtn.TextSize = 11
    setBtn.Parent = row
    addCorner(setBtn, 9)

    local detectBtn = Instance.new("TextButton")
    detectBtn.Size = UDim2.new(0.5, -4, 1, 0)
    detectBtn.Position = UDim2.new(0.5, 4, 0, 0)
    detectBtn.BackgroundColor3 = Color3.fromRGB(40, 145, 115)
    detectBtn.Font = Enum.Font.GothamBold
    detectBtn.Text = "Auto-Detect Court"
    detectBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    detectBtn.TextSize = 11
    detectBtn.Parent = row
    addCorner(detectBtn, 9)

    setBtn.MouseButton1Click:Connect(function()
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then
            State.FieldCenter = root.Position
            MarkersDirty = true
            setBtn.Text = "Net Center Saved ✓"
            task.delay(1.2, function()
                if setBtn and setBtn.Parent then setBtn.Text = "Set Net Center = Me" end
            end)
        end
    end)

    detectBtn.MouseButton1Click:Connect(function()
        local found, name = detectCourtInWorkspace()
        detectBtn.Text = found and ("Found: " .. name) or "Not Found (Use Manual)"
        task.delay(1.5, function()
            if detectBtn and detectBtn.Parent then detectBtn.Text = "Auto-Detect Court" end
        end)
    end)
end

addSliderRow(CornerPage, "Court Width", 20, 140, State.FieldWidth, function(v)
    State.FieldWidth = v
    MarkersDirty = true
end)

addSliderRow(CornerPage, "Court Length", 20, 180, State.FieldLength, function(v)
    State.FieldLength = v
    MarkersDirty = true
end)

addSliderRow(CornerPage, "Enemy Field Spread", 10, 65, State.SpreadAngle, function(v)
    State.SpreadAngle = v
end)

---------------------------------------------------------------------
-- Page 3: Hitbox & Safe Guard
---------------------------------------------------------------------
local HitboxPage = createTab("Hitbox & Safe")
local HitboxLayout = Instance.new("UIListLayout")
HitboxLayout.Padding = UDim.new(0, 8)
HitboxLayout.Parent = HitboxPage

addToggleRow(HitboxPage, "Ball Hitbox Expander (Low-Lag)", State.HitboxEnabled, function(v)
    State.HitboxEnabled = v
    syncBallHitboxesNow()
end)

addSliderRow(HitboxPage, "Ball Hitbox Size", 4, 26, State.HitboxSize, function(v)
    State.HitboxSize = v
    refreshExistingBoxProps()
end)

addSliderRow(HitboxPage, "Hitbox Transparency (%)", 30, 95, math.floor(State.HitboxTransparency * 100), function(v)
    State.HitboxTransparency = v / 100
    refreshExistingBoxProps()
end)

addToggleRow(HitboxPage, "Smooth Aim Guard (Anti-Snap)", State.SmoothAimGuard, function(v)
    State.SmoothAimGuard = v
end)

addToggleRow(HitboxPage, "Safe Hitbox Cap (Max 16)", State.SafeHitboxCap, function(v)
    State.SafeHitboxCap = v
    refreshExistingBoxProps()
end)

addToggleRow(HitboxPage, "Mobile Low-Lag Mode (No BG Anim)", State.LowLagMode, function(v)
    State.LowLagMode = v
    BgLayer.Visible = not v
end)

addToggleRow(HitboxPage, "Player Reach Sphere (Visual)", State.ReachSphereEnabled, function(v)
    State.ReachSphereEnabled = v
end)

addSliderRow(HitboxPage, "Reach Sphere Radius", 5, 22, State.ReachRadius, function(v)
    State.ReachRadius = v
end)

---------------------------------------------------------------------
-- Single Shared RenderStepped Loop (Zero-Lag Mobile Optimized)
---------------------------------------------------------------------
local orbAccum = 0
local lastSideSign = 0

RunService.RenderStepped:Connect(function(dt)
    -- 1. Sync active ball hitbox CFrames (O(1) per active ball)
    if State.HitboxEnabled then
        for ballPart, box in pairs(TrackedBallBoxes) do
            if ballPart and ballPart.Parent and box and box.Parent then
                box.CFrame = ballPart.CFrame
            else
                if box and box.Parent then box:Destroy() end
                TrackedBallBoxes[ballPart] = nil
            end
        end
    end

    -- 2. Throttled background orbs (20fps, skipped if hidden or LowLagMode)
    if MainFrame.Visible and not State.LowLagMode then
        orbAccum += dt
        if orbAccum >= 0.05 then
            local step = orbAccum
            orbAccum = 0
            local t = os.clock()
            BgGrad.Rotation = 135 + math.sin(t * 0.35) * 30
            for _, o in ipairs(Orbs) do
                local p = o.Frame.Position
                local nx = (p.X.Scale + o.SpeedX * step) % 1
                local ny = p.Y.Scale + o.SpeedY * step
                if ny < -0.2 then ny = 1.05 end
                o.Frame.Position = UDim2.fromScale(nx, ny)
            end
        end
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root then return end

    -- 3. Update court markers only when dirty or player crosses net
    local sideSign = (State.SplitAxis == "Z") and ((root.Position.Z >= State.FieldCenter.Z) and 1 or -1) or ((root.Position.X >= State.FieldCenter.X) and 1 or -1)
    if MarkersDirty or sideSign ~= lastSideSign then
        lastSideSign = sideSign
        MarkersDirty = false
        refreshCourtMarkers(root.Position)
    end

    -- 4. Reach Sphere
    if State.ReachSphereEnabled then
        if not reachPart or not reachPart.Parent then
            reachPart = Instance.new("Part")
            reachPart.Name = "VBLReachSphere"
            reachPart.Shape = Enum.PartType.Ball
            reachPart.Anchored = true
            reachPart.CanCollide = false
            reachPart.Material = Enum.Material.ForceField
            reachPart.Color = Color3.fromRGB(0, 225, 255)
            reachPart.Transparency = 0.65
            reachPart.Parent = workspace
        end
        local d = State.ReachRadius * 2
        if reachPart.Size.X ~= d then reachPart.Size = Vector3.new(d, d, d) end
        reachPart.CFrame = root.CFrame
    elseif reachPart then
        reachPart:Destroy()
        reachPart = nil
    end

    local alignedThisFrame = false

    -- 5. Enemy Auto Corner
    if State.AutoCornerEnabled then
        local dir = computeEnemyTargetDir(root.Position)
        if State.AutoFaceEnabled then
            applyShiftLockStyleFace(root, hum, dir)
            alignedThisFrame = true
        end
        if not previewPart or not previewPart.Parent then
            previewPart = Instance.new("Part")
            previewPart.Name = "AutoCornerPreview"
            previewPart.Anchored = true
            previewPart.CanCollide = false
            previewPart.Material = Enum.Material.Neon
            previewPart.Color = Color3.fromRGB(255, 85, 95)
            previewPart.Transparency = 0.3
            previewPart.Size = Vector3.new(0.28, 0.28, 18)
            previewPart.Parent = workspace
        end
        local startPos = root.Position + Vector3.new(0, 0.5, 0)
        local endPos = startPos + dir * 18
        previewPart.CFrame = CFrame.lookAt((startPos + endPos) * 0.5, endPos)
    elseif previewPart then
        previewPart:Destroy()
        previewPart = nil
    end

    -- 6. Auto Set
    if State.AutoSetEnabled then
        local targetPos = findNearestTeammatePos(root.Position) or State.FieldCenter
        local flatDir = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
        local dir = (flatDir.Magnitude > 0.1) and flatDir.Unit or root.CFrame.LookVector
        if State.AutoFaceEnabled and not alignedThisFrame then
            applyShiftLockStyleFace(root, hum, dir)
            alignedThisFrame = true
        end
        if not setPreviewPart or not setPreviewPart.Parent then
            setPreviewPart = Instance.new("Part")
            setPreviewPart.Name = "AutoSetPreview"
            setPreviewPart.Anchored = true
            setPreviewPart.CanCollide = false
            setPreviewPart.Material = Enum.Material.Neon
            setPreviewPart.Color = Color3.fromRGB(70, 245, 150)
            setPreviewPart.Transparency = 0.3
            setPreviewPart.Size = Vector3.new(0.26, 0.26, 14)
            setPreviewPart.Parent = workspace
        end
        local startPos = root.Position + Vector3.new(0, 2.2, 0)
        local endPos = startPos + dir * 14
        setPreviewPart.CFrame = CFrame.lookAt((startPos + endPos) * 0.5, endPos)
    elseif setPreviewPart then
        setPreviewPart:Destroy()
        setPreviewPart = nil
    end

    if not alignedThisFrame and hum and not hum.AutoRotate then
        hum.AutoRotate = true
    end
end)

---------------------------------------------------------------------
-- Global Keybinds
---------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == State.ToggleKey then
        toggleMenu()
    elseif input.KeyCode == State.CornerKey then
        State.AutoCornerEnabled = not State.AutoCornerEnabled
        MarkersDirty = true
        setAutoCornerUI(State.AutoCornerEnabled)
    elseif input.KeyCode == State.SetKey then
        State.AutoSetEnabled = not State.AutoSetEnabled
        setAutoSetUI(State.AutoSetEnabled)
    end
end)

switchTab("Visual Catalog")
