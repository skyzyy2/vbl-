-- VBL HUB 27 | Pixel Corner + Auto Tilt (steady camera) + clean mobile Auto Set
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
local UI_NAME = "VBLHubV24"
for _, oldName in ipairs({ "VisualCatalogUI", "VBLVisualCatalogUI", "VBLHubV4", "VBLHubV5", "VBLHubV6", "VBLHubV7", "VBLHubV8", "VBLHubV9", "VBLHubV10", "VBLHubV11", "VBLHubV12", "VBLHubV13", "VBLHubV14", "VBLHubV15", "VBLHubV16", "VBLHubV17", "VBLHubV18", "VBLHubV19", "VBLHubV20", "VBLHubV21", "VBLHubV22", "VBLHubV23", UI_NAME }) do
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

    -- Auto Corner (Zero 360 Spin, Pixel Corner & Auto Tilt) + 1x Mobile Auto Set
    AutoCornerEnabled = false,
    AutoTiltEnabled = true,
    DemonCutNearNet = true,
    DemonCutDist = 15,
    CornerMode = "Pixel Corner",

    AutoSetEnabled = false,
    SetTriggerRange = 16,
    SetKeyCode = Enum.KeyCode.Q,

    AutoJumpEnabled = false,
    HitRange = 16,
    InBoundsMargin = 6,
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
    pcall(function() RunService:UnbindFromRenderStep("VBLHubAim") end)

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

-- Track nested balls for predictions only. Do not treat a whole arena model as a ball.
local flightParts={}
local function indexFlightPart(part)
    if not part:IsA("BasePart") then return end
    local name=string.lower(part.Name):gsub("[%s_%-]","")
    if name=="ball" or name=="volleyball" or name=="clientball" or name=="gameball" then
        flightParts[part]=true
    end
end
trackConn(workspace.DescendantAdded:Connect(indexFlightPart))
trackConn(workspace.DescendantRemoving:Connect(function(p)flightParts[p]=nil end))
for _,p in ipairs(workspace:GetDescendants()) do indexFlightPart(p) end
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
    for part in pairs(flightParts) do
        if part.Parent and (not part.Anchored or part.AssemblyLinearVelocity.Magnitude>.1) then
            local d=(part.Position-originPos).Magnitude
            if d<bestDist then bestPart,bestDist=part,d end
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

local function isGuiObjectVisible(obj)
    if not obj or not obj.Parent then return false end
    if obj:IsA("GuiObject") then
        local sz = obj.AbsoluteSize
        if sz.X <= 4 or sz.Y <= 4 then return false end
    end
    local cur = obj
    while cur and cur ~= PlayerGui do
        if cur:IsA("ScreenGui") then
            return cur.Enabled and cur.Name ~= UI_NAME and cur.Name ~= "VBLHubV24"
        elseif cur:IsA("GuiObject") then
            if not cur.Visible then return false end
        end
        cur = cur.Parent
    end
    return false
end

local function findPlayerGuiButton(matchKeywords, excludeKeywords)
    local bestBtn, bestScore = nil, 0
    for _, gui in ipairs(PlayerGui:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Name ~= UI_NAME and gui.Name ~= "VBLHubV24" and gui.Enabled then
            local guiLower = trimLower(gui.Name)
            local guiBonus = (string.find(guiLower, "mobile", 1, true)
                or string.find(guiLower, "touch", 1, true)
                or string.find(guiLower, "control", 1, true)
                or string.find(guiLower, "action", 1, true)
                or string.find(guiLower, "hud", 1, true)
                or string.find(guiLower, "game", 1, true)) and 2 or 0
            for _, desc in ipairs(gui:GetDescendants()) do
                if desc:IsA("GuiButton") and desc.Visible and isGuiObjectVisible(desc) then
                    local btnName = trimLower(desc.Name)
                    local parentName = desc.Parent and trimLower(desc.Parent.Name) or ""
                    local lbl = desc:FindFirstChildWhichIsA("TextLabel", true)
                    local lblText = desc:IsA("TextButton") and trimLower(desc.Text) or ""
                    if lblText == "" and lbl then lblText = trimLower(lbl.Text) end

                    local excluded = false
                    for _, ex in ipairs(excludeKeywords) do
                        if string.find(btnName, ex, 1, true) or string.find(parentName, ex, 1, true) or string.find(lblText, ex, 1, true) then
                            excluded = true; break
                        end
                    end
                    if not excluded then
                        local score = 0
                        for _, kw in ipairs(matchKeywords) do
                            if btnName == kw or lblText == kw then
                                score = math.max(score, 10 + guiBonus)
                            elseif parentName == kw then
                                score = math.max(score, 8 + guiBonus)
                            elseif string.find(btnName, "%f[%a]" .. kw .. "%f[%A]") or string.find(lblText, "%f[%a]" .. kw .. "%f[%A]") then
                                score = math.max(score, 6 + guiBonus)
                            elseif string.find(btnName, kw, 1, true) or string.find(parentName, kw, 1, true) or string.find(lblText, kw, 1, true) then
                                score = math.max(score, 3 + guiBonus)
                            end
                        end
                        if score > bestScore then
                            bestScore = score
                            bestBtn = desc
                        end
                    end
                end
            end
        end
    end
    return bestBtn
end

local function fireGuiButton(btn)
    if not btn or not btn.Parent then return false end
    -- Prefer exact connected Lua signal on mobile/Delta (zero GuiInset misses, zero double-toggle).
    if type(getconnections) == "function" then
        local function fireSig(sig)
            local okC, conns = pcall(getconnections, sig)
            if okC and type(conns) == "table" and #conns > 0 then
                if type(firesignal) == "function" then
                    if pcall(firesignal, sig) then return true end
                end
                local fired = false
                for _, c in ipairs(conns) do
                    if pcall(function() c:Fire() end) then fired = true end
                end
                if fired then return true end
            end
            return false
        end
        if fireSig(btn.Activated) then return true end
        if fireSig(btn.MouseButton1Click) then return true end
        if fireSig(btn.MouseButton1Down) then
            task.delay(0.035, function()
                if btn and btn.Parent then fireSig(btn.MouseButton1Up) end
            end)
            return true
        end
    elseif type(firesignal) == "function" then
        if pcall(firesignal, btn.Activated) then return true end
    end
    -- Fallback: VirtualInputManager with proper GuiService topbar inset.
    if VirtualInputManager then
        local okGS, GuiService = pcall(function() return game:GetService("GuiService") end)
        local sg = btn:FindFirstAncestorOfClass("ScreenGui")
        local inset = (okGS and GuiService and sg and not sg.IgnoreGuiInset) and GuiService:GetGuiInset() or Vector2.zero
        local pos = btn.AbsolutePosition + btn.AbsoluteSize * 0.5 + inset
        return pcall(function()
            VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 0)
            task.delay(0.035, function()
                pcall(function()
                    VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 0)
                end)
            end)
        end)
    end
    return false
end

local function findMobileSetButton()
    if cachedMobileSetBtn and isGuiObjectVisible(cachedMobileSetBtn) then
        return cachedMobileSetBtn
    end
    cachedMobileSetBtn = findPlayerGuiButton(
        { "set", "setbtn", "set_btn", "setbutton", "toss" },
        { "setting", "reset", "preset", "asset", "offset", "setkey", "setbind", "shop", "buy", "equip", "close", "menu", "lobby" }
    )
    return cachedMobileSetBtn
end

local function findMobileShiftLockButton()
    if cachedShiftLockBtn and isGuiObjectVisible(cachedShiftLockBtn) then
        return cachedShiftLockBtn
    end
    cachedShiftLockBtn = findPlayerGuiButton(
        { "shiftlock", "shift_lock", "mouselock", "shift lock", "cameralock", "camera_lock", "lock" },
        { "unlock", "block", "clock", "roblox", "menu", "shop", "close", "buy", "locked", "lockon" }
    )
    return cachedShiftLockBtn
end

-- Auto ShiftLock controller: turns ShiftLock ON automatically on spike and restores when done.
local function nativeState(btn)
    if btn and not btn.Parent then btn = nil end
    for _, obj in ipairs({ btn or LocalPlayer, LocalPlayer, LocalPlayer.Character }) do
        if obj then
            for _, k in ipairs({ "ShiftLockEnabled", "ShiftLocked", "IsShiftLocked", "MouseLocked", "IsLocked", "Toggled" }) do
                if obj == btn or (k ~= "IsLocked" and k ~= "Toggled") then
                    local val = obj:GetAttribute(k)
                    if type(val) == "boolean" then return val end
                    local flag = obj:FindFirstChild(k)
                    if flag and flag:IsA("BoolValue") then return flag.Value end
                end
            end
        end
    end
    if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
        return true
    end
    local ok, enabled = pcall(function()
        return UserSettings():GetService("UserGameSettings").RotationType == Enum.RotationType.CameraRelative
    end)
    if ok then return enabled end
    return false
end

local function setCameraRelativeLock(enabled)
    return pcall(function()
        local ugs = UserSettings():GetService("UserGameSettings")
        ugs.RotationType = enabled and Enum.RotationType.CameraRelative or Enum.RotationType.MovementRelative
    end)
end

local function pressLock(btn)
    if btn then return fireGuiButton(btn) end
    if not VirtualInputManager then return false end
    return pcall(function()
        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.LeftShift, false, game)
        task.delay(0.03, function()
            pcall(function()
                VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.LeftShift, false, game)
            end)
        end)
    end)
end

function lock.release()
    if not lock.active then return end
    lock.active = false
    if lock.forcedUGS then
        setCameraRelativeLock(false)
    end
    if lock.sent and nativeState(lock.btn) == true then
        pressLock(lock.btn)
    end
    lock.btn, lock.sent, lock.forcedUGS = nil, nil, nil
end

local function setShiftLockActive(active)
    if not active or not State.AutoLock or not lock.focused or UserInputService:GetFocusedTextBox() then
        lock.release()
        lock.retry = nil
        return
    end
    if lock.active then
        if lock.forcedUGS then setCameraRelativeLock(true) end
        return
    end
    if lock.retry and os.clock() < lock.retry then return end
    lock.retry = os.clock() + 0.12
    local btn = UserInputService.TouchEnabled and findMobileShiftLockButton() or nil
    local state = nativeState(btn)
    if state == true then
        -- User already had ShiftLock enabled manually; respect it and don't turn it off on release.
        lock.active = true; lock.sent = false; lock.forcedUGS = false
        return
    end
    if UserInputService.TouchEnabled then
        if btn and pressLock(btn) then
            lock.btn = btn; lock.sent = true; lock.active = true
        end
        if setCameraRelativeLock(true) then
            lock.forcedUGS = true; lock.active = true
        end
    else
        if not (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)) then
            if UserInputService.KeyboardEnabled and pressLock(nil) then
                lock.sent = true; lock.active = true
            end
        end
        if setCameraRelativeLock(true) then
            lock.forcedUGS = true; lock.active = true
        end
    end
end

trackConn(UserInputService.WindowFocusReleased:Connect(function() lock.focused=false;lock.release() end))
trackConn(UserInputService.WindowFocused:Connect(function() lock.focused=true end))
trackConn(LocalPlayer.CharacterRemoving:Connect(function() lock.release();ground.since=nil end))

trackConn(UserInputService.JumpRequest:Connect(function()
    ground.block = os.clock() + .18
    ground.since = nil
end))
local function canSet(hum, root, now)
    if ground.owner ~= hum then ground.owner, ground.since = hum, nil end
    local h = hum:GetState()
    local standing = h == Enum.HumanoidStateType.Running or h == Enum.HumanoidStateType.Landed
        or h == Enum.HumanoidStateType.RunningNoPhysics
    if not standing or hum.Jump or hum.Health <= 0 or hum.Sit or hum.PlatformStand
        or hum.FloorMaterial == Enum.Material.Air or now < ground.block
        or math.abs(root.AssemblyLinearVelocity.Y) > 4.5 then
        ground.since = nil
        return false
    end
    ground.since = ground.since or now
    return now - ground.since >= .03
end
local function triggerSetActionOnce(hum, root)
    if not canSet(hum, root, os.clock()) or UserInputService:GetFocusedTextBox() then return false end
    if UserInputService.TouchEnabled then
        local btn = findMobileSetButton()
        if btn then return fireGuiButton(btn) end
        return false
    end
    if UserInputService.KeyboardEnabled and VirtualInputManager then
        return pcall(function()
            VirtualInputManager:SendKeyEvent(true, State.SetKeyCode, false, game)
            task.delay(0.035, function()
                pcall(function()
                    VirtualInputManager:SendKeyEvent(false, State.SetKeyCode, false, game)
                end)
            end)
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
local cfg={lang="ru",http=game:GetService("HttpService"),bindings=setmetatable({},{__mode="k"}),filename="VBL23_"..game.PlaceId.."_"..LocalPlayer.UserId..".json"}
local function tr(ru,en) return cfg.lang=="en" and en or ru end
function cfg.bind(obj,ru,en,prop)
    prop=prop or "Text"
    cfg.bindings[obj]={ru,en,prop}
    obj[prop]=tr(ru,en)
end
function cfg.translate()
    for obj,v in pairs(cfg.bindings) do
        if obj.Parent then obj[v[3]]=tr(v[1],v[2]) else cfg.bindings[obj]=nil end
    end
end
cfg.keys={"AutoCornerEnabled","AutoTiltEnabled","AutoLock","AutoSetEnabled","AutoJumpEnabled","CornerMode","DemonCutNearNet","DemonCutDist","SetTriggerRange","HitRange","InBoundsMargin","AimLineEnabled","LandingRingEnabled","QuickButtonsEnabled","SmoothAimGuard","PlayerEspEnabled","HitboxEnabled","HitboxSize","HitboxTransparency","SafeHitboxCap","CustomSpeedEnabled","CustomJumpEnabled","WalkSpeed","JumpPower","FieldWidth","FieldLength"}
cfg.limits={FieldWidth={6,400},FieldLength={10,600},DemonCutDist={8,28},HitRange={8,28},SetTriggerRange={8,22},InBoundsMargin={4,18},HitboxSize={4,24},HitboxTransparency={.5,1},WalkSpeed={16,45},JumpPower={50,120}}
function cfg.finite(x) return type(x)=="number" and x==x and math.abs(x)<1e7 end
function cfg.read()
    local raw=env[cfg.filename]
    if not raw and type(readfile)=="function" then
        local ok,value=pcall(readfile,cfg.filename)
        if ok then raw=value end
    end
    if type(raw)~="string" or #raw>100000 then return end
    local ok,data=pcall(function() return cfg.http:JSONDecode(raw) end)
    if not ok or type(data)~="table" or data.version~=23 or type(data.options)~="table" then return end
    cfg.lang=data.lang=="en" and "en" or "ru"
    for _,k in ipairs(cfg.keys) do
        local value=data.options[k]
        local bounds=cfg.limits[k]
        if bounds and cfg.finite(value) then State[k]=math.clamp(value,bounds[1],bounds[2])
        elseif type(State[k])=="boolean" and type(value)=="boolean" then State[k]=value
        elseif k=="CornerMode" and table.find({"Pixel Corner","Auto Smart","Demon Cut","Line Shot","Cross Cut","Enemy Left","Enemy Right"},value) then State[k]=value end
    end
    if type(data.tuning)=="table" then
        for id,t in pairs(data.tuning) do
            if type(id)=="string" and type(t)=="table" then
                court.tuning[id]={}
                for _,k in ipairs({"d","w"}) do
                    if cfg.finite(t[k]) then court.tuning[id][k]=math.clamp(t[k],.25,1) end
                end
            end
        end
    end
    local m=data.map
    if type(m)=="table" then
        for i=1,5 do if not cfg.finite(m[i]) then return end end
        if not orient(Vector3.new(m[4],0,m[5])) then return end
        State.FieldCenter=Vector3.new(m[1],m[2],m[3])
        State.FloorY=m[2];State.CourtLocked=true
        court.manual=true;court.mode="Вручную"
    end
end
cfg.read()
function cfg.save()
    local options={}
    for _,k in ipairs(cfg.keys) do options[k]=State[k] end
    local p=State.FieldCenter
    local data={version=23,options=options,lang=cfg.lang,tuning=court.tuning}
    if court.manual and State.CourtLocked then data.map={p.X,p.Y,p.Z,court.normal.X,court.normal.Z} end
    local ok,raw=pcall(function()return cfg.http:JSONEncode(data)end)
    if not ok then return tr("Ошибка сохранения","Save failed") end
    env[cfg.filename]=raw
    if type(writefile)=="function" and type(readfile)=="function" then
        local saved=pcall(function()
            writefile(cfg.filename,raw)
            assert(readfile(cfg.filename)==raw)
        end)
        if saved then return tr("Сохранено","Saved") end
    end
    return tr("Только на этот сеанс","Session only")
end
function cfg.geometry(a,b,c)
    local x=Vector3.new(b.X-a.X,0,b.Z-a.Z)
    local w=x.Magnitude
    if w<5.9999 or w>400.0001 then return nil end
    local normal=Vector3.new(-x.Z,0,x.X).Unit
    local distance=(c-a):Dot(normal)
    if math.abs(distance)<9.9999 or math.abs(distance)>600.0001 then return nil end
    if distance<0 then normal=normal*(-1) end
    return {center=a+x*.5+normal*(math.abs(distance)*.5),normal=normal,w=w,l=math.abs(distance)}
end
function cfg.apply(m)
    State.FieldCenter=m.center;State.FloorY=m.center.Y
    State.FieldWidth=m.w;State.FieldLength=m.l
    orient(m.normal)
    State.CourtLocked=true;court.manual=true;court.ref=nil;court.mode="Вручную"
    court.revision=(court.revision or 0)+1
end

local function findNearestCourtToPlayer()
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return false, "No Character" end
    local myPos = root.Position
    if court.manual and State.CourtLocked then return true,"Вручную" end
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
-- Always use the same local axes as the editor and the in/out test.
local function getEnemyTargetsForPlayer(pos)
    local _,depth,width=profile()
    local f=court.normal*(side(pos)>=0 and -1 or 1)
    local right=Vector3.new(-f.Z,0,f.X)
    local margin=math.clamp(State.InBoundsMargin,4,18)
    local hw,hl=State.FieldWidth*.5,State.FieldLength*.5
    local edge=(hw-math.min(margin,hw*.38))*width
    local deep=(hl-math.min(margin,hl*.38))*depth
    local points={}
    local function pair(key,z)
        local center=State.FieldCenter+f*z
        points[key.."Left"]=center-right*edge
        points[key.."Right"]=center+right*edge
    end
    pair("Deep",deep)
    pair("Mid",deep*.66)
    pair("Cut",math.min(deep*.45,7.5))
    -- Pixel Corner: tight placement right inside the back/side lines (like the showcase video).
    local pxMargin = 2.4
    local pxEdge = math.max(4, hw - pxMargin)
    local pxDeep = math.max(6, hl - pxMargin)
    local pxCenter = State.FieldCenter + f * pxDeep
    points.PixelLeft = pxCenter - right * pxEdge
    points.PixelRight = pxCenter + right * pxEdge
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
        local bias=math.abs(side(spot))/math.max(1,State.FieldLength*.5)
        local rank=clearance+.45*lane+5*bias-5*math.max(0,.58-forward)
        if rank>score then score,best=rank,spot end
    end
    return best
end

local function computeEnemyTarget(originPos)
    local t = getEnemyTargetsForPlayer(originPos)
    local nearNet = getDistanceToNetLine(originPos) <= State.DemonCutDist
    local chosen, isDemon = nil, false

    if State.CornerMode == "Pixel Corner" then
        chosen = pickMostOpenSpot({ t.PixelLeft, t.PixelRight }, originPos)
    elseif State.CornerMode == "Demon Cut" then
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
        local options={t.DeepLeft,t.DeepRight,t.MidLeft,t.MidRight}
        if State.DemonCutNearNet and nearNet then
            table.insert(options,t.CutLeft)
            table.insert(options,t.CutRight)
        end
        chosen=pickMostOpenSpot(options,originPos)
        isDemon=chosen==t.CutLeft or chosen==t.CutRight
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
    return math.abs(side(pos))<=State.FieldLength*.5+.0001 and
        math.abs((pos-State.FieldCenter):Dot(right))<=State.FieldWidth*.5+.0001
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
-- Aim core (scoped in a do-block to keep the main chunk under the 200-local limit).
-- Shortest-path, rate-limited yaw with locked turn sign near ±180° (zero 360° spins).
local camAim = {dir = nil, sharp = 18, err = math.pi, MAX_TURN = math.rad(165), turnSign = nil,
    spike = {untilT = 0, jump = false}, set = {target = nil, t = 0, ball = nil}}
do
    local AIM_MAX_RATE = math.rad(720)
    local AIM_MAX_TURN = camAim.MAX_TURN
    local function yawOf(v) return math.atan2(-v.X, -v.Z) end
    local function wrapAngle(a) return (a + math.pi) % (2 * math.pi) - math.pi end
    local function smoothYawStep(diff, dt, sharp)
        dt = math.clamp(dt or 1/60, 1/240, 1/15)
        local step = diff * (1 - math.exp(-(sharp or 20) * dt))
        local cap = AIM_MAX_RATE * dt
        return math.clamp(step, -cap, cap)
    end

    local function turnRoot(root, targetDir, dt, sharp)
        local look = root.CFrame.LookVector
        local diff = wrapAngle(yawOf(targetDir) - yawOf(look))
        root.AssemblyAngularVelocity = Vector3.zero
        local err = math.abs(diff)
        if err < 0.015 or err > AIM_MAX_TURN then return err end
        root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, yawOf(look) + smoothYawStep(diff, dt, sharp), 0)
        return err
    end

    local okUGS, UGS = pcall(function() return UserSettings():GetService("UserGameSettings") end)
    local function cameraRelative()
        if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then return true end
        return okUGS and UGS and UGS.RotationType == Enum.RotationType.CameraRelative or false
    end

    -- Shift Lock aim: rotate ONLY the camera after CameraScript; Roblox Shift Lock rotates the character.
    pcall(function() RunService:UnbindFromRenderStep("VBLHubAim") end)
    RunService:BindToRenderStep("VBLHubAim", Enum.RenderPriority.Camera.Value + 1, function(dt)
        local dir = camAim.dir
        if not dir then camAim.turnSign = nil; return end
        local cam = workspace.CurrentCamera
        if not cam then return end
        local cf = cam.CFrame
        local look = cf.LookVector
        if math.abs(look.Y) > 0.97 then return end
        local diff = wrapAngle(yawOf(dir) - yawOf(look))
        local absDiff = math.abs(diff)
        camAim.err = absDiff
        if absDiff < 0.012 then camAim.turnSign = nil; return end
        -- Latch turn direction for wide angles so it can NEVER flip sign across ±180° (no 360 spin).
        if absDiff > math.rad(130) then
            if not camAim.turnSign then
                camAim.turnSign = diff >= 0 and 1 or -1
            elseif (diff >= 0 and 1 or -1) ~= camAim.turnSign then
                diff = camAim.turnSign * math.min(absDiff, math.rad(175))
            end
        elseif absDiff < math.rad(60) then
            camAim.turnSign = nil
        end
        local rot = CFrame.Angles(0, smoothYawStep(diff, dt, camAim.sharp), 0)
        local focus = cam.Focus.Position
        local pos = focus + rot:VectorToWorldSpace(cf.Position - focus)
        cam.CFrame = CFrame.lookAt(pos, pos + rot:VectorToWorldSpace(look))
    end)

    -- Unified aim: when forceCam or Shift Lock is active -> rotate camera; otherwise -> rotate root.
    function camAim.aim(hum, root, dir, dt, sharp, forceCam)
        if forceCam or cameraRelative() then
            camAim.dir = dir
            camAim.sharp = sharp
            return math.abs(wrapAngle(yawOf(dir) - yawOf(root.CFrame.LookVector))), true
        end
        if hum.AutoRotate then ground.turned = hum; hum.AutoRotate = false end
        return turnRoot(root, dir, dt, sharp), false
    end

    -- Smart set target: the teammate closest to the net (attacker), slightly pulled toward the net.
    -- No teammate -> classic setter spot 5 studs off the net on the far lateral side.
    function camAim.findSetTarget(originPos)
        if State.CourtLocked then
            local best, bestScore = nil, -math.huge
            for _, r in pairs(CachedPlayerRoots) do
                if r and r.Parent then
                    local pos = r.Position
                    if within(pos) and isSameSideOfNet(originPos, pos) then
                        local d = Vector3.new(pos.X - originPos.X, 0, pos.Z - originPos.Z).Magnitude
                        if d > 5 and d < 60 then
                            local score = -math.abs(side(pos)) * 1.3 - math.abs(d - 16) * 0.35
                            if score > bestScore then bestScore, best = score, pos end
                        end
                    end
                end
            end
            local toNet = court.normal * (side(originPos) >= 0 and -1 or 1)
            if best then
                return best + toNet * math.clamp(math.abs(side(best)) - 5, 0, 4)
            end
            local right = Vector3.new(-court.normal.Z, 0, court.normal.X)
            local lateral = (originPos - State.FieldCenter):Dot(right)
            local targetLat = (lateral >= 0 and -1 or 1) * State.FieldWidth * 0.28
            return State.FieldCenter - toNet * 5 + right * targetLat
        end
        return findNearestTeammatePos(originPos)
    end
end

    local ScreenGui = trackInst(Instance.new("ScreenGui"))
ScreenGui.Name = "VBLHubV24"; ScreenGui.ResetOnSpawn = false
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
SubTitle.Text = "COURT CONTROL    /    24"; SubTitle.TextColor3 = Color3.fromRGB(144, 200, 220)
SubTitle.TextSize = 10; SubTitle.TextXAlignment = Enum.TextXAlignment.Left; SubTitle.ZIndex = 3; SubTitle.Parent = TopBar

local StatusPill = Instance.new("Frame")
StatusPill.Size = UDim2.fromOffset(82, 24); StatusPill.Position = UDim2.new(1, -134, 0.5, -12)
StatusPill.BackgroundColor3 = Color3.fromRGB(16, 36, 36); StatusPill.BorderSizePixel = 0
StatusPill.ZIndex = 3; StatusPill.Parent = TopBar
addCorner(StatusPill, 12); addStroke(StatusPill, Color3.fromRGB(0, 235, 175), 1, 0.45)

local StatusTxt = Instance.new("TextLabel")
StatusTxt.Size = UDim2.fromScale(1, 1); StatusTxt.BackgroundTransparency = 1
StatusTxt.Font = Enum.Font.GothamBold; StatusTxt.Text = "● VBL 24"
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
    if cfg.edit and show then return end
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
    sText.Text = "VBL HUB 24"; sText.TextColor3 = Color3.fromRGB(255, 244, 246)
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
cfg.words={}
cfg.words["Удары"]={"Удары","Shots"};cfg.words["Shots"]=cfg.words["Удары"]
cfg.words["Каталог"]={"Каталог","Goals & Bundles"};cfg.words["Goals & Bundles"]=cfg.words["Каталог"]
cfg.words["Обзор"]={"Обзор","ESP & Hitbox"};cfg.words["ESP & Hitbox"]=cfg.words["Обзор"]
cfg.words["Движение"]={"Движение","Movement"};cfg.words["Movement"]=cfg.words["Движение"]
cfg.words["Авто Shift Lock при ударе    /    выкл = свободный"]={"Авто Shift Lock при ударе    /    выкл = свободный","Auto Shift Lock on spike    /    off = free"};cfg.words["Auto Shift Lock on spike    /    off = free"]=cfg.words["Авто Shift Lock при ударе    /    выкл = свободный"]
cfg.words["Цель удара    •    зелёный при наведении"]={"Цель удара    •    зелёный при наведении","Shot target    •    green when aligned"};cfg.words["Shot target    •    green when aligned"]=cfg.words["Цель удара    •    зелёный при наведении"]
cfg.words["Полёт мяча    •    голубой / красный за линией"]={"Полёт мяча    •    голубой / красный за линией","Ball flight    •    blue in / red out"};cfg.words["Ball flight    •    blue in / red out"]=cfg.words["Полёт мяча    •    голубой / красный за линией"]
cfg.words["Короткий удар у сетки"]={"Короткий удар у сетки","Cut near the net"};cfg.words["Cut near the net"]=cfg.words["Короткий удар у сетки"]
cfg.words["Auto Set    /    F    •    Только на земле"]={"Auto Set    /    F    •    Только на земле","Auto Set    /    F    •    Ground only"};cfg.words["Auto Set    /    F    •    Ground only"]=cfg.words["Auto Set    /    F    •    Только на земле"]
cfg.words["Проверить кнопки паса и Shift Lock"]={"Проверить кнопки паса и Shift Lock","Check Set and Shift Lock buttons"};cfg.words["Check Set and Shift Lock buttons"]=cfg.words["Проверить кнопки паса и Shift Lock"]
cfg.words["Автопрыжок у мяча"]={"Автопрыжок у мяча","Auto jump near ball"};cfg.words["Auto jump near ball"]=cfg.words["Автопрыжок у мяча"]
cfg.words["Глубина −"]={"Глубина −","Depth −"};cfg.words["Depth −"]=cfg.words["Глубина −"]
cfg.words["Глубина +"]={"Глубина +","Depth +"};cfg.words["Depth +"]=cfg.words["Глубина +"]
cfg.words["Ширина −"]={"Ширина −","Width −"};cfg.words["Width −"]=cfg.words["Ширина −"]
cfg.words["Ширина +"]={"Ширина +","Width +"};cfg.words["Width +"]=cfg.words["Ширина +"]
cfg.words["Сброс"]={"Сброс","Reset"};cfg.words["Reset"]=cfg.words["Сброс"]
cfg.words["Задать центр по взгляду"]={"Задать центр по взгляду","Set center from facing"};cfg.words["Set center from facing"]=cfg.words["Задать центр по взгляду"]
cfg.words["Найти площадку"]={"Найти площадку","Detect court"};cfg.words["Detect court"]=cfg.words["Найти площадку"]
cfg.words["Отступ от линий"]={"Отступ от линий","Line margin"};cfg.words["Line margin"]=cfg.words["Отступ от линий"]
cfg.words["Зона короткого удара"]={"Зона короткого удара","Cut range"};cfg.words["Cut range"]=cfg.words["Зона короткого удара"]
cfg.words["Дальность паса"]={"Дальность паса","Set range"};cfg.words["Set range"]=cfg.words["Дальность паса"]
cfg.words["Дальность удара"]={"Дальность удара","Spike range"};cfg.words["Spike range"]=cfg.words["Дальность удара"]
cfg.words["Ширина поля"]={"Ширина поля","Court width"};cfg.words["Court width"]=cfg.words["Ширина поля"]
cfg.words["Длина поля"]={"Длина поля","Court length"};cfg.words["Court length"]=cfg.words["Длина поля"]
cfg.words["Хитбокс мяча"]={"Хитбокс мяча","Ball Hitbox Expander (No-Lag)"};cfg.words["Ball Hitbox Expander (No-Lag)"]=cfg.words["Хитбокс мяча"]
cfg.words["Размер хитбокса"]={"Размер хитбокса","Ball Hitbox Size"};cfg.words["Ball Hitbox Size"]=cfg.words["Размер хитбокса"]
cfg.words["Прозрачность хитбокса (%)"]={"Прозрачность хитбокса (%)","Hitbox Invisibility (%)"};cfg.words["Hitbox Invisibility (%)"]=cfg.words["Прозрачность хитбокса (%)"]
cfg.words["Подсветка игроков"]={"Подсветка игроков","Opponent & Teammate ESP"};cfg.words["Opponent & Teammate ESP"]=cfg.words["Подсветка игроков"]
cfg.words["Настроить скорость"]={"Настроить скорость","Custom WalkSpeed"};cfg.words["Custom WalkSpeed"]=cfg.words["Настроить скорость"]
cfg.words["Скорость"]={"Скорость","WalkSpeed Value"};cfg.words["WalkSpeed Value"]=cfg.words["Скорость"]
cfg.words["Настроить прыжок"]={"Настроить прыжок","Custom JumpPower"};cfg.words["Custom JumpPower"]=cfg.words["Настроить прыжок"]
cfg.words["Сила прыжка"]={"Сила прыжка","JumpPower Value"};cfg.words["JumpPower Value"]=cfg.words["Сила прыжка"]
cfg.words["Снижение графики"]={"Снижение графики","Fast Flags (FPS Boost & Low GFX)"};cfg.words["Fast Flags (FPS Boost & Low GFX)"]=cfg.words["Снижение графики"]
cfg.words["Плавный разворот при пасе"]={"Плавный разворот при пасе","Smooth Aim Guard (Anti-Snap)"};cfg.words["Smooth Aim Guard (Anti-Snap)"]=cfg.words["Плавный разворот при пасе"]
cfg.words["Ограничение хитбокса (16)"]={"Ограничение хитбокса (16)","Safe Hitbox Cap (Max 16)"};cfg.words["Safe Hitbox Cap (Max 16)"]=cfg.words["Ограничение хитбокса (16)"]
cfg.words["Быстрые кнопки (CRN/SET)"]={"Быстрые кнопки (CRN/SET)","Show Mobile Quick Buttons (CRN/SET)"};cfg.words["Show Mobile Quick Buttons (CRN/SET)"]=cfg.words["Быстрые кнопки (CRN/SET)"]
cfg.words["Поиск эффектов, наборов и мячей"]={"Поиск эффектов, наборов и мячей","Search Goal FX, Bundles, Balls..."};cfg.words["Search Goal FX, Bundles, Balls..."]=cfg.words["Поиск эффектов, наборов и мячей"]
cfg.words["Сканировать"]={"Сканировать","Scan Game"};cfg.words["Scan Game"]=cfg.words["Сканировать"]
cfg.words["Сбросить всё"]={"Сбросить всё","Reset All"};cfg.words["Reset All"]=cfg.words["Сбросить всё"]
cfg.words["Все"]={"Все","All"};cfg.words["All"]=cfg.words["Все"]
cfg.words["Гол"]={"Гол","Goal FX"};cfg.words["Goal FX"]=cfg.words["Гол"]
cfg.words["Наборы"]={"Наборы","Bundles"};cfg.words["Bundles"]=cfg.words["Наборы"]
cfg.words["Мячи"]={"Мячи","Ball Skins"};cfg.words["Ball Skins"]=cfg.words["Мячи"]
cfg.words["Эффекты"]={"Эффекты","Ball FX"};cfg.words["Ball FX"]=cfg.words["Эффекты"]
cfg.words["Аватар"]={"Аватар","Avatar"};cfg.words["Avatar"]=cfg.words["Аватар"]
cfg.words["Вручную"]={"Вручную","Manual"};cfg.words["Manual"]=cfg.words["Вручную"]
cfg.words["Настройка"]={"Настройка","Custom"};cfg.words["Custom"]=cfg.words["Настройка"]
cfg.words["Оценка"]={"Оценка","Estimate"};cfg.words["Estimate"]=cfg.words["Оценка"]
cfg.words["Размеры карты"]={"Размеры карты","Map"};cfg.words["Map"]=cfg.words["Размеры карты"]
cfg.words["Умный выбор"]={"Умный выбор","Auto Smart"};cfg.words["Auto Smart"]=cfg.words["Умный выбор"]
cfg.words["Срезка"]={"Срезка","Demon Cut"};cfg.words["Demon Cut"]=cfg.words["Срезка"]
cfg.words["По линии"]={"По линии","Line Shot"};cfg.words["Line Shot"]=cfg.words["По линии"]
cfg.words["По диагонали"]={"По диагонали","Cross Cut"};cfg.words["Cross Cut"]=cfg.words["По диагонали"]
cfg.words["Левый угол"]={"Левый угол","Enemy Left"};cfg.words["Enemy Left"]=cfg.words["Левый угол"]
cfg.words["Правый угол"]={"Правый угол","Enemy Right"};cfg.words["Enemy Right"]=cfg.words["Правый угол"]
cfg.words["Применить"]={"Применить","Equip"};cfg.words["Equip"]=cfg.words["Применить"]
cfg.words["Примерить набор"]={"Примерить набор","Equip Bundle"};cfg.words["Equip Bundle"]=cfg.words["Примерить набор"]
cfg.words["Проверить"]={"Проверить","Equip & Test"};cfg.words["Equip & Test"]=cfg.words["Проверить"]
cfg.words["Нажми «Сканировать» для поиска эффектов и наборов"]={"Нажми «Сканировать» для поиска эффектов и наборов","Tap 'Scan Game' to load Goal FX, Bundles & Ball Skins"};cfg.words["Tap 'Scan Game' to load Goal FX, Bundles & Ball Skins"]=cfg.words["Нажми «Сканировать» для поиска эффектов и наборов"]
function cfg.text(key)
    local pair=cfg.words[key]
    return pair and tr(pair[1],pair[2]) or key
end
function cfg.label(obj,key,prefix,prop)
    local pair=cfg.words[key] or {key,key}
    cfg.bind(obj,(prefix or "")..pair[1],(prefix or "")..pair[2],prop)
end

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
    btn.Font = Enum.Font.GothamBold; cfg.label(btn,name,icon and (icon.." ") or "")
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
    lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamSemibold; cfg.label(lbl,labelText)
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
    lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamSemibold; cfg.label(lbl,labelText)
    lbl.TextColor3 = Color3.fromRGB(232, 242, 255); lbl.TextSize = 12; lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.Parent = row

    local valPill = Instance.new("TextLabel")
    valPill.Size = UDim2.fromOffset(44, 20); valPill.Position = UDim2.new(1, -56, 0, 6)
    valPill.BackgroundColor3 = Color3.fromRGB(24, 34, 54); valPill.Font = Enum.Font.GothamBold
    valPill.Text = string.format("%.4g",initialVal); valPill.TextColor3 = Color3.fromRGB(0, 235, 190); valPill.TextSize = 11
    valPill.Parent = row; addCorner(valPill, 6)

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -28, 0, 8); track.Position = UDim2.fromOffset(14, 35)
    track.BackgroundColor3 = Color3.fromRGB(30, 40, 62); track.BorderSizePixel = 0; track.Parent = row; addCorner(track, 4)

    local initRel = math.clamp((initialVal-minVal)/(maxVal-minVal),0,1)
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
        valPill.Text=string.format("%.1f",v)
    end
end

---------------------------------------------------------------------
-- Tab 1: Goal FX, Bundles & Ball Skins (Strict VBL Scanner!)
---------------------------------------------------------------------
local CatalogPage = createTab("Goals & Bundles", "✦")

local SearchBox = Instance.new("TextBox")
SearchBox.Size = UDim2.new(1, -196, 0, 30); SearchBox.BackgroundColor3 = Color3.fromRGB(16, 22, 36)
cfg.label(SearchBox,"Search Goal FX, Bundles, Balls...",nil,"PlaceholderText"); SearchBox.PlaceholderColor3 = Color3.fromRGB(115, 135, 165)
SearchBox.Text = ""; SearchBox.TextColor3 = Color3.fromRGB(235, 250, 245); SearchBox.Font = Enum.Font.Gotham
SearchBox.TextSize = 12; SearchBox.ClearTextOnFocus = false; SearchBox.Parent = CatalogPage
addCorner(SearchBox, 8); addStroke(SearchBox, Color3.fromRGB(42, 58, 90), 1, 0.4)

local ScanBtn = Instance.new("TextButton")
ScanBtn.Size = UDim2.fromOffset(92, 30); ScanBtn.Position = UDim2.new(1, -188, 0, 0)
ScanBtn.BackgroundColor3 = Color3.fromRGB(0, 185, 235); ScanBtn.Font = Enum.Font.GothamBold
cfg.label(ScanBtn,"Scan Game"); ScanBtn.TextColor3 = Color3.fromRGB(10, 14, 22); ScanBtn.TextSize = 11
ScanBtn.Parent = CatalogPage; addCorner(ScanBtn, 8)

local ResetAllBtn = Instance.new("TextButton")
ResetAllBtn.Size = UDim2.fromOffset(84, 30); ResetAllBtn.Position = UDim2.new(1, -90, 0, 0)
ResetAllBtn.BackgroundColor3 = Color3.fromRGB(205, 58, 72); ResetAllBtn.Font = Enum.Font.GothamBold
cfg.label(ResetAllBtn,"Reset All"); ResetAllBtn.TextColor3 = Color3.fromRGB(255, 255, 255); ResetAllBtn.TextSize = 11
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
    pill.Font = Enum.Font.GothamBold; cfg.label(pill,label)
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
    cfg.label(applyBtn,btnText); applyBtn.TextColor3 = Color3.fromRGB(9, 13, 22); applyBtn.TextSize = 11; applyBtn.Parent = card
    addCorner(applyBtn, 7); addGradient(applyBtn, Color3.fromRGB(0, 235, 185), Color3.fromRGB(70, 155, 255), 0)

    applyBtn.MouseButton1Click:Connect(function()
        applyCatalogItem(item)
        applyBtn.Text=tr("Применено ✓","Applied ✓")
        task.delay(0.9, function()
            if applyBtn and applyBtn.Parent then cfg.label(applyBtn,btnText) end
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
    ScanBtn.Text=tr("Поиск…","Scanning…")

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

        cfg.bind(ScanInfoLbl,string.format("Эффекты: %d  •  Наборы: %d  •  Мячи: %d",foundGoals,foundBundles,foundBalls),string.format("Found: %d Goal FX  •  %d Bundles  •  %d Ball Skins",foundGoals,foundBundles,foundBalls))
        cfg.label(ScanBtn,"Scan Game")
        scanningNow = false
        refreshCatalogVisibility()
    end))
end

ScanBtn.MouseButton1Click:Connect(runStrictVBLScan)
-- Manual scan only on button click so startup has 0ms freeze & 0 network lag!
cfg.label(ScanInfoLbl,"Tap 'Scan Game' to load Goal FX, Bundles & Ball Skins")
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
addToggleRow(AutoPage,"Auto Tilt    •    поворот тела в угол (камера стоит)",State.AutoTiltEnabled,function(v)
    State.AutoTiltEnabled=v
end)
addToggleRow(AutoPage,"Авто Shift Lock при ударе    /    выкл = свободная камера",State.AutoLock,function(v)
    State.AutoLock=v
    if not v then lock.release() end
end)
addToggleRow(AutoPage,"Цель удара    •    зелёный при наведении",State.AimLineEnabled,function(v) State.AimLineEnabled=v end)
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
        cfg.label(btn,entry[1])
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
    cfg.label(testBtn,"Проверить кнопки паса и Shift Lock")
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
        local known=nativeState(slBtn)
        local result=known==nil and tr("статус недоступен","unknown state") or (known and tr("вкл","on") or tr("выкл","off"))
        if not slBtn and not UserInputService.KeyboardEnabled then result=tr("нет кнопки","no button") end
        testBtn.Text=string.format("Set: %s  |  Shift Lock: %s • %s",sBtn and sBtn.Name or "Q",slBtn and slBtn.Name or "Shift",result)
        task.delay(2.5, function()
            if testBtn and testBtn.Parent then cfg.label(testBtn,"Проверить кнопки паса и Shift Lock") end
        end)
    end)
end

addToggleRow(AutoPage, "Автопрыжок у мяча", State.AutoJumpEnabled, function(v) State.AutoJumpEnabled = v end)

do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 40); row.BackgroundColor3 = Color3.fromRGB(16, 22, 36); row.BorderSizePixel = 0; row.Parent = AutoPage
    addCorner(row, 10); addStroke(row, Color3.fromRGB(42, 58, 90), 1, 0.45)
    local modes = { "Pixel Corner", "Auto Smart", "Demon Cut", "Line Shot", "Cross Cut", "Enemy Left", "Enemy Right" }
    local modeIdx = table.find(modes,State.CornerMode) or 1

    local modeBtn = Instance.new("TextButton");cfg.modeBtn=modeBtn
    modeBtn.Size = UDim2.new(0.58, -8, 0, 26); modeBtn.Position = UDim2.fromOffset(8, 7)
    modeBtn.BackgroundColor3 = Color3.fromRGB(0, 210, 170); modeBtn.Font = Enum.Font.GothamBold
    modeBtn.Text = "Mode: " .. State.CornerMode; modeBtn.TextColor3 = Color3.fromRGB(9, 13, 22); modeBtn.TextSize = 11; modeBtn.Parent = row; addCorner(modeBtn, 7)

    local axisBtn = Instance.new("TextButton")
    court.axis=axisBtn
    axisBtn.Size = UDim2.new(0.42, -10, 0, 26); axisBtn.Position = UDim2.new(0.58, 2, 0, 7)
    axisBtn.BackgroundColor3 = Color3.fromRGB(45, 125, 235); axisBtn.Font = Enum.Font.GothamBold
    axisBtn.Text = "Net Axis: " .. State.SplitAxis; axisBtn.TextColor3 = Color3.fromRGB(255, 255, 255); axisBtn.TextSize = 11; axisBtn.Parent = row; addCorner(axisBtn, 7)

    modeBtn.MouseButton1Click:Connect(function() modeIdx = (modeIdx % #modes) + 1; State.CornerMode = modes[modeIdx]; modeBtn.Text = "Mode: " .. State.CornerMode end)
    axisBtn.MouseButton1Click:Connect(function() orient(Vector3.new(-court.normal.Z,0,court.normal.X));court.manual=State.CourtLocked; axisBtn.Text = "Net Axis: " .. State.SplitAxis end)
end

do
    local row = Instance.new("Frame"); row.Size = UDim2.new(1, -6, 0, 36); row.BackgroundTransparency = 1; row.Parent = AutoPage
    local setBtn = Instance.new("TextButton")
    setBtn.Size = UDim2.new(0.5, -4, 1, 0); setBtn.BackgroundColor3 = Color3.fromRGB(0, 185, 145); setBtn.Font = Enum.Font.GothamBold
    cfg.label(setBtn,"Задать центр по взгляду"); setBtn.TextColor3 = Color3.fromRGB(9, 13, 22); setBtn.TextSize = 11; setBtn.Parent = row; addCorner(setBtn, 8)

    local detectBtn = Instance.new("TextButton")
    detectBtn.Size = UDim2.new(0.5, -4, 1, 0); detectBtn.Position = UDim2.new(0.5, 4, 0, 0); detectBtn.BackgroundColor3 = Color3.fromRGB(45, 125, 235); detectBtn.Font = Enum.Font.GothamBold
    cfg.label(detectBtn,"Найти площадку"); detectBtn.TextColor3 = Color3.fromRGB(255, 255, 255); detectBtn.TextSize = 11; detectBtn.Parent = row; addCorner(detectBtn, 8)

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
            setBtn.Text=tr("Центр задан ✓","Center set ✓")
            task.delay(1.1, function() if setBtn.Parent then cfg.label(setBtn,"Задать центр по взгляду") end end)
        end
    end)
    detectBtn.MouseButton1Click:Connect(function()
        court.manual=false
        local ok, info = findNearestCourtToPlayer()
        detectBtn.Text = ok and (tr("Найдено: ","Locked: ") .. info) or info
        task.delay(1.5, function() if detectBtn.Parent then cfg.label(detectBtn,"Найти площадку") end end)
    end)
end

addSliderRow(AutoPage, "Отступ от линий", 4, 18, State.InBoundsMargin, function(v) State.InBoundsMargin = v end)
addSliderRow(AutoPage, "Зона короткого удара", 8, 28, State.DemonCutDist, function(v) State.DemonCutDist = v end)
addSliderRow(AutoPage, "Дальность паса", 8, 22, State.SetTriggerRange, function(v) State.SetTriggerRange = v end)
addSliderRow(AutoPage, "Дальность удара", 8, 28, State.HitRange, function(v) State.HitRange = v end)
court.showW=addSliderRow(AutoPage, "Ширина поля", 30, 100, State.FieldWidth, function(v) State.FieldWidth = v;court.manual=State.CourtLocked;court.mode="Настройка" end)
court.showL=addSliderRow(AutoPage, "Длина поля", 50, 160, State.FieldLength, function(v) State.FieldLength = v;court.manual=State.CourtLocked;court.mode="Настройка" end)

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
do
    local colors={green=Color3.fromRGB(46,233,165),red=Color3.fromRGB(255,73,92),gold=Color3.fromRGB(255,200,75)}
    local holder=trackInst(Instance.new("Folder"))
    holder.Name="CourtGuide23";holder.Parent=workspace
    local panel=Instance.new("Frame")
    panel.Size=UDim2.new(.94,0,0,91)
    panel.AnchorPoint=Vector2.new(.5,0)
    panel.Position=UDim2.new(.5,0,0,6)
    panel.BackgroundColor3=Color3.fromRGB(15,26,45)
    panel.Visible=false;panel.ZIndex=30;panel.Active=true;panel.Parent=ScreenGui
    addCorner(panel,14)
    local limit=Instance.new("UISizeConstraint");limit.MaxSize=Vector2.new(640,100);limit.Parent=panel
    local hint=Instance.new("TextLabel")
    hint.Size=UDim2.new(1,-12,0,45);hint.Position=UDim2.fromOffset(6,0)
    hint.BackgroundTransparency=1;hint.TextWrapped=true;hint.TextColor3=Color3.new(1,1,1)
    hint.Font=Enum.Font.GothamBold;hint.TextSize=13;hint.ZIndex=31;hint.Parent=panel
    local row=Instance.new("Frame")
    row.Size=UDim2.new(1,-6,0,42);row.BackgroundTransparency=1;row.LayoutOrder=-2;row.Parent=AutoPage
    local function button(parent,i,n,ru,en,color)
        local b=Instance.new("TextButton")
        b.Size=UDim2.new(1/n,-6,0,38);b.Position=UDim2.new((i-1)/n,3,0,parent==panel and 46 or 1)
        b.BackgroundColor3=color;b.Font=Enum.Font.GothamBold;b.TextSize=12;b.TextWrapped=true
        b.TextColor3=Color3.fromRGB(10,21,36);b.ZIndex=32;b.Parent=parent;addCorner(b,9)
        cfg.bind(b,ru,en)
        return b
    end
    local language=button(row,1,3,"Язык • RU → EN","Language • EN → RU",Color3.fromRGB(154,183,255))
    local start=button(row,2,3,"Разметить поле","Mark court",colors.gold)
    local save=button(row,3,3,"Сохранить настройки","Save settings",colors.green)
    local undo=button(panel,1,3,"Назад","Undo",colors.gold)
    local cancel=button(panel,2,3,"Отмена","Cancel",Color3.fromRGB(255,147,157))
    local commit=button(panel,3,3,"Сохранить и скрыть","Save & hide",colors.green)
    local toast=Instance.new("TextLabel")
    toast.Size=UDim2.fromOffset(270,36);toast.AnchorPoint=Vector2.new(.5,0);toast.Position=UDim2.new(.5,0,0,8)
    toast.BackgroundColor3=Color3.fromRGB(16,35,51);toast.TextColor3=colors.green
    toast.Font=Enum.Font.GothamBold;toast.TextSize=14;toast.Visible=false;toast.ZIndex=50;toast.Parent=ScreenGui;addCorner(toast,10)
    local function notify(msg)
        toast.Text=msg;toast.Visible=true;cfg.epoch=(cfg.epoch or 0)+1
        local stamp=cfg.epoch
        task.delay(2,function() if toast.Parent and cfg.epoch==stamp then toast.Visible=false end end)
    end
    language.Activated:Connect(function()
        cfg.lang=tr("en","ru")
        cfg.translate();court.refresh=0
        notify(cfg.save())
    end)
    save.Activated:Connect(function() notify(cfg.save()) end)
    local points,preview={},nil
    local function bar(a,b,width,color,alpha)
        local d=(b-a).Magnitude
        if d<.01 then return end
        local part=Instance.new("Part")
        part.Anchored=true;part.CanCollide=false;part.CanTouch=false;part.CanQuery=false;part.CastShadow=false
        part.Material=Enum.Material.Neon;part.Color=color;part.Transparency=alpha or .08
        part.Size=Vector3.new(width,.09,d)
        part.CFrame=CFrame.lookAt((a+b)*.5+Vector3.new(0,.12,0),b+Vector3.new(0,.12,0))
        part.Parent=holder
    end
    local function redraw()
        holder:ClearAllChildren()
        preview=nil
        local a,b,c=points[1],points[2],points[3]
        if c then preview=cfg.geometry(a,b,c) end
        commit.Visible=preview~=nil
        undo.Visible=a~=nil
        if not a then hint.Text=tr("1/3  Нажми на первый угол задней линии","1/3  Tap one baseline corner")
        elseif not b then hint.Text=tr("2/3  Теперь другой угол этой же задней линии","2/3  Tap the other end of the same baseline")
        elseif not c then hint.Text=tr("3/3  Нажми на угол дальней задней линии","3/3  Tap a corner on the opposite baseline")
        elseif not preview then hint.Text=tr("Точки слишком близко или далеко. Нажми «Назад»","Invalid spacing. Tap Undo.")
        else
            local f=preview.normal
            local r=Vector3.new(-f.Z,0,f.X)
            local p=preview.center
            local x,z=r*(preview.w*.5),f*(preview.l*.5)
            bar(p-z,p+z,preview.w,colors.green,.86)
            for _,sign in ipairs({1,-1}) do
                local endline=p+z*sign
                local sideline=p+x*sign
                bar(endline-x,endline+x,.35,colors.green)
                bar(sideline-z,sideline+z,.35,colors.green)
                local away=endline+f*sign*1.25
                local outside=sideline+r*sign*1.25
                bar(away-x,away+x,2.1,colors.red,.35)
                bar(outside-z,outside+z,2.1,colors.red,.35)
            end
            bar(p-x,p+x,.2,colors.gold)
            hint.Text=string.format(tr("%.1f × %.1f  •  Зелёное — поле, красное — аут","%.1f × %.1f  •  Green = IN, red = OUT"),preview.w,preview.l)
        end
        if a and not preview then
            local dx=Vector3.new(.45,0,0)
            bar(a-dx,a+dx,1,colors.gold)
            if b then bar(a,b,.32,colors.green);bar(b-dx,b+dx,1,colors.gold) end
        end
    end
    local function finish(saved)
        holder:ClearAllChildren();panel.Visible=false;cfg.edit=false
        FloatingToggle.Visible=true;QuickBar.Visible=State.QuickButtonsEnabled
        if not saved then setMenuVisible(true) end
    end
    start.Activated:Connect(function()
        cfg.edit=true;points={};lock.release();clearPaths();toast.Visible=false
        setMenuVisible(false);FloatingToggle.Visible=false;QuickBar.Visible=false
        panel.Visible=true;redraw()
    end)
    undo.Activated:Connect(function()if #points>0 then table.remove(points);redraw() end end)
    cancel.Activated:Connect(function()finish(false)end)
    commit.Activated:Connect(function()
        if not preview then return end
        cfg.apply(preview)
        finish(true)
        notify(cfg.save())
    end)
    local function mark(x,y)
        if not cfg.edit or #points>=3 then return end
        local top=panel.AbsolutePosition
        if x>=top.X and x<=top.X+panel.AbsoluteSize.X and y<=top.Y+panel.AbsoluteSize.Y then return end
        local cam=workspace.CurrentCamera
        if not cam then return end
        local ray=cam:ScreenPointToRay(x,y)
        local p
        if #points==0 then
            local param=RaycastParams.new()
            param.FilterType=Enum.RaycastFilterType.Exclude
            local ignore={holder}
            for _,pl in ipairs(Players:GetPlayers()) do if pl.Character then table.insert(ignore,pl.Character) end end
            param.FilterDescendantsInstances=ignore
            local hit=workspace:Raycast(ray.Origin,ray.Direction*1200,param)
            if not hit or hit.Normal.Y<.75 then hint.Text=tr("Нажми на пол у угла","Tap the floor at a corner");return end
            p=hit.Position
        else
            if ray.Direction.Y>=-.001 then return end
            local t=(points[1].Y-ray.Origin.Y)/ray.Direction.Y
            if t<=0 or t>1200 then return end
            p=ray.Origin+ray.Direction*t
            if #points==1 and ((p-points[1]).Magnitude<5.9999 or (p-points[1]).Magnitude>400.0001) then
                hint.Text=tr("Укажи другой конец задней линии","Choose the far end of this baseline");return
            end
        end
        table.insert(points,p);redraw()
    end
    trackConn(UserInputService.InputBegan:Connect(function(input,used)
        if not used and input.UserInputType==Enum.UserInputType.MouseButton1 then mark(input.Position.X,input.Position.Y) end
    end))
    trackConn(UserInputService.TouchTap:Connect(function(list,used)
        if not used and #list==1 then mark(list[1].X,list[1].Y) end
    end))
end

---------------------------------------------------------------------
-- Ultra-Light RenderStepped Loop (Zero-GC, Welded Hitbox, Zero-360° Yaw)
---------------------------------------------------------------------
local lastJumpTime = 0
local lastHudClock = 0
local lastTargetClock = 0

local lockedCornerTarget = nil

local wasAirborne = false

trackConn(RunService.Heartbeat:Connect(function(dt)
    if cfg.edit then
        if ground.turned and ground.turned.Parent then ground.turned.AutoRotate=true end
        ground.turned=nil;ground.since=nil;lockedCornerTarget=nil;wasAirborne=false;camAim.dir=nil
        return
    end
    if not (State.AutoCornerEnabled or State.AutoSetEnabled or State.AutoJumpEnabled or State.LandingRingEnabled or State.CustomSpeedEnabled or State.CustomJumpEnabled or MainFrame.Visible or lock.active or paths.plan.shown or paths.flight.shown or ground.turned or AimLineAdorn.Visible or TargetSpotAdorn.Visible or LandingRingAdorn.Visible) then
        ground.since=nil; camAim.dir=nil; return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root or not hum or hum.Health<=0 then
        clearPaths();lock.release();lockedCornerTarget=nil;wasAirborne=false;camAim.dir=nil;camAim.spike.jump=false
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
    if State.CourtLocked and not court.manual and ((court.ref and not court.ref:IsDescendantOf(workspace)) or not within(root.Position)) then
        State.CourtLocked=false
        court.manual=false
        court.mode="Поиск"
        lockedCornerTarget=nil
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
        if court.axis then court.axis.Text=tr("Ось сетки: ","Net axis: ")..State.SplitAxis end
        if cfg.modeBtn then cfg.modeBtn.Text=tr("Режим: ","Mode: ")..cfg.text(State.CornerMode) end
        local area=State.CourtLocked and string.format("%s  %.1f × %.1f",cfg.text(court.mode),State.FieldWidth,State.FieldLength) or tr("Нет разметки","No court")
        dash.Text=string.format(tr("%s   •   Глубина %.0f%%   /   Ширина %.0f%%\n%s   •   Отступ %d   •   Пас: %s","%s   •   Depth %.0f%%   /   Width %.0f%%\n%s   •   Margin %d   •   Set: %s"),name,100*d,100*w,area,State.InBoundsMargin,not State.AutoSetEnabled and tr("выкл","off") or (ready and tr("готов","ready") or tr("пауза","paused")))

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
            StatusTxt.Text=string.format("%d st/s",math.floor(closestBall.AssemblyLinearVelocity.Magnitude))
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
            StatusTxt.Text = tr("● Нет мяча","● No ball")
        end
    end

    -- Auto Corner (auto ShiftLock on jump-spike, camera aim to enemy corner) + Clean Mobile Auto Set.
    local humState = hum:GetState()
    local isAirborne = (humState == Enum.HumanoidStateType.Jumping or humState == Enum.HumanoidStateType.Freefall)
    local inSpikeWindow = isAirborne and closestBall ~= nil and closestBallDist <= State.HitRange
    local preSpikeWindow = isAirborne and closestBall ~= nil and closestBallDist <= (State.HitRange + 14)
    if not inSpikeWindow and isAirborne and closestBall then
        local relative = closestBall.Position - root.Position
        local velocity = closestBall.AssemblyLinearVelocity - root.AssemblyLinearVelocity
        local lead = math.clamp(-relative:Dot(velocity) / math.max(velocity:Dot(velocity), 0.01), 0, 0.14)
        local predDist = (relative + velocity * lead).Magnitude
        inSpikeWindow = predDist <= State.HitRange
        if not preSpikeWindow then preSpikeWindow = predDist <= (State.HitRange + 14) end
    end
    local alignedThisFrame = false
    local camAimed = false

    -- Auto Set: strictly grounded (never while jumping), presses mobile Set button once when ball approaches.
    local setting = false
    if State.AutoSetEnabled and ready and not isAirborne and closestBall and not MainFrame.Visible then
        local rel = closestBall.Position - root.Position
        local vel = closestBall.AssemblyLinearVelocity - root.AssemblyLinearVelocity
        local leadT = math.clamp(-rel:Dot(vel) / math.max(vel:Dot(vel), 0.01), 0, 0.10)
        local predDist = (rel + vel * leadT).Magnitude
        local inSetRange = (closestBallDist <= State.SetTriggerRange) or (predDist <= State.SetTriggerRange)
        local vy = closestBall.AssemblyLinearVelocity.Y
        local reachable = inSetRange and rel.Y > -3.5 and rel.Y < 13.5 and (vy < 6 or closestBallDist <= State.SetTriggerRange * 0.85)
        if inSetRange then
            setting = true
        end
        if reachable and not SetLatch.HasSetThisFlight and (now - SetLatch.LastSetClock) > 0.35 then
            SetLatch.LastSetClock = now
            SetLatch.HasSetThisFlight = triggerSetActionOnce(hum, root)
        end
    end

    local corner = State.AutoCornerEnabled and State.CourtLocked and not setting
    if court.lastRevision ~= court.revision or court.lastMode ~= State.CornerMode then
        court.lastRevision = court.revision; court.lastMode = State.CornerMode
        lockedCornerTarget = nil
    end
    if not corner or not State.AimLineEnabled then drawPath(paths.plan) end

    -- Auto ShiftLock engages as soon as you jump near the ball and holds cleanly until landing.
    if corner and (inSpikeWindow or preSpikeWindow) then
        camAim.spike.untilT = now + 0.22
        camAim.spike.jump = true
    end
    if not isAirborne and now > camAim.spike.untilT then
        camAim.spike.jump = false
    end
    local aimingSpike = corner and (inSpikeWindow or preSpikeWindow or camAim.spike.jump) and not MainFrame.Visible
    setShiftLockActive(aimingSpike)

    if corner then
        if not lockedCornerTarget or (isAirborne and not wasAirborne) or (not isAirborne and now - lastTargetClock >= 0.2) then
            lockedCornerTarget = computeEnemyTarget(root.Position)
            lastTargetClock = now
        end
        wasAirborne = isAirborne
        local targetPos = lockedCornerTarget

        AimLineAdorn.Visible = false
        TargetSpotAdorn.Visible = State.AimLineEnabled
        if State.AimLineEnabled then
            local from = (inSpikeWindow and closestBall) and closestBall.Position or (root.Position + Vector3.new(0, 3.8, 0))
            local target = Vector3.new(targetPos.X, State.FloorY + 0.08, targetPos.Z)
            local camera = workspace.CurrentCamera
            local facing = camera and camera.CFrame.LookVector or root.CFrame.LookVector
            local flat = Vector3.new(facing.X, 0, facing.Z)
            local offset = target - from
            local desired = Vector3.new(offset.X, 0, offset.Z)
            local aligned = flat.Magnitude > 0.01 and desired.Magnitude > 0.01 and flat.Unit:Dot(desired.Unit) >= math.cos(math.rad(6))
            local tint = aligned and Color3.fromRGB(66, 255, 158) or paths.gold
            TargetSpotAdorn.Color3 = tint
            TargetSpotAdorn.CFrame = CFrame.new(target) * CFrame.Angles(math.rad(90), 0, 0)
            drawPath(paths.plan, from, target, math.clamp((target - from).Magnitude * 0.09, 1, 7), tint)
        end

        if aimingSpike and targetPos then
            -- Aim from the ball's horizontal position when close so the launch vector lands directly in the corner.
            local aimOrigin = (closestBall and closestBallDist <= 22) and closestBall.Position or root.Position
            local flatDir = Vector3.new(targetPos.X - aimOrigin.X, 0, targetPos.Z - aimOrigin.Z)
            if flatDir.Magnitude > 0.5 then
                if State.AutoLock then
                    -- Optional ShiftLock camera aim (only when user enables Авто Shift Lock).
                    local _, viaCam = camAim.aim(hum, root, flatDir.Unit, dt, State.SmoothAimGuard and 18 or 30, true)
                    if viaCam then camAimed = true else alignedThisFrame = true end
                elseif State.AutoTiltEnabled then
                    -- Default (like showcase video): steady camera, tilt/turn ONLY the character toward the corner.
                    local _, viaCam = camAim.aim(hum, root, flatDir.Unit, dt, State.SmoothAimGuard and 20 or 32, false)
                    if viaCam then camAimed = true else alignedThisFrame = true end
                end
            end
        end

    elseif State.AutoSetEnabled and ready then
        if TargetSpotAdorn.Visible then TargetSpotAdorn.Visible = false end
        if State.AimLineEnabled then
            if camAim.set.ball ~= closestBall or not camAim.set.target or now - camAim.set.t >= 0.3 then
                camAim.set.ball = closestBall
                camAim.set.t = now
                camAim.set.target = camAim.findSetTarget(root.Position)
            end
            local targetPos = camAim.set.target or (root.Position + root.CFrame.LookVector * 12)
            local flat = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
            local dir = (flat.Magnitude > 0.5) and flat.Unit or root.CFrame.LookVector
            AimLineAdorn.Visible = true
            AimLineAdorn.Color3 = Color3.fromRGB(0, 185, 255)
            AimLineAdorn.Length = 15
            AimLineAdorn.CFrame = CFrame.lookAt(root.Position + Vector3.new(0, 1.4, 0), root.Position + Vector3.new(0, 1.4, 0) + dir)
        elseif AimLineAdorn.Visible then
            AimLineAdorn.Visible = false
        end
    else
        if AimLineAdorn.Visible then AimLineAdorn.Visible = false end
        if TargetSpotAdorn.Visible then TargetSpotAdorn.Visible = false end
    end

    if not camAimed then camAim.dir = nil end
    if not alignedThisFrame and ground.turned == hum then
        hum.AutoRotate = true
        ground.turned = nil
    end
    if not State.AutoCornerEnabled or not State.CourtLocked or setting then
        wasAirborne = false; lockedCornerTarget = nil
    end

end))

trackConn(UserInputService.InputBegan:Connect(function(input, gp)
    if gp or cfg.edit then return end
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

if State.PlayerEspEnabled then refreshPlayerEsp() end
if State.HitboxEnabled then syncBallHitboxesNow() end
switchTab("Удары")

