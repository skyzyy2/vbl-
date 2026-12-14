-- VBL Visual Catalog, Auto Corner, Auto Set & Hitbox (Luau)
-- Client-side visual skins/effects, animated UI background, court corner/set helper & ball hitbox expander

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
    HeadlessEnabled = false,
    KorbloxRightEnabled = false,
    KorbloxLeftEnabled = false,
    GhostBodyEnabled = false,

    SafeMode = true,
    AutoCornerEnabled = false,
    AutoSetEnabled = false,
    AlignCharacter = false,
    ShowCourtBounds = true,
    CornerMode = "Corners", -- "Corners" | "Opposite" | "Field"
    BackRedirect = true,
    SpreadAngle = 35,
    FieldWidth = 60,
    FieldLength = 100,
    FieldCenter = Vector3.new(0, 0, 0),

    HitboxEnabled = false,
    HitboxSize = 10,
    HitboxTransparency = 0.65,
    ReachSphereEnabled = false,
    ReachRadius = 12,
    BallIndicatorEnabled = true,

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
local OriginalBallSizes = {}

---------------------------------------------------------------------
-- Built-in Catalog Library
---------------------------------------------------------------------
local CatalogItems = {
    -- Avatar Cosmetics
    { Id = "avatar_headless", Name = "Headless", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(210, 220, 255), Action = "Headless" },
    { Id = "avatar_korblox_r", Name = "Korblox (Right)", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(70, 95, 215), Action = "KorbloxRight" },
    { Id = "avatar_korblox_l", Name = "Korblox (Left)", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(95, 75, 225), Action = "KorbloxLeft" },
    { Id = "avatar_ghost", Name = "Ghost ForceField", Category = "Avatar", Rarity = "Legendary", Primary = Color3.fromRGB(120, 240, 255), Action = "GhostBody" },

    -- Skins
    { Id = "skin_cyber", Name = "Cyber Cyan", Category = "Skin", Rarity = "Mythic", Primary = Color3.fromRGB(0, 230, 255), Secondary = Color3.fromRGB(160, 250, 255) },
    { Id = "skin_crimson", Name = "Crimson Flame", Category = "Skin", Rarity = "Legendary", Primary = Color3.fromRGB(255, 65, 65), Secondary = Color3.fromRGB(255, 175, 80) },
    { Id = "skin_void", Name = "Void Violet", Category = "Skin", Rarity = "Epic", Primary = Color3.fromRGB(165, 85, 255), Secondary = Color3.fromRGB(225, 180, 255) },
    { Id = "skin_emerald", Name = "Emerald Pulse", Category = "Skin", Rarity = "Rare", Primary = Color3.fromRGB(45, 235, 145), Secondary = Color3.fromRGB(175, 255, 215) },
    { Id = "skin_solar", Name = "Solar Gold", Category = "Skin", Rarity = "Mythic", Primary = Color3.fromRGB(255, 205, 55), Secondary = Color3.fromRGB(255, 242, 165) },
    { Id = "skin_frost", Name = "Frost Nova", Category = "Skin", Rarity = "Legendary", Primary = Color3.fromRGB(120, 200, 255), Secondary = Color3.fromRGB(235, 250, 255) },
    { Id = "skin_sakura", Name = "Sakura Blossom", Category = "Skin", Rarity = "Epic", Primary = Color3.fromRGB(255, 130, 195), Secondary = Color3.fromRGB(255, 220, 240) },
    { Id = "skin_obsidian", Name = "Obsidian Neon", Category = "Skin", Rarity = "Secret", Primary = Color3.fromRGB(25, 25, 35), Secondary = Color3.fromRGB(0, 255, 180) },

    -- Auras
    { Id = "aura_spark", Name = "Spark Aura", Category = "Aura", Rarity = "Legendary", Primary = Color3.fromRGB(255, 185, 55), Rate = 32, Speed = NumberRange.new(3, 6), Size = 0.55 },
    { Id = "aura_shadow", Name = "Shadow Mist", Category = "Aura", Rarity = "Epic", Primary = Color3.fromRGB(145, 70, 255), Rate = 26, Speed = NumberRange.new(1, 3), Size = 0.85 },
    { Id = "aura_inferno", Name = "Inferno Ring", Category = "Aura", Rarity = "Mythic", Primary = Color3.fromRGB(255, 80, 40), Rate = 42, Speed = NumberRange.new(4, 8), Size = 0.65 },
    { Id = "aura_glacier", Name = "Glacier Dust", Category = "Aura", Rarity = "Rare", Primary = Color3.fromRGB(140, 225, 255), Rate = 28, Speed = NumberRange.new(1, 4), Size = 0.5 },
    { Id = "aura_godspeed", Name = "Godspeed Bolt", Category = "Aura", Rarity = "Secret", Primary = Color3.fromRGB(255, 240, 95), Rate = 48, Speed = NumberRange.new(6, 11), Size = 0.45 },

    -- Trails
    { Id = "trail_neon", Name = "Neon Streak", Category = "Trail", Rarity = "Rare", Primary = Color3.fromRGB(0, 225, 255), Secondary = Color3.fromRGB(255, 255, 255), Lifetime = 0.45 },
    { Id = "trail_plasma", Name = "Plasma Ribbon", Category = "Trail", Rarity = "Epic", Primary = Color3.fromRGB(210, 75, 255), Secondary = Color3.fromRGB(80, 220, 255), Lifetime = 0.55 },
    { Id = "trail_ace", Name = "Ace Gold", Category = "Trail", Rarity = "Mythic", Primary = Color3.fromRGB(255, 210, 55), Secondary = Color3.fromRGB(255, 110, 40), Lifetime = 0.6 },
    { Id = "trail_crimson", Name = "Crimson Slash", Category = "Trail", Rarity = "Legendary", Primary = Color3.fromRGB(255, 50, 75), Secondary = Color3.fromRGB(40, 10, 15), Lifetime = 0.5 },

    -- Ball FX
    { Id = "ball_meteor", Name = "Meteor Ball", Category = "BallFX", Rarity = "Mythic", Primary = Color3.fromRGB(255, 105, 45), Secondary = Color3.fromRGB(255, 220, 90) },
    { Id = "ball_cyber", Name = "Cyber Ball", Category = "BallFX", Rarity = "Legendary", Primary = Color3.fromRGB(0, 235, 255), Secondary = Color3.fromRGB(190, 255, 255) },
    { Id = "ball_phantom", Name = "Phantom Ball", Category = "BallFX", Rarity = "Epic", Primary = Color3.fromRGB(165, 75, 255), Secondary = Color3.fromRGB(235, 190, 255) },
}

---------------------------------------------------------------------
-- Visuals Engine (Client-side)
---------------------------------------------------------------------
local function clearCategory(category)
    local list = ActiveVisuals[category]
    if not list then return end
    for _, inst in ipairs(list) do
        if inst and inst.Parent then
            inst:Destroy()
        end
    end
    ActiveVisuals[category] = {}

    if category == "Skin" then
        for part, color in pairs(OriginalColors) do
            if part and part.Parent then
                part.Color = color
            end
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
    State.HeadlessEnabled = false
    State.KorbloxRightEnabled = false
    State.KorbloxLeftEnabled = false
    State.GhostBodyEnabled = false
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

    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local emitter = Instance.new("ParticleEmitter")
    emitter.Name = "VBLCatalogAura"
    emitter.Color = ColorSequence.new(item.Primary, Color3.new(1, 1, 1))
    emitter.Rate = item.Rate or 30
    emitter.Lifetime = NumberRange.new(0.45, 0.95)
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

    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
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
    trail.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.05),
        NumberSequenceKeypoint.new(1, 1),
    })
    trail.Parent = root

    table.insert(ActiveVisuals.Trail, trail)
    table.insert(ActiveVisuals.Trail, a0)
    table.insert(ActiveVisuals.Trail, a1)
end

local function attachBallFXToPart(ballPart, item)
    if not ballPart or not ballPart:IsA("BasePart") then return end
    if ballPart:FindFirstChild("VBLBallHighlight") then return end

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

    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") and string.find(string.lower(obj.Name), "ball", 1, true) then
            attachBallFXToPart(obj, item)
        end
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

    local function hideKorbloxSide(side)
        local r15Names = { side .. "UpperLeg", side .. "LowerLeg", side .. "Foot" }
        for _, name in ipairs(r15Names) do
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
        if item.Action == "Headless" then
            State.HeadlessEnabled = not State.HeadlessEnabled
        elseif item.Action == "KorbloxRight" then
            State.KorbloxRightEnabled = not State.KorbloxRightEnabled
        elseif item.Action == "KorbloxLeft" then
            State.KorbloxLeftEnabled = not State.KorbloxLeftEnabled
        elseif item.Action == "GhostBody" then
            State.GhostBodyEnabled = not State.GhostBodyEnabled
        end
        applyAvatarCosmetics()
    elseif item.Category == "GameFX" and item.Template then
        clearCategory("Aura")
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then
            local clone = item.Template:Clone()
            clone.Parent = root
            table.insert(ActiveVisuals.Aura, clone)
        end
    end
end

LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.5)
    if State.SelectedSkin then applySkin(State.SelectedSkin) end
    if State.SelectedAura then applyAura(State.SelectedAura) end
    if State.SelectedTrail then applyTrail(State.SelectedTrail) end
    if State.HeadlessEnabled or State.KorbloxRightEnabled or State.KorbloxLeftEnabled or State.GhostBodyEnabled then
        applyAvatarCosmetics()
    end
end)

---------------------------------------------------------------------
-- Ball Hitbox Expander & Reach Sphere
---------------------------------------------------------------------
local function isBallPart(obj)
    return obj:IsA("BasePart") and string.find(string.lower(obj.Name), "ball", 1, true) ~= nil
end

local function updateBallHitboxes()
    for _, obj in ipairs(workspace:GetDescendants()) do
        if isBallPart(obj) then
            if State.HitboxEnabled then
                if not OriginalBallSizes[obj] then
                    OriginalBallSizes[obj] = {
                        Size = obj.Size,
                        Transparency = obj.Transparency,
                        CanCollide = obj.CanCollide,
                    }
                end
                obj.Size = Vector3.new(State.HitboxSize, State.HitboxSize, State.HitboxSize)
                obj.Transparency = State.HitboxTransparency
                obj.CanCollide = false
            elseif OriginalBallSizes[obj] then
                local orig = OriginalBallSizes[obj]
                obj.Size = orig.Size
                obj.Transparency = orig.Transparency
                obj.CanCollide = orig.CanCollide
                OriginalBallSizes[obj] = nil
            end
        end
    end
end

workspace.DescendantAdded:Connect(function(obj)
    if isBallPart(obj) then
        task.defer(function()
            if State.SelectedBallFX then
                attachBallFXToPart(obj, State.SelectedBallFX)
            end
            if State.HitboxEnabled then
                updateBallHitboxes()
            end
        end)
    end
end)

---------------------------------------------------------------------
-- Auto Corner, Auto Set & Court Logic
---------------------------------------------------------------------
local function getCourtCorners()
    local c = State.FieldCenter
    local hw = State.FieldWidth * 0.5
    local hl = State.FieldLength * 0.5
    return {
        c + Vector3.new( hw, 0,  hl),
        c + Vector3.new(-hw, 0,  hl),
        c + Vector3.new( hw, 0, -hl),
        c + Vector3.new(-hw, 0, -hl),
    }
end

local function detectCourtInWorkspace()
    local keywords = { "court", "arena", "net", "field" }
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") then
            local lower = string.lower(obj.Name)
            for _, kw in ipairs(keywords) do
                if string.find(lower, kw, 1, true) and obj.Size.X >= 20 and obj.Size.Z >= 20 then
                    State.FieldCenter = obj.Position
                    State.FieldWidth = math.clamp(math.floor(obj.Size.X), 20, 160)
                    State.FieldLength = math.clamp(math.floor(obj.Size.Z), 20, 200)
                    return true, obj.Name
                end
            end
        end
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

local function computeRedirectDirection(originPos, lookDir)
    local flatLook = Vector3.new(lookDir.X, 0, lookDir.Z)
    if flatLook.Magnitude < 0.001 then
        flatLook = Vector3.new(0, 0, -1)
    else
        flatLook = flatLook.Unit
    end

    if State.CornerMode == "Corners" or State.CornerMode == "Opposite" then
        local corners = getCourtCorners()
        local bestCorner = corners[1]
        local bestScore = -math.huge

        for _, corner in ipairs(corners) do
            local toCorner = Vector3.new(corner.X - originPos.X, 0, corner.Z - originPos.Z)
            if toCorner.Magnitude > 0.01 then
                local dir = toCorner.Unit
                local dot = dir:Dot(flatLook)
                local score = (State.CornerMode == "Opposite") and (-dot + toCorner.Magnitude * 0.005) or (State.BackRedirect and (-dot) or dot)
                if score > bestScore then
                    bestScore = score
                    bestCorner = corner
                end
            end
        end

        return Vector3.new(bestCorner.X - originPos.X, 0, bestCorner.Z - originPos.Z).Unit
    else
        local side = (os.clock() % 2 < 1) and -1 or 1
        local rad = math.rad(State.SpreadAngle * side)
        local baseDir = State.BackRedirect and (-flatLook) or flatLook
        local cosA, sinA = math.cos(rad), math.sin(rad)
        return Vector3.new(
            baseDir.X * cosA - baseDir.Z * sinA,
            0,
            baseDir.X * sinA + baseDir.Z * cosA
        ).Unit
    end
end

local previewPart, setPreviewPart, reachPart
local cornerMarkers = {}

local function clearCornerMarkers()
    for _, m in ipairs(cornerMarkers) do
        if m and m.Parent then m:Destroy() end
    end
    cornerMarkers = {}
end

local function updateCourtMarkers()
    if not (State.AutoCornerEnabled and State.ShowCourtBounds) then
        clearCornerMarkers()
        return
    end
    local corners = getCourtCorners()
    for i = 1, 4 do
        local m = cornerMarkers[i]
        if not m or not m.Parent then
            m = Instance.new("Part")
            m.Name = "VBLCornerMarker_" .. i
            m.Anchored = true
            m.CanCollide = false
            m.Material = Enum.Material.Neon
            m.Color = Color3.fromRGB(65, 145, 255)
            m.Transparency = 0.45
            m.Size = Vector3.new(1.5, 6, 1.5)
            m.Parent = workspace
            cornerMarkers[i] = m
        end
        m.Position = corners[i] + Vector3.new(0, 3, 0)
    end
end

RunService.RenderStepped:Connect(function()
    updateCourtMarkers()

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    -- Reach Sphere Visual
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
        reachPart.Size = Vector3.new(d, d, d)
        reachPart.CFrame = root.CFrame
    elseif reachPart then
        reachPart:Destroy()
        reachPart = nil
    end

    -- Auto Corner Preview
    if State.AutoCornerEnabled then
        local cam = workspace.CurrentCamera
        local refLook = cam and cam.CFrame.LookVector or root.CFrame.LookVector
        local dir = computeRedirectDirection(root.Position, refLook)

        if State.AlignCharacter and not State.SafeMode then
            root.CFrame = CFrame.lookAt(root.Position, root.Position + dir)
        end

        if not previewPart or not previewPart.Parent then
            previewPart = Instance.new("Part")
            previewPart.Name = "AutoCornerPreview"
            previewPart.Anchored = true
            previewPart.CanCollide = false
            previewPart.Material = Enum.Material.Neon
            previewPart.Color = Color3.fromRGB(0, 230, 255)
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

    -- Auto Set Preview (nearest teammate or court center/net)
    if State.AutoSetEnabled then
        local targetPos = findNearestTeammatePos(root.Position) or State.FieldCenter
        local flatDir = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
        local dir = (flatDir.Magnitude > 0.1) and flatDir.Unit or root.CFrame.LookVector

        if State.AlignCharacter and not State.SafeMode and not State.AutoCornerEnabled then
            root.CFrame = CFrame.lookAt(root.Position, root.Position + dir)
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
end)

---------------------------------------------------------------------
-- UI Builder with Animated Background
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

local MainFrame = Instance.new("Frame")
MainFrame.Size = UDim2.fromOffset(640, 460)
MainFrame.Position = UDim2.new(0.5, -320, 0.5, -230)
MainFrame.BackgroundColor3 = Color3.fromRGB(13, 15, 24)
MainFrame.BorderSizePixel = 0
MainFrame.ClipsDescendants = true
MainFrame.Parent = ScreenGui
addCorner(MainFrame, 14)
addStroke(MainFrame, Color3.fromRGB(95, 140, 255), 1.4, 0.35)

local BgGrad = Instance.new("UIGradient")
BgGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(24, 30, 52)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(15, 18, 30)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(28, 18, 46)),
})
BgGrad.Rotation = 135
BgGrad.Parent = MainFrame

-- Animated Background Layer (drifting glowing orbs + rotating gradient)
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

for i = 1, 16 do
    local size = math.random(26, 95)
    local orb = Instance.new("Frame")
    orb.Size = UDim2.fromOffset(size, size)
    orb.Position = UDim2.fromScale(math.random() * 0.95, math.random() * 0.95)
    orb.BackgroundColor3 = orbPalette[(i % #orbPalette) + 1]
    orb.BackgroundTransparency = 0.86
    orb.BorderSizePixel = 0
    orb.ZIndex = 0
    orb.Parent = BgLayer
    addCorner(orb, size)

    table.insert(Orbs, {
        Frame = orb,
        SpeedX = (math.random() - 0.5) * 0.04,
        SpeedY = -math.random(15, 40) * 0.001,
        Phase = math.random() * math.pi * 2,
    })
end

RunService.RenderStepped:Connect(function(dt)
    if not MainFrame.Visible then return end
    local t = os.clock()
    BgGrad.Rotation = 135 + math.sin(t * 0.35) * 35
    for _, o in ipairs(Orbs) do
        local p = o.Frame.Position
        local nx = (p.X.Scale + o.SpeedX * dt) % 1
        local ny = p.Y.Scale + o.SpeedY * dt
        if ny < -0.2 then ny = 1.05 end
        o.Frame.Position = UDim2.fromScale(nx, ny)
        o.Frame.BackgroundTransparency = 0.82 + math.sin(t * 1.4 + o.Phase) * 0.08
    end
end)

local TopBar = Instance.new("Frame")
TopBar.Size = UDim2.new(1, 0, 0, 50)
TopBar.BackgroundColor3 = Color3.fromRGB(20, 24, 38)
TopBar.BackgroundTransparency = 0.2
TopBar.BorderSizePixel = 0
TopBar.ZIndex = 2
TopBar.Parent = MainFrame
addCorner(TopBar, 14)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -170, 1, 0)
Title.Position = UDim2.fromOffset(18, 0)
Title.BackgroundTransparency = 1
Title.Font = Enum.Font.GothamBold
Title.Text = "VBL VISUAL CATALOG  •  AUTO SET & HITBOX"
Title.TextColor3 = Color3.fromRGB(238, 244, 255)
Title.TextSize = 14
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.ZIndex = 2
Title.Parent = TopBar

local HintLbl = Instance.new("TextLabel")
HintLbl.Size = UDim2.fromOffset(105, 24)
HintLbl.Position = UDim2.new(1, -152, 0.5, -12)
HintLbl.BackgroundColor3 = Color3.fromRGB(30, 35, 52)
HintLbl.Font = Enum.Font.GothamSemibold
HintLbl.Text = "RShift: Hide"
HintLbl.TextColor3 = Color3.fromRGB(165, 180, 210)
HintLbl.TextSize = 11
HintLbl.ZIndex = 2
HintLbl.Parent = TopBar
addCorner(HintLbl, 6)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.fromOffset(30, 30)
CloseBtn.Position = UDim2.new(1, -40, 0.5, -15)
CloseBtn.BackgroundColor3 = Color3.fromRGB(38, 43, 60)
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.Text = "×"
CloseBtn.TextColor3 = Color3.fromRGB(220, 228, 245)
CloseBtn.TextSize = 18
CloseBtn.ZIndex = 2
CloseBtn.Parent = TopBar
addCorner(CloseBtn, 8)

CloseBtn.MouseButton1Click:Connect(function()
    MainFrame.Visible = false
end)

do
    local dragging, dragStart, startPos
    TopBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = input.Position
            startPos = MainFrame.Position
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - dragStart
            MainFrame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)
end

-- Tabs
local TabBar = Instance.new("Frame")
TabBar.Size = UDim2.new(0, 152, 1, -66)
TabBar.Position = UDim2.fromOffset(12, 58)
TabBar.BackgroundColor3 = Color3.fromRGB(19, 22, 34)
TabBar.BackgroundTransparency = 0.25
TabBar.BorderSizePixel = 0
TabBar.ZIndex = 2
TabBar.Parent = MainFrame
addCorner(TabBar, 10)
addStroke(TabBar, Color3.fromRGB(50, 60, 90), 1, 0.4)

local TabList = Instance.new("UIListLayout")
TabList.Padding = UDim.new(0, 8)
TabList.Parent = TabBar

local TabPad = Instance.new("UIPadding")
TabPad.PaddingTop = UDim.new(0, 10)
TabPad.PaddingLeft = UDim.new(0, 10)
TabPad.PaddingRight = UDim.new(0, 10)
TabPad.Parent = TabBar

local ContentHolder = Instance.new("Frame")
ContentHolder.Size = UDim2.new(1, -186, 1, -66)
ContentHolder.Position = UDim2.fromOffset(174, 58)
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
        TweenService:Create(btn, TweenInfo.new(0.18), {
            BackgroundColor3 = active and Color3.fromRGB(65, 115, 255) or Color3.fromRGB(30, 34, 48),
            TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(175, 185, 210),
        }):Play()
    end
end

local function createTab(name)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 36)
    btn.BackgroundColor3 = Color3.fromRGB(30, 34, 48)
    btn.Font = Enum.Font.GothamSemibold
    btn.Text = name
    btn.TextColor3 = Color3.fromRGB(175, 185, 210)
    btn.TextSize = 13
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

    btn.MouseButton1Click:Connect(function()
        switchTab(name)
    end)

    return page
end

-- Shared UI Row Builders
local function addToggleRow(parentPage, labelText, initial, callback)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 44)
    row.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    row.BackgroundTransparency = 0.15
    row.BorderSizePixel = 0
    row.Parent = parentPage
    addCorner(row, 10)
    addStroke(row, Color3.fromRGB(50, 62, 90), 1, 0.45)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -100, 1, 0)
    lbl.Position = UDim2.fromOffset(14, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamSemibold
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(230, 236, 250)
    lbl.TextSize = 13
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(72, 28)
    btn.Position = UDim2.new(1, -84, 0.5, -14)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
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
    row.Size = UDim2.new(1, -8, 0, 56)
    row.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    row.BackgroundTransparency = 0.15
    row.BorderSizePixel = 0
    row.Parent = parentPage
    addCorner(row, 10)
    addStroke(row, Color3.fromRGB(50, 62, 90), 1, 0.45)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -28, 0, 22)
    lbl.Position = UDim2.fromOffset(14, 6)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamSemibold
    lbl.Text = string.format("%s: %s", labelText, tostring(initialVal))
    lbl.TextColor3 = Color3.fromRGB(230, 236, 250)
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -28, 0, 8)
    track.Position = UDim2.fromOffset(14, 34)
    track.BackgroundColor3 = Color3.fromRGB(38, 44, 62)
    track.BorderSizePixel = 0
    track.Parent = row
    addCorner(track, 4)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.fromScale((initialVal - minVal) / (maxVal - minVal), 1)
    fill.BackgroundColor3 = Color3.fromRGB(65, 115, 255)
    fill.BorderSizePixel = 0
    fill.Parent = track
    addCorner(fill, 4)

    local sliding = false
    local function updateFromX(x)
        local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local val = math.floor(minVal + (maxVal - minVal) * rel + 0.5)
        fill.Size = UDim2.fromScale(rel, 1)
        lbl.Text = string.format("%s: %d", labelText, val)
        callback(val)
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            sliding = true
            updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if sliding and input.UserInputType == Enum.UserInputType.MouseMovement then
            updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            sliding = false
        end
    end)
end

---------------------------------------------------------------------
-- Page 1: Visual Catalog
---------------------------------------------------------------------
local CatalogPage = createTab("Visual Catalog")

local SearchBox = Instance.new("TextBox")
SearchBox.Size = UDim2.new(1, -124, 0, 34)
SearchBox.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
SearchBox.PlaceholderText = "Search Headless, Korblox, skins..."
SearchBox.PlaceholderColor3 = Color3.fromRGB(120, 130, 155)
SearchBox.Text = ""
SearchBox.TextColor3 = Color3.fromRGB(235, 240, 255)
SearchBox.Font = Enum.Font.Gotham
SearchBox.TextSize = 13
SearchBox.ClearTextOnFocus = false
SearchBox.Parent = CatalogPage
addCorner(SearchBox, 8)
addStroke(SearchBox, Color3.fromRGB(50, 60, 85), 1, 0.4)

local ResetAllBtn = Instance.new("TextButton")
ResetAllBtn.Size = UDim2.fromOffset(108, 34)
ResetAllBtn.Position = UDim2.new(1, -116, 0, 0)
ResetAllBtn.BackgroundColor3 = Color3.fromRGB(190, 55, 65)
ResetAllBtn.Font = Enum.Font.GothamBold
ResetAllBtn.Text = "Reset All"
ResetAllBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
ResetAllBtn.TextSize = 12
ResetAllBtn.Parent = CatalogPage
addCorner(ResetAllBtn, 8)
ResetAllBtn.MouseButton1Click:Connect(clearAllVisuals)

local FilterBar = Instance.new("Frame")
FilterBar.Size = UDim2.new(1, -8, 0, 32)
FilterBar.Position = UDim2.fromOffset(0, 42)
FilterBar.BackgroundTransparency = 1
FilterBar.Parent = CatalogPage

local FilterLayout = Instance.new("UIListLayout")
FilterLayout.FillDirection = Enum.FillDirection.Horizontal
FilterLayout.Padding = UDim.new(0, 5)
FilterLayout.Parent = FilterBar

local GridHolder = Instance.new("Frame")
GridHolder.Size = UDim2.new(1, 0, 0, 0)
GridHolder.Position = UDim2.fromOffset(0, 82)
GridHolder.AutomaticSize = Enum.AutomaticSize.Y
GridHolder.BackgroundTransparency = 1
GridHolder.Parent = CatalogPage

local CatalogGrid = Instance.new("UIGridLayout")
CatalogGrid.CellSize = UDim2.fromOffset(210, 108)
CatalogGrid.CellPadding = UDim2.fromOffset(10, 10)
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
    pill.Size = UDim2.fromOffset(58, 28)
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
createFilterPill("Avatar", "Avatar")
createFilterPill("Skins", "Skin")
createFilterPill("Auras", "Aura")
createFilterPill("Trails", "Trail")
createFilterPill("Ball FX", "BallFX")
createFilterPill("Game FX", "GameFX")

local function addCatalogCard(item)
    local card = Instance.new("Frame")
    card.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    card.BackgroundTransparency = 0.12
    card.BorderSizePixel = 0
    card.Parent = GridHolder
    addCorner(card, 10)
    addStroke(card, item.Primary or Color3.fromRGB(80, 130, 255), 1, 0.45)

    local swatch = Instance.new("Frame")
    swatch.Size = UDim2.fromOffset(10, 84)
    swatch.Position = UDim2.fromOffset(10, 12)
    swatch.BackgroundColor3 = item.Primary or Color3.fromRGB(80, 130, 255)
    swatch.BorderSizePixel = 0
    swatch.Parent = card
    addCorner(swatch, 5)

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Size = UDim2.new(1, -32, 0, 22)
    nameLbl.Position = UDim2.fromOffset(28, 12)
    nameLbl.BackgroundTransparency = 1
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.Text = item.Name
    nameLbl.TextColor3 = Color3.fromRGB(240, 245, 255)
    nameLbl.TextSize = 14
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left
    nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    nameLbl.Parent = card

    local subLbl = Instance.new("TextLabel")
    subLbl.Size = UDim2.new(1, -32, 0, 18)
    subLbl.Position = UDim2.fromOffset(28, 34)
    subLbl.BackgroundTransparency = 1
    subLbl.Font = Enum.Font.Gotham
    subLbl.Text = item.Category .. " • " .. (item.Rarity or "Custom")
    subLbl.TextColor3 = Color3.fromRGB(155, 165, 190)
    subLbl.TextSize = 12
    subLbl.TextXAlignment = Enum.TextXAlignment.Left
    subLbl.Parent = card

    local applyBtn = Instance.new("TextButton")
    applyBtn.Size = UDim2.new(1, -38, 0, 28)
    applyBtn.Position = UDim2.fromOffset(28, 68)
    applyBtn.BackgroundColor3 = Color3.fromRGB(50, 95, 220)
    applyBtn.Font = Enum.Font.GothamSemibold
    applyBtn.Text = "Equip Visual"
    applyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    applyBtn.TextSize = 12
    applyBtn.Parent = card
    addCorner(applyBtn, 7)

    applyBtn.MouseButton1Click:Connect(function()
        applyCatalogItem(item)
        applyBtn.Text = "Applied ✓"
        task.delay(1.0, function()
            if applyBtn and applyBtn.Parent then
                applyBtn.Text = "Equip Visual"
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

do
    local seen = {}
    local addedCount = 0
    for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
        if addedCount >= 18 then break end
        if (obj:IsA("ParticleEmitter") or obj:IsA("Trail")) and not seen[obj.Name] then
            seen[obj.Name] = true
            addedCount += 1
            addCatalogCard({
                Id = "gamefx_" .. obj.Name,
                Name = obj.Name,
                Category = "GameFX",
                Rarity = obj.ClassName,
                Primary = Color3.fromRGB(110, 190, 255),
                Template = obj,
            })
        end
    end
end

SearchBox:GetPropertyChangedSignal("Text"):Connect(refreshCatalogVisibility)

---------------------------------------------------------------------
-- Page 2: Auto Corner & Auto Set
---------------------------------------------------------------------
local CornerPage = createTab("Corner & Set")
local CornerLayout = Instance.new("UIListLayout")
CornerLayout.Padding = UDim.new(0, 10)
CornerLayout.Parent = CornerPage

local setAutoCornerUI = addToggleRow(CornerPage, "Auto Corner Preview (Key: G)", State.AutoCornerEnabled, function(v)
    State.AutoCornerEnabled = v
end)

local setAutoSetUI = addToggleRow(CornerPage, "Auto Set Teammate Aim (Key: F)", State.AutoSetEnabled, function(v)
    State.AutoSetEnabled = v
end)

addToggleRow(CornerPage, "Safe Mode (Visuals Only, No CFrame)", State.SafeMode, function(v)
    State.SafeMode = v
end)

addToggleRow(CornerPage, "Auto-Align Character", State.AlignCharacter, function(v)
    State.AlignCharacter = v
end)

addToggleRow(CornerPage, "Show 4 Corner Markers", State.ShowCourtBounds, function(v)
    State.ShowCourtBounds = v
end)

addToggleRow(CornerPage, "Redirect Back / Away", State.BackRedirect, function(v)
    State.BackRedirect = v
end)

do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 44)
    row.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
    row.BackgroundTransparency = 0.15
    row.BorderSizePixel = 0
    row.Parent = CornerPage
    addCorner(row, 10)
    addStroke(row, Color3.fromRGB(50, 62, 90), 1, 0.45)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -140, 1, 0)
    lbl.Position = UDim2.fromOffset(14, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamSemibold
    lbl.Text = "Distribution Mode"
    lbl.TextColor3 = Color3.fromRGB(230, 236, 250)
    lbl.TextSize = 13
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local modes = { "Corners", "Opposite", "Field" }
    local modeIdx = 1

    local modeBtn = Instance.new("TextButton")
    modeBtn.Size = UDim2.fromOffset(110, 28)
    modeBtn.Position = UDim2.new(1, -122, 0.5, -14)
    modeBtn.BackgroundColor3 = Color3.fromRGB(65, 115, 255)
    modeBtn.Font = Enum.Font.GothamBold
    modeBtn.Text = State.CornerMode
    modeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    modeBtn.TextSize = 12
    modeBtn.Parent = row
    addCorner(modeBtn, 7)

    modeBtn.MouseButton1Click:Connect(function()
        modeIdx = (modeIdx % #modes) + 1
        State.CornerMode = modes[modeIdx]
        modeBtn.Text = State.CornerMode
    end)
end

do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 40)
    row.BackgroundTransparency = 1
    row.Parent = CornerPage

    local setBtn = Instance.new("TextButton")
    setBtn.Size = UDim2.new(0.5, -4, 1, 0)
    setBtn.BackgroundColor3 = Color3.fromRGB(45, 90, 200)
    setBtn.Font = Enum.Font.GothamBold
    setBtn.Text = "Set Center = My Pos"
    setBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    setBtn.TextSize = 12
    setBtn.Parent = row
    addCorner(setBtn, 10)

    local detectBtn = Instance.new("TextButton")
    detectBtn.Size = UDim2.new(0.5, -4, 1, 0)
    detectBtn.Position = UDim2.new(0.5, 4, 0, 0)
    detectBtn.BackgroundColor3 = Color3.fromRGB(40, 145, 115)
    detectBtn.Font = Enum.Font.GothamBold
    detectBtn.Text = "Auto-Detect Court"
    detectBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    detectBtn.TextSize = 12
    detectBtn.Parent = row
    addCorner(detectBtn, 10)

    setBtn.MouseButton1Click:Connect(function()
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then
            State.FieldCenter = root.Position
            setBtn.Text = "Center Updated ✓"
            task.delay(1.2, function()
                if setBtn and setBtn.Parent then setBtn.Text = "Set Center = My Pos" end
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

addSliderRow(CornerPage, "Court Width", 20, 160, State.FieldWidth, function(v)
    State.FieldWidth = v
end)

addSliderRow(CornerPage, "Court Length", 20, 200, State.FieldLength, function(v)
    State.FieldLength = v
end)

addSliderRow(CornerPage, "Field Spread Angle", 10, 80, State.SpreadAngle, function(v)
    State.SpreadAngle = v
end)

---------------------------------------------------------------------
-- Page 3: Hitbox & Reach
---------------------------------------------------------------------
local HitboxPage = createTab("Hitbox & Ball")
local HitboxLayout = Instance.new("UIListLayout")
HitboxLayout.Padding = UDim.new(0, 10)
HitboxLayout.Parent = HitboxPage

addToggleRow(HitboxPage, "Ball Hitbox Expander", State.HitboxEnabled, function(v)
    State.HitboxEnabled = v
    updateBallHitboxes()
end)

addSliderRow(HitboxPage, "Ball Hitbox Size", 4, 28, State.HitboxSize, function(v)
    State.HitboxSize = v
    if State.HitboxEnabled then updateBallHitboxes() end
end)

addSliderRow(HitboxPage, "Hitbox Transparency (%)", 20, 95, math.floor(State.HitboxTransparency * 100), function(v)
    State.HitboxTransparency = v / 100
    if State.HitboxEnabled then updateBallHitboxes() end
end)

addToggleRow(HitboxPage, "Player Reach Sphere (Visual)", State.ReachSphereEnabled, function(v)
    State.ReachSphereEnabled = v
end)

addSliderRow(HitboxPage, "Reach Sphere Radius", 5, 25, State.ReachRadius, function(v)
    State.ReachRadius = v
end)

---------------------------------------------------------------------
-- Global Keybinds
---------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == State.ToggleKey then
        MainFrame.Visible = not MainFrame.Visible
    elseif input.KeyCode == State.CornerKey then
        State.AutoCornerEnabled = not State.AutoCornerEnabled
        setAutoCornerUI(State.AutoCornerEnabled)
    elseif input.KeyCode == State.SetKey then
        State.AutoSetEnabled = not State.AutoSetEnabled
        setAutoSetUI(State.AutoSetEnabled)
    end
end)

switchTab("Visual Catalog")
