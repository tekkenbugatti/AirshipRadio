-- AirshipRadio.luau  (v4 - "KESTREL" airship)
-- Local script. Puts an "Airship Radio" tool in your Backpack.
-- Press LMB with the radio equipped: the KESTREL airship flies in, descends and lands in
-- front of you with its rear ramp down. Walk up the ramp and press E at the pilot seat.
-- Pilot: W/S thrust, A/D turn, Q/E lift, P autopilot, G autopilot mode, Space to stand up.
-- Autopilot modes: circle the map, straight line, figure 8, patrol back and forth.
-- Walking into the cabin turns autopilot on. Turning autopilot off in the air lands the ship slowly.
-- E near the rear door opens/closes the ramp (also in the air). R near the door grabs/lets go of the rope.
-- On the rope: W reels in, S reels out.
-- Stand on the lift pad in the middle of the cabin and press E to ride up to the roof.
-- Taking damage inside the ship adds 150 to the airship speed.
-- LMB with the radio recalls the ship.
--
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer

-- ===========================================================================
-- Config
-- ===========================================================================
local COL = {
    hull    = Color3.fromRGB(22, 27, 38),
    hull2   = Color3.fromRGB(36, 43, 58),
    armor   = Color3.fromRGB(68, 80, 98),
    dark    = Color3.fromRGB(10, 13, 19),
    steel   = Color3.fromRGB(92, 104, 120),
    inWall  = Color3.fromRGB(32, 38, 52),
    inFloor = Color3.fromRGB(20, 24, 34),
    inTrim  = Color3.fromRGB(54, 64, 82),
    cyan    = Color3.fromRGB(0, 215, 255),
    cyanHot = Color3.fromRGB(175, 242, 255),
    amber   = Color3.fromRGB(255, 168, 40),
    green   = Color3.fromRGB(110, 255, 160),
    white   = Color3.fromRGB(232, 240, 250),
    glass   = Color3.fromRGB(240, 240, 240),
    seat    = Color3.fromRGB(40, 46, 62),
    seatLt  = Color3.fromRGB(70, 82, 104),
}

local SPAWN_FAR      = 95    -- studs behind the player where the ship appears
local SPAWN_UP       = 135   -- studs above the landing point where the ship appears
local HOVER_UP       = 22    -- pause height above the landing point before it sets down
local APPROACH_SPEED = 85
local APPROACH_ACCEL = 5     -- gain per second when the ship is called
local DESCEND_TIME   = 3.2
local LAND_DIST      = 34    -- ship center distance in front of the player
local PILOT_YAW_RATE = 0.9
local PILOT_MAX_SPD  = 50
local PILOT_LIFT_SPD = 16
local AUTO_SPEED     = 50    -- autopilot circle speed (studs/s)
local DAMAGE_BOOST   = 150   -- extra speed when you take damage inside the ship
local LIFT_SPEED     = 6.5   -- elevator travel speed (studs/s)
local BOB_AMP        = 0.4   -- hover bob height (studs)
local BOB_SPEED      = 1.5   -- hover bob rate (radians/s)
local AUTOLAND_SINK  = 7     -- slow descent speed when autopilot is switched off in the air
local ROPE_ANCHOR_LOCAL = Vector3.new(0, 2.15, -23.2) -- rope exit at the top of the rear door
local ROPE_HAND_UP   = 2.2   -- hands above the root when hanging
local ROPE_HANG_BACK = 6.6   -- hang behind the open ramp
local ROPE_START     = 8     -- rope length on attach
local ROPE_MIN       = 2.5
local ROPE_MAX       = 45
local ROPE_SPEED     = 11    -- reel speed (studs/s)
local ROPE_CLIMB_LEN = 4.2   -- at or below this rope length you can step back aboard

-- Sound effects (Roblox Creator Store audio, verified to load in game)
local SFX = {
    engine      = "rbxassetid://95401030838143", -- airship engines loop
    radioBeep   = "rbxassetid://127997181362733", -- radio beep
    radioStatic = "rbxassetid://131562964387986", -- radio static loop
    liftMotor   = "rbxassetid://140381371832781", -- lift motor loop
    liftDing    = "rbxassetid://18192219147",    -- elevator ding
    ping        = "rbxassetid://6011559008",     -- sonar ping
}

local function makeSound(parent, id, name, volume, loop, minDist, maxDist)
    local s = Instance.new("Sound")
    s.Name = name
    s.SoundId = id
    s.Volume = volume
    s.Looped = loop
    s.RollOffMinDistance = minDist or 10
    s.RollOffMaxDistance = maxDist or 100
    s.Parent = parent
    return s
end

-- Ship geometry (local coords: +Z = nose, +Y = up)
local G = {
    landOffset = 6.3,     -- root height above ground when landed (gear feet at ground)
    deckY = -4.0,         -- interior floor surface
    rampLen = 6.6,
    rampHinge = CFrame.new(0, -4.0, -22.8),
}
G.floorClear = G.landOffset + G.deckY                       -- 2.3: deck height above ground when landed
G.rampAngle = math.acos(-G.floorClear / G.rampLen)         -- rear ramp swing angle when open

local SMOOTH = Enum.Material.SmoothPlastic
local METAL  = Enum.Material.Metal
local NEON   = Enum.Material.Neon
local GLASS  = Enum.Material.Glass

-- ===========================================================================
-- State
-- ===========================================================================
local shipRef = nil
local radioRef = nil
local hud = nil
local conn = nil
local requestShip -- forward declaration (used by the radio tool)

-- ===========================================================================
-- Small helpers
-- ===========================================================================
local function wrapAngle(a)
    while a > math.pi do a = a - 2 * math.pi end
    while a < -math.pi do a = a + 2 * math.pi end
    return a
end

local function newPart(parent, name, size, cf, color, material, opts)
    opts = opts or {}
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored = true
    p.CanCollide = opts.collide == true
    p.CanQuery = opts.collide == true
    p.CanTouch = opts.collide == true
    p.Size = size
    p.CFrame = cf
    p.Color = color
    p.Material = material or SMOOTH
    p.Transparency = opts.transparency or 0
    p.Shape = opts.shape or Enum.PartType.Block
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    p.Parent = parent
    return p
end

local function flatDir(v)
    local d = Vector3.new(v.X, 0, v.Z)
    if d.Magnitude < 0.05 then return Vector3.new(0, 0, 1) end
    return d.Unit
end

local function rotateDir(dir, ang)
    local c, s = math.cos(ang), math.sin(ang)
    return Vector3.new(dir.X * c + dir.Z * s, 0, -dir.X * s + dir.Z * c)
end

local function playerHum()
    local ch = player.Character
    return ch and ch:FindFirstChildOfClass("Humanoid") or nil
end

local function groundYUnder(ignoreModel, x, z, fromY)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    local ex = {}
    if player.Character then ex[#ex + 1] = player.Character end
    if ignoreModel then ex[#ex + 1] = ignoreModel end
    params.FilterDescendantsInstances = ex
    local hit = workspace:Raycast(Vector3.new(x, fromY, z), Vector3.new(0, -2000, 0), params)
    if hit then return hit.Position.Y end
    return nil
end

-- ===========================================================================
-- Airship model
-- ===========================================================================
local function buildShip()
    local model = Instance.new("Model")
    model.Name = "KESTREL_Airship"

    local root = Instance.new("Part")
    root.Name = "Root"
    root.Size = Vector3.new(1, 1, 1)
    root.CFrame = CFrame.new(0, 0, 0)
    root.Anchored = true
    root.CanCollide = false
    root.CanQuery = false
    root.CanTouch = false
    root.Transparency = 1
    root.Parent = model

    local function P(name, size, cf, color, mat, opts)
        return newPart(model, name, size, cf, color, mat, opts)
    end
    local function box(name, size, pos, color, mat, opts)
        return P(name, size, CFrame.new(pos), color, mat, opts)
    end

    local hull, hull2, armor, dark, steel = COL.hull, COL.hull2, COL.armor, COL.dark, COL.steel

    -- ============================ EXTERIOR ============================
    -- main roof + belly (roof has an opening for the elevator: x -2.6..2.6, z -7.1..-1.9)
    P("RoofL", Vector3.new(7.2, 0.8, 42), CFrame.new(-6.2, 3.6, -2), hull2, SMOOTH, { collide = true })
    P("RoofR", Vector3.new(7.2, 0.8, 42), CFrame.new(6.2, 3.6, -2), hull2, SMOOTH, { collide = true })
    P("RoofFront", Vector3.new(5.2, 0.8, 20.9), CFrame.new(0, 3.6, 8.55), hull2, SMOOTH, { collide = true })
    P("RoofRear", Vector3.new(5.2, 0.8, 15.9), CFrame.new(0, 3.6, -15.05), hull2, SMOOTH, { collide = true })
    P("Belly", Vector3.new(19.0, 0.6, 42), CFrame.new(0, -5.0, -2), hull, METAL, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        P("Skirt", Vector3.new(0.5, 1.7, 42), CFrame.new(sx * 9.65, -4.5, -2), armor, SMOOTH, {})
        P("SideArmorA", Vector3.new(0.3, 1.8, 7.0), CFrame.new(sx * 9.6, -2.3, -16), armor, SMOOTH, {})
        P("SideArmorB", Vector3.new(0.3, 1.8, 7.0), CFrame.new(sx * 9.6, -2.3, -6), hull2, SMOOTH, {})
        P("SideArmorC", Vector3.new(0.3, 1.8, 7.0), CFrame.new(sx * 9.6, -2.3, 4), armor, SMOOTH, {})
        P("SideArmorD", Vector3.new(0.3, 1.8, 7.0), CFrame.new(sx * 9.6, -2.3, 14), hull2, SMOOTH, {})
        P("SideAccent", Vector3.new(0.1, 0.22, 26), CFrame.new(sx * 9.53, 2.6, -6), COL.cyan, NEON, {})
    end

    -- side walls: lower band, upper band, pillars, glass windows
    local zW0, zW1 = -22, 18
    local wallLen = zW1 - zW0
    local winCount, winLen = 6, 4.4
    local gap = (wallLen - winCount * winLen) / (winCount + 1)
    for _, sx in ipairs({ -1, 1 }) do
        P("WallLower", Vector3.new(1, 3.6, wallLen), CFrame.new(sx * 9.0, -2.9, (zW0 + zW1) / 2), hull2, SMOOTH, { collide = true })
        P("WallUpper", Vector3.new(1, 1.3, wallLen), CFrame.new(sx * 9.0, 2.55, (zW0 + zW1) / 2), hull2, SMOOTH, { collide = true })
        local cursor = zW0
        for i = 1, winCount + 1 do
            P("WallPillar", Vector3.new(1, 3.0, gap), CFrame.new(sx * 9.0, 0.4, cursor + gap / 2), hull2, SMOOTH, { collide = true })
            cursor = cursor + gap
            if i <= winCount then
                P("Window", Vector3.new(0.45, 3.0, winLen), CFrame.new(sx * 9.0, 0.4, cursor + winLen / 2), COL.glass, GLASS, { transparency = 0.45, collide = true })
                cursor = cursor + winLen
            end
        end
        P("WallStrip", Vector3.new(0.1, 0.16, wallLen), CFrame.new(sx * 8.46, -1.18, (zW0 + zW1) / 2), COL.cyan, NEON, { transparency = 0.1 })
    end

    -- rear wall (z -23..-22) with doorway x -3.1..3.1, y -4.0..2.3
    P("RearWallL", Vector3.new(6.4, 7.9, 1), CFrame.new(-6.3, -0.75, -22.5), hull2, SMOOTH, { collide = true })
    P("RearWallR", Vector3.new(6.4, 7.9, 1), CFrame.new(6.3, -0.75, -22.5), hull2, SMOOTH, { collide = true })
    P("RearWallTop", Vector3.new(6.2, 0.9, 1), CFrame.new(0, 2.75, -22.5), hull2, SMOOTH, { collide = true })
    P("DoorSill", Vector3.new(6.2, 0.4, 1.0), CFrame.new(0, -4.2, -22.5), dark, METAL, { collide = true })
    P("DoorFrameL", Vector3.new(0.14, 6.3, 0.12), CFrame.new(-3.2, -0.85, -23.04), COL.cyan, NEON, {})
    P("DoorFrameR", Vector3.new(0.14, 6.3, 0.12), CFrame.new(3.2, -0.85, -23.04), COL.cyan, NEON, {})
    P("DoorFrameTop", Vector3.new(6.54, 0.14, 0.12), CFrame.new(0, 2.37, -23.04), COL.cyan, NEON, {})

    -- front wall + windshield
    P("FrontLower", Vector3.new(19.0, 4.9, 1), CFrame.new(0, -2.25, 18.5), hull2, SMOOTH, { collide = true })
    P("Windshield", Vector3.new(17.0, 3.0, 0.4), CFrame.new(0, 1.7, 18.5), COL.glass, GLASS, { transparency = 0.45, collide = true })
    P("FrontPillarL", Vector3.new(1, 3.0, 1), CFrame.new(-9.0, 1.7, 18.5), hull2, SMOOTH, { collide = true })
    P("FrontPillarR", Vector3.new(1, 3.0, 1), CFrame.new(9.0, 1.7, 18.5), hull2, SMOOTH, { collide = true })
    P("FrontMullion", Vector3.new(0.4, 3.0, 0.6), CFrame.new(0, 1.7, 18.5), hull2, SMOOTH, { collide = true })

    -- stepped nose (z 19..29.9)
    do
        local nose = {
            { w = 19.0, y0 = -4.2, y1 = 3.4,  z0 = 19.0, z1 = 22.5, col = hull2 },
            { w = 15.0, y0 = -3.4, y1 = 2.8,  z0 = 22.5, z1 = 25.5, col = armor },
            { w = 10.5, y0 = -2.4, y1 = 2.1,  z0 = 25.5, z1 = 27.5, col = hull2 },
            { w = 6.0,  y0 = -1.4, y1 = 1.3,  z0 = 27.5, z1 = 29.0, col = armor },
            { w = 2.8,  y0 = -0.5, y1 = 0.7,  z0 = 29.0, z1 = 29.9, col = hull2 },
        }
        for i, n in ipairs(nose) do
            P("Nose" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0),
                CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
        end
        P("NoseEyeL", Vector3.new(0.55, 0.55, 0.55), CFrame.new(-2.1, 0.0, 28.95), COL.cyanHot, NEON, { shape = Enum.PartType.Ball })
        P("NoseEyeR", Vector3.new(0.55, 0.55, 0.55), CFrame.new(2.1, 0.0, 28.95), COL.cyanHot, NEON, { shape = Enum.PartType.Ball })
        P("NoseTip", Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, 0.1, 30.0), COL.amber, NEON, { shape = Enum.PartType.Ball })
    end

    -- raised tail boom (z -23..-33.5), clear of the doorway below
    do
        local tail = {
            { w = 17.5, y0 = 2.6, y1 = 5.0, z0 = -26.5, z1 = -23.0, col = hull2 },
            { w = 13.0, y0 = 3.0, y1 = 5.4, z0 = -29.5, z1 = -26.5, col = armor },
            { w = 8.0,  y0 = 3.4, y1 = 5.6, z0 = -32.0, z1 = -29.5, col = hull2 },
            { w = 4.0,  y0 = 3.8, y1 = 5.4, z0 = -33.5, z1 = -32.0, col = armor },
        }
        for i, n in ipairs(tail) do
            P("Tail" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0),
                CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
        end
    end

    -- tail fins
    for _, sx in ipairs({ -1, 1 }) do
        local finCF = CFrame.new(sx * 3.6, 6.9, -28.6) * CFrame.Angles(0, 0, -sx * 0.28)
        P("TailFin", Vector3.new(0.7, 5.6, 6.5), finCF, armor, SMOOTH, {})
        P("TailFinEdge", Vector3.new(0.78, 4.6, 0.45), finCF * CFrame.new(0, 0.2, -3.2), COL.amber, NEON, {})
        P("TailFinTip", Vector3.new(0.9, 0.5, 4.5), finCF * CFrame.new(0, 2.85, 0.4), COL.cyan, NEON, {})
    end

    -- dorsal spine, dome, antenna
    P("DorsalSpineFront", Vector3.new(3.4, 0.9, 9), CFrame.new(0, 4.3, 3), hull, SMOOTH, {})
    P("DorsalSpineRear", Vector3.new(3.4, 0.9, 12), CFrame.new(0, 4.3, -13.5), hull, SMOOTH, {})
    P("DorsalLightFront", Vector3.new(0.5, 0.12, 6), CFrame.new(0, 4.8, 2), COL.cyan, NEON, {})
    P("DorsalLightRear", Vector3.new(0.5, 0.12, 9.5), CFrame.new(0, 4.8, -12.75), COL.cyan, NEON, {})
    P("DorsalFront", Vector3.new(5.6, 0.8, 6), CFrame.new(0, 4.2, 11), armor, SMOOTH, {})
    P("RadarDome", Vector3.new(1.5, 1.5, 1.5), CFrame.new(0, 4.75, 2.5), steel, SMOOTH, { shape = Enum.PartType.Ball })
    P("AntennaMast", Vector3.new(2.8, 0.16, 0.16), CFrame.new(0, 6.1, -15) * CFrame.Angles(0, 0, math.pi / 2), steel, SMOOTH, { shape = Enum.PartType.Cylinder })
    P("AntennaTip", Vector3.new(0.42, 0.42, 0.42), CFrame.new(0, 7.65, -15), COL.cyanHot, NEON, { shape = Enum.PartType.Ball })

    -- wings
    for _, sx in ipairs({ -1, 1 }) do
        local innerCF = CFrame.new(sx * 13.2, -0.6, -5.2) * CFrame.Angles(0, sx * 0.30, -sx * 0.06)
        P("WingInner", Vector3.new(7.4, 0.65, 10.5), innerCF, hull2, SMOOTH, {})
        P("WingInnerStripe", Vector3.new(4.6, 0.1, 0.55), innerCF * CFrame.new(0.4, 0.36, -3.0), COL.amber, NEON, {})
        P("WingInnerLight", Vector3.new(3.0, 0.1, 0.22), innerCF * CFrame.new(0.8, 0.36, 2.6), COL.cyan, NEON, {})
        local outerCF = CFrame.new(sx * 19.7, -0.85, -7.4) * CFrame.Angles(0, sx * 0.46, -sx * 0.12)
        P("WingOuter", Vector3.new(6.2, 0.5, 7.5), outerCF, armor, SMOOTH, {})
        P("WingOuterStripe", Vector3.new(4.4, 0.1, 0.5), outerCF * CFrame.new(-sx * 0.5, 0.29, -2.0), COL.amber, NEON, {})
        P("WingTip", Vector3.new(0.6, 0.8, 3.2), CFrame.new(sx * 22.6, -0.75, -9.2) * CFrame.Angles(0, sx * 0.46, 0), hull, SMOOTH, {})
        P("WingTipLight", Vector3.new(0.3, 0.34, 0.9), CFrame.new(sx * 22.6, -0.75, -10.9) * CFrame.Angles(0, sx * 0.46, 0), (sx < 0 and COL.amber or COL.cyanHot), NEON, {})
    end

    -- engines
    for _, sx in ipairs({ -1, 1 }) do
        local ex, ey, ez = sx * 12.4, -2.6, -17.5
        local rot = CFrame.new(ex, ey, ez) * CFrame.Angles(0, -math.pi / 2, 0)
        P("EnginePod", Vector3.new(7.0, 3.6, 3.6), rot, hull, METAL, { shape = Enum.PartType.Cylinder })
        P("EngineIntake", Vector3.new(0.7, 3.9, 3.9), rot * CFrame.new(3.5, 0, 0), armor, SMOOTH, { shape = Enum.PartType.Cylinder })
        P("EngineNozzle", Vector3.new(1.5, 3.0, 3.0), rot * CFrame.new(-3.9, 0, 0), dark, METAL, { shape = Enum.PartType.Cylinder })
        P("EngineGlow", Vector3.new(0.2, 2.6, 2.6), rot * CFrame.new(-4.7, 0, 0), COL.cyanHot, NEON, { shape = Enum.PartType.Cylinder })
        P("EngineRing", Vector3.new(0.28, 3.72, 3.72), rot * CFrame.new(-1.3, 0, 0), COL.amber, NEON, { shape = Enum.PartType.Cylinder })
        P("EnginePylon", Vector3.new(4.2, 2.0, 3.2), CFrame.new(sx * 10.9, ey + 0.4, ez + 0.5), armor, SMOOTH, {})
        local rot2 = CFrame.new(sx * 17.0, -2.0, -8.5) * CFrame.Angles(0, -math.pi / 2, 0)
        P("ThrusterPod", Vector3.new(3.6, 1.7, 1.7), rot2, hull, METAL, { shape = Enum.PartType.Cylinder })
        P("ThrusterRing", Vector3.new(0.5, 1.85, 1.85), rot2 * CFrame.new(1.85, 0, 0), armor, SMOOTH, { shape = Enum.PartType.Cylinder })
        P("ThrusterGlow", Vector3.new(0.14, 1.15, 1.15), rot2 * CFrame.new(-2.05, 0, 0), COL.cyanHot, NEON, { shape = Enum.PartType.Cylinder })
    end

    -- landing gear (feet touch ground at local y = -6.3)
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -1, 1 }) do
            P("GearStrut", Vector3.new(1.0, 0.75, 0.75), CFrame.new(sx * 6.8, -5.75, sz * 11) * CFrame.Angles(0, 0, math.pi / 2), steel, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            P("GearPad", Vector3.new(2.6, 0.3, 3.2), CFrame.new(sx * 6.8, -6.15, sz * 11), dark, SMOOTH, { collide = true })
        end
    end

    -- hull name plates
    for _, sx in ipairs({ -1, 1 }) do
        local plate = P("HullName", Vector3.new(0.08, 1.0, 8), CFrame.new(sx * 9.55, 2.55, 12), dark, SMOOTH, {})
        local gui = Instance.new("SurfaceGui")
        gui.Face = (sx > 0) and Enum.NormalId.Right or Enum.NormalId.Left
        gui.CanvasSize = Vector2.new(800, 100)
        gui.LightInfluence = 0
        gui.Parent = plate
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.fromScale(1, 1)
        lbl.BackgroundTransparency = 1
        lbl.Text = "KESTREL"
        lbl.TextColor3 = COL.white
        lbl.Font = Enum.Font.GothamBold
        lbl.TextScaled = true
        lbl.Parent = gui
    end

    -- ============================ INTERIOR ============================
    P("Deck", Vector3.new(17, 0.4, 40), CFrame.new(0, -4.2, -2), COL.inFloor, SMOOTH, { collide = true })
    P("Walkway", Vector3.new(3.4, 0.06, 40), CFrame.new(0, -3.97, -2), dark, SMOOTH, { collide = true })
    for _, gx in ipairs({ -1.62, 1.62 }) do
        P("WalkwayGlow", Vector3.new(0.12, 0.03, 40), CFrame.new(gx, -3.925, -2), COL.cyan, NEON, {})
    end
    for _, z in ipairs({ -17, -9, 0, 8 }) do
        P("FloorSeam", Vector3.new(17, 0.04, 0.16), CFrame.new(0, -3.98, z), COL.inTrim, SMOOTH, {})
    end
    P("DoorStrip", Vector3.new(6.0, 0.05, 0.4), CFrame.new(0, -3.93, -21.55), COL.amber, NEON, { transparency = 0.1 })

    for _, z in ipairs({ -16, -9.5, 1.5, 3.5, 10, 15 }) do
        P("CeilLight", Vector3.new(4.4, 0.12, 0.8), CFrame.new(0, 3.14, z), COL.cyanHot, NEON, {})
    end
    for _, z in ipairs({ -19.5, -12.75, -8.6, 0.25, 6.75, 13.25 }) do
        P("CeilRib", Vector3.new(17, 0.3, 0.5), CFrame.new(0, 3.05, z), COL.inTrim, SMOOTH, {})
    end

    -- rear door sign (inside)
    do
        local sign = P("DoorSign", Vector3.new(4.6, 0.55, 0.08), CFrame.new(0, 2.78, -22.06), dark, SMOOTH, {})
        local sg = Instance.new("SurfaceGui")
        sg.Face = Enum.NormalId.Back
        sg.CanvasSize = Vector2.new(460, 55)
        sg.LightInfluence = 0
        sg.Parent = sign
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.fromScale(1, 1)
        lbl.BackgroundTransparency = 1
        lbl.Text = "KESTREL  //  BAY 01"
        lbl.TextColor3 = COL.amber
        lbl.Font = Enum.Font.GothamBold
        lbl.TextScaled = true
        lbl.Parent = sg
    end

    -- cockpit dashboard + screen
    P("Dash", Vector3.new(15.6, 2.2, 1.8), CFrame.new(0, -1.2, 16.9), COL.inTrim, SMOOTH, { collide = true })
    P("DashTop", Vector3.new(14.4, 0.14, 1.4), CFrame.new(0, -0.08, 16.8), dark, SMOOTH, {})
    for i, bx in ipairs({ -5.5, -4.2, -2.9, 2.9, 4.2, 5.5 }) do
        P("DashKey", Vector3.new(0.55, 0.06, 0.35), CFrame.new(bx, 0.0, 16.45), (i % 2 == 0) and COL.amber or COL.cyan, NEON, {})
    end
    P("StickShaft", Vector3.new(0.6, 0.12, 0.12), CFrame.new(0, 0.38, 16.35) * CFrame.Angles(0, 0, math.pi / 2), steel, SMOOTH, { shape = Enum.PartType.Cylinder })
    P("StickKnob", Vector3.new(0.22, 0.22, 0.22), CFrame.new(0, 0.7, 16.35), COL.cyanHot, NEON, { shape = Enum.PartType.Ball })

    local screen = P("CockpitScreen", Vector3.new(8.6, 2.3, 0.16), CFrame.new(0, 1.05, 17.25) * CFrame.Angles(0.32, 0, 0), dark, SMOOTH, {})
    local scrGui = Instance.new("SurfaceGui")
    scrGui.Face = Enum.NormalId.Front
    scrGui.CanvasSize = Vector2.new(860, 230)
    scrGui.LightInfluence = 0
    scrGui.Parent = screen
    local scrLbl = Instance.new("TextLabel")
    scrLbl.Position = UDim2.new(0, 14, 0, 10)
    scrLbl.Size = UDim2.new(1, -28, 1, -20)
    scrLbl.BackgroundTransparency = 1
    scrLbl.TextColor3 = COL.cyanHot
    scrLbl.Font = Enum.Font.Code
    scrLbl.TextSize = 24
    scrLbl.TextXAlignment = Enum.TextXAlignment.Left
    scrLbl.TextYAlignment = Enum.TextYAlignment.Top
    scrLbl.Text = "KESTREL // FLIGHT CONTROL\nSTATUS  : STANDBY"
    scrLbl.Parent = scrGui

    -- pilot seat (visual; the local script handles sitting and piloting)
    local seatParts = {
        P("PilotSeat", Vector3.new(2.3, 0.7, 2.0), CFrame.new(0, -2.45, 13.6), COL.seat, SMOOTH, { collide = true }),
        P("SeatBack", Vector3.new(2.3, 2.5, 0.45), CFrame.new(0, -0.85, 12.45), COL.seatLt, SMOOTH, { collide = true }),
        P("SeatArmL", Vector3.new(0.28, 0.5, 1.8), CFrame.new(-1.3, -1.95, 13.6), COL.seatLt, SMOOTH, { collide = true }),
        P("SeatArmR", Vector3.new(0.28, 0.5, 1.8), CFrame.new(1.3, -1.95, 13.6), COL.seatLt, SMOOTH, { collide = true }),
    }
    local seatOrig = {}
    for _, sp in ipairs(seatParts) do
        seatOrig[#seatOrig + 1] = { part = sp, color = sp.Color, mat = sp.Material }
    end
    P("SeatPedestal", Vector3.new(1.2, 1.2, 1.0), CFrame.new(0, -3.4, 13.6), dark, METAL, { collide = true })
    -- cyan glow frame + light, hidden until the player can press E to sit
    local haloParts = {
        P("SeatHalo", Vector3.new(2.7, 0.14, 2.4), CFrame.new(0, -2.66, 13.6), COL.cyan, NEON, { transparency = 1 }),
        P("SeatHaloBack", Vector3.new(2.7, 2.9, 0.14), CFrame.new(0, -0.85, 12.16), COL.cyan, NEON, { transparency = 1 }),
    }
    local seatLight = Instance.new("PointLight")
    seatLight.Color = COL.cyan
    seatLight.Range = 14
    seatLight.Brightness = 2.2
    seatLight.Shadows = false
    seatLight.Enabled = false
    seatLight.Parent = haloParts[1]

    -- co-pilot seat (decor)
    P("CoPilotBase", Vector3.new(2.1, 0.7, 1.9), CFrame.new(3.3, -2.45, 13.6), COL.seat, SMOOTH, { collide = true })
    P("CoPilotPedestal", Vector3.new(1.1, 1.2, 0.9), CFrame.new(3.3, -3.4, 13.6), dark, METAL, { collide = true })
    P("CoPilotBack", Vector3.new(2.1, 2.3, 0.45), CFrame.new(3.3, -0.95, 12.5), COL.seatLt, SMOOTH, { collide = true })

    -- futuristic passenger pods (hover-style seats along both walls)
    for _, sx in ipairs({ -1, 1 }) do
        for _, bz in ipairs({ 4.5, -4.5 }) do
            local tilt = CFrame.Angles(0, 0, -sx * 0.10)
            P("PodMount", Vector3.new(0.6, 2.1, 2.5), CFrame.new(sx * 8.2, -1.85, bz), dark, METAL, { collide = true })
            P("PodBack", Vector3.new(0.45, 2.7, 3.1), CFrame.new(sx * 8.02, -1.25, bz) * tilt, hull2, SMOOTH, { collide = true })
            P("PodBackTrim", Vector3.new(0.1, 2.4, 0.14), CFrame.new(sx * 7.77, -1.25, bz - 1.42) * tilt, COL.cyan, NEON, {})
            P("PodBackTrim2", Vector3.new(0.1, 2.4, 0.14), CFrame.new(sx * 7.77, -1.25, bz + 1.42) * tilt, COL.cyan, NEON, {})
            P("PodHeadrest", Vector3.new(0.55, 0.55, 1.9), CFrame.new(sx * 8.16, 0.42, bz) * tilt, armor, SMOOTH, { collide = true })
            P("PodHeadGlow", Vector3.new(0.1, 0.12, 1.4), CFrame.new(sx * 7.86, 0.42, bz), COL.cyanHot, NEON, {})
            P("PodSeatBase", Vector3.new(1.8, 0.3, 3.2), CFrame.new(sx * 7.6, -2.62, bz), dark, METAL, { collide = true })
            P("PodCushion", Vector3.new(1.6, 0.28, 2.95), CFrame.new(sx * 7.58, -2.36, bz), armor, SMOOTH, { collide = true })
            P("PodUnderGlow", Vector3.new(1.5, 0.08, 2.85), CFrame.new(sx * 7.58, -2.84, bz), COL.cyan, NEON, {})
            for _, az in ipairs({ -1.62, 1.62 }) do
                P("PodArm", Vector3.new(1.0, 0.42, 0.32), CFrame.new(sx * 7.65, -2.18, bz + az), armor, SMOOTH, { collide = true })
                P("PodArmGlow", Vector3.new(0.8, 0.08, 0.16), CFrame.new(sx * 7.65, -1.94, bz + az), COL.cyanHot, NEON, {})
            end
            P("PodFloorGuide", Vector3.new(0.14, 0.04, 3.0), CFrame.new(sx * 5.9, -3.96, bz), COL.amber, NEON, { transparency = 0.1 })
        end
    end

    -- elevator: pad at the deck rises through the roof opening to the roof
    local liftZ = -4.5
    local liftDownY, liftUpY = -4.08, 3.85   -- platform center Y down / up (top at -3.91 on deck, 4.0 on roof)
    local liftParts = {}
    local function liftPart(name, size, offsetCF, color, mat, opts)
        local part = P(name, size, CFrame.new(0, liftDownY, liftZ) * offsetCF, color, mat, opts)
        liftParts[#liftParts + 1] = { part = part, offset = offsetCF }
        return part
    end
    liftPart("LiftPlatform", Vector3.new(4.4, 0.3, 4.4), CFrame.new(), COL.steel, METAL, { collide = true })
    liftPart("LiftFloor", Vector3.new(4.0, 0.02, 4.0), CFrame.new(0, 0.16, 0), COL.inTrim, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        liftPart("LiftEdgeX", Vector3.new(0.16, 0.06, 4.4), CFrame.new(sx * 2.12, 0.16, 0), COL.cyan, NEON, {})
        liftPart("LiftEdgeZ", Vector3.new(4.4, 0.06, 0.16), CFrame.new(0, 0.16, sx * 2.12), COL.cyan, NEON, {})
    end
    -- shaft corner posts + amber rim around the roof opening
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -1, 1 }) do
            P("LiftPost", Vector3.new(0.2, 7.2, 0.2), CFrame.new(sx * 2.5, -0.4, liftZ + sz * 2.5), COL.inTrim, SMOOTH, {})
        end
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("LiftRimX", Vector3.new(0.14, 0.08, 5.5), CFrame.new(sx * 2.68, 4.02, liftZ), COL.amber, NEON, {})
        P("LiftRimZ", Vector3.new(5.5, 0.08, 0.14), CFrame.new(0, 4.02, liftZ + sx * 2.68), COL.amber, NEON, {})
    end
    local lift = {
        parts = liftParts,
        z = liftZ,
        downY = liftDownY,
        upY = liftUpY,
        y = 0,          -- 0 = deck, 1 = roof
        target = 0,
    }

    -- ============================ INTERIOR DETAILS ============================
    -- overhead luggage racks along both side walls
    for _, sx in ipairs({ -1, 1 }) do
        for _, seg in ipairs({ { z = -8.5, len = 7.0 }, { z = 3.5, len = 10.0 } }) do
            local zc, len = seg.z, seg.len
            P("LuggageRack", Vector3.new(0.9, 0.55, len), CFrame.new(sx * 8.0, 2.42, zc), hull2, SMOOTH, {})
            P("LuggageTrim", Vector3.new(0.08, 0.1, len - 0.5), CFrame.new(sx * 7.52, 2.16, zc), COL.cyan, NEON, { transparency = 0.15 })
            for _, hz in ipairs({ -len * 0.3, 0, len * 0.3 }) do
                P("LuggageHandle", Vector3.new(0.12, 0.16, 0.9), CFrame.new(sx * 7.53, 2.5, zc + hz), dark, SMOOTH, {})
            end
            for _, ez in ipairs({ -1, 1 }) do
                P("LuggageBracket", Vector3.new(0.8, 0.16, 0.16), CFrame.new(sx * 8.1, 2.05, zc + ez * (len / 2 - 0.35)), armor, METAL, {})
            end
        end
    end

    -- ceiling conduits along both sides
    for _, sx in ipairs({ -1, 1 }) do
        P("CeilPipe", Vector3.new(36.5, 0.3, 0.3), CFrame.new(sx * 4.4, 2.66, -2.6) * CFrame.Angles(0, math.pi / 2, 0), steel, METAL, { shape = Enum.PartType.Cylinder })
        for _, pz in ipairs({ -19, -13, -7, -1, 5, 11, 16 }) do
            P("CeilPipeClamp", Vector3.new(0.55, 0.46, 0.34), CFrame.new(sx * 4.4, 2.66, pz), dark, SMOOTH, {})
        end
    end

    -- hanging grab straps above the walkway
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -15, -11, 0, 8 }) do
            P("GrabStrap", Vector3.new(0.16, 0.8, 0.16), CFrame.new(sx * 3.6, 2.35, sz), dark, SMOOTH, {})
            P("GrabHandle", Vector3.new(0.8, 0.16, 0.16), CFrame.new(sx * 3.6, 1.9, sz), COL.amber, NEON, {})
        end
    end

    -- crew supply table (left side, mid cabin)
    P("SupplyTable", Vector3.new(3.2, 0.22, 1.9), CFrame.new(-5.4, -2.4, 9.2), COL.inTrim, SMOOTH, { collide = true })
    for _, tx in ipairs({ -6.35, -4.45 }) do
        P("SupplyTableLeg", Vector3.new(0.45, 1.5, 1.4), CFrame.new(tx, -3.25, 9.2), dark, METAL, { collide = true })
    end
    P("TableMap", Vector3.new(1.6, 0.04, 1.1), CFrame.new(-5.75, -2.27, 9.2) * CFrame.Angles(0, 0.18, 0), COL.white, SMOOTH, {})
    P("TableMapRoute", Vector3.new(1.1, 0.02, 0.12), CFrame.new(-5.75, -2.24, 9.2) * CFrame.Angles(0, 0.18, 0), COL.cyan, NEON, {})
    P("TableMapMark", Vector3.new(0.2, 0.02, 0.2), CFrame.new(-5.35, -2.23, 9.08) * CFrame.Angles(0, 0.18, 0), COL.amber, NEON, {})
    P("SupplyMug", Vector3.new(0.34, 0.4, 0.34), CFrame.new(-4.35, -2.09, 8.6), COL.white, SMOOTH, {})
    P("SupplyMugBand", Vector3.new(0.36, 0.12, 0.36), CFrame.new(-4.35, -2.05, 8.6), COL.amber, NEON, {})
    P("SupplyToolbox", Vector3.new(0.95, 0.42, 0.55), CFrame.new(-6.35, -2.08, 9.55) * CFrame.Angles(0, -0.12, 0), dark, METAL, {})
    P("SupplyToolboxLatch", Vector3.new(0.16, 0.14, 0.1), CFrame.new(-6.35, -2.1, 9.26) * CFrame.Angles(0, -0.12, 0), COL.amber, NEON, {})
    P("DeskLampBase", Vector3.new(0.42, 0.08, 0.42), CFrame.new(-4.25, -2.25, 9.9), dark, METAL, {})
    P("DeskLampArm", Vector3.new(0.1, 0.75, 0.1), CFrame.new(-4.25, -1.92, 9.9) * CFrame.Angles(0, 0, 0.25), steel, SMOOTH, {})
    local lampHead = P("DeskLampHead", Vector3.new(0.42, 0.18, 0.42), CFrame.new(-4.16, -1.54, 9.9), COL.cyanHot, NEON, {})
    local lampLight = Instance.new("PointLight")
    lampLight.Color = COL.cyan
    lampLight.Range = 9
    lampLight.Brightness = 1.0
    lampLight.Shadows = false
    lampLight.Parent = lampHead

    -- tall wall lockers at the rear corners
    for _, sx in ipairs({ -1, 1 }) do
        P("WallLocker", Vector3.new(1.7, 3.0, 1.1), CFrame.new(sx * 6.95, -2.5, -21.3), armor, SMOOTH, { collide = true })
        P("WallLockerDoor", Vector3.new(1.45, 2.7, 0.08), CFrame.new(sx * 6.95, -2.5, -20.72), hull2, SMOOTH, {})
        P("WallLockerSeam", Vector3.new(0.06, 2.7, 0.1), CFrame.new(sx * 6.95, -2.5, -20.68), dark, SMOOTH, {})
        P("WallLockerHandle", Vector3.new(0.12, 0.7, 0.14), CFrame.new(sx * 6.42, -2.3, -20.64), steel, METAL, {})
        P("WallLockerTag", Vector3.new(0.7, 0.12, 0.08), CFrame.new(sx * 6.95, -1.22, -20.67), COL.cyan, NEON, {})
    end

    -- fire extinguisher on the right wall
    P("Extinguisher", Vector3.new(1.7, 0.62, 0.62), CFrame.new(8.12, -2.1, -12.5) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(205, 45, 45), METAL, { shape = Enum.PartType.Cylinder })
    P("ExtinguisherCap", Vector3.new(0.35, 0.3, 0.3), CFrame.new(8.12, -1.08, -12.5) * CFrame.Angles(0, 0, math.pi / 2), dark, METAL, { shape = Enum.PartType.Cylinder })
    P("ExtinguisherBracket", Vector3.new(0.5, 0.25, 0.9), CFrame.new(8.38, -1.75, -12.5), dark, METAL, {})
    P("ExtinguisherHose", Vector3.new(0.14, 1.0, 0.14), CFrame.new(8.05, -1.55, -12.05), dark, SMOOTH, {})
    local extSign = P("ExtinguisherSign", Vector3.new(0.1, 0.5, 1.3), CFrame.new(8.42, -0.5, -12.5), dark, SMOOTH, {})
    local esg = Instance.new("SurfaceGui")
    esg.Face = Enum.NormalId.Left
    esg.CanvasSize = Vector2.new(130, 50)
    esg.LightInfluence = 0
    esg.Parent = extSign
    local elbl = Instance.new("TextLabel")
    elbl.Size = UDim2.fromScale(1, 1)
    elbl.BackgroundTransparency = 1
    elbl.Text = "FIRE"
    elbl.TextColor3 = COL.amber
    elbl.Font = Enum.Font.GothamBold
    elbl.TextScaled = true
    elbl.Parent = esg

    -- systems status panel on the left wall
    local sysPanel = P("SystemsPanel", Vector3.new(0.3, 2.0, 2.2), CFrame.new(-8.6, -0.25, 10.3), dark, SMOOTH, {})
    local pg = Instance.new("SurfaceGui")
    pg.Face = Enum.NormalId.Right
    pg.CanvasSize = Vector2.new(440, 400)
    pg.LightInfluence = 0
    pg.Parent = sysPanel
    local plbl = Instance.new("TextLabel")
    plbl.Size = UDim2.fromScale(1, 1)
    plbl.BackgroundTransparency = 1
    plbl.Text = "KESTREL SYSTEMS\n\nPWR     98%\nAIR    100%\nLIFT  READY\nALT   HOLD"
    plbl.TextColor3 = COL.cyanHot
    plbl.Font = Enum.Font.Code
    plbl.TextSize = 36
    plbl.TextXAlignment = Enum.TextXAlignment.Left
    plbl.TextYAlignment = Enum.TextYAlignment.Top
    plbl.Parent = pg
    P("SystemsButtonBar", Vector3.new(0.16, 0.42, 1.9), CFrame.new(-8.44, -1.45, 10.3), dark, SMOOTH, {})
    for i, bc in ipairs({ COL.cyan, COL.green, COL.amber }) do
        P("SystemsButton", Vector3.new(0.18, 0.26, 0.4), CFrame.new(-8.33, -1.45, 9.55 + (i - 1) * 0.75), bc, NEON, {})
    end

    -- interior lights
    do
        local function addLight(pos, color, range, brightness)
            local p = P("LightNode", Vector3.new(0.2, 0.1, 0.2), CFrame.new(pos), dark, SMOOTH, { transparency = 1 })
            local l = Instance.new("PointLight")
            l.Color = color
            l.Range = range
            l.Brightness = brightness
            l.Shadows = false
            l.Parent = p
        end
        addLight(Vector3.new(0, 2.6, 8), Color3.fromRGB(205, 230, 255), 26, 1.3)
        addLight(Vector3.new(0, 2.6, -11), Color3.fromRGB(205, 230, 255), 26, 1.3)
        addLight(Vector3.new(0, 1.6, 13), Color3.fromRGB(255, 236, 208), 20, 1.1)
        addLight(Vector3.new(0, -6.0, -2), Color3.fromRGB(80, 200, 255), 28, 0.6)
    end

    -- ============================ REAR RAMP ============================
    -- parts are positioned every frame from ship.pivot, the hinge and doorAngle
    local hinge = G.rampHinge
    local doorParts = {}
    local function addDoorPart(size, offsetCF, color, mat, opts)
        local part = P("Ramp", size, hinge * offsetCF, color, mat, opts)
        doorParts[#doorParts + 1] = { part = part, offset = offsetCF }
        return part
    end
    addDoorPart(Vector3.new(6.2, G.rampLen, 0.35), CFrame.new(0, G.rampLen / 2, 0), hull2, METAL, { collide = true })
    for _, ry in ipairs({ 1.0, 1.9, 2.8, 3.7, 4.6, 5.4 }) do
        addDoorPart(Vector3.new(6.0, 0.09, 0.05), CFrame.new(0, ry, 0.2), armor, SMOOTH, {})
    end
    addDoorPart(Vector3.new(6.0, 0.35, 0.05), CFrame.new(0, G.rampLen - 0.25, 0.2), COL.amber, NEON, {})
    addDoorPart(Vector3.new(6.0, 0.1, 0.05), CFrame.new(0, 0.25, 0.2), COL.cyan, NEON, {})

    -- rope winch above the rear door + the rope itself (hidden until attached)
    P("RopeWinch", Vector3.new(1.9, 0.5, 0.55), CFrame.new(0, 2.2, -23.0), armor, METAL, {})
    P("RopeDrum", Vector3.new(1.2, 0.42, 0.42), CFrame.new(0, 2.2, -23.3), steel, METAL, { shape = Enum.PartType.Cylinder })
    local ropePart = P("Rope", Vector3.new(1, 0.16, 0.16), CFrame.new(0, -50, 0), Color3.fromRGB(205, 190, 160), SMOOTH, { shape = Enum.PartType.Cylinder, transparency = 1 })

    local ship = {
        model = model,
        root = root,
        screenLabel = scrLbl,
        pilotSitCF = CFrame.new(0, -1.1, 13.75) * CFrame.Angles(0, math.pi, 0),
        standCF = CFrame.new(0, -1.0, 15.6) * CFrame.Angles(0, math.pi, 0),
        pilotHum = nil,
        eLatch = false,
        nearSeat = false,
        seatParts = seatParts,
        seatOrig = seatOrig,
        haloParts = haloParts,
        seatLight = seatLight,
        seatLit = false,
        elevator = lift,
        liftHint = false,
        autopilot = false,
        autoLatch = false,
        autoCenter = Vector3.new(),
        autoRadius = 220,
        autoAlt = 0,
        autoDir = 1,
        autoMode = "circle",
        modeLatch = false,
        autoYaw = 0,
        autoT = 0,
        autoA = 0,
        autoP0 = Vector3.new(),
        autoP1 = Vector3.new(),
        autoTarget = 1,
        doorParts = doorParts,
        doorHinge = hinge,
        doorAngle = 0,
        doorTarget = 0,
        doorHint = false,
        boardArmed = true,
        offShipT = 0,
        lastGroundY = nil,
        ropePart = ropePart,
        ropeAttached = false,
        ropeLen = ROPE_START,
        ropeLatch = false,
        pivot = CFrame.new(),
        state = "approach",
        yaw = 0,
        targetYaw = 0,
        roll = 0,
        pitch = 0,
        speed = 0,
        damageBoost = 0,
        toolCollideSaved = {},
        uiAcc = 0,
        spaceLatch = false,
        landCF = CFrame.new(),
        hoverPos = Vector3.new(),
        descFrom = CFrame.new(),
        descT = 0,
        bobT = 0,
        bobY = 0,
        pilotLift = 0,
    }
    ship.audio = {
        engine = makeSound(root, SFX.engine, "EngineLoop", 0, true, 20, 420),
        liftMotor = makeSound(root, SFX.liftMotor, "LiftMotor", 0.45, true, 10, 90),
        liftDing = makeSound(root, SFX.liftDing, "LiftDing", 0.6, false, 10, 90),
    }
    model.WorldPivot = CFrame.new(0, 0, 0)
    model.Parent = workspace
    return ship
end

-- ===========================================================================
-- Ship pose / door
-- ===========================================================================
local function applyPivot(ship, cf)
    ship.pivot = cf
    ship.model:PivotTo(cf)
    local dh = cf * ship.doorHinge * CFrame.Angles(-ship.doorAngle, 0, 0)
    for _, e in ipairs(ship.doorParts) do
        e.part.CFrame = dh * e.offset
    end
    local lift = ship.elevator
    if lift then
        local ly = lift.downY + (lift.upY - lift.downY) * lift.y
        local base = cf * CFrame.new(0, ly, lift.z)
        for _, e in ipairs(lift.parts) do
            e.part.CFrame = base * e.offset
        end
    end
end

local function refreshScreen(ship)
    if not ship.screenLabel then return end
    local map = { approach = "INBOUND", descend = "DESCENDING", landed = "LANDED", pilot = "PILOTING", hover = "HOVERING", autoland = "LANDING" }
    local stText = map[ship.state] or "STANDBY"
    if ship.autopilot then stText = "AUTOPILOT" end
    ship.screenLabel.Text = string.format(
        "KESTREL // FLIGHT CONTROL\nSTATUS  : %s\nALT     : %4.0f STUDS   SPEED : %3.0f\nW/S THRUST  A/D TURN  Q/E LIFT  P AUTO  G MODE  SPACE EJECT",
        stText, ship.pivot.Position.Y, ship.speed or 0
    )
end

-- ===========================================================================
-- HUD + status
-- ===========================================================================
local function buildHud()
    local old = player.PlayerGui:FindFirstChild("KestrelHUD")
    if old then old:Destroy() end
    local gui = Instance.new("ScreenGui")
    gui.Name = "KestrelHUD"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.Parent = player.PlayerGui

    local card = Instance.new("Frame")
    card.Name = "Card"
    card.AnchorPoint = Vector2.new(0.5, 1)
    -- Sit above the Roblox hotbar instead of underneath it.
    card.Position = UDim2.new(0.5, 0, 1, -100)
    card.Size = UDim2.new(0, 440, 0, 70)
    card.BackgroundColor3 = Color3.fromRGB(10, 15, 24)
    card.BackgroundTransparency = 0.25
    card.BorderSizePixel = 0
    card.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 10)
    corner.Parent = card

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(0, 4, 1, -16)
    bar.Position = UDim2.new(0, 8, 0, 8)
    bar.BackgroundColor3 = COL.cyan
    bar.BorderSizePixel = 0
    bar.Parent = card
    local barCorner = Instance.new("UICorner")
    barCorner.CornerRadius = UDim.new(1, 0)
    barCorner.Parent = bar

    local title = Instance.new("TextLabel")
    title.Position = UDim2.new(0, 22, 0, 7)
    title.Size = UDim2.new(1, -30, 0, 18)
    title.BackgroundTransparency = 1
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Text = "KESTREL // AIRSHIP LINK"
    title.TextColor3 = COL.cyan
    title.Font = Enum.Font.GothamBold
    title.TextSize = 14
    title.Parent = card

    local status = Instance.new("TextLabel")
    status.Position = UDim2.new(0, 22, 0, 28)
    status.Size = UDim2.new(1, -30, 0, 36)
    status.BackgroundTransparency = 1
    status.TextXAlignment = Enum.TextXAlignment.Left
    status.TextYAlignment = Enum.TextYAlignment.Top
    status.TextWrapped = true
    status.Text = "Standby — equip the Airship Radio and press LMB"
    status.TextColor3 = Color3.fromRGB(190, 202, 224)
    status.Font = Enum.Font.GothamMedium
    status.TextSize = 13
    status.Parent = card

    hud = { gui = gui, status = status }
end

local function updateRadioDisplay()
    if not radioRef then return end
    local st = shipRef and shipRef.state or nil
    local word, color
    if st == "approach" or st == "descend" then
        word, color = "CALLING", COL.amber
    elseif st == "landed" then
        word, color = "LANDED", COL.green
    elseif st == "pilot" or st == "hover" then
        word, color = "LINKED", COL.cyanHot
    else
        word, color = "READY", COL.cyan
    end
    if radioRef.label then radioRef.label.Text = "LINK\n" .. word end
    if radioRef.led then radioRef.led.Color = color end
end

-- radio static while the ship is inbound or descending
local function updateRadioAudio()
    if not radioRef or not radioRef.static then return end
    local st = shipRef and shipRef.state
    local want = (st == "approach" or st == "descend")
    local s = radioRef.static
    if want then
        if not s.IsPlaying then s:Play() end
    elseif s.IsPlaying then
        s:Stop()
    end
end

local function setStatus(text)
    if hud and hud.status then hud.status.Text = text end
    updateRadioDisplay()
end

-- ===========================================================================
-- Rope from the rear door
-- ===========================================================================
local function ropeBackDir(ship)
    local back = ship.pivot:VectorToWorldSpace(Vector3.new(0, 0, -1))
    back = Vector3.new(back.X, 0, back.Z)
    if back.Magnitude > 1e-3 then return back.Unit end
    return Vector3.new(0, 0, -1)
end

local function updateRopeVisual(ship, anchor, hrp)
    local rope = ship.ropePart
    if not rope then return end
    if not ship.ropeAttached or not hrp then
        rope.Transparency = 1
        return
    end
    local a = anchor
    local b = hrp.Position + Vector3.new(0, ROPE_HAND_UP, 0)
    local d = b - a
    local len = d.Magnitude
    if len < 0.15 then
        rope.Transparency = 1
        return
    end
    local dir = d / len
    local ref = Vector3.new(0, 0, 1)
    local yAxis = ref - dir * ref:Dot(dir)
    if yAxis.Magnitude < 1e-3 then
        ref = Vector3.new(1, 0, 0)
        yAxis = ref - dir * ref:Dot(dir)
    end
    yAxis = yAxis.Unit
    local zAxis = dir:Cross(yAxis)
    rope.CFrame = CFrame.fromMatrix((a + b) * 0.5, dir, yAxis, zAxis)
    rope.Size = Vector3.new(len, 0.16, 0.16)
    rope.Transparency = 0
end

local function attachRope(ship, hum, hrp)
    if not ship.ropePart or not hrp then return end
    local anchor = ship.pivot * ROPE_ANCHOR_LOCAL
    local back = ropeBackDir(ship)
    local len = ROPE_START
    local gy = groundYUnder(ship.model, anchor.X + back.X * ROPE_HANG_BACK, anchor.Z + back.Z * ROPE_HANG_BACK, anchor.Y + 2)
    if gy then
        len = math.min(len, anchor.Y - ROPE_HAND_UP - (gy + 3.0))
    end
    ship.ropeLen = math.clamp(len, ROPE_MIN, ROPE_MAX)
    ship.ropeAttached = true
    pcall(function() hum.PlatformStand = true end)
    setStatus("On rope — W reel in to climb aboard, S reel out, R let go")
end

local function detachRope(ship, hum)
    if not ship.ropeAttached then return end
    ship.ropeAttached = false
    if ship.ropePart then ship.ropePart.Transparency = 1 end
    if hum then pcall(function() hum.PlatformStand = false end) end
    local ch = player.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if hrp then
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
    end
    setStatus("Let go of the rope")
end

-- reel all the way in (or let go near the top) to step safely onto the deck
local function climbAboardFromRope(ship, hum, hrp)
    if not ship.ropeAttached then return end
    detachRope(ship, hum)
    if hum then pcall(function() hum.PlatformStand = false end) end
    if hrp then
        hrp.CFrame = ship.pivot * CFrame.new(0, -0.9, -20.0) * CFrame.Angles(0, math.pi, 0)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
    end
    setStatus("Climbed back aboard")
end

-- ===========================================================================
-- Radio tool
-- ===========================================================================
local function buildRadioTool()
    local tool = Instance.new("Tool")
    tool.Name = "Airship Radio"
    tool.RequiresHandle = true
    tool.CanBeDropped = false
    tool.ToolTip = "Call the KESTREL airship"

    local parts = {}
    local function rp(name, size, cf, color, mat, opts)
        opts = opts or {}
        local p = Instance.new("Part")
        p.Name = name
        p.Anchored = false
        p.CanCollide = false
        p.CanQuery = false
        p.CanTouch = false
        p.Massless = true
        p.Size = size
        p.CFrame = cf
        p.Color = color
        p.Material = mat or SMOOTH
        p.Transparency = opts.transparency or 0
        p.Shape = opts.shape or Enum.PartType.Block
        p.TopSurface = Enum.SurfaceType.Smooth
        p.BottomSurface = Enum.SurfaceType.Smooth
        p.Parent = tool
        parts[#parts + 1] = p
        return p
    end

    -- the radio is built around the grip (Handle) at the origin, +Y = up, -Z = front
    local handle = rp("Handle", Vector3.new(0.55, 1.15, 0.45), CFrame.new(0, 0, 0), Color3.fromRGB(24, 26, 33), SMOOTH)
    rp("GripPadL", Vector3.new(0.08, 0.82, 0.34), CFrame.new(-0.29, 0, 0), Color3.fromRGB(42, 48, 60), SMOOTH)
    rp("GripPadR", Vector3.new(0.08, 0.82, 0.34), CFrame.new(0.29, 0, 0), Color3.fromRGB(42, 48, 60), SMOOTH)

    rp("Body", Vector3.new(1.02, 1.36, 0.5), CFrame.new(0, 1.16, 0), Color3.fromRGB(34, 38, 48), SMOOTH)
    rp("BodyTop", Vector3.new(0.9, 0.22, 0.42), CFrame.new(0, 1.93, 0), Color3.fromRGB(78, 90, 108), SMOOTH)
    rp("BodyBack", Vector3.new(0.7, 0.95, 0.1), CFrame.new(0, 1.12, 0.29), Color3.fromRGB(52, 60, 76), SMOOTH)
    rp("Faceplate", Vector3.new(0.86, 1.12, 0.08), CFrame.new(0, 1.16, -0.27), Color3.fromRGB(14, 18, 26), SMOOTH)

    local screen = rp("Screen", Vector3.new(0.72, 0.52, 0.05), CFrame.new(0, 1.42, -0.305), Color3.fromRGB(6, 12, 18), SMOOTH)
    local sg = Instance.new("SurfaceGui")
    sg.Face = Enum.NormalId.Front
    sg.CanvasSize = Vector2.new(144, 104)
    sg.LightInfluence = 0
    sg.Parent = screen
    local slbl = Instance.new("TextLabel")
    slbl.Size = UDim2.fromScale(1, 1)
    slbl.BackgroundTransparency = 1
    slbl.Text = "LINK\nREADY"
    slbl.TextColor3 = COL.cyanHot
    slbl.Font = Enum.Font.Code
    slbl.TextScaled = true
    slbl.TextXAlignment = Enum.TextXAlignment.Center
    slbl.Parent = sg

    local keys = {
        { -0.16, 0.94 }, { 0.16, 0.94 },
        { -0.16, 0.74 }, { 0.16, 0.74 },
    }
    for i, kp in ipairs(keys) do
        rp("Key" .. i, Vector3.new(0.22, 0.13, 0.05), CFrame.new(kp[1], kp[2], -0.3), (i == 1) and COL.amber or Color3.fromRGB(96, 108, 126), SMOOTH)
    end

    local led = rp("LED", Vector3.new(0.13, 0.13, 0.13), CFrame.new(-0.36, 1.9, -0.19), COL.cyan, NEON, { shape = Enum.PartType.Ball })

    for i = 1, 3 do
        rp("Grille" .. i, Vector3.new(0.05, 0.05, 0.3), CFrame.new(0.53, 1.38 - (i - 1) * 0.14, -0.02), Color3.fromRGB(10, 12, 16), SMOOTH)
    end
    rp("PTT", Vector3.new(0.1, 0.34, 0.24), CFrame.new(-0.56, 1.28, -0.02), Color3.fromRGB(220, 140, 36), SMOOTH)
    rp("Antenna", Vector3.new(1.2, 0.09, 0.09), CFrame.new(0.32, 2.6, 0.1) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(52, 58, 72), SMOOTH, { shape = Enum.PartType.Cylinder })
    rp("AntennaTip", Vector3.new(0.17, 0.17, 0.17), CFrame.new(0.32, 3.26, 0.1), COL.amber, NEON, { shape = Enum.PartType.Ball })
    rp("Clip", Vector3.new(0.36, 0.72, 0.09), CFrame.new(0, 1.0, 0.32), Color3.fromRGB(20, 24, 32), SMOOTH)

    for i = 2, #parts do
        local w = Instance.new("WeldConstraint")
        w.Part0 = handle
        w.Part1 = parts[i]
        w.Parent = parts[i]
    end

    -- radio sounds (2D, in SoundService so they play even when the radio is in the backpack)
    local sounds = {}
    local function rs(id, volume, loop)
        local s = Instance.new("Sound")
        s.SoundId = id
        s.Volume = volume
        s.Looped = loop
        s.Parent = SoundService
        sounds[#sounds + 1] = s
        return s
    end
    local beep = rs(SFX.radioBeep, 0.65, false)
    rs(SFX.radioStatic, 0.2, true)  -- sounds[2]: static loop while the ship is inbound
    rs(SFX.ping, 0.5, false)        -- sounds[3]: ping when the ship lands

    tool.Activated:Connect(function()
        if not radioRef then return end
        local now = tick()
        if now - (radioRef.lastClick or 0) < 0.6 then return end
        radioRef.lastClick = now
        beep:Play()
        requestShip()
    end)

    return tool, slbl, led, sounds
end

local function giveRadio()
    local backpack = player:FindFirstChildOfClass("Backpack")
    local char = player.Character
    if backpack then
        for _, t in ipairs(backpack:GetChildren()) do
            if t:IsA("Tool") and t.Name == "Airship Radio" then t:Destroy() end
        end
    end
    if char then
        for _, t in ipairs(char:GetChildren()) do
            if t:IsA("Tool") and t.Name == "Airship Radio" then t:Destroy() end
        end
    end
    if radioRef then
        if radioRef.tool then radioRef.tool:Destroy() end
        for _, s in ipairs(radioRef.sounds or {}) do s:Destroy() end
    end
    local tool, label, led, sounds = buildRadioTool()
    radioRef = { tool = tool, label = label, led = led, sounds = sounds, lastClick = 0, beep = sounds[1], static = sounds[2], ping = sounds[3] }
    tool.Parent = backpack or char or player:WaitForChild("Backpack")
    updateRadioDisplay()
end

-- ===========================================================================
-- Summoning / flight
-- ===========================================================================
local function startApproach(ship, landPos, yaw, fromCF)
    ship.landCF = CFrame.new(landPos) * CFrame.Angles(0, yaw, 0)
    ship.hoverPos = landPos + Vector3.new(0, HOVER_UP, 0)
    ship.lastGroundY = landPos.Y - G.landOffset
    ship.approachSpeed = 0
    ship.targetYaw = yaw
    ship.roll, ship.pitch, ship.speed = 0, 0, 0
    ship.autopilot = false
    ship.state = "approach"
    ship.doorTarget = 0
    if fromCF then
        ship.yaw = yaw
        applyPivot(ship, fromCF)
    end
    setStatus("Inbound — stand clear of the landing zone")
end

local function findLandingSpot()
    local ch = player.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if not hrp then return nil end
    local baseDir = flatDir(hrp.CFrame.LookVector)
    local ppos = hrp.Position
    local tryAngles = { 0, 0.6, -0.6, 1.2, -1.2, 1.85, -1.85, 2.6, -2.6, math.pi }
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    for _, off in ipairs(tryAngles) do
        local dir = rotateDir(baseDir, off)
        local cx, cz = ppos.X + dir.X * LAND_DIST, ppos.Z + dir.Z * LAND_DIST
        local gy = groundYUnder(shipRef and shipRef.model, cx, cz, ppos.Y + 110)
        if gy and math.abs(gy - ppos.Y) < 12 then
            local ex = { ch }
            if shipRef and shipRef.model then ex[#ex + 1] = shipRef.model end
            params.FilterDescendantsInstances = ex
            local from = Vector3.new(ppos.X, gy + 3, ppos.Z)
            local to = Vector3.new(cx, gy + 3, cz)
            if not workspace:Raycast(from, to - from, params) then
                return Vector3.new(cx, gy + G.landOffset, cz), math.atan2(dir.X, dir.Z), dir
            end
        end
    end
    -- fallback: use the plain forward spot, even if the area is tight
    local dir = baseDir
    local cx, cz = ppos.X + dir.X * LAND_DIST, ppos.Z + dir.Z * LAND_DIST
    local gy = groundYUnder(shipRef and shipRef.model, cx, cz, ppos.Y + 110) or (ppos.Y - 2.5)
    return Vector3.new(cx, gy + G.landOffset, cz), math.atan2(dir.X, dir.Z), dir
end

function requestShip()
    local hum = playerHum()
    if not hum then return end
    if shipRef and shipRef.state == "pilot" then
        return -- do not recall while piloting
    end
    local landPos, yaw, dir = findLandingSpot()
    if not landPos then return end

    if not shipRef or not shipRef.model or not shipRef.model.Parent then
        shipRef = buildShip()
        local start = landPos - dir * SPAWN_FAR + Vector3.new(0, SPAWN_UP, 0)
        local fromCF = CFrame.new(start) * CFrame.Angles(0, yaw, 0)
        startApproach(shipRef, landPos, yaw, fromCF)
        refreshScreen(shipRef)
        return
    end

    local ship = shipRef
    if ship.state == "landed" and (ship.pivot.Position - landPos).Magnitude < 12 then
        setStatus("Already landed next to you")
        return
    end
    startApproach(ship, landPos, yaw, nil)
end

local function updateApproach(ship, dt)
    local pos = ship.pivot.Position
    local target = ship.hoverPos
    local delta = target - pos
    local horiz = Vector3.new(delta.X, 0, delta.Z)
    local hDist = horiz.Magnitude
    local vy = math.clamp(delta.Y, -22 * dt, 26 * dt)
    ship.approachSpeed = math.min(APPROACH_SPEED, (ship.approachSpeed or 0) + APPROACH_ACCEL * dt)
    local speed = ship.approachSpeed
    if hDist < 28 then speed = math.min(speed, math.max(16, APPROACH_SPEED * (hDist / 28))) end
    local hStep = math.min(hDist, speed * dt)
    local newPos = pos + Vector3.new(0, vy, 0)
    if hDist > 1e-3 then newPos = newPos + horiz.Unit * hStep end

    local dyaw = wrapAngle(ship.targetYaw - ship.yaw)
    local turn = math.clamp(dyaw, -1.5 * dt, 1.5 * dt)
    ship.yaw = ship.yaw + turn
    ship.speed = hStep / math.max(dt, 1e-3)
    local rollTarget = -(turn / math.max(dt, 1e-3)) / 1.5 * 0.12
    ship.roll = ship.roll + (rollTarget - ship.roll) * math.min(1, dt * 2.5)
    applyPivot(ship, CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0) * CFrame.Angles(0, 0, ship.roll))

    if (target - newPos).Magnitude < 0.9 then
        ship.yaw = ship.targetYaw
        ship.roll = 0
        ship.state = "descend"
        ship.descFrom = CFrame.new(target) * CFrame.Angles(0, ship.yaw, 0)
        ship.descT = 0
        ship.doorTarget = 0
        setStatus("Descending — stand clear of the landing zone")
    end
end

local function updateDescend(ship, dt)
    ship.descT = math.min(1, ship.descT + dt / DESCEND_TIME)
    local t = ship.descT
    local s = t * t * (3 - 2 * t)
    local fromPos = ship.descFrom.Position
    local toPos = ship.landCF.Position
    local pos = fromPos:Lerp(toPos, s)
    applyPivot(ship, CFrame.new(pos) * CFrame.Angles(0, ship.targetYaw, 0))
    if t >= 1 then
        ship.state = "landed"
        ship.doorTarget = 1
        ship.speed = 0
        applyPivot(ship, ship.landCF)
        if radioRef and radioRef.ping then radioRef.ping:Play() end
        setStatus("Landed — walk up the rear ramp and press E at the pilot seat")
    end
end

-- ===========================================================================
-- Pilot camera (ignores ship walls), seat glow, autopilot
-- ===========================================================================
local pilotCamBound = false

local function pilotCamCF(ship)
    local camPos = ship.pivot * Vector3.new(0, 12, -41)
    local lookAt = ship.pivot * Vector3.new(0, 0.5, 8)
    return CFrame.lookAt(camPos, lookAt)
end

local function bindPilotCam()
    if pilotCamBound then return end
    pilotCamBound = true
    local cam = workspace.CurrentCamera
    if cam then cam.CameraType = Enum.CameraType.Scriptable end
    RunService:BindToRenderStep("KestrelPilotCam", Enum.RenderPriority.Camera.Value + 1, function()
        local c = workspace.CurrentCamera
        local s = shipRef
        if not c or not s or not s.model then return end
        c.CameraType = Enum.CameraType.Scriptable
        c.CFrame = pilotCamCF(s)
    end)
end

local function unbindPilotCam()
    if not pilotCamBound then return end
    pilotCamBound = false
    pcall(function() RunService:UnbindFromRenderStep("KestrelPilotCam") end)
    local cam = workspace.CurrentCamera
    if cam and cam.CameraType == Enum.CameraType.Scriptable then
        cam.CameraType = Enum.CameraType.Custom
    end
end

local function updateSeatGlow(ship, canEnter)
    if canEnter ~= ship.seatLit then
        ship.seatLit = canEnter
        for _, e in ipairs(ship.seatOrig) do
            if canEnter then
                e.part.Color = COL.cyan
                e.part.Material = NEON
            else
                e.part.Color = e.color
                e.part.Material = e.mat
            end
        end
        ship.seatLight.Enabled = canEnter
        if not canEnter then
            for _, hp in ipairs(ship.haloParts) do hp.Transparency = 1 end
        end
    end
    if canEnter then
        local p = 0.12 + 0.24 * (0.5 + 0.5 * math.sin(tick() * 5))
        for _, hp in ipairs(ship.haloParts) do hp.Transparency = p end
    end
end

local function findMapCircle()
    local best, bestArea = nil, 0
    for _, d in ipairs(workspace:GetChildren()) do
        if d:IsA("BasePart") then
            local s = d.Size
            local mn = math.min(s.X, s.Z)
            local area = mn * math.max(s.X, s.Z)
            if mn > 150 and area > bestArea then
                best, bestArea = d, area
            end
        end
    end
    if best then
        local mn = math.min(best.Size.X, best.Size.Z)
        return Vector3.new(best.Position.X, 0, best.Position.Z), math.clamp(mn * 0.40, 80, 500)
    end
    return Vector3.new(0, 0, 0), 220
end

local AUTO_MODES = { "circle", "line", "figure8", "patrol" }
local AUTO_LABEL = {
    circle = "CIRCLE the map",
    line = "STRAIGHT line",
    figure8 = "FIGURE 8",
    patrol = "PATROL back and forth",
}

local function autoStatusText(ship)
    local label = AUTO_LABEL[ship.autoMode] or AUTO_LABEL.circle
    if ship.autopilot then
        if ship.pilotHum then
            return "Autopilot ON (" .. label .. ") — G changes mode, P manual, Space stand up"
        end
        return "Autopilot ON (" .. label .. ") — G changes mode, P stop, E to take over"
    end
    return "Autopilot mode: " .. label .. " — press P to start"
end

local function initAutoMode(ship)
    local center, radius = findMapCircle()
    ship.autoCenter = center
    ship.autoRadius = radius
    local pos = ship.pivot.Position
    local gy = groundYUnder(ship.model, center.X, center.Z, pos.Y + 300)
    ship.autoAlt = gy and math.max(pos.Y, gy + 55) or (pos.Y + 10)
    ship.autoDir = 1
    ship.autoYaw = ship.yaw
    local fwd = Vector3.new(math.sin(ship.yaw), 0, math.cos(ship.yaw))
    local len = math.max(radius * 1.4, 200)
    ship.autoP0 = pos
    ship.autoP1 = pos + fwd * len
    ship.autoTarget = 1
    local A = math.max(radius * 0.6, 120)
    ship.autoA = A
    local lx = math.clamp((pos.X - center.X) / A, -1, 1)
    local lz = pos.Z - center.Z
    local t1 = math.asin(lx)
    local t2 = math.pi - t1
    local z1 = 0.55 * A * math.sin(2 * t1)
    local z2 = 0.55 * A * math.sin(2 * t2)
    ship.autoT = (math.abs(z1 - lz) <= math.abs(z2 - lz)) and t1 or t2
end

local function setAutopilot(ship, on)
    if on then
        initAutoMode(ship)
        ship.autopilot = true
        if not ship.pilotHum then
            ship.state = "hover"
            ship.doorTarget = 0
        end
        setStatus(autoStatusText(ship))
    else
        ship.autopilot = false
        if ship.pilotHum then
            setStatus("Piloting — W/S thrust  A/D turn  Q/E lift  P autopilot  G mode  Space to stand up")
        else
            local pos = ship.pivot.Position
            local gy = groundYUnder(ship.model, pos.X, pos.Z, pos.Y + 40)
            if gy and pos.Y <= gy + G.landOffset + 1.0 then
                ship.speed, ship.roll, ship.pitch = 0, 0, 0
                ship.state = "landed"
                ship.landCF = CFrame.new(pos.X, gy + G.landOffset, pos.Z) * CFrame.Angles(0, ship.yaw, 0)
                ship.doorTarget = 1
                applyPivot(ship, ship.landCF)
                setStatus("Landed — walk up the rear ramp and press E at the pilot seat")
            else
                ship.state = "autoland"
                setStatus("Autopilot off — descending slowly to land (P turns autopilot back on)")
            end
        end
    end
end

local function nextAutoMode(ship)
    local idx = 1
    for i, m in ipairs(AUTO_MODES) do
        if m == ship.autoMode then idx = i end
    end
    ship.autoMode = AUTO_MODES[(idx % #AUTO_MODES) + 1]
    if ship.autopilot then
        initAutoMode(ship)
    end
    setStatus(autoStatusText(ship))
end

local function updateAutoFlight(ship, dt)
    local pos = ship.pivot.Position
    local mode = ship.autoMode or "circle"
    local targetYaw = ship.yaw
    local maxRate = 1.3
    if mode == "line" then
        targetYaw = ship.autoYaw or ship.yaw
        maxRate = 1.6
    elseif mode == "figure8" then
        ship.autoT = ship.autoT + (AUTO_SPEED / math.max(ship.autoA or 1, 1)) * dt
        local t = ship.autoT
        local tx = ship.autoCenter.X + ship.autoA * math.sin(t)
        local tz = ship.autoCenter.Z + ship.autoA * 0.55 * math.sin(2 * t)
        local dx, dz = tx - pos.X, tz - pos.Z
        if dx * dx + dz * dz > 1 then
            targetYaw = math.atan2(dx, dz)
        end
        maxRate = 1.5
    elseif mode == "patrol" then
        local tp = (ship.autoTarget == 1) and ship.autoP1 or ship.autoP0
        local dx, dz = tp.X - pos.X, tp.Z - pos.Z
        if dx * dx + dz * dz < 32 * 32 then
            ship.autoTarget = (ship.autoTarget == 1) and 0 or 1
            tp = (ship.autoTarget == 1) and ship.autoP1 or ship.autoP0
            dx, dz = tp.X - pos.X, tp.Z - pos.Z
        end
        if dx * dx + dz * dz > 0.01 then
            targetYaw = math.atan2(dx, dz)
        end
        maxRate = 1.5
    else
        local dx, dz = pos.X - ship.autoCenter.X, pos.Z - ship.autoCenter.Z
        local dist = math.sqrt(dx * dx + dz * dz)
        if dist < 1 then dx, dz, dist = ship.autoRadius, 0, ship.autoRadius end
        local rx, rz = dx / dist, dz / dist
        local tx, tz = rz * ship.autoDir, -rx * ship.autoDir
        local corr = math.clamp((ship.autoRadius - dist) / 50, -0.7, 0.7)
        targetYaw = math.atan2(tx + rx * corr, tz + rz * corr)
    end
    local turn = math.clamp(wrapAngle(targetYaw - ship.yaw), -maxRate * dt, maxRate * dt)
    ship.yaw = ship.yaw + turn
    ship.speed = ship.speed + ((AUTO_SPEED + (ship.damageBoost or 0)) - ship.speed) * math.min(1, dt * 1.2)
    local fwd = Vector3.new(math.sin(ship.yaw), 0, math.cos(ship.yaw))
    local yStep = math.clamp(ship.autoAlt - pos.Y, -12 * dt, 12 * dt)
    local newPos = Vector3.new(pos.X, pos.Y + yStep, pos.Z) + fwd * ship.speed * dt
    local gy = groundYUnder(ship.model, newPos.X, newPos.Z, newPos.Y + 80)
    if gy and newPos.Y < gy + G.landOffset then
        newPos = Vector3.new(newPos.X, gy + G.landOffset, newPos.Z)
    end
    local rollTarget = -(turn / math.max(dt, 1e-4)) / maxRate * 0.16
    ship.roll = ship.roll + (rollTarget - ship.roll) * math.min(1, dt * 2.5)
    ship.pitch = ship.pitch + (0.02 - ship.pitch) * math.min(1, dt * 2)
    applyPivot(ship, CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0) * CFrame.Angles(ship.pitch, 0, ship.roll))
end

local function updateAutoland(ship, dt)
    local pos = ship.pivot.Position
    ship.speed = ship.speed + (0 - ship.speed) * math.min(1, dt * 1.4)
    ship.roll = ship.roll + (0 - ship.roll) * math.min(1, dt * 2.5)
    ship.pitch = ship.pitch + (0.01 - ship.pitch) * math.min(1, dt * 2)
    local fwd = Vector3.new(math.sin(ship.yaw), 0, math.cos(ship.yaw))
    local newPos = pos + fwd * ship.speed * dt - Vector3.new(0, AUTOLAND_SINK * dt, 0)
    local gy = groundYUnder(ship.model, newPos.X, newPos.Z, newPos.Y + 80)
    if gy then ship.lastGroundY = gy end
    if not gy then gy = ship.lastGroundY end
    if gy and newPos.Y <= gy + G.landOffset + 0.05 then
        newPos = Vector3.new(newPos.X, gy + G.landOffset, newPos.Z)
        ship.landCF = CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0)
        ship.speed, ship.roll, ship.pitch = 0, 0, 0
        ship.state = "landed"
        ship.doorTarget = 1
        applyPivot(ship, ship.landCF)
        if radioRef and radioRef.ping then radioRef.ping:Play() end
        setStatus("Landed — walk up the rear ramp and press E at the pilot seat")
        return
    end
    applyPivot(ship, CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0) * CFrame.Angles(ship.pitch, 0, ship.roll))
end

-- key pressed, but ignore keys while the player is typing in chat
local function keyDown(key)
    if UIS:GetFocusedTextBox() then return false end
    return UIS:IsKeyDown(key)
end

local function updatePilot(ship, dt)
    local pos = ship.pivot.Position
    local eject = false

    if ship.autopilot then
        ship.pilotLift = 0
        updateAutoFlight(ship, dt)
    else
        local yawInput  = (keyDown(Enum.KeyCode.A) and 1 or 0) - (keyDown(Enum.KeyCode.D) and 1 or 0)
        local thrInput  = (keyDown(Enum.KeyCode.W) and 1 or 0) - (keyDown(Enum.KeyCode.S) and 1 or 0)
        local liftInput = (keyDown(Enum.KeyCode.Q) and 1 or 0) - (keyDown(Enum.KeyCode.E) and 1 or 0)
        ship.yaw = ship.yaw + yawInput * PILOT_YAW_RATE * dt
        local boost = ship.damageBoost or 0
        local targetSpeed
        if thrInput > 0 then
            targetSpeed = PILOT_MAX_SPD + boost
        elseif thrInput < 0 then
            targetSpeed = -12
        else
            targetSpeed = boost
        end
        ship.speed = ship.speed + (targetSpeed - ship.speed) * math.min(1, dt * 1.6)
        local fwd = Vector3.new(math.sin(ship.yaw), 0, math.cos(ship.yaw))
        ship.pilotLift = liftInput
        local newPos = pos + fwd * ship.speed * dt + Vector3.new(0, liftInput * PILOT_LIFT_SPD * dt, 0)
        local gy = groundYUnder(ship.model, newPos.X, newPos.Z, newPos.Y + 80)
        if gy and newPos.Y < gy + G.landOffset then
            newPos = Vector3.new(newPos.X, gy + G.landOffset, newPos.Z)
        end
        ship.roll = ship.roll + ((-yawInput * 0.14) - ship.roll) * math.min(1, dt * 2.5)
        ship.pitch = ship.pitch + ((ship.speed / PILOT_MAX_SPD) * 0.05 - ship.pitch) * math.min(1, dt * 2)
        applyPivot(ship, CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0) * CFrame.Angles(ship.pitch, 0, ship.roll))
    end

    if keyDown(Enum.KeyCode.Space) then
        if not ship.spaceLatch then
            ship.spaceLatch = true
            eject = true
        end
    else
        ship.spaceLatch = false
    end
    return eject
end

-- leave the pilot seat (autopilot keeps running if it was on)
local function leavePilotSeat(ship)
    local ph = ship.pilotHum
    ship.pilotHum = nil
    unbindPilotCam()
    if ph then pcall(function() ph.Sit = false end) end
    if ship.autopilot then
        ship.state = "hover"
        ship.doorTarget = 0
        setStatus(autoStatusText(ship))
    else
        ship.speed, ship.roll, ship.pitch = 0, 0, 0
        local pos = ship.pivot.Position
        local gy = groundYUnder(ship.model, pos.X, pos.Z, pos.Y + 40)
        if gy and pos.Y <= gy + G.landOffset + 0.6 then
            ship.state = "landed"
            ship.doorTarget = 1
            ship.nearSeat = false
            applyPivot(ship, CFrame.new(pos.X, gy + G.landOffset, pos.Z) * CFrame.Angles(0, ship.yaw, 0))
            setStatus("Landed — walk up the rear ramp and press E at the pilot seat")
        else
            ship.state = "hover"
            ship.doorTarget = 0
            applyPivot(ship, CFrame.new(pos) * CFrame.Angles(0, ship.yaw, 0))
            setStatus("Hovering — press P for autopilot, E at the seat to fly, or LMB to recall")
        end
    end
    local ch = player.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if hrp then hrp.CFrame = ship.pivot * ship.standCF end
end

-- engine sound follows the ship speed; quiet when landed
local function updateHeldToolCollision(ship, ch, carried)
    local saved = ship.toolCollideSaved
    if not saved then saved = {}; ship.toolCollideSaved = saved end
    if not carried or not ch then
        for part, orig in pairs(saved) do
            if part and part.Parent then part.CanCollide = orig end
        end
        ship.toolCollideSaved = {}
        return
    end
    -- restore tools that are no longer held
    for part, orig in pairs(saved) do
        if not (part and part.Parent and part:IsDescendantOf(ch)) then
            if part and part.Parent then part.CanCollide = orig end
            saved[part] = nil
        end
    end
    -- held tools must not push the player through the moving ship
    for _, t in ipairs(ch:GetChildren()) do
        if t:IsA("Tool") then
            for _, p in ipairs(t:GetDescendants()) do
                if p:IsA("BasePart") and p.CanCollide then
                    if saved[p] == nil then saved[p] = p.CanCollide end
                    p.CanCollide = false
                end
            end
        end
    end
end

local function updateShipAudio(ship, dt)
    local au = ship.audio
    if not au then return end
    local e = au.engine
    local frac = math.clamp(math.abs(ship.speed or 0) / PILOT_MAX_SPD, 0, 1)
    local volT = (ship.state ~= "landed") and (0.22 + 0.3 * frac) or 0
    local pitchT = 0.72 + 0.5 * frac
    e.Volume = e.Volume + (volT - e.Volume) * math.min(1, dt * 3)
    e.PlaybackSpeed = e.PlaybackSpeed + (pitchT - e.PlaybackSpeed) * math.min(1, dt * 2)
    if not e.IsPlaying then e:Play() end
end

local function stepShip(ship, dt)
    local prevPivot = ship.pivot
    local ch = player.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if ship.pilotHum and (not hum or hum ~= ship.pilotHum or hum.Health <= 0) then
        ship.pilotHum = nil
    end
    local eDown = keyDown(Enum.KeyCode.E)
    local seatPos = (ship.pivot * CFrame.new(0, -2.1, 13.6)).Position
    local nearNow = (hum ~= nil and hrp ~= nil and hum.Health > 0 and (hrp.Position - seatPos).Magnitude < 7.5) == true

    -- is the character standing on any part of the ship (cabin, lift, roof, ramp, nose or tail)?
    local aboard = false
    local onRamp = false
    local lp = hrp and prevPivot:PointToObjectSpace(hrp.Position) or nil
    if hrp and hum and hum.Health > 0 then
        local floorParams = RaycastParams.new()
        floorParams.FilterType = Enum.RaycastFilterType.Exclude
        floorParams.FilterDescendantsInstances = { ch }
        local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -10, 0), floorParams)
        if hit and hit.Instance:IsDescendantOf(ship.model) then
            aboard = true
            if hit.Instance.Name == "Ramp" then
                onRamp = true
            end
        elseif lp and lp.X > -10.5 and lp.X < 10.5 and lp.Z > -34.5 and lp.Z < 30.5
            and lp.Y > -2.8 and lp.Y < 16 then
            -- fallback: inside the hull space when the floor ray misses (held items, non-colliding parts)
            aboard = true
        end
    end

    -- is the character standing on the elevator pad?
    local lift = ship.elevator
    local liftTop = lift.downY + 0.15 + (lift.upY - lift.downY) * lift.y
    local onLift = lp ~= nil and hum ~= nil and hrp ~= nil and hum.Health > 0
        and math.abs(lp.X) <= 2.25
        and math.abs(lp.Z - lift.z) <= 2.25
        and lp.Y > liftTop + 0.6 and lp.Y < liftTop + 6.0

    -- near the rear door?
    local nearDoor = lp ~= nil and hum ~= nil and hrp ~= nil and hum.Health > 0
        and (lp - Vector3.new(0, -1.0, -22.8)).Magnitude < 10.0

    -- walking into (or onto) the airship turns autopilot on; it re-arms only after you leave the ship
    -- (standing on the ramp does not count yet, so the ramp can close after you step inside)
    local boardZone = aboard and not onRamp
    if boardZone then
        if ship.boardArmed and ship.pilotHum == nil and not ship.ropeAttached
            and not ship.autopilot and (ship.state == "landed" or ship.state == "hover") then
            setAutopilot(ship, true)
        end
        ship.boardArmed = false
        ship.offShipT = 0
    elseif aboard then
        ship.offShipT = 0
    else
        ship.offShipT = ship.offShipT + dt
        if ship.offShipT > 0.5 then ship.boardArmed = true end
    end

    -- P: autopilot on/off (from the pilot seat, or anywhere inside the ship)
    if keyDown(Enum.KeyCode.P) then
        if not ship.autoLatch then
            ship.autoLatch = true
            if (ship.state == "pilot" or ship.state == "landed" or ship.state == "hover" or ship.state == "autoland")
                and (ship.pilotHum ~= nil or nearNow or aboard) then
                setAutopilot(ship, not ship.autopilot)
            end
        end
    else
        ship.autoLatch = false
    end

    -- G: change autopilot mode (circle, straight line, figure 8, patrol)
    if keyDown(Enum.KeyCode.G) then
        if not ship.modeLatch then
            ship.modeLatch = true
            if (ship.state == "pilot" or ship.state == "landed" or ship.state == "hover")
                and (ship.pilotHum ~= nil or nearNow or aboard) then
                nextAutoMode(ship)
            end
        end
    else
        ship.modeLatch = false
    end

    if ship.state == "pilot" then
        if not ship.pilotHum or not hrp then
            ship.eLatch = true
            leavePilotSeat(ship)
        else
            local eject = updatePilot(ship, dt)
            if eject then
                ship.eLatch = true
                leavePilotSeat(ship)
            else
                hrp.CFrame = ship.pivot * ship.pilotSitCF
            end
        end
    elseif ship.state == "approach" then
        updateApproach(ship, dt)
    elseif ship.state == "descend" then
        updateDescend(ship, dt)
    else
        -- unmanned autopilot keeps flying the circle; autoland descends slowly to the ground
        if ship.autopilot and ship.state == "hover" then
            updateAutoFlight(ship, dt)
        elseif ship.state == "autoland" then
            updateAutoland(ship, dt)
        end
        -- elevator: stand on the pad and press E to ride up to the roof or down to the cabin
        if onLift then
            if eDown and not ship.eLatch then
                ship.eLatch = true
                lift.target = (lift.target == 1) and 0 or 1
                setStatus(lift.target == 1 and "Elevator — going up to the roof" or "Elevator — going down to the cabin")
            end
            if not ship.liftHint then
                ship.liftHint = true
                if lift.target == lift.y then
                    setStatus(lift.y == 1 and "Roof — press E on the pad to go down to the cabin"
                        or "Elevator — press E to go up to the roof")
                end
            end
        elseif ship.liftHint then
            ship.liftHint = false
            if not ship.nearSeat then
                setStatus(ship.state == "landed" and "Landed — walk up the rear ramp and press E at the pilot seat"
                    or "Hovering — press P for autopilot, E at the seat to fly, or LMB to recall")
            end
        end
        -- E near the rear door: open or close the ramp (also in the air)
        if nearDoor and not onLift and ship.pilotHum == nil then
            if eDown and not ship.eLatch then
                ship.eLatch = true
                local opening = ship.doorTarget ~= 1
                ship.doorTarget = opening and 1 or 0
                ship.doorHint = false
                setStatus(opening and "Rear ramp opening" or "Rear ramp closing")
            end
        end

        -- R near the rear door: grab the rope, press R again to let go
        if keyDown(Enum.KeyCode.R) then
            if not ship.ropeLatch then
                ship.ropeLatch = true
                if ship.ropeAttached then
                    if (ship.ropeLen or ROPE_MAX) <= ROPE_CLIMB_LEN and hum and hrp and hum.Health > 0 then
                        climbAboardFromRope(ship, hum, hrp)
                    else
                        detachRope(ship, hum)
                    end
                elseif nearDoor and hum and hrp and hum.Health > 0 then
                    attachRope(ship, hum, hrp)
                end
            end
        else
            ship.ropeLatch = false
        end

        -- door / rope hint
        if nearDoor and not onLift and not ship.ropeAttached and not nearNow then
            if not ship.doorHint then
                ship.doorHint = true
                if ship.doorTarget == 1 then
                    setStatus("Rear door open — E closes it, R attaches the rope")
                else
                    setStatus("Rear door closed — E opens it, R attaches the rope")
                end
            end
        elseif not nearDoor then
            ship.doorHint = false
        end

        -- stand near the pilot seat and press E to fly
        if hum and hrp and hum.Health > 0 and (hrp.Position - seatPos).Magnitude < 7.5 then
            if eDown and not ship.eLatch then
                ship.eLatch = true
                if ship.ropeAttached then detachRope(ship, hum) end
                ship.pilotHum = hum
                ship.autopilot = false
                ship.state = "pilot"
                ship.doorTarget = 0
                ship.spaceLatch = true
                ship.autoLatch = true
                ship.speed = 0
                ship.roll, ship.pitch = 0, 0
                ship.nearSeat = false
                pcall(function() hum.Sit = true end)
                hrp.CFrame = ship.pivot * ship.pilotSitCF
                bindPilotCam()
                setStatus("Piloting — W/S thrust  A/D turn  Q/E lift  P autopilot  G mode  Space to stand up")
            end
        end
        if not eDown then ship.eLatch = false end
        if ship.state == "landed" then
            if hum and hrp and (hrp.Position - seatPos).Magnitude < 7.5 then
                if not ship.nearSeat then
                    ship.nearSeat = true
                    setStatus("Press E to fly, P for autopilot, G changes autopilot mode")
                end
            elseif ship.nearSeat then
                ship.nearSeat = false
                setStatus("Landed — walk up the rear ramp and press E at the pilot seat")
            end
        end
    end

    -- elevator travel (carries a character who stands on the pad)
    if lift.y ~= lift.target then
        local travel = lift.upY - lift.downY
        local step = math.min(1, LIFT_SPEED * dt / travel)
        local ny = lift.y + math.clamp(lift.target - lift.y, -step, step)
        local moved = (ny - lift.y) * travel
        lift.y = ny
        applyPivot(ship, ship.pivot)
        if onLift and hrp and ship.pilotHum == nil and ship.state ~= "pilot" then
            hrp.CFrame = hrp.CFrame + ship.pivot:VectorToWorldSpace(Vector3.new(0, moved, 0))
        end
        if lift.y == lift.target then
            if ship.audio then ship.audio.liftDing:Play() end
            if onLift and ship.pilotHum == nil and (ship.state == "landed" or ship.state == "hover") then
                setStatus(lift.y == 1 and "Roof — step off, press E on the pad to go down"
                    or "Cabin — press E on the pad to go up to the roof")
            end
        end
    end
    -- lift motor sound while the pad moves
    local liftMotor = ship.audio and ship.audio.liftMotor
    if liftMotor then
        if lift.y ~= lift.target then
            if not liftMotor.IsPlaying then
                liftMotor.PlaybackSpeed = lift.target == 1 and 1.05 or 0.8
                liftMotor:Play()
            end
        elseif liftMotor.IsPlaying then
            liftMotor:Stop()
        end
    end

    -- gentle hover bob when the ship has no speed (hovering, or piloting with no thrust)
    ship.bobT = ship.bobT + dt
    local bobWant = false
    if ship.state == "hover" then
        bobWant = math.abs(ship.speed or 0) < 2
    elseif ship.state == "pilot" then
        bobWant = math.abs(ship.speed or 0) < 2 and (ship.pilotLift or 0) == 0
    end
    local bobTarget = bobWant and math.sin(ship.bobT * BOB_SPEED) * BOB_AMP or 0
    local newBobY = ship.bobY + (bobTarget - ship.bobY) * math.min(1, dt * 2.5)
    local bobDelta = newBobY - ship.bobY
    ship.bobY = newBobY
    if math.abs(bobDelta) > 1e-4 then
        applyPivot(ship, ship.pivot + Vector3.new(0, bobDelta, 0))
    end

    local tgt = ship.doorTarget * G.rampAngle
    if math.abs(tgt - ship.doorAngle) > 0.001 then
        local rate = 1.7
        ship.doorAngle = ship.doorAngle + math.clamp(tgt - ship.doorAngle, -rate * dt, rate * dt)
        applyPivot(ship, ship.pivot)
    end

    -- rope: keep the hanging player under the door winch, W/S reels in/out
    if ship.ropeAttached then
        if not hum or not hrp or hum.Health <= 0 then
            ship.ropeAttached = false
            if ship.ropePart then ship.ropePart.Transparency = 1 end
            if hum then pcall(function() hum.PlatformStand = false end) end
        else
            local reel = (keyDown(Enum.KeyCode.W) and -1 or 0) + (keyDown(Enum.KeyCode.S) and 1 or 0)
            local climbed = false
            if reel ~= 0 then
                ship.ropeLen = math.clamp(ship.ropeLen + reel * ROPE_SPEED * dt, ROPE_MIN, ROPE_MAX)
                if reel < 0 and ship.ropeLen <= ROPE_MIN + 0.05 then
                    climbAboardFromRope(ship, hum, hrp)
                    climbed = true
                end
            end
            if not climbed then
                local anchor = ship.pivot * ROPE_ANCHOR_LOCAL
                local back = ropeBackDir(ship)
                local function hangPoint(len)
                    return anchor - Vector3.new(0, len + ROPE_HAND_UP, 0) + back * ROPE_HANG_BACK
                end
                local hangPos = hangPoint(ship.ropeLen)
                local gy = groundYUnder(ship.model, hangPos.X, hangPos.Z, anchor.Y + 2)
                if gy then
                    local floorY = gy + 3.0
                    if hangPos.Y < floorY then
                        local maxLen = math.max(ROPE_MIN, anchor.Y - ROPE_HAND_UP - floorY)
                        if ship.ropeLen > maxLen then ship.ropeLen = maxLen end
                        hangPos = hangPoint(ship.ropeLen)
                        if hangPos.Y < floorY then
                            hangPos = Vector3.new(hangPos.X, floorY, hangPos.Z)
                        end
                    end
                end
                hrp.CFrame = CFrame.new(hangPos) * (hrp.CFrame - hrp.CFrame.Position)
                hrp.AssemblyLinearVelocity = Vector3.zero
                hrp.AssemblyAngularVelocity = Vector3.zero
                updateRopeVisual(ship, anchor, hrp)
            end
        end
    end

    -- carry a passenger who is not in a seat along with the moving ship (move, turn, roll and bob)
    local carried = aboard and hrp and ship.pilotHum == nil and ship.state ~= "pilot" and not ship.ropeAttached
    updateHeldToolCollision(ship, ch, carried == true)
    if carried then
        local delta = ship.pivot * prevPivot:Inverse()
        if ch and ch:IsA("Model") then
            -- move the whole character, including held tools and accessories, so they do not lag or glitch
            ch:PivotTo(delta * ch:GetPivot())
        else
            hrp.CFrame = delta * hrp.CFrame
        end
        -- stop idle passengers from sliding off because of inertia or held item forces
        if hum and hum.MoveDirection.Magnitude < 0.05 and hum.FloorMaterial ~= Enum.Material.Air then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
    end

    local canEnter = nearNow and (ship.state == "landed" or ship.state == "hover")
    updateSeatGlow(ship, canEnter)
    updateShipAudio(ship, dt)
end

-- ===========================================================================
-- Damage boost
-- ===========================================================================
local healthConn = nil
local healthHum = nil
local healthLast = nil

local function isPlayerInsideShip(ship)
    local ch = player.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if not (ship and ship.model and hum and hrp) or ship.ropeAttached then return false end
    if ship.pilotHum == hum then return true end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { ch }
    local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -10, 0), params)
    if hit and hit.Instance:IsDescendantOf(ship.model) then return true end
    local lp = ship.pivot:PointToObjectSpace(hrp.Position)
    return lp.X > -10.5 and lp.X < 10.5 and lp.Z > -34.5 and lp.Z < 30.5
        and lp.Y > -2.8 and lp.Y < 16
end

local function addDamageBoost(ship)
    ship.damageBoost = (ship.damageBoost or 0) + DAMAGE_BOOST
    if ship.state == "pilot" or (ship.state == "hover" and ship.autopilot) then
        ship.speed = (ship.speed or 0) + DAMAGE_BOOST
    end
    setStatus(string.format("Hit taken inside the ship — airship speed +%d (boost +%d)", DAMAGE_BOOST, ship.damageBoost))
end

local function bindHealthWatch()
    if healthConn then healthConn:Disconnect(); healthConn = nil end
    local ch = player.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    healthHum = hum
    healthLast = hum and hum.Health or nil
    if not hum then return end
    healthConn = hum.HealthChanged:Connect(function(newHealth)
        local prev = healthLast
        healthLast = newHealth
        local ship = shipRef
        if prev == nil or newHealth >= prev then return end
        if ship and ship.model and healthHum and healthHum.Parent and isPlayerInsideShip(ship) then
            addDamageBoost(ship)
        end
    end)
end

-- ===========================================================================
-- Teardown + startup
-- ===========================================================================
local function destroyAll()
    if healthConn then healthConn:Disconnect(); healthConn = nil end
    healthHum = nil
    healthLast = nil
    unbindPilotCam()
    if conn then conn:Disconnect(); conn = nil end
    if shipRef and shipRef.ropeAttached then
        local ch = player.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if hum then pcall(function() hum.PlatformStand = false end) end
    end
    if shipRef then
        if shipRef.toolCollideSaved then
            for part, orig in pairs(shipRef.toolCollideSaved) do
                if part and part.Parent then part.CanCollide = orig end
            end
            shipRef.toolCollideSaved = {}
        end
        if shipRef.model then shipRef.model:Destroy() end
        shipRef = nil
    end
    if hud and hud.gui then hud.gui:Destroy() end
    hud = nil
    if radioRef then
        for _, s in ipairs(radioRef.sounds or {}) do s:Destroy() end
        if radioRef.tool then radioRef.tool:Destroy() end
    end
    radioRef = nil
    local oldHud = player.PlayerGui:FindFirstChild("AirshipHUD")
    if oldHud then oldHud:Destroy() end
    if getgenv().__KESTREL then getgenv().__KESTREL = nil end
end

if getgenv().__KESTREL and getgenv().__KESTREL.destroy then pcall(getgenv().__KESTREL.destroy) end
if getgenv().__AIRSHIP and getgenv().__AIRSHIP.destroy then pcall(getgenv().__AIRSHIP.destroy); getgenv().__AIRSHIP = nil end

getgenv().__KESTREL = {
    destroy = destroyAll,
    summon = function() requestShip() end,
    getShip = function() return shipRef end,
    giveRadio = function() giveRadio() end,
    _debug = {
        setAutopilot = function(on) if shipRef then setAutopilot(shipRef, on) end end,
        toggleDoor = function() if shipRef then shipRef.doorTarget = (shipRef.doorTarget == 1) and 0 or 1 end end,
        attachRope = function()
            local ch = player.Character
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            if shipRef and hum and hrp then attachRope(shipRef, hum, hrp) end
        end,
        detachRope = function()
            local ch = player.Character
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if shipRef then detachRope(shipRef, hum) end
        end,
        climbRope = function()
            local ch = player.Character
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            if shipRef and hum and hrp then climbAboardFromRope(shipRef, hum, hrp) end
        end,
    },
}

buildHud()
bindHealthWatch()
if player:FindFirstChildOfClass("Backpack") or player.Character then
    giveRadio()
else
    task.delay(1, giveRadio)
end

conn = RunService.Heartbeat:Connect(function(dt)
    updateRadioAudio()
    local ship = shipRef
    if not ship or not ship.model or not ship.model.Parent then return end
    stepShip(ship, dt)
    ship.uiAcc = ship.uiAcc + dt
    if ship.uiAcc >= 0.2 then
        ship.uiAcc = 0
        refreshScreen(ship)
    end
end)

player.CharacterAdded:Connect(function(ch)
    task.wait(0.8)
    if player.Character == ch then
        bindHealthWatch()
        giveRadio()
        if not shipRef then
            setStatus("Standby — equip the Airship Radio and press LMB")
        else
            updateRadioDisplay()
        end
    end
end)

print("[KESTREL] Airship Radio ready. Equip it and press LMB to call the ship.")
