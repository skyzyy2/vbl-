-- VBL NEXUS v3.7 | 3D Neon Court Strips • Real Ball Hitbox • Bulletproof Auto Set • 0ms Jump-Lock Corners
-- Zero-lag event-driven ball tracker, steady-camera corner tilt, reliable mobile HUD triggers.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local VirtualInputManager = pcall(function() return game:GetService("VirtualInputManager") end)
    and game:GetService("VirtualInputManager") or nil

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local env = (getgenv and getgenv()) or _G
if env.__VBLHubCleanup then
    pcall(env.__VBLHubCleanup)
end

local UI_NAME = "VBLNexusV3"
local guiParent = (pcall(function() return game:GetService("CoreGui") end) and game:GetService("CoreGui")) or PlayerGui
for _, old in ipairs({
    "VisualCatalogUI", "VBLVisualCatalogUI", "VBLHubV20", "VBLHubV21", "VBLHubV22",
    "VBLHubV23", "VBLHubV24", "VBLHubV25", "VBLHubV26", "VBLHubV27", UI_NAME
}) do
    for _, parent in ipairs({ guiParent, PlayerGui }) do
        local inst = parent and parent:FindFirstChild(old)
        if inst then pcall(function() inst:Destroy() end) end
    end
end

local Connections = {}
local Threads = {}
local Spawned = {}
local function trackConn(c) table.insert(Connections, c); return c end
local function trackInst(i) table.insert(Spawned, i); return i end
local function trimLower(s) return string.lower((tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))) end

local CONFIG_FILE = "VBLNexus_Config.json"
local saveTimerPending = false

---------------------------------------------------------------------
-- Central State
---------------------------------------------------------------------
local State = {
    -- Core Gameplay Assists
    AutoCorner = true,
    AutoTilt = true,
    TiltMode = "Авто",           -- Авто | В угол A/D | Вниз S | Вглубь W
    AutoShiftLock = false,       -- OFF by default: keeps camera steady like showcase video
    CornerMode = "Pixel Mix",    -- Pixel Mix | Pixel Corner | Auto Smart | Demon Cut | Line Shot | Cross Cut | Left | Right
    DemonCutNearNet = true,
    HitRange = 18,
    InBoundsMargin = 5,
    PixelMargin = 2.4,
    SmoothTurn = false,          -- OFF = instant crisp snap on jump-spike; ON = smooth fast turn

    -- Auto Set (Grounded only, Mobile SET button / Calibrated Tap / PC RMB / E / Q)
    AutoSet = false,
    SetRange = 11,
    SetInputMode = "Авто (Кнопка)", -- Авто (Кнопка) | ПКМ (RMB) | Клавиша E | Клавиша Q

    -- Visuals & ESP
    AimGuide = true,
    ShowCourtBox = true,
    LandingRing = true,
    PlayerESP = false,
    QuickBar = true,
    BallGlow = false,
    BallSphere = false,
    BallSphereSize = 14,
    BallSphereTrans = 0.86,
    SavedSetX = nil,
    SavedSetY = nil,
    SavedSetRawX = nil,
    SavedSetRawY = nil,

    -- Movement & Misc
    AutoJump = false,
    CustomSpeed = false,
    WalkSpeed = 24,
    CustomJump = false,
    JumpPower = 60,
    LowGFX = false,

    -- Court Geometry
    CourtLocked = false,
    CourtSource = "Поиск...",
    FieldCenter = Vector3.zero,
    FieldNormal = Vector3.new(0, 0, 1),
    FieldWidth = 46,
    FieldLength = 88,
    FloorY = 0,

    -- Selected Game/Avatar Visuals
    SelectedScoreFX = nil,
    SelectedBallSkin = nil,
    Headless = false,
    KorbloxR = false,
    KorbloxL = false,
    Halo = false,
    SelectedHat = nil,      -- "Valkyrie" | "VioletValk" | "Dominus" | nil
    SelectedFaceId = nil,   -- number | nil
    SelectedShirtId = nil,  -- number | nil
    SelectedPantsId = nil,  -- number | nil
    SelectedSkinColor = nil,-- Color3 | nil
    CustomAccessoryIds = {},

    -- Keybinds (PC)
    ToggleKey = Enum.KeyCode.RightShift,
    CornerKey = Enum.KeyCode.G,
    SetKey = Enum.KeyCode.F,
}

local Runtime = {
    MenuOpen = true,
    ActiveBalls = {},
    PlayerRoots = {},
    ActiveVisuals = { Avatar = {}, Ball = {} },
    OrigAvatar = {},
    ScoreTemplates = {},
    BallTemplates = {},
    BundleTemplates = {},
    LastScoreClock = 0,
    LastJumpClock = 0,
    LastCourtScan = 0,
    LastBallScan = 0,
    LastHudUpdate = 0,
    ManualCourt = false,
    NetRef = nil,
    -- Aim & Ground latches
    AimDir = nil,
    TiltDir = nil,
    UseCamAim = false,
    TurnedHum = nil,
    WasAirborne = false,
    LockedCorner = nil,
    LockedCornerName = "",
    LastCornerSide = -1,
    MixIndex = 0,
    CourtFlashUntil = 0,
    MarkP1 = nil,
    MarkP2 = nil,
    MarkP3 = nil,
    LastLandingOut = nil,
    SpikeHoldUntil = 0,
    JumpBlockUntil = 0,
    GroundSince = nil,
    GroundHum = nil,
    SetBall = nil,
    HasSetFlight = false,
    LastSetClock = 0,
    ShiftLockActive = false,
    ShiftLockBtn = nil,
    ShiftLockSent = false,
    ShiftLockForcedUGS = false,
    ShiftLockRetry = 0,
    CachedSetBtn = nil,
    CachedLockBtn = nil,
    CapturingSetTap = false,
    WindowFocused = true,
    UIRefreshers = {},
}

---------------------------------------------------------------------
-- Config Save & Auto-Load (Persists All Settings, Skin & Placed Court + Markers!)
---------------------------------------------------------------------
local SAVE_KEYS = {
    "AutoCorner", "AutoTilt", "TiltMode", "AutoShiftLock", "CornerMode",
    "DemonCutNearNet", "HitRange", "InBoundsMargin", "PixelMargin", "SmoothTurn",
    "AutoSet", "SetRange", "SetInputMode", "AimGuide", "ShowCourtBox", "LandingRing",
    "PlayerESP", "QuickBar", "BallGlow", "BallSphere", "BallSphereSize", "BallSphereTrans",
    "SavedSetX", "SavedSetY", "SavedSetRawX", "SavedSetRawY",
    "AutoJump", "CustomSpeed", "WalkSpeed",
    "CustomJump", "JumpPower", "Headless", "KorbloxR", "KorbloxL", "Halo",
    "SelectedHat", "SelectedFaceId", "SelectedShirtId", "SelectedPantsId",
    "FieldWidth", "FieldLength", "FloorY",
}

local function vecToTable(v)
    return v and { v.X, v.Y, v.Z } or nil
end
local function tableToVec(t)
    return (type(t) == "table" and #t == 3) and Vector3.new(t[1], t[2], t[3]) or nil
end

local function saveConfigNow()
    if type(writefile) ~= "function" then return false end
    local payload = {}
    for _, k in ipairs(SAVE_KEYS) do
        payload[k] = State[k]
    end
    payload.ManualCourt = Runtime.ManualCourt
    payload.CourtLocked = State.CourtLocked
    if State.CourtLocked then
        payload.FieldCenter = vecToTable(State.FieldCenter)
        payload.FieldNormal = vecToTable(State.FieldNormal)
    end
    payload.MarkP1 = vecToTable(Runtime.MarkP1)
    payload.MarkP2 = vecToTable(Runtime.MarkP2)
    payload.MarkP3 = vecToTable(Runtime.MarkP3)
    if State.SelectedSkinColor then
        payload.SkinRGB = { State.SelectedSkinColor.R, State.SelectedSkinColor.G, State.SelectedSkinColor.B }
    end
    payload.CustomAccessoryIds = State.CustomAccessoryIds
    local ok, encoded = pcall(function() return HttpService:JSONEncode(payload) end)
    if ok and encoded then
        return pcall(writefile, CONFIG_FILE, encoded)
    end
    return false
end

local function scheduleSaveConfig()
    if saveTimerPending or type(writefile) ~= "function" then return end
    saveTimerPending = true
    task.delay(0.35, function()
        saveTimerPending = false
        saveConfigNow()
    end)
end

local function loadConfigNow()
    if type(readfile) ~= "function" then return false end
    if type(isfile) == "function" then
        local okE, exists = pcall(isfile, CONFIG_FILE)
        if not okE or not exists then return false end
    end
    local okR, raw = pcall(readfile, CONFIG_FILE)
    if not okR or type(raw) ~= "string" or raw == "" then return false end
    local okD, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not okD or type(data) ~= "table" then return false end
    for _, k in ipairs(SAVE_KEYS) do
        if data[k] ~= nil then State[k] = data[k] end
    end
    if type(data.SkinRGB) == "table" and #data.SkinRGB == 3 then
        State.SelectedSkinColor = Color3.new(data.SkinRGB[1], data.SkinRGB[2], data.SkinRGB[3])
    end
    if type(data.CustomAccessoryIds) == "table" then
        State.CustomAccessoryIds = data.CustomAccessoryIds
    end
    Runtime.MarkP1 = tableToVec(data.MarkP1)
    Runtime.MarkP2 = tableToVec(data.MarkP2)
    Runtime.MarkP3 = tableToVec(data.MarkP3)
    local fc = tableToVec(data.FieldCenter)
    local fn = tableToVec(data.FieldNormal)
    if (data.ManualCourt or data.CourtLocked) and fc and fn then
        State.FieldCenter = fc
        local n = Vector3.new(fn.X, 0, fn.Z)
        if n.Magnitude > 0.05 then State.FieldNormal = n.Unit end
        Runtime.ManualCourt = true
        State.CourtLocked = true
        State.CourtSource = "Сохранённое поле ✓"
    end
    return true
end
loadConfigNow()

---------------------------------------------------------------------
-- Cleanup Handler
---------------------------------------------------------------------
local function restorePlayerESP()
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character then
            local hl = plr.Character:FindFirstChild("VBLNexusESP")
            if hl then pcall(function() hl:Destroy() end) end
        end
    end
end

local function releaseShiftLock()
    if not Runtime.ShiftLockActive then return end
    Runtime.ShiftLockActive = false
    if Runtime.ShiftLockForcedUGS then
        pcall(function()
            UserSettings():GetService("UserGameSettings").RotationType = Enum.RotationType.MovementRelative
        end)
    end
    Runtime.ShiftLockBtn = nil
    Runtime.ShiftLockSent = false
    Runtime.ShiftLockForcedUGS = false
end

env.__VBLHubCleanup = function()
    pcall(function() RunService:UnbindFromRenderStep("VBLNexusAim") end)
    pcall(function() RunService:UnbindFromRenderStep("VBLNexusTilt") end)
    for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
    for _, th in ipairs(Threads) do pcall(function() task.cancel(th) end) end
    for _, inst in ipairs(Spawned) do pcall(function() if inst and inst.Parent then inst:Destroy() end end) end
    restorePlayerESP()
    releaseShiftLock()
    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if hum then
        if Runtime.TurnedHum == hum then hum.AutoRotate = true end
        if State.CustomSpeed then hum.WalkSpeed = 16 end
        if State.CustomJump then hum.JumpPower = 50 end
    end
end

---------------------------------------------------------------------
-- Event-Driven Ball Tracker (Top-level + Balls folders + fallback)
---------------------------------------------------------------------
local function isBallObject(obj)
    if not obj or not obj.Parent then return false end
    if obj:IsA("Model") then
        if Players:GetPlayerFromCharacter(obj) then return false end
        local n = trimLower(obj.Name)
        return string.find(n, "client_ball", 1, true) ~= nil
            or string.find(n, "ball", 1, true) ~= nil
            or string.find(n, "volley", 1, true) ~= nil
    elseif obj:IsA("BasePart") and string.sub(obj.Name, 1, 3) ~= "VBL" then
        local n = trimLower(obj.Name)
        return string.find(n, "client_ball", 1, true) ~= nil
            or n == "ball" or n == "volleyball"
    end
    return false
end

local function getBallPart(obj)
    if obj:IsA("BasePart") then return obj end
    if obj:IsA("Model") then
        return obj.PrimaryPart or obj:FindFirstChild("Ball", true) or obj:FindFirstChildWhichIsA("BasePart", true)
    end
    return nil
end

local applyBallVisuals
local playScoreFXAt

local function registerBall(obj)
    if not isBallObject(obj) or Runtime.ActiveBalls[obj] then return end
    task.delay(0.03, function()
        if not obj or not obj.Parent then return end
        local part = getBallPart(obj)
        if part then
            Runtime.ActiveBalls[obj] = part
            Runtime.SetBall = part
            Runtime.HasSetFlight = false
            if applyBallVisuals then applyBallVisuals(part) end
        end
    end)
end

local function unregisterBall(obj)
    local part = Runtime.ActiveBalls[obj]
    if part then
        if playScoreFXAt and State.SelectedScoreFX then
            local now = os.clock()
            if (now - Runtime.LastScoreClock) >= 1.2 then
                Runtime.LastScoreClock = now
                pcall(playScoreFXAt, part.Position)
            end
        end
        if Runtime.SetBall == part then
            Runtime.SetBall = nil
            Runtime.HasSetFlight = false
        end
        Runtime.ActiveBalls[obj] = nil
    end
end

local function watchBallContainer(container)
    for _, ch in ipairs(container:GetChildren()) do
        registerBall(ch)
    end
    trackConn(container.ChildAdded:Connect(registerBall))
    trackConn(container.ChildRemoved:Connect(unregisterBall))
end

watchBallContainer(workspace)
for _, ch in ipairs(workspace:GetChildren()) do
    if ch:IsA("Folder") then
        local n = trimLower(ch.Name)
        if string.find(n, "ball", 1, true) or n == "game" or n == "active" then
            watchBallContainer(ch)
        end
    end
end

local function getClosestBall(origin)
    local best, bestDist = nil, math.huge
    local count = 0
    for obj, part in pairs(Runtime.ActiveBalls) do
        if obj and obj.Parent and part and part.Parent then
            count += 1
            local d = (part.Position - origin).Magnitude
            if d < bestDist then
                bestDist = d
                best = part
            end
        else
            Runtime.ActiveBalls[obj] = nil
        end
    end
    -- Lightweight fallback if no ball is cached yet (throttled to every 0.5s)
    if count == 0 and (os.clock() - Runtime.LastBallScan) >= 0.5 then
        Runtime.LastBallScan = os.clock()
        for _, ch in ipairs(workspace:GetChildren()) do
            if isBallObject(ch) then registerBall(ch) end
        end
    end
    return best, bestDist
end

---------------------------------------------------------------------
-- Player Root Cache & Green Highlight ESP
---------------------------------------------------------------------
local function syncOnePlayerESP(plr)
    if plr == LocalPlayer or not plr.Character then return end
    local hl = plr.Character:FindFirstChild("VBLNexusESP")
    if State.PlayerESP then
        if not hl then
            hl = Instance.new("Highlight")
            hl.Name = "VBLNexusESP"
            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            hl.Parent = plr.Character
        end
        hl.FillColor = Color3.fromRGB(35, 255, 145)
        hl.OutlineColor = Color3.fromRGB(160, 255, 205)
        hl.FillTransparency = 0.65
        hl.OutlineTransparency = 0.1
    elseif hl then
        hl:Destroy()
    end
end

local function refreshAllPlayerESP()
    for _, plr in ipairs(Players:GetPlayers()) do
        syncOnePlayerESP(plr)
    end
end

local function trackPlayer(plr)
    if plr == LocalPlayer then return end
    local function onChar(char)
        Runtime.PlayerRoots[plr] = char and char:WaitForChild("HumanoidRootPart", 3) or nil
        if State.PlayerESP then task.defer(function() syncOnePlayerESP(plr) end) end
    end
    if plr.Character then onChar(plr.Character) end
    trackConn(plr.CharacterAdded:Connect(onChar))
    trackConn(plr.CharacterRemoving:Connect(function() Runtime.PlayerRoots[plr] = nil end))
end
for _, p in ipairs(Players:GetPlayers()) do trackPlayer(p) end
trackConn(Players.PlayerAdded:Connect(trackPlayer))
trackConn(Players.PlayerRemoving:Connect(function(p) Runtime.PlayerRoots[p] = nil end))

---------------------------------------------------------------------
-- Mobile HUD Button Discovery & Reliable Activation
---------------------------------------------------------------------
local function isGuiVisible(obj)
    if not obj or not obj.Parent then return false end
    if obj:IsA("GuiObject") then
        local sz = obj.AbsoluteSize
        if sz.X <= 4 or sz.Y <= 4 then return false end
    end
    local cur = obj
    while cur and cur ~= PlayerGui do
        if cur:IsA("ScreenGui") then
            return cur.Enabled and cur.Name ~= UI_NAME
        elseif cur:IsA("GuiObject") then
            if not cur.Visible then return false end
        end
        cur = cur.Parent
    end
    return false
end

local function findHudButton(keywords, excludes)
    local bestBtn, bestScore = nil, 0
    for _, gui in ipairs(PlayerGui:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Name ~= UI_NAME and gui.Enabled then
            local gn = trimLower(gui.Name)
            local bonus = (string.find(gn, "mobile", 1, true) or string.find(gn, "touch", 1, true)
                or string.find(gn, "control", 1, true) or string.find(gn, "hud", 1, true)
                or string.find(gn, "action", 1, true) or string.find(gn, "game", 1, true)) and 3 or 0
            for _, d in ipairs(gui:GetDescendants()) do
                if isGuiVisible(d) then
                    -- Match GuiButtons directly OR TextLabels inside clickable mobile HUD Frames/ImageLabels!
                    local targetObj = nil
                    local txt = ""
                    if d:IsA("GuiButton") then
                        targetObj = d
                        txt = d:IsA("TextButton") and trimLower(d.Text) or ""
                        if txt == "" then
                            local lbl = d:FindFirstChildWhichIsA("TextLabel", true)
                            if lbl and trimLower(lbl.Text) ~= "" then txt = trimLower(lbl.Text) end
                        end
                        if txt == "" and d.Parent and d.Parent:IsA("GuiObject") then
                            for _, sib in ipairs(d.Parent:GetChildren()) do
                                if sib:IsA("TextLabel") and sib.Visible and trimLower(sib.Text) ~= "" then
                                    txt = trimLower(sib.Text); break
                                end
                            end
                        end
                    elseif d:IsA("TextLabel") and trimLower(d.Text) ~= "" then
                        txt = trimLower(d.Text)
                        -- Prefer an ancestor/sibling GuiButton if one exists, otherwise the parent Frame/ImageLabel!
                        local ancBtn = d:FindFirstAncestorWhichIsA("GuiButton")
                        if ancBtn and isGuiVisible(ancBtn) then
                            targetObj = ancBtn
                        elseif d.Parent and d.Parent:IsA("GuiObject") then
                            local sibBtn = d.Parent:FindFirstChildWhichIsA("GuiButton")
                            targetObj = (sibBtn and isGuiVisible(sibBtn)) and sibBtn or d.Parent
                        end
                    end

                    if targetObj and isGuiVisible(targetObj) then
                        local bn = trimLower(targetObj.Name)
                        local pn = targetObj.Parent and trimLower(targetObj.Parent.Name) or ""
                        local gpn = (targetObj.Parent and targetObj.Parent.Parent) and trimLower(targetObj.Parent.Parent.Name) or ""
                        local bad = false
                        for _, ex in ipairs(excludes) do
                            if string.find(bn, ex, 1, true) or string.find(pn, ex, 1, true) or string.find(gpn, ex, 1, true) or string.find(txt, ex, 1, true) then
                                bad = true; break
                            end
                        end
                        if not bad then
                            local cam = workspace.CurrentCamera
                            local vpY = cam and cam.ViewportSize.Y or 600
                            local bottomBonus = (targetObj.AbsolutePosition.Y > vpY * 0.45) and 4 or 0
                            local btnBonus = targetObj:IsA("GuiButton") and 2 or 0
                            local score = 0
                            for _, kw in ipairs(keywords) do
                                if txt == kw or bn == kw then
                                    score = math.max(score, 14 + bonus + btnBonus + bottomBonus)
                                elseif pn == kw or gpn == kw then
                                    score = math.max(score, 9 + bonus + btnBonus + bottomBonus)
                                elseif string.find(bn, "%f[%a]" .. kw .. "%f[%A]") or string.find(txt, "%f[%a]" .. kw .. "%f[%A]") then
                                    score = math.max(score, 6 + bonus + btnBonus + bottomBonus)
                                elseif string.find(bn, kw, 1, true) or string.find(pn, kw, 1, true) or string.find(txt, kw, 1, true) then
                                    score = math.max(score, 3 + bonus + btnBonus + bottomBonus)
                                end
                            end
                            if score > bestScore then
                                bestScore = score
                                bestBtn = targetObj
                            end
                        end
                    end
                end
            end
        end
    end
    return bestBtn
end

local touchSeq = 700
local showTapFeedbackDot
local function tapScreenCoords(screenX, screenY)
    if showTapFeedbackDot then pcall(showTapFeedbackDot, screenX, screenY) end
    if not VirtualInputManager then return false end
    -- On mobile touch devices, send ONLY clean Touch events (avoid conflicting simultaneous MouseButton1!)
    if UserInputService.TouchEnabled then
        touchSeq = (touchSeq % 900) + 700
        local tid = touchSeq
        local okT = pcall(function()
            VirtualInputManager:SendTouchEvent(tid, 0, screenX, screenY)
            task.delay(0.05, function()
                pcall(function() VirtualInputManager:SendTouchEvent(tid, 2, screenX, screenY) end)
            end)
        end)
        if okT then return true end
    end
    return pcall(function()
        VirtualInputManager:SendMouseButtonEvent(screenX, screenY, 0, true, game, 0)
        task.delay(0.05, function()
            pcall(function() VirtualInputManager:SendMouseButtonEvent(screenX, screenY, 0, false, game, 0) end)
        end)
    end)
end

local function fireGuiSignalsOnly(btn)
    if not btn or not btn.Parent then return false end
    local fired = false
    local candidates = { btn }
    if btn.Parent and btn.Parent:IsA("GuiObject") then table.insert(candidates, btn.Parent) end
    if btn.Parent and btn.Parent.Parent and btn.Parent.Parent:IsA("GuiObject") then table.insert(candidates, btn.Parent.Parent) end
    local childBtn = (not btn:IsA("GuiButton")) and btn:FindFirstChildWhichIsA("GuiButton", true) or nil
    if childBtn then table.insert(candidates, 1, childBtn) end

    if type(getconnections) == "function" then
        local function fireSig(sig)
            if not sig then return false end
            local ok, conns = pcall(getconnections, sig)
            if ok and type(conns) == "table" and #conns > 0 then
                if type(firesignal) == "function" and pcall(firesignal, sig) then return true end
                local any = false
                for _, c in ipairs(conns) do
                    if pcall(function() c:Fire() end) then any = true end
                end
                return any
            end
            return false
        end
        for _, obj in ipairs(candidates) do
            if obj:IsA("GuiButton") then
                if fireSig(obj.Activated) then fired = true; break end
                if fireSig(obj.MouseButton1Click) then fired = true; break end
                if fireSig(obj.MouseButton1Down) then
                    task.delay(0.045, function()
                        if obj and obj.Parent then fireSig(obj.MouseButton1Up) end
                    end)
                    fired = true; break
                end
                if fireSig(obj.TouchTap) then fired = true; break end
            end
        end
    elseif type(firesignal) == "function" then
        for _, obj in ipairs(candidates) do
            if obj:IsA("GuiButton") and pcall(firesignal, obj.Activated) then
                fired = true; break
            end
        end
    end
    return fired
end

local function fireButtonOnce(btn)
    if not btn or not btn.Parent then return false end
    -- Roblox AbsolutePosition is ALWAYS relative to the top-bar inset viewport (even when IgnoreGuiInset == true)!
    local inset = GuiService:GetGuiInset()
    local center = btn.AbsolutePosition + btn.AbsoluteSize * 0.5 + inset
    local sigOk = fireGuiSignalsOnly(btn)
    if sigOk then return true end
    return tapScreenCoords(center.X, center.Y)
end

local function findMobileSetBtn()
    if Runtime.CachedSetBtn and isGuiVisible(Runtime.CachedSetBtn) then
        return Runtime.CachedSetBtn
    end
    Runtime.CachedSetBtn = findHudButton(
        { "set", "setbtn", "set_btn", "setbutton", "toss" },
        { "target", "aim", "toggle", "lock", "mode", "switch", "auto", "select", "jumpset", "jump_set", "setting", "reset", "preset", "asset", "offset", "setkey", "shop", "buy", "equip", "close", "menu", "lobby" }
    )
    return Runtime.CachedSetBtn
end

local function findMobileLockBtn()
    if Runtime.CachedLockBtn and isGuiVisible(Runtime.CachedLockBtn) then
        return Runtime.CachedLockBtn
    end
    Runtime.CachedLockBtn = findHudButton(
        { "shiftlock", "shift_lock", "mouselock", "shift lock", "cameralock", "lock" },
        { "unlock", "block", "clock", "roblox", "menu", "shop", "close", "buy", "locked" }
    )
    return Runtime.CachedLockBtn
end

local function isCameraRelative()
    if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then return true end
    local ok, val = pcall(function()
        return UserSettings():GetService("UserGameSettings").RotationType == Enum.RotationType.CameraRelative
    end)
    return ok and val or false
end

local function setShiftLock(active)
    if not active or not State.AutoShiftLock or not Runtime.WindowFocused or UserInputService:GetFocusedTextBox() then
        releaseShiftLock()
        Runtime.ShiftLockRetry = 0
        return
    end
    if Runtime.ShiftLockActive then
        if Runtime.ShiftLockForcedUGS then
            pcall(function()
                UserSettings():GetService("UserGameSettings").RotationType = Enum.RotationType.CameraRelative
            end)
        end
        return
    end
    local now = os.clock()
    if now < Runtime.ShiftLockRetry then return end
    Runtime.ShiftLockRetry = now + 0.12
    if isCameraRelative() then
        Runtime.ShiftLockActive = true
        Runtime.ShiftLockSent = false
        Runtime.ShiftLockForcedUGS = false
        return
    end
    if UserInputService.TouchEnabled then
        local btn = findMobileLockBtn()
        if btn and fireButtonOnce(btn) then
            Runtime.ShiftLockBtn = btn
            Runtime.ShiftLockSent = true
            Runtime.ShiftLockActive = true
        end
    end
    if pcall(function()
        UserSettings():GetService("UserGameSettings").RotationType = Enum.RotationType.CameraRelative
    end) then
        Runtime.ShiftLockForcedUGS = true
        Runtime.ShiftLockActive = true
    end
end

trackConn(UserInputService.WindowFocusReleased:Connect(function() Runtime.WindowFocused = false; releaseShiftLock() end))
trackConn(UserInputService.WindowFocused:Connect(function() Runtime.WindowFocused = true end))
trackConn(LocalPlayer.CharacterRemoving:Connect(function() releaseShiftLock(); Runtime.GroundSince = nil end))
trackConn(UserInputService.JumpRequest:Connect(function()
    Runtime.JumpBlockUntil = os.clock() + 0.18
    Runtime.GroundSince = nil
end))

local function isGroundedForSet(hum, root, now)
    if Runtime.GroundHum ~= hum then
        Runtime.GroundHum = hum
        Runtime.GroundSince = nil
    end
    local st = hum:GetState()
    local standing = st == Enum.HumanoidStateType.Running
        or st == Enum.HumanoidStateType.Landed
        or st == Enum.HumanoidStateType.RunningNoPhysics
    if not standing or hum.Jump or hum.Health <= 0 or hum.Sit or hum.PlatformStand
        or hum.FloorMaterial == Enum.Material.Air or now < Runtime.JumpBlockUntil
        or math.abs(root.AssemblyLinearVelocity.Y) > 6.0 then
        Runtime.GroundSince = nil
        return false
    end
    Runtime.GroundSince = Runtime.GroundSince or now
    return (now - Runtime.GroundSince) >= 0.02
end

local function sendKeyTap(keyCode)
    if not VirtualInputManager then return false end
    return pcall(function()
        VirtualInputManager:SendKeyEvent(true, keyCode, false, game)
        task.delay(0.045, function()
            pcall(function() VirtualInputManager:SendKeyEvent(false, keyCode, false, game) end)
        end)
    end)
end

-- Real VBL ground SET: Supports Auto Mobile Button / Calibrated Tap / PC RMB / Key E / Key Q.
local function triggerSetOnce(hum, root)
    if not isGroundedForSet(hum, root, os.clock()) or UserInputService:GetFocusedTextBox() then
        return false
    end
    local mode = State.SetInputMode or "Авто (Кнопка)"
    if mode == "Клавиша E" then
        Runtime.LastSetDiag = "Key E"
        return sendKeyTap(Enum.KeyCode.E)
    elseif mode == "Клавиша Q" then
        Runtime.LastSetDiag = "Key Q"
        return sendKeyTap(Enum.KeyCode.Q)
    elseif mode == "ПКМ (RMB)" then
        Runtime.LastSetDiag = "RMB"
        if VirtualInputManager then
            local cam = workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(960, 540)
            return pcall(function()
                VirtualInputManager:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 1, true, game, 0)
                task.delay(0.045, function()
                    pcall(function() VirtualInputManager:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 1, false, game, 0) end)
                end)
            end)
        end
        return false
    end

    -- 1. If user manually calibrated their SET button ("Указать кнопку SET"), fire GUI signals + real touch!
    if State.SavedSetX and State.SavedSetY then
        local rawX = State.SavedSetRawX or (State.SavedSetX - GuiService:GetGuiInset().X)
        local rawY = State.SavedSetRawY or (State.SavedSetY - GuiService:GetGuiInset().Y)
        local okObjs, objs = pcall(function()
            return PlayerGui:GetGuiObjectsAtPosition(rawX, rawY)
        end)
        local fired = false
        Runtime.LastSetDiag = "Touch"
        if okObjs and type(objs) == "table" then
            for _, g in ipairs(objs) do
                if g and not g:IsDescendantOf(ScreenGui) then
                    Runtime.LastSetDiag = g.Name
                    if fireGuiSignalsOnly(g) then fired = true; break end
                end
            end
        end
        local tapped = tapScreenCoords(State.SavedSetX, State.SavedSetY)
        return fired or tapped
    end
    -- 2. Mobile automatic SET button discovery (fires BOTH GUI signal and exact touch fallback)
    if UserInputService.TouchEnabled then
        local btn = findMobileSetBtn()
        if btn then
            Runtime.LastSetDiag = btn.Name
            local sigOk = fireGuiSignalsOnly(btn)
            local inset = GuiService:GetGuiInset()
            local c = btn.AbsolutePosition + btn.AbsoluteSize * 0.5 + inset
            local tapOk = tapScreenCoords(c.X, c.Y)
            return sigOk or tapOk
        end
        return false
    end
    -- 3. PC Right Mouse Button (RMB)
    Runtime.LastSetDiag = "RMB"
    if VirtualInputManager then
        local cam = workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(960, 540)
        return pcall(function()
            VirtualInputManager:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 1, true, game, 0)
            task.delay(0.045, function()
                pcall(function()
                    VirtualInputManager:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 1, false, game, 0)
                end)
            end)
        end)
    end
    return false
end

---------------------------------------------------------------------
-- Bulletproof 3-Tier Court Detector (Raycast Floor + Deep Net Model Scan + Manual)
---------------------------------------------------------------------
local function courtSide(pos)
    return (pos - State.FieldCenter):Dot(State.FieldNormal)
end

local function isWithinCourt(pos, pad)
    pad = pad or 12
    local d = pos - State.FieldCenter
    local right = Vector3.new(-State.FieldNormal.Z, 0, State.FieldNormal.X)
    return math.abs(d:Dot(State.FieldNormal)) <= (State.FieldLength * 0.5 + pad)
        and math.abs(d:Dot(right)) <= (State.FieldWidth * 0.5 + pad)
end

local function isInBounds(pos)
    local d = pos - State.FieldCenter
    local right = Vector3.new(-State.FieldNormal.Z, 0, State.FieldNormal.X)
    return math.abs(d:Dot(State.FieldNormal)) <= (State.FieldLength * 0.5 + 0.05)
        and math.abs(d:Dot(right)) <= (State.FieldWidth * 0.5 + 0.05)
end

-- Snap axis to world X/Z if within 10 deg so placed courts stay RAZOR-STRAIGHT with the white lines!
local function snapCardinal(v)
    local u = Vector3.new(v.X, 0, v.Z)
    if u.Magnitude < 0.05 then return Vector3.new(0, 0, 1) end
    u = u.Unit
    local cos10 = math.cos(math.rad(10))
    if math.abs(u.X) >= cos10 then return Vector3.new(u.X >= 0 and 1 or -1, 0, 0) end
    if math.abs(u.Z) >= cos10 then return Vector3.new(0, 0, u.Z >= 0 and 1 or -1) end
    return u
end

-- Stand right up against the center of the net facing the enemy side -> compensates +1.8 studs for net barrier!
local function setCourtManualHere()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local cam = workspace.CurrentCamera
    if not root then return false end
    local look = (cam and cam.CFrame.LookVector) or root.CFrame.LookVector
    State.FieldNormal = snapCardinal(look)
    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.FilterDescendantsInstances = { char }
    local hit = workspace:Raycast(root.Position + Vector3.new(0, 2, 0), Vector3.new(0, -16, 0), rayParams)
    State.FloorY = hit and hit.Position.Y or (root.Position.Y - 3)
    -- Shift +1.8 studs forward into the net center to account for VBL's net collision wall!
    State.FieldCenter = Vector3.new(root.Position.X, State.FloorY, root.Position.Z) + State.FieldNormal * 1.8
    State.CourtLocked = true
    Runtime.ManualCourt = true
    Runtime.NetRef = nil
    Runtime.LockedCorner = nil
    State.ShowCourtBox = true
    Runtime.CourtFlashUntil = os.clock() + 10.0
    State.CourtSource = "Вручную ✓"
    scheduleSaveConfig()
    return true
end

local function detectCourt(force)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return false end
    if Runtime.ManualCourt and State.CourtLocked and not force then return true end
    Runtime.LastCourtScan = os.clock()
    local myPos = root.Position

    -- Step 1: Raycast straight down to find the exact floor under our feet (works on ANY map!)
    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.FilterDescendantsInstances = { char }
    local floorHit = workspace:Raycast(myPos + Vector3.new(0, 2, 0), Vector3.new(0, -24, 0), rayParams)
    local floorPart = floorHit and floorHit.Instance or nil
    local floorY = floorHit and floorHit.Position.Y or (myPos.Y - 3)

    -- Step 2: Find nearest Net (Part OR Model via GetBoundingBox) anywhere in workspace (skip players)
    local bestNetCF, bestNetSize, bestNetDist, bestNetInst = nil, nil, 110, nil
    local bestFloor, bestFloorDist = nil, 110
    if floorPart and floorPart:IsA("BasePart") and math.min(floorPart.Size.X, floorPart.Size.Z) >= 20
        and math.max(floorPart.Size.X, floorPart.Size.Z) <= 260 then
        bestFloor = floorPart
        bestFloorDist = (floorPart.Position - myPos).Magnitude
    end

    for _, top in ipairs(workspace:GetChildren()) do
        if not Players:GetPlayerFromCharacter(top) and not isBallObject(top) and top.Name ~= "Terrain" then
            local function inspectObj(obj)
                local n = trimLower(obj.Name)
                if obj:IsA("Model") and (n == "net" or string.find(n, "net", 1, true))
                    and not string.find(n, "planet", 1, true) and not string.find(n, "magnet", 1, true) then
                    local ok, cf, sz = pcall(obj.GetBoundingBox, obj)
                    if ok and math.max(sz.X, sz.Z) >= 14 and math.max(sz.X, sz.Z) <= 95 and sz.Y >= 4 and sz.Y <= 30 then
                        local d = (cf.Position - myPos).Magnitude
                        if d < bestNetDist then
                            bestNetDist, bestNetCF, bestNetSize, bestNetInst = d, cf, sz, obj
                        end
                    end
                elseif obj:IsA("BasePart") and string.sub(obj.Name, 1, 3) ~= "VBL" then
                    if (n == "net" or string.find(n, "net", 1, true))
                        and not string.find(n, "planet", 1, true) and not string.find(n, "magnet", 1, true)
                        and math.max(obj.Size.X, obj.Size.Z) >= 14 and math.max(obj.Size.X, obj.Size.Z) <= 95 then
                        local d = (obj.Position - myPos).Magnitude
                        if d < bestNetDist then
                            bestNetDist, bestNetCF, bestNetSize, bestNetInst = d, obj.CFrame, obj.Size, obj
                        end
                    elseif (string.find(n, "court", 1, true) or string.find(n, "floor", 1, true) or string.find(n, "field", 1, true))
                        and obj.Size.X >= 24 and obj.Size.Z >= 24 and obj.Size.X <= 260 and obj.Size.Z <= 280 then
                        local d = (obj.Position - myPos).Magnitude
                        if d < bestFloorDist then
                            bestFloorDist, bestFloor = d, obj
                        end
                    end
                end
            end
            inspectObj(top)
            if top:IsA("Folder") or top:IsA("Model") then
                for _, d in ipairs(top:GetDescendants()) do
                    if d:IsA("Model") or d:IsA("BasePart") then inspectObj(d) end
                end
            end
        end
    end

    if bestNetCF then
        local wide = bestNetSize.X >= bestNetSize.Z
        local normalVec = wide and bestNetCF.LookVector or bestNetCF.RightVector
        local flatN = Vector3.new(normalVec.X, 0, normalVec.Z)
        if flatN.Magnitude > 0.05 then
            State.FieldNormal = flatN.Unit
            local w = math.clamp(math.max(bestNetSize.X, bestNetSize.Z) * 0.92, 34, 56)
            local l = bestFloor and math.clamp(math.max(bestFloor.Size.X, bestFloor.Size.Z) * 0.72, 64, 96) or 84
            State.FieldWidth = math.floor(w + 0.5)
            State.FieldLength = math.floor(l + 0.5)
            State.FloorY = bestFloor and (bestFloor.Position.Y + bestFloor.Size.Y * 0.5) or floorY
            State.FieldCenter = Vector3.new(bestNetCF.Position.X, State.FloorY, bestNetCF.Position.Z)
            Runtime.NetRef = bestNetInst
            Runtime.ManualCourt = false
            State.CourtLocked = true
            State.CourtSource = "Сетка (" .. bestNetInst.Name .. ")"
            return true
        end
    elseif bestFloor then
        local wide = bestFloor.Size.X >= bestFloor.Size.Z
        local normalVec = wide and bestFloor.CFrame.RightVector or bestFloor.CFrame.LookVector
        local flatN = Vector3.new(normalVec.X, 0, normalVec.Z)
        if flatN.Magnitude > 0.05 then
            State.FieldNormal = flatN.Unit
            State.FieldWidth = math.clamp(math.floor(math.min(bestFloor.Size.X, bestFloor.Size.Z) * 0.72 + 0.5), 34, 56)
            State.FieldLength = math.clamp(math.floor(math.max(bestFloor.Size.X, bestFloor.Size.Z) * 0.72 + 0.5), 64, 96)
            State.FloorY = bestFloor.Position.Y + bestFloor.Size.Y * 0.5
            State.FieldCenter = Vector3.new(bestFloor.Position.X, State.FloorY, bestFloor.Position.Z)
            Runtime.NetRef = bestFloor
            Runtime.ManualCourt = false
            State.CourtLocked = true
            State.CourtSource = "Пол (" .. bestFloor.Name .. ")"
            return true
        end
    end

    State.CourtLocked = false
    State.CourtSource = "Не найдена (авто-фолбек)"
    return false
end

---------------------------------------------------------------------
-- Corner Targeting & Style Depth Compensation (Pixel Corner!)
---------------------------------------------------------------------
local function getStyleScale()
    local raw = ""
    for _, obj in ipairs({ LocalPlayer, LocalPlayer.Character }) do
        if obj then
            for _, k in ipairs({ "EquippedStyle", "CurrentStyle", "Style" }) do
                local v = obj:GetAttribute(k)
                if type(v) == "string" and v ~= "" then raw = trimLower(v); break end
            end
        end
    end
    if string.find(raw, "sanu", 1, true) or string.find(raw, "sanju", 1, true)
        or string.find(raw, "ushijima", 1, true) or string.find(raw, "bokuto", 1, true)
        or string.find(raw, "kiryu", 1, true) or string.find(raw, "timeskip", 1, true) then
        return 0.78, 0.90, true -- power spiker -> needs slight backward S-tilt
    elseif string.find(raw, "oikawa", 1, true) or string.find(raw, "sakusa", 1, true)
        or string.find(raw, "atsumu", 1, true) or string.find(raw, "miya", 1, true) then
        return 0.86, 0.80, false
    end
    return 0.88, 0.92, false
end

local function computeCornerTarget(originPos, advanceCycle)
    if not State.CourtLocked then
        -- Fallback: alternate Left <-> Right relative to camera forward so it never sticks to one side
        local cam = workspace.CurrentCamera
        local fwd = cam and cam.CFrame.LookVector or Vector3.new(0, 0, -1)
        fwd = Vector3.new(fwd.X, 0, fwd.Z)
        fwd = fwd.Magnitude > 0.05 and fwd.Unit or Vector3.new(0, 0, -1)
        local right = Vector3.new(-fwd.Z, 0, fwd.X)
        if advanceCycle then Runtime.LastCornerSide = -Runtime.LastCornerSide end
        local sideLabel = Runtime.LastCornerSide < 0 and "Лево" or "Право"
        return originPos + fwd * 34 + right * (15 * Runtime.LastCornerSide), false, sideLabel, Runtime.LastCornerSide
    end

    local depthScale, widthScale, isPower = getStyleScale()
    local mySide = courtSide(originPos)
    -- If standing dead-on the net line (e.g. just placed court), use camera forward to pick enemy side
    local f
    if math.abs(mySide) < 1.2 then
        local cam = workspace.CurrentCamera
        local cl = cam and cam.CFrame.LookVector or State.FieldNormal
        f = State.FieldNormal * (cl:Dot(State.FieldNormal) >= 0 and 1 or -1)
    else
        f = State.FieldNormal * (mySide >= 0 and -1 or 1)
    end
    local right = Vector3.new(-f.Z, 0, f.X)
    local hw, hl = State.FieldWidth * 0.5, State.FieldLength * 0.5

    local margin = math.clamp(State.InBoundsMargin, 2, 16)
    local edge = math.max(5, (hw - margin) * widthScale)
    local deep = math.max(8, (hl - margin) * depthScale)

    local pxM = math.clamp(State.PixelMargin, 1.4, 5)
    local pxEdge = math.max(5, hw - pxM)
    local pxDeep = math.max(8, hl - pxM)

    local function spot(z, x) return State.FieldCenter + f * z + right * x end
    local pts = {
        PixelLeft  = { pos = spot(pxDeep, -pxEdge), name = "Дальн. Лево",  side = -1, short = false },
        PixelRight = { pos = spot(pxDeep,  pxEdge), name = "Дальн. Право", side =  1, short = false },
        DeepSeam   = { pos = spot(pxDeep,       0), name = "Задний Центр", side =  0, short = false },
        DeepLeft   = { pos = spot(deep,   -edge),   name = "Угол Лево",    side = -1, short = false },
        DeepRight  = { pos = spot(deep,    edge),   name = "Угол Право",   side =  1, short = false },
        MidLeft    = { pos = spot(pxDeep * 0.58, -pxEdge), name = "Линия Лево",  side = -1, short = false },
        MidRight   = { pos = spot(pxDeep * 0.58,  pxEdge), name = "Линия Право", side =  1, short = false },
        CutLeft    = { pos = spot(math.min(deep * 0.36, 9.0), -pxEdge * 0.96), name = "Срезка Лево",  side = -1, short = true },
        CutRight   = { pos = spot(math.min(deep * 0.36, 9.0),  pxEdge * 0.96), name = "Срезка Право", side =  1, short = true },
        ShortTip   = { pos = spot(math.min(deep * 0.32, 7.8),  0),             name = "Сброс за блок",side =  0, short = true },
    }

    -- Collect actual enemy roots + projected movement velocity (+0.38s) on the opponent's half
    local enemies = {}
    for _, r in pairs(Runtime.PlayerRoots) do
        if r and r.Parent and isWithinCourt(r.Position, 16) then
            local eSide = (r.Position - State.FieldCenter):Dot(f)
            if eSide > 0.5 then
                local vel = r.AssemblyLinearVelocity
                local flatVel = Vector3.new(vel.X, 0, vel.Z)
                local drift = flatVel * 0.38
                if drift.Magnitude > 9 then drift = drift.Unit * 9 end
                table.insert(enemies, { pos = r.Position, proj = r.Position + drift, vel = flatVel, netDist = eSide })
            end
        end
    end

    local function pickBest(list)
        if #enemies == 0 then
            -- No enemies (Practice / solo): cycle smoothly through ALL spots on every new jump!
            if advanceCycle then
                Runtime.MixIndex = (Runtime.MixIndex % #list) + 1
            elseif Runtime.MixIndex < 1 or Runtime.MixIndex > #list then
                Runtime.MixIndex = 1
            end
            return list[Runtime.MixIndex]
        end

        -- Pro 8-zone scoring: defender wrong-footing + net blocker evasion + depth gap reading!
        local best, bestScore = list[1], -math.huge
        local avgDepth = 0
        for _, e in ipairs(enemies) do avgDepth += e.netDist end
        avgDepth = avgDepth / #enemies

        for _, entry in ipairs(list) do
            local p = entry.pos
            local ray = Vector3.new(p.X - originPos.X, 0, p.Z - originPos.Z)
            local rayLen = math.max(ray.Magnitude, 0.1)
            local rayUnit = ray / rayLen
            local minReachDist = math.huge
            local minLaneDist = 30
            local blockerPenalty = 0

            for _, e in ipairs(enemies) do
                local toSpot = Vector3.new(p.X - e.pos.X, 0, p.Z - e.pos.Z)
                local dNow = toSpot.Magnitude
                local dProj = Vector3.new(p.X - e.proj.X, 0, p.Z - e.proj.Z).Magnitude
                -- Wrong-footing bonus: if defender is running AWAY from this spot, add turn-around distance!
                local wrongFoot = 0
                if e.vel.Magnitude > 3 and dNow > 0.5 then
                    local align = e.vel.Unit:Dot(toSpot / dNow)
                    if align < -0.15 then wrongFoot = (-align) * 5.2 end
                end
                local effReach = math.min(dProj, dNow + 3.5) + wrongFoot
                if effReach < minReachDist then minReachDist = effReach end

                -- Avoid hitting straight through a front-row blocker!
                local toE = Vector3.new(e.pos.X - originPos.X, 0, e.pos.Z - originPos.Z)
                local frac = math.clamp(toE:Dot(rayUnit) / rayLen, 0, 1)
                local perp = (toE - rayUnit * (frac * rayLen)).Magnitude
                if perp < minLaneDist then minLaneDist = perp end
                if e.netDist <= 10.5 and frac > 0.05 and frac < 0.58 and perp < 6.0 then
                    blockerPenalty += (6.5 - perp) * 5.0
                end
            end

            local variety = (entry.side ~= 0 and entry.side ~= Runtime.LastCornerSide) and 4.5 or 2.0
            local depthBonus = 0
            if entry.short and math.abs(mySide) <= 15 and avgDepth > (hl * 0.50) then
                depthBonus = 7.0
            elseif (not entry.short) and avgDepth < (hl * 0.45) then
                depthBonus = 6.5
            end
            local score = minReachDist * 1.4 + minLaneDist * 0.85 + variety + depthBonus - blockerPenalty
            if score > bestScore then
                bestScore = score
                best = entry
            end
        end
        if advanceCycle and best.side ~= 0 then Runtime.LastCornerSide = best.side end
        return best
    end

    local mode = State.CornerMode
    local chosen
    if mode == "Pixel Mix" then
        local list = { pts.PixelLeft, pts.PixelRight, pts.MidLeft, pts.MidRight, pts.DeepSeam }
        -- Only use sharp short drops when spiking within 18 studs of net so backrow hits never clip the net!
        if State.DemonCutNearNet and math.abs(mySide) <= 18 then
            table.insert(list, pts.CutRight)
            table.insert(list, pts.CutLeft)
            table.insert(list, pts.ShortTip)
        end
        chosen = pickBest(list)
    elseif mode == "Pixel Corner" then
        chosen = pickBest({ pts.PixelLeft, pts.PixelRight })
    elseif mode == "Demon Cut" then
        chosen = pickBest({ pts.CutLeft, pts.CutRight })
        return chosen.pos, true, chosen.name, chosen.side
    elseif mode == "Left" then
        chosen = pts.PixelLeft
    elseif mode == "Right" then
        chosen = pts.PixelRight
    elseif mode == "Line Shot" then
        chosen = ((pts.PixelLeft.pos - originPos).Magnitude <= (pts.PixelRight.pos - originPos).Magnitude)
            and pts.PixelLeft or pts.PixelRight
    elseif mode == "Cross Cut" then
        chosen = ((pts.PixelLeft.pos - originPos).Magnitude >= (pts.PixelRight.pos - originPos).Magnitude)
            and pts.PixelLeft or pts.PixelRight
    else -- Auto Smart
        local opts = { pts.DeepLeft, pts.DeepRight, pts.MidLeft, pts.MidRight }
        if State.DemonCutNearNet and math.abs(mySide) <= 16 then
            table.insert(opts, pts.CutLeft)
            table.insert(opts, pts.CutRight)
        end
        chosen = pickBest(opts)
    end

    return chosen.pos, (isPower or chosen.short), chosen.name, chosen.side
end

---------------------------------------------------------------------
-- Precision Character + Tilt Engine (RenderStepped + Stepped — beats AutoRotate!)
---------------------------------------------------------------------
do
    local function yawOf(v) return math.atan2(-v.X, -v.Z) end
    local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end

    local function applyCharacterFacing(dt)
        local dir = Runtime.AimDir
        if not dir then return end
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not root or not hum or hum.Health <= 0 then return end

        if Runtime.UseCamAim and State.AutoShiftLock then
            local cam = workspace.CurrentCamera
            if cam then
                local cf = cam.CFrame
                local look = cf.LookVector
                if math.abs(look.Y) < 0.96 then
                    local diff = wrap(yawOf(dir) - yawOf(look))
                    if math.abs(diff) > 0.015 then
                        local step = State.SmoothTurn
                            and math.clamp(diff * (1 - math.exp(-20 * math.clamp(dt, 1/240, 1/20))), -math.rad(680) * dt, math.rad(680) * dt)
                            or math.clamp(diff, -math.rad(45), math.rad(45))
                        local rot = CFrame.Angles(0, step, 0)
                        local focus = cam.Focus.Position
                        local pos = focus + rot:VectorToWorldSpace(cf.Position - focus)
                        cam.CFrame = CFrame.lookAt(pos, pos + rot:VectorToWorldSpace(look))
                    end
                end
            end
        else
            -- Steady Camera (like the showcase video): turn ONLY HumanoidRootPart + apply mid-air Tilt!
            if hum.AutoRotate then
                Runtime.TurnedHum = hum
                hum.AutoRotate = false
            end
            root.AssemblyAngularVelocity = Vector3.zero
            local curLook = root.CFrame.LookVector
            local curYaw = yawOf(curLook)
            local tgtYaw = yawOf(dir)
            local diff = wrap(tgtYaw - curYaw)
            local newYaw = State.SmoothTurn
                and (curYaw + diff * (1 - math.exp(-28 * math.clamp(dt, 1/240, 1/20))))
                or tgtYaw
            root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, newYaw, 0)
            if Runtime.TiltDir and State.AutoTilt then
                pcall(function() hum:Move(Runtime.TiltDir, false) end)
            end
        end
    end

    -- Run Auto Tilt right AFTER Roblox ControlModule (Input + 1) so MoveDirection is NEVER overwritten!
    pcall(function() RunService:UnbindFromRenderStep("VBLNexusTilt") end)
    RunService:BindToRenderStep("VBLNexusTilt", Enum.RenderPriority.Input.Value + 1, function()
        if not (Runtime.TiltDir and State.AutoTilt) then return end
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
            pcall(function() hum:Move(Runtime.TiltDir, false) end)
        end
    end)

    pcall(function() RunService:UnbindFromRenderStep("VBLNexusAim") end)
    RunService:BindToRenderStep("VBLNexusAim", Enum.RenderPriority.Character.Value + 1, applyCharacterFacing)
    trackConn(RunService.Stepped:Connect(function(_, dt)
        if Runtime.AimDir and not Runtime.UseCamAim then
            applyCharacterFacing(dt)
        end
    end))
end

---------------------------------------------------------------------
-- Visuals: Real 3D Korblox (R15 & R6), Avatar Skin Catalog, Custom ID Loader, Ball & Score FX
---------------------------------------------------------------------
local HatPresets = {
    Valkyrie   = { Mesh = "rbxassetid://1365696",  Tex = "rbxassetid://1365693",    Scale = Vector3.new(1.05, 1.05, 1.05), Offset = CFrame.new(0, 0.35, 0) },
    VioletValk = { Mesh = "rbxassetid://1365696",  Tex = "rbxassetid://1402325409", Scale = Vector3.new(1.05, 1.05, 1.05), Offset = CFrame.new(0, 0.35, 0) },
    Dominus    = { Mesh = "rbxassetid://21057410", Tex = "rbxassetid://21057378",   Scale = Vector3.new(1.08, 1.08, 1.08), Offset = CFrame.new(0, 0.15, 0.05) },
}

local function saveOrigProp(inst, prop)
    if not inst then return end
    Runtime.OrigAvatar[inst] = Runtime.OrigAvatar[inst] or {}
    if Runtime.OrigAvatar[inst][prop] == nil then
        Runtime.OrigAvatar[inst][prop] = inst[prop]
    end
end

local function clearAvatarVisuals()
    for _, inst in ipairs(Runtime.ActiveVisuals.Avatar) do
        if inst and inst.Parent then pcall(function() inst:Destroy() end) end
    end
    Runtime.ActiveVisuals.Avatar = {}
    for inst, props in pairs(Runtime.OrigAvatar) do
        if inst and inst.Parent then
            for k, v in pairs(props) do
                pcall(function() inst[k] = v end)
            end
        end
    end
    Runtime.OrigAvatar = {}
end

local function attachRealKorbloxLeg(char, sidePrefix)
    -- R15 uses RightUpperLeg/RightLowerLeg/RightFoot; R6 uses "Right Leg"
    local upper = char:FindFirstChild(sidePrefix .. "UpperLeg")
    local lower = char:FindFirstChild(sidePrefix .. "LowerLeg")
    local foot  = char:FindFirstChild(sidePrefix .. "Foot")
    local r6Leg = char:FindFirstChild(sidePrefix .. " Leg")
    local anchorPart = upper or r6Leg
    if not anchorPart or not anchorPart:IsA("BasePart") then return end

    for _, p in ipairs({ upper, lower, foot, r6Leg }) do
        if p and p:IsA("BasePart") then
            saveOrigProp(p, "Transparency")
            p.Transparency = 1
        end
    end

    -- Weld genuine Roblox Korblox Deathspeaker spiky bone mesh onto the leg!
    local kPart = Instance.new("Part")
    kPart.Name = "VBLNexusKorblox_" .. sidePrefix
    kPart.Size = Vector3.new(1, 1, 1)
    kPart.Color = Color3.fromRGB(35, 45, 72)
    kPart.Material = Enum.Material.SmoothPlastic
    kPart.CanCollide = false; kPart.CanTouch = false; kPart.CanQuery = false; kPart.Massless = true
    local mesh = Instance.new("SpecialMesh")
    mesh.MeshType = Enum.MeshType.FileMesh
    if upper then
        mesh.MeshId = "rbxassetid://902942096"
        mesh.TextureId = "rbxassetid://902843398"
        mesh.Scale = (sidePrefix == "Left") and Vector3.new(-1, 1, 1) or Vector3.new(1, 1, 1)
        kPart.CFrame = anchorPart.CFrame * CFrame.new(0, -0.18, 0)
    else
        mesh.MeshId = "rbxassetid://101851696"
        mesh.TextureId = "rbxassetid://902843398"
        mesh.Scale = (sidePrefix == "Left") and Vector3.new(-1, 1, 1) or Vector3.new(1, 1, 1)
        kPart.CFrame = anchorPart.CFrame * CFrame.new(0, 0.35, 0)
    end
    mesh.Parent = kPart
    local w = Instance.new("WeldConstraint")
    w.Part0 = anchorPart; w.Part1 = kPart; w.Parent = kPart
    kPart.Parent = char
    table.insert(Runtime.ActiveVisuals.Avatar, kPart)
    trackInst(kPart)
end

local function loadCatalogObjectById(assetId)
    local num = tonumber(tostring(assetId):match("%d+"))
    if not num then return nil end
    local ok, objs = pcall(function() return game:GetObjects("rbxassetid://" .. tostring(num)) end)
    if ok and type(objs) == "table" and #objs > 0 then
        return objs[1], num
    end
    return nil, num
end

local function applyCustomAccessory(char, assetId)
    local hum = char:FindFirstChildOfClass("Humanoid")
    local head = char:FindFirstChild("Head")
    local obj = loadCatalogObjectById(assetId)
    if not obj then return false end
    if obj:IsA("Accessory") then
        obj.Name = "VBLNexusAcc_" .. tostring(assetId)
        local attached = false
        if hum then
            attached = pcall(function() hum:AddAccessory(obj) end)
        end
        if not attached and head then
            local handle = obj:FindFirstChild("Handle")
            if handle and handle:IsA("BasePart") then
                handle.CanCollide = false; handle.Massless = true
                handle.CFrame = head.CFrame
                local w = Instance.new("WeldConstraint"); w.Part0 = head; w.Part1 = handle; w.Parent = handle
                obj.Parent = char
                attached = true
            end
        end
        if attached then
            table.insert(Runtime.ActiveVisuals.Avatar, obj)
            trackInst(obj)
            return true
        end
    end
    pcall(function() obj:Destroy() end)
    return false
end

local function applyFaceId(char, assetId)
    local head = char:FindFirstChild("Head")
    if not head then return false end
    local face = head:FindFirstChild("face") or head:FindFirstChildWhichIsA("Decal")
    local obj, num = loadCatalogObjectById(assetId)
    local texUrl = nil
    if obj then
        if obj:IsA("Decal") then
            texUrl = obj.Texture
        else
            local d = obj:FindFirstChildWhichIsA("Decal", true)
            if d then texUrl = d.Texture end
        end
        pcall(function() obj:Destroy() end)
    end
    if not texUrl and num then
        texUrl = "rbxthumb://type=Asset&id=" .. tostring(num) .. "&w=420&h=420"
    end
    if not texUrl then return false end
    if face and face:IsA("Decal") then
        saveOrigProp(face, "Texture")
        face.Texture = texUrl
    else
        local nf = Instance.new("Decal")
        nf.Name = "VBLNexusFace"; nf.Face = Enum.NormalId.Front; nf.Texture = texUrl; nf.Parent = head
        table.insert(Runtime.ActiveVisuals.Avatar, nf)
        trackInst(nf)
    end
    return true
end

local function applyClothingId(char, className, propName, assetId)
    local obj, num = loadCatalogObjectById(assetId)
    local tmpl = nil
    if obj then
        if obj:IsA(className) then
            tmpl = obj[propName]
        else
            local found = obj:FindFirstChildWhichIsA(className, true)
            if found then tmpl = found[propName] end
        end
        pcall(function() obj:Destroy() end)
    end
    if not tmpl and num then
        tmpl = "rbxassetid://" .. tostring(num)
    end
    if not tmpl then return false end
    local existing = char:FindFirstChildWhichIsA(className)
    if existing then
        saveOrigProp(existing, propName)
        existing[propName] = tmpl
    else
        local inst = Instance.new(className)
        inst.Name = "VBLNexus" .. className
        inst[propName] = tmpl
        inst.Parent = char
        table.insert(Runtime.ActiveVisuals.Avatar, inst)
        trackInst(inst)
    end
    return true
end

local function refreshAvatarVisuals()
    clearAvatarVisuals()
    local char = LocalPlayer.Character
    if not char then return end

    if State.SelectedSkinColor then
        for _, p in ipairs(char:GetChildren()) do
            if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
                saveOrigProp(p, "Color")
                p.Color = State.SelectedSkinColor
            end
        end
        local bc = char:FindFirstChildOfClass("BodyColors")
        if bc then
            for _, prop in ipairs({ "HeadColor3", "TorsoColor3", "LeftArmColor3", "RightArmColor3", "LeftLegColor3", "RightLegColor3" }) do
                saveOrigProp(bc, prop)
                bc[prop] = State.SelectedSkinColor
            end
        end
    end

    if State.SelectedShirtId then applyClothingId(char, "Shirt", "ShirtTemplate", State.SelectedShirtId) end
    if State.SelectedPantsId then applyClothingId(char, "Pants", "PantsTemplate", State.SelectedPantsId) end
    if State.SelectedFaceId and not State.Headless then applyFaceId(char, State.SelectedFaceId) end

    if State.Headless then
        local head = char:FindFirstChild("Head")
        if head and head:IsA("BasePart") then
            saveOrigProp(head, "Transparency")
            head.Transparency = 1
            for _, d in ipairs(head:GetChildren()) do
                if d:IsA("Decal") then
                    saveOrigProp(d, "Transparency")
                    d.Transparency = 1
                end
            end
        end
    end

    if State.KorbloxR then attachRealKorbloxLeg(char, "Right") end
    if State.KorbloxL then attachRealKorbloxLeg(char, "Left") end

    if State.SelectedHat and HatPresets[State.SelectedHat] then
        local head = char:FindFirstChild("Head")
        if head and head:IsA("BasePart") then
            local info = HatPresets[State.SelectedHat]
            local hPart = Instance.new("Part")
            hPart.Name = "VBLNexusHat_" .. State.SelectedHat
            hPart.Size = Vector3.new(1, 1, 1)
            hPart.CanCollide = false; hPart.CanTouch = false; hPart.CanQuery = false; hPart.Massless = true
            local mesh = Instance.new("SpecialMesh")
            mesh.MeshType = Enum.MeshType.FileMesh
            mesh.MeshId = info.Mesh
            mesh.TextureId = info.Tex
            mesh.Scale = info.Scale
            mesh.Parent = hPart
            hPart.CFrame = head.CFrame * info.Offset
            local w = Instance.new("WeldConstraint"); w.Part0 = head; w.Part1 = hPart; w.Parent = hPart
            hPart.Parent = char
            table.insert(Runtime.ActiveVisuals.Avatar, hPart)
            trackInst(hPart)
        end
    end

    if State.Halo then
        local head = char:FindFirstChild("Head")
        if head and head:IsA("BasePart") then
            local halo = Instance.new("Part")
            halo.Name = "VBLNexusHalo"
            halo.Shape = Enum.PartType.Cylinder
            halo.Size = Vector3.new(0.14, 2.2, 2.2)
            halo.Color = Color3.fromRGB(0, 255, 175)
            halo.Material = Enum.Material.Neon
            halo.CanCollide = false; halo.Massless = true
            halo.CFrame = head.CFrame * CFrame.new(0, 1.15, 0) * CFrame.Angles(0, 0, math.rad(90))
            local w = Instance.new("WeldConstraint"); w.Part0 = head; w.Part1 = halo; w.Parent = halo
            halo.Parent = char
            table.insert(Runtime.ActiveVisuals.Avatar, halo)
            trackInst(halo)
        end
    end

    for _, accId in ipairs(State.CustomAccessoryIds) do
        applyCustomAccessory(char, accId)
    end
end
trackConn(LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.6)
    refreshAvatarVisuals()
end))

local function collectBallHitboxParts(ballPart)
    local parts = { ballPart }
    local mdl = (ballPart.Parent and ballPart.Parent:IsA("Model")) and ballPart.Parent or nil
    if mdl then
        for _, d in ipairs(mdl:GetDescendants()) do
            if d:IsA("BasePart") and d ~= ballPart and string.sub(d.Name, 1, 8) ~= "VBLNexus" then
                local n = trimLower(d.Name)
                if string.find(n, "hitbox", 1, true) or string.find(n, "collider", 1, true)
                    or string.find(n, "cube", 1, true) or string.find(n, "ball", 1, true)
                    or d == mdl.PrimaryPart then
                    table.insert(parts, d)
                end
            end
        end
    end
    return parts
end

applyBallVisuals = function(ballPart)
    if not ballPart or not ballPart.Parent then return end
    local old = ballPart:FindFirstChild("VBLNexusBallFX")
    if old then old:Destroy() end
    local oldSph = ballPart:FindFirstChild("VBLNexusBallSphere")
    local oldCore = ballPart:FindFirstChild("VBLNexusBallCore")
    Runtime.OrigBallSize = Runtime.OrigBallSize or {}
    local hbParts = collectBallHitboxParts(ballPart)

    if State.BallSphere then
        local sz = math.clamp(State.BallSphereSize, 4, 45)
        local vec = Vector3.new(sz, sz, sz)
        local trans = math.clamp(State.BallSphereTrans, 0.45, 0.99)
        local sph = oldSph
        if not sph then
            sph = Instance.new("Part")
            sph.Name = "VBLNexusBallSphere"
            sph.Shape = Enum.PartType.Ball
            sph.Color = Color3.fromRGB(0, 240, 165)
            sph.Material = Enum.Material.ForceField
            sph.CastShadow = false; sph.CanCollide = false; sph.CanTouch = true; sph.CanQuery = true
            sph.Anchored = false; sph.Massless = true
            sph.CFrame = ballPart.CFrame
            local w = Instance.new("WeldConstraint"); w.Part0 = ballPart; w.Part1 = sph; w.Parent = sph
            sph.Parent = ballPart
            trackInst(sph)
        end
        sph.Size = vec
        sph.Transparency = trans

        -- Resize the real client ball / hitbox collider parts cleanly without turning the screen opaque!
        for _, p in ipairs(hbParts) do
            if not Runtime.OrigBallSize[p] then
                Runtime.OrigBallSize[p] = { Size = p.Size, Trans = p.Transparency, Collide = p.CanCollide }
            end
            local orig = Runtime.OrigBallSize[p]
            pcall(function()
                p.Size = vec
                p.CanCollide = false
                p.CanTouch = true
                p.CanQuery = true
                p.Massless = true
                -- If this part was the visible ball mesh itself, make it translucent and keep a normal-size core!
                if orig.Trans < 0.8 then
                    p.Transparency = math.max(trans, 0.88)
                end
            end)
        end

        -- Crisp normal-size center ball core so you ALWAYS see exact ball center inside the big hitbox!
        local mainOrig = Runtime.OrigBallSize[ballPart]
        if mainOrig and mainOrig.Trans < 0.8 then
            local core = oldCore
            if not core then
                core = Instance.new("Part")
                core.Name = "VBLNexusBallCore"
                core.Shape = Enum.PartType.Ball
                core.Size = mainOrig.Size
                core.Color = Color3.fromRGB(255, 255, 255)
                core.Material = Enum.Material.Neon
                core.Transparency = 0.15
                core.CastShadow = false; core.CanCollide = false; core.CanTouch = false; core.CanQuery = false
                core.Anchored = false; core.Massless = true
                core.CFrame = ballPart.CFrame
                local w = Instance.new("WeldConstraint"); w.Part0 = ballPart; w.Part1 = core; w.Parent = core
                core.Parent = ballPart
                trackInst(core)
            end
        elseif oldCore then
            oldCore:Destroy()
        end
    else
        if oldSph then oldSph:Destroy() end
        if oldCore then oldCore:Destroy() end
        for _, p in ipairs(hbParts) do
            local orig = Runtime.OrigBallSize[p]
            if orig then
                pcall(function()
                    p.Size = orig.Size
                    p.Transparency = orig.Trans
                    p.CanCollide = orig.Collide
                end)
                Runtime.OrigBallSize[p] = nil
            end
        end
    end
    if State.BallGlow then
        local hl = Instance.new("Highlight")
        hl.Name = "VBLNexusBallFX"
        hl.FillColor = Color3.fromRGB(0, 255, 175)
        hl.OutlineColor = Color3.fromRGB(255, 255, 255)
        hl.FillTransparency = 0.45
        hl.OutlineTransparency = 0.05
        hl.Parent = ballPart
        trackInst(hl)
    end
    if State.SelectedBallSkin then
        pcall(function()
            local clone = State.SelectedBallSkin:Clone()
            clone.Name = "VBLNexusBallSkin"
            local oldSkin = ballPart:FindFirstChild("VBLNexusBallSkin")
            if oldSkin then oldSkin:Destroy() end
            if clone:IsA("BasePart") then
                clone.Anchored = false; clone.CanCollide = false; clone.Massless = true
                clone.CFrame = ballPart.CFrame
                local w = Instance.new("WeldConstraint"); w.Part0 = ballPart; w.Part1 = clone; w.Parent = clone
                clone.Parent = ballPart
            elseif clone:IsA("Model") then
                for _, p in ipairs(clone:GetDescendants()) do
                    if p:IsA("BasePart") then
                        p.Anchored = false; p.CanCollide = false; p.Massless = true
                        local w = Instance.new("WeldConstraint"); w.Part0 = ballPart; w.Part1 = p; w.Parent = p
                    end
                end
                clone:PivotTo(ballPart.CFrame)
                clone.Parent = ballPart
            end
        end)
    end
end

playScoreFXAt = function(pos)
    local tmpl = State.SelectedScoreFX
    if not tmpl then return end
    pcall(function()
        local anchor = Instance.new("Part")
        anchor.Name = "VBLNexusScoreAnchor"
        anchor.Anchored = true; anchor.CanCollide = false; anchor.Transparency = 1
        anchor.Size = Vector3.new(2, 2, 2); anchor.Position = pos
        anchor.Parent = workspace
        trackInst(anchor)
        local clone = tmpl:Clone()
        if clone:IsA("BasePart") then
            clone.Anchored = true; clone.CanCollide = false; clone.CFrame = CFrame.new(pos)
        elseif clone:IsA("Model") then
            for _, p in ipairs(clone:GetDescendants()) do
                if p:IsA("BasePart") then p.Anchored = true; p.CanCollide = false end
            end
            clone:PivotTo(CFrame.new(pos))
        end
        clone.Parent = anchor
        local cleanupSounds = {}
        for _, d in ipairs(clone:GetDescendants()) do
            if d:IsA("ParticleEmitter") then
                if d.Parent and d.Parent:IsA("Folder") then d.Parent = anchor end
                d.Enabled = true
                d:Emit(tonumber(d:GetAttribute("EmitCount")) or 40)
            elseif d:IsA("Sound") then
                local s = d:Clone(); s.Parent = SoundService; s:Play()
                table.insert(cleanupSounds, s)
            end
        end
        task.delay(3.0, function()
            if anchor and anchor.Parent then anchor:Destroy() end
            for _, s in ipairs(cleanupSounds) do if s and s.Parent then s:Destroy() end end
        end)
    end)
end

local function scanGameAssets()
    Runtime.ScoreTemplates = {}
    Runtime.BallTemplates = {}
    local seenS, seenB = {}, {}
    for _, root in ipairs({ ReplicatedStorage }) do
        for _, obj in ipairs(root:GetDescendants()) do
            local pName = obj.Parent and trimLower(obj.Parent.Name) or ""
            local oName = trimLower(obj.Name)
            if (string.find(pName, "score", 1, true) or string.find(pName, "goal", 1, true) or string.find(pName, "celebration", 1, true))
                and (obj:IsA("Model") or obj:IsA("Folder") or obj:IsA("BasePart")) and not seenS[obj.Name] then
                seenS[obj.Name] = true
                table.insert(Runtime.ScoreTemplates, obj)
            elseif (string.find(pName, "ball", 1, true) and (string.find(pName, "skin", 1, true) or string.find(pName, "cosmetic", 1, true) or pName == "balls"))
                and (obj:IsA("Model") or obj:IsA("BasePart")) and not string.find(oName, "hitbox", 1, true) and not seenB[obj.Name] then
                seenB[obj.Name] = true
                table.insert(Runtime.BallTemplates, obj)
            end
        end
    end
    return #Runtime.ScoreTemplates, #Runtime.BallTemplates
end

---------------------------------------------------------------------
-- 3D Court Visualizers (Target Spot + Parabolic Arc + Landing Ring)
---------------------------------------------------------------------
local ScreenGui = trackInst(Instance.new("ScreenGui"))
ScreenGui.Name = UI_NAME
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.IgnoreGuiInset = true
ScreenGui.Parent = guiParent

local AdornFolder = Instance.new("Folder"); AdornFolder.Name = "Adorns"; AdornFolder.Parent = ScreenGui
local TargetDot = Instance.new("CylinderHandleAdornment")
TargetDot.Adornee = workspace.Terrain; TargetDot.Height = 0.14; TargetDot.Radius = 2.1
TargetDot.Color3 = Color3.fromRGB(0, 255, 165); TargetDot.Transparency = 0.25
TargetDot.AlwaysOnTop = true; TargetDot.Visible = false; TargetDot.Parent = AdornFolder

local LandingRing = Instance.new("CylinderHandleAdornment")
LandingRing.Adornee = workspace.Terrain; LandingRing.Height = 0.08; LandingRing.Radius = 2.6; LandingRing.InnerRadius = 2.1
LandingRing.Color3 = Color3.fromRGB(70, 215, 255); LandingRing.Transparency = 0.25
LandingRing.Visible = false; LandingRing.Parent = AdornFolder

local function makeArcPool(thickness)
    local pool = { shown = false }
    for i = 1, 16 do
        local ln = Instance.new("LineHandleAdornment")
        ln.Adornee = workspace.Terrain; ln.Thickness = thickness; ln.Transparency = 0.2
        ln.AlwaysOnTop = true; ln.Visible = false; ln.Parent = AdornFolder
        pool[i] = ln
    end
    return pool
end
local AimArc = makeArcPool(3.5)
local BallArc = makeArcPool(3.0)

-- Ultra-Visible 3D Neon Court Strips (Real glowing floor parts: Green IN-BOUNDS + Gold NET + Cyan 3m + Red OUT + 4 Corner Pads!)
local CourtVisualFolder = trackInst(Instance.new("Folder"))
CourtVisualFolder.Name = "VBLNexusCourt3D"
CourtVisualFolder.Parent = workspace

local function makeNeonStrip(name, col, width, height, trans)
    local p = Instance.new("Part")
    p.Name = name
    p.Material = Enum.Material.Neon
    p.Color = col
    p.Transparency = trans or 0.12
    p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false; p.CastShadow = false
    p.Size = Vector3.new(width, height or 0.12, 1)
    p.Parent = CourtVisualFolder
    return p
end

local CourtBeams = {
    -- 1..4 = Green IN-BOUNDS borders, 5 = Gold NET line, 6..7 = Cyan attack/3m lines
    makeNeonStrip("InTop",   Color3.fromRGB(0, 255, 155), 0.52, 0.14, 0.08),
    makeNeonStrip("InRight", Color3.fromRGB(0, 255, 155), 0.52, 0.14, 0.08),
    makeNeonStrip("InBot",   Color3.fromRGB(0, 255, 155), 0.52, 0.14, 0.08),
    makeNeonStrip("InLeft",  Color3.fromRGB(0, 255, 155), 0.52, 0.14, 0.08),
    makeNeonStrip("NetLine", Color3.fromRGB(255, 220, 55), 0.68, 0.18, 0.05),
    makeNeonStrip("AtkA",    Color3.fromRGB(80, 225, 255), 0.24, 0.08, 0.45),
    makeNeonStrip("AtkB",    Color3.fromRGB(80, 225, 255), 0.24, 0.08, 0.45),
}
local OutBeams = {}
for i = 1, 4 do
    OutBeams[i] = makeNeonStrip("Out" .. i, Color3.fromRGB(255, 55, 80), 0.36, 0.10, 0.28)
end
local CornerPads = {}
for i = 1, 4 do
    local pad = Instance.new("Part")
    pad.Name = "CornerPad" .. i
    pad.Shape = Enum.PartType.Cylinder
    pad.Material = Enum.Material.Neon
    pad.Color = Color3.fromRGB(0, 245, 175)
    pad.Transparency = 0.55
    pad.Size = Vector3.new(0.10, 3.2, 3.2)
    pad.Anchored = true; pad.CanCollide = false; pad.CanTouch = false; pad.CanQuery = false; pad.CastShadow = false
    pad.Parent = CourtVisualFolder
    CornerPads[i] = pad
end

local MarkPins = {}
for i = 1, 3 do
    local pin = Instance.new("CylinderHandleAdornment")
    pin.Adornee = workspace.Terrain
    pin.Height = 0.35; pin.Radius = 1.6
    pin.Color3 = (i == 3) and Color3.fromRGB(255, 65, 90) or Color3.fromRGB(255, 220, 55)
    pin.Transparency = 0.10; pin.AlwaysOnTop = true; pin.Visible = false; pin.Parent = AdornFolder
    MarkPins[i] = pin
end

local function placeBeam(part, a, b, show)
    if not show then
        if part.Transparency < 1 then part.Transparency = 1 end
        return
    end
    local d = b - a
    local len = d.Magnitude
    if len < 0.1 then part.Transparency = 1; return end
    part.Size = Vector3.new(part.Size.X, part.Size.Y, len)
    part.CFrame = CFrame.lookAt((a + b) * 0.5, b)
end

local function getMyFloorPos()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return nil end
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    rp.FilterDescendantsInstances = { char }
    local hit = workspace:Raycast(root.Position + Vector3.new(0, 2, 0), Vector3.new(0, -16, 0), rp)
    local y = hit and hit.Position.Y or (root.Position.Y - 3)
    return Vector3.new(root.Position.X, y, root.Position.Z)
end

local function apply3PointCourt()
    local p1, p2, p3 = Runtime.MarkP1, Runtime.MarkP2, Runtime.MarkP3
    if not (p1 and p2) then return false end
    local netVec = Vector3.new(p2.X - p1.X, 0, p2.Z - p1.Z)
    local width = netVec.Magnitude
    if width < 8 then return false end
    local rawNormal = Vector3.new(-netVec.Z, 0, netVec.X).Unit
    local normal = snapCardinal(rawNormal)
    local center = Vector3.new((p1.X + p2.X) * 0.5, (p1.Y + p2.Y) * 0.5, (p1.Z + p2.Z) * 0.5)
    if p3 then
        -- Account for the ~1.8 stud net collision wall on your side of P1-P2!
        local mySideSign = ((p3 - center):Dot(normal) >= 0) and 1 or -1
        center = center - normal * (mySideSign * 1.8)
        local halfLen = math.abs((p3 - center):Dot(normal))
        if halfLen >= 8 then
            State.FieldLength = math.clamp(math.floor(halfLen * 2 + 0.5), 24, 240)
        end
    end
    State.FieldCenter = center
    State.FloorY = center.Y
    State.FieldWidth = math.clamp(math.floor(width + 0.5), 14, 140)
    State.FieldNormal = normal
    State.CourtLocked = true
    Runtime.ManualCourt = true
    Runtime.NetRef = nil
    Runtime.LockedCorner = nil
    State.ShowCourtBox = true
    Runtime.CourtFlashUntil = os.clock() + 12.0
    State.CourtSource = p3 and "Разметка ПОЛЕ/АУТ ✓" or "Сетка A-B (жми 3)"
    scheduleSaveConfig()
    return true
end

local lastCourtVizKey = ""
local function updateCourtBoxVisual(visible)
    local pins = { Runtime.MarkP1, Runtime.MarkP2, Runtime.MarkP3 }
    for i = 1, 3 do
        if pins[i] and (visible or os.clock() <= Runtime.CourtFlashUntil) then
            MarkPins[i].Visible = true
            MarkPins[i].CFrame = CFrame.new(pins[i] + Vector3.new(0, 0.16, 0)) * CFrame.Angles(math.rad(90), 0, 0)
        elseif MarkPins[i].Visible then
            MarkPins[i].Visible = false
        end
    end
    local show = visible and State.CourtLocked
    local key = show and string.format("%.1f,%.1f,%.1f|%.2f,%.2f|%.0f,%.0f|%.1f",
        State.FieldCenter.X, State.FloorY, State.FieldCenter.Z,
        State.FieldNormal.X, State.FieldNormal.Z, State.FieldWidth, State.FieldLength, State.PixelMargin) or "OFF"
    if key == lastCourtVizKey then return end
    lastCourtVizKey = key

    if not show then
        for i = 1, #CourtBeams do CourtBeams[i].Transparency = 1 end
        for i = 1, 4 do OutBeams[i].Transparency = 1; CornerPads[i].Transparency = 1 end
        return
    end

    local f = State.FieldNormal
    local r = Vector3.new(-f.Z, 0, f.X)
    local hw, hl = State.FieldWidth * 0.5, State.FieldLength * 0.5
    local c = Vector3.new(State.FieldCenter.X, State.FloorY + 0.10, State.FieldCenter.Z)
    local p1 = c + f * hl - r * hw
    local p2 = c + f * hl + r * hw
    local p3 = c - f * hl + r * hw
    local p4 = c - f * hl - r * hw
    local n1 = c - r * hw
    local n2 = c + r * hw
    local atkDist = hl * 0.34
    local a1, a2 = c + f * atkDist - r * hw, c + f * atkDist + r * hw
    local b1, b2 = c - f * atkDist - r * hw, c - f * atkDist + r * hw

    local segs = {
        { p1, p2, 0.08 }, { p2, p3, 0.08 }, { p3, p4, 0.08 }, { p4, p1, 0.08 },
        { n1, n2, 0.04 }, { a1, a2, 0.45 }, { b1, b2, 0.45 },
    }
    for i = 1, #CourtBeams do
        CourtBeams[i].Transparency = segs[i][3]
        placeBeam(CourtBeams[i], segs[i][1], segs[i][2], true)
    end

    -- Red outer Out-of-Bounds perimeter (+4.5 studs outside the playable court)
    local ohw, ohl = hw + 4.5, hl + 4.5
    local o1 = c + f * ohl - r * ohw
    local o2 = c + f * ohl + r * ohw
    local o3 = c - f * ohl + r * ohw
    local o4 = c - f * ohl - r * ohw
    local oSegs = { { o1, o2 }, { o2, o3 }, { o3, o4 }, { o4, o1 } }
    for i = 1, 4 do
        OutBeams[i].Transparency = 0.25
        placeBeam(OutBeams[i], oSegs[i][1], oSegs[i][2], true)
    end

    -- 4 glowing corner pads right inside the 4 corners of the court!
    local pxM = math.clamp(State.PixelMargin, 1.4, 5)
    local pxE, pxD = math.max(4, hw - pxM), math.max(6, hl - pxM)
    local padPos = {
        c + f * pxD - r * pxE,
        c + f * pxD + r * pxE,
        c - f * pxD - r * pxE,
        c - f * pxD + r * pxE,
    }
    for i = 1, 4 do
        CornerPads[i].Transparency = 0.50
        CornerPads[i].CFrame = CFrame.new(padPos[i]) * CFrame.Angles(0, 0, math.rad(90))
    end
end

local function drawArc(pool, from, to, lift, color)
    if not from or not to then
        if pool.shown then
            for i = 1, #pool do pool[i].Visible = false end
            pool.shown = false
        end
        return
    end
    pool.shown = true
    local prev = from
    local n = #pool
    for i = 1, n do
        local t = i / n
        local pt = from:Lerp(to, t) + Vector3.new(0, 4 * lift * t * (1 - t), 0)
        local seg = pt - prev
        local ln = pool[i]
        if seg.Magnitude > 0.05 then
            ln.Visible = true
            ln.Color3 = color
            ln.Length = seg.Magnitude
            ln.CFrame = CFrame.lookAt(prev, pt)
        else
            ln.Visible = false
        end
        prev = pt
    end
end

local function predictLanding(ball, floorY)
    local p, v = ball.Position, ball.AssemblyLinearVelocity
    local g = workspace.Gravity
    local orig = Runtime.OrigBallSize and Runtime.OrigBallSize[ball]
    local r = orig and math.max(0.5, orig.Size.Y * 0.5) or math.max(0.5, math.min(ball.Size.Y * 0.5, 2.2))
    local h = p.Y - floorY - r
    if g <= 0 or h < -0.5 or (h < 0.1 and v.Y <= 0) then return nil end
    h = math.max(h, 0)
    local t = (v.Y + math.sqrt(v.Y * v.Y + 2 * g * h)) / g
    if t <= 0.02 or t > 7 then return nil end
    return Vector3.new(p.X + v.X * t, floorY, p.Z + v.Z * t), t, r
end

---------------------------------------------------------------------
-- BRAND NEW UI: VBL NEXUS v3.0 (Obsidian Glass + Neon Emerald)
---------------------------------------------------------------------
local Theme = {
    BG       = Color3.fromRGB(11, 14, 21),
    Sidebar  = Color3.fromRGB(15, 20, 30),
    Card     = Color3.fromRGB(20, 27, 40),
    CardHover= Color3.fromRGB(26, 35, 52),
    Stroke   = Color3.fromRGB(45, 62, 88),
    Accent   = Color3.fromRGB(0, 235, 155),
    AccentDim= Color3.fromRGB(16, 78, 62),
    Cyan     = Color3.fromRGB(56, 196, 255),
    Danger   = Color3.fromRGB(255, 82, 98),
    Text     = Color3.fromRGB(240, 246, 255),
    Muted    = Color3.fromRGB(135, 154, 182),
}

local function round(inst, r)
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = inst; return c
end
local function stroke(inst, col, th, tr)
    local s = Instance.new("UIStroke"); s.Color = col; s.Thickness = th or 1; s.Transparency = tr or 0.35; s.Parent = inst; return s
end

-- Helper: Universal Touch + Mouse Dragging
local function makeDraggable(dragHandle, targetFrame)
    local dragging, dragInput, startPos, startFramePos = false, nil, nil, nil
    dragHandle.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            startPos = inp.Position
            startFramePos = targetFrame.Position
            inp.Changed:Connect(function()
                if inp.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    dragHandle.InputChanged:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
            dragInput = inp
        end
    end)
    trackConn(UserInputService.InputChanged:Connect(function(inp)
        if dragging and inp == dragInput then
            local delta = inp.Position - startPos
            targetFrame.Position = UDim2.new(
                startFramePos.X.Scale, startFramePos.X.Offset + delta.X,
                startFramePos.Y.Scale, startFramePos.Y.Offset + delta.Y
            )
        end
    end))
end

-- Persistent Floating Toggle Button (ALWAYS stays visible on screen!)
local FloatBtn = Instance.new("TextButton")
FloatBtn.Name = "TogglePill"
FloatBtn.Size = UDim2.fromOffset(62, 34)
FloatBtn.Position = UDim2.new(0, 14, 0, 74)
FloatBtn.BackgroundColor3 = Theme.BG
FloatBtn.Text = "VBL"
FloatBtn.Font = Enum.Font.GothamBlack
FloatBtn.TextSize = 14
FloatBtn.TextColor3 = Theme.Accent
FloatBtn.AutoButtonColor = false
FloatBtn.Parent = ScreenGui
round(FloatBtn, 17)
stroke(FloatBtn, Theme.Accent, 1.5, 0.2)
makeDraggable(FloatBtn, FloatBtn)

-- Compact Quick-Action Bar (Top-center pills for 1-tap toggle in match)
local QuickBar = Instance.new("Frame")
QuickBar.Size = UDim2.fromOffset(296, 32)
QuickBar.AnchorPoint = Vector2.new(0.5, 0)
QuickBar.Position = UDim2.new(0.5, 0, 0, 14)
QuickBar.BackgroundColor3 = Theme.BG
QuickBar.BackgroundTransparency = 0.15
QuickBar.Visible = State.QuickBar
QuickBar.Parent = ScreenGui
round(QuickBar, 16)
stroke(QuickBar, Theme.Stroke, 1, 0.3)
local qLayout = Instance.new("UIListLayout")
qLayout.FillDirection = Enum.FillDirection.Horizontal
qLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
qLayout.VerticalAlignment = Enum.VerticalAlignment.Center
qLayout.Padding = UDim.new(0, 6)
qLayout.Parent = QuickBar

local function addQuickPill(label, getOn, onClick)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(66, 24)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 11
    b.Text = label
    b.AutoButtonColor = false
    b.Parent = QuickBar
    round(b, 12)
    local st = stroke(b, Theme.Stroke, 1, 0.4)
    local function sync()
        local on = getOn()
        b.BackgroundColor3 = on and Theme.Accent or Theme.Card
        b.TextColor3 = on and Theme.BG or Theme.Muted
        st.Color = on and Theme.Accent or Theme.Stroke
    end
    b.MouseButton1Click:Connect(function() onClick(); sync() end)
    sync()
    table.insert(Runtime.UIRefreshers, sync)
    return sync
end

-- Main Window (Compact, auto-scaled for Phone & PC)
local Main = Instance.new("Frame")
Main.Name = "Main"
Main.AnchorPoint = Vector2.new(0.5, 0.5)
Main.Position = UDim2.fromScale(0.5, 0.5)
Main.Size = UDim2.fromOffset(500, 340)
Main.BackgroundColor3 = Theme.BG
Main.ClipsDescendants = true
Main.Parent = ScreenGui
round(Main, 16)
stroke(Main, Theme.Accent, 1.3, 0.45)

local MainScale = Instance.new("UIScale"); MainScale.Parent = Main
local function fitScale()
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(960, 540)
    local s = math.min((vp.X - 24) / 500, (vp.Y - 40) / 340, 1.05)
    MainScale.Scale = math.clamp(s, 0.62, 1.05)
end
fitScale()

-- Top Header Bar
local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 42)
Header.BackgroundColor3 = Theme.Sidebar
Header.BorderSizePixel = 0
Header.Parent = Main
makeDraggable(Header, Main)

local TitleLbl = Instance.new("TextLabel")
TitleLbl.Size = UDim2.new(0, 180, 1, 0)
TitleLbl.Position = UDim2.fromOffset(14, 0)
TitleLbl.BackgroundTransparency = 1
TitleLbl.Font = Enum.Font.GothamBlack
TitleLbl.TextSize = 15
TitleLbl.TextXAlignment = Enum.TextXAlignment.Left
TitleLbl.TextColor3 = Theme.Text
TitleLbl.Text = "VBL NEXUS  <font color=\"#00EB9B\">v3.7</font>"
TitleLbl.RichText = true
TitleLbl.Parent = Header

local StatusBadge = Instance.new("TextLabel")
StatusBadge.Size = UDim2.new(0, 210, 0, 22)
StatusBadge.Position = UDim2.new(1, -264, 0.5, -11)
StatusBadge.BackgroundColor3 = Theme.Card
StatusBadge.Font = Enum.Font.GothamMedium
StatusBadge.TextSize = 11
StatusBadge.TextColor3 = Theme.Accent
StatusBadge.Text = "● Поиск площадки..."
StatusBadge.Parent = Header
round(StatusBadge, 11)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.fromOffset(28, 28)
CloseBtn.Position = UDim2.new(1, -36, 0.5, -14)
CloseBtn.BackgroundColor3 = Theme.Card
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 14
CloseBtn.TextColor3 = Theme.Muted
CloseBtn.Text = "—"
CloseBtn.AutoButtonColor = false
CloseBtn.Parent = Header
round(CloseBtn, 8)

local function setMenuVisible(open)
    Runtime.MenuOpen = open
    if open then
        Main.Visible = true
        fitScale()
        local targetScale = MainScale.Scale
        MainScale.Scale = targetScale * 0.92
        TweenService:Create(MainScale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = targetScale }):Play()
    else
        Main.Visible = false
    end
end
FloatBtn.MouseButton1Click:Connect(function() setMenuVisible(not Runtime.MenuOpen) end)
CloseBtn.MouseButton1Click:Connect(function() setMenuVisible(false) end)

-- Left Sidebar
local Sidebar = Instance.new("Frame")
Sidebar.Size = UDim2.new(0, 122, 1, -42)
Sidebar.Position = UDim2.fromOffset(0, 42)
Sidebar.BackgroundColor3 = Theme.Sidebar
Sidebar.BorderSizePixel = 0
Sidebar.Parent = Main
local SideLayout = Instance.new("UIListLayout")
SideLayout.Padding = UDim.new(0, 6)
SideLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
SideLayout.Parent = Sidebar
local SidePad = Instance.new("UIPadding"); SidePad.PaddingTop = UDim.new(0, 10); SidePad.Parent = Sidebar

-- Content Container
local Content = Instance.new("Frame")
Content.Size = UDim2.new(1, -130, 1, -50)
Content.Position = UDim2.fromOffset(126, 46)
Content.BackgroundTransparency = 1
Content.Parent = Main

local Tabs = {}
local function switchTab(name)
    for k, info in pairs(Tabs) do
        local active = (k == name)
        info.Page.Visible = active
        info.Btn.BackgroundColor3 = active and Theme.AccentDim or Theme.Card
        info.Btn.TextColor3 = active and Theme.Accent or Theme.Muted
        info.Stroke.Color = active and Theme.Accent or Theme.Stroke
        info.Stroke.Transparency = active and 0.15 or 0.55
    end
end

local function createTab(name, icon)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, -14, 0, 36)
    b.BackgroundColor3 = Theme.Card
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.TextColor3 = Theme.Muted
    b.Text = icon .. "  " .. name
    b.AutoButtonColor = false
    b.Parent = Sidebar
    round(b, 10)
    local st = stroke(b, Theme.Stroke, 1, 0.55)

    local page = Instance.new("ScrollingFrame")
    page.Size = UDim2.fromScale(1, 1)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = Theme.Accent
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.Visible = false
    page.Parent = Content

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 7)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = page
    local pad = Instance.new("UIPadding")
    pad.PaddingRight = UDim.new(0, 6); pad.PaddingBottom = UDim.new(0, 10); pad.Parent = page

    Tabs[name] = { Btn = b, Page = page, Stroke = st }
    b.MouseButton1Click:Connect(function() switchTab(name) end)
    return page
end

-- Reusable Clean Controls (Toggle, Slider, Action Button, Cycle Button)
local function addToggle(page, title, subtitle, getVal, setVal)
    local row = Instance.new("TextButton")
    row.Size = UDim2.new(1, 0, 0, subtitle and 48 or 38)
    row.BackgroundColor3 = Theme.Card
    row.Text = ""; row.AutoButtonColor = false
    row.Parent = page
    round(row, 10); stroke(row, Theme.Stroke, 1, 0.55)

    local t = Instance.new("TextLabel")
    t.Size = UDim2.new(1, -64, 0, 18)
    t.Position = UDim2.fromOffset(12, subtitle and 6 or 10)
    t.BackgroundTransparency = 1; t.Font = Enum.Font.GothamBold; t.TextSize = 12
    t.TextXAlignment = Enum.TextXAlignment.Left; t.TextColor3 = Theme.Text; t.Text = title
    t.Parent = row

    if subtitle then
        local sub = Instance.new("TextLabel")
        sub.Size = UDim2.new(1, -64, 0, 14)
        sub.Position = UDim2.fromOffset(12, 26)
        sub.BackgroundTransparency = 1; sub.Font = Enum.Font.Gotham; sub.TextSize = 10
        sub.TextXAlignment = Enum.TextXAlignment.Left; sub.TextColor3 = Theme.Muted; sub.Text = subtitle
        sub.Parent = row
    end

    local track = Instance.new("Frame")
    track.Size = UDim2.fromOffset(40, 22)
    track.Position = UDim2.new(1, -50, 0.5, -11)
    track.BackgroundColor3 = Theme.BG
    track.Parent = row; round(track, 11)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(16, 16)
    knob.Position = UDim2.fromOffset(3, 3)
    knob.BackgroundColor3 = Theme.Muted
    knob.Parent = track; round(knob, 8)

    local function sync()
        local on = getVal()
        track.BackgroundColor3 = on and Theme.Accent or Theme.BG
        knob.BackgroundColor3 = on and Theme.BG or Theme.Muted
        knob.Position = on and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
    end
    row.MouseButton1Click:Connect(function()
        setVal(not getVal())
        scheduleSaveConfig()
        for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
    end)
    sync()
    table.insert(Runtime.UIRefreshers, sync)
    return sync
end

local function addSlider(page, title, minV, maxV, step, getVal, setVal)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, 48)
    card.BackgroundColor3 = Theme.Card
    card.Parent = page; round(card, 10); stroke(card, Theme.Stroke, 1, 0.55)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -70, 0, 18); lbl.Position = UDim2.fromOffset(12, 6)
    lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.TextColor3 = Theme.Text; lbl.Text = title
    lbl.Parent = card

    local valLbl = Instance.new("TextLabel")
    valLbl.Size = UDim2.new(0, 56, 0, 18); valLbl.Position = UDim2.new(1, -66, 0, 6)
    valLbl.BackgroundTransparency = 1; valLbl.Font = Enum.Font.GothamBold; valLbl.TextSize = 11
    valLbl.TextXAlignment = Enum.TextXAlignment.Right; valLbl.TextColor3 = Theme.Accent
    valLbl.Parent = card

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(1, -24, 0, 8); bar.Position = UDim2.fromOffset(12, 31)
    bar.BackgroundColor3 = Theme.BG; bar.Parent = card; round(bar, 4)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.fromScale(0, 1); fill.BackgroundColor3 = Theme.Accent; fill.Parent = bar; round(fill, 4)

    local function updateVisual()
        local v = getVal()
        local frac = math.clamp((v - minV) / math.max(0.001, maxV - minV), 0, 1)
        fill.Size = UDim2.fromScale(frac, 1)
        valLbl.Text = step < 1 and string.format("%.1f", v) or tostring(math.floor(v + 0.5))
    end
    local dragging = false
    local function setFromX(x)
        local frac = math.clamp((x - bar.AbsolutePosition.X) / math.max(1, bar.AbsoluteSize.X), 0, 1)
        local raw = minV + (maxV - minV) * frac
        local snapped = math.floor(raw / step + 0.5) * step
        setVal(math.clamp(snapped, minV, maxV))
        updateVisual()
        scheduleSaveConfig()
    end
    bar.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true; setFromX(inp.Position.X)
        end
    end)
    trackConn(UserInputService.InputChanged:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            setFromX(inp.Position.X)
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
    updateVisual()
end

local function addButtonRow(page, buttons)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 34); row.BackgroundTransparency = 1; row.Parent = page
    local n = #buttons
    for i, def in ipairs(buttons) do
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1 / n, -4, 1, 0)
        b.Position = UDim2.new((i - 1) / n, 2, 0, 0)
        b.BackgroundColor3 = def.Color or Theme.Card
        b.Font = Enum.Font.GothamBold; b.TextSize = 11
        b.TextColor3 = def.TextColor or Theme.Text; b.Text = def.Text
        b.AutoButtonColor = false; b.Parent = row
        round(b, 9); stroke(b, Theme.Stroke, 1, 0.45)
        b.MouseButton1Click:Connect(function()
            def.OnClick(b)
            if not def.NoSave then scheduleSaveConfig() end
        end)
    end
end

---------------------------------------------------------------------
-- Build Tabs
---------------------------------------------------------------------
local TabCombat = createTab("Удары", "◎")
local TabESP    = createTab("ESP", "◈")
local TabVisual = createTab("Визуал", "✦")
local TabMove   = createTab("Движ", "⚡")

-- Live Dashboard Card on Tab 1
local DashCard = Instance.new("TextLabel")
DashCard.Size = UDim2.new(1, 0, 0, 52)
DashCard.BackgroundColor3 = Theme.AccentDim
DashCard.BackgroundTransparency = 0.35
DashCard.Font = Enum.Font.GothamBold; DashCard.TextSize = 11
DashCard.TextColor3 = Theme.Text; DashCard.TextWrapped = true
DashCard.Text = "Площадка: поиск... | Кнопка SET: проверка..."
DashCard.Parent = TabCombat
round(DashCard, 10); stroke(DashCard, Theme.Accent, 1, 0.45)

addToggle(TabCombat, "Auto Corner  (G)", "Поворачивает тело в угол при прыжке (камера стоит)",
    function() return State.AutoCorner end,
    function(v) State.AutoCorner = v; if v and not State.CourtLocked then detectCourt(true) end end)

addToggle(TabCombat, "Auto Tilt (наклон удара)", "Добавляет наклон тела в воздухе как на видео",
    function() return State.AutoTilt end,
    function(v) State.AutoTilt = v end)

local Modes = { "Pixel Mix", "Pixel Corner", "Auto Smart", "Demon Cut", "Line Shot", "Cross Cut", "Left", "Right" }
addButtonRow(TabCombat, {
    {
        Text = "Режим: " .. State.CornerMode,
        Color = Theme.Accent,
        TextColor = Theme.BG,
        OnClick = function(btn)
            local idx = (table.find(Modes, State.CornerMode) or 1) % #Modes + 1
            State.CornerMode = Modes[idx]
            btn.Text = "Режим: " .. State.CornerMode
            Runtime.LockedCorner = nil
        end,
    },
    {
        Text = "Тильт: " .. State.TiltMode,
        OnClick = function(btn)
            local tModes = { "Авто", "В угол A/D", "Вниз S", "Вглубь W" }
            local idx = (table.find(tModes, State.TiltMode) or 1) % #tModes + 1
            State.TiltMode = tModes[idx]
            btn.Text = "Тильт: " .. State.TiltMode
        end,
    },
})

-- 3-Point Exact POLE / OUT Boundary Placer (Always saves to config!)
addButtonRow(TabCombat, {
    {
        Text = "1. Сетка край A",
        Color = Theme.CardHover,
        TextColor = Color3.fromRGB(255, 215, 65),
        OnClick = function(btn)
            local p = getMyFloorPos()
            if p then
                Runtime.MarkP1 = p; Runtime.ManualCourt = true; Runtime.CourtFlashUntil = os.clock() + 15
                btn.Text = "1. Край A ✓"
                if Runtime.MarkP2 then apply3PointCourt() else saveConfigNow() end
            end
        end,
    },
    {
        Text = "2. Сетка край B",
        Color = Theme.CardHover,
        TextColor = Color3.fromRGB(255, 215, 65),
        OnClick = function(btn)
            local p = getMyFloorPos()
            if p then
                Runtime.MarkP2 = p; Runtime.ManualCourt = true; Runtime.CourtFlashUntil = os.clock() + 15
                btn.Text = "2. Край B ✓"
                if Runtime.MarkP1 then apply3PointCourt() else saveConfigNow() end
            end
        end,
    },
    {
        Text = "3. Линия АУТА",
        Color = Color3.fromRGB(70, 24, 34),
        TextColor = Theme.Danger,
        OnClick = function(btn)
            local p = getMyFloorPos()
            if p then
                Runtime.MarkP3 = p; Runtime.ManualCourt = true; Runtime.CourtFlashUntil = os.clock() + 15
                btn.Text = "3. АУТ ✓"
                if Runtime.MarkP1 and Runtime.MarkP2 then
                    apply3PointCourt()
                elseif State.CourtLocked then
                    local hl = math.abs((p - State.FieldCenter):Dot(State.FieldNormal))
                    if hl >= 8 then
                        State.FieldLength = math.clamp(math.floor(hl * 2 + 0.5), 24, 240)
                        State.ShowCourtBox = true
                    end
                    saveConfigNow()
                end
                for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
            end
        end,
    },
})

addButtonRow(TabCombat, {
    {
        Text = "Сетка (я тут)",
        Color = Theme.AccentDim,
        TextColor = Theme.Accent,
        OnClick = function() Runtime.MarkP1 = nil; Runtime.MarkP2 = nil; Runtime.MarkP3 = nil; setCourtManualHere(); saveConfigNow() end,
    },
    {
        Text = "Авто-поле",
        OnClick = function() Runtime.ManualCourt = false; Runtime.MarkP1 = nil; Runtime.MarkP2 = nil; Runtime.MarkP3 = nil; detectCourt(true); Runtime.CourtFlashUntil = os.clock() + 5.0; saveConfigNow() end,
    },
    {
        Text = "Повернуть 90°",
        OnClick = function()
            State.FieldNormal = Vector3.new(-State.FieldNormal.Z, 0, State.FieldNormal.X).Unit
            Runtime.ManualCourt = true; State.CourtLocked = true
            Runtime.LockedCorner = nil
            Runtime.CourtFlashUntil = os.clock() + 5.0
            saveConfigNow()
        end,
    },
})

addButtonRow(TabCombat, {
    { Text = "Ш −", OnClick = function() State.FieldWidth = math.max(20, State.FieldWidth - 2); Runtime.ManualCourt = true; State.CourtLocked = true; Runtime.CourtFlashUntil = os.clock() + 5; saveConfigNow() end },
    { Text = "Ш +", OnClick = function() State.FieldWidth = math.min(100, State.FieldWidth + 2); Runtime.ManualCourt = true; State.CourtLocked = true; Runtime.CourtFlashUntil = os.clock() + 5; saveConfigNow() end },
    { Text = "Д −", OnClick = function() State.FieldLength = math.max(36, State.FieldLength - 4); Runtime.ManualCourt = true; State.CourtLocked = true; Runtime.CourtFlashUntil = os.clock() + 5; saveConfigNow() end },
    { Text = "Д +", OnClick = function() State.FieldLength = math.min(160, State.FieldLength + 4); Runtime.ManualCourt = true; State.CourtLocked = true; Runtime.CourtFlashUntil = os.clock() + 5; saveConfigNow() end },
})

-- Visual green crosshair dot so you SEE the exact pixel where Auto Set taps!
local TapDot = Instance.new("Frame")
TapDot.Size = UDim2.fromOffset(26, 26)
TapDot.AnchorPoint = Vector2.new(0.5, 0.5)
TapDot.BackgroundColor3 = Theme.Accent
TapDot.BackgroundTransparency = 0.25
TapDot.Visible = false
TapDot.ZIndex = 999
TapDot.Parent = ScreenGui
round(TapDot, 13); stroke(TapDot, Color3.new(1, 1, 1), 2, 0)

showTapFeedbackDot = function(sx, sy)
    TapDot.Position = UDim2.fromOffset(sx, sy)
    TapDot.Visible = true
    task.delay(0.35, function() if TapDot and TapDot.Parent then TapDot.Visible = false end end)
end

-- 1-Tap SET Button Picker Banner + Test SET Row
local PickBanner = Instance.new("TextLabel")
PickBanner.Size = UDim2.fromOffset(320, 40)
PickBanner.AnchorPoint = Vector2.new(0.5, 0)
PickBanner.Position = UDim2.new(0.5, 0, 0, 56)
PickBanner.BackgroundColor3 = Theme.Accent
PickBanner.Font = Enum.Font.GothamBlack; PickBanner.TextSize = 13
PickBanner.TextColor3 = Theme.BG
PickBanner.Text = "НАЖМИ ПАЛЬЦЕМ НА КНОПКУ SET В ИГРЕ!"
PickBanner.Visible = false
PickBanner.Parent = ScreenGui
round(PickBanner, 12)

addButtonRow(TabCombat, {
    {
        Text = (State.SavedSetX and "Указать SET (✓)" or "Указать кнопку SET"),
        Color = Theme.AccentDim,
        TextColor = Theme.Accent,
        OnClick = function(btn)
            if Runtime.CapturingSetTap then return end
            Runtime.CapturingSetTap = true
            setMenuVisible(false)
            PickBanner.Visible = true
            local conn
            conn = UserInputService.InputBegan:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
                    conn:Disconnect()
                    local inset = GuiService:GetGuiInset()
                    State.SavedSetRawX = inp.Position.X
                    State.SavedSetRawY = inp.Position.Y
                    State.SavedSetX = inp.Position.X + inset.X
                    State.SavedSetY = inp.Position.Y + inset.Y
                    State.SetInputMode = "Авто (Кнопка)"
                    Runtime.CapturingSetTap = false
                    PickBanner.Visible = false
                    btn.Text = "Указать SET (✓)"
                    saveConfigNow()
                    showTapFeedbackDot(State.SavedSetX, State.SavedSetY)
                    task.delay(0.25, function() setMenuVisible(true) end)
                end
            end)
        end,
    },
    {
        Text = "Способ: " .. (State.SetInputMode or "Авто (Кнопка)"),
        OnClick = function(btn)
            local sModes = { "Авто (Кнопка)", "ПКМ (RMB)", "Клавиша E", "Клавиша Q" }
            local idx = (table.find(sModes, State.SetInputMode) or 1) % #sModes + 1
            State.SetInputMode = sModes[idx]
            btn.Text = "Способ: " .. State.SetInputMode
            saveConfigNow()
        end,
    },
    {
        Text = "Тест SET",
        Color = Theme.CardHover,
        TextColor = Theme.Cyan,
        OnClick = function(btn)
            local ch = LocalPlayer.Character
            local rt = ch and ch:FindFirstChild("HumanoidRootPart")
            local hm = ch and ch:FindFirstChildOfClass("Humanoid")
            local foundBtn = (not State.SavedSetX) and UserInputService.TouchEnabled and findMobileSetBtn() or nil
            if foundBtn then
                pcall(function()
                    local hl = Instance.new("UIStroke")
                    hl.Color = Theme.Cyan; hl.Thickness = 3; hl.Parent = foundBtn
                    task.delay(1.5, function() if hl and hl.Parent then hl:Destroy() end end)
                end)
            end
            local ok = (hm and rt) and triggerSetOnce(hm, rt) or false
            btn.Text = ok and ("SET:" .. string.sub(Runtime.LastSetDiag or "OK", 1, 8)) or "SET ✕"
            task.delay(1.5, function() if btn and btn.Parent then btn.Text = "Тест SET" end end)
        end,
    },
})

-- Nudge placed court box by 2 studs relative to your view (fixes any slight offset!)
local function nudgeCourt(fwdAmt, rightAmt)
    local cam = workspace.CurrentCamera
    local look = cam and cam.CFrame.LookVector or State.FieldNormal
    local f = snapCardinal(look)
    local r = Vector3.new(-f.Z, 0, f.X)
    State.FieldCenter = State.FieldCenter + f * fwdAmt + r * rightAmt
    State.CourtLocked = true; Runtime.ManualCourt = true
    Runtime.LockedCorner = nil; Runtime.CourtFlashUntil = os.clock() + 5
    scheduleSaveConfig()
end
addButtonRow(TabCombat, {
    { Text = "Сдвиг ←", OnClick = function() nudgeCourt(0, -2) end },
    { Text = "Сдвиг →", OnClick = function() nudgeCourt(0,  2) end },
    { Text = "Сдвиг ↑", OnClick = function() nudgeCourt( 2, 0) end },
    { Text = "Сдвиг ↓", OnClick = function() nudgeCourt(-2, 0) end },
})

addToggle(TabCombat, "Auto Set  (F)  •  Только на земле", "Просто жмёт кнопку SET когда мяч летит (без клавиш ПК на тел.)",
    function() return State.AutoSet end,
    function(v) State.AutoSet = v; Runtime.HasSetFlight = false end)

addToggle(TabCombat, "Авто Shift Lock (опционально)", "ВКЛ = поворачивает камеру с Shift Lock; ВЫКЛ = камера стоит",
    function() return State.AutoShiftLock end,
    function(v) State.AutoShiftLock = v; if not v then releaseShiftLock() end end)

addToggle(TabCombat, "Плавный поворот (Smooth)", "ВЫКЛ = мгновенный точный поворот при ударе",
    function() return State.SmoothTurn end,
    function(v) State.SmoothTurn = v end)

addSlider(TabCombat, "Дистанция удара (HitRange)", 10, 28, 1,
    function() return State.HitRange end, function(v) State.HitRange = v end)
addSlider(TabCombat, "Отступ Pixel Corner (стады)", 1.5, 5.0, 0.1,
    function() return State.PixelMargin end, function(v) State.PixelMargin = v end)
addSlider(TabCombat, "Дальность Auto Set (оптим. 9–12)", 5, 22, 1,
    function() return State.SetRange end, function(v) State.SetRange = v end)

-- Tab 2: ESP & Guides
addToggle(TabESP, "Линия цели удара", "Показывает выбранный угол и траекторию",
    function() return State.AimGuide end, function(v) State.AimGuide = v end)
addToggle(TabESP, "Показать ПОЛЕ / АУТ (3D)", "Зелёный = ПОЛЕ, Красный = АУТ, Жёлтый = сетка",
    function() return State.ShowCourtBox end, function(v) State.ShowCourtBox = v end)
addToggle(TabESP, "Место падения мяча (In/Out)", "Голубой = в поле, Красный = АУТ",
    function() return State.LandingRing end, function(v) State.LandingRing = v end)
addToggle(TabESP, "Зелёная подсветка игроков (ESP)", "Неоновый контур игроков как на видео",
    function() return State.PlayerESP end, function(v) State.PlayerESP = v; refreshAllPlayerESP() end)
addToggle(TabESP, "Подсветка мяча (Neon Glow)", "Выделяет мяч ярким неоновым контуром",
    function() return State.BallGlow end,
    function(v)
        State.BallGlow = v
        for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
    end)
addToggle(TabESP, "Хитбокс / Зона мяча", "Расширенная сфера вокруг мяча (больше / меньше)",
    function() return State.BallSphere end,
    function(v)
        State.BallSphere = v
        for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
    end)
addButtonRow(TabESP, {
    {
        Text = "Размер −2",
        OnClick = function()
            State.BallSphereSize = math.clamp(State.BallSphereSize - 2, 4, 45)
            State.BallSphere = true
            for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
            for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
        end,
    },
    {
        Text = "Размер +2",
        Color = Theme.AccentDim,
        TextColor = Theme.Accent,
        OnClick = function()
            State.BallSphereSize = math.clamp(State.BallSphereSize + 2, 4, 45)
            State.BallSphere = true
            for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
            for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
        end,
    },
    {
        Text = "Сброс (12)",
        OnClick = function()
            State.BallSphereSize = 12
            for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
            for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
        end,
    },
})
addSlider(TabESP, "Размер зоны мяча (4 – 45)", 4, 45, 1,
    function() return State.BallSphereSize end,
    function(v)
        State.BallSphereSize = v
        for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
    end)
addSlider(TabESP, "Прозрачность сферы", 0.45, 0.99, 0.02,
    function() return State.BallSphereTrans end,
    function(v)
        State.BallSphereTrans = v
        for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
    end)
addToggle(TabESP, "Верхняя панель быстрых кнопок", "CORNER / TILT / SET / ПОЛЕ поверх экрана",
    function() return State.QuickBar end, function(v) State.QuickBar = v; QuickBar.Visible = v end)

-- Tab 3: Visuals — Real 3D Korblox + Avatar Skin Catalog + Custom Roblox ID Builder + Game FX
addToggle(TabVisual, "Real Korblox Right (3D меш)", "Настоящая 3D-нога Korblox Deathspeaker (R15 и R6)",
    function() return State.KorbloxR end, function(v) State.KorbloxR = v; refreshAvatarVisuals() end)
addToggle(TabVisual, "Real Korblox Left (3D меш)", "Настоящая 3D-нога Korblox на левую ногу",
    function() return State.KorbloxL end, function(v) State.KorbloxL = v; refreshAvatarVisuals() end)
addToggle(TabVisual, "Headless (без головы)", "Скрывает голову и лицо, сохраняя волосы и шапки",
    function() return State.Headless end, function(v) State.Headless = v; refreshAvatarVisuals() end)
addToggle(TabVisual, "Emerald Halo (нимб)", nil,
    function() return State.Halo end, function(v) State.Halo = v; refreshAvatarVisuals() end)

-- Hats Catalog (Real Roblox Meshes)
addButtonRow(TabVisual, {
    { Text = "Valkyrie", OnClick = function() State.SelectedHat = (State.SelectedHat == "Valkyrie") and nil or "Valkyrie"; refreshAvatarVisuals() end },
    { Text = "Violet Valk", OnClick = function() State.SelectedHat = (State.SelectedHat == "VioletValk") and nil or "VioletValk"; refreshAvatarVisuals() end },
    { Text = "Dominus", OnClick = function() State.SelectedHat = (State.SelectedHat == "Dominus") and nil or "Dominus"; refreshAvatarVisuals() end },
    { Text = "Снять шапку", OnClick = function() State.SelectedHat = nil; refreshAvatarVisuals() end },
})

-- Faces Catalog (Real Roblox Catalog IDs)
addButtonRow(TabVisual, {
    { Text = "SSHF Лицо", OnClick = function() State.SelectedFaceId = 494291269; refreshAvatarVisuals() end },
    { Text = "Vampire", OnClick = function() State.SelectedFaceId = 2409285794; refreshAvatarVisuals() end },
    { Text = "Beast Mode", OnClick = function() State.SelectedFaceId = 128992838; refreshAvatarVisuals() end },
    { Text = "Stitchface", OnClick = function() State.SelectedFaceId = 8329679; refreshAvatarVisuals() end },
})

-- Skin Tone Presets
addButtonRow(TabVisual, {
    { Text = "Светлый", OnClick = function() State.SelectedSkinColor = Color3.fromRGB(245, 205, 175); refreshAvatarVisuals() end },
    { Text = "Загар", OnClick = function() State.SelectedSkinColor = Color3.fromRGB(204, 142, 105); refreshAvatarVisuals() end },
    { Text = "Тёмный", OnClick = function() State.SelectedSkinColor = Color3.fromRGB(106, 68, 48); refreshAvatarVisuals() end },
    { Text = "Чёрный", OnClick = function() State.SelectedSkinColor = Color3.fromRGB(24, 24, 30); refreshAvatarVisuals() end },
    { Text = "Свой тон", OnClick = function() State.SelectedSkinColor = nil; refreshAvatarVisuals() end },
})

-- Custom Roblox Skin Builder (Enter ANY Roblox Catalog ID!)
local IdBox = Instance.new("TextBox")
IdBox.Size = UDim2.new(1, 0, 0, 34)
IdBox.BackgroundColor3 = Theme.Card
IdBox.Font = Enum.Font.GothamBold; IdBox.TextSize = 12
IdBox.TextColor3 = Theme.Text
IdBox.PlaceholderText = "Введи любой Roblox ID (шапка / волосы / одежда / лицо)..."
IdBox.PlaceholderColor3 = Theme.Muted
IdBox.Text = ""; IdBox.ClearTextOnFocus = false
IdBox.Parent = TabVisual
round(IdBox, 9); stroke(IdBox, Theme.Accent, 1, 0.5)

addButtonRow(TabVisual, {
    {
        Text = "+ Аксессуар",
        Color = Theme.AccentDim,
        TextColor = Theme.Accent,
        OnClick = function(btn)
            local num = tonumber(IdBox.Text:match("%d+"))
            if num then
                table.insert(State.CustomAccessoryIds, num)
                refreshAvatarVisuals()
                btn.Text = "Надето ✓"
                task.delay(1.2, function() if btn and btn.Parent then btn.Text = "+ Аксессуар" end end)
            end
        end,
    },
    {
        Text = "+ Футболка",
        OnClick = function()
            local num = tonumber(IdBox.Text:match("%d+"))
            if num then State.SelectedShirtId = num; refreshAvatarVisuals() end
        end,
    },
    {
        Text = "+ Штаны",
        OnClick = function()
            local num = tonumber(IdBox.Text:match("%d+"))
            if num then State.SelectedPantsId = num; refreshAvatarVisuals() end
        end,
    },
    {
        Text = "+ Лицо",
        OnClick = function()
            local num = tonumber(IdBox.Text:match("%d+"))
            if num then State.SelectedFaceId = num; refreshAvatarVisuals() end
        end,
    },
})

local ScanListFrame = Instance.new("Frame")
ScanListFrame.Size = UDim2.new(1, 0, 0, 0)
ScanListFrame.AutomaticSize = Enum.AutomaticSize.Y
ScanListFrame.BackgroundTransparency = 1
ScanListFrame.Parent = TabVisual
local ScanLayout = Instance.new("UIListLayout"); ScanLayout.Padding = UDim.new(0, 5); ScanLayout.Parent = ScanListFrame

local function rebuildScanList()
    for _, c in ipairs(ScanListFrame:GetChildren()) do
        if c:IsA("GuiObject") then c:Destroy() end
    end
    for i = 1, math.min(#Runtime.ScoreTemplates, 18) do
        local tmpl = Runtime.ScoreTemplates[i]
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, 0, 0, 30); b.BackgroundColor3 = Theme.Card
        b.Font = Enum.Font.GothamBold; b.TextSize = 11; b.TextColor3 = Theme.Accent
        b.Text = "✦ Goal FX: " .. tmpl.Name; b.AutoButtonColor = false; b.Parent = ScanListFrame
        round(b, 8); stroke(b, Theme.Stroke, 1, 0.5)
        b.MouseButton1Click:Connect(function()
            State.SelectedScoreFX = tmpl
            local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if root then playScoreFXAt(root.Position + Vector3.new(0, 2, 0)) end
        end)
    end
    for i = 1, math.min(#Runtime.BallTemplates, 18) do
        local tmpl = Runtime.BallTemplates[i]
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, 0, 0, 30); b.BackgroundColor3 = Theme.Card
        b.Font = Enum.Font.GothamBold; b.TextSize = 11; b.TextColor3 = Theme.Cyan
        b.Text = "◉ Ball Skin: " .. tmpl.Name; b.AutoButtonColor = false; b.Parent = ScanListFrame
        round(b, 8); stroke(b, Theme.Stroke, 1, 0.5)
        b.MouseButton1Click:Connect(function()
            State.SelectedBallSkin = tmpl
            for _, part in pairs(Runtime.ActiveBalls) do applyBallVisuals(part) end
        end)
    end
end

addButtonRow(TabVisual, {
    {
        Text = "Сканировать скины и Goal FX",
        Color = Theme.Accent,
        TextColor = Theme.BG,
        OnClick = function(btn)
            local ns, nb = scanGameAssets()
            btn.Text = string.format("Найдено: %d FX / %d мячей", ns, nb)
            rebuildScanList()
        end,
    },
    {
        Text = "Сбросить весь скин",
        Color = Color3.fromRGB(70, 24, 34),
        TextColor = Theme.Danger,
        OnClick = function()
            State.SelectedScoreFX = nil; State.SelectedBallSkin = nil
            State.Headless = false; State.KorbloxR = false; State.KorbloxL = false; State.Halo = false
            State.SelectedHat = nil; State.SelectedFaceId = nil
            State.SelectedShirtId = nil; State.SelectedPantsId = nil
            State.SelectedSkinColor = nil; State.CustomAccessoryIds = {}
            refreshAvatarVisuals()
            for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
        end,
    },
})

-- Tab 4: Movement & Performance
addToggle(TabMove, "Auto Jump к мячу", "Авто-прыжок, когда мяч над тобой в радиусе удара",
    function() return State.AutoJump end, function(v) State.AutoJump = v end)
addToggle(TabMove, "Ускорение бега (WalkSpeed)", nil,
    function() return State.CustomSpeed end,
    function(v)
        State.CustomSpeed = v
        local h = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if h and not v then h.WalkSpeed = 16 end
    end)
addSlider(TabMove, "Скорость бега", 16, 40, 1,
    function() return State.WalkSpeed end, function(v) State.WalkSpeed = v end)
addToggle(TabMove, "Высота прыжка (JumpPower)", nil,
    function() return State.CustomJump end,
    function(v)
        State.CustomJump = v
        local h = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if h and not v then h.JumpPower = 50 end
    end)
addSlider(TabMove, "Сила прыжка", 50, 100, 1,
    function() return State.JumpPower end, function(v) State.JumpPower = v end)

addButtonRow(TabMove, {
    {
        Text = "Сохранить настройки",
        Color = Theme.Accent,
        TextColor = Theme.BG,
        OnClick = function(btn)
            local ok = saveConfigNow()
            btn.Text = ok and "Сохранено ✓" or "Нет writefile"
            task.delay(1.5, function() if btn and btn.Parent then btn.Text = "Сохранить настройки" end end)
        end,
    },
    {
        Text = "Сбросить конфиг",
        NoSave = true,
        OnClick = function(btn)
            if type(delfile) == "function" then pcall(delfile, CONFIG_FILE) end
            Runtime.ManualCourt = false; State.CourtLocked = false
            btn.Text = "Сброшено ✓"
            task.delay(1.5, function() if btn and btn.Parent then btn.Text = "Сбросить конфиг" end end)
        end,
    },
})

addButtonRow(TabMove, {
    {
        Text = "Буст FPS (убрать тени)",
        OnClick = function(btn)
            State.LowGFX = true
            pcall(function()
                local L = game:GetService("Lighting")
                L.GlobalShadows = false
                L.FogEnd = 1e6
                settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
            end)
            btn.Text = "FPS Буст: ВКЛ"
        end,
    },
    {
        Text = "Выгрузить скрипт",
        NoSave = true,
        Color = Theme.Danger,
        TextColor = Theme.Text,
        OnClick = function() pcall(env.__VBLHubCleanup) end,
    },
})

-- Wire Top Quick Bar Pills
addQuickPill("CORNER", function() return State.AutoCorner end, function()
    State.AutoCorner = not State.AutoCorner
    if State.AutoCorner and not State.CourtLocked then detectCourt(true) end
    for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
end)
addQuickPill("TILT", function() return State.AutoTilt end, function()
    State.AutoTilt = not State.AutoTilt
    for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
end)
addQuickPill("SET", function() return State.AutoSet end, function()
    State.AutoSet = not State.AutoSet
    Runtime.HasSetFlight = false
    for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
end)
addQuickPill("ПОЛЕ", function() return State.CourtLocked end, function()
    setCourtManualHere()
    for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
end)

switchTab("Удары")
if not Runtime.ManualCourt then detectCourt(true) end
refreshAvatarVisuals()
if State.PlayerESP then refreshAllPlayerESP() end

---------------------------------------------------------------------
-- Main Lightweight Heartbeat Loop
---------------------------------------------------------------------
trackConn(RunService.Heartbeat:Connect(function()
    local now = os.clock()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root or not hum or hum.Health <= 0 then
        Runtime.AimDir = nil; Runtime.TiltDir = nil
        drawArc(AimArc); drawArc(BallArc)
        TargetDot.Visible = false; LandingRing.Visible = false
        releaseShiftLock()
        return
    end

    if State.CustomSpeed and hum.WalkSpeed ~= State.WalkSpeed then hum.WalkSpeed = State.WalkSpeed end
    if State.CustomJump then
        hum.UseJumpPower = true
        if hum.JumpPower ~= State.JumpPower then hum.JumpPower = State.JumpPower end
    end

    -- Auto-rescan court every 2.5s if not locked yet
    if not State.CourtLocked and (now - Runtime.LastCourtScan) >= 2.5 then
        detectCourt(false)
    elseif State.CourtLocked and not Runtime.ManualCourt and not isWithinCourt(root.Position, 24) then
        State.CourtLocked = false
        State.CourtSource = "Поиск..."
    end

    local ball, ballDist = getClosestBall(root.Position)
    local humState = hum:GetState()
    local isAirborne = (humState == Enum.HumanoidStateType.Jumping or humState == Enum.HumanoidStateType.Freefall)

    -- Show 3D court box while toggled ON or for 5s after setting/tuning court
    updateCourtBoxVisual(State.ShowCourtBox or now <= Runtime.CourtFlashUntil)

    -- Reset Auto Set flight latch when ball flies away or launches upward after set
    if ball then
        if Runtime.SetBall ~= ball then
            Runtime.SetBall = ball
            Runtime.HasSetFlight = false
        elseif Runtime.HasSetFlight and (ballDist > (State.SetRange + 5)
            or (ball.AssemblyLinearVelocity.Y > 18 and (now - Runtime.LastSetClock) > 0.45)) then
            Runtime.HasSetFlight = false
        end
    end

    -- Landing ring & In/Out arc
    if ball and State.LandingRing then
        local fy = State.CourtLocked and State.FloorY or (root.Position.Y - 3)
        local land, eta, r = predictLanding(ball, fy)
        if land then
            local isOut = State.CourtLocked and not isInBounds(land)
            Runtime.LastLandingOut = State.CourtLocked and isOut or nil
            local col = isOut and Theme.Danger or Theme.Cyan
            LandingRing.Visible = true
            LandingRing.Color3 = col
            LandingRing.CFrame = CFrame.new(land + Vector3.new(0, 0.08, 0)) * CFrame.Angles(math.rad(90), 0, 0)
            drawArc(BallArc, ball.Position, land + Vector3.new(0, r, 0), workspace.Gravity * eta * eta / 8, col)
        else
            Runtime.LastLandingOut = nil
            LandingRing.Visible = false
            drawArc(BallArc)
        end
    else
        Runtime.LastLandingOut = nil
        LandingRing.Visible = false
        drawArc(BallArc)
    end

    -- Auto Jump
    if ball and State.AutoJump and not isAirborne and (now - Runtime.LastJumpClock) > 0.6 then
        local dy = ball.Position.Y - root.Position.Y
        if ballDist <= State.HitRange and dy >= 4 and dy <= 18 then
            Runtime.LastJumpClock = now
            hum.Jump = true
        end
    end

    -- Keep expanded ball hitbox synced if the game resets ball size mid-rally
    if ball and State.BallSphere then
        local targetSz = math.clamp(State.BallSphereSize, 4, 45)
        if math.abs(ball.Size.X - targetSz) > 0.5 or not ball:FindFirstChild("VBLNexusBallSphere") then
            applyBallVisuals(ball)
        end
    end

    -- Auto Set (strictly grounded, optimal standing contact window!)
    local grounded = isGroundedForSet(hum, root, now)
    if State.AutoSet and grounded and not isAirborne and ball then
        local rel = ball.Position - root.Position
        local horiz = Vector3.new(rel.X, 0, rel.Z).Magnitude
        local vel = ball.AssemblyLinearVelocity - root.AssemblyLinearVelocity
        local leadT = math.clamp(-rel:Dot(vel) / math.max(vel:Dot(vel), 0.01), 0, 0.09)
        local predRel = rel + vel * leadT
        local predHoriz = Vector3.new(predRel.X, 0, predRel.Z).Magnitude
        local inRange = (horiz <= State.SetRange) or (predHoriz <= State.SetRange)
        local goodHeight = (rel.Y >= -3.0 and rel.Y <= 10.0) or (predRel.Y >= -2.5 and predRel.Y <= 9.8)
        local fallingOrClose = (ball.AssemblyLinearVelocity.Y <= 5) or (horiz <= 7.0)
        if inRange and goodHeight and fallingOrClose and not Runtime.HasSetFlight and (now - Runtime.LastSetClock) > 0.35 then
            Runtime.LastSetClock = now
            Runtime.HasSetFlight = triggerSetOnce(hum, root)
        end
    end

    -- Auto Corner + Auto Tilt (Steady Camera by default, 0ms jump-lock, zero mid-air jitter!)
    local spikeActive = false
    if State.AutoCorner then
        local justJumped = isAirborne and not Runtime.WasAirborne
        if not Runtime.LockedCorner or justJumped or (not isAirborne and (now - Runtime.LastHudUpdate) >= 0.25) then
            local target, powerStyle, cornerName, cornerSide = computeCornerTarget(root.Position, justJumped)
            Runtime.LockedCorner = target
            Runtime.IsPowerStyle = powerStyle
            Runtime.LockedCornerName = cornerName or ""
            Runtime.LockedCornerSide = cornerSide or 1
        end
        Runtime.WasAirborne = isAirborne

        local target = Runtime.LockedCorner
        local ballNearAir = isAirborne and ((ball and ballDist <= (State.HitRange + 14)) or (not ball))
        if ballNearAir then
            Runtime.SpikeHoldUntil = now + 0.22
        end
        spikeActive = isAirborne or (now <= Runtime.SpikeHoldUntil)

        if target and State.AimGuide then
            local from = (ball and ballDist <= 22) and ball.Position or (root.Position + Vector3.new(0, 3.6, 0))
            local spotPos = Vector3.new(target.X, State.FloorY + 0.08, target.Z)
            TargetDot.Visible = true
            TargetDot.Color3 = spikeActive and Theme.Accent or Color3.fromRGB(255, 205, 70)
            TargetDot.CFrame = CFrame.new(spotPos) * CFrame.Angles(math.rad(90), 0, 0)
            drawArc(AimArc, from, spotPos, math.clamp((spotPos - from).Magnitude * 0.08, 1.5, 7), TargetDot.Color3)
        else
            TargetDot.Visible = false
            drawArc(AimArc)
        end

        if spikeActive and target then
            -- Predict ball position +0.09s ahead so moving sets align right into the target corner!
            local origin = root.Position
            if ball and ballDist <= 22 then
                local bv = ball.AssemblyLinearVelocity
                origin = ball.Position + Vector3.new(bv.X, 0, bv.Z) * 0.09
            end
            local flat = Vector3.new(target.X - origin.X, 0, target.Z - origin.Z)
            local distToTgt = flat.Magnitude
            if distToTgt > 0.5 then
                local dir = flat.Unit
                local rightDir = Vector3.new(-dir.Z, 0, dir.X)
                Runtime.AimDir = dir
                Runtime.UseCamAim = State.AutoShiftLock
                if State.AutoTilt then
                    local tMode = State.TiltMode
                    local sideVec = rightDir * (Runtime.LockedCornerSide or 1)
                    local tilt
                    if tMode == "Вниз S" then
                        tilt = -dir
                    elseif tMode == "Вглубь W" then
                        tilt = dir
                    elseif tMode == "В угол A/D" then
                        tilt = sideVec
                    else
                        -- Smart Auto Tilt: S-dip near net/short/power, A/D angled lean mid-court, W-push backrow!
                        local nearNet = State.CourtLocked and math.abs(courtSide(root.Position)) <= 13
                        if distToTgt < 26 or nearNet or Runtime.IsPowerStyle then
                            tilt = (-dir * 0.72 + sideVec * 0.68)
                        elseif distToTgt > 38 then
                            tilt = (dir * 0.75 + sideVec * 0.65)
                        else
                            tilt = (sideVec * 0.85 - dir * 0.35)
                        end
                    end
                    Runtime.TiltDir = tilt.Magnitude > 0.05 and tilt.Unit or dir
                else
                    Runtime.TiltDir = nil
                end
                setShiftLock(State.AutoShiftLock)
            end
        end
    else
        Runtime.WasAirborne = false
        Runtime.LockedCorner = nil
        TargetDot.Visible = false
        drawArc(AimArc)
    end

    if not spikeActive then
        Runtime.AimDir = nil
        Runtime.TiltDir = nil
        setShiftLock(false)
        if Runtime.TurnedHum == hum then
            hum.AutoRotate = true
            Runtime.TurnedHum = nil
        end
    end

    -- Update HUD status every 0.25s (zero allocations when closed)
    if (now - Runtime.LastHudUpdate) >= 0.25 then
        Runtime.LastHudUpdate = now
        if Runtime.MenuOpen then
            fitScale()
            local setStatus = (State.SavedSetX and "Привязан тапом ✓")
                or (UserInputService.TouchEnabled and (findMobileSetBtn() and "Кнопка SET ✓" or "Жми 'Указать SET'") or "ПКМ (RMB)")
            local ballTxt = ball and string.format("Мяч: %d ст", math.floor(ballDist + 0.5)) or "Нет мяча"
            if Runtime.LastLandingOut == true then
                StatusBadge.Text = "● АУТ!  •  " .. ballTxt
                StatusBadge.TextColor3 = Theme.Danger
            elseif Runtime.LastLandingOut == false then
                StatusBadge.Text = "● В ПОЛЕ  •  " .. ballTxt
                StatusBadge.TextColor3 = Theme.Accent
            else
                StatusBadge.Text = "● " .. State.CourtSource .. "  •  " .. ballTxt
                StatusBadge.TextColor3 = Theme.Accent
            end
            DashCard.Text = string.format(
                "Поле: %s (%.0f×%.0f)  •  Цель: %s\nAuto Set: %s  •  Тильт: %s  •  Режим: %s",
                State.CourtSource, State.FieldWidth, State.FieldLength,
                Runtime.LockedCornerName ~= "" and Runtime.LockedCornerName or "—",
                setStatus, State.AutoTilt and State.TiltMode or "ВЫКЛ", State.CornerMode
            )
        end
    end
end))

-- Keyboard Hotkeys (PC)
trackConn(UserInputService.InputBegan:Connect(function(inp, gp)
    if gp then return end
    if inp.KeyCode == State.ToggleKey then
        setMenuVisible(not Runtime.MenuOpen)
    elseif inp.KeyCode == State.CornerKey then
        State.AutoCorner = not State.AutoCorner
        if State.AutoCorner and not State.CourtLocked then detectCourt(true) end
        for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
    elseif inp.KeyCode == State.SetKey then
        State.AutoSet = not State.AutoSet
        Runtime.HasSetFlight = false
        for _, fn in ipairs(Runtime.UIRefreshers) do fn() end
    end
end))
