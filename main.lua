-- VBL HUB v8 (Luau) - Aurora Glass Esports UI (Mobile & PC)
-- Added: Opponent & Teammate ESP, Mobile Quick-Action Buttons (CRN/SET/RCV), Line Shot & Cross Cut presets
-- Plus: Auto Receive, Auto Jump, Ball Trajectory Arc ESP, Landing Ring, Low-Lag CLIENT_BALL Hitbox & VBL Balls/ScoreFX

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local function getGuiParent()
    local ok, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if ok and coreGui then
        local testOk = pcall(function()
            local f = Instance.new("Folder")
            f.Parent = coreGui
            f:Destroy()
        end)
        if testOk then return coreGui end
    end
    return PlayerGui
end

local UI_NAME = "VBLHubV8"
local guiParent = getGuiParent()
for _, oldName in ipairs({ "VisualCatalogUI", "VBLVisualCatalogUI", "VBLHubV4", "VBLHubV5", "VBLHubV6", "VBLHubV7", UI_NAME }) do
    if guiParent:FindFirstChild(oldName) then
        guiParent[oldName]:Destroy()
    end
end

---------------------------------------------------------------------
-- State & Config
---------------------------------------------------------------------
local State = {
    -- Visuals
    SelectedAura = nil,
    SelectedTrail = nil,
    SelectedBallFX = nil,
    SelectedGameBallSkin = nil,
    SelectedGameScoreFX = nil,
    HeadlessEnabled = false,
    KorbloxRightEnabled = false,
    KorbloxLeftEnabled = false,
    HaloEnabled = false,
    JumpBurstEnabled = false,

    -- Auto Play & Smart Aim
    AutoReceiveEnabled = false,  -- Auto-walk to predicted landing spot on your side
    AutoJumpEnabled = false,     -- Auto-jump when ball is in spike window
    AutoCornerEnabled = false,
    AutoSetEnabled = false,
    AutoFaceOnHitOnly = true,
    HitRange = 18,
    ShowCourtBounds = true,
    CornerMode = "Auto Smart",
    SplitAxis = "Z",
    FieldWidth = 56,
    FieldLength = 104,
    FieldCenter = Vector3.new(0, 0, 0),
    FloorY = 0,

    -- ESP & Hitbox
    LandingPredictorEnabled = true,
    TrajectoryLineEnabled = true,
    PlayerEspEnabled = false,
    QuickButtonsEnabled = true,
    HitboxEnabled = false,
    HitboxSize = 10,
    HitboxTransparency = 0.72,
    ReachSphereEnabled = false,
    ReachRadius = 12,

    -- Movement & Safe Guard
    CustomSpeedEnabled = false,
    WalkSpeed = 24,
    CustomJumpEnabled = false,
    JumpPower = 65,
    SmoothAimGuard = true,
    SafeHitboxCap = true,

    ToggleKey = Enum.KeyCode.RightShift,
    CornerKey = Enum.KeyCode.G,
    SetKey = Enum.KeyCode.F,
}

local ActiveVisuals = { Aura = {}, Trail = {}, BallFX = {}, Avatar = {} }
local OriginalAvatarProps = {}
local TrackedBallBoxes = {}
local HiddenBallOriginals = {}
local MarkersDirty = true
local DefaultWalkSpeed, DefaultJumpPower = 16, 50

---------------------------------------------------------------------
-- Built-in Presets
---------------------------------------------------------------------
local CatalogItems = {
    { Id = "avatar_headless", Name = "Headless", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(210, 225, 255), Action = "Headless" },
    { Id = "avatar_korblox_r", Name = "Korblox (Right)", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(75, 110, 240), Action = "KorbloxRight" },
    { Id = "avatar_korblox_l", Name = "Korblox (Left)", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(115, 85, 245), Action = "KorbloxLeft" },
    { Id = "avatar_halo", Name = "Emerald Halo", Category = "Avatar", Rarity = "Mythic", Primary = Color3.fromRGB(0, 235, 165), Action = "Halo" },
    { Id = "avatar_jumpburst", Name = "Jump Spike Burst", Category = "Avatar", Rarity = "Secret", Primary = Color3.fromRGB(0, 255, 185), Action = "JumpBurst" },

    { Id = "ball_emerald", Name = "Emerald Glow", Category = "BallFX", Rarity = "Mythic", Primary = Color3.fromRGB(0, 235, 165), Secondary = Color3.fromRGB(185, 255, 235) },
    { Id = "ball_meteor", Name = "Meteor Flame", Category = "BallFX", Rarity = "Mythic", Primary = Color3.fromRGB(255, 105, 45), Secondary = Color3.fromRGB(255, 220, 90) },
    { Id = "ball_cyber", Name = "Cyber Pulse", Category = "BallFX", Rarity = "Legendary", Primary = Color3.fromRGB(0, 210, 255), Secondary = Color3.fromRGB(180, 250, 255) },
    { Id = "ball_void", Name = "Void Phantom", Category = "BallFX", Rarity = "Epic", Primary = Color3.fromRGB(170, 80, 255), Secondary = Color3.fromRGB(235, 195, 255) },

    { Id = "aura_emerald", Name = "Emerald Surge", Category = "Aura", Rarity = "Mythic", Primary = Color3.fromRGB(0, 235, 165), Rate = 28, Speed = NumberRange.new(3, 7), Size = 0.55 },
    { Id = "aura_godspeed", Name = "Godspeed Bolt", Category = "Aura", Rarity = "Secret", Primary = Color3.fromRGB(255, 240, 95), Rate = 34, Speed = NumberRange.new(6, 10), Size = 0.45 },
    { Id = "trail_emerald", Name = "Neon Mint Trail", Category = "Trail", Rarity = "Mythic", Primary = Color3.fromRGB(0, 235, 165), Secondary = Color3.fromRGB(0, 185, 255), Lifetime = 0.5 },
    { Id = "trail_ace", Name = "Ace Gold Trail", Category = "Trail", Rarity = "Mythic", Primary = Color3.fromRGB(255, 210, 55), Secondary = Color3.fromRGB(255, 110, 40), Lifetime = 0.55 },
}

---------------------------------------------------------------------
-- Fast Zero-Lag Ball Detection (CLIENT_BALL + Top-Level Workspace)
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
            if root then table.insert(list, root) end
        elseif child:IsA("BasePart") and string.sub(child.Name, 1, 3) ~= "VBL" then
            local lower = string.lower(child.Name)
            if string.find(lower, "client_ball", 1, true) or string.find(lower, "ball", 1, true) then
                table.insert(list, child)
            end
        end
    end
    return list
end

local function getClosestBall(originPos)
    local bestPart, bestDist = nil, math.huge
    for _, ball in ipairs(getTopLevelBalls()) do
        if ball and ball.Parent then
            local d = (ball.Position - originPos).Magnitude
            if d < bestDist then
                bestDist = d
                bestPart = ball
            end
        end
    end
    return bestPart, bestDist
end

---------------------------------------------------------------------
-- Visuals Engine (In-Game Ball Skins & ScoreEffects + Presets)
---------------------------------------------------------------------
local function restoreHiddenBallVisuals()
    for part, origTrans in pairs(HiddenBallOriginals) do
        pcall(function() if part and part.Parent then part.Transparency = origTrans end end)
    end
    HiddenBallOriginals = {}
end

local function clearCategory(category)
    local list = ActiveVisuals[category]
    if not list then return end
    for _, inst in ipairs(list) do
        pcall(function() if inst and inst.Parent then inst:Destroy() end end)
    end
    ActiveVisuals[category] = {}

    if category == "BallFX" then
        restoreHiddenBallVisuals()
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
    for cat in pairs(ActiveVisuals) do clearCategory(cat) end
    State.SelectedAura = nil
    State.SelectedTrail = nil
    State.SelectedBallFX = nil
    State.SelectedGameBallSkin = nil
    State.SelectedGameScoreFX = nil
    State.HeadlessEnabled = false
    State.KorbloxRightEnabled = false
    State.KorbloxLeftEnabled = false
    State.HaloEnabled = false
    State.JumpBurstEnabled = false
end

local function playScoreFXAt(position)
    local tmpl = State.SelectedGameScoreFX
    if not tmpl then return end
    pcall(function()
        local anchor = Instance.new("Part")
        anchor.Name = "VBLScoreFXAnchor"
        anchor.Anchored = true
        anchor.CanCollide = false
        anchor.Transparency = 1
        anchor.Size = Vector3.new(1, 1, 1)
        anchor.Position = position
        anchor.Parent = workspace

        local clone = tmpl:Clone()
        if clone:IsA("BasePart") then
            clone.Anchored = true; clone.CanCollide = false
            clone.CFrame = CFrame.new(position)
            clone.Parent = anchor
        elseif clone:IsA("Model") then
            for _, p in ipairs(clone:GetDescendants()) do
                if p:IsA("BasePart") then p.Anchored = true; p.CanCollide = false end
            end
            clone:PivotTo(CFrame.new(position))
            clone.Parent = anchor
        else
            clone.Parent = anchor
        end

        for _, d in ipairs(anchor:GetDescendants()) do
            if d:IsA("ParticleEmitter") then d:Emit(math.max(d.Rate, 28))
            elseif d:IsA("Sound") then d:Play() end
        end

        task.delay(2.5, function() if anchor and anchor.Parent then anchor:Destroy() end end)
    end)
end

local function applyGameBallSkinToPart(ballPart, template)
    if not ballPart or not ballPart.Parent or not template then return end
    pcall(function()
        if ballPart:FindFirstChild("VBLGameBallSkin") then ballPart.VBLGameBallSkin:Destroy() end
        local clone = template:Clone()
        clone.Name = "VBLGameBallSkin"

        if clone:IsA("BasePart") then
            if not HiddenBallOriginals[ballPart] then HiddenBallOriginals[ballPart] = ballPart.Transparency end
            ballPart.Transparency = 1
            clone.CanCollide = false; clone.CanTouch = false; clone.CanQuery = false
            clone.Massless = true; clone.Anchored = false
            clone.CFrame = ballPart.CFrame
            local weld = Instance.new("WeldConstraint")
            weld.Part0 = ballPart; weld.Part1 = clone; weld.Parent = clone
            clone.Parent = ballPart
        elseif clone:IsA("Model") then
            local primary = clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart", true)
            if primary then
                if not HiddenBallOriginals[ballPart] then HiddenBallOriginals[ballPart] = ballPart.Transparency end
                ballPart.Transparency = 1
                for _, p in ipairs(clone:GetDescendants()) do
                    if p:IsA("BasePart") then
                        p.CanCollide = false; p.CanTouch = false; p.CanQuery = false
                        p.Massless = true; p.Anchored = false
                    end
                end
                clone:PivotTo(ballPart.CFrame)
                local weld = Instance.new("WeldConstraint")
                weld.Part0 = ballPart; weld.Part1 = primary; weld.Parent = primary
                clone.Parent = ballPart
            else
                clone:Destroy(); return
            end
        else
            clone.Parent = ballPart
        end
        table.insert(ActiveVisuals.BallFX, clone)
    end)
end

local function attachBallFXToPart(ballPart, item)
    if not ballPart or not ballPart:IsA("BasePart") or ballPart:FindFirstChild("VBLBallHighlight") then return end
    local hl = Instance.new("Highlight")
    hl.Name = "VBLBallHighlight"
    hl.FillColor = item.Primary; hl.OutlineColor = item.Secondary
    hl.FillTransparency = 0.55; hl.OutlineTransparency = 0
    hl.Adornee = ballPart; hl.Parent = ballPart

    local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 0.8, 0); a0.Parent = ballPart
    local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -0.8, 0); a1.Parent = ballPart
    local trail = Instance.new("Trail")
    trail.Name = "VBLBallTrail"; trail.Attachment0 = a0; trail.Attachment1 = a1
    trail.Color = ColorSequence.new(item.Primary, item.Secondary)
    trail.Lifetime = 0.45; trail.LightEmission = 0.8; trail.Parent = ballPart

    table.insert(ActiveVisuals.BallFX, hl); table.insert(ActiveVisuals.BallFX, trail)
    table.insert(ActiveVisuals.BallFX, a0); table.insert(ActiveVisuals.BallFX, a1)
end

local function applyBallFX(item)
    clearCategory("BallFX")
    State.SelectedBallFX = item
    for _, ball in ipairs(getTopLevelBalls()) do attachBallFXToPart(ball, item) end
end

local function applyAura(item)
    clearCategory("Aura")
    State.SelectedAura = item
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local emitter = Instance.new("ParticleEmitter")
    emitter.Name = "VBLCatalogAura"
    emitter.Color = ColorSequence.new(item.Primary, Color3.new(1, 1, 1))
    emitter.Rate = item.Rate or 26; emitter.Lifetime = NumberRange.new(0.45, 0.9)
    emitter.Speed = item.Speed or NumberRange.new(2, 5)
    emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, item.Size or 0.55), NumberSequenceKeypoint.new(1, 0) })
    emitter.LightEmission = 0.65; emitter.SpreadAngle = Vector2.new(180, 180)
    emitter.Parent = root
    table.insert(ActiveVisuals.Aura, emitter)
end

local function applyTrail(item)
    clearCategory("Trail")
    State.SelectedTrail = item
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 1.35, 0); a0.Parent = root
    local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -1.35, 0); a1.Parent = root
    local trail = Instance.new("Trail")
    trail.Name = "VBLCatalogTrail"; trail.Attachment0 = a0; trail.Attachment1 = a1
    trail.Color = ColorSequence.new(item.Primary, item.Secondary or Color3.new(1, 1, 1))
    trail.Lifetime = item.Lifetime or 0.5; trail.LightEmission = 0.7
    trail.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 1) })
    trail.Parent = root
    table.insert(ActiveVisuals.Trail, trail); table.insert(ActiveVisuals.Trail, a0); table.insert(ActiveVisuals.Trail, a1)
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
    stump.Name = "VBLKorbloxStump"; stump.Size = Vector3.new(0.55, 1.05, 0.55)
    stump.Color = Color3.fromRGB(32, 36, 58); stump.Material = Enum.Material.SmoothPlastic
    stump.CanCollide = false; stump.Massless = true
    stump.CFrame = upperLeg.CFrame * CFrame.new(0, -0.35, 0); stump.Parent = upperLeg
    local mesh = Instance.new("SpecialMesh"); mesh.MeshType = Enum.MeshType.Cylinder
    mesh.Scale = Vector3.new(1.15, 0.75, 0.75); mesh.Parent = stump
    local weld = Instance.new("WeldConstraint"); weld.Part0 = upperLeg; weld.Part1 = stump; weld.Parent = stump
    table.insert(ActiveVisuals.Avatar, stump)
end

local function attachHalo(head)
    if not head or not head:IsA("BasePart") then return end
    local halo = Instance.new("Part")
    halo.Name = "VBLNeonHalo"; halo.Size = Vector3.new(1.7, 0.14, 1.7)
    halo.Color = Color3.fromRGB(0, 235, 165); halo.Material = Enum.Material.Neon
    halo.CanCollide = false; halo.Massless = true
    halo.CFrame = head.CFrame * CFrame.new(0, 1.15, 0) * CFrame.Angles(0, 0, math.rad(90)); halo.Parent = head
    local mesh = Instance.new("SpecialMesh"); mesh.MeshType = Enum.MeshType.Cylinder
    mesh.Scale = Vector3.new(0.2, 1, 1); mesh.Parent = halo
    local weld = Instance.new("WeldConstraint"); weld.Part0 = head; weld.Part1 = halo; weld.Parent = halo
    table.insert(ActiveVisuals.Avatar, halo)
end

local function applyAvatarCosmetics()
    clearCategory("Avatar")
    local character = LocalPlayer.Character
    if not character then return end

    if State.HeadlessEnabled then
        local head = character:FindFirstChild("Head")
        if head and head:IsA("BasePart") then
            saveOriginalAvatarProp(head); head.Transparency = 1
            for _, child in ipairs(head:GetChildren()) do
                if child:IsA("Decal") then saveOriginalAvatarProp(child); child.Transparency = 1 end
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
            if p and p:IsA("BasePart") then saveOriginalAvatarProp(p); p.Transparency = 1 end
        end
        local r6Leg = character:FindFirstChild(side .. " Leg")
        if r6Leg and r6Leg:IsA("BasePart") then
            saveOriginalAvatarProp(r6Leg); r6Leg.Transparency = 1; attachKorbloxStump(r6Leg)
        else
            local upper = character:FindFirstChild(side .. "UpperLeg")
            if upper then attachKorbloxStump(upper) end
        end
    end
    if State.KorbloxRightEnabled then hideKorbloxSide("Right") end
    if State.KorbloxLeftEnabled then hideKorbloxSide("Left") end
end

local function bindJumpBurst(character)
    local hum = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not hum or not root then return end
    DefaultWalkSpeed = hum.WalkSpeed
    DefaultJumpPower = hum.JumpPower
    hum.Jumping:Connect(function(isJumping)
        if isJumping and State.JumpBurstEnabled and root and root.Parent then
            local burst = Instance.new("ParticleEmitter")
            burst.Color = ColorSequence.new(Color3.fromRGB(0, 245, 185), Color3.fromRGB(255, 255, 255))
            burst.Lifetime = NumberRange.new(0.25, 0.45); burst.Speed = NumberRange.new(10, 18)
            burst.SpreadAngle = Vector2.new(180, 180)
            burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
            burst.LightEmission = 0.8; burst.Rate = 0; burst.Parent = root
            burst:Emit(18)
            task.delay(0.55, function() if burst and burst.Parent then burst:Destroy() end end)
        end
    end)
end

if LocalPlayer.Character then bindJumpBurst(LocalPlayer.Character) end

LocalPlayer.CharacterAdded:Connect(function(char)
    task.wait(0.5)
    bindJumpBurst(char)
    if State.SelectedAura then applyAura(State.SelectedAura) end
    if State.SelectedTrail then applyTrail(State.SelectedTrail) end
    if State.HeadlessEnabled or State.KorbloxRightEnabled or State.KorbloxLeftEnabled or State.HaloEnabled then
        applyAvatarCosmetics()
    end
end)

local function applyCatalogItem(item)
    if item.Category == "Aura" then applyAura(item)
    elseif item.Category == "Trail" then applyTrail(item)
    elseif item.Category == "BallFX" then applyBallFX(item)
    elseif item.Category == "Avatar" then
        if item.Action == "Headless" then State.HeadlessEnabled = not State.HeadlessEnabled
        elseif item.Action == "KorbloxRight" then State.KorbloxRightEnabled = not State.KorbloxRightEnabled
        elseif item.Action == "KorbloxLeft" then State.KorbloxLeftEnabled = not State.KorbloxLeftEnabled
        elseif item.Action == "Halo" then State.HaloEnabled = not State.HaloEnabled
        elseif item.Action == "JumpBurst" then State.JumpBurstEnabled = not State.JumpBurstEnabled
        end
        applyAvatarCosmetics()
    elseif item.Category == "BallSkin" and item.Template then
        clearCategory("BallFX")
        State.SelectedGameBallSkin = item.Template
        for _, ball in ipairs(getTopLevelBalls()) do applyGameBallSkinToPart(ball, item.Template) end
    elseif item.Category == "ScoreFX" and item.Template then
        State.SelectedGameScoreFX = item.Template
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then playScoreFXAt(root.Position + Vector3.new(0, 2, 0)) end
    end
end

---------------------------------------------------------------------
-- Zero-Lag Ball Hitbox Expander
---------------------------------------------------------------------
local function getEffectiveHitboxSize()
    return State.SafeHitboxCap and math.min(State.HitboxSize, 16) or State.HitboxSize
end

local function clearBallBoxes()
    for ball, box in pairs(TrackedBallBoxes) do
        pcall(function() if box and box.Parent then box:Destroy() end end)
        TrackedBallBoxes[ball] = nil
    end
end

local function refreshExistingBoxProps()
    local sz = getEffectiveHitboxSize()
    local vec = Vector3.new(sz, sz, sz)
    for _, box in pairs(TrackedBallBoxes) do
        if box and box.Parent then
            box.Size = vec; box.Transparency = State.HitboxTransparency
        end
    end
end

local function attachHitboxToBall(ballPart)
    if not ballPart or not ballPart.Parent or TrackedBallBoxes[ballPart] then return end
    local sz = getEffectiveHitboxSize()
    local parentTarget = (ballPart.Parent and ballPart.Parent:IsA("Model")) and ballPart.Parent or workspace
    local box = Instance.new("Part")
    box.Name = "VBLBallHitbox"; box.Shape = Enum.PartType.Ball
    box.Size = Vector3.new(sz, sz, sz); box.CFrame = ballPart.CFrame
    box.Color = Color3.fromRGB(0, 235, 165); box.Material = Enum.Material.ForceField
    box.Transparency = State.HitboxTransparency
    box.CanCollide = false; box.CanTouch = true; box.CanQuery = true
    box.Anchored = false; box.Massless = true; box.Parent = parentTarget
    TrackedBallBoxes[ballPart] = box
end

local function syncBallHitboxesNow()
    if not State.HitboxEnabled then clearBallBoxes(); return end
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
    if State.SelectedGameScoreFX and isBallModel(child) then
        local root = getBallRootFromModel(child)
        if root then playScoreFXAt(root.Position) end
    end
end)

---------------------------------------------------------------------
-- Physics Ball Landing Predictor + Trajectory Arc + Smart Aim
---------------------------------------------------------------------
local function predictBallFlight(ballPart, floorY)
    local p0 = ballPart.Position
    local v0 = ballPart.AssemblyLinearVelocity
    local g = workspace.Gravity
    if g <= 0 then g = 196.2 end

    local dy = p0.Y - floorY
    if dy <= 0.2 then
        return Vector3.new(p0.X, floorY + 0.12, p0.Z), 0, g
    end
    local disc = (v0.Y * v0.Y) + (2 * g * dy)
    if disc < 0 then return Vector3.new(p0.X, floorY + 0.12, p0.Z), 0, g end
    local t = math.clamp((v0.Y + math.sqrt(disc)) / g, 0, 3.8)
    return Vector3.new(p0.X + v0.X * t, floorY + 0.12, p0.Z + v0.Z * t), t, g
end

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
            Vector3.new(c.X - hw, c.Y, enemyZ),
            Vector3.new(c.X + hw, c.Y, enemyZ),
            Vector3.new(c.X, c.Y, enemyZ * 0.85 + c.Z * 0.15),
        }
        ownCorners = { Vector3.new(c.X - hw, c.Y, ownZ), Vector3.new(c.X + hw, c.Y, ownZ) }
    else
        local playerSide = (originPos.X >= c.X) and 1 or -1
        local enemyX = c.X - playerSide * hw
        local ownX = c.X + playerSide * hw
        enemyCorners = {
            Vector3.new(enemyX, c.Y, c.Z - hl),
            Vector3.new(enemyX, c.Y, c.Z + hl),
            Vector3.new(enemyX * 0.85 + c.X * 0.15, c.Y, c.Z),
        }
        ownCorners = { Vector3.new(ownX, c.Y, c.Z - hl), Vector3.new(ownX, c.Y, c.Z + hl) }
    end
    return enemyCorners, ownCorners
end

local function isSameSideOfNet(posA, posB)
    local c = State.FieldCenter
    if State.SplitAxis == "Z" then
        return ((posA.Z >= c.Z) and 1 or -1) == ((posB.Z >= c.Z) and 1 or -1)
    else
        return ((posA.X >= c.X) and 1 or -1) == ((posB.X >= c.X) and 1 or -1)
    end
end

local function getOpponentsOnEnemyHalf(originPos)
    local list = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
            if r and not isSameSideOfNet(originPos, r.Position) then
                table.insert(list, r.Position)
            end
        end
    end
    return list
end

local function computeSmartEnemyTargetPos(originPos)
    local enemySpots = getEnemyAndOwnCorners(originPos)
    if State.CornerMode == "Enemy Left" then return enemySpots[1]
    elseif State.CornerMode == "Enemy Right" then return enemySpots[2]
    elseif State.CornerMode == "Line Shot" then
        -- Straight down the line: pick the enemy corner closer laterally to player
        return ((enemySpots[1] - originPos).Magnitude <= (enemySpots[2] - originPos).Magnitude) and enemySpots[1] or enemySpots[2]
    elseif State.CornerMode == "Cross Cut" or State.CornerMode == "Enemy Far" then
        -- Sharp diagonal cut: pick the enemy corner farther diagonally from player
        return ((enemySpots[1] - originPos).Magnitude >= (enemySpots[2] - originPos).Magnitude) and enemySpots[1] or enemySpots[2]
    elseif State.CornerMode == "Enemy Field" then
        return enemySpots[(math.floor(os.clock() * 0.7) % 3) + 1]
    else
        local enemies = getOpponentsOnEnemyHalf(originPos)
        if #enemies == 0 then return enemySpots[(math.floor(os.clock() * 0.6) % 2) + 1] end
        local bestSpot, bestClearance = enemySpots[1], -1
        for _, spot in ipairs(enemySpots) do
            local minEnemyDist = math.huge
            for _, ePos in ipairs(enemies) do
                local d = (spot - ePos).Magnitude
                if d < minEnemyDist then minEnemyDist = d end
            end
            if minEnemyDist > bestClearance then bestClearance = minEnemyDist; bestSpot = spot end
        end
        return bestSpot
    end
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
                    if area > bestArea and area < 50000 then bestArea = area; bestPart = obj end
                end
            end
        end
    end
    if bestPart then
        State.FieldCenter = bestPart.Position
        State.FloorY = bestPart.Position.Y + (bestPart.Size.Y * 0.5)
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
                if d < bestDist and d > 3 then bestDist = d; bestPos = r.Position end
            end
        end
    end
    return bestPos
end

-- Pooled Trajectory Arc Segments (6 parts, zero per-frame allocation)
local ArcSegments = {}
local function clearArcSegments()
    for _, seg in ipairs(ArcSegments) do
        if seg and seg.Parent then seg:Destroy() end
    end
    ArcSegments = {}
end

local function updateTrajectoryArc(ballPart, totalT, g)
    if not State.TrajectoryLineEnabled or totalT < 0.08 then
        clearArcSegments()
        return
    end
    local p0 = ballPart.Position
    local v0 = ballPart.AssemblyLinearVelocity
    local count = 6
    local prev = p0
    for i = 1, count do
        local ti = (totalT / count) * i
        local pt = Vector3.new(p0.X + v0.X * ti, p0.Y + v0.Y * ti - 0.5 * g * ti * ti, p0.Z + v0.Z * ti)
        local seg = ArcSegments[i]
        if not seg or not seg.Parent then
            seg = Instance.new("Part")
            seg.Name = "VBLArcSeg_" .. i
            seg.Anchored = true; seg.CanCollide = false; seg.CanTouch = false; seg.CanQuery = false
            seg.Material = Enum.Material.Neon
            seg.Color = Color3.fromRGB(0, 225, 255)
            seg.Transparency = 0.35
            seg.Parent = workspace
            ArcSegments[i] = seg
        end
        local dist = (pt - prev).Magnitude
        if dist > 0.05 then
            seg.Size = Vector3.new(0.18, 0.18, dist)
            seg.CFrame = CFrame.lookAt((prev + pt) * 0.5, pt)
        end
        prev = pt
    end
end

local previewPart, setPreviewPart, reachPart, landingMarker
local cornerMarkers = {}

local function clearCornerMarkers()
    for _, m in ipairs(cornerMarkers) do if m and m.Parent then m:Destroy() end end
    cornerMarkers = {}
end

local function refreshCourtMarkers(originPos)
    if not (State.AutoCornerEnabled and State.ShowCourtBounds) then clearCornerMarkers(); return end
    local enemyCorners, ownCorners = getEnemyAndOwnCorners(originPos)
    local all = {
        { Pos = enemyCorners[1], Color = Color3.fromRGB(0, 235, 165) },
        { Pos = enemyCorners[2], Color = Color3.fromRGB(0, 235, 165) },
        { Pos = ownCorners[1],   Color = Color3.fromRGB(65, 120, 255) },
        { Pos = ownCorners[2],   Color = Color3.fromRGB(65, 120, 255) },
    }
    for i = 1, 4 do
        local m = cornerMarkers[i]
        if not m or not m.Parent then
            m = Instance.new("Part")
            m.Name = "VBLCornerMarker_" .. i; m.Anchored = true; m.CanCollide = false
            m.Material = Enum.Material.Neon; m.Transparency = 0.45
            m.Size = Vector3.new(1.4, 5.5, 1.4); m.Parent = workspace
            cornerMarkers[i] = m
        end
        m.Color = all[i].Color; m.Position = all[i].Pos + Vector3.new(0, 2.75, 0)
    end
end

---------------------------------------------------------------------
-- UI Builder (v7 Aurora Glass Esports UI + Pill Toggles + Knob Sliders)
---------------------------------------------------------------------
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = UI_NAME; ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling; ScreenGui.Parent = guiParent

local function addCorner(inst, radius)
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, radius or 10); c.Parent = inst; return c
end
local function addStroke(inst, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or Color3.fromRGB(0, 235, 190); s.Thickness = thickness or 1; s.Transparency = transparency or 0.45
    s.Parent = inst; return s
end
local function addGradient(inst, c1, c2, rot)
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new(c1, c2); g.Rotation = rot or 0; g.Parent = inst; return g
end
local function makeDraggable(dragHandle, targetFrame)
    local dragging, dragStart, startPos, dragInput
    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true; dragStart = input.Position; startPos = targetFrame.Position
            input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end)
        end
    end)
    dragHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then dragInput = input end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)
end

-- Floating Aurora Orb Button (Always stays on screen when minimized)
local FloatingToggle = Instance.new("TextButton")
FloatingToggle.Name = "VBLFloatingToggle"; FloatingToggle.Size = UDim2.fromOffset(58, 58)
FloatingToggle.Position = UDim2.new(0, 16, 0.5, -29); FloatingToggle.BackgroundColor3 = Color3.fromRGB(11, 15, 25)
FloatingToggle.Font = Enum.Font.GothamBlack; FloatingToggle.Text = "VBL"
FloatingToggle.TextColor3 = Color3.fromRGB(235, 255, 250); FloatingToggle.TextSize = 14
FloatingToggle.ZIndex = 10; FloatingToggle.Parent = ScreenGui
addCorner(FloatingToggle, 29)
local floatStroke = addStroke(FloatingToggle, Color3.fromRGB(255, 255, 255), 2.2, 0.05)
local floatGrad = addGradient(floatStroke, Color3.fromRGB(0, 240, 195), Color3.fromRGB(130, 85, 255), 45)
makeDraggable(FloatingToggle, FloatingToggle)

-- Main Window (Aurora Glass)
local MainFrame = Instance.new("Frame")
MainFrame.Size = UDim2.fromOffset(585, 435); MainFrame.AnchorPoint = Vector2.new(0.5, 0.5)
MainFrame.Position = UDim2.new(0.5, 0, 0.5, 0); MainFrame.BackgroundColor3 = Color3.fromRGB(10, 13, 22)
MainFrame.BorderSizePixel = 0; MainFrame.ClipsDescendants = true; MainFrame.Visible = false; MainFrame.Parent = ScreenGui
addCorner(MainFrame, 18)

local mainStroke = addStroke(MainFrame, Color3.fromRGB(255, 255, 255), 1.8, 0.15)
local mainBorderGrad = addGradient(mainStroke, Color3.fromRGB(0, 240, 195), Color3.fromRGB(130, 85, 255), 120)

local mainBgGrad = Instance.new("UIGradient")
mainBgGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(14, 20, 34)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(9, 12, 20)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(18, 14, 34)),
})
mainBgGrad.Rotation = 135; mainBgGrad.Parent = MainFrame

local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
local BaseScale = (vp.X < 750) and 0.78 or 1
local MainScale = Instance.new("UIScale"); MainScale.Scale = 0.05; MainScale.Parent = MainFrame

-- Soft Aurora Glow Top Bar Accent
local TopGlow = Instance.new("Frame")
TopGlow.Size = UDim2.new(1, 0, 0, 3); TopGlow.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
TopGlow.BorderSizePixel = 0; TopGlow.ZIndex = 3; TopGlow.Parent = MainFrame
addGradient(TopGlow, Color3.fromRGB(0, 240, 195), Color3.fromRGB(135, 85, 255), 0)

-- Hero Header
local TopBar = Instance.new("Frame")
TopBar.Size = UDim2.new(1, 0, 0, 56); TopBar.Position = UDim2.fromOffset(0, 3)
TopBar.BackgroundColor3 = Color3.fromRGB(14, 19, 31); TopBar.BackgroundTransparency = 0.15
TopBar.BorderSizePixel = 0; TopBar.ZIndex = 2; TopBar.Parent = MainFrame
makeDraggable(TopBar, MainFrame)

local LogoBadge = Instance.new("Frame")
LogoBadge.Size = UDim2.fromOffset(34, 34); LogoBadge.Position = UDim2.fromOffset(14, 11)
LogoBadge.BackgroundColor3 = Color3.fromRGB(255, 255, 255); LogoBadge.BorderSizePixel = 0
LogoBadge.ZIndex = 3; LogoBadge.Parent = TopBar
addCorner(LogoBadge, 10)
addGradient(LogoBadge, Color3.fromRGB(0, 235, 185), Color3.fromRGB(85, 115, 255), 135)

local LogoText = Instance.new("TextLabel")
LogoText.Size = UDim2.fromScale(1, 1); LogoText.BackgroundTransparency = 1
LogoText.Font = Enum.Font.GothamBlack; LogoText.Text = "V"
LogoText.TextColor3 = Color3.fromRGB(9, 13, 22); LogoText.TextSize = 18; LogoText.ZIndex = 4; LogoText.Parent = LogoBadge

local Title = Instance.new("TextLabel")
Title.Size = UDim2.fromOffset(220, 20); Title.Position = UDim2.fromOffset(58, 10)
Title.BackgroundTransparency = 1; Title.Font = Enum.Font.GothamBlack
Title.Text = "VBL HUB"; Title.TextColor3 = Color3.fromRGB(242, 248, 255)
Title.TextSize = 16; Title.TextXAlignment = Enum.TextXAlignment.Left; Title.ZIndex = 3; Title.Parent = TopBar

local SubTitle = Instance.new("TextLabel")
SubTitle.Size = UDim2.fromOffset(260, 14); SubTitle.Position = UDim2.fromOffset(58, 31)
SubTitle.BackgroundTransparency = 1; SubTitle.Font = Enum.Font.GothamSemibold
SubTitle.Text = "VOLLEYBALL LEGENDS  •  AURORA v8"; SubTitle.TextColor3 = Color3.fromRGB(125, 148, 182)
SubTitle.TextSize = 10; SubTitle.TextXAlignment = Enum.TextXAlignment.Left; SubTitle.ZIndex = 3; SubTitle.Parent = TopBar

local StatusPill = Instance.new("Frame")
StatusPill.Size = UDim2.fromOffset(82, 24); StatusPill.Position = UDim2.new(1, -134, 0.5, -12)
StatusPill.BackgroundColor3 = Color3.fromRGB(16, 36, 36); StatusPill.BorderSizePixel = 0
StatusPill.ZIndex = 3; StatusPill.Parent = TopBar
addCorner(StatusPill, 12); addStroke(StatusPill, Color3.fromRGB(0, 235, 175), 1, 0.45)

local StatusTxt = Instance.new("TextLabel")
StatusTxt.Size = UDim2.fromScale(1, 1); StatusTxt.BackgroundTransparency = 1
StatusTxt.Font = Enum.Font.GothamBold; StatusTxt.Text = "● ACTIVE"
StatusTxt.TextColor3 = Color3.fromRGB(0, 240, 185); StatusTxt.TextSize = 10; StatusTxt.ZIndex = 4; StatusTxt.Parent = StatusPill

local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.fromOffset(32, 32); MinBtn.Position = UDim2.new(1, -44, 0.5, -16)
MinBtn.BackgroundColor3 = Color3.fromRGB(24, 31, 48); MinBtn.Font = Enum.Font.GothamBold
MinBtn.Text = "—"; MinBtn.TextColor3 = Color3.fromRGB(215, 230, 250); MinBtn.TextSize = 15
MinBtn.ZIndex = 3; MinBtn.Parent = TopBar
addCorner(MinBtn, 9); addStroke(MinBtn, Color3.fromRGB(65, 85, 125), 1, 0.45)

-- Segmented Pill Navigation Bar
local NavBar = Instance.new("Frame")
NavBar.Size = UDim2.new(1, -28, 0, 38); NavBar.Position = UDim2.fromOffset(14, 65)
NavBar.BackgroundColor3 = Color3.fromRGB(15, 20, 33); NavBar.BorderSizePixel = 0; NavBar.ZIndex = 2; NavBar.Parent = MainFrame
addCorner(NavBar, 11); addStroke(NavBar, Color3.fromRGB(48, 64, 98), 1, 0.45)

local NavLayout = Instance.new("UIListLayout")
NavLayout.FillDirection = Enum.FillDirection.Horizontal; NavLayout.Padding = UDim.new(0, 6)
NavLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center; NavLayout.VerticalAlignment = Enum.VerticalAlignment.Center
NavLayout.Parent = NavBar

local ContentHolder = Instance.new("Frame")
ContentHolder.Size = UDim2.new(1, -28, 1, -118); ContentHolder.Position = UDim2.fromOffset(14, 110)
ContentHolder.BackgroundTransparency = 1; ContentHolder.ZIndex = 2; ContentHolder.Parent = MainFrame

-- Lightweight Animated Aurora Border Rotation (20 FPS)
task.spawn(function()
    while ScreenGui and ScreenGui.Parent do
        task.wait(0.05)
        local rot = (os.clock() * 42) % 360
        floatGrad.Rotation = rot
        if MainFrame.Visible then mainBorderGrad.Rotation = rot end
    end
end)

local isMenuOpen = false
local function setMenuVisible(show)
    isMenuOpen = show
    if show then
        MainFrame.Visible = true
        MainScale.Scale = BaseScale * 0.82
        TweenService:Create(MainScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = BaseScale }):Play()
        TweenService:Create(FloatingToggle, TweenInfo.new(0.2), { BackgroundColor3 = Color3.fromRGB(11, 15, 25) }):Play()
    else
        local tw = TweenService:Create(MainScale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = BaseScale * 0.82 })
        tw:Play()
        tw.Completed:Connect(function() if not isMenuOpen then MainFrame.Visible = false end end)
        TweenService:Create(FloatingToggle, TweenInfo.new(0.2), { BackgroundColor3 = Color3.fromRGB(22, 34, 58) }):Play()
    end
end

MinBtn.MouseButton1Click:Connect(function() setMenuVisible(false) end)
FloatingToggle.MouseButton1Click:Connect(function() setMenuVisible(not isMenuOpen) end)

-- Premium Splash Intro Animation
task.spawn(function()
    local splash = Instance.new("Frame")
    splash.Size = UDim2.fromOffset(290, 86); splash.AnchorPoint = Vector2.new(0.5, 0.5)
    splash.Position = UDim2.new(0.5, 0, 0.5, 0); splash.BackgroundColor3 = Color3.fromRGB(10, 14, 24)
    splash.BackgroundTransparency = 1; splash.ZIndex = 20; splash.Parent = ScreenGui
    addCorner(splash, 16)
    local spStroke = addStroke(splash, Color3.fromRGB(255, 255, 255), 2, 0.1)
    addGradient(spStroke, Color3.fromRGB(0, 240, 195), Color3.fromRGB(130, 85, 255), 35)
    local sScale = Instance.new("UIScale"); sScale.Scale = 0.68; sScale.Parent = splash

    local sText = Instance.new("TextLabel")
    sText.Size = UDim2.new(1, 0, 0, 34); sText.Position = UDim2.fromOffset(0, 16)
    sText.BackgroundTransparency = 1; sText.Font = Enum.Font.GothamBlack
    sText.Text = "VBL HUB"; sText.TextColor3 = Color3.fromRGB(242, 250, 255)
    sText.TextSize = 26; sText.TextTransparency = 1; sText.ZIndex = 21; sText.Parent = splash

    local sSub = Instance.new("TextLabel")
    sSub.Size = UDim2.new(1, 0, 0, 18); sSub.Position = UDim2.fromOffset(0, 52)
    sSub.BackgroundTransparency = 1; sSub.Font = Enum.Font.GothamBold
    sSub.Text = "AURORA GLASS  •  v8"; sSub.TextColor3 = Color3.fromRGB(0, 235, 185)
    sSub.TextSize = 11; sSub.TextTransparency = 1; sSub.ZIndex = 21; sSub.Parent = splash

    TweenService:Create(splash, TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { BackgroundTransparency = 0.04 }):Play()
    TweenService:Create(sText, TweenInfo.new(0.3), { TextTransparency = 0 }):Play()
    TweenService:Create(sSub, TweenInfo.new(0.35), { TextTransparency = 0 }):Play()
    TweenService:Create(sScale, TweenInfo.new(0.38, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    task.wait(0.85)

    local outTw = TweenService:Create(splash, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 })
    TweenService:Create(sText, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()
    TweenService:Create(sSub, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()
    TweenService:Create(sScale, TweenInfo.new(0.22), { Scale = 1.12 }):Play()
    outTw:Play(); outTw.Completed:Wait(); splash:Destroy()
    setMenuVisible(true)
end)

local Pages, TabButtons = {}, {}
local function switchTab(name)
    for pageName, frame in pairs(Pages) do frame.Visible = (pageName == name) end
    for btnName, btn in pairs(TabButtons) do
        local active = (btnName == name)
        TweenService:Create(btn, TweenInfo.new(0.18, Enum.EasingStyle.Quad), {
            BackgroundColor3 = active and Color3.fromRGB(0, 215, 175) or Color3.fromRGB(22, 29, 46),
            TextColor3 = active and Color3.fromRGB(9, 13, 22) or Color3.fromRGB(165, 185, 215),
        }):Play()
    end
end

local function createTab(name, icon)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0.238, 0, 0, 28); btn.BackgroundColor3 = Color3.fromRGB(22, 29, 46)
    btn.Font = Enum.Font.GothamBold; btn.Text = (icon and (icon .. " ") or "") .. name
    btn.TextColor3 = Color3.fromRGB(165, 185, 215); btn.TextSize = 11; btn.ZIndex = 2; btn.Parent = NavBar
    addCorner(btn, 8)

    local page = Instance.new("ScrollingFrame")
    page.Size = UDim2.fromScale(1, 1); page.BackgroundTransparency = 1; page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = Color3.fromRGB(0, 225, 180)
    page.CanvasSize = UDim2.new(0, 0, 0, 0); page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false; page.ZIndex = 2; page.Parent = ContentHolder

    TabButtons[name] = btn; Pages[name] = page
    btn.MouseButton1Click:Connect(function() switchTab(name) end)
    return page
end

-- Real Animated Pill Toggle Switch (Sliding Knob)
local function addToggleRow(parentPage, labelText, initial, callback)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 42); row.BackgroundColor3 = Color3.fromRGB(16, 22, 36)
    row.BackgroundTransparency = 0.1; row.BorderSizePixel = 0; row.Parent = parentPage
    addCorner(row, 11); addStroke(row, Color3.fromRGB(42, 58, 90), 1, 0.45)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -80, 1, 0); lbl.Position = UDim2.fromOffset(14, 0)
    lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamSemibold; lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(232, 242, 255); lbl.TextSize = 12; lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.Parent = row

    local pillBtn = Instance.new("TextButton")
    pillBtn.Size = UDim2.fromOffset(46, 24); pillBtn.Position = UDim2.new(1, -58, 0.5, -12)
    pillBtn.Text = ""; pillBtn.AutoButtonColor = false; pillBtn.BorderSizePixel = 0; pillBtn.Parent = row
    addCorner(pillBtn, 12)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(18, 18); knob.BackgroundColor3 = Color3.fromRGB(245, 250, 255)
    knob.BorderSizePixel = 0; knob.Parent = pillBtn; addCorner(knob, 9)

    local value = initial
    local function refresh(instant)
        local targetBg = value and Color3.fromRGB(0, 220, 175) or Color3.fromRGB(42, 52, 74)
        local targetPos = value and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
        if instant then
            pillBtn.BackgroundColor3 = targetBg; knob.Position = targetPos
        else
            TweenService:Create(pillBtn, TweenInfo.new(0.18, Enum.EasingStyle.Quad), { BackgroundColor3 = targetBg }):Play()
            TweenService:Create(knob, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = targetPos }):Play()
        end
    end
    refresh(true)
    pillBtn.MouseButton1Click:Connect(function() value = not value; refresh(false); callback(value) end)
    return function(newVal) value = newVal; refresh(false) end
end

-- Pro Slider with Value Badge & Glowing Thumb Knob
local function addSliderRow(parentPage, labelText, minVal, maxVal, initialVal, callback)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 54); row.BackgroundColor3 = Color3.fromRGB(16, 22, 36)
    row.BackgroundTransparency = 0.1; row.BorderSizePixel = 0; row.Parent = parentPage
    addCorner(row, 11); addStroke(row, Color3.fromRGB(42, 58, 90), 1, 0.45)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -76, 0, 20); lbl.Position = UDim2.fromOffset(14, 6)
    lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamSemibold; lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(232, 242, 255); lbl.TextSize = 12; lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.Parent = row

    local valPill = Instance.new("TextLabel")
    valPill.Size = UDim2.fromOffset(44, 20); valPill.Position = UDim2.new(1, -56, 0, 6)
    valPill.BackgroundColor3 = Color3.fromRGB(24, 34, 54); valPill.Font = Enum.Font.GothamBold
    valPill.Text = tostring(initialVal); valPill.TextColor3 = Color3.fromRGB(0, 235, 190); valPill.TextSize = 11
    valPill.Parent = row; addCorner(valPill, 6)

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -28, 0, 8); track.Position = UDim2.fromOffset(14, 35)
    track.BackgroundColor3 = Color3.fromRGB(30, 40, 62); track.BorderSizePixel = 0; track.Parent = row; addCorner(track, 4)

    local initRel = (initialVal - minVal) / (maxVal - minVal)
    local fill = Instance.new("Frame")
    fill.Size = UDim2.fromScale(initRel, 1); fill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    fill.BorderSizePixel = 0; fill.Parent = track; addCorner(fill, 4)
    addGradient(fill, Color3.fromRGB(0, 235, 185), Color3.fromRGB(95, 125, 255), 0)

    local thumb = Instance.new("Frame")
    thumb.Size = UDim2.fromOffset(16, 16); thumb.AnchorPoint = Vector2.new(0.5, 0.5)
    thumb.Position = UDim2.new(initRel, 0, 0.5, 0); thumb.BackgroundColor3 = Color3.fromRGB(245, 252, 255)
    thumb.BorderSizePixel = 0; thumb.ZIndex = 3; thumb.Parent = track
    addCorner(thumb, 8); addStroke(thumb, Color3.fromRGB(0, 235, 185), 2, 0.1)

    local sliding = false
    local function updateFromX(x)
        local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local val = math.floor(minVal + (maxVal - minVal) * rel + 0.5)
        fill.Size = UDim2.fromScale(rel, 1)
        thumb.Position = UDim2.new(rel, 0, 0.5, 0)
        valPill.Text = tostring(val)
        callback(val)
    end
    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            sliding = true; updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then sliding = false end
    end)
end

---------------------------------------------------------------------
-- Tab 1: Balls & FX
---------------------------------------------------------------------
local CatalogPage = createTab("Balls & FX", "✦")

local SearchBox = Instance.new("TextBox")
SearchBox.Size = UDim2.new(1, -196, 0, 30); SearchBox.BackgroundColor3 = Color3.fromRGB(17, 23, 32)
SearchBox.PlaceholderText = "Search Ball Skins, Score FX..."; SearchBox.PlaceholderColor3 = Color3.fromRGB(115, 135, 145)
SearchBox.Text = ""; SearchBox.TextColor3 = Color3.fromRGB(235, 250, 245); SearchBox.Font = Enum.Font.Gotham
SearchBox.TextSize = 12; SearchBox.ClearTextOnFocus = false; SearchBox.Parent = CatalogPage
addCorner(SearchBox, 8); addStroke(SearchBox, Color3.fromRGB(38, 56, 66), 1, 0.4)

local ScanBtn = Instance.new("TextButton")
ScanBtn.Size = UDim2.fromOffset(92, 30); ScanBtn.Position = UDim2.new(1, -188, 0, 0)
ScanBtn.BackgroundColor3 = Color3.fromRGB(0, 175, 225); ScanBtn.Font = Enum.Font.GothamBold
ScanBtn.Text = "Scan VBL FX"; ScanBtn.TextColor3 = Color3.fromRGB(10, 14, 18); ScanBtn.TextSize = 11
ScanBtn.Parent = CatalogPage; addCorner(ScanBtn, 8)

local ResetAllBtn = Instance.new("TextButton")
ResetAllBtn.Size = UDim2.fromOffset(84, 30); ResetAllBtn.Position = UDim2.new(1, -90, 0, 0)
ResetAllBtn.BackgroundColor3 = Color3.fromRGB(205, 58, 72); ResetAllBtn.Font = Enum.Font.GothamBold
ResetAllBtn.Text = "Reset All"; ResetAllBtn.TextColor3 = Color3.fromRGB(255, 255, 255); ResetAllBtn.TextSize = 11
ResetAllBtn.Parent = CatalogPage; addCorner(ResetAllBtn, 8)
ResetAllBtn.MouseButton1Click:Connect(clearAllVisuals)

local FilterBar = Instance.new("ScrollingFrame")
FilterBar.Size = UDim2.new(1, -8, 0, 30); FilterBar.Position = UDim2.fromOffset(0, 36)
FilterBar.BackgroundTransparency = 1; FilterBar.ScrollBarThickness = 0
FilterBar.AutomaticCanvasSize = Enum.AutomaticSize.X; FilterBar.CanvasSize = UDim2.new(0, 0, 0, 0); FilterBar.Parent = CatalogPage
local FilterLayout = Instance.new("UIListLayout")
FilterLayout.FillDirection = Enum.FillDirection.Horizontal; FilterLayout.Padding = UDim.new(0, 5); FilterLayout.Parent = FilterBar

local GridHolder = Instance.new("Frame")
GridHolder.Size = UDim2.new(1, 0, 0, 0); GridHolder.Position = UDim2.fromOffset(0, 72)
GridHolder.AutomaticSize = Enum.AutomaticSize.Y; GridHolder.BackgroundTransparency = 1; GridHolder.Parent = CatalogPage
local CatalogGrid = Instance.new("UIGridLayout")
CatalogGrid.CellSize = UDim2.fromOffset(170, 94); CatalogGrid.CellPadding = UDim2.fromOffset(8, 8); CatalogGrid.Parent = GridHolder

local CatalogCards, FilterButtons, ActiveFilter = {}, {}, "All"
local function refreshCatalogVisibility()
    local q = string.lower(SearchBox.Text)
    for _, entry in ipairs(CatalogCards) do
        entry.Frame.Visible = (ActiveFilter == "All" or entry.Category == ActiveFilter)
            and (q == "" or string.find(entry.SearchText, q, 1, true) ~= nil)
    end
end

local function createFilterPill(label, catKey)
    local pill = Instance.new("TextButton")
    pill.Size = UDim2.fromOffset(72, 26)
    pill.BackgroundColor3 = (catKey == "All") and Color3.fromRGB(0, 200, 140) or Color3.fromRGB(22, 30, 40)
    pill.Font = Enum.Font.GothamBold; pill.Text = label
    pill.TextColor3 = (catKey == "All") and Color3.fromRGB(10, 14, 18) or Color3.fromRGB(190, 210, 220)
    pill.TextSize = 11; pill.Parent = FilterBar; addCorner(pill, 7)
    FilterButtons[catKey] = pill
    pill.MouseButton1Click:Connect(function()
        ActiveFilter = catKey
        for k, b in pairs(FilterButtons) do
            local on = (k == catKey)
            b.BackgroundColor3 = on and Color3.fromRGB(0, 200, 140) or Color3.fromRGB(22, 30, 40)
            b.TextColor3 = on and Color3.fromRGB(10, 14, 18) or Color3.fromRGB(190, 210, 220)
        end
        refreshCatalogVisibility()
    end)
end

createFilterPill("All", "All")
createFilterPill("Ball Skins", "BallSkin")
createFilterPill("Score FX", "ScoreFX")
createFilterPill("Ball FX", "BallFX")
createFilterPill("Avatar", "Avatar")
createFilterPill("Auras", "Aura")
createFilterPill("Trails", "Trail")

local function addCatalogCard(item)
    local accent = item.Primary or Color3.fromRGB(0, 235, 185)
    local card = Instance.new("Frame")
    card.BackgroundColor3 = Color3.fromRGB(16, 22, 36); card.BackgroundTransparency = 0.08
    card.BorderSizePixel = 0; card.Parent = GridHolder
    addCorner(card, 12); addStroke(card, accent, 1.1, 0.4)

    local swatch = Instance.new("Frame")
    swatch.Size = UDim2.fromOffset(6, 72); swatch.Position = UDim2.fromOffset(9, 11)
    swatch.BackgroundColor3 = accent; swatch.BorderSizePixel = 0; swatch.Parent = card; addCorner(swatch, 3)

    local rarityBadge = Instance.new("TextLabel")
    rarityBadge.Size = UDim2.fromOffset(62, 16); rarityBadge.Position = UDim2.new(1, -70, 0, 8)
    rarityBadge.BackgroundColor3 = Color3.fromRGB(24, 32, 52); rarityBadge.Font = Enum.Font.GothamBold
    rarityBadge.Text = string.upper(tostring(item.Rarity or "VBL")); rarityBadge.TextColor3 = accent
    rarityBadge.TextSize = 9; rarityBadge.Parent = card; addCorner(rarityBadge, 5)

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Size = UDim2.new(1, -92, 0, 18); nameLbl.Position = UDim2.fromOffset(22, 8)
    nameLbl.BackgroundTransparency = 1; nameLbl.Font = Enum.Font.GothamBold; nameLbl.Text = item.Name
    nameLbl.TextColor3 = Color3.fromRGB(240, 248, 255); nameLbl.TextSize = 12
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left; nameLbl.TextTruncate = Enum.TextTruncate.AtEnd; nameLbl.Parent = card

    local subLbl = Instance.new("TextLabel")
    subLbl.Size = UDim2.new(1, -28, 0, 14); subLbl.Position = UDim2.fromOffset(22, 28)
    subLbl.BackgroundTransparency = 1; subLbl.Font = Enum.Font.GothamSemibold
    subLbl.Text = item.Category; subLbl.TextColor3 = Color3.fromRGB(135, 158, 190)
    subLbl.TextSize = 10; subLbl.TextXAlignment = Enum.TextXAlignment.Left; subLbl.Parent = card

    local applyBtn = Instance.new("TextButton")
    applyBtn.Size = UDim2.new(1, -30, 0, 26); applyBtn.Position = UDim2.fromOffset(22, 57)
    applyBtn.BackgroundColor3 = Color3.fromRGB(255, 255, 255); applyBtn.Font = Enum.Font.GothamBold
    applyBtn.Text = (item.Category == "ScoreFX") and "Equip & Test" or "Equip"
    applyBtn.TextColor3 = Color3.fromRGB(9, 13, 22); applyBtn.TextSize = 11; applyBtn.Parent = card
    addCorner(applyBtn, 7)
    addGradient(applyBtn, Color3.fromRGB(0, 235, 185), Color3.fromRGB(70, 155, 255), 0)

    applyBtn.MouseButton1Click:Connect(function()
        applyCatalogItem(item)
        applyBtn.Text = "Applied ✓"
        task.delay(0.9, function()
            if applyBtn and applyBtn.Parent then applyBtn.Text = (item.Category == "ScoreFX") and "Equip & Test" or "Equip" end
        end)
    end)

    table.insert(CatalogCards, { Frame = card, Category = item.Category, SearchText = string.lower(item.Name .. " " .. item.Category .. " " .. (item.Rarity or "")) })
end

for _, item in ipairs(CatalogItems) do addCatalogCard(item) end

local scannedKeys = {}
local function scanVBLFolders()
    local foundBalls, foundEffects = 0, 0
    for _, fname in ipairs({ "Balls", "BallSkins", "Volleyballs", "Skins" }) do
        local folder = ReplicatedStorage:FindFirstChild(fname, true)
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                local key = "ball_" .. child.Name
                if not scannedKeys[key] and (child:IsA("Model") or child:IsA("BasePart") or child:IsA("MeshPart") or child:IsA("Trail")) then
                    scannedKeys[key] = true; foundBalls += 1
                    addCatalogCard({ Id = key, Name = child.Name, Category = "BallSkin", Rarity = fname, Primary = Color3.fromRGB(0, 200, 255), Template = child })
                end
            end
        end
    end
    for _, fname in ipairs({ "ScoreEffects", "GoalEffects", "Effects", "VFX" }) do
        local folder = ReplicatedStorage:FindFirstChild(fname, true)
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                local key = "score_" .. child.Name
                if not scannedKeys[key] and (child:IsA("Model") or child:IsA("BasePart") or child:IsA("ParticleEmitter") or child:IsA("Attachment") or child:IsA("Folder")) then
                    scannedKeys[key] = true; foundEffects += 1
                    addCatalogCard({ Id = key, Name = child.Name, Category = "ScoreFX", Rarity = fname, Primary = Color3.fromRGB(255, 175, 55), Template = child })
                end
            end
        end
    end
    ScanBtn.Text = string.format("B:%d FX:%d", foundBalls, foundEffects)
    task.delay(2.0, function() if ScanBtn and ScanBtn.Parent then ScanBtn.Text = "Scan VBL FX" end end)
    refreshCatalogVisibility()
end

ScanBtn.MouseButton1Click:Connect(scanVBLFolders)
task.spawn(scanVBLFolders)
SearchBox:GetPropertyChangedSignal("Text"):Connect(refreshCatalogVisibility)

---------------------------------------------------------------------
-- Tab 2: Auto & Aim (Delta-Style Auto Receive, Auto Jump, Smart Corner)
---------------------------------------------------------------------
local AutoPage = createTab("Auto & Aim", "◎")
local AutoLayout = Instance.new("UIListLayout"); AutoLayout.Padding = UDim.new(0, 7); AutoLayout.Parent = AutoPage

local setAutoReceiveUI = addToggleRow(AutoPage, "Auto Move to Ball (Auto Receive)", State.AutoReceiveEnabled, function(v) State.AutoReceiveEnabled = v end)
addToggleRow(AutoPage, "Auto Jump (Spike Timing)", State.AutoJumpEnabled, function(v) State.AutoJumpEnabled = v end)
local setAutoCornerUI = addToggleRow(AutoPage, "Smart Enemy Corner (Key: G)", State.AutoCornerEnabled, function(v) State.AutoCornerEnabled = v; MarkersDirty = true end)
local setAutoSetUI = addToggleRow(AutoPage, "Auto Set Teammate (Key: F)", State.AutoSetEnabled, function(v) State.AutoSetEnabled = v end)
addToggleRow(AutoPage, "Free Camera (Face Only on Jump/Ball)", State.AutoFaceOnHitOnly, function(v) State.AutoFaceOnHitOnly = v end)

do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 38); row.BackgroundColor3 = Color3.fromRGB(17, 23, 32); row.BorderSizePixel = 0; row.Parent = AutoPage
    addCorner(row, 9); addStroke(row, Color3.fromRGB(35, 52, 62), 1, 0.45)
    local modes = { "Auto Smart", "Line Shot", "Cross Cut", "Enemy Left", "Enemy Right", "Enemy Field" }
    local modeIdx = 1

    local modeBtn = Instance.new("TextButton")
    modeBtn.Size = UDim2.new(0.58, -8, 0, 24); modeBtn.Position = UDim2.fromOffset(8, 7)
    modeBtn.BackgroundColor3 = Color3.fromRGB(0, 195, 135); modeBtn.Font = Enum.Font.GothamBold
    modeBtn.Text = "Mode: " .. State.CornerMode; modeBtn.TextColor3 = Color3.fromRGB(10, 14, 18); modeBtn.TextSize = 11; modeBtn.Parent = row; addCorner(modeBtn, 7)

    local axisBtn = Instance.new("TextButton")
    axisBtn.Size = UDim2.new(0.42, -10, 0, 24); axisBtn.Position = UDim2.new(0.58, 2, 0, 7)
    axisBtn.BackgroundColor3 = Color3.fromRGB(0, 155, 215); axisBtn.Font = Enum.Font.GothamBold
    axisBtn.Text = "Net Axis: " .. State.SplitAxis; axisBtn.TextColor3 = Color3.fromRGB(10, 14, 18); axisBtn.TextSize = 11; axisBtn.Parent = row; addCorner(axisBtn, 7)

    modeBtn.MouseButton1Click:Connect(function() modeIdx = (modeIdx % #modes) + 1; State.CornerMode = modes[modeIdx]; modeBtn.Text = "Mode: " .. State.CornerMode end)
    axisBtn.MouseButton1Click:Connect(function() State.SplitAxis = (State.SplitAxis == "Z") and "X" or "Z"; axisBtn.Text = "Net Axis: " .. State.SplitAxis; MarkersDirty = true end)
end

do
    local row = Instance.new("Frame"); row.Size = UDim2.new(1, -8, 0, 34); row.BackgroundTransparency = 1; row.Parent = AutoPage
    local setBtn = Instance.new("TextButton")
    setBtn.Size = UDim2.new(0.5, -4, 1, 0); setBtn.BackgroundColor3 = Color3.fromRGB(0, 175, 130); setBtn.Font = Enum.Font.GothamBold
    setBtn.Text = "Set Net Center = Me"; setBtn.TextColor3 = Color3.fromRGB(10, 14, 18); setBtn.TextSize = 11; setBtn.Parent = row; addCorner(setBtn, 8)
    local detectBtn = Instance.new("TextButton")
    detectBtn.Size = UDim2.new(0.5, -4, 1, 0); detectBtn.Position = UDim2.new(0.5, 4, 0, 0); detectBtn.BackgroundColor3 = Color3.fromRGB(0, 150, 210); detectBtn.Font = Enum.Font.GothamBold
    detectBtn.Text = "Auto-Detect Court"; detectBtn.TextColor3 = Color3.fromRGB(10, 14, 18); detectBtn.TextSize = 11; detectBtn.Parent = row; addCorner(detectBtn, 8)

    setBtn.MouseButton1Click:Connect(function()
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then State.FieldCenter = root.Position; State.FloorY = root.Position.Y - 3; MarkersDirty = true; setBtn.Text = "Saved ✓"; task.delay(1.1, function() if setBtn.Parent then setBtn.Text = "Set Net Center = Me" end end) end
    end)
    detectBtn.MouseButton1Click:Connect(function()
        local found, name = detectCourtInWorkspace()
        detectBtn.Text = found and ("Found: " .. name) or "Not Found"
        task.delay(1.4, function() if detectBtn.Parent then detectBtn.Text = "Auto-Detect Court" end end)
    end)
end

addSliderRow(AutoPage, "Hit Trigger Range", 8, 35, State.HitRange, function(v) State.HitRange = v end)
addSliderRow(AutoPage, "Court Width", 20, 140, State.FieldWidth, function(v) State.FieldWidth = v; MarkersDirty = true end)
addSliderRow(AutoPage, "Court Length", 20, 180, State.FieldLength, function(v) State.FieldLength = v; MarkersDirty = true end)

---------------------------------------------------------------------
-- Tab 3: ESP & Hitbox
---------------------------------------------------------------------
local EspPage = createTab("ESP & Hitbox", "◈")
local EspLayout = Instance.new("UIListLayout"); EspLayout.Padding = UDim.new(0, 7); EspLayout.Parent = EspPage

local function clearPlayerEsp()
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character then
            local hl = plr.Character:FindFirstChild("VBLPlayerESP")
            if hl then hl:Destroy() end
        end
    end
end

local function refreshPlayerEsp()
    if not State.PlayerEspEnabled then clearPlayerEsp(); return end
    local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            local r = plr.Character:FindFirstChild("HumanoidRootPart")
            local hl = plr.Character:FindFirstChild("VBLPlayerESP")
            if not hl then
                hl = Instance.new("Highlight")
                hl.Name = "VBLPlayerESP"
                hl.FillTransparency = 0.72
                hl.OutlineTransparency = 0.05
                hl.Adornee = plr.Character
                hl.Parent = plr.Character
            end
            local isEnemy = (myRoot and r and not isSameSideOfNet(myRoot.Position, r.Position))
                or (LocalPlayer.Team and plr.Team and plr.Team ~= LocalPlayer.Team)
            hl.FillColor = isEnemy and Color3.fromRGB(255, 70, 85) or Color3.fromRGB(0, 215, 255)
            hl.OutlineColor = isEnemy and Color3.fromRGB(255, 160, 165) or Color3.fromRGB(165, 245, 255)
        end
    end
end

task.spawn(function()
    while ScreenGui and ScreenGui.Parent do
        task.wait(0.5)
        if State.PlayerEspEnabled then refreshPlayerEsp() end
    end
end)

addToggleRow(EspPage, "Opponent & Teammate ESP", State.PlayerEspEnabled, function(v) State.PlayerEspEnabled = v; refreshPlayerEsp() end)
addToggleRow(EspPage, "Ball Landing Ring (Floor)", State.LandingPredictorEnabled, function(v) State.LandingPredictorEnabled = v end)
addToggleRow(EspPage, "Ball Trajectory Arc Line (ESP)", State.TrajectoryLineEnabled, function(v) State.TrajectoryLineEnabled = v; if not v then clearArcSegments() end end)
addToggleRow(EspPage, "Ball Hitbox Expander (Low-Lag)", State.HitboxEnabled, function(v) State.HitboxEnabled = v; syncBallHitboxesNow() end)
addSliderRow(EspPage, "Ball Hitbox Size", 4, 24, State.HitboxSize, function(v) State.HitboxSize = v; refreshExistingBoxProps() end)
addSliderRow(EspPage, "Hitbox Transparency (%)", 35, 95, math.floor(State.HitboxTransparency * 100), function(v) State.HitboxTransparency = v / 100; refreshExistingBoxProps() end)
addToggleRow(EspPage, "Player Reach Sphere (Visual)", State.ReachSphereEnabled, function(v) State.ReachSphereEnabled = v end)
addSliderRow(EspPage, "Reach Sphere Radius", 5, 22, State.ReachRadius, function(v) State.ReachRadius = v end)

---------------------------------------------------------------------
-- Tab 4: Movement & Safe Guard
---------------------------------------------------------------------
local MovePage = createTab("Movement", "⚡")
local MoveLayout = Instance.new("UIListLayout"); MoveLayout.Padding = UDim.new(0, 7); MoveLayout.Parent = MovePage

addToggleRow(MovePage, "Custom WalkSpeed", State.CustomSpeedEnabled, function(v)
    State.CustomSpeedEnabled = v
    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if hum and not v then hum.WalkSpeed = DefaultWalkSpeed end
end)
addSliderRow(MovePage, "WalkSpeed Value", 16, 45, State.WalkSpeed, function(v) State.WalkSpeed = v end)

addToggleRow(MovePage, "Custom JumpPower", State.CustomJumpEnabled, function(v)
    State.CustomJumpEnabled = v
    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if hum and not v then hum.JumpPower = DefaultJumpPower end
end)
addSliderRow(MovePage, "JumpPower Value", 50, 120, State.JumpPower, function(v) State.JumpPower = v end)

addToggleRow(MovePage, "Smooth Aim Guard (Anti-Snap)", State.SmoothAimGuard, function(v) State.SmoothAimGuard = v end)
addToggleRow(MovePage, "Safe Hitbox Cap (Max 16)", State.SafeHitboxCap, function(v) State.SafeHitboxCap = v; refreshExistingBoxProps() end)
addToggleRow(MovePage, "Show Court Markers", State.ShowCourtBounds, function(v) State.ShowCourtBounds = v; MarkersDirty = true end)

-- Mobile Quick-Action Floating Buttons (CRN / SET / RCV)
local QuickBar = Instance.new("Frame")
QuickBar.Name = "VBLQuickBar"
QuickBar.Size = UDim2.fromOffset(58, 108)
QuickBar.Position = UDim2.new(0, 16, 0.5, 38)
QuickBar.BackgroundTransparency = 1
QuickBar.Visible = State.QuickButtonsEnabled
QuickBar.ZIndex = 10
QuickBar.Parent = ScreenGui

local QuickLayout = Instance.new("UIListLayout")
QuickLayout.Padding = UDim.new(0, 6)
QuickLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
QuickLayout.Parent = QuickBar

local function makeQuickPill(shortName, getVal, onToggle)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(54, 30)
    b.BackgroundColor3 = Color3.fromRGB(14, 20, 34)
    b.Font = Enum.Font.GothamBlack
    b.Text = shortName
    b.TextColor3 = Color3.fromRGB(175, 195, 225)
    b.TextSize = 11
    b.ZIndex = 10
    b.Parent = QuickBar
    addCorner(b, 9)
    local st = addStroke(b, Color3.fromRGB(55, 75, 115), 1.2, 0.35)

    local function sync()
        local on = getVal()
        b.BackgroundColor3 = on and Color3.fromRGB(0, 215, 175) or Color3.fromRGB(14, 20, 34)
        b.TextColor3 = on and Color3.fromRGB(9, 13, 22) or Color3.fromRGB(175, 195, 225)
        st.Color = on and Color3.fromRGB(0, 240, 195) or Color3.fromRGB(55, 75, 115)
    end
    sync()

    b.MouseButton1Click:Connect(function()
        onToggle()
        sync()
    end)
    return sync
end

makeQuickPill("CRN", function() return State.AutoCornerEnabled end, function()
    State.AutoCornerEnabled = not State.AutoCornerEnabled
    MarkersDirty = true
    setAutoCornerUI(State.AutoCornerEnabled)
end)

makeQuickPill("SET", function() return State.AutoSetEnabled end, function()
    State.AutoSetEnabled = not State.AutoSetEnabled
    setAutoSetUI(State.AutoSetEnabled)
end)

makeQuickPill("RCV", function() return State.AutoReceiveEnabled end, function()
    State.AutoReceiveEnabled = not State.AutoReceiveEnabled
    setAutoReceiveUI(State.AutoReceiveEnabled)
end)

addToggleRow(MovePage, "Show Mobile Quick Buttons (CRN/SET/RCV)", State.QuickButtonsEnabled, function(v)
    State.QuickButtonsEnabled = v
    QuickBar.Visible = v
end)

---------------------------------------------------------------------
-- Single Shared RenderStepped Loop
---------------------------------------------------------------------
local lastSideSign = 0
local lastJumpTime = 0

RunService.RenderStepped:Connect(function()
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

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root or not hum then return end

    -- Movement Mods
    if State.CustomSpeedEnabled and hum.WalkSpeed ~= State.WalkSpeed then hum.WalkSpeed = State.WalkSpeed end
    if State.CustomJumpEnabled then
        hum.UseJumpPower = true
        if hum.JumpPower ~= State.JumpPower then hum.JumpPower = State.JumpPower end
    end

    -- Ball Prediction, Trajectory Arc, Auto Receive & Auto Jump
    local closestBall, closestBallDist = getClosestBall(root.Position)
    if closestBall then
        local floorY = (State.FloorY ~= 0) and State.FloorY or (root.Position.Y - 3)
        local landPos, flightT, g = predictBallFlight(closestBall, floorY)

        if State.LandingPredictorEnabled then
            if not landingMarker or not landingMarker.Parent then
                landingMarker = Instance.new("Part")
                landingMarker.Name = "VBLBallLandingMarker"; landingMarker.Shape = Enum.PartType.Cylinder
                landingMarker.Anchored = true; landingMarker.CanCollide = false; landingMarker.Material = Enum.Material.Neon
                landingMarker.Transparency = 0.35; landingMarker.Size = Vector3.new(0.18, 6.5, 6.5); landingMarker.Parent = workspace
            end
            landingMarker.Color = ((landPos - root.Position).Magnitude <= 22) and Color3.fromRGB(0, 235, 165) or Color3.fromRGB(255, 165, 50)
            landingMarker.CFrame = CFrame.new(landPos) * CFrame.Angles(0, 0, math.rad(90))
        elseif landingMarker then
            landingMarker:Destroy(); landingMarker = nil
        end

        updateTrajectoryArc(closestBall, flightT, g)

        -- Auto Receive: walk toward predicted landing spot if it's on our side of the net
        if State.AutoReceiveEnabled and isSameSideOfNet(root.Position, landPos) then
            local flatDist = Vector3.new(landPos.X - root.Position.X, 0, landPos.Z - root.Position.Z).Magnitude
            if flatDist > 2.5 and flatDist < 85 then
                hum:MoveTo(Vector3.new(landPos.X, root.Position.Y, landPos.Z))
            end
        end

        -- Auto Jump (Spike Timing)
        if State.AutoJumpEnabled and (os.clock() - lastJumpTime) > 0.65 then
            local heightDiff = closestBall.Position.Y - root.Position.Y
            if closestBallDist <= State.HitRange and heightDiff >= 4 and heightDiff <= 18 and hum:GetState() ~= Enum.HumanoidStateType.Freefall then
                lastJumpTime = os.clock()
                hum.Jump = true
            end
        end
    else
        if landingMarker then landingMarker:Destroy(); landingMarker = nil end
        clearArcSegments()
    end

    -- Court Markers
    local sideSign = (State.SplitAxis == "Z") and ((root.Position.Z >= State.FieldCenter.Z) and 1 or -1) or ((root.Position.X >= State.FieldCenter.X) and 1 or -1)
    if MarkersDirty or sideSign ~= lastSideSign then
        lastSideSign = sideSign; MarkersDirty = false; refreshCourtMarkers(root.Position)
    end

    -- Reach Sphere
    if State.ReachSphereEnabled then
        if not reachPart or not reachPart.Parent then
            reachPart = Instance.new("Part")
            reachPart.Name = "VBLReachSphere"; reachPart.Shape = Enum.PartType.Ball
            reachPart.Anchored = true; reachPart.CanCollide = false; reachPart.Material = Enum.Material.ForceField
            reachPart.Color = Color3.fromRGB(0, 235, 165); reachPart.Transparency = 0.68; reachPart.Parent = workspace
        end
        local d = State.ReachRadius * 2
        if reachPart.Size.X ~= d then reachPart.Size = Vector3.new(d, d, d) end
        reachPart.CFrame = root.CFrame
    elseif reachPart then
        reachPart:Destroy(); reachPart = nil
    end

    -- Smart Enemy Auto Corner & Auto Set (Free Camera!)
    local isAirborne = (hum:GetState() == Enum.HumanoidStateType.Jumping or hum:GetState() == Enum.HumanoidStateType.Freefall)
    local shouldFaceNow = (not State.AutoFaceOnHitOnly) or isAirborne or (closestBallDist <= State.HitRange)
    local alignedThisFrame = false

    if State.AutoCornerEnabled then
        local targetPos = computeSmartEnemyTargetPos(root.Position)
        local flat = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
        local dir = (flat.Magnitude > 0.1) and flat.Unit or Vector3.new(0, 0, -1)
        if shouldFaceNow then
            hum.AutoRotate = false
            local targetCF = CFrame.lookAt(root.Position, root.Position + dir)
            root.CFrame = State.SmoothAimGuard and root.CFrame:Lerp(targetCF, 0.32) or targetCF
            alignedThisFrame = true
        end
        if not previewPart or not previewPart.Parent then
            previewPart = Instance.new("Part")
            previewPart.Name = "AutoCornerPreview"; previewPart.Anchored = true; previewPart.CanCollide = false
            previewPart.Material = Enum.Material.Neon; previewPart.Color = Color3.fromRGB(0, 235, 165)
            previewPart.Transparency = 0.3; previewPart.Size = Vector3.new(0.26, 0.26, 18); previewPart.Parent = workspace
        end
        local startPos = root.Position + Vector3.new(0, 0.5, 0)
        previewPart.CFrame = CFrame.lookAt(startPos + dir * 9, startPos + dir * 18)
    elseif previewPart then
        previewPart:Destroy(); previewPart = nil
    end

    if State.AutoSetEnabled then
        local targetPos = findNearestTeammatePos(root.Position) or State.FieldCenter
        local flat = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
        local dir = (flat.Magnitude > 0.1) and flat.Unit or root.CFrame.LookVector
        if shouldFaceNow and not alignedThisFrame then
            hum.AutoRotate = false
            local targetCF = CFrame.lookAt(root.Position, root.Position + dir)
            root.CFrame = State.SmoothAimGuard and root.CFrame:Lerp(targetCF, 0.32) or targetCF
            alignedThisFrame = true
        end
        if not setPreviewPart or not setPreviewPart.Parent then
            setPreviewPart = Instance.new("Part")
            setPreviewPart.Name = "AutoSetPreview"; setPreviewPart.Anchored = true; setPreviewPart.CanCollide = false
            setPreviewPart.Material = Enum.Material.Neon; setPreviewPart.Color = Color3.fromRGB(0, 185, 255)
            setPreviewPart.Transparency = 0.3; setPreviewPart.Size = Vector3.new(0.24, 0.24, 14); setPreviewPart.Parent = workspace
        end
        local startPos = root.Position + Vector3.new(0, 2.2, 0)
        setPreviewPart.CFrame = CFrame.lookAt(startPos + dir * 7, startPos + dir * 14)
    elseif setPreviewPart then
        setPreviewPart:Destroy(); setPreviewPart = nil
    end

    if not alignedThisFrame and not hum.AutoRotate then hum.AutoRotate = true end
end)

UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == State.ToggleKey then setMenuVisible(not isMenuOpen)
    elseif input.KeyCode == State.CornerKey then State.AutoCornerEnabled = not State.AutoCornerEnabled; MarkersDirty = true; setAutoCornerUI(State.AutoCornerEnabled)
    elseif input.KeyCode == State.SetKey then State.AutoSetEnabled = not State.AutoSetEnabled; setAutoSetUI(State.AutoSetEnabled)
    end
end)

switchTab("Balls & FX")
