-- VBL HUB 22 | Court-relative targeting and grounded set
-- Client-side direction estimates only. No server-side strike parameters are available.
-- Optional numeric attributes on the floor/net: PlayableWidth and PlayableLength (studs).
-- Optional player attributes: SpikeDepthScale, SpikeWidthScale (0.25..1).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualInputManager = pcall(function() return game:GetService("VirtualInputManager") end) and game:GetService("VirtualInputManager") or nil

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- Full Cleanup of Previous Executions (Zero Lag!)
local env = (getgenv and getgenv()) or _G
if env.__VBLHubCleanup then
    pcall(env.__VBLHubCleanup)
end

local Connections = {}
local Threads = {}
local SpawnedInstances = {}

local function trackConn(c) table.insert(Connections, c); return c end
local function trackInst(i) table.insert(SpawnedInstances, i); return i end

local function getGuiParent()
    local ok, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if ok and coreGui then
        local testOk = pcall(function()
            local f = Instance.new("Folder"); f.Parent = coreGui; f:Destroy()
        end)
        if testOk then return coreGui end
    end
    return PlayerGui
end

local guiParent = getGuiParent()
local UI_NAME = "VBLHubV22"
for _, oldName in ipairs({ "VisualCatalogUI", "VBLVisualCatalogUI", "VBLHubV4", "VBLHubV5", "VBLHubV6", "VBLHubV7", "VBLHubV8", "VBLHubV9", "VBLHubV10", "VBLHubV11", "VBLHubV12", "VBLHubV13", "VBLHubV14", "VBLHubV15", "VBLHubV16", "VBLHubV17", "VBLHubV18", "VBLHubV19", "VBLHubV20", "VBLHubV21", UI_NAME }) do
    local old = guiParent:FindFirstChild(oldName)
    if old then pcall(function() old:Destroy() end) end
end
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

    -- Auto Corner (Zero 360 Spin, Realistic VBL Court) + 1x Auto Set
    AutoCornerEnabled = false,
    DemonCutNearNet = true,
    DemonCutDist = 15,
    CornerMode = "Auto Smart",

    AutoSetEnabled = false,
    SetTriggerRange = 16,
    SetKeyCode = Enum.KeyCode.Q,

    AutoJumpEnabled = false,
    HitRange = 16,
    InBoundsMargin = 6,
    HumanizeAim = true,
    LegitSmoothness = 26,
    SplitAxis = "Z",
    FieldWidth = 46,             -- Realistic VBL playable court width
    FieldLength = 88,            -- Realistic VBL playable court length (44 studs per half)
    FieldCenter = Vector3.new(0, 0, 0),
    CourtLocked = false,
    FloorY = 0,

    -- ESP & Hitbox
    AutoLock = false,
    LandingRingEnabled = true,
    AimLineEnabled = true,
    PlayerEspEnabled = false,
    QuickButtonsEnabled = true,
    HitboxEnabled = false,
    HitboxSize = 11,
    HitboxTransparency = 0.94,

    -- Movement, Fast Flags & Safe Guard
    CustomSpeedEnabled = false,
    WalkSpeed = 24,
    CustomJumpEnabled = false,
    JumpPower = 65,
    FastFlagsEnabled = false,
    SmoothAimGuard = true,
    SafeHitboxCap = true,

    ToggleKey = Enum.KeyCode.RightShift,
    CornerKey = Enum.KeyCode.G,
    SetKey = Enum.KeyCode.F,
}

local ActiveVisuals = { Aura = {}, Trail = {}, BallFX = {}, Avatar = {} }
local OriginalAvatarProps = {}
local HiddenBallOriginals = {}
local TrackedBallBoxes = {}
local ActiveBalls = {}
local DefaultWalkSpeed, DefaultJumpPower = 16, 50

-- Single-shot Auto Set state latch (guarantees STRICTLY 1 Set per incoming ball!)
local SetLatch = {
    Ball = nil,
    HasSetThisFlight = false,
    LastSetClock = 0,
}

---------------------------------------------------------------------
-- Cleanup Registration
---------------------------------------------------------------------
local function clearPlayerEsp()
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character then
            local hl = plr.Character:FindFirstChild("VBLPlayerESP")
            if hl then pcall(function() hl:Destroy() end) end
        end
    end
end

local function restoreHiddenBallVisuals()
    for part, origTrans in pairs(HiddenBallOriginals) do
        pcall(function() if part and part.Parent then part.Transparency = origTrans end end)
    end
    HiddenBallOriginals = {}
end

local function clearBallBoxes()
    for ball, box in pairs(TrackedBallBoxes) do
        pcall(function() if box and box.Parent then box:Destroy() end end)
        TrackedBallBoxes[ball] = nil
    end
end
local lock={active=false,focused=true}
local ground = {since=nil, block=0}
env.__VBLHubCleanup = function()
    for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
    for _, th in ipairs(Threads) do pcall(function() task.cancel(th) end) end
    for _, inst in ipairs(SpawnedInstances) do pcall(function() if inst and inst.Parent then inst:Destroy() end end) end
    clearBallBoxes()
    clearPlayerEsp()
    restoreHiddenBallVisuals()
    if lock.release then lock.release() end

    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if hum then
        if ground.turned==hum then hum.AutoRotate=true end
        if State.CustomSpeedEnabled then hum.WalkSpeed = DefaultWalkSpeed end
        if State.CustomJumpEnabled then hum.JumpPower = DefaultJumpPower end
    end
end

---------------------------------------------------------------------
-- Cached Event-Driven Ball Tracker (ZERO per-frame Workspace scans!)
---------------------------------------------------------------------
local function isBallCandidate(obj)
    if not obj then return false end
    if obj:IsA("Model") then
        if Players:GetPlayerFromCharacter(obj) then return false end
        local lower = string.lower(obj.Name)
        return string.find(lower, "client_ball", 1, true) ~= nil
            or string.find(lower, "ball", 1, true) ~= nil
            or string.find(lower, "volley", 1, true) ~= nil
    elseif obj:IsA("BasePart") and string.sub(obj.Name, 1, 3) ~= "VBL" then
        local lower = string.lower(obj.Name)
        return string.find(lower, "client_ball", 1, true) ~= nil
            or lower == "ball" or lower == "volleyball"
    end
    return false
end

local function extractBallPart(obj)
    if obj:IsA("BasePart") then return obj end
    if obj:IsA("Model") then return obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end

local onNewBallPart
local function registerWorkspaceChild(child)
    if not isBallCandidate(child) then return end
    task.delay(0.05, function()
        if not child or not child.Parent then return end
        local root = extractBallPart(child)
        if root then
            ActiveBalls[child] = root
            -- New ball spawned -> reset single-shot Set latch cleanly
            SetLatch.Ball = root
            SetLatch.HasSetThisFlight = false
            if onNewBallPart then onNewBallPart(root) end
        end
    end)
end

for _, child in ipairs(workspace:GetChildren()) do registerWorkspaceChild(child) end
trackConn(workspace.ChildAdded:Connect(registerWorkspaceChild))

local playScoreFXAt
local lastBallPosForScore = nil
local lastScoreFXClock = 0

local function triggerScoreFXOnce(pos)
    if not State.SelectedGameScoreFX or not playScoreFXAt then return end
    local now = os.clock()
    if (now - lastScoreFXClock) < 1.2 then return end
    lastScoreFXClock = now
    pcall(function() playScoreFXAt(pos) end)
end

trackConn(workspace.ChildRemoved:Connect(function(child)
    local root = ActiveBalls[child]
    if root then
        lastBallPosForScore = root.Position
        triggerScoreFXOnce(root.Position)
        if TrackedBallBoxes[root] then
            pcall(function() TrackedBallBoxes[root]:Destroy() end)
            TrackedBallBoxes[root] = nil
        end
        if SetLatch.Ball == root then
            SetLatch.Ball = nil
            SetLatch.HasSetThisFlight = false
        end
        ActiveBalls[child] = nil
    end
end))

-- Lightweight score watcher (ONLY checks shallow ReplicatedStorage & PlayerGui - zero workspace:GetDescendants lag!)
table.insert(Threads, task.spawn(function()
    local function hookScoreObj(obj)
        if obj:IsA("IntValue") or obj:IsA("NumberValue") then
            local ln = string.lower(obj.Name)
            if string.find(ln, "score", 1, true) or string.find(ln, "point", 1, true) then
                trackConn(obj:GetPropertyChangedSignal("Value"):Connect(function()
                    local pos = lastBallPosForScore or (LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") and LocalPlayer.Character.HumanoidRootPart.Position) or State.FieldCenter
                    triggerScoreFXOnce(pos)
                end))
            end
        end
    end
    for _, child in ipairs(ReplicatedStorage:GetChildren()) do
        hookScoreObj(child)
        if child:IsA("Folder") or child:IsA("Configuration") then
            for _, sub in ipairs(child:GetChildren()) do hookScoreObj(sub) end
        end
    end
    -- Also watch PlayerGui score TextLabels so Goal FX fires after EVERY scored point!
    for _, gui in ipairs(PlayerGui:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Name ~= UI_NAME then
            for _, desc in ipairs(gui:GetDescendants()) do
                if desc:IsA("TextLabel") then
                    local dn = string.lower(desc.Name)
                    local pn = desc.Parent and string.lower(desc.Parent.Name) or ""
                    if string.find(dn, "score", 1, true) or string.find(pn, "score", 1, true) then
                        local lastNum = tonumber(desc.Text)
                        trackConn(desc:GetPropertyChangedSignal("Text"):Connect(function()
                            local curNum = tonumber(desc.Text)
                            if curNum and (not lastNum or curNum > lastNum) then
                                local pos = lastBallPosForScore or (LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") and LocalPlayer.Character.HumanoidRootPart.Position) or State.FieldCenter
                                triggerScoreFXOnce(pos)
                            end
                            lastNum = curNum
                        end))
                    end
                end
            end
        end
    end
end))

local function getClosestCachedBall(originPos)
    local bestPart, bestDist = nil, math.huge
    for container, part in pairs(ActiveBalls) do
        if container and container.Parent and part and part.Parent then
            local d = (part.Position - originPos).Magnitude
            if d < bestDist then bestDist = d; bestPart = part end
        else
            ActiveBalls[container] = nil
        end
    end
    return bestPart, bestDist
end

---------------------------------------------------------------------
-- Mobile & PC Action Button Helpers (1x Auto Set + Auto ShiftLock)
---------------------------------------------------------------------
local cachedMobileSetBtn = nil
local cachedShiftLockBtn = nil

local function trimLower(str)
    return string.lower((string.gsub(str or "", "^%s*(.-)%s*$", "%1")))
end

local function findPlayerGuiButton(matchKeywords, excludeKeywords)
    for _, gui in ipairs(PlayerGui:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Name ~= UI_NAME and gui.Enabled then
            for _, desc in ipairs(gui:GetDescendants()) do
                if desc:IsA("GuiButton") and desc.Visible then
                    local btnName = trimLower(desc.Name)
                    local parentName = desc.Parent and trimLower(desc.Parent.Name) or ""
                    local lbl = desc:FindFirstChildWhichIsA("TextLabel", true)
                    local lblText = lbl and trimLower(lbl.Text) or ""

                    local excluded = false
                    for _, ex in ipairs(excludeKeywords) do
                        if string.find(btnName, ex, 1, true) or string.find(parentName, ex, 1, true) or string.find(lblText, ex, 1, true) then
                            excluded = true; break
                        end
                    end
                    if not excluded then
                        for _, kw in ipairs(matchKeywords) do
                            if btnName == kw or parentName == kw or lblText == kw
                                or string.find(btnName, kw, 1, true) or string.find(parentName, kw, 1, true) then
                                return desc
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

local function fireGuiButton(btn)
    if not btn then return false end
    -- One activation path per pass.
    if VirtualInputManager then
        local pos = btn.AbsolutePosition + btn.AbsoluteSize * .5
        local ok = pcall(function()
            VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 0)
            VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 0)
        end)
        if ok then return true end
    end
    if type(firesignal) == "function" then
        return pcall(function() firesignal(btn.Activated) end)
    end
    return false
end

local function findMobileSetButton()
    if cachedMobileSetBtn and cachedMobileSetBtn.Parent and cachedMobileSetBtn.Visible then
        return cachedMobileSetBtn
    end
    cachedMobileSetBtn = findPlayerGuiButton({ "set", "setbtn", "set_btn", "setbutton", "toss" }, { "setting", "reset", "preset", "asset" })
    return cachedMobileSetBtn
end

local function findMobileShiftLockButton()
    if cachedShiftLockBtn and cachedShiftLockBtn.Parent and cachedShiftLockBtn.Visible then
        return cachedShiftLockBtn
    end
    cachedShiftLockBtn = findPlayerGuiButton({ "shiftlock", "shift_lock", "mouselock", "shift lock" }, { "unlock", "block", "clock" })
    return cachedShiftLockBtn
end

-- Optional native toggle. Never toggle a pre-existing lock or use a blind mobile tap.
local function nativeState(btn)
    if btn then
        if not btn.Parent then return nil end
        for _,k in ipairs({"ShiftLockEnabled","IsLocked","Toggled"}) do
            local val=btn:GetAttribute(k)
            if type(val)=="boolean" then return val end
        end
        return nil
    end
    if not UserInputService.KeyboardEnabled then return nil end
    local ok,enabled=pcall(function()
        return UserSettings():GetService("UserGameSettings").RotationType==Enum.RotationType.CameraRelative
    end)
    if ok then return enabled end
    return nil
end
local function pressLock(btn)
    if btn then return fireGuiButton(btn) end
    if not VirtualInputManager then return false end
    return pcall(function()
        VirtualInputManager:SendKeyEvent(true,Enum.KeyCode.LeftShift,false,game)
        VirtualInputManager:SendKeyEvent(false,Enum.KeyCode.LeftShift,false,game)
    end)
end
function lock.release()
    if not lock.active then return end
    lock.active=false
    if lock.sent and nativeState(lock.btn)==true then pressLock(lock.btn) end
    if lock.saved and UserInputService.MouseBehavior==Enum.MouseBehavior.LockCenter then
        UserInputService.MouseBehavior=lock.saved
    end
    lock.saved,lock.btn,lock.sent=nil,nil,nil
end
local function setShiftLockActive(active)
    if not active or not State.AutoLock or not lock.focused or UserInputService:GetFocusedTextBox() then
        lock.release()
        return
    end
    if lock.active then return end
    lock.active=true
    if UserInputService.MouseBehavior==Enum.MouseBehavior.LockCenter then return end
    local btn=UserInputService.TouchEnabled and findMobileShiftLockButton() or nil
    local state=nativeState(btn)
    if state==true then return end
    if state==false and (btn or not UserInputService.TouchEnabled) and not UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
        and not UserInputService:IsKeyDown(Enum.KeyCode.RightShift) then
        lock.btn=btn
        lock.sent=pressLock(btn)
        if lock.sent then return end
    end
    if UserInputService.MouseEnabled and UserInputService.MouseBehavior==Enum.MouseBehavior.Default then
        lock.saved=UserInputService.MouseBehavior
        UserInputService.MouseBehavior=Enum.MouseBehavior.LockCenter
    end
end
trackConn(RunService.RenderStepped:Connect(function()
    if lock.active and lock.saved and UserInputService.MouseBehavior==Enum.MouseBehavior.Default then
        UserInputService.MouseBehavior=Enum.MouseBehavior.LockCenter
    end
end))
trackConn(UserInputService.WindowFocusReleased:Connect(function() lock.focused=false;lock.release() end))
trackConn(UserInputService.WindowFocused:Connect(function() lock.focused=true end))
trackConn(LocalPlayer.CharacterRemoving:Connect(function() lock.release();ground.since=nil end))

trackConn(UserInputService.JumpRequest:Connect(function()
    ground.block = os.clock() + .16
    ground.since = nil
end))
local function canSet(hum, root, now)
    if ground.owner ~= hum then ground.owner, ground.since = hum,nil end
    local h = hum:GetState()
    local standing = h == Enum.HumanoidStateType.Running or h == Enum.HumanoidStateType.Landed
        or h == Enum.HumanoidStateType.RunningNoPhysics
    if not standing or hum.Jump or hum.Health <= 0 or hum.Sit or hum.PlatformStand
        or hum.FloorMaterial == Enum.Material.Air or now < ground.block
        or math.abs(root.AssemblyLinearVelocity.Y) > 4 then
        ground.since = nil
        return false
    end
    ground.since = ground.since or now
    return now - ground.since >= .10
end
local function triggerSetActionOnce(hum,root)
    if not canSet(hum,root,os.clock()) or UserInputService:GetFocusedTextBox() then return false end
    if UserInputService.TouchEnabled then
        local btn = findMobileSetButton()
        if btn then return fireGuiButton(btn) end
    end
    if UserInputService.KeyboardEnabled and VirtualInputManager then
        return pcall(function()
            VirtualInputManager:SendKeyEvent(true, State.SetKeyCode, false, game)
            VirtualInputManager:SendKeyEvent(false, State.SetKeyCode, false, game)
        end)
    end
    return false
end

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
}

---------------------------------------------------------------------
-- Visuals Engine (Goal FX, Bundles, Ball Skins & Avatar)
---------------------------------------------------------------------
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
    State.SelectedAura = nil; State.SelectedTrail = nil; State.SelectedBallFX = nil
    State.SelectedGameBallSkin = nil; State.SelectedGameScoreFX = nil
    State.HeadlessEnabled = false; State.KorbloxRightEnabled = false
    State.KorbloxLeftEnabled = false; State.HaloEnabled = false; State.JumpBurstEnabled = false
end

playScoreFXAt = function(position)
    local tmpl = State.SelectedGameScoreFX
    if not tmpl then return end
    local SoundService = game:GetService("SoundService")
    pcall(function()
        local anchor = Instance.new("Part")
        anchor.Name = "VBLScoreFXAnchor"
        anchor.Anchored = true; anchor.CanCollide = false; anchor.CanTouch = false; anchor.CanQuery = false
        anchor.Transparency = 1; anchor.Size = Vector3.new(2, 2, 2); anchor.Position = position
        anchor.Parent = workspace
        trackInst(anchor)

        local clone = tmpl:Clone()
        if clone:IsA("BasePart") then
            clone.Anchored = true; clone.CanCollide = false; clone.CanTouch = false; clone.CanQuery = false
            clone.CFrame = CFrame.new(position)
            clone.Parent = anchor
        elseif clone:IsA("Model") then
            for _, p in ipairs(clone:GetDescendants()) do
                if p:IsA("BasePart") then
                    p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false
                end
            end
            clone:PivotTo(CFrame.new(position))
            clone.Parent = anchor
        else
            clone.Parent = anchor
        end

        local playedSound = false
        local soundsToClean = {}

        -- Reparent any ParticleEmitters/Attachments sitting inside a Folder directly onto `anchor` so they ALWAYS emit!
        for _, d in ipairs(clone:GetDescendants()) do
            if d:IsA("ParticleEmitter") then
                if d.Parent and d.Parent:IsA("Folder") then
                    d.Parent = anchor
                end
                local count = tonumber(d:GetAttribute("EmitCount")) or math.max(d.Rate, 35)
                d.Enabled = true
                d:Emit(count)
                task.delay(0.3, function()
                    if d and d.Parent then d.Enabled = false end
                end)
            elseif d:IsA("Sound") then
                local s = d:Clone()
                s.TimePosition = 0
                if s.Volume <= 0 then s.Volume = 1 end
                s.Parent = SoundService
                s:Play()
                table.insert(soundsToClean, s)
                playedSound = true
            end
        end

        if clone:IsA("ParticleEmitter") then
            clone.Parent = anchor
            clone.Enabled = true
            clone:Emit(35)
            task.delay(0.3, function() if clone and clone.Parent then clone.Enabled = false end end)
        elseif clone:IsA("Sound") then
            local s = clone:Clone()
            s.TimePosition = 0
            if s.Volume <= 0 then s.Volume = 1 end
            s.Parent = SoundService
            s:Play()
            table.insert(soundsToClean, s)
            playedSound = true
        end

        -- Fallback: search ReplicatedStorage for a matching Sound if template had none
        if not playedSound then
            local targetLower = string.lower(tmpl.Name)
            for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
                if obj:IsA("Sound") and string.find(string.lower(obj.Name), targetLower, 1, true) then
                    local s = obj:Clone()
                    s.TimePosition = 0
                    if s.Volume <= 0 then s.Volume = 1 end
                    s.Parent = SoundService
                    s:Play()
                    table.insert(soundsToClean, s)
                    break
                end
            end
        end

        task.delay(3.0, function()
            if anchor and anchor.Parent then anchor:Destroy() end
            for _, s in ipairs(soundsToClean) do
                if s and s.Parent then s:Destroy() end
            end
        end)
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
            clone.Massless = true; clone.Anchored = false; clone.CFrame = ballPart.CFrame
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
    hl.Name = "VBLBallHighlight"; hl.FillColor = item.Primary; hl.OutlineColor = item.Secondary
    hl.FillTransparency = 0.55; hl.OutlineTransparency = 0; hl.Adornee = ballPart; hl.Parent = ballPart

    local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 0.75, 0); a0.Parent = ballPart
    local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -0.75, 0); a1.Parent = ballPart
    local trail = Instance.new("Trail")
    trail.Name = "VBLBallTrail"; trail.Attachment0 = a0; trail.Attachment1 = a1
    trail.Color = ColorSequence.new(item.Primary, item.Secondary)
    trail.Lifetime = 0.4; trail.LightEmission = 0.8; trail.Parent = ballPart

    table.insert(ActiveVisuals.BallFX, hl); table.insert(ActiveVisuals.BallFX, trail)
    table.insert(ActiveVisuals.BallFX, a0); table.insert(ActiveVisuals.BallFX, a1)
end

local function applyBallFX(item)
    clearCategory("BallFX")
    State.SelectedBallFX = item
    for _, ball in pairs(ActiveBalls) do
        if ball and ball.Parent then attachBallFXToPart(ball, item) end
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
    stump.Name = "VBLKorbloxStump"; stump.Size = Vector3.new(0.55, 1.05, 0.55)
    stump.Color = Color3.fromRGB(32, 36, 58); stump.Material = Enum.Material.SmoothPlastic
    stump.CanCollide = false; stump.CanTouch = false; stump.CanQuery = false; stump.Massless = true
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
    halo.CanCollide = false; halo.CanTouch = false; halo.CanQuery = false; halo.Massless = true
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
    trackConn(hum.Jumping:Connect(function(isJumping)
        if isJumping and State.JumpBurstEnabled and root and root.Parent then
            local burst = Instance.new("ParticleEmitter")
            burst.Color = ColorSequence.new(Color3.fromRGB(0, 245, 185), Color3.fromRGB(255, 255, 255))
            burst.Lifetime = NumberRange.new(0.25, 0.45); burst.Speed = NumberRange.new(10, 18)
            burst.SpreadAngle = Vector2.new(180, 180)
            burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
            burst.LightEmission = 0.8; burst.Rate = 0; burst.Parent = root
            burst:Emit(16)
            task.delay(0.55, function() if burst and burst.Parent then burst:Destroy() end end)
        end
    end))
end

if LocalPlayer.Character then bindJumpBurst(LocalPlayer.Character) end

trackConn(LocalPlayer.CharacterAdded:Connect(function(char)
    task.wait(0.5)
    bindJumpBurst(char)
    if State.HeadlessEnabled or State.KorbloxRightEnabled or State.KorbloxLeftEnabled or State.HaloEnabled then
        applyAvatarCosmetics()
    end
end))

-- Equips a Bundle (automatically extracts and equips any Ball Skin + Goal/Score FX inside the bundle!)
local function equipBundleTemplate(bundleObj)
    if not bundleObj then return end
    local equippedSomething = false
    for _, sub in ipairs(bundleObj:GetDescendants()) do
        if (sub:IsA("Model") or sub:IsA("MeshPart")) and (string.find(string.lower(sub.Name), "ball", 1, true) or string.find(string.lower(sub.Parent.Name), "ball", 1, true)) then
            clearCategory("BallFX")
            State.SelectedGameBallSkin = sub
            for _, ball in pairs(ActiveBalls) do
                if ball and ball.Parent then applyGameBallSkinToPart(ball, sub) end
            end
            equippedSomething = true
            break
        end
    end
    for _, sub in ipairs(bundleObj:GetDescendants()) do
        if sub:IsA("ParticleEmitter") then
            local container = (sub.Parent and sub.Parent ~= bundleObj) and sub.Parent or bundleObj
            State.SelectedGameScoreFX = container
            local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if root then playScoreFXAt(root.Position + Vector3.new(0, 2, 0)) end
            equippedSomething = true
            break
        end
    end
    if not equippedSomething then
        -- If bundle itself is a single visual model/effect
        if bundleObj:FindFirstChildWhichIsA("ParticleEmitter", true) then
            State.SelectedGameScoreFX = bundleObj
            local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if root then playScoreFXAt(root.Position + Vector3.new(0, 2, 0)) end
        elseif bundleObj:IsA("Model") or bundleObj:IsA("BasePart") then
            clearCategory("BallFX")
            State.SelectedGameBallSkin = bundleObj
            for _, ball in pairs(ActiveBalls) do
                if ball and ball.Parent then applyGameBallSkinToPart(ball, bundleObj) end
            end
        end
    end
end

local function applyCatalogItem(item)
    if item.Category == "BallFX" then applyBallFX(item)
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
        for _, ball in pairs(ActiveBalls) do
            if ball and ball.Parent then applyGameBallSkinToPart(ball, item.Template) end
        end
    elseif item.Category == "GoalFX" and item.Template then
        State.SelectedGameScoreFX = item.Template
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then playScoreFXAt(root.Position + Vector3.new(0, 2, 0)) end
    elseif item.Category == "Bundle" and item.Template then
        equipBundleTemplate(item.Template)
    end
end

---------------------------------------------------------------------
-- Zero-Lag Nearly-Invisible Ball Hitbox Expander
---------------------------------------------------------------------
local function getEffectiveHitboxSize()
    return State.SafeHitboxCap and math.min(State.HitboxSize, 16) or State.HitboxSize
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
    box.Color = Color3.fromRGB(0, 235, 185); box.Material = Enum.Material.SmoothPlastic
    box.CastShadow = false; box.Transparency = State.HitboxTransparency
    box.CanCollide = false; box.CanTouch = true; box.CanQuery = true
    box.Anchored = false; box.Massless = true
    -- Weld directly to ballPart so C++ physics moves it at ZERO Lua RenderStepped cost!
    local weld = Instance.new("WeldConstraint")
    weld.Part0 = ballPart
    weld.Part1 = box
    weld.Parent = box
    box.Parent = parentTarget
    TrackedBallBoxes[ballPart] = box
end

onNewBallPart = function(root)
    if State.HitboxEnabled then attachHitboxToBall(root) end
    if State.SelectedBallFX then attachBallFXToPart(root, State.SelectedBallFX) end
    if State.SelectedGameBallSkin then applyGameBallSkinToPart(root, State.SelectedGameBallSkin) end
end

local function syncBallHitboxesNow()
    if not State.HitboxEnabled then clearBallBoxes(); return end
    for _, ball in pairs(ActiveBalls) do
        if ball and ball.Parent then onNewBallPart(ball) end
    end
end

---------------------------------------------------------------------
local court = {nextScan=0,mode="Поиск",normal=Vector3.new(0,0,1),tuning={},style="Standard"}
local function orient(v)
    local f=Vector3.new(v.X,0,v.Z)
    if f.Magnitude < .01 then return false end
    court.normal=f.Unit
    State.SplitAxis=math.abs(f.X)>math.abs(f.Z) and "X" or "Z"
    return true
end
local function side(pos)
    return (pos-State.FieldCenter):Dot(court.normal)
end
local function within(pos)
    local d=pos-State.FieldCenter
    return math.abs(side(pos))<=State.FieldLength*.5+9 and
        math.abs(d:Dot(Vector3.new(-court.normal.Z,0,court.normal.X)))<=State.FieldWidth*.5+7
end

local function findNearestCourtToPlayer()
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return false, "No Character" end
    local myPos = root.Position
    if court.manual and State.CourtLocked and within(myPos) then return true,"Вручную" end
    court.manual=false
    court.nextScan=os.clock()+1.5
    local bestNet, bestNetDist = nil, 90
    local bestFloor, bestFloorDist = nil, 100

    -- Fast shallow scan (checks top-level + Map/Court/Arena folders without full workspace:GetDescendants lag!)
    local candidates = {}
    for _, child in ipairs(workspace:GetChildren()) do
        if child:IsA("BasePart") then
            table.insert(candidates, child)
        elseif child:IsA("Folder") or child:IsA("Model") then
            local cn = string.lower(child.Name)
            if not Players:GetPlayerFromCharacter(child) and (string.find(cn, "court", 1, true) or string.find(cn, "map", 1, true)
                or string.find(cn, "arena", 1, true) or string.find(cn, "field", 1, true) or string.find(cn, "net", 1, true)
                or string.find(cn, "game", 1, true) or string.find(cn, "gym", 1, true)) then
                for _, sub in ipairs(child:GetDescendants()) do
                    if sub:IsA("BasePart") then table.insert(candidates, sub) end
                end
            end
        end
    end

    for _, obj in ipairs(candidates) do
        if obj.Name~="VBLAimLine" and obj.Name~="VBLTargetSpot" then
            local lower = string.lower(obj.Name)
            local dist = (obj.Position - myPos).Magnitude
            if dist < bestNetDist and (lower == "net" or string.find(lower, "net", 1, true)) and math.max(obj.Size.X, obj.Size.Z) >= 15 then
                bestNetDist = dist; bestNet = obj
            elseif dist < bestFloorDist and (string.find(lower, "court", 1, true) or string.find(lower, "floor", 1, true) or string.find(lower, "field", 1, true))
                and obj.Size.X >= 24 and obj.Size.Z >= 24 and obj.Size.X <= 260 and obj.Size.Z <= 280 then
                bestFloorDist = dist; bestFloor = obj
            end
        end
    end
    if bestNet and bestFloor and (bestNet.Position-bestFloor.Position).Magnitude>24 then
        if bestFloorDist+12<bestNetDist then bestNet=nil else bestFloor=nil end
    end
    local ref=bestNet or bestFloor
    State.CourtLocked=false
    court.ref=nil
    court.mode="Нет площадки"
    if not ref then return false,"Укажи центр сетки" end
    local wide=ref.Size.X>=ref.Size.Z
    local zNormal=(bestNet and wide) or (not bestNet and not wide)
    if not orient(zNormal and ref.CFrame.LookVector or ref.CFrame.RightVector) then return false,"Ось?" end
    local w=bestNet and math.max(ref.Size.X,ref.Size.Z)*.88 or math.min(ref.Size.X,ref.Size.Z)*.65
    local l=bestFloor and math.max(bestFloor.Size.X,bestFloor.Size.Z)*.65 or 76
    local function dimension(key, fallback, low, high)
        local n=tonumber(ref:GetAttribute(key)) or (bestFloor and tonumber(bestFloor:GetAttribute(key)))
        return math.clamp(math.floor((n or fallback)+.5),low,high), n~=nil
    end
    local width,exactW=dimension("PlayableWidth",math.clamp(w,34,52),30,100)
    local length,exactL=dimension("PlayableLength",math.clamp(l,60,88),50,160)
    State.FieldWidth,State.FieldLength=width,length
    State.FloorY=bestFloor and bestFloor.Position.Y+bestFloor.Size.Y*.5 or myPos.Y-3
    State.FieldCenter=Vector3.new(ref.Position.X,State.FloorY,ref.Position.Z)
    court.ref=ref
    court.mode=exactW and exactL and "Размеры карты" or "Оценка"
    State.CourtLocked=within(myPos)
    if not State.CourtLocked then court.mode="Вне площадки"; return false,court.mode end
    return true,ref.Name
end
local function isSameSideOfNet(a,b)
    return (side(a)>=0)==(side(b)>=0)
end
local function getDistanceToNetLine(pos)
    return State.CourtLocked and math.abs(side(pos)) or math.huge
end
local function readStyle()
    for _,obj in ipairs({LocalPlayer,LocalPlayer.Character}) do
        for _,key in ipairs({"EquippedStyle","CurrentStyle","Style"}) do
            local raw=obj:GetAttribute(key)
            if type(raw)=="string" and trimLower(raw)~="" then return raw end
        end
    end
    for _,obj in ipairs({LocalPlayer,LocalPlayer.Character}) do
        for _,key in ipairs({"EquippedStyle","CurrentStyle","Style"}) do
            local val=obj:FindFirstChild(key,true)
            if val and val:IsA("StringValue") and trimLower(val.Value)~="" then return val.Value end
        end
    end
    return "Standard"
end

local function getStyleProfile()
    local raw=court.style
    local s=trimLower(raw)

    if string.find(s, "ushijima", 1, true) or string.find(s, "wakatoshi", 1, true)
        or string.find(s, "bokuto", 1, true) or string.find(s, "kiryu", 1, true)
        or string.find(s, "sanu", 1, true) or string.find(s, "timeskip", 1, true) then
        -- Power spikers: pull back depth so heavy hits stay inside the backline!
        return tostring(raw), 0.72, 0.86
    elseif string.find(s, "oikawa", 1, true) or string.find(s, "sakusa", 1, true)
        or string.find(s, "atsumu", 1, true) or string.find(s, "miya", 1, true) then
        -- Curve/Spin spikers: pull in sideline width so curve bends IN-bounds!
        return tostring(raw), 0.82, 0.76
    end
    return (raw and tostring(raw) or "Standard"), 0.82, 0.88
end

local function profile()
    local id,d,w=getStyleProfile()
    local tune=court.tuning[trimLower(id)] or {}
    return id,math.clamp(tune.d or tonumber(LocalPlayer:GetAttribute("SpikeDepthScale")) or d,.25,1),
        math.clamp(tune.w or tonumber(LocalPlayer:GetAttribute("SpikeWidthScale")) or w,.25,1)
end
local function getEnemyTargetsForPlayer(pos)
    local _,depth,width=profile()
    local f=court.normal*(side(pos)>=0 and -1 or 1)
    local right=Vector3.new(-f.Z,0,f.X)
    local margin=math.clamp(State.InBoundsMargin,4,18)
    local edge=math.max(0,State.FieldWidth*.5-margin)*width
    local deep=math.max(5,(State.FieldLength*.5-margin)*depth)
    local points={}
    local function pair(key,z)
        local center=State.FieldCenter+f*z
        local lateral=(pos-State.FieldCenter):Dot(right)
        local span=(math.abs(side(pos))+z)*math.tan(math.rad(66))
        points[key.."Left"]=center+right*math.clamp(lateral-span,-edge,edge)
        points[key.."Right"]=center+right*math.clamp(lateral+span,-edge,edge)

    end
    pair("Deep",deep)
    pair("Mid",math.max(5,deep*.62))
    pair("Cut",math.min(deep,7.5))
    return points
end

---------------------------------------------------------------------
-- Cached Player Root Tracker (Zero GetPlayers/FindFirstChild in RenderStepped!)
---------------------------------------------------------------------
local CachedPlayerRoots = {}

local function trackPlayerCharacter(plr)
    if plr == LocalPlayer then return end
    local function onChar(char)
        CachedPlayerRoots[plr] = char and char:WaitForChild("HumanoidRootPart", 3) or nil
    end
    if plr.Character then onChar(plr.Character) end
    trackConn(plr.CharacterAdded:Connect(onChar))
    trackConn(plr.CharacterRemoving:Connect(function() CachedPlayerRoots[plr] = nil end))
end

for _, plr in ipairs(Players:GetPlayers()) do trackPlayerCharacter(plr) end
trackConn(Players.PlayerAdded:Connect(trackPlayerCharacter))
trackConn(Players.PlayerRemoving:Connect(function(plr) CachedPlayerRoots[plr] = nil end))

-- Evaluate projected defender positions, interception lanes and approach angle in court space.
local function pickMostOpenSpot(candidates, originPos)
    local best,score=candidates[1],-math.huge
    for _,spot in ipairs(candidates) do
        local delta=spot-originPos
        local ray=Vector3.new(delta.X,0,delta.Z)
        local dist=math.max(ray.Magnitude,.01)
        local lead=math.clamp(dist/95,.10,.55)
        local clearance,lane=32,14
        for _,r in pairs(CachedPlayerRoots) do
            if r and r.Parent and within(r.Position) and not isSameSideOfNet(originPos,r.Position) then
                local vel=r.AssemblyLinearVelocity
                local drift=Vector3.new(vel.X,0,vel.Z)*lead
                if drift.Magnitude>7 then drift=drift.Unit*7 end
                local d=r.Position+drift-originPos
                local offset=Vector3.new(d.X,0,d.Z)
                local fraction=math.clamp(offset:Dot(ray)/(dist*dist),0,1)
                clearance=math.min(clearance,(offset-ray).Magnitude)
                lane=math.min(lane,(offset-ray*fraction).Magnitude)
            end
        end
        local forward=math.abs(ray:Dot(court.normal))/dist
        local rank=clearance+.45*lane+.10*math.abs(side(spot))-12*math.max(0,.58-forward)
        if rank>score then score,best=rank,spot end
    end
    return best
end

local function computeEnemyTarget(originPos)
    local t = getEnemyTargetsForPlayer(originPos)
    local nearNet = getDistanceToNetLine(originPos) <= State.DemonCutDist
    local chosen, isDemon = nil, false

    if State.CornerMode == "Demon Cut" or (State.CornerMode=="Auto Smart" and State.DemonCutNearNet and nearNet) then
        chosen, isDemon = pickMostOpenSpot({ t.CutLeft, t.CutRight }, originPos), true
    elseif State.CornerMode == "Enemy Left" then
        chosen = t.DeepLeft
    elseif State.CornerMode == "Enemy Right" then
        chosen = t.DeepRight
    elseif State.CornerMode == "Line Shot" then
        chosen = ((t.DeepLeft - originPos).Magnitude <= (t.DeepRight - originPos).Magnitude) and t.DeepLeft or t.DeepRight
    elseif State.CornerMode == "Cross Cut" then
        chosen = ((t.DeepLeft - originPos).Magnitude >= (t.DeepRight - originPos).Magnitude) and t.DeepLeft or t.DeepRight
    else
        chosen = pickMostOpenSpot({ t.DeepLeft, t.DeepRight, t.MidLeft, t.MidRight }, originPos)
    end

    return chosen, isDemon
end

-- Project the ball centre until the bottom of the ball meets the floor.
local function predictBallLanding(ball, floorY)
    local p,v=ball.Position,ball.AssemblyLinearVelocity
    local g=workspace.Gravity
    local radius=math.max(0,ball.Size.Y*.5)
    local h=p.Y-floorY-radius
    if g<=0 or h<-.5 or (h<.08 and v.Y<=0) then return nil end
    h=math.max(h,0)
    local time=(v.Y+math.sqrt(v.Y*v.Y+2*g*h))/g
    if time<=.01 or time>8 then return nil end
    return Vector3.new(p.X+v.X*time,floorY,p.Z+v.Z*time),time,radius
end
local function inLines(pos)
    local right=Vector3.new(-court.normal.Z,0,court.normal.X)
    return math.abs(side(pos))<=State.FieldLength*.5 and
        math.abs((pos-State.FieldCenter):Dot(right))<=State.FieldWidth*.5
end

local function findNearestTeammatePos(originPos)
    local bestPos, bestDist = nil, math.huge
    for plr, r in pairs(CachedPlayerRoots) do
        if r and r.Parent then
            local pos = r.Position
            local sameSide = (not State.CourtLocked and LocalPlayer.Team and plr.Team==LocalPlayer.Team) or (State.CourtLocked and within(pos) and isSameSideOfNet(originPos, pos))
            local d = (pos - originPos).Magnitude
            if sameSide and d < bestDist and d > 3 and d < 120 then
                bestDist = d; bestPos = pos
            end
        end
    end
    return bestPos
end

---------------------------------------------------------------------
-- UI Builder (v10 Aurora Glass UI)
---------------------------------------------------------------------
    -- Shortest-arc yaw rotation + forward clamp (±68° toward enemy net) -> 360° spin is IMPOSSIBLE!
    local function getEnemyForwardDir(originPos)
        if State.CourtLocked then return court.normal*(side(originPos)>=0 and -1 or 1) end
        local cam = workspace.CurrentCamera

        local fwd = cam and Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z) or Vector3.new(0, 0, -1)
        return (fwd.Magnitude > 0.05) and fwd.Unit or Vector3.new(0, 0, -1)
    end

    local function clampForwardDir(dir, fwdDir)
        local fYaw = math.atan2(-fwdDir.X, -fwdDir.Z)
        local tYaw = math.atan2(-dir.X, -dir.Z)
        local delta = (tYaw - fYaw + math.pi) % (2 * math.pi) - math.pi
        local maxAngle = math.rad(68)
        local clamped = math.clamp(delta, -maxAngle, maxAngle)
        local finalYaw = fYaw + clamped
        return Vector3.new(-math.sin(finalYaw), 0, -math.cos(finalYaw)).Unit
    end

    local function turnRootShortestYaw(root, targetDir, alpha)
        local curLook = root.CFrame.LookVector
        local curYaw = math.atan2(-curLook.X, -curLook.Z)
        local tgtYaw = math.atan2(-targetDir.X, -targetDir.Z)
        local diff = (tgtYaw - curYaw + math.pi) % (2 * math.pi) - math.pi
        root.AssemblyAngularVelocity = Vector3.zero
        if math.abs(diff) < 0.03 then return end
        local newYaw = curYaw + diff * math.clamp(alpha, 0.1, 1)
        root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, newYaw, 0)
    end

    local ScreenGui = trackInst(Instance.new("ScreenGui"))
ScreenGui.Name = "VBLHubV22"; ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling; ScreenGui.Parent = guiParent

local AdornFolder = Instance.new("Folder"); AdornFolder.Name = "VBLAdornments"; AdornFolder.Parent = ScreenGui

local AimLineAdorn = Instance.new("LineHandleAdornment")
AimLineAdorn.Name = "VBLAimLine"; AimLineAdorn.Adornee = workspace.Terrain
AimLineAdorn.Thickness = 4; AimLineAdorn.Color3 = Color3.fromRGB(0, 240, 190)
AimLineAdorn.Transparency = 0.2; AimLineAdorn.AlwaysOnTop = true; AimLineAdorn.Visible = false; AimLineAdorn.Parent = AdornFolder

local TargetSpotAdorn = Instance.new("CylinderHandleAdornment")
TargetSpotAdorn.Name = "VBLTargetSpot"; TargetSpotAdorn.Adornee = workspace.Terrain
TargetSpotAdorn.Height = 0.12; TargetSpotAdorn.Radius = 2.0; TargetSpotAdorn.InnerRadius = 0
TargetSpotAdorn.Color3 = Color3.fromRGB(0, 240, 190); TargetSpotAdorn.Transparency = 0.35
TargetSpotAdorn.AlwaysOnTop = true; TargetSpotAdorn.Visible = false; TargetSpotAdorn.Parent = AdornFolder

local LandingRingAdorn = Instance.new("CylinderHandleAdornment")
LandingRingAdorn.Name = "VBLLandingRing"; LandingRingAdorn.Adornee = workspace.Terrain
LandingRingAdorn.Height = 0.08; LandingRingAdorn.Radius = 2.6; LandingRingAdorn.InnerRadius = 2.1
LandingRingAdorn.Color3 = Color3.fromRGB(0, 240, 190); LandingRingAdorn.Transparency = 0.35
LandingRingAdorn.Visible = false; LandingRingAdorn.Parent = AdornFolder
local paths={plan={},flight={},gold=Color3.fromRGB(255,201,60),blue=Color3.fromRGB(72,217,255),out=Color3.fromRGB(255,83,98)}
local function drawPath(pool,from,to,lift,color)
    if not from then
        if pool.shown then
            for _,line in ipairs(pool) do line.Visible=false end
            pool.shown=false
        end
        return
    end
    pool.shown=true
    local prev=from
    for i=1,20 do
        local line=pool[i]
        if not line then
            line=Instance.new("LineHandleAdornment")
            line.Adornee=workspace.Terrain
            line.AlwaysOnTop=true
            line.Thickness=pool==paths.flight and 3 or 2
            line.Transparency=.08
            line.Parent=AdornFolder
            pool[i]=line
        end
        local u=i/20
        local point=from+(to-from)*u+Vector3.new(0,lift*4*u*(1-u),0)
        local length=(point-prev).Magnitude
        line.Visible=length>.001
        if line.Visible then
            line.Color3=color
            line.Length=length*(pool==paths.plan and .73 or 1)
            line.CFrame=CFrame.lookAt(prev,point)
        end
        prev=point
    end
end
local function clearPaths()
    drawPath(paths.plan);drawPath(paths.flight)
    AimLineAdorn.Visible=false;TargetSpotAdorn.Visible=false;LandingRingAdorn.Visible=false
end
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
    trackConn(dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true; dragStart = input.Position; startPos = targetFrame.Position
            input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end)
        end
    end))
    trackConn(dragHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then dragInput = input end
    end))
    trackConn(UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
end

local FloatingToggle = Instance.new("TextButton")
FloatingToggle.Name = "VBLFloatingToggle"; FloatingToggle.Size = UDim2.fromOffset(56, 56)
FloatingToggle.Position = UDim2.new(0, 16, 0.42, -28); FloatingToggle.BackgroundColor3 = Color3.fromRGB(11, 15, 25)
FloatingToggle.Font = Enum.Font.GothamBlack; FloatingToggle.Text = "VBL"
FloatingToggle.TextColor3 = Color3.fromRGB(235, 255, 250); FloatingToggle.TextSize = 14
FloatingToggle.ZIndex = 10; FloatingToggle.Parent = ScreenGui
addCorner(FloatingToggle, 28)
local floatStroke = addStroke(FloatingToggle, Color3.fromRGB(255, 255, 255), 2.2, 0.05)
addGradient(floatStroke, Color3.fromRGB(76, 222, 194), Color3.fromRGB(130, 118, 255), 45)
makeDraggable(FloatingToggle, FloatingToggle)

local MainFrame = Instance.new("Frame")
MainFrame.Size = UDim2.fromOffset(585, 435); MainFrame.AnchorPoint = Vector2.new(0.5, 0.5)
MainFrame.Position = UDim2.new(0.5, 0, 0.5, 0); MainFrame.BackgroundColor3 = Color3.fromRGB(11, 12, 16)
MainFrame.BorderSizePixel = 0; MainFrame.ClipsDescendants = true; MainFrame.Visible = false; MainFrame.Parent = ScreenGui
addCorner(MainFrame, 18)

local mainStroke = addStroke(MainFrame, Color3.fromRGB(255, 255, 255), 1.8, 0.15)
addGradient(mainStroke, Color3.fromRGB(76, 222, 194), Color3.fromRGB(130, 118, 255), 125)

local mainBgGrad = Instance.new("UIGradient")
mainBgGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 15, 22)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(11, 12, 16)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(24, 15, 20)),
})
mainBgGrad.Rotation = 135; mainBgGrad.Parent = MainFrame

local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
local function fitMenu(size)
    return math.max(.2,math.min(1,(size.X-18)/585,(size.Y-54)/435))
end
local BaseScale=fitMenu(vp)
local MainScale = Instance.new("UIScale"); MainScale.Scale = 0.05; MainScale.Parent = MainFrame

local TopGlow = Instance.new("Frame")
TopGlow.Size = UDim2.new(1, 0, 0, 3); TopGlow.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
TopGlow.BorderSizePixel = 0; TopGlow.ZIndex = 3; TopGlow.Parent = MainFrame
addGradient(TopGlow, Color3.fromRGB(76, 222, 194), Color3.fromRGB(130, 118, 255), 0)

local TopBar = Instance.new("Frame")
TopBar.Size = UDim2.new(1, 0, 0, 54); TopBar.Position = UDim2.fromOffset(0, 3)
TopBar.BackgroundColor3 = Color3.fromRGB(14, 19, 31); TopBar.BackgroundTransparency = 0.15
TopBar.BorderSizePixel = 0; TopBar.ZIndex = 2; TopBar.Parent = MainFrame
makeDraggable(TopBar, MainFrame)

local LogoBadge = Instance.new("Frame")
LogoBadge.Size = UDim2.fromOffset(34, 34); LogoBadge.Position = UDim2.fromOffset(14, 10)
LogoBadge.BackgroundColor3 = Color3.fromRGB(255, 255, 255); LogoBadge.BorderSizePixel = 0
LogoBadge.ZIndex = 3; LogoBadge.Parent = TopBar
addCorner(LogoBadge, 10); addGradient(LogoBadge, Color3.fromRGB(76, 222, 194), Color3.fromRGB(130, 118, 255), 135)

local LogoText = Instance.new("TextLabel")
LogoText.Size = UDim2.fromScale(1, 1); LogoText.BackgroundTransparency = 1
LogoText.Font = Enum.Font.GothamBlack; LogoText.Text = "V"
LogoText.TextColor3 = Color3.fromRGB(9, 13, 22); LogoText.TextSize = 18; LogoText.ZIndex = 4; LogoText.Parent = LogoBadge

local Title = Instance.new("TextLabel")
Title.Size = UDim2.fromOffset(220, 20); Title.Position = UDim2.fromOffset(58, 9)
Title.BackgroundTransparency = 1; Title.Font = Enum.Font.GothamBlack
Title.Text = "VBL HUB"; Title.TextColor3 = Color3.fromRGB(242, 248, 255)
Title.TextSize = 16; Title.TextXAlignment = Enum.TextXAlignment.Left; Title.ZIndex = 3; Title.Parent = TopBar

local SubTitle = Instance.new("TextLabel")
SubTitle.Size = UDim2.fromOffset(310, 14); SubTitle.Position = UDim2.fromOffset(58, 30)
SubTitle.BackgroundTransparency = 1; SubTitle.Font = Enum.Font.GothamSemibold
SubTitle.Text = "COURT CONTROL    /    22"; SubTitle.TextColor3 = Color3.fromRGB(144, 200, 220)
SubTitle.TextSize = 10; SubTitle.TextXAlignment = Enum.TextXAlignment.Left; SubTitle.ZIndex = 3; SubTitle.Parent = TopBar

local StatusPill = Instance.new("Frame")
StatusPill.Size = UDim2.fromOffset(82, 24); StatusPill.Position = UDim2.new(1, -134, 0.5, -12)
StatusPill.BackgroundColor3 = Color3.fromRGB(16, 36, 36); StatusPill.BorderSizePixel = 0
StatusPill.ZIndex = 3; StatusPill.Parent = TopBar
addCorner(StatusPill, 12); addStroke(StatusPill, Color3.fromRGB(0, 235, 175), 1, 0.45)

local StatusTxt = Instance.new("TextLabel")
StatusTxt.Size = UDim2.fromScale(1, 1); StatusTxt.BackgroundTransparency = 1
StatusTxt.Font = Enum.Font.GothamBold; StatusTxt.Text = "● VBL 22"
StatusTxt.TextColor3 = Color3.fromRGB(0, 240, 185); StatusTxt.TextSize = 10; StatusTxt.ZIndex = 4; StatusTxt.Parent = StatusPill

local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.fromOffset(32, 32); MinBtn.Position = UDim2.new(1, -44, 0.5, -16)
MinBtn.BackgroundColor3 = Color3.fromRGB(24, 31, 48); MinBtn.Font = Enum.Font.GothamBold
MinBtn.Text = "—"; MinBtn.TextColor3 = Color3.fromRGB(215, 230, 250); MinBtn.TextSize = 15
MinBtn.ZIndex = 3; MinBtn.Parent = TopBar
addCorner(MinBtn, 9); addStroke(MinBtn, Color3.fromRGB(65, 85, 125), 1, 0.45)

local NavBar = Instance.new("Frame")
NavBar.Size = UDim2.new(1, -28, 0, 38); NavBar.Position = UDim2.fromOffset(14, 63)
NavBar.BackgroundColor3 = Color3.fromRGB(15, 20, 33); NavBar.BorderSizePixel = 0; NavBar.ZIndex = 2; NavBar.Parent = MainFrame
addCorner(NavBar, 11); addStroke(NavBar, Color3.fromRGB(48, 64, 98), 1, 0.45)

local NavLayout = Instance.new("UIListLayout")
NavLayout.FillDirection = Enum.FillDirection.Horizontal; NavLayout.Padding = UDim.new(0, 6)
NavLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center; NavLayout.VerticalAlignment = Enum.VerticalAlignment.Center
NavLayout.Parent = NavBar

local ContentHolder = Instance.new("Frame")
ContentHolder.Size = UDim2.new(1, -28, 1, -116); ContentHolder.Position = UDim2.fromOffset(14, 108)
ContentHolder.BackgroundTransparency = 1; ContentHolder.ZIndex = 2; ContentHolder.Parent = MainFrame

local isMenuOpen = false
local function setMenuVisible(show)
    isMenuOpen = show
    if show then
        MainFrame.Visible = true
        MainScale.Scale = BaseScale * 0.82
        TweenService:Create(MainScale, TweenInfo.new(0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = BaseScale }):Play()
        FloatingToggle.BackgroundColor3 = Color3.fromRGB(11, 15, 25)
    else
        local tw = TweenService:Create(MainScale, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = BaseScale * 0.82 })
        tw:Play()
        tw.Completed:Connect(function() if not isMenuOpen then MainFrame.Visible = false end end)
        FloatingToggle.BackgroundColor3 = Color3.fromRGB(22, 34, 58)
    end
end

MinBtn.MouseButton1Click:Connect(function() setMenuVisible(false) end)
FloatingToggle.MouseButton1Click:Connect(function() setMenuVisible(not isMenuOpen) end)

table.insert(Threads, task.spawn(function()
    local splash = Instance.new("Frame")
    splash.Size = UDim2.fromOffset(300, 84); splash.AnchorPoint = Vector2.new(0.5, 0.5)
    splash.Position = UDim2.new(0.5, 0, 0.5, 0); splash.BackgroundColor3 = Color3.fromRGB(10, 14, 24)
    splash.BackgroundTransparency = 1; splash.ZIndex = 20; splash.Parent = ScreenGui
    addCorner(splash, 16)
    local spStroke = addStroke(splash, Color3.fromRGB(255, 255, 255), 2, 0.1)
    addGradient(spStroke, Color3.fromRGB(0, 240, 195), Color3.fromRGB(130, 85, 255), 35)
    local sScale = Instance.new("UIScale"); sScale.Scale = 0.7; sScale.Parent = splash

    local sText = Instance.new("TextLabel")
    sText.Size = UDim2.new(1, 0, 0, 34); sText.Position = UDim2.fromOffset(0, 15)
    sText.BackgroundTransparency = 1; sText.Font = Enum.Font.GothamBlack
    sText.Text = "VBL HUB 22"; sText.TextColor3 = Color3.fromRGB(255, 244, 246)
    sText.TextSize = 25; sText.TextTransparency = 1; sText.ZIndex = 21; sText.Parent = splash

    local sSub = Instance.new("TextLabel")
    sSub.Size = UDim2.new(1, 0, 0, 18); sSub.Position = UDim2.fromOffset(0, 50)
    sSub.BackgroundTransparency = 1; sSub.Font = Enum.Font.GothamBold
    sSub.Text = "STYLE-AWARE CORNERS  •  GROUND SET"; sSub.TextColor3 = Color3.fromRGB(90, 225, 209)
    sSub.TextSize = 11; sSub.TextTransparency = 1; sSub.ZIndex = 21; sSub.Parent = splash

    TweenService:Create(splash, TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { BackgroundTransparency = 0.04 }):Play()
    TweenService:Create(sText, TweenInfo.new(0.28), { TextTransparency = 0 }):Play()
    TweenService:Create(sSub, TweenInfo.new(0.32), { TextTransparency = 0 }):Play()
    TweenService:Create(sScale, TweenInfo.new(0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    task.wait(0.75)

    local outTw = TweenService:Create(splash, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 })
    TweenService:Create(sText, TweenInfo.new(0.18), { TextTransparency = 1 }):Play()
    TweenService:Create(sSub, TweenInfo.new(0.18), { TextTransparency = 1 }):Play()
    outTw:Play(); outTw.Completed:Wait(); splash:Destroy()
    setMenuVisible(true)
end))

local Pages, TabButtons = {}, {}
local function switchTab(name)
    for pageName, frame in pairs(Pages) do frame.Visible = (pageName == name) end
    for btnName, btn in pairs(TabButtons) do
        local active = (btnName == name)
        TweenService:Create(btn, TweenInfo.new(0.16, Enum.EasingStyle.Quad), {
            BackgroundColor3 = active and Color3.fromRGB(76, 222, 194) or Color3.fromRGB(22, 24, 32),
            TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(165, 172, 188),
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
        local targetBg = value and Color3.fromRGB(76, 222, 194) or Color3.fromRGB(42, 46, 60)
        local targetPos = value and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
        if instant then
            pillBtn.BackgroundColor3 = targetBg; knob.Position = targetPos
        else
            TweenService:Create(pillBtn, TweenInfo.new(0.16, Enum.EasingStyle.Quad), { BackgroundColor3 = targetBg }):Play()
            TweenService:Create(knob, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = targetPos }):Play()
        end
    end
    refresh(true)
    pillBtn.MouseButton1Click:Connect(function() value = not value; refresh(false); callback(value) end)
    return function(newVal) value = newVal; refresh(false) end
end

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
    local finger=nil
    local function updateFromX(x)
        local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local val = math.floor(minVal + (maxVal - minVal) * rel + 0.5)
        fill.Size = UDim2.fromScale(rel, 1); thumb.Position = UDim2.new(rel, 0, 0.5, 0)
        valPill.Text = tostring(val)
        callback(val)
    end
    trackConn(track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            finger=input; sliding = true; updateFromX(input.Position.X)
        end
    end))
    trackConn(UserInputService.InputChanged:Connect(function(input)
        if sliding and (input==finger or (finger.UserInputType==Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)) then
            updateFromX(input.Position.X)
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(input)
        if input==finger or (finger and input.UserInputType==Enum.UserInputType.MouseButton1 and finger.UserInputType==input.UserInputType) then sliding=false;finger=nil end
    end))
    return function(v)
        if sliding then return end
        local ratio=math.clamp((v-minVal)/(maxVal-minVal),0,1)
        fill.Size=UDim2.fromScale(ratio,1)
        thumb.Position=UDim2.new(ratio,0,.5,0)
        valPill.Text=tostring(v)
    end
end

---------------------------------------------------------------------
-- Tab 1: Goal FX, Bundles & Ball Skins (Strict VBL Scanner!)
---------------------------------------------------------------------
local CatalogPage = createTab("Goals & Bundles", "✦")

local SearchBox = Instance.new("TextBox")
SearchBox.Size = UDim2.new(1, -196, 0, 30); SearchBox.BackgroundColor3 = Color3.fromRGB(16, 22, 36)
SearchBox.PlaceholderText = "Search Goal FX, Bundles, Balls..."; SearchBox.PlaceholderColor3 = Color3.fromRGB(115, 135, 165)
SearchBox.Text = ""; SearchBox.TextColor3 = Color3.fromRGB(235, 250, 245); SearchBox.Font = Enum.Font.Gotham
SearchBox.TextSize = 12; SearchBox.ClearTextOnFocus = false; SearchBox.Parent = CatalogPage
addCorner(SearchBox, 8); addStroke(SearchBox, Color3.fromRGB(42, 58, 90), 1, 0.4)

local ScanBtn = Instance.new("TextButton")
ScanBtn.Size = UDim2.fromOffset(92, 30); ScanBtn.Position = UDim2.new(1, -188, 0, 0)
ScanBtn.BackgroundColor3 = Color3.fromRGB(0, 185, 235); ScanBtn.Font = Enum.Font.GothamBold
ScanBtn.Text = "Scan Game"; ScanBtn.TextColor3 = Color3.fromRGB(10, 14, 22); ScanBtn.TextSize = 11
ScanBtn.Parent = CatalogPage; addCorner(ScanBtn, 8)

local ResetAllBtn = Instance.new("TextButton")
ResetAllBtn.Size = UDim2.fromOffset(84, 30); ResetAllBtn.Position = UDim2.new(1, -90, 0, 0)
ResetAllBtn.BackgroundColor3 = Color3.fromRGB(205, 58, 72); ResetAllBtn.Font = Enum.Font.GothamBold
ResetAllBtn.Text = "Reset All"; ResetAllBtn.TextColor3 = Color3.fromRGB(255, 255, 255); ResetAllBtn.TextSize = 11
ResetAllBtn.Parent = CatalogPage; addCorner(ResetAllBtn, 8)
ResetAllBtn.MouseButton1Click:Connect(clearAllVisuals)

local ScanInfoLbl = Instance.new("TextLabel")
ScanInfoLbl.Size = UDim2.new(1, -8, 0, 16); ScanInfoLbl.Position = UDim2.fromOffset(4, 33)
ScanInfoLbl.BackgroundTransparency = 1; ScanInfoLbl.Font = Enum.Font.GothamSemibold
ScanInfoLbl.Text = "Scanning Goal FX, Bundles & Ball Skins..."
ScanInfoLbl.TextColor3 = Color3.fromRGB(130, 160, 195); ScanInfoLbl.TextSize = 10
ScanInfoLbl.TextXAlignment = Enum.TextXAlignment.Left; ScanInfoLbl.Parent = CatalogPage

local FilterBar = Instance.new("ScrollingFrame")
FilterBar.Size = UDim2.new(1, -8, 0, 30); FilterBar.Position = UDim2.fromOffset(0, 52)
FilterBar.BackgroundTransparency = 1; FilterBar.ScrollBarThickness = 0
FilterBar.AutomaticCanvasSize = Enum.AutomaticSize.X; FilterBar.CanvasSize = UDim2.new(0, 0, 0, 0); FilterBar.Parent = CatalogPage
local FilterLayout = Instance.new("UIListLayout")
FilterLayout.FillDirection = Enum.FillDirection.Horizontal; FilterLayout.Padding = UDim.new(0, 5); FilterLayout.Parent = FilterBar

local GridHolder = Instance.new("Frame")
GridHolder.Size = UDim2.new(1, 0, 0, 0); GridHolder.Position = UDim2.fromOffset(0, 88)
GridHolder.AutomaticSize = Enum.AutomaticSize.Y; GridHolder.BackgroundTransparency = 1; GridHolder.Parent = CatalogPage
local CatalogGrid = Instance.new("UIGridLayout")
CatalogGrid.CellSize = UDim2.fromOffset(175, 94); CatalogGrid.CellPadding = UDim2.fromOffset(8, 8); CatalogGrid.Parent = GridHolder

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
    pill.Size = UDim2.fromOffset(74, 26)
    pill.BackgroundColor3 = (catKey == "All") and Color3.fromRGB(0, 215, 175) or Color3.fromRGB(22, 29, 46)
    pill.Font = Enum.Font.GothamBold; pill.Text = label
    pill.TextColor3 = (catKey == "All") and Color3.fromRGB(9, 13, 22) or Color3.fromRGB(175, 195, 220)
    pill.TextSize = 11; pill.Parent = FilterBar; addCorner(pill, 7)
    FilterButtons[catKey] = pill
    pill.MouseButton1Click:Connect(function()
        ActiveFilter = catKey
        for k, b in pairs(FilterButtons) do
            local on = (k == catKey)
            b.BackgroundColor3 = on and Color3.fromRGB(0, 215, 175) or Color3.fromRGB(22, 29, 46)
            b.TextColor3 = on and Color3.fromRGB(9, 13, 22) or Color3.fromRGB(175, 195, 220)
        end
        refreshCatalogVisibility()
    end)
end

createFilterPill("All", "All")
createFilterPill("Goal FX", "GoalFX")
createFilterPill("Bundles", "Bundle")
createFilterPill("Ball Skins", "BallSkin")
createFilterPill("Ball FX", "BallFX")
createFilterPill("Avatar", "Avatar")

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
    rarityBadge.Size = UDim2.fromOffset(58, 16); rarityBadge.Position = UDim2.new(1, -66, 0, 8)
    rarityBadge.BackgroundColor3 = Color3.fromRGB(24, 32, 52); rarityBadge.Font = Enum.Font.GothamBold
    rarityBadge.Text = string.sub(string.upper(tostring(item.Rarity or "VBL")), 1, 8)
    rarityBadge.TextColor3 = accent; rarityBadge.TextSize = 8; rarityBadge.Parent = card; addCorner(rarityBadge, 5)

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Size = UDim2.new(1, -90, 0, 18); nameLbl.Position = UDim2.fromOffset(21, 8)
    nameLbl.BackgroundTransparency = 1; nameLbl.Font = Enum.Font.GothamBold; nameLbl.Text = item.Name
    nameLbl.TextColor3 = Color3.fromRGB(240, 248, 255); nameLbl.TextSize = 12
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left; nameLbl.TextTruncate = Enum.TextTruncate.AtEnd; nameLbl.Parent = card

    local subLbl = Instance.new("TextLabel")
    subLbl.Size = UDim2.new(1, -26, 0, 14); subLbl.Position = UDim2.fromOffset(21, 28)
    subLbl.BackgroundTransparency = 1; subLbl.Font = Enum.Font.GothamSemibold
    subLbl.Text = item.Category; subLbl.TextColor3 = Color3.fromRGB(135, 158, 190)
    subLbl.TextSize = 10; subLbl.TextXAlignment = Enum.TextXAlignment.Left; subLbl.Parent = card

    local btnText = (item.Category == "GoalFX") and "Equip & Test" or ((item.Category == "Bundle") and "Equip Bundle" or "Equip")
    local applyBtn = Instance.new("TextButton")
    applyBtn.Size = UDim2.new(1, -28, 0, 25); applyBtn.Position = UDim2.fromOffset(21, 57)
    applyBtn.BackgroundColor3 = Color3.fromRGB(255, 255, 255); applyBtn.Font = Enum.Font.GothamBold
    applyBtn.Text = btnText; applyBtn.TextColor3 = Color3.fromRGB(9, 13, 22); applyBtn.TextSize = 11; applyBtn.Parent = card
    addCorner(applyBtn, 7); addGradient(applyBtn, Color3.fromRGB(0, 235, 185), Color3.fromRGB(70, 155, 255), 0)

    applyBtn.MouseButton1Click:Connect(function()
        applyCatalogItem(item)
        applyBtn.Text = "Applied ✓"
        task.delay(0.9, function()
            if applyBtn and applyBtn.Parent then applyBtn.Text = btnText end
        end)
    end)

    table.insert(CatalogCards, { Frame = card, Category = item.Category, SearchText = string.lower(item.Name .. " " .. item.Category .. " " .. (item.Rarity or "")) })
end

for _, item in ipairs(CatalogItems) do addCatalogCard(item) end

-- STRICT Scanner: Goal/Score FX + Bundles + Ball Skins ONLY (Excludes character/style/ability FX!)
local scannedKeys = {}
local foundGoals, foundBundles, foundBalls = 0, 0, 0
local scanningNow = false

local EXCLUDED_CHAR_KEYWORDS = {
    "character", "ability", "abilities", "style", "styles", "player", "aura",
    "footstep", "sprint", "walk", "run", "jump", "dive", "block", "rig", "humanoid", "emote", "title"
}

local function hasExcludedCharKeyword(pathLower)
    for _, kw in ipairs(EXCLUDED_CHAR_KEYWORDS) do
        if string.find(pathLower, kw, 1, true) then return true end
    end
    return false
end

local function runStrictVBLScan()
    if scanningNow then return end
    scanningNow = true
    ScanBtn.Text = "Scanning..."

    table.insert(Threads, task.spawn(function()
        local descendants = ReplicatedStorage:GetDescendants()
        for idx, obj in ipairs(descendants) do
            if idx % 450 == 0 then task.wait() end

            local parent = obj.Parent
            if parent and (parent:IsA("Folder") or parent:IsA("Configuration") or parent == ReplicatedStorage) and #obj.Name > 1 then
                local fullLower = string.lower(obj:GetFullName())
                local objLower = string.lower(obj.Name)
                local parentName = parent.Name
                local parentLower = string.lower(parentName)

                -- 1) BUNDLES (Folders / Models / Configurations inside Bundles / Packs / Shop Bundles)
                local isBundlePath = string.find(parentLower, "bundle", 1, true) ~= nil
                    or string.find(objLower, "bundle", 1, true) ~= nil
                    or (string.find(fullLower, "bundle", 1, true) ~= nil and parentLower ~= "replicatedstorage")

                -- 2) STRICT GOAL / SCORE EFFECTS (Only score / goal / explosion / celebration / finisher / Effects.Visuals!)
                local isGoalPath = string.find(fullLower, "scoreeffect", 1, true) ~= nil
                    or string.find(fullLower, "goaleffect", 1, true) ~= nil
                    or string.find(fullLower, "score_effect", 1, true) ~= nil
                    or string.find(fullLower, "goal_effect", 1, true) ~= nil
                    or string.find(parentLower, "score", 1, true) ~= nil
                    or string.find(parentLower, "goal", 1, true) ~= nil
                    or string.find(parentLower, "explosion", 1, true) ~= nil
                    or string.find(parentLower, "celebrat", 1, true) ~= nil
                    or string.find(parentLower, "finisher", 1, true) ~= nil
                    or (string.find(fullLower, "effects.visuals", 1, true) ~= nil)

                -- 3) STRICT BALL SKINS
                local isBallPath = (string.find(parentLower, "ball", 1, true) ~= nil
                    or string.find(fullLower, "balls.", 1, true) ~= nil
                    or string.find(fullLower, "ballskins", 1, true) ~= nil)
                    and not isGoalPath and not isBundlePath

                if isBundlePath and foundBundles < 60 then
                    if (obj:IsA("Folder") or obj:IsA("Model") or obj:IsA("Configuration")) and #obj:GetChildren() > 0 then
                        local key = "bundle_" .. parentName .. "_" .. obj.Name
                        if not scannedKeys[key] then
                            scannedKeys[key] = true
                            foundBundles = foundBundles + 1
                            addCatalogCard({
                                Id = key,
                                Name = obj.Name,
                                Category = "Bundle",
                                Rarity = "BUNDLE",
                                Primary = Color3.fromRGB(190, 95, 255),
                                Template = obj,
                            })
                        end
                    end
                elseif isGoalPath and not hasExcludedCharKeyword(fullLower) and foundGoals < 80 then
                    local hasVFX = obj:IsA("ParticleEmitter") or obj:IsA("Beam")
                        or ((obj:IsA("Model") or obj:IsA("BasePart") or obj:IsA("Attachment") or obj:IsA("Folder"))
                            and (obj:FindFirstChildWhichIsA("ParticleEmitter", true) ~= nil or obj:FindFirstChildWhichIsA("Beam", true) ~= nil))
                    if hasVFX then
                        local key = "goal_" .. parentName .. "_" .. obj.Name
                        if not scannedKeys[key] then
                            scannedKeys[key] = true
                            foundGoals = foundGoals + 1
                            addCatalogCard({
                                Id = key,
                                Name = obj.Name,
                                Category = "GoalFX",
                                Rarity = parentName,
                                Primary = Color3.fromRGB(255, 175, 55),
                                Template = obj,
                            })
                        end
                    end
                elseif isBallPath and not hasExcludedCharKeyword(fullLower) and foundBalls < 80 then
                    if (obj:IsA("Model") or obj:IsA("MeshPart") or obj:IsA("Part")) and not obj:FindFirstChildOfClass("Humanoid") then
                        local key = "ball_" .. parentName .. "_" .. obj.Name
                        if not scannedKeys[key] then
                            scannedKeys[key] = true
                            foundBalls = foundBalls + 1
                            addCatalogCard({
                                Id = key,
                                Name = obj.Name,
                                Category = "BallSkin",
                                Rarity = parentName,
                                Primary = Color3.fromRGB(0, 210, 255),
                                Template = obj,
                            })
                        end
                    end
                end
            end
        end

        ScanInfoLbl.Text = string.format("Found: %d Goal FX  •  %d Bundles  •  %d Ball Skins", foundGoals, foundBundles, foundBalls)
        ScanBtn.Text = "Scan Game"
        scanningNow = false
        refreshCatalogVisibility()
    end))
end

ScanBtn.MouseButton1Click:Connect(runStrictVBLScan)
-- Manual scan only on button click so startup has 0ms freeze & 0 network lag!
ScanInfoLbl.Text = "Tap 'Scan Game' to load Goal FX, Bundles & Ball Skins"
SearchBox:GetPropertyChangedSignal("Text"):Connect(refreshCatalogVisibility)

---------------------------------------------------------------------
-- Tab 2: Corner (No Camera!), Demon Cut & 1x Auto Set
---------------------------------------------------------------------
local QuickSyncers = {}
local AutoPage = createTab("Удары", "◎")
local AutoLayout = Instance.new("UIListLayout"); AutoLayout.Padding = UDim.new(0, 7); AutoLayout.Parent = AutoPage
AutoLayout.SortOrder=Enum.SortOrder.LayoutOrder
local dash=Instance.new("TextLabel")
dash.Size=UDim2.new(1,-6,0,66)
dash.BackgroundColor3=Color3.fromRGB(21,40,59)
dash.TextColor3=Color3.fromRGB(152,245,219)
dash.TextSize=13
dash.Font=Enum.Font.GothamBold
dash.Text="Проверка площадки…"
dash.TextWrapped=true
dash.LayoutOrder=-1
dash.Parent=AutoPage
addCorner(dash,12)
addStroke(dash,Color3.fromRGB(64,157,174),1,.3)

local setAutoCornerUI = addToggleRow(AutoPage, "Auto Corner    /    G", State.AutoCornerEnabled, function(v)
    State.AutoCornerEnabled = v
    if QuickSyncers.CRN then QuickSyncers.CRN() end
    if v and not State.CourtLocked then findNearestCourtToPlayer() end
end)
addToggleRow(AutoPage,"Авто Shift Lock при ударе    /    выкл = свободный",State.AutoLock,function(v)
    State.AutoLock=v
    if not v then lock.release() end
end)
addToggleRow(AutoPage,"Цель удара    •    жёлтый пунктир",State.AimLineEnabled,function(v) State.AimLineEnabled=v end)
addToggleRow(AutoPage,"Полёт мяча    •    голубой / красный за линией",State.LandingRingEnabled,function(v) State.LandingRingEnabled=v end)
addToggleRow(AutoPage, "Короткий удар у сетки", State.DemonCutNearNet, function(v)
    State.DemonCutNearNet = v
end)

local setAutoSetUI = addToggleRow(AutoPage, "Auto Set    /    F    •    Только на земле", State.AutoSetEnabled, function(v)
    State.AutoSetEnabled = v
    if QuickSyncers.SET then QuickSyncers.SET() end
    SetLatch.HasSetThisFlight = false
end)
do
    local row=Instance.new("Frame")
    row.Size=UDim2.new(1,-6,0,40)
    row.BackgroundTransparency=1
    row.Parent=AutoPage
    for i,entry in ipairs({{"Глубина −","d",-.05},{"Глубина +","d",.05},{"Ширина −","w",-.05},{"Ширина +","w",.05},{"Сброс","reset",0}}) do
        local btn=Instance.new("TextButton")
        btn.Size=UDim2.new(.2,-4,1,0)
        btn.Position=UDim2.fromScale((i-1)*.2,0)
        btn.Text=entry[1]
        btn.TextColor3=Color3.fromRGB(238,248,255)
        btn.BackgroundColor3=Color3.fromRGB(51,68,109)
        btn.Font=Enum.Font.GothamBold
        btn.TextSize=12
        btn.Parent=row
        addCorner(btn,9)
        btn.Activated:Connect(function()
            local name,d,w=profile()
            local id=trimLower(name)
            if entry[2]=="reset" then court.tuning[id]=nil;return end
            local tune=court.tuning[id] or {}
            tune[entry[2]]=math.clamp((entry[2]=="d" and d or w)+entry[3],.25,1)
            court.tuning[id]=tune
        end)
    end
end
do
    local testBtn = Instance.new("TextButton")
    testBtn.Size = UDim2.new(1, -6, 0, 32)
    testBtn.BackgroundColor3 = Color3.fromRGB(24, 34, 54)
    testBtn.Font = Enum.Font.GothamBold
    testBtn.Text = "Проверить кнопки паса и Shift Lock"
    testBtn.TextColor3 = Color3.fromRGB(0, 235, 190)
    testBtn.TextSize = 11
    testBtn.Parent = AutoPage
    addCorner(testBtn, 8)
    addStroke(testBtn, Color3.fromRGB(45, 70, 105), 1, 0.4)

    testBtn.MouseButton1Click:Connect(function()
        cachedMobileSetBtn = nil
        cachedShiftLockBtn = nil
        local sBtn = findMobileSetButton()
        local slBtn = findMobileShiftLockButton()
        testBtn.Text = string.format("Set: %s  |  ShiftLock: %s", sBtn and sBtn.Name or "PC Q", slBtn and slBtn.Name or "Default")
        task.delay(2.5, function()
            if testBtn and testBtn.Parent then testBtn.Text = "Проверить кнопки паса и Shift Lock" end
        end)
    end)
end

addToggleRow(AutoPage, "Автопрыжок у мяча", State.AutoJumpEnabled, function(v) State.AutoJumpEnabled = v end)
addToggleRow(AutoPage, "Плавный разворот персонажа", State.HumanizeAim, function(v) State.HumanizeAim = v end)

do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 40); row.BackgroundColor3 = Color3.fromRGB(16, 22, 36); row.BorderSizePixel = 0; row.Parent = AutoPage
    addCorner(row, 10); addStroke(row, Color3.fromRGB(42, 58, 90), 1, 0.45)
    local modes = { "Auto Smart", "Demon Cut", "Line Shot", "Cross Cut", "Enemy Left", "Enemy Right" }
    local modeIdx = 1

    local modeBtn = Instance.new("TextButton")
    modeBtn.Size = UDim2.new(0.58, -8, 0, 26); modeBtn.Position = UDim2.fromOffset(8, 7)
    modeBtn.BackgroundColor3 = Color3.fromRGB(0, 210, 170); modeBtn.Font = Enum.Font.GothamBold
    modeBtn.Text = "Mode: " .. State.CornerMode; modeBtn.TextColor3 = Color3.fromRGB(9, 13, 22); modeBtn.TextSize = 11; modeBtn.Parent = row; addCorner(modeBtn, 7)

    local axisBtn = Instance.new("TextButton")
    court.axis=axisBtn
    axisBtn.Size = UDim2.new(0.42, -10, 0, 26); axisBtn.Position = UDim2.new(0.58, 2, 0, 7)
    axisBtn.BackgroundColor3 = Color3.fromRGB(45, 125, 235); axisBtn.Font = Enum.Font.GothamBold
    axisBtn.Text = "Net Axis: " .. State.SplitAxis; axisBtn.TextColor3 = Color3.fromRGB(255, 255, 255); axisBtn.TextSize = 11; axisBtn.Parent = row; addCorner(axisBtn, 7)

    modeBtn.MouseButton1Click:Connect(function() modeIdx = (modeIdx % #modes) + 1; State.CornerMode = modes[modeIdx]; modeBtn.Text = "Mode: " .. State.CornerMode end)
    axisBtn.MouseButton1Click:Connect(function() orient(Vector3.new(-court.normal.Z,0,court.normal.X)); axisBtn.Text = "Net Axis: " .. State.SplitAxis end)
end

do
    local row = Instance.new("Frame"); row.Size = UDim2.new(1, -6, 0, 36); row.BackgroundTransparency = 1; row.Parent = AutoPage
    local setBtn = Instance.new("TextButton")
    setBtn.Size = UDim2.new(0.5, -4, 1, 0); setBtn.BackgroundColor3 = Color3.fromRGB(0, 185, 145); setBtn.Font = Enum.Font.GothamBold
    setBtn.Text = "Задать центр по взгляду"; setBtn.TextColor3 = Color3.fromRGB(9, 13, 22); setBtn.TextSize = 11; setBtn.Parent = row; addCorner(setBtn, 8)

    local detectBtn = Instance.new("TextButton")
    detectBtn.Size = UDim2.new(0.5, -4, 1, 0); detectBtn.Position = UDim2.new(0.5, 4, 0, 0); detectBtn.BackgroundColor3 = Color3.fromRGB(45, 125, 235); detectBtn.Font = Enum.Font.GothamBold
    detectBtn.Text = "Найти площадку"; detectBtn.TextColor3 = Color3.fromRGB(255, 255, 255); detectBtn.TextSize = 11; detectBtn.Parent = row; addCorner(detectBtn, 8)

    setBtn.MouseButton1Click:Connect(function()
        local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if root then
            State.FloorY=root.Position.Y-3
            State.FieldCenter=Vector3.new(root.Position.X,State.FloorY,root.Position.Z)
            orient(root.CFrame.LookVector)
            court.ref=nil
            court.manual=true
            court.mode="Вручную"
            State.CourtLocked=true
            setBtn.Text = "Центр задан ✓"
            task.delay(1.1, function() if setBtn.Parent then setBtn.Text = "Задать центр по взгляду" end end)
        end
    end)
    detectBtn.MouseButton1Click:Connect(function()
        court.manual=false
        local ok, info = findNearestCourtToPlayer()
        detectBtn.Text = ok and ("Locked: " .. info) or info
        task.delay(1.5, function() if detectBtn.Parent then detectBtn.Text = "Найти площадку" end end)
    end)
end

addSliderRow(AutoPage, "Скорость поворота (%)", 10, 50, State.LegitSmoothness, function(v) State.LegitSmoothness = v end)
addSliderRow(AutoPage, "Отступ от линий", 4, 18, State.InBoundsMargin, function(v) State.InBoundsMargin = v end)
addSliderRow(AutoPage, "Зона короткого удара", 8, 28, State.DemonCutDist, function(v) State.DemonCutDist = v end)
addSliderRow(AutoPage, "Дальность паса", 8, 22, State.SetTriggerRange, function(v) State.SetTriggerRange = v end)
addSliderRow(AutoPage, "Дальность удара", 8, 28, State.HitRange, function(v) State.HitRange = v end)
court.showW=addSliderRow(AutoPage, "Ширина поля", 30, 100, State.FieldWidth, function(v) State.FieldWidth = v;court.mode="Настройка" end)
court.showL=addSliderRow(AutoPage, "Длина поля", 50, 160, State.FieldLength, function(v) State.FieldLength = v;court.mode="Настройка" end)

---------------------------------------------------------------------
-- Tab 3: ESP & Hitbox
---------------------------------------------------------------------
local EspPage = createTab("ESP & Hitbox", "◈")
local EspLayout = Instance.new("UIListLayout"); EspLayout.Padding = UDim.new(0, 7); EspLayout.Parent = EspPage

local function refreshPlayerEsp()
    if not State.PlayerEspEnabled then clearPlayerEsp(); return end
    local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            local r = plr.Character:FindFirstChild("HumanoidRootPart")
            local hl = plr.Character:FindFirstChild("VBLPlayerESP")
            if not hl then
                hl = Instance.new("Highlight")
                hl.Name = "VBLPlayerESP"; hl.FillTransparency = 0.74; hl.OutlineTransparency = 0.08
                hl.Adornee = plr.Character; hl.Parent = plr.Character
            end
            local isEnemy = (myRoot and r and State.CourtLocked and not isSameSideOfNet(myRoot.Position, r.Position))
                or (LocalPlayer.Team and plr.Team and plr.Team ~= LocalPlayer.Team)
            hl.FillColor = isEnemy and Color3.fromRGB(255, 70, 85) or Color3.fromRGB(0, 215, 255)
            hl.OutlineColor = isEnemy and Color3.fromRGB(255, 160, 165) or Color3.fromRGB(165, 245, 255)
        end
    end
end

table.insert(Threads, task.spawn(function()
    while ScreenGui and ScreenGui.Parent do
        task.wait(0.6)
        if State.PlayerEspEnabled then refreshPlayerEsp() end
    end
end))

addToggleRow(EspPage, "Ball Hitbox Expander (No-Lag)", State.HitboxEnabled, function(v) State.HitboxEnabled = v; syncBallHitboxesNow() end)
addSliderRow(EspPage, "Ball Hitbox Size", 4, 24, State.HitboxSize, function(v) State.HitboxSize = v; refreshExistingBoxProps() end)
addSliderRow(EspPage, "Hitbox Invisibility (%)", 50, 100, math.floor(State.HitboxTransparency * 100), function(v)
    State.HitboxTransparency = v / 100; refreshExistingBoxProps()
end)
addToggleRow(EspPage, "Opponent & Teammate ESP", State.PlayerEspEnabled, function(v) State.PlayerEspEnabled = v; refreshPlayerEsp() end)

---------------------------------------------------------------------
-- Tab 4: Movement & Quick HUD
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

local function applyFastFlags(enabled)
    local Lighting = game:GetService("Lighting")
    pcall(function()
        Lighting.GlobalShadows = not enabled
        Lighting.FogEnd = enabled and 9e9 or 10000
    end)
    for _, eff in ipairs(Lighting:GetChildren()) do
        if eff:IsA("PostEffect") or eff:IsA("BlurEffect") or eff:IsA("BloomEffect") or eff:IsA("SunRaysEffect") or eff:IsA("DepthOfFieldEffect") then
            pcall(function() eff.Enabled = not enabled end)
        end
    end
    pcall(function()
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            terrain.WaterWaveSize = enabled and 0 or 0.15
            terrain.WaterReflectance = enabled and 0 or 1
        end
    end)
    if type(setfflag) == "function" then
        local fflags = {
            ["DFIntTaskSchedulerTargetFps"] = enabled and "120" or "60",
            ["FFlagDebugDisableOTAMode"] = enabled and "True" or "False",
            ["FFlagRenderCheckPrivacy"] = "False",
            ["FIntRenderShadowIntensity"] = enabled and "0" or "100",
            ["FFlagDisablePostFx"] = enabled and "True" or "False",
            ["DFIntTextureQualityOverride"] = enabled and "1" or "3",
        }
        for k, v in pairs(fflags) do
            pcall(setfflag, k, v)
        end
    end
end

addToggleRow(MovePage, "Fast Flags (FPS Boost & Low GFX)", State.FastFlagsEnabled, function(v)
    State.FastFlagsEnabled = v
    applyFastFlags(v)
end)

addToggleRow(MovePage, "Smooth Aim Guard (Anti-Snap)", State.SmoothAimGuard, function(v) State.SmoothAimGuard = v end)
addToggleRow(MovePage, "Safe Hitbox Cap (Max 16)", State.SafeHitboxCap, function(v) State.SafeHitboxCap = v; refreshExistingBoxProps() end)

local QuickBar = Instance.new("Frame")
QuickBar.Name = "VBLQuickBar"; QuickBar.Size = UDim2.fromOffset(66, 122)
QuickBar.Position = UDim2.new(0, 16, 0.42, 36); QuickBar.BackgroundTransparency = 1
QuickBar.Visible = State.QuickButtonsEnabled; QuickBar.ZIndex = 10; QuickBar.Parent = ScreenGui

local grip=Instance.new("TextButton")
grip.Size=UDim2.fromOffset(62,24)
grip.BackgroundColor3=Color3.fromRGB(28,43,65)
grip.TextColor3=Color3.fromRGB(161,226,228)
grip.Text="≡"
grip.TextSize=21
grip.LayoutOrder=-1
grip.Parent=QuickBar
addCorner(grip,8)
makeDraggable(grip,QuickBar)
local QuickLayout = Instance.new("UIListLayout")
QuickLayout.SortOrder=Enum.SortOrder.LayoutOrder
QuickLayout.Padding = UDim.new(0, 6); QuickLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center; QuickLayout.Parent = QuickBar

local function makeQuickPill(shortName, getVal, onToggle)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(62, 42); b.BackgroundColor3 = Color3.fromRGB(14, 20, 34)
    b.Font = Enum.Font.GothamBlack; b.Text = shortName; b.TextColor3 = Color3.fromRGB(175, 195, 225)
    b.TextSize = 11; b.ZIndex = 10; b.Parent = QuickBar
    addCorner(b, 9)
    local st = addStroke(b, Color3.fromRGB(55, 75, 115), 1.2, 0.35)
    local function sync()
        local on = getVal()
        b.BackgroundColor3 = on and Color3.fromRGB(0, 215, 175) or Color3.fromRGB(14, 20, 34)
        b.TextColor3 = on and Color3.fromRGB(9, 13, 22) or Color3.fromRGB(175, 195, 225)
        st.Color = on and Color3.fromRGB(0, 240, 195) or Color3.fromRGB(55, 75, 115)
    end
    sync()
    b.MouseButton1Click:Connect(function() onToggle(); sync() end)
    QuickSyncers[shortName] = sync
end

makeQuickPill("CRN", function() return State.AutoCornerEnabled end, function()
    State.AutoCornerEnabled = not State.AutoCornerEnabled
    if State.AutoCornerEnabled and not State.CourtLocked then findNearestCourtToPlayer() end
    setAutoCornerUI(State.AutoCornerEnabled)
end)
makeQuickPill("SET", function() return State.AutoSetEnabled end, function()
    State.AutoSetEnabled = not State.AutoSetEnabled
    SetLatch.HasSetThisFlight = false
    setAutoSetUI(State.AutoSetEnabled)
end)

addToggleRow(MovePage, "Show Mobile Quick Buttons (CRN/SET)", State.QuickButtonsEnabled, function(v)
    State.QuickButtonsEnabled = v; QuickBar.Visible = v
end)

---------------------------------------------------------------------
-- Ultra-Light RenderStepped Loop (Zero-GC, Welded Hitbox, Zero-360° Yaw)
---------------------------------------------------------------------
local lastJumpTime = 0
local lastHudClock = 0
local lastTargetClock = 0

local lockedCornerTarget = nil
local lockedCornerDir = nil
local lockedCornerIsDemon = false
local wasAirborne = false

trackConn(RunService.Heartbeat:Connect(function(dt)
    -- Early exit if all active gameplay modules are OFF and menu is hidden
    if not (State.AutoCornerEnabled or State.AutoSetEnabled or State.AutoJumpEnabled or State.LandingRingEnabled or State.CustomSpeedEnabled or State.CustomJumpEnabled or MainFrame.Visible or lock.active or paths.plan.shown or paths.flight.shown or ground.turned or AimLineAdorn.Visible or TargetSpotAdorn.Visible or LandingRingAdorn.Visible) then
        ground.since=nil; return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root or not hum or hum.Health<=0 then
        clearPaths();lock.release();lockedCornerDir=nil;wasAirborne=false
        if ground.turned and ground.turned.Parent then ground.turned.AutoRotate=true end
        ground.turned=nil
        return
    end

    if State.CustomSpeedEnabled and hum.WalkSpeed ~= State.WalkSpeed then hum.WalkSpeed = State.WalkSpeed end
    if State.CustomJumpEnabled then
        hum.UseJumpPower = true
        if hum.JumpPower ~= State.JumpPower then hum.JumpPower = State.JumpPower end
    end

    local closestBall, closestBallDist = getClosestCachedBall(root.Position)
    local now = os.clock()
    if State.CourtLocked and ((court.ref and not court.ref:IsDescendantOf(workspace)) or not within(root.Position)) then
        State.CourtLocked=false
        court.manual=false
        court.mode="Поиск"
        lockedCornerDir=nil
    end
    if not State.CourtLocked and now>=court.nextScan and (State.AutoCornerEnabled or State.AutoSetEnabled or State.LandingRingEnabled or MainFrame.Visible) then
        findNearestCourtToPlayer()
    end
    if now>=(court.styleTime or 0) then
        court.styleTime=now+.6
        court.style=readStyle()
        local cam=workspace.CurrentCamera
        if cam and cam.ViewportSize~=vp then
            vp=cam.ViewportSize
            BaseScale=fitMenu(vp)
            MainScale.Scale=BaseScale
            MainFrame.Position=UDim2.fromScale(.5,.5)
        end
    end
    local ready=canSet(hum,root,now)
    if MainFrame.Visible and now>=(court.refresh or 0) then
        court.refresh=now+.15
        local name,d,w=profile()
        if court.axis then court.axis.Text="Ось сетки: "..State.SplitAxis end
        local area=State.CourtLocked and string.format("%s  %d × %d",court.mode,State.FieldWidth,State.FieldLength) or "Нет разметки"
        dash.Text=string.format("%s   •   Глубина %.0f%%   /   Ширина %.0f%%\n%s   •   Отступ %d   •   Пас: %s",name,100*d,100*w,area,State.InBoundsMargin,not State.AutoSetEnabled and "выкл" or (ready and "готов" or "пауза"))
        if court.showW then court.showW(State.FieldWidth); court.showL(State.FieldLength) end
    end

    local landing,eta,radius
    if closestBall and State.LandingRingEnabled then
        local y=State.CourtLocked and State.FloorY or root.Position.Y-hum.HipHeight-root.Size.Y*.5
        if not State.CourtLocked and hum.FloorMaterial~=Enum.Material.Air then
            paths.lastFloor=hum.RigType==Enum.HumanoidRigType.R6 and root.Position.Y-3 or y
        end
        landing,eta,radius=predictBallLanding(closestBall,State.CourtLocked and y or paths.lastFloor or y)
    end
    if landing then
        local color=State.CourtLocked and not inLines(landing) and paths.out or paths.blue
        LandingRingAdorn.Visible=true
        LandingRingAdorn.Color3=color
        LandingRingAdorn.CFrame=CFrame.new(landing+Vector3.new(0,.09,0))*CFrame.Angles(math.rad(90),0,0)
        drawPath(paths.flight,closestBall.Position,landing+Vector3.new(0,radius,0),workspace.Gravity*eta*eta/8,color)
    else
        LandingRingAdorn.Visible=false
        drawPath(paths.flight)
    end
    if closestBall then
        if MainFrame.Visible and now-lastHudClock>=.1 then
            lastHudClock=now
            StatusTxt.Text=eta and string.format("↓ %.2f с",eta) or string.format("%d st/s",math.floor(closestBall.AssemblyLinearVelocity.Magnitude))
        end

        if State.AutoJumpEnabled and (now - lastJumpTime) > 0.65 then
            local heightDiff = closestBall.Position.Y - root.Position.Y
            if closestBallDist <= State.HitRange and heightDiff >= 4 and heightDiff <= 18 and hum:GetState() ~= Enum.HumanoidStateType.Freefall then
                lastJumpTime = now
                hum.Jump = true
            end
        end

        if SetLatch.Ball ~= closestBall then
            SetLatch.Ball = closestBall
            SetLatch.HasSetThisFlight = false
        elseif SetLatch.HasSetThisFlight and closestBallDist > (State.SetTriggerRange + 9) then
            SetLatch.HasSetThisFlight = false
        end

        if hum.Jump then ground.since=nil; ready=false end

    else
        if LandingRingAdorn.Visible then LandingRingAdorn.Visible = false end
        if MainFrame.Visible and (now - lastHudClock) >= 0.5 then
            lastHudClock = now
            StatusTxt.Text = "● Нет мяча"
        end
    end

    -- Steering is applied only to the avatar. No writes to CurrentCamera.
    local humState = hum:GetState()
    local isAirborne = (humState == Enum.HumanoidStateType.Jumping or humState == Enum.HumanoidStateType.Freefall)
    local inSpikeWindow = isAirborne and (closestBall ~= nil) and (closestBallDist <= State.HitRange)
    local alignedThisFrame = false

    local setting=State.AutoSetEnabled and ready and closestBall and closestBallDist<=State.SetTriggerRange
    local corner=State.AutoCornerEnabled and State.CourtLocked and not setting
    if not corner or not State.AimLineEnabled then drawPath(paths.plan) end
    setShiftLockActive(corner and inSpikeWindow and not MainFrame.Visible)
    if corner then
        -- Lock target & clamped forward direction STRICTLY ONCE on jump takeoff!
        if (isAirborne and not wasAirborne) or (not isAirborne and (now - lastTargetClock) >= 0.2) or not lockedCornerDir then
            local tPos, isDemon = computeEnemyTarget(root.Position)
            local flat = Vector3.new(tPos.X - root.Position.X, 0, tPos.Z - root.Position.Z)
            local rawDir = (flat.Magnitude > 0.1) and flat.Unit or getEnemyForwardDir(root.Position)
            lockedCornerTarget = tPos
            lockedCornerDir = clampForwardDir(rawDir, getEnemyForwardDir(root.Position))
            lockedCornerIsDemon = isDemon
            lastTargetClock = now
        end
        wasAirborne = isAirborne

        local targetPos, dir = lockedCornerTarget, lockedCornerDir
        local delta=targetPos-root.Position
        local planar=Vector3.new(delta.X,0,delta.Z)
        if planar.Magnitude>.1 then dir=clampForwardDir(planar.Unit,getEnemyForwardDir(root.Position)) end

        AimLineAdorn.Visible=false
        TargetSpotAdorn.Visible=State.AimLineEnabled
        if State.AimLineEnabled then
            local from=inSpikeWindow and closestBall.Position or root.Position+Vector3.new(0,3.8,0)
            local target=Vector3.new(targetPos.X,State.FloorY+.08,targetPos.Z)
            TargetSpotAdorn.Color3=paths.gold
            TargetSpotAdorn.CFrame=CFrame.new(target)*CFrame.Angles(math.rad(90),0,0)
            -- A guide to the selected target, not a measured launch velocity.
            drawPath(paths.plan,from,target,math.clamp((target-from).Magnitude*.09,1,7),paths.gold)
        end
        if inSpikeWindow and lock.focused and not UserInputService:GetFocusedTextBox() then
            if hum.AutoRotate then ground.turned=hum;hum.AutoRotate=false end
            local alpha=State.HumanizeAim and 1-(1-State.LegitSmoothness/100)^(60*dt) or 1
            turnRootShortestYaw(root,dir,alpha)
            alignedThisFrame=true
        end

    elseif State.AutoSetEnabled and ready then
        setShiftLockActive(false)
        if TargetSpotAdorn.Visible then TargetSpotAdorn.Visible = false end
        local targetPos=findNearestTeammatePos(root.Position) or (State.CourtLocked and State.FieldCenter)
            or (root.Position+root.CFrame.LookVector*12)

        local flat = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
        local dir = (flat.Magnitude > 0.1) and flat.Unit or root.CFrame.LookVector

        if State.AimLineEnabled then
            AimLineAdorn.Visible = true
            AimLineAdorn.Color3 = Color3.fromRGB(0, 185, 255)
            AimLineAdorn.Length = 15
            AimLineAdorn.CFrame = CFrame.lookAt(root.Position + Vector3.new(0, 1.4, 0), root.Position + Vector3.new(0, 1.4, 0) + dir)
        elseif AimLineAdorn.Visible then
            AimLineAdorn.Visible = false
        end

        if setting and canSet(hum,root,now) then
            if hum.AutoRotate then ground.turned=hum;hum.AutoRotate=false end

            local alpha = State.SmoothAimGuard and 0.42 or 1
            turnRootShortestYaw(root, dir, alpha)
            alignedThisFrame = true
            if not SetLatch.HasSetThisFlight and now-SetLatch.LastSetClock>.5 then
                SetLatch.LastSetClock=now
                SetLatch.HasSetThisFlight=triggerSetActionOnce(hum,root)
            end
        end
    else
        setShiftLockActive(false)
        if AimLineAdorn.Visible then AimLineAdorn.Visible = false end
        if TargetSpotAdorn.Visible then TargetSpotAdorn.Visible = false end
    end

    if not alignedThisFrame and ground.turned==hum then
        hum.AutoRotate=true
        ground.turned=nil
    end
    if not State.AutoCornerEnabled or not State.CourtLocked or setting then
        wasAirborne=false;lockedCornerDir=nil
    end

end))

trackConn(UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == State.ToggleKey then setMenuVisible(not isMenuOpen)
    elseif input.KeyCode == State.CornerKey then
        State.AutoCornerEnabled = not State.AutoCornerEnabled
        if State.AutoCornerEnabled and not State.CourtLocked then findNearestCourtToPlayer() end
        setAutoCornerUI(State.AutoCornerEnabled)
        if QuickSyncers.CRN then QuickSyncers.CRN() end
    elseif input.KeyCode == State.SetKey then
        State.AutoSetEnabled = not State.AutoSetEnabled
        SetLatch.HasSetThisFlight = false
        setAutoSetUI(State.AutoSetEnabled)
        if QuickSyncers.SET then QuickSyncers.SET() end
    end
end))

switchTab("Удары")

