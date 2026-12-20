-- AirshipRadio.luau  (v4 - "HAWK" airship)
-- Local script. Puts an "Airship Radio" tool in your Backpack.
-- Press LMB with the radio equipped: the HAWK airship flies in, descends and lands in
-- front of you with its rear ramp down. Walk up the ramp and press E at the pilot seat.
-- Pilot: W/S thrust, A/D turn, Q/E lift, P autopilot, G autopilot mode, Space to stand up.
-- Autopilot modes: circle the map, straight line, figure 8, patrol back and forth.
-- Walking into the cabin turns autopilot on. Turning autopilot off in the air lands the ship slowly.
-- E near the rear door opens/closes the ramp (also in the air). A rope hangs from the rear tail winch in the air.
-- Near the rope, R grabs it. On the rope: W reels in to climb aboard, S lowers, R lets go.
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
local APPROACH_SPEED = 85       -- approach speed cap near the landing zone
local APPROACH_ACCEL = 55       -- speed gained every second while flying to you or to a landing surface (no top limit)
local DESCEND_TIME   = 3.2
local LAND_DIST      = 34    -- ship center distance in front of the player
local PILOT_YAW_RATE = 0.9
local PILOT_MAX_SPD  = 150
local PILOT_LIFT_SPD = 16
local AUTO_SPEED     = 150   -- autopilot cruise speed (studs/s)
local PANIC_SPEED    = 500   -- speed after damage inside the ship or the panic button
local DAMAGE_BOOST   = PANIC_SPEED - PILOT_MAX_SPD -- extra speed added when the panic boost is on
local LIFT_SPEED     = 6.5   -- elevator travel speed (studs/s)
local BOB_AMP        = 0.4   -- hover bob height (studs)
local BOB_SPEED      = 1.5   -- hover bob rate (radians/s)
local AUTOLAND_SINK  = 7     -- slow descent speed when autopilot is switched off in the air
local AUTOLAND_SEARCH_RADIUS = 500 -- how far autoland looks for a surface to land on
local AUTOLAND_FORWARD = 10        -- extra studs forward onto the surface before setting down
local LAND_REAR_POINTS = { 24, 29, 31 } -- distances behind the ship center that must have ground for the rear ramp
local LAND_REAR_SHIFT_MAX = 18     -- how far forward the landing spot may move to put the ramp on ground
local GEAR_SPEED     = 2.5   -- landing gear retract/extend speed (full travel per second)
local GEAR_GROUND_CLEAR = 3.0 -- retract when the ship is this many studs off the ground
local ROPE_ANCHOR_LOCAL = Vector3.new(0, 3.05, -32.75) -- rope exit under the rear tail winch
local ROPE_HAND_UP   = 0     -- rope attaches at the torso (HumanoidRootPart), no height offset
local ROPE_FREE_LEN  = 14    -- rope length that hangs free in the air
local ROPE_MIN       = 2.5
local ROPE_MAX       = 45
local ROPE_SPEED     = 11    -- reel speed (studs/s)
local ROPE_CLIMB_LEN = 4.2   -- at or below this rope length you can step back aboard
local ROPE_ATTACH_RANGE = 12 -- how close to the hanging rope you must be to grab it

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
local addDamageBoost -- forward declaration (used by the panic button in stepShip)
local clearDamageBoost -- forward declaration (F on the panic button turns panic off)
local menuOpen = false -- airship menu state (E with the radio in hand)
local toggleMenu -- forward declaration (used by the radio tool)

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

-- Check that the ground continues under the rear of the ship so the lowered ramp rests on it.
local function rearOnGround(ignoreModel, x, z, dir, gy)
    for _, back in ipairs(LAND_REAR_POINTS) do
        local ry = groundYUnder(ignoreModel, x - dir.X * back, z - dir.Z * back, gy + 80)
        if not ry or math.abs(ry - gy) > 4 then return false end
    end
    return true
end

-- Move the landing spot forward in small steps until the rear ramp has ground under it.
local function fitRearOnGround(ignoreModel, x, z, dir, gy)
    if rearOnGround(ignoreModel, x, z, dir, gy) then return x, z, gy end
    for shift = 2, LAND_REAR_SHIFT_MAX, 2 do
        local sx, sz = x + dir.X * shift, z + dir.Z * shift
        local sy = groundYUnder(ignoreModel, sx, sz, gy + 80)
        if sy and math.abs(sy - gy) < 4 and rearOnGround(ignoreModel, sx, sz, dir, sy) then
            return sx, sz, sy
        end
    end
    return x, z, gy
end

-- ===========================================================================
-- Airship model
-- ===========================================================================
local function buildHawkShip()
    local model = Instance.new("Model")
    model.Name = "HAWK_Airship"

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
        P("WingInner", Vector3.new(7.4, 0.65, 10.5), innerCF, hull2, SMOOTH, { collide = true })
        P("WingInnerStripe", Vector3.new(4.6, 0.1, 0.55), innerCF * CFrame.new(0.4, 0.36, -3.0), COL.amber, NEON, {})
        P("WingInnerLight", Vector3.new(3.0, 0.1, 0.22), innerCF * CFrame.new(0.8, 0.36, 2.6), COL.cyan, NEON, {})
        local outerCF = CFrame.new(sx * 19.7, -0.85, -7.4) * CFrame.Angles(0, sx * 0.46, -sx * 0.12)
        P("WingOuter", Vector3.new(6.2, 0.5, 7.5), outerCF, armor, SMOOTH, { collide = true })
        P("WingOuterStripe", Vector3.new(4.4, 0.1, 0.5), outerCF * CFrame.new(-sx * 0.5, 0.29, -2.0), COL.amber, NEON, {})
        P("WingTip", Vector3.new(0.6, 0.8, 3.2), CFrame.new(sx * 22.6, -0.75, -9.2) * CFrame.Angles(0, sx * 0.46, 0), hull, SMOOTH, { collide = true })
        P("WingTipLight", Vector3.new(0.3, 0.34, 0.9), CFrame.new(sx * 22.6, -0.75, -10.9) * CFrame.Angles(0, sx * 0.46, 0), (sx < 0 and COL.amber or COL.cyanHot), NEON, {})
    end

    -- engines
    for _, sx in ipairs({ -1, 1 }) do
        local ex, ey, ez = sx * 12.4, -2.6, -17.5
        local rot = CFrame.new(ex, ey, ez) * CFrame.Angles(0, -math.pi / 2, 0)
        P("EnginePod", Vector3.new(7.0, 3.6, 3.6), rot, hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
        P("EngineIntake", Vector3.new(0.7, 3.9, 3.9), rot * CFrame.new(3.5, 0, 0), armor, SMOOTH, { shape = Enum.PartType.Cylinder, collide = true })
        P("EngineNozzle", Vector3.new(1.5, 3.0, 3.0), rot * CFrame.new(-3.9, 0, 0), dark, METAL, { shape = Enum.PartType.Cylinder, collide = true })
        P("EngineGlow", Vector3.new(0.2, 2.6, 2.6), rot * CFrame.new(-4.7, 0, 0), COL.cyanHot, NEON, { shape = Enum.PartType.Cylinder })
        P("EngineRing", Vector3.new(0.28, 3.72, 3.72), rot * CFrame.new(-1.3, 0, 0), COL.amber, NEON, { shape = Enum.PartType.Cylinder })
        P("EnginePylon", Vector3.new(4.2, 2.0, 3.2), CFrame.new(sx * 10.9, ey + 0.4, ez + 0.5), armor, SMOOTH, { collide = true })
        local rot2 = CFrame.new(sx * 17.0, -2.0, -8.5) * CFrame.Angles(0, -math.pi / 2, 0)
        P("ThrusterPod", Vector3.new(3.6, 1.7, 1.7), rot2, hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
        P("ThrusterRing", Vector3.new(0.5, 1.85, 1.85), rot2 * CFrame.new(1.85, 0, 0), armor, SMOOTH, { shape = Enum.PartType.Cylinder, collide = true })
        P("ThrusterGlow", Vector3.new(0.14, 1.15, 1.15), rot2 * CFrame.new(-2.05, 0, 0), COL.cyanHot, NEON, { shape = Enum.PartType.Cylinder })
    end

    -- landing gear (feet touch ground at local y = -6.3; retracts up into the belly in flight)
    local gearParts = {}
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -1, 1 }) do
            local strutExt = CFrame.new(sx * 6.8, -5.75, sz * 11) * CFrame.Angles(0, 0, math.pi / 2)
            local strutRet = CFrame.new(sx * 6.8, -4.6, sz * 11) * CFrame.Angles(0, 0, math.pi / 2)
            local padExt = CFrame.new(sx * 6.8, -6.15, sz * 11)
            local padRet = CFrame.new(sx * 6.8, -5.0, sz * 11)
            local strut = P("GearStrut", Vector3.new(1.0, 0.75, 0.75), strutExt, steel, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            local pad = P("GearPad", Vector3.new(2.6, 0.3, 3.2), padExt, dark, SMOOTH, { collide = true })
            gearParts[#gearParts + 1] = { part = strut, extended = strutExt, retracted = strutRet, collide = true }
            gearParts[#gearParts + 1] = { part = pad, extended = padExt, retracted = padRet, collide = true }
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
        lbl.Text = "HAWK"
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

    -- panic button on the rear wall, left of the door
    do
        local pbCF = CFrame.new(-4.4, -1.1, -21.92) * CFrame.Angles(0, math.pi / 2, 0)
        P("PanicBase", Vector3.new(0.2, 1.6, 1.6), pbCF, armor, METAL, { shape = Enum.PartType.Cylinder })
        P("PanicRing", Vector3.new(0.08, 1.78, 1.78), pbCF * CFrame.new(-0.08, 0, 0), COL.amber, NEON, { shape = Enum.PartType.Cylinder })
        P("PanicButton", Vector3.new(0.35, 1.0, 1.0), pbCF * CFrame.new(-0.2, 0, 0), Color3.fromRGB(255, 55, 45), NEON, { shape = Enum.PartType.Cylinder })
    end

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
        lbl.Text = "HAWK  //  BAY 01"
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
    scrLbl.Text = "HAWK // FLIGHT CONTROL\nSTATUS  : STANDBY"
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
    plbl.Text = "HAWK SYSTEMS\n\nPWR     98%\nAIR    100%\nLIFT  READY\nALT   HOLD"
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

    -- rope winch under the rear tail tip + the rope and its handle
    P("RopeWinch", Vector3.new(2.2, 0.7, 1.0), CFrame.new(0, 3.5, -32.5), armor, METAL, {})
    local ropeDrum = P("RopeDrum", Vector3.new(1.4, 0.5, 0.5), CFrame.new(0, 3.3, -32.75), steel, METAL, { shape = Enum.PartType.Cylinder })
    local ropeDrumBolt = P("RopeDrumBolt", Vector3.new(0.12, 0.16, 0.16), CFrame.new(0.71, 3.5, -32.75), dark, SMOOTH, {})
    local ropeDrumBolt2 = P("RopeDrumBolt2", Vector3.new(0.12, 0.16, 0.16), CFrame.new(0.71, 3.1, -32.75), dark, SMOOTH, {})
    local ropePart = P("Rope", Vector3.new(1, 0.16, 0.16), CFrame.new(0, -50, 0), Color3.fromRGB(205, 190, 160), SMOOTH, { shape = Enum.PartType.Cylinder, transparency = 1 })
    local ropeHook = P("RopeHook", Vector3.new(0.55, 0.55, 0.55), CFrame.new(0, -50, 0), COL.amber, NEON, { shape = Enum.PartType.Ball, transparency = 1 })

    local ship = {
        model = model,
        root = root,
        displayName = "HAWK",
        haloColor = COL.cyan,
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
        gearParts = gearParts,
        gear = 1,
        doorAngle = 0,
        doorTarget = 0,
        doorHint = false,
        boardArmed = true,
        offShipT = 0,
        lastGroundY = nil,
        ropePart = ropePart,
        ropeHook = ropeHook,
        ropeDrum = ropeDrum,
        ropeDrumBolt = ropeDrumBolt,
        ropeDrumBolt2 = ropeDrumBolt2,
        drumAngle = 0,
        ropeAttached = false,
        ropeLen = ROPE_FREE_LEN,
        ropeLatch = false,
        ropeHint = false,
        panicLatch = false,
        panicHint = false,
        autolandSpot = nil,
        autolandSpeed = 0,
        pivot = CFrame.new(),
        state = "approach",
        yaw = 0,
        targetYaw = 0,
        roll = 0,
        pitch = 0,
        speed = 0,
        damageBoost = 0,
        prePanicMode = nil,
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
-- New airship designs: MANTA, LEVIATHAN, ZEPHYR
-- ===========================================================================
local SHIP_ORDER = { "HAWK", "MANTA", "LEVIATHAN", "ZEPHYR" }
local SHIP_META = {
    HAWK = { name = "HAWK", modelName = "HAWK_Airship", sign = "HAWK  //  BAY 01",
        desc = "Fast strike airship. Stepped nose, swept wings, twin engines, rear ramp." },
    MANTA = { name = "MANTA", modelName = "MANTA_Airship", sign = "MANTA  //  HATCH 01",
        desc = "Flying-wing racer. Wide delta wings, ducted fans, glass canopy." },
    LEVIATHAN = { name = "LEVIATHAN", modelName = "LEVIATHAN_Airship", sign = "LEVIATHAN  //  HOLD 01",
        desc = "Heavy cargo hauler. Armored hull, big balloon, six engines, H tail." },
    ZEPHYR = { name = "ZEPHYR", modelName = "ZEPHYR_Airship", sign = "ZEPHYR  //  SALON 01",
        desc = "Classic air yacht. Wooden hull, balloon above, four propellers, lounge." },
}
local SHIP_PAL = {
    MANTA = { hull = Color3.fromRGB(18, 42, 84), hull2 = Color3.fromRGB(28, 62, 116), armor = Color3.fromRGB(48, 88, 146),
        dark = Color3.fromRGB(8, 12, 22), steel = Color3.fromRGB(120, 136, 158), inFloor = Color3.fromRGB(14, 22, 40),
        inTrim = Color3.fromRGB(52, 74, 110), accent = Color3.fromRGB(255, 138, 36), accentHot = Color3.fromRGB(190, 230, 255),
        accent2 = Color3.fromRGB(180, 225, 255), seat = Color3.fromRGB(36, 50, 82), seatLt = Color3.fromRGB(78, 100, 140),
        glass = COL.glass, white = COL.white },
    LEVIATHAN = { hull = Color3.fromRGB(74, 36, 28), hull2 = Color3.fromRGB(92, 48, 38), armor = Color3.fromRGB(78, 82, 90),
        dark = Color3.fromRGB(14, 13, 14), steel = Color3.fromRGB(112, 106, 98), inFloor = Color3.fromRGB(40, 38, 38),
        inTrim = Color3.fromRGB(96, 84, 68), accent = Color3.fromRGB(255, 190, 40), accentHot = Color3.fromRGB(255, 224, 150),
        accent2 = Color3.fromRGB(255, 96, 44), seat = Color3.fromRGB(48, 44, 42), seatLt = Color3.fromRGB(96, 88, 78),
        glass = COL.glass, white = COL.white },
    ZEPHYR = { hull = Color3.fromRGB(110, 72, 42), hull2 = Color3.fromRGB(140, 98, 58), armor = Color3.fromRGB(196, 160, 96),
        dark = Color3.fromRGB(58, 36, 22), steel = Color3.fromRGB(176, 140, 82), inFloor = Color3.fromRGB(92, 60, 34),
        inTrim = Color3.fromRGB(122, 86, 50), accent = Color3.fromRGB(255, 196, 92), accentHot = Color3.fromRGB(255, 232, 180),
        accent2 = Color3.fromRGB(196, 160, 96), seat = Color3.fromRGB(122, 46, 50), seatLt = Color3.fromRGB(170, 76, 74),
        glass = COL.glass, white = Color3.fromRGB(245, 235, 210) },
}
local SHIP_OPTS = {
    MANTA = { gearX = 8.0, gearZ = 8.0,
        screenCF = CFrame.new(0, 1.0, 17.15) * CFrame.Angles(0.30, 0, 0), screenSize = Vector3.new(10.6, 2.2, 0.16),
        plateX = 9.58, plateY = -1.85, plateZ = 13.5 },
    LEVIATHAN = { gearX = 7.8, gearZ = 12.5,
        screenCF = CFrame.new(0, 1.15, 17.3) * CFrame.Angles(0.18, 0, 0), screenSize = Vector3.new(7.4, 2.2, 0.22),
        plateX = 10.03, plateY = -3.3, plateZ = 13.0 },
    ZEPHYR = { gearX = 6.8, gearZ = 11.0, rampMat = SMOOTH,
        screenCF = CFrame.new(0, 1.45, 17.42) * CFrame.Angles(0.22, 0, 0), screenSize = Vector3.new(5.6, 1.9, 0.12),
        plateX = 9.58, plateY = -2.6, plateZ = 8.5 },
}
local SHIP_DESIGN = {}

-- Shared hull shell + functional parts for the new designs (same anchors as HAWK).
local function buildNewShip(kind)
    local meta = SHIP_META[kind]
    local pal = SHIP_PAL[kind]
    local opts = SHIP_OPTS[kind] or {}
    local model = Instance.new("Model")
    model.Name = meta.modelName
    local root = Instance.new("Part")
    root.Name = "Root"
    root.Size = Vector3.new(1, 1, 1)
    root.Anchored = true
    root.CanCollide = false
    root.CanQuery = false
    root.CanTouch = false
    root.Transparency = 1
    root.Parent = model
    local function P(name, size, cf, color, mat, o)
        return newPart(model, name, size, cf, color, mat, o)
    end
    local function strut(name, a, b, dia, color, mat, o)
        local d = b - a
        local len = d.Magnitude
        if len < 1e-3 then return nil end
        o = o or {}
        if o.shape == nil then o.shape = Enum.PartType.Cylinder end
        return P(name, Vector3.new(len, dia, dia), CFrame.lookAt((a + b) * 0.5, b) * CFrame.Angles(0, math.pi / 2, 0), color, mat or METAL, o)
    end
    -- The hull shell (roof, walls, windows, deck, nose, tail) is built by each design function below.

    -- landing gear
    local gearParts = {}
    local gx0, gz0 = opts.gearX or 6.8, opts.gearZ or 11
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -1, 1 }) do
            local gx, gz = sx * gx0, sz * gz0
            local strutExt = CFrame.new(gx, -5.75, gz) * CFrame.Angles(0, 0, math.pi / 2)
            local strutRet = CFrame.new(gx, -4.6, gz) * CFrame.Angles(0, 0, math.pi / 2)
            local padExt = CFrame.new(gx, -6.15, gz)
            local padRet = CFrame.new(gx, -5.0, gz)
            local strutPart = P("GearStrut", Vector3.new(1.0, 0.75, 0.75), strutExt, pal.steel, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            local pad = P("GearPad", Vector3.new(2.6, 0.3, 3.2), padExt, pal.dark, SMOOTH, { collide = true })
            gearParts[#gearParts + 1] = { part = strutPart, extended = strutExt, retracted = strutRet, collide = true }
            gearParts[#gearParts + 1] = { part = pad, extended = padExt, retracted = padRet, collide = true }
        end
    end

    -- rear ramp
    local hinge = G.rampHinge
    local doorParts = {}
    local function addDoorPart(size, offsetCF, color, mat, o)
        local part = P("Ramp", size, hinge * offsetCF, color, mat, o)
        doorParts[#doorParts + 1] = { part = part, offset = offsetCF }
        return part
    end
    addDoorPart(Vector3.new(6.2, G.rampLen, 0.35), CFrame.new(0, G.rampLen / 2, 0), pal.hull2, opts.rampMat or METAL, { collide = true })
    for _, ry in ipairs({ 1.0, 1.9, 2.8, 3.7, 4.6, 5.4 }) do
        addDoorPart(Vector3.new(6.0, 0.09, 0.05), CFrame.new(0, ry, 0.2), pal.armor, SMOOTH, {})
    end
    addDoorPart(Vector3.new(6.0, 0.35, 0.05), CFrame.new(0, G.rampLen - 0.25, 0.2), pal.accent2, NEON, {})
    addDoorPart(Vector3.new(6.0, 0.1, 0.05), CFrame.new(0, 0.25, 0.2), pal.accent, NEON, {})

    -- rope winch, drum, rope and hook
    P("RopeWinch", Vector3.new(2.2, 0.7, 1.0), CFrame.new(0, 3.5, -32.5), pal.armor, METAL, {})
    local ropeDrum = P("RopeDrum", Vector3.new(1.4, 0.5, 0.5), CFrame.new(0, 3.3, -32.75), pal.steel, METAL, { shape = Enum.PartType.Cylinder })
    local ropeDrumBolt = P("RopeDrumBolt", Vector3.new(0.12, 0.16, 0.16), CFrame.new(0.71, 3.5, -32.75), pal.dark, SMOOTH, {})
    local ropeDrumBolt2 = P("RopeDrumBolt2", Vector3.new(0.12, 0.16, 0.16), CFrame.new(0.71, 3.1, -32.75), pal.dark, SMOOTH, {})
    local ropePart = P("Rope", Vector3.new(1, 0.16, 0.16), CFrame.new(0, -50, 0), Color3.fromRGB(205, 190, 160), SMOOTH, { shape = Enum.PartType.Cylinder, transparency = 1 })
    local ropeHook = P("RopeHook", Vector3.new(0.55, 0.55, 0.55), CFrame.new(0, -50, 0), pal.accent2, NEON, { shape = Enum.PartType.Ball, transparency = 1 })

    -- panic button on the rear wall, left of the door
    local pbCF = CFrame.new(-4.4, -1.1, -21.92) * CFrame.Angles(0, math.pi / 2, 0)
    P("PanicBase", Vector3.new(0.2, 1.6, 1.6), pbCF, pal.armor, METAL, { shape = Enum.PartType.Cylinder })
    P("PanicRing", Vector3.new(0.08, 1.78, 1.78), pbCF * CFrame.new(-0.08, 0, 0), pal.accent2, NEON, { shape = Enum.PartType.Cylinder })
    P("PanicButton", Vector3.new(0.35, 1.0, 1.0), pbCF * CFrame.new(-0.2, 0, 0), Color3.fromRGB(255, 55, 45), NEON, { shape = Enum.PartType.Cylinder })

    -- flight screen; each design builds its own dashboard console around it
    local screenSize = opts.screenSize or Vector3.new(8.6, 2.3, 0.16)
    local screenCF = opts.screenCF or (CFrame.new(0, 1.05, 17.25) * CFrame.Angles(0.32, 0, 0))
    local screen = P("CockpitScreen", screenSize, screenCF, pal.dark, SMOOTH, {})
    local scrGui = Instance.new("SurfaceGui")
    scrGui.Face = Enum.NormalId.Front
    scrGui.CanvasSize = Vector2.new(math.floor(screenSize.X * 100), math.floor(screenSize.Y * 100))
    scrGui.LightInfluence = 0
    scrGui.Parent = screen
    local scrLbl = Instance.new("TextLabel")
    scrLbl.Position = UDim2.new(0, 14, 0, 10)
    scrLbl.Size = UDim2.new(1, -28, 1, -20)
    scrLbl.BackgroundTransparency = 1
    scrLbl.TextColor3 = pal.accentHot
    scrLbl.Font = Enum.Font.Code
    scrLbl.TextSize = math.floor(screenSize.X * 2.8)
    scrLbl.TextXAlignment = Enum.TextXAlignment.Left
    scrLbl.TextYAlignment = Enum.TextYAlignment.Top
    scrLbl.Text = meta.name .. " // FLIGHT CONTROL\nSTATUS  : STANDBY"
    scrLbl.Parent = scrGui

    -- pilot seat
    local seatParts = {
        P("PilotSeat", Vector3.new(2.3, 0.7, 2.0), CFrame.new(0, -2.45, 13.6), pal.seat, SMOOTH, { collide = true }),
        P("SeatBack", Vector3.new(2.3, 2.5, 0.45), CFrame.new(0, -0.85, 12.45), pal.seatLt, SMOOTH, { collide = true }),
        P("SeatArmL", Vector3.new(0.28, 0.5, 1.8), CFrame.new(-1.3, -1.95, 13.6), pal.seatLt, SMOOTH, { collide = true }),
        P("SeatArmR", Vector3.new(0.28, 0.5, 1.8), CFrame.new(1.3, -1.95, 13.6), pal.seatLt, SMOOTH, { collide = true }),
    }
    local seatOrig = {}
    for _, sp in ipairs(seatParts) do
        seatOrig[#seatOrig + 1] = { part = sp, color = sp.Color, mat = sp.Material }
    end
    P("SeatPedestal", Vector3.new(1.2, 1.2, 1.0), CFrame.new(0, -3.4, 13.6), pal.dark, METAL, { collide = true })
    local haloParts = {
        P("SeatHalo", Vector3.new(2.7, 0.14, 2.4), CFrame.new(0, -2.66, 13.6), pal.accent, NEON, { transparency = 1 }),
        P("SeatHaloBack", Vector3.new(2.7, 2.9, 0.14), CFrame.new(0, -0.85, 12.16), pal.accent, NEON, { transparency = 1 }),
    }
    local seatLight = Instance.new("PointLight")
    seatLight.Color = pal.accent
    seatLight.Range = 14
    seatLight.Brightness = 2.2
    seatLight.Shadows = false
    seatLight.Enabled = false
    seatLight.Parent = haloParts[1]

    -- elevator pad in the deck with roof opening
    local liftZ = -4.5
    local liftDownY, liftUpY = -4.08, 3.85
    local liftParts = {}
    local function liftPart(name, size, offsetCF, color, mat, o)
        local part = P(name, size, CFrame.new(0, liftDownY, liftZ) * offsetCF, color, mat, o)
        liftParts[#liftParts + 1] = { part = part, offset = offsetCF }
        return part
    end
    liftPart("LiftPlatform", Vector3.new(4.4, 0.3, 4.4), CFrame.new(), pal.steel, METAL, { collide = true })
    liftPart("LiftFloor", Vector3.new(4.0, 0.02, 4.0), CFrame.new(0, 0.16, 0), pal.inTrim, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        liftPart("LiftEdgeX", Vector3.new(0.16, 0.06, 4.4), CFrame.new(sx * 2.12, 0.16, 0), pal.accent, NEON, {})
        liftPart("LiftEdgeZ", Vector3.new(4.4, 0.06, 0.16), CFrame.new(0, 0.16, sx * 2.12), pal.accent, NEON, {})
    end
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -1, 1 }) do
            P("LiftPost", Vector3.new(0.2, 7.2, 0.2), CFrame.new(sx * 2.5, -0.4, liftZ + sz * 2.5), pal.inTrim, SMOOTH, {})
        end
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("LiftRimX", Vector3.new(0.14, 0.08, 5.5), CFrame.new(sx * 2.68, 4.02, liftZ), pal.accent2, NEON, {})
        P("LiftRimZ", Vector3.new(5.5, 0.08, 0.14), CFrame.new(0, 4.02, liftZ + sx * 2.68), pal.accent2, NEON, {})
    end
    local lift = { parts = liftParts, z = liftZ, downY = liftDownY, upY = liftUpY, y = 0, target = 0 }

    -- rear door sign inside
    local sign =     P("DoorSign", Vector3.new(4.6, 0.55, 0.08), CFrame.new(0, 2.78, -21.95), pal.dark, SMOOTH, {})
    local sg = Instance.new("SurfaceGui")
    sg.Face = Enum.NormalId.Back
    sg.CanvasSize = Vector2.new(460, 55)
    sg.LightInfluence = 0
    sg.Parent = sign
    local slbl = Instance.new("TextLabel")
    slbl.Size = UDim2.fromScale(1, 1)
    slbl.BackgroundTransparency = 1
    slbl.Text = meta.sign
    slbl.TextColor3 = pal.accent2
    slbl.Font = Enum.Font.GothamBold
    slbl.TextScaled = true
    slbl.Parent = sg

    -- hull name plates (per design position)
    local plx, ply, plz = opts.plateX or 9.55, opts.plateY or 2.55, opts.plateZ or 12
    for _, sx in ipairs({ -1, 1 }) do
        local plate = P("HullName", Vector3.new(0.08, 1.0, 8), CFrame.new(sx * plx, ply, plz), pal.dark, SMOOTH, {})
        local gui = Instance.new("SurfaceGui")
        gui.Face = (sx > 0) and Enum.NormalId.Right or Enum.NormalId.Left
        gui.CanvasSize = Vector2.new(800, 100)
        gui.LightInfluence = 0
        gui.Parent = plate
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.fromScale(1, 1)
        lbl.BackgroundTransparency = 1
        lbl.Text = meta.name
        lbl.TextColor3 = pal.white
        lbl.Font = Enum.Font.GothamBold
        lbl.TextScaled = true
        lbl.Parent = gui
    end

    -- design specific exterior and interior
    local design = SHIP_DESIGN[kind]
    if design then design(P, strut, pal, meta, opts) end

    local ship = {
        model = model,
        root = root,
        displayName = meta.name,
        haloColor = pal.accent,
        screenLabel = scrLbl,
        pilotSitCF = CFrame.new(0, -1.1, 13.75) * CFrame.Angles(0, math.pi, 0),
        standCF = CFrame.new(0, -1.0, 15.6) * CFrame.Angles(0, math.pi, 0),
        pilotHum = nil, eLatch = false, nearSeat = false,
        seatParts = seatParts, seatOrig = seatOrig, haloParts = haloParts, seatLight = seatLight, seatLit = false,
        elevator = lift, liftHint = false,
        autopilot = false, autoLatch = false, autoCenter = Vector3.new(), autoRadius = 220, autoAlt = 0, autoDir = 1,
        autoMode = "circle", modeLatch = false, autoYaw = 0, autoT = 0, autoA = 0, autoP0 = Vector3.new(), autoP1 = Vector3.new(), autoTarget = 1,
        doorParts = doorParts, doorHinge = hinge, gearParts = gearParts, gear = 1, doorAngle = 0, doorTarget = 0, doorHint = false,
        boardArmed = true, offShipT = 0, lastGroundY = nil,
        ropePart = ropePart, ropeHook = ropeHook, ropeDrum = ropeDrum, ropeDrumBolt = ropeDrumBolt, ropeDrumBolt2 = ropeDrumBolt2,
        drumAngle = 0, ropeAttached = false, ropeLen = ROPE_FREE_LEN, ropeLatch = false, ropeHint = false,
        panicLatch = false, panicHint = false, autolandSpot = nil, autolandSpeed = 0,
        pivot = CFrame.new(), state = "approach", yaw = 0, targetYaw = 0, roll = 0, pitch = 0, speed = 0,
        turnVel = 0, approachVy = 0,
        damageBoost = 0, prePanicMode = nil, toolCollideSaved = {}, uiAcc = 0, spaceLatch = false,
        landCF = CFrame.new(), hoverPos = Vector3.new(), descFrom = CFrame.new(), descT = 0, bobT = 0, bobY = 0, pilotLift = 0,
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

local shipKind = getgenv().__HAWK_KIND
if not SHIP_META[shipKind] then shipKind = "HAWK" end

--[[ OLD DESIGNS (replaced by new unique models below)
SHIP_DESIGN.MANTA = function(P, strut, pal, meta)
    local hull, hull2, armor, dark, steel = pal.hull, pal.hull2, pal.armor, pal.dark, pal.steel
    local cyan, cyanHot, amber = pal.accent, pal.accentHot, pal.accent2
    -- EXTERIOR: wide delta wings
    for _, sx in ipairs({ -1, 1 }) do
        local innerCF = CFrame.new(sx * 14.0, -1.2, 1.0) * CFrame.Angles(0, sx * 0.08, -sx * 0.03)
        P("WingInner", Vector3.new(9.0, 0.7, 18.0), innerCF, hull2, SMOOTH, { collide = true })
        P("WingInnerStripe", Vector3.new(1.0, 0.1, 15.0), innerCF * CFrame.new(sx * 2.2, 0.38, 0), cyan, NEON, {})
        local outerCF = CFrame.new(sx * 23.2, -1.4, -3.6) * CFrame.Angles(0, sx * 0.32, -sx * 0.05)
        P("WingOuter", Vector3.new(10.0, 0.55, 9.5), outerCF, armor, SMOOTH, { collide = true })
        P("WingOuterStripe", Vector3.new(7.0, 0.1, 0.5), outerCF * CFrame.new(0, 0.32, 3.6), cyan, NEON, {})
        local finCF = CFrame.new(sx * 27.8, 0.5, -5.6) * CFrame.Angles(0, sx * 0.32, -sx * 0.32)
        P("WingTipFin", Vector3.new(0.5, 3.2, 3.4), finCF, hull, SMOOTH, {})
        P("WingTipLight", Vector3.new(0.62, 0.26, 0.9), finCF * CFrame.new(0, 1.6, 0.8), cyan, NEON, {})
        -- ducted lift fan sitting on the wing root
        local fx, fz = sx * 14.4, 8.0
        P("FanDuct", Vector3.new(1.4, 6.2, 6.2), CFrame.new(fx, -0.35, fz) * CFrame.Angles(0, 0, math.pi / 2), hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
        P("FanRing", Vector3.new(0.3, 6.5, 6.5), CFrame.new(fx, 0.42, fz) * CFrame.Angles(0, 0, math.pi / 2), cyan, NEON, { shape = Enum.PartType.Cylinder })
        for i = 0, 3 do
            P("FanBlade", Vector3.new(5.4, 0.12, 0.7), CFrame.new(fx, -0.30, fz) * CFrame.Angles(0, i * math.pi / 4, 0), dark, SMOOTH, {})
        end
        P("FanHub", Vector3.new(0.9, 0.9, 0.9), CFrame.new(fx, -0.28, fz), armor, SMOOTH, { shape = Enum.PartType.Ball })
        P("SideBand", Vector3.new(0.12, 0.5, 39), CFrame.new(sx * 9.56, 0.2, -2), pal.white, SMOOTH, {})
        P("SideStrip2", Vector3.new(0.12, 0.12, 39), CFrame.new(sx * 9.56, -0.5, -2), cyan, NEON, {})
    end
    -- glass canopy on the roof front
    P("CanopyGlass", Vector3.new(7.2, 1.7, 8.8), CFrame.new(0, 4.9, 12.5) * CFrame.Angles(0.18, 0, 0), cyanHot, GLASS, { transparency = 0.55 })
    for _, cz in ipairs({ 8.1, 16.9 }) do
        for _, sx in ipairs({ -1, 1 }) do
            P("CanopyRib", Vector3.new(0.45, 1.9, 0.45), CFrame.new(sx * 3.6, 4.85, cz), hull2, SMOOTH, {})
        end
    end
    P("CanopyRibTop", Vector3.new(7.7, 0.3, 0.45), CFrame.new(0, 5.75, 12.5), hull2, SMOOTH, {})
    -- flat pointed nose
    local nose = {
        { w = 17.0, y0 = -3.6, y1 = 3.0, z0 = 19.0, z1 = 23.0, col = hull2 },
        { w = 12.0, y0 = -2.6, y1 = 2.2, z0 = 23.0, z1 = 26.0, col = armor },
        { w = 7.0, y0 = -1.6, y1 = 1.4, z0 = 26.0, z1 = 28.4, col = hull2 },
        { w = 3.2, y0 = -0.8, y1 = 0.8, z0 = 28.4, z1 = 30.2, col = armor },
    }
    for i, n in ipairs(nose) do
        P("Nose" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    P("NoseStripe", Vector3.new(4.0, 0.1, 2.6), CFrame.new(0, 0.85, 25.4), cyan, NEON, {})
    P("NoseEyeL", Vector3.new(0.5, 0.5, 0.5), CFrame.new(-1.5, 0.1, 29.9), cyanHot, NEON, { shape = Enum.PartType.Ball })
    P("NoseEyeR", Vector3.new(0.5, 0.5, 0.5), CFrame.new(1.5, 0.1, 29.9), cyanHot, NEON, { shape = Enum.PartType.Ball })
    -- slim low tail spine holding the winch
    P("Tail1", Vector3.new(10.0, 1.0, 4.0), CFrame.new(0, 3.8, -25.0), hull2, SMOOTH, { collide = true })
    P("Tail2", Vector3.new(6.0, 0.9, 4.5), CFrame.new(0, 4.0, -29.2), armor, SMOOTH, { collide = true })
    P("Tail3", Vector3.new(3.2, 0.8, 3.5), CFrame.new(0, 4.0, -32.0), hull2, SMOOTH, { collide = true })
    -- ventral sensor pod under the belly
    P("BellyPod", Vector3.new(6.0, 1.2, 1.4), CFrame.new(0, -5.5, 6.0) * CFrame.Angles(0, math.pi / 2, 0), hull, METAL, { shape = Enum.PartType.Cylinder })
    P("BellyPodEye", Vector3.new(0.45, 0.45, 0.45), CFrame.new(0, -5.5, 9.2), cyanHot, NEON, { shape = Enum.PartType.Ball })
    -- INTERIOR
    for _, gx in ipairs({ -1.4, 1.4 }) do
        P("WalkGlow", Vector3.new(0.12, 0.04, 38), CFrame.new(gx, -3.96, -2), cyan, NEON, {})
    end
    P("FloorGlassFrame", Vector3.new(5.2, 0.08, 5.2), CFrame.new(0, -3.97, 8.6), armor, SMOOTH, {})
    P("FloorGlass", Vector3.new(4.4, 0.1, 4.4), CFrame.new(0, -3.95, 8.6), cyanHot, GLASS, { transparency = 0.55 })
    P("CoPilotBase", Vector3.new(2.1, 0.7, 1.9), CFrame.new(3.3, -2.45, 13.6), pal.seat, SMOOTH, { collide = true })
    P("CoPilotPedestal", Vector3.new(1.1, 1.2, 0.9), CFrame.new(3.3, -3.4, 13.6), dark, METAL, { collide = true })
    P("CoPilotBack", Vector3.new(2.1, 2.3, 0.45), CFrame.new(3.3, -0.95, 12.5), pal.seatLt, SMOOTH, { collide = true })
    for _, tz in ipairs({ -15, -10, -5, 0, 5 }) do
        for _, tx in ipairs({ -5.6, 5.6 }) do
            P("TieRing", Vector3.new(0.6, 0.14, 0.6), CFrame.new(tx, -3.9, tz), steel, METAL, { shape = Enum.PartType.Cylinder })
        end
    end
    P("Crate1", Vector3.new(3.0, 2.2, 3.0), CFrame.new(-6.2, -2.85, 2.8), armor, SMOOTH, { collide = true })
    P("Crate1Strap", Vector3.new(3.06, 0.22, 3.06), CFrame.new(-6.2, -2.85, 2.8), dark, SMOOTH, {})
    P("Crate2", Vector3.new(2.4, 1.8, 2.4), CFrame.new(-6.4, -3.05, -1.4), hull2, SMOOTH, { collide = true })
    P("Crate2Strap", Vector3.new(2.46, 0.2, 2.46), CFrame.new(-6.4, -3.05, -1.4), cyan, NEON, {})
    P("Crate3", Vector3.new(2.2, 1.6, 2.2), CFrame.new(6.4, -3.15, -1.6), hull2, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        P("SideConsole", Vector3.new(0.8, 1.1, 12), CFrame.new(sx * 8.3, -3.35, 6.0), hull2, SMOOTH, { collide = true })
        P("SideConsoleGlow", Vector3.new(0.1, 0.12, 11.4), CFrame.new(sx * 7.88, -2.82, 6.0), cyan, NEON, {})
    end
    for _, lz in ipairs({ -15, -8, 1, 10 }) do
        P("CeilBar", Vector3.new(3.6, 0.1, 0.5), CFrame.new(0, 3.12, lz), cyanHot, NEON, {})
    end
    local function addLight(pos, color, range, brightness)
        local p = P("LightNode", Vector3.new(0.2, 0.1, 0.2), CFrame.new(pos), dark, SMOOTH, { transparency = 1 })
        local l = Instance.new("PointLight")
        l.Color = color; l.Range = range; l.Brightness = brightness; l.Shadows = false
        l.Parent = p
    end
    addLight(Vector3.new(0, 2.6, 8), Color3.fromRGB(255, 190, 130), 26, 1.2)
    addLight(Vector3.new(0, 2.6, -10), Color3.fromRGB(200, 230, 255), 26, 1.2)
    addLight(Vector3.new(0, -2.6, 8.6), Color3.fromRGB(120, 200, 255), 14, 0.9)
end

local function buildShip(kind)
    kind = kind or shipKind
    if kind == "MANTA" or kind == "LEVIATHAN" or kind == "ZEPHYR" then
        return buildNewShip(kind)
    end
    return buildHawkShip()
end

SHIP_DESIGN.LEVIATHAN = function(P, strut, pal, meta)
    local hull, hull2, armor, dark, steel = pal.hull, pal.hull2, pal.armor, pal.dark, pal.steel
    local yellow, red = pal.accent, pal.accent2
    -- EXTERIOR: riveted armor ribs on the side walls (between the windows)
    for _, sx in ipairs({ -1, 1 }) do
        for _, z in ipairs({ -21.03, -14.69, -8.34, -2.0, 4.34, 10.69, 17.03 }) do
            P("ArmorRib", Vector3.new(0.5, 7.4, 1.6), CFrame.new(sx * 9.78, -0.7, z), armor, METAL, {})
            for _, ry in ipairs({ -3.0, -0.7, 1.6 }) do
                P("Rivet", Vector3.new(0.34, 0.34, 0.34), CFrame.new(sx * 10.06, ry, z), pal.steel, METAL, { shape = Enum.PartType.Ball })
            end
        end
        P("BeltArmor", Vector3.new(0.45, 1.4, 40), CFrame.new(sx * 9.7, -3.6, -2), armor, METAL, {})
        P("BeltStripe", Vector3.new(0.5, 0.35, 40), CFrame.new(sx * 9.72, -2.7, -2), yellow, NEON, {})
        for ri = 0, 9 do
            P("BeltRivet", Vector3.new(0.3, 0.3, 0.3), CFrame.new(sx * 9.95, -3.6, -20 + ri * 4), pal.steel, METAL, { shape = Enum.PartType.Ball })
        end
    end
    -- roof armor plates (keep the elevator opening clear)
    P("RoofPlateFront", Vector3.new(5.0, 0.5, 13.0), CFrame.new(0, 4.05, 11.0), armor, METAL, {})
    P("RoofPlateRear", Vector3.new(5.0, 0.5, 9.0), CFrame.new(0, 4.05, -13.0), armor, METAL, {})
    -- armored bridge tower on the front roof
    P("TowerBody", Vector3.new(8.2, 3.0, 6.0), CFrame.new(0, 5.6, 12.5), hull2, METAL, { collide = true })
    P("TowerCap", Vector3.new(9.0, 0.4, 6.8), CFrame.new(0, 7.3, 12.5), armor, METAL, {})
    P("TowerWindow", Vector3.new(6.4, 0.8, 0.2), CFrame.new(0, 6.0, 15.58), pal.glass, GLASS, { transparency = 0.45 })
    for _, sx in ipairs({ -1, 1 }) do
        P("TowerSlit", Vector3.new(0.2, 0.8, 3.6), CFrame.new(sx * 4.16, 6.0, 12.5), pal.glass, GLASS, { transparency = 0.45 })
    end
    P("TowerMast", Vector3.new(3.2, 0.18, 0.18), CFrame.new(0, 9.05, 12.5) * CFrame.Angles(0, 0, math.pi / 2), steel, METAL, { shape = Enum.PartType.Cylinder })
    P("TowerBeacon", Vector3.new(0.45, 0.45, 0.45), CFrame.new(0, 10.8, 12.5), red, NEON, { shape = Enum.PartType.Ball })
    -- big armored balloon above the hull
    P("Balloon", Vector3.new(15.0, 12.0, 36.0), CFrame.new(0, 17.0, 1.0), Color3.fromRGB(122, 56, 42), SMOOTH, { shape = Enum.PartType.Ball })
    for _, b in ipairs({ { 0, 15.8, 12.8, 2.2 }, { -8, 14.2, 11.55, 1.8 }, { 8, 14.2, 11.55, 1.8 }, { -14, 10.2, 8.35, 1.6 }, { 14, 10.2, 8.35, 1.6 } }) do
        P("BalloonBand", Vector3.new(b[2], b[3], b[4]), CFrame.new(0, 17.0, 1.0 + b[1]), armor, METAL, { shape = Enum.PartType.Ball })
    end
    P("BalloonNose", Vector3.new(3.4, 3.4, 3.4), CFrame.new(0, 17.0, 19.3), armor, METAL, { shape = Enum.PartType.Ball })
    P("BalloonTail", Vector3.new(2.8, 2.8, 2.8), CFrame.new(0, 17.0, -17.3), armor, METAL, { shape = Enum.PartType.Ball })
    P("BalloonFinV", Vector3.new(0.45, 4.2, 3.0), CFrame.new(0, 17.0, -20.8), armor, METAL, {})
    P("BalloonFinH", Vector3.new(4.2, 0.45, 3.0), CFrame.new(0, 17.0, -20.8), armor, METAL, {})
    for _, sx in ipairs({ -1, 1 }) do
        strut("CableA", Vector3.new(sx * 5.8, 12.4, 11), Vector3.new(sx * 8.4, 4.15, 11), 0.22, dark, METAL)
        strut("CableB", Vector3.new(sx * 5.8, 12.4, -9), Vector3.new(sx * 8.4, 4.15, -9), 0.22, dark, METAL)
    end
    strut("CableFront", Vector3.new(0, 15.2, 17.8), Vector3.new(0, 4.2, 17.5), 0.22, dark, METAL)
    strut("CableRear", Vector3.new(0, 15.2, -15.8), Vector3.new(0, 4.2, -15.0), 0.22, dark, METAL)
    -- heavy tail boom + H tail fins
    P("Tail1", Vector3.new(15.0, 2.2, 3.5), CFrame.new(0, 3.8, -24.75), hull2, SMOOTH, { collide = true })
    P("Tail2", Vector3.new(11.0, 2.0, 3.0), CFrame.new(0, 4.1, -28.0), armor, SMOOTH, { collide = true })
    P("Tail3", Vector3.new(7.0, 1.8, 3.0), CFrame.new(0, 4.2, -31.0), hull2, SMOOTH, { collide = true })
    P("Tail4", Vector3.new(4.0, 1.6, 2.0), CFrame.new(0, 4.4, -32.6), armor, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        local finCF = CFrame.new(sx * 6.2, 8.6, -29.5)
        P("TailFin", Vector3.new(0.8, 6.5, 5.0), finCF, armor, METAL, {})
        P("TailFinEdge", Vector3.new(0.86, 0.55, 0.5), finCF * CFrame.new(0, 2.9, -2.2), red, NEON, {})
    end
    P("TailCrossBar", Vector3.new(13.2, 0.7, 3.0), CFrame.new(0, 11.6, -29.5), hull2, SMOOTH, {})
    -- three engines on each side
    for _, sx in ipairs({ -1, 1 }) do
        for _, ez in ipairs({ -16, -8, 0 }) do
            local ex, ey = sx * 12.4, -2.4
            local rot = CFrame.new(ex, ey, ez) * CFrame.Angles(0, -math.pi / 2, 0)
            P("EnginePod", Vector3.new(6.2, 3.4, 3.4), rot, hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            P("EngineIntake", Vector3.new(0.7, 3.7, 3.7), rot * CFrame.new(3.1, 0, 0), armor, SMOOTH, { shape = Enum.PartType.Cylinder, collide = true })
            P("EngineNozzle", Vector3.new(1.4, 2.8, 2.8), rot * CFrame.new(-3.5, 0, 0), dark, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            P("EngineGlow", Vector3.new(0.2, 2.4, 2.4), rot * CFrame.new(-4.2, 0, 0), pal.accentHot, NEON, { shape = Enum.PartType.Cylinder })
            P("EngineRing", Vector3.new(0.28, 3.5, 3.5), rot * CFrame.new(-1.2, 0, 0), yellow, NEON, { shape = Enum.PartType.Cylinder })
            P("EnginePylon", Vector3.new(4.0, 1.8, 3.0), CFrame.new(sx * 10.8, ey + 0.4, ez), armor, SMOOTH, { collide = true })
        end
    end
    -- blocky bow
    local nose = {
        { w = 18.0, y0 = -4.0, y1 = 3.2, z0 = 19.0, z1 = 22.5, col = hull2 },
        { w = 15.0, y0 = -3.2, y1 = 2.8, z0 = 22.5, z1 = 24.5, col = armor },
        { w = 15.0, y0 = -2.4, y1 = 2.0, z0 = 24.5, z1 = 25.3, col = hull2 },
    }
    for i, n in ipairs(nose) do
        P("Nose" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    P("BowBarTop", Vector3.new(13.0, 0.5, 0.5), CFrame.new(0, -0.6, 25.7), steel, METAL, {})
    P("BowBarLow", Vector3.new(13.0, 0.5, 0.5), CFrame.new(0, -2.6, 25.7), steel, METAL, {})
    P("BowStripe", Vector3.new(14.0, 0.3, 0.2), CFrame.new(0, 1.0, 25.42), yellow, NEON, {})
    -- INTERIOR
    for i = -3, 3 do
        P("HazardStripe", Vector3.new(1.5, 0.05, 0.6), CFrame.new(i * 2.4, -3.96, -20.4), (i % 2 == 0) and yellow or dark, SMOOTH, {})
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("WallPlate", Vector3.new(0.14, 1.9, 38), CFrame.new(sx * 8.42, -3.0, -2), armor, METAL, {})
        P("WallPipe", Vector3.new(36, 0.45, 0.45), CFrame.new(sx * 4.7, 2.75, -2.5) * CFrame.Angles(0, math.pi / 2, 0), steel, METAL, { shape = Enum.PartType.Cylinder })
        for _, pz in ipairs({ -19, -12, -5, 2, 9, 16 }) do
            P("PipeClamp", Vector3.new(0.7, 0.62, 0.4), CFrame.new(sx * 4.7, 2.75, pz), dark, SMOOTH, {})
        end
    end
    for _, cz in ipairs({ -13, -10 }) do
        for _, sx in ipairs({ -1, 1 }) do
            P("Chain", Vector3.new(1.8, 0.14, 0.14), CFrame.new(sx * 4.0, 2.1, cz) * CFrame.Angles(0, 0, math.pi / 2), steel, METAL, { shape = Enum.PartType.Cylinder })
            P("ChainHook", Vector3.new(0.45, 0.45, 0.45), CFrame.new(sx * 4.0, 1.1, cz), dark, METAL, { shape = Enum.PartType.Ball })
        end
    end
    P("CrateA", Vector3.new(3.2, 2.6, 3.2), CFrame.new(-6.4, -2.7, 9.4), hull2, SMOOTH, { collide = true })
    P("CrateB", Vector3.new(2.4, 2.0, 2.4), CFrame.new(-6.4, -0.4, 9.4), armor, SMOOTH, { collide = true })
    P("CrateBStripe", Vector3.new(2.46, 0.2, 2.46), CFrame.new(-6.4, -0.4, 9.4), yellow, NEON, {})
    P("CrateC", Vector3.new(2.2, 1.8, 2.2), CFrame.new(6.6, -3.1, 9.6), hull2, SMOOTH, { collide = true })
    for _, bp in ipairs({ { 6.8, 3.2 }, { 6.8, 1.3 }, { 5.5, 2.2 } }) do
        P("Barrel", Vector3.new(2.3, 1.3, 1.3), CFrame.new(bp[1], -2.85, bp[2]) * CFrame.Angles(0, 0, math.pi / 2), armor, METAL, { shape = Enum.PartType.Cylinder, collide = true })
    end
    -- ladder on the right wall
    for _, lz in ipairs({ 13.2, 14.4 }) do
        P("LadderRail", Vector3.new(0.14, 6.8, 0.14), CFrame.new(8.3, -0.6, lz), yellow, SMOOTH, {})
    end
    for i = 0, 5 do
        P("LadderRung", Vector3.new(0.12, 0.12, 1.3), CFrame.new(8.3, -3.4 + i * 1.0, 13.8), yellow, SMOOTH, {})
    end
    -- rear wall vent fan
    P("VentRing", Vector3.new(0.3, 2.6, 2.6), CFrame.new(6.3, 1.4, -21.85) * CFrame.Angles(0, math.pi / 2, 0), armor, METAL, { shape = Enum.PartType.Cylinder })
    P("VentHub", Vector3.new(0.6, 0.6, 0.6), CFrame.new(6.3, 1.4, -21.8), dark, METAL, { shape = Enum.PartType.Ball })
    for i = 0, 2 do
        P("VentBlade", Vector3.new(1.1, 0.18, 0.3), CFrame.new(6.3, 1.4, -21.8) * CFrame.Angles(0, 0, i * math.pi / 3), steel, SMOOTH, {})
    end
    for _, lz in ipairs({ -15, -6, 2, 11 }) do
        P("CeilLight", Vector3.new(2.4, 0.12, 0.6), CFrame.new(0, 3.12, lz), pal.accentHot, NEON, {})
    end
    for _, sx in ipairs({ -1, 1 }) do
        for _, wz in ipairs({ 2, -12 }) do
            P("WarnLight", Vector3.new(0.14, 0.3, 0.6), CFrame.new(sx * 8.42, 0.6, wz), red, NEON, {})
        end
    end
    local function addLight(pos, color, range, brightness)
        local p = P("LightNode", Vector3.new(0.2, 0.1, 0.2), CFrame.new(pos), dark, SMOOTH, { transparency = 1 })
        local l = Instance.new("PointLight")
        l.Color = color; l.Range = range; l.Brightness = brightness; l.Shadows = false
        l.Parent = p
    end
    addLight(Vector3.new(0, 2.4, -8), Color3.fromRGB(255, 120, 70), 22, 1.0)
    addLight(Vector3.new(0, 2.4, 8), Color3.fromRGB(255, 200, 120), 24, 1.2)
    addLight(Vector3.new(0, -2.6, 12), Color3.fromRGB(255, 190, 110), 14, 0.8)
end

SHIP_DESIGN.ZEPHYR = function(P, strut, pal, meta)
    local hull, hull2, brass, dark, steel = pal.hull, pal.hull2, pal.armor, pal.dark, pal.steel
    local warm, cream = pal.accent, pal.accentHot
    local canvas = Color3.fromRGB(238, 226, 194)
    local tan = Color3.fromRGB(212, 196, 160)
    local velvet = Color3.fromRGB(150, 48, 44)
    -- EXTERIOR: brass railing along the roof edges
    for _, sx in ipairs({ -1, 1 }) do
        P("RoofRail", Vector3.new(0.14, 0.14, 41), CFrame.new(sx * 8.7, 4.65, -2), brass, METAL, {})
        for i = 0, 9 do
            local rz = -21 + i * 4.3
            P("RailPost", Vector3.new(0.62, 0.12, 0.12), CFrame.new(sx * 8.7, 4.3, rz) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
        end
        -- brass trim strips and ribs on the side walls
        P("BrassTrim", Vector3.new(0.12, 0.16, 40), CFrame.new(sx * 9.56, 2.62, -2), brass, METAL, {})
        for _, z in ipairs({ -21.03, -14.69, -8.34, -2.0, 4.34, 10.69, 17.03 }) do
            P("WallRib", Vector3.new(0.3, 7.4, 0.5), CFrame.new(sx * 9.6, -0.7, z), brass, METAL, {})
        end
    end
    -- balloon above the hull
    P("Balloon", Vector3.new(14.0, 12.0, 38.0), CFrame.new(0, 15.0, 1.0), canvas, SMOOTH, { shape = Enum.PartType.Ball })
    for _, b in ipairs({ { 0, 14.9, 12.9, 2.2 }, { -9, 13.0, 11.2, 1.7 }, { 9, 13.0, 11.2, 1.7 }, { -15, 9.2, 8.0, 1.5 }, { 15, 9.2, 8.0, 1.5 } }) do
        P("NetBand", Vector3.new(b[2], b[3], b[4]), CFrame.new(0, 15.0, 1.0 + b[1]), tan, SMOOTH, { shape = Enum.PartType.Ball })
    end
    P("BalloonNose", Vector3.new(3.4, 3.4, 3.4), CFrame.new(0, 15.0, 20.3), brass, METAL, { shape = Enum.PartType.Ball })
    P("BalloonTail", Vector3.new(2.6, 2.6, 2.6), CFrame.new(0, 15.0, -18.3), brass, METAL, { shape = Enum.PartType.Ball })
    P("TopMast", Vector3.new(3.0, 0.14, 0.14), CFrame.new(0, 22.4, 1.0) * CFrame.Angles(0, 0, math.pi / 2), dark, METAL, { shape = Enum.PartType.Cylinder })
    P("TopFlag", Vector3.new(1.6, 1.0, 0.08), CFrame.new(0.85, 23.3, 1.0), velvet, SMOOTH, {})
    -- suspension ropes from the balloon to the roof
    local ropeCol = Color3.fromRGB(86, 66, 44)
    for _, sx in ipairs({ -1, 1 }) do
        strut("SuspRopeA", Vector3.new(sx * 4.9, 10.8, 1.0), Vector3.new(sx * 8.5, 4.3, 1.0), 0.16, ropeCol, SMOOTH)
        for _, z in ipairs({ 13.0, -11.0 }) do
            strut("SuspRopeB", Vector3.new(sx * 3.8, 11.75, z), Vector3.new(sx * 8.5, 4.3, z), 0.16, ropeCol, SMOOTH)
        end
    end
    strut("SuspRopeBow", Vector3.new(0, 13.5, 18.5), Vector3.new(0, 4.3, 17.8), 0.16, ropeCol, SMOOTH)
    strut("SuspRopeStern", Vector3.new(0, 13.5, -16.5), Vector3.new(0, 4.3, -15.5), 0.16, ropeCol, SMOOTH)
    -- four propellers on outrigger arms
    for _, sx in ipairs({ -1, 1 }) do
        for _, pz in ipairs({ 8.0, -8.0 }) do
            local px, py = sx * 12.8, -1.6
            P("PropArm", Vector3.new(3.6, 0.55, 0.8), CFrame.new(sx * 11.0, py, pz), hull2, SMOOTH, { collide = true })
            local rot = CFrame.new(px, py, pz) * CFrame.Angles(0, -math.pi / 2, 0)
            P("PropPod", Vector3.new(2.6, 1.5, 1.5), rot, hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            P("PropSpinner", Vector3.new(0.7, 0.7, 0.7), rot * CFrame.new(1.5, 0, 0), brass, METAL, { shape = Enum.PartType.Ball })
            for i = 0, 3 do
                P("PropBlade", Vector3.new(0.22, 3.0, 0.2), CFrame.new(px, py, pz + 1.3) * CFrame.Angles(0, 0, i * math.pi / 4), dark, SMOOTH, {})
            end
        end
    end
    -- bowsprit and wooden stepped bow
    strut("Bowsprit", Vector3.new(0, -2.2, 19.6), Vector3.new(0, 0.6, 30.5), 0.45, hull2, SMOOTH)
    P("BowspritTip", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 0.62, 30.8), brass, METAL, { shape = Enum.PartType.Ball })
    local nose = {
        { w = 19.0, y0 = -4.2, y1 = 3.4, z0 = 19.0, z1 = 22.5, col = hull2 },
        { w = 15.0, y0 = -3.4, y1 = 2.8, z0 = 22.5, z1 = 25.5, col = hull },
        { w = 11.0, y0 = -2.4, y1 = 2.1, z0 = 25.5, z1 = 27.5, col = hull2 },
        { w = 6.5, y0 = -1.4, y1 = 1.3, z0 = 27.5, z1 = 29.2, col = hull },
        { w = 2.6, y0 = -0.5, y1 = 0.7, z0 = 29.2, z1 = 30.2, col = brass },
    }
    for i, n in ipairs(nose) do
        P("Nose" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    -- wooden keel, tail boom and rudder
    P("Keel", Vector3.new(5.0, 0.8, 44), CFrame.new(0, -5.55, -2), hull, SMOOTH, { collide = true })
    P("Tail1", Vector3.new(9.0, 1.3, 4.0), CFrame.new(0, 3.9, -25.0), hull2, SMOOTH, { collide = true })
    P("Tail2", Vector3.new(5.5, 1.1, 4.5), CFrame.new(0, 4.0, -29.2), hull, SMOOTH, { collide = true })
    P("Tail3", Vector3.new(3.0, 1.0, 3.5), CFrame.new(0, 4.0, -32.0), hull2, SMOOTH, { collide = true })
    P("TailStrap", Vector3.new(5.6, 1.2, 0.3), CFrame.new(0, 4.0, -27.4), brass, METAL, {})
    P("Rudder", Vector3.new(0.45, 3.0, 2.4), CFrame.new(0, 6.2, -32.0), hull2, SMOOTH, {})
    -- INTERIOR: wood planks, carpet, lounge, bed, bookshelf, steering wheel
    for i = 0, 23 do
        P("Plank", Vector3.new(16.8, 0.04, 1.55), CFrame.new(0, -3.97, -21 + i * 1.7), (i % 2 == 0) and Color3.fromRGB(104, 68, 38) or Color3.fromRGB(88, 56, 30), SMOOTH, {})
    end
    P("Carpet", Vector3.new(3.6, 0.06, 14.0), CFrame.new(0, -3.94, 6.0), velvet, SMOOTH, {})
    -- sofa on the left wall
    P("SofaBase", Vector3.new(2.8, 1.2, 5.2), CFrame.new(-7.2, -3.3, 4.0), pal.seat, SMOOTH, { collide = true })
    P("SofaBack", Vector3.new(0.7, 2.2, 5.2), CFrame.new(-8.25, -1.9, 4.0), pal.seatLt, SMOOTH, { collide = true })
    for _, az in ipairs({ 1.55, 6.45 }) do
        P("SofaArm", Vector3.new(2.8, 1.6, 0.6), CFrame.new(-7.2, -2.1, az), pal.seatLt, SMOOTH, { collide = true })
    end
    -- coffee table with a tea pot and a cup
    P("TableTop", Vector3.new(2.0, 0.24, 3.0), CFrame.new(-4.3, -2.75, 4.0), pal.inTrim, SMOOTH, { collide = true })
    for _, lx in ipairs({ -5.1, -3.5 }) do
        for _, lz in ipairs({ 2.8, 5.2 }) do
            P("TableLeg", Vector3.new(0.22, 1.2, 0.22), CFrame.new(lx, -3.4, lz), dark, METAL, { collide = true })
        end
    end
    P("TeaPot", Vector3.new(0.35, 0.5, 0.5), CFrame.new(-4.5, -2.5, 4.2) * CFrame.Angles(0, 0, math.pi / 2), pal.white, SMOOTH, { shape = Enum.PartType.Cylinder })
    P("TeaCup", Vector3.new(0.25, 0.3, 0.3), CFrame.new(-4.0, -2.55, 3.4) * CFrame.Angles(0, 0, math.pi / 2), pal.white, SMOOTH, { shape = Enum.PartType.Cylinder })
    -- armchair on the right wall
    P("ChairBase", Vector3.new(2.8, 1.2, 3.2), CFrame.new(7.2, -3.3, 4.5), pal.seat, SMOOTH, { collide = true })
    P("ChairBack", Vector3.new(0.7, 2.2, 3.2), CFrame.new(8.25, -1.9, 4.5), pal.seatLt, SMOOTH, { collide = true })
    for _, az in ipairs({ 3.05, 5.95 }) do
        P("ChairArm", Vector3.new(2.8, 1.6, 0.6), CFrame.new(7.2, -2.1, az), pal.seatLt, SMOOTH, { collide = true })
    end
    -- bed in the right rear
    P("BedFrame", Vector3.new(3.6, 0.7, 5.6), CFrame.new(6.4, -3.55, -14.0), pal.inTrim, SMOOTH, { collide = true })
    P("Mattress", Vector3.new(3.2, 0.5, 5.2), CFrame.new(6.4, -2.95, -14.0), Color3.fromRGB(240, 230, 205), SMOOTH, { collide = true })
    P("Pillow", Vector3.new(2.4, 0.3, 1.0), CFrame.new(6.4, -2.6, -11.9), pal.white, SMOOTH, { collide = true })
    P("Blanket", Vector3.new(3.3, 0.12, 2.6), CFrame.new(6.4, -2.66, -15.4), velvet, SMOOTH, {})
    P("NightStand", Vector3.new(1.2, 1.4, 1.2), CFrame.new(8.0, -3.3, -17.2), pal.inTrim, SMOOTH, { collide = true })
    P("BedLampStem", Vector3.new(0.5, 0.12, 0.12), CFrame.new(8.0, -2.4, -17.2) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
    local bedBulb = P("BedLampShade", Vector3.new(0.5, 0.4, 0.5), CFrame.new(8.0, -2.05, -17.2), warm, NEON, {})
    -- bookshelf on the left rear wall
    P("ShelfBack", Vector3.new(0.25, 4.2, 6.6), CFrame.new(-8.42, -1.8, -14.0), pal.inFloor, SMOOTH, {})
    local bookCols = { Color3.fromRGB(150, 52, 48), Color3.fromRGB(64, 96, 120), Color3.fromRGB(184, 150, 70), Color3.fromRGB(86, 116, 78) }
    for s = 0, 3 do
        local sy = -3.4 + s * 1.15
        P("ShelfBoard", Vector3.new(0.9, 0.14, 6.4), CFrame.new(-8.0, sy, -14.0), brass, METAL, {})
        for b = 0, 8 do
            if ((s + b) % 5) ~= 4 then
                local bh = 0.8 + ((s * 3 + b) % 3) * 0.12
                P("Book", Vector3.new(0.55, bh, 0.46), CFrame.new(-7.98, sy + 0.07 + bh / 2, -16.9 + b * 0.7), bookCols[((s + b) % 4) + 1], SMOOTH, {})
            end
        end
    end
    -- wooden steering wheel in front of the pilot seat
    local wheelCF = CFrame.new(0, 0.95, 15.9) * CFrame.Angles(-0.45, 0, 0)
    for i = 0, 7 do
        local ang = i * math.pi / 4
        P("WheelRim", Vector3.new(0.9, 0.22, 0.2), wheelCF * CFrame.new(math.cos(ang) * 1.05, math.sin(ang) * 1.05, 0) * CFrame.Angles(0, 0, ang + math.pi / 2), pal.inTrim, SMOOTH, {})
    end
    for _, ang in ipairs({ 0, math.pi / 2, math.pi, 3 * math.pi / 2 }) do
        P("WheelSpoke", Vector3.new(0.95, 0.13, 0.13), wheelCF * CFrame.new(math.cos(ang) * 0.5, math.sin(ang) * 0.5, 0) * CFrame.Angles(0, 0, ang), brass, METAL, {})
    end
    P("WheelHub", Vector3.new(0.45, 0.45, 0.45), wheelCF * CFrame.new(0, 0, 0.05), brass, METAL, { shape = Enum.PartType.Ball })
    strut("WheelColumn", Vector3.new(0, -0.3, 16.6), Vector3.new(0, 0.9, 15.95), 0.28, dark, SMOOTH)
    -- wainscot panels, ceiling beams, sconces and lanterns
    for _, sx in ipairs({ -1, 1 }) do
        P("Wainscot", Vector3.new(0.12, 1.8, 38), CFrame.new(sx * 8.43, -3.05, -2), pal.inFloor, SMOOTH, {})
        for _, lz in ipairs({ 10, -1, -11 }) do
            P("SconceBase", Vector3.new(0.2, 0.5, 0.5), CFrame.new(sx * 8.4, 1.6, lz) * CFrame.Angles(0, math.pi / 2, 0), brass, METAL, { shape = Enum.PartType.Cylinder })
            local bulb = P("SconceBulb", Vector3.new(0.32, 0.32, 0.32), CFrame.new(sx * 8.15, 1.85, lz), warm, NEON, { shape = Enum.PartType.Ball })
            local l = Instance.new("PointLight")
            l.Color = Color3.fromRGB(255, 200, 130); l.Range = 15; l.Brightness = 1.1; l.Shadows = false
            l.Parent = bulb
        end
    end
    for _, bz in ipairs({ -19, -11, -3, 5, 13 }) do
        P("CeilBeam", Vector3.new(17, 0.35, 0.5), CFrame.new(0, 3.12, bz), pal.inTrim, SMOOTH, {})
    end
    for _, lz in ipairs({ 8.5, -10.5 }) do
        P("LanternChain", Vector3.new(0.5, 0.1, 0.1), CFrame.new(0, 2.95, lz) * CFrame.Angles(0, 0, math.pi / 2), dark, METAL, { shape = Enum.PartType.Cylinder })
        P("LanternCap", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 2.55, lz), brass, METAL, { shape = Enum.PartType.Ball })
        local bulb = P("LanternGlow", Vector3.new(0.4, 0.5, 0.4), CFrame.new(0, 2.35, lz), cream, NEON, {})
        local l = Instance.new("PointLight")
        l.Color = Color3.fromRGB(255, 210, 150); l.Range = 24; l.Brightness = 1.3; l.Shadows = false
        l.Parent = bulb
    end
    P("RopeCoil", Vector3.new(0.22, 1.3, 1.3), CFrame.new(-5.6, -3.88, -19.5) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(205, 190, 160), SMOOTH, { shape = Enum.PartType.Cylinder })
    local bedLight = Instance.new("PointLight")
    bedLight.Color = Color3.fromRGB(255, 205, 140); bedLight.Range = 12; bedLight.Brightness = 0.9; bedLight.Shadows = false
    bedLight.Parent = bedBulb
end
]]-- OLD DESIGNS END

-- ===========================================================================
-- New unique airship models: MANTA, LEVIATHAN, ZEPHYR
-- ===========================================================================
local function buildShip(kind)
    kind = kind or shipKind
    if SHIP_DESIGN[kind] and kind ~= "HAWK" then
        return buildNewShip(kind)
    end
    return buildHawkShip()
end

-- MANTA: stealth flying-wing racer
SHIP_DESIGN.MANTA = function(P, strut, pal, meta, opts)
    local hull, hull2, armor, dark, steel = pal.hull, pal.hull2, pal.armor, pal.dark, pal.steel
    local orange, ice = pal.accent, pal.accentHot
    -- ===== SHELL: narrow wedge fuselage with sloped glass sides =====
    P("Belly", Vector3.new(18.2, 0.6, 41), CFrame.new(0, -5.0, -2), hull, METAL, { collide = true })
    P("Deck", Vector3.new(17.2, 0.4, 40.6), CFrame.new(0, -4.2, -2), pal.inFloor, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        P("WallLower", Vector3.new(1.0, 3.6, 41), CFrame.new(sx * 9.0, -3.0, -2), hull2, SMOOTH, { collide = true })
        P("Skirt", Vector3.new(0.35, 1.1, 41), CFrame.new(sx * 9.6, -2.95, -2), armor, SMOOTH, {})
        P("ChineGlow", Vector3.new(0.1, 0.12, 40.5), CFrame.new(sx * 9.58, -1.32, -2), orange, NEON, {})
        P("SideMark", Vector3.new(0.1, 0.5, 7.5), CFrame.new(sx * 9.57, -1.95, -12.5), ice, NEON, {})
    end
    -- sloped upper walls with four long glass bands
    do
        local z0, z1 = -22.5, 18.5
        local segs = {}
        local winLen = 4.6
        local frameLen = ((z1 - z0) - 4 * winLen) / 5
        local cur = z0
        for i = 1, 5 do
            segs[#segs + 1] = { a = cur, b = cur + frameLen, glass = false }
            cur = cur + frameLen
            if i <= 4 then
                segs[#segs + 1] = { a = cur, b = cur + winLen, glass = true }
                cur = cur + winLen
            end
        end
        for _, sx in ipairs({ -1, 1 }) do
            for _, sg in ipairs(segs) do
                local len = sg.b - sg.a
                local cf = CFrame.new(sx * 7.65, 1.0, (sg.a + sg.b) / 2) * CFrame.Angles(0, 0, sx * 0.55)
                if sg.glass then
                    P("SlopeGlass", Vector3.new(0.45, 5.2, len), cf, pal.glass, GLASS, { transparency = 0.5, collide = true })
                    P("SlopeGlow", Vector3.new(0.08, 0.12, len - 0.5), cf * CFrame.new(-sx * 0.25, -1.8, 0), ice, NEON, {})
                else
                    P("SlopeFrame", Vector3.new(0.8, 5.2, len), cf, hull2, SMOOTH, { collide = true })
                end
            end
            P("WallLedge", Vector3.new(0.28, 0.24, 40.5), CFrame.new(sx * 8.38, -1.18, -2), pal.inTrim, SMOOTH, {})
            P("WallGlow", Vector3.new(0.08, 0.1, 39.5), CFrame.new(sx * 8.44, -1.45, -2), ice, NEON, {})
        end
    end
    -- rear wall with door opening
    P("RearLowerL", Vector3.new(5.9, 3.6, 1.0), CFrame.new(-6.05, -3.0, -22.5), hull2, SMOOTH, { collide = true })
    P("RearLowerR", Vector3.new(5.9, 3.6, 1.0), CFrame.new(6.05, -3.0, -22.5), hull2, SMOOTH, { collide = true })
    P("RearUpperL", Vector3.new(4.9, 4.4, 1.0), CFrame.new(-5.55, 1.0, -22.5), hull2, SMOOTH, { collide = true })
    P("RearUpperR", Vector3.new(4.9, 4.4, 1.0), CFrame.new(5.55, 1.0, -22.5), hull2, SMOOTH, { collide = true })
    P("RearTop", Vector3.new(6.2, 0.9, 1.0), CFrame.new(0, 2.75, -22.5), hull2, SMOOTH, { collide = true })
    P("DoorSill", Vector3.new(6.2, 0.4, 1.0), CFrame.new(0, -4.2, -22.5), dark, METAL, { collide = true })
    P("DoorFrameL", Vector3.new(0.14, 6.3, 0.12), CFrame.new(-3.2, -0.85, -23.04), orange, NEON, {})
    P("DoorFrameR", Vector3.new(0.14, 6.3, 0.12), CFrame.new(3.2, -0.85, -23.04), orange, NEON, {})
    P("DoorFrameTop", Vector3.new(6.54, 0.14, 0.12), CFrame.new(0, 2.37, -23.04), orange, NEON, {})
    for _, sx in ipairs({ -1, 1 }) do
        P("RearShoulder", Vector3.new(0.5, 4.4, 1.4), CFrame.new(sx * 7.6, 1.0, -22.5) * CFrame.Angles(0, 0, sx * 0.55), armor, SMOOTH, {})
    end
    -- front: sloped panoramic canopy
    P("FrontLower", Vector3.new(19.0, 5.2, 1.0), CFrame.new(0, -2.2, 18.5), hull2, SMOOTH, { collide = true })
    P("FrontChin", Vector3.new(15.0, 1.2, 0.35), CFrame.new(0, -4.0, 19.08), armor, SMOOTH, {})
    P("FrontStripe", Vector3.new(13.0, 0.18, 0.12), CFrame.new(0, -1.35, 19.06), orange, NEON, {})
    P("Windshield", Vector3.new(15.4, 2.9, 0.4), CFrame.new(0, 1.8, 18.35) * CFrame.Angles(-0.35, 0, 0), pal.glass, GLASS, { transparency = 0.45, collide = true })
    P("FrontMullion", Vector3.new(0.18, 2.9, 0.5), CFrame.new(0, 1.8, 18.35) * CFrame.Angles(-0.35, 0, 0), hull2, SMOOTH, {})
    for _, sx in ipairs({ -1, 1 }) do
        P("FrontShoulder", Vector3.new(2.0, 3.7, 0.6), CFrame.new(sx * 8.6, 1.85, 18.45), hull2, SMOOTH, { collide = true })
    end
    -- flat narrow roof with lift opening (x +-2.8, z -7.2..-1.8)
    P("RoofL", Vector3.new(4.2, 0.8, 42), CFrame.new(-4.9, 3.6, -2), hull2, SMOOTH, { collide = true })
    P("RoofR", Vector3.new(4.2, 0.8, 42), CFrame.new(4.9, 3.6, -2), hull2, SMOOTH, { collide = true })
    P("RoofFrontA", Vector3.new(5.6, 0.8, 7.8), CFrame.new(0, 3.6, 2.1), hull2, SMOOTH, { collide = true })
    P("RoofGlass", Vector3.new(5.6, 0.5, 8.0), CFrame.new(0, 3.6, 10.0), pal.glass, GLASS, { transparency = 0.45, collide = true })
    P("RoofFrontB", Vector3.new(5.6, 0.8, 5.0), CFrame.new(0, 3.6, 16.5), hull2, SMOOTH, { collide = true })
    P("RoofRear", Vector3.new(5.6, 0.8, 15.8), CFrame.new(0, 3.6, -15.1), hull2, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        P("RoofEdgeGlow", Vector3.new(0.1, 0.08, 41), CFrame.new(sx * 6.9, 4.04, -2), orange, NEON, {})
    end
    -- faceted glass canopy over the cockpit skylight
    P("CanopyFront", Vector3.new(5.0, 0.25, 3.5), CFrame.new(0, 4.78, 7.4) * CFrame.Angles(-0.425, 0, 0), pal.glass, GLASS, { transparency = 0.5 })
    P("CanopyTop", Vector3.new(4.6, 0.25, 3.5), CFrame.new(0, 5.7, 10.7) * CFrame.Angles(-0.1, 0, 0), pal.glass, GLASS, { transparency = 0.5 })
    P("CanopyRear", Vector3.new(4.2, 0.25, 4.0), CFrame.new(0, 4.95, 14.2) * CFrame.Angles(0.464, 0, 0), pal.glass, GLASS, { transparency = 0.5 })
    for _, rb in ipairs({ { 4.1, 5.8 }, { 5.5, 9.0 }, { 5.82, 12.4 }, { 4.1, 16.0 } }) do
        P("CanopyRib", Vector3.new(5.2, 0.22, 0.28), CFrame.new(0, rb[1], rb[2]), hull2, SMOOTH, {})
    end
    -- dorsal spine + antenna behind the lift
    P("DorsalSpine", Vector3.new(2.0, 0.9, 7.6), CFrame.new(0, 4.45, -14.5), hull, SMOOTH, { collide = true })
    P("DorsalGlow", Vector3.new(0.3, 0.08, 6.6), CFrame.new(0, 4.94, -14.5), orange, NEON, {})
    P("AntennaPole", Vector3.new(2.6, 0.14, 0.14), CFrame.new(0, 5.4, -19.5) * CFrame.Angles(0, 0, math.pi / 2), steel, METAL, { shape = Enum.PartType.Cylinder })
    P("AntennaTip", Vector3.new(0.36, 0.36, 0.36), CFrame.new(0, 6.85, -19.5), orange, NEON, { shape = Enum.PartType.Ball })
    -- long stealth nose
    local nose = {
        { w = 13.0, y0 = -4.4, y1 = 0.8,  z0 = 19.0, z1 = 22.6, col = hull2 },
        { w = 9.6,  y0 = -3.2, y1 = 0.8,  z0 = 22.4, z1 = 26.0, col = armor },
        { w = 6.4,  y0 = -2.2, y1 = 0.6,  z0 = 25.8, z1 = 29.6, col = hull2 },
        { w = 3.6,  y0 = -1.5, y1 = 0.4,  z0 = 29.4, z1 = 32.6, col = armor },
        { w = 1.6,  y0 = -1.1, y1 = 0.1,  z0 = 32.4, z1 = 35.6, col = hull2 },
    }
    for i, n in ipairs(nose) do
        P("Nose" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    P("NoseCowl", Vector3.new(5.2, 0.4, 5.6), CFrame.new(0, 2.55, 21.1) * CFrame.Angles(0.58, 0, 0), hull2, SMOOTH, { collide = true })
    for _, cv in ipairs({ { 0.85, 21.0, 3.0 }, { 0.85, 23.8, 2.6 }, { 0.64, 27.4, 2.0 } }) do
        for _, sx in ipairs({ -1, 1 }) do
            P("NoseChevron", Vector3.new(cv[3], 0.08, 0.42), CFrame.new(sx * cv[3] * 0.28, cv[1], cv[2]) * CFrame.Angles(0, sx * 0.55, 0), orange, NEON, {})
        end
    end
    P("NoseSensor", Vector3.new(1.4, 0.3, 0.12), CFrame.new(0, -0.45, 32.3), ice, NEON, {})
    P("NoseEyeL", Vector3.new(0.4, 0.4, 0.4), CFrame.new(-1.9, -0.2, 29.5), ice, NEON, { shape = Enum.PartType.Ball })
    P("NoseEyeR", Vector3.new(0.4, 0.4, 0.4), CFrame.new(1.9, -0.2, 29.5), ice, NEON, { shape = Enum.PartType.Ball })
    -- stepped delta wings with ducted lift fans and canted tip fins
    for _, sx in ipairs({ -1, 1 }) do
        local w1 = CFrame.new(sx * 12.5, -2.2, -1.0)
        P("WingInner", Vector3.new(7.0, 0.8, 20.0), w1, hull2, SMOOTH, { collide = true })
        P("WingInnerEdge", Vector3.new(7.0, 0.14, 0.3), w1 * CFrame.new(0, 0.4, 9.85), orange, NEON, {})
        P("WingInnerPlate", Vector3.new(4.0, 0.12, 9.0), w1 * CFrame.new(0.6, 0.42, -3.0), armor, SMOOTH, {})
        local w2 = CFrame.new(sx * 19.0, -2.35, -3.5)
        P("WingMid", Vector3.new(7.0, 0.65, 14.5), w2, armor, SMOOTH, { collide = true })
        P("WingMidEdge", Vector3.new(7.0, 0.12, 0.3), w2 * CFrame.new(0, 0.33, 7.1), orange, NEON, {})
        P("WingMidStripe", Vector3.new(2.6, 0.1, 0.5), w2 * CFrame.new(0, 0.35, 3.5), ice, NEON, {})
        local w3 = CFrame.new(sx * 25.3, -2.5, -6.0)
        P("WingOuter", Vector3.new(7.0, 0.5, 8.5), w3, hull2, SMOOTH, { collide = true })
        P("WingOuterEdge", Vector3.new(7.0, 0.1, 0.3), w3 * CFrame.new(0, 0.25, 4.1), orange, NEON, {})
        P("WingTip", Vector3.new(2.4, 0.4, 4.0), CFrame.new(sx * 29.4, -2.6, -8.0), hull, SMOOTH, { collide = true })
        local finCF = CFrame.new(sx * 28.8, -0.85, -9.2) * CFrame.Angles(0, 0, -sx * 0.35)
        P("WingTipFin", Vector3.new(0.35, 3.4, 2.8), finCF, hull2, SMOOTH, {})
        P("WingTipFinEdge", Vector3.new(0.4, 2.6, 0.3), finCF * CFrame.new(0, 0.2, -1.35), orange, NEON, {})
        P("WingTipLight", Vector3.new(0.4, 0.4, 0.4), finCF * CFrame.new(0, 1.85, 0.4), (sx < 0 and orange or ice), NEON, { shape = Enum.PartType.Ball })
        local fx, fy, fz = sx * 13.2, -1.2, 2.5
        P("FanDuct", Vector3.new(1.3, 5.8, 5.8), CFrame.new(fx, fy, fz) * CFrame.Angles(0, 0, math.pi / 2), hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
        P("FanGlow", Vector3.new(0.22, 6.1, 6.1), CFrame.new(fx, fy + 0.62, fz) * CFrame.Angles(0, 0, math.pi / 2), orange, NEON, { shape = Enum.PartType.Cylinder })
        P("FanCore", Vector3.new(0.1, 4.9, 4.9), CFrame.new(fx, fy + 0.56, fz) * CFrame.Angles(0, 0, math.pi / 2), dark, SMOOTH, { shape = Enum.PartType.Cylinder })
        for i = 0, 4 do
            P("FanBlade", Vector3.new(4.8, 0.1, 0.72), CFrame.new(fx, fy + 0.64, fz) * CFrame.Angles(0, i * math.pi / 5, 0), steel, SMOOTH, {})
        end
        P("FanHub", Vector3.new(0.95, 0.95, 0.95), CFrame.new(fx, fy + 0.62, fz), armor, SMOOTH, { shape = Enum.PartType.Ball })
        P("Elevon", Vector3.new(6.2, 0.16, 1.1), CFrame.new(sx * 12.5, -2.2, -11.5), dark, SMOOTH, {})
        P("ElevonMid", Vector3.new(5.6, 0.14, 1.0), CFrame.new(sx * 19.0, -2.35, -11.1), dark, SMOOTH, {})
    end
    -- twin rear thrusters
    for _, sx in ipairs({ -1, 1 }) do
        local rot = CFrame.new(sx * 6.6, 0.4, -25.8) * CFrame.Angles(0, -math.pi / 2, 0)
        P("ThrusterPod", Vector3.new(6.0, 2.6, 2.6), rot, hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
        P("ThrusterIntake", Vector3.new(0.8, 2.9, 2.9), rot * CFrame.new(3.0, 0, 0), armor, METAL, { shape = Enum.PartType.Cylinder })
        P("ThrusterNozzle", Vector3.new(1.6, 2.1, 2.1), rot * CFrame.new(-3.5, 0, 0), dark, METAL, { shape = Enum.PartType.Cylinder })
        P("ThrusterGlow", Vector3.new(0.2, 1.7, 1.7), rot * CFrame.new(-3.95, 0, 0), orange, NEON, { shape = Enum.PartType.Cylinder })
        P("ThrusterRing", Vector3.new(0.2, 2.8, 2.8), rot * CFrame.new(1.4, 0, 0), orange, NEON, { shape = Enum.PartType.Cylinder })
        P("ThrusterPylon", Vector3.new(2.6, 1.4, 2.6), CFrame.new(sx * 7.4, 0.3, -23.6), armor, SMOOTH, { collide = true })
    end
    -- tail spine carrying the winch (winch stays at z -32.5)
    local tail = {
        { w = 8.4, y0 = 2.9,  y1 = 4.3,  z0 = -27.2, z1 = -22.5, col = hull2 },
        { w = 5.6, y0 = 3.3,  y1 = 4.4,  z0 = -30.4, z1 = -27.0, col = armor },
        { w = 3.6, y0 = 3.4,  y1 = 4.3,  z0 = -32.4, z1 = -30.2, col = hull2 },
        { w = 2.0, y0 = 3.55, y1 = 4.1,  z0 = -34.6, z1 = -32.1, col = armor },
    }
    for i, n in ipairs(tail) do
        P("Tail" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    for _, sx in ipairs({ -1, 1 }) do
        local tfin = CFrame.new(sx * 3.0, 5.4, -29.4) * CFrame.Angles(0, 0, -sx * 0.32)
        P("TailFin", Vector3.new(0.4, 3.6, 3.4), tfin, hull2, SMOOTH, {})
        P("TailFinEdge", Vector3.new(0.46, 2.8, 0.3), tfin * CFrame.new(0, 0.15, -1.65), orange, NEON, {})
        P("TailFinTip", Vector3.new(0.5, 0.3, 2.2), tfin * CFrame.new(0, 1.85, 0.1), ice, NEON, {})
    end
    P("BellyPod", Vector3.new(6.0, 1.1, 1.1), CFrame.new(0, -5.6, 4.0) * CFrame.Angles(0, math.pi / 2, 0), hull, METAL, { shape = Enum.PartType.Cylinder })
    P("BellyPodEye", Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, -5.6, 7.2), ice, NEON, { shape = Enum.PartType.Ball })
    -- ===== INTERIOR: stealth racer cockpit =====
    for _, sx in ipairs({ -1, 1 }) do
        P("WalkGlow", Vector3.new(0.12, 0.06, 32), CFrame.new(sx * 3.1, -3.965, -4.8), orange, NEON, {})
        P("FloorTrim", Vector3.new(0.08, 0.05, 38), CFrame.new(sx * 8.2, -3.965, -2), ice, NEON, {})
    end
    P("FloorFrame", Vector3.new(5.2, 0.08, 5.4), CFrame.new(0, -3.96, 8.6), armor, SMOOTH, {})
    P("FloorGlass", Vector3.new(4.4, 0.1, 4.6), CFrame.new(0, -3.93, 8.6), ice, GLASS, { transparency = 0.55 })
    P("CoPilotSeat", Vector3.new(2.1, 0.7, 1.9), CFrame.new(3.3, -2.45, 13.6), pal.seat, SMOOTH, { collide = true })
    P("CoPilotPedestal", Vector3.new(1.1, 1.2, 0.9), CFrame.new(3.3, -3.4, 13.6), dark, METAL, { collide = true })
    P("CoPilotBack", Vector3.new(2.1, 2.3, 0.45), CFrame.new(3.3, -0.95, 12.5), pal.seatLt, SMOOTH, { collide = true })
    P("CoPilotHead", Vector3.new(1.3, 0.7, 0.35), CFrame.new(3.3, 0.45, 12.5), pal.seat, SMOOTH, {})
    -- wraparound console around the flight screen
    P("DashBase", Vector3.new(10.4, 0.95, 1.2), CFrame.new(0, -2.4, 17.25), pal.inTrim, SMOOTH, { collide = true })
    local hoodCF = CFrame.new(0, -1.72, 17.15) * CFrame.Angles(0.42, 0, 0)
    P("DashHood", Vector3.new(10.4, 0.4, 1.5), hoodCF, hull2, SMOOTH, {})
    for i, bx in ipairs({ -3.4, -2.4, -1.4, 1.4, 2.4, 3.4 }) do
        P("DashKey", Vector3.new(0.52, 0.06, 0.32), hoodCF * CFrame.new(bx, 0.23, -0.42), (i % 2 == 0) and ice or orange, NEON, {})
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("DashWing", Vector3.new(3.4, 0.9, 1.1), CFrame.new(sx * 6.3, -2.35, 16.5) * CFrame.Angles(0, -sx * 0.35, 0), pal.inTrim, SMOOTH, { collide = true })
        P("DashWingGlow", Vector3.new(3.0, 0.07, 0.1), CFrame.new(sx * 6.4, -1.85, 16.05) * CFrame.Angles(0, -sx * 0.35, 0), orange, NEON, {})
        P("HoloPanel", Vector3.new(2.0, 1.3, 0.06), CFrame.new(sx * 5.2, 0.35, 16.4) * CFrame.Angles(0, -sx * 0.5, 0), ice, NEON, { transparency = 0.35 })
        P("HoloStem", Vector3.new(0.12, 1.5, 0.12), CFrame.new(sx * 5.2, -1.0, 16.72), steel, SMOOTH, {})
        P("SideConsole", Vector3.new(0.9, 1.0, 10.0), CFrame.new(sx * 8.05, -3.45, 2.0), hull2, SMOOTH, { collide = true })
        P("SideConsoleTop", Vector3.new(1.0, 0.1, 10.2), CFrame.new(sx * 8.05, -2.93, 2.0), armor, SMOOTH, {})
        P("SideConsoleGlow", Vector3.new(0.08, 0.08, 9.4), CFrame.new(sx * 7.58, -2.98, 2.0), orange, NEON, {})
        P("RearLocker", Vector3.new(1.2, 2.6, 4.2), CFrame.new(sx * 7.85, -2.7, -15.0), hull2, SMOOTH, { collide = true })
        P("RearLockerLine", Vector3.new(0.08, 2.2, 0.1), CFrame.new(sx * 7.23, -2.7, -15.0), ice, NEON, {})
        P("Crate", Vector3.new(2.0, 1.6, 2.0), CFrame.new(sx * 5.8, -3.2, -19.6), (sx < 0 and armor or hull2), SMOOTH, { collide = true })
        P("CeilRail", Vector3.new(0.1, 0.06, 36), CFrame.new(sx * 4.9, 3.15, -3), orange, NEON, {})
    end
    for _, tz in ipairs({ -19, -9, 12 }) do
        P("TieRing", Vector3.new(0.08, 0.5, 0.5), CFrame.new(-4.2, -3.95, tz), steel, METAL, { shape = Enum.PartType.Cylinder })
    end
    for _, lz in ipairs({ -17, -11, 0.5, 5.5, 12 }) do
        P("CeilBar", Vector3.new(4.4, 0.08, 0.32), CFrame.new(0, 3.14, lz), ice, NEON, {})
    end
    local function addLight(pos, color, range, brightness)
        local p = P("LightNode", Vector3.new(0.2, 0.1, 0.2), CFrame.new(pos), dark, SMOOTH, { transparency = 1 })
        local l = Instance.new("PointLight")
        l.Color = color; l.Range = range; l.Brightness = brightness; l.Shadows = false
        l.Parent = p
    end
    addLight(Vector3.new(0, 2.5, 9), Color3.fromRGB(120, 190, 255), 26, 1.2)
    addLight(Vector3.new(0, 2.5, -12), Color3.fromRGB(255, 160, 80), 26, 1.2)
    addLight(Vector3.new(0, -2.4, 8.6), Color3.fromRGB(110, 200, 255), 14, 0.9)
end
-- LEVIATHAN: heavy armored cargo hauler
SHIP_DESIGN.LEVIATHAN = function(P, strut, pal, meta, opts)
    local hull, hull2, armor, dark, steel = pal.hull, pal.hull2, pal.armor, pal.dark, pal.steel
    local yellow, red, warm = pal.accent, pal.accent2, pal.accentHot
    -- ===== SHELL: armored cargo hull (thick belt, armored slits, flat plated roof) =====
    P("Belly", Vector3.new(19.6, 0.7, 41.4), CFrame.new(0, -5.05, -2), hull, METAL, { collide = true })
    P("Deck", Vector3.new(18.4, 0.4, 40.6), CFrame.new(0, -4.2, -2), pal.inFloor, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        P("LowerWall", Vector3.new(1.0, 3.2, 41), CFrame.new(sx * 9.0, -3.2, -2), hull2, SMOOTH, { collide = true })
        P("ArmorBelt", Vector3.new(0.5, 2.2, 40.6), CFrame.new(sx * 9.80, -3.3, -2), armor, METAL, { collide = true })
        P("BeltStripe", Vector3.new(0.14, 0.26, 40.6), CFrame.new(sx * 10.11, -4.25, -2), yellow, SMOOTH, {})
        P("BeltGlow", Vector3.new(0.16, 0.12, 39.5), CFrame.new(sx * 10.10, -2.32, -2), yellow, NEON, {})
        for ri = 0, 7 do
            P("BeltRivet", Vector3.new(0.34, 0.34, 0.34), CFrame.new(sx * 10.14, -3.3, -21 + ri * 4), steel, METAL, { shape = Enum.PartType.Ball })
        end
        -- upper wall: bands, pillars and four armored window slits
        P("WallMid", Vector3.new(1.0, 1.95, 41), CFrame.new(sx * 9.0, -0.625, -2), hull2, SMOOTH, { collide = true })
        P("WallTop", Vector3.new(1.0, 1.25, 41), CFrame.new(sx * 9.0, 2.575, -2), hull2, SMOOTH, { collide = true })
        local wc = { -16.0, -7.5, 1.0, 9.5 }
        for _, z in ipairs(wc) do
            P("ArmorSlit", Vector3.new(0.45, 1.6, 2.8), CFrame.new(sx * 9.0, 1.15, z), pal.glass, GLASS, { transparency = 0.35, collide = true })
            P("SlitFrameT", Vector3.new(0.25, 0.28, 3.3), CFrame.new(sx * 9.52, 2.0, z), armor, METAL, {})
            P("SlitFrameB", Vector3.new(0.3, 0.3, 3.4), CFrame.new(sx * 9.56, 0.3, z), armor, METAL, {})
            P("SlitBar", Vector3.new(0.22, 1.8, 0.25), CFrame.new(sx * 9.52, 1.15, z), armor, METAL, {})
        end
        for _, pr in ipairs({ { -22.5, -17.4 }, { -14.6, -8.9 }, { -6.1, -0.4 }, { 2.4, 8.1 }, { 10.9, 18.5 } }) do
            P("WallPillar", Vector3.new(1.0, 1.6, pr[2] - pr[1]), CFrame.new(sx * 9.0, 1.15, (pr[1] + pr[2]) / 2), hull2, SMOOTH, { collide = true })
        end
        for _, rz in ipairs({ -19.95, -11.75, -3.25, 5.25, 14.7 }) do
            P("ArmorRib", Vector3.new(0.4, 5.2, 1.0), CFrame.new(sx * 9.62, 0.8, rz), armor, METAL, {})
            for _, ry in ipairs({ -1.2, 0.8, 2.8 }) do
                P("RibRivet", Vector3.new(0.3, 0.3, 0.3), CFrame.new(sx * 9.84, ry, rz), steel, METAL, { shape = Enum.PartType.Ball })
            end
        end
    end
    -- flat armored roof with lift opening (x +-2.8, z -7.2..-1.8)
    P("RoofL", Vector3.new(7.2, 0.8, 42.5), CFrame.new(-6.4, 3.6, -1.75), hull2, SMOOTH, { collide = true })
    P("RoofR", Vector3.new(7.2, 0.8, 42.5), CFrame.new(6.4, 3.6, -1.75), hull2, SMOOTH, { collide = true })
    P("RoofFront", Vector3.new(5.6, 0.8, 21.3), CFrame.new(0, 3.6, 8.85), hull2, SMOOTH, { collide = true })
    P("RoofRear", Vector3.new(5.6, 0.8, 15.8), CFrame.new(0, 3.6, -15.1), hull2, SMOOTH, { collide = true })
    P("RoofPlateF", Vector3.new(13.2, 0.3, 16.4), CFrame.new(0, 4.15, 11.0), armor, METAL, { collide = true })
    P("RoofPlateR", Vector3.new(13.2, 0.3, 12.0), CFrame.new(0, 4.15, -16.9), armor, METAL, { collide = true })
    P("RoofPlateL", Vector3.new(4.4, 0.3, 8.0), CFrame.new(-6.4, 4.15, -4.5), armor, METAL, { collide = true })
    P("RoofPlateR2", Vector3.new(4.4, 0.3, 8.0), CFrame.new(6.4, 4.15, -4.5), armor, METAL, { collide = true })
    for _, rp in ipairs({ { -5.8, 6.0 }, { -5.8, 16.0 }, { 5.8, 6.0 }, { 5.8, 16.0 }, { -5.8, -12.0 }, { -5.8, -21.0 }, { 5.8, -12.0 }, { 5.8, -21.0 } }) do
        P("PlateRivet", Vector3.new(0.32, 0.32, 0.32), CFrame.new(rp[1], 4.32, rp[2]), steel, METAL, { shape = Enum.PartType.Ball })
    end
    -- rear wall with heavy door frame
    P("RearWallL", Vector3.new(6.5, 7.9, 1.0), CFrame.new(-6.35, -0.75, -22.5), hull2, SMOOTH, { collide = true })
    P("RearWallR", Vector3.new(6.5, 7.9, 1.0), CFrame.new(6.35, -0.75, -22.5), hull2, SMOOTH, { collide = true })
    P("RearWallTop", Vector3.new(6.2, 0.9, 1.0), CFrame.new(0, 2.75, -22.5), hull2, SMOOTH, { collide = true })
    P("DoorSill", Vector3.new(6.2, 0.4, 1.0), CFrame.new(0, -4.2, -22.5), dark, METAL, { collide = true })
    P("RearArmorL", Vector3.new(1.4, 6.2, 0.3), CFrame.new(-4.0, -0.9, -23.15), armor, METAL, {})
    P("RearArmorR", Vector3.new(1.4, 6.2, 0.3), CFrame.new(4.0, -0.9, -23.15), armor, METAL, {})
    P("RearArmorTop", Vector3.new(9.6, 0.9, 0.3), CFrame.new(0, 2.75, -23.15), armor, METAL, {})
    P("DoorFrameL", Vector3.new(0.18, 6.3, 0.14), CFrame.new(-3.2, -0.85, -23.36), yellow, NEON, {})
    P("DoorFrameR", Vector3.new(0.18, 6.3, 0.14), CFrame.new(3.2, -0.85, -23.36), yellow, NEON, {})
    P("DoorFrameTop", Vector3.new(6.5, 0.18, 0.14), CFrame.new(0, 2.37, -23.36), yellow, NEON, {})
    -- front wall: lower glacis, armored slit windows
    P("FrontLower", Vector3.new(19.0, 5.2, 1.0), CFrame.new(0, -2.2, 18.5), hull2, SMOOTH, { collide = true })
    P("GlacisPlate", Vector3.new(18.4, 2.6, 0.3), CFrame.new(0, -2.3, 19.12), armor, METAL, {})
    P("GlacisStripe", Vector3.new(17.0, 0.28, 0.12), CFrame.new(0, -1.0, 19.3), yellow, SMOOTH, {})
    P("FrontLowBand", Vector3.new(19.0, 0.85, 1.0), CFrame.new(0, 0.825, 18.5), hull2, SMOOTH, { collide = true })
    P("FrontToBand", Vector3.new(19.0, 0.85, 1.0), CFrame.new(0, 2.775, 18.5), hull2, SMOOTH, { collide = true })
    for _, pl in ipairs({ { -8.15, 2.7 }, { -2.75, 2.9 }, { 2.75, 2.9 }, { 8.15, 2.7 } }) do
        P("FrontPillar", Vector3.new(pl[2], 1.1, 1.0), CFrame.new(pl[1], 1.8, 18.5), hull2, SMOOTH, { collide = true })
    end
    for _, wx in ipairs({ -5.5, 0, 5.5 }) do
        P("FrontSlitGlass", Vector3.new(2.6, 1.1, 0.4), CFrame.new(wx, 1.8, 18.5), pal.glass, GLASS, { transparency = 0.35, collide = true })
    end
    P("SlitBrowTop", Vector3.new(19.0, 0.25, 0.25), CFrame.new(0, 2.38, 19.06), armor, METAL, {})
    P("SlitBrowLow", Vector3.new(19.0, 0.25, 0.3), CFrame.new(0, 1.22, 19.08), armor, METAL, {})
    for _, fx in ipairs({ -6.8, -4.2, -1.3, 1.3, 4.2, 6.8 }) do
        P("SlitTrim", Vector3.new(0.26, 1.3, 0.24), CFrame.new(fx, 1.8, 19.05), armor, METAL, {})
    end
    P("FrontBrow", Vector3.new(19.8, 0.5, 1.3), CFrame.new(0, 4.05, 19.1), armor, METAL, { collide = true })
    -- blunt armored prow with ram plow
    local bow = {
        { w = 16.4, y0 = -3.6, y1 = 0.4,  z0 = 19.0, z1 = 22.6, col = hull2 },
        { w = 13.2, y0 = -3.4, y1 = -0.2, z0 = 22.4, z1 = 24.6, col = armor },
        { w = 9.6,  y0 = -3.0, y1 = -0.6, z0 = 24.4, z1 = 26.2, col = hull2 },
    }
    for i, n in ipairs(bow) do
        P("Bow" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    P("RamPlow", Vector3.new(12.0, 0.5, 3.4), CFrame.new(0, -4.4, 24.0) * CFrame.Angles(0.55, 0, 0), steel, METAL, { collide = true })
    P("BowTopStripe", Vector3.new(10.0, 0.2, 0.3), CFrame.new(0, 0.44, 22.4), yellow, NEON, {})
    P("BowBeaconL", Vector3.new(0.42, 0.42, 0.42), CFrame.new(-4.6, 0.42, 21.8), warm, NEON, { shape = Enum.PartType.Ball })
    P("BowBeaconR", Vector3.new(0.42, 0.42, 0.42), CFrame.new(4.6, 0.42, 21.8), warm, NEON, { shape = Enum.PartType.Ball })
    for _, sx in ipairs({ -1, 1 }) do
        P("BowRail", Vector3.new(0.22, 0.22, 3.0), CFrame.new(sx * 7.4, 1.0, 20.8), steel, METAL, {})
        P("BowRailPostA", Vector3.new(0.18, 1.0, 0.18), CFrame.new(sx * 7.4, 0.55, 19.4), steel, METAL, {})
        P("BowRailPostB", Vector3.new(0.18, 1.0, 0.18), CFrame.new(sx * 7.4, 0.55, 22.2), steel, METAL, {})
    end
    -- armored bridge tower with slit windows, mast, radar and searchlights
    P("TowerBody", Vector3.new(9.0, 3.2, 6.6), CFrame.new(0, 5.85, 11.6), hull2, METAL, { collide = true })
    P("TowerCap", Vector3.new(10.0, 0.4, 7.6), CFrame.new(0, 7.65, 11.6), armor, METAL, { collide = true })
    P("TowerVisor", Vector3.new(9.6, 0.35, 1.8), CFrame.new(0, 7.55, 15.1) * CFrame.Angles(0.35, 0, 0), armor, METAL, {})
    for _, wx in ipairs({ -2.6, 0, 2.6 }) do
        P("TowerSlit", Vector3.new(1.9, 0.55, 0.2), CFrame.new(wx, 6.35, 14.92), pal.glass, GLASS, { transparency = 0.35 })
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("TowerSideSlit", Vector3.new(0.2, 0.55, 3.0), CFrame.new(sx * 4.52, 6.35, 11.6), pal.glass, GLASS, { transparency = 0.35 })
        local lens = P("SearchLight", Vector3.new(0.55, 0.55, 0.45), CFrame.new(sx * 4.1, 8.0, 14.7), warm, NEON, {})
        local sl = Instance.new("PointLight")
        sl.Color = Color3.fromRGB(255, 240, 210); sl.Range = 22; sl.Brightness = 1.2; sl.Shadows = false
        sl.Parent = lens
    end
    P("MastBase", Vector3.new(1.4, 0.5, 1.4), CFrame.new(0, 8.1, 9.6), armor, METAL, {})
    P("MastPole", Vector3.new(3.6, 0.24, 0.24), CFrame.new(0, 9.9, 9.6) * CFrame.Angles(0, 0, math.pi / 2), steel, METAL, { shape = Enum.PartType.Cylinder })
    P("MastCross", Vector3.new(2.2, 0.14, 0.14), CFrame.new(0, 10.6, 9.6), steel, METAL, {})
    P("Radar", Vector3.new(0.24, 2.2, 2.2), CFrame.new(0, 11.1, 9.6) * CFrame.Angles(0, 0, math.pi / 2), armor, METAL, { shape = Enum.PartType.Cylinder })
    P("Beacon", Vector3.new(0.42, 0.42, 0.42), CFrame.new(0, 11.95, 9.6), red, NEON, { shape = Enum.PartType.Ball })
    -- armored balloon above the hull: long envelope (cylinder + rounded end caps)
    local envCol = Color3.fromRGB(122, 56, 42)
    local envY, envZ, envR = 17.2, 1.0, 7.2
    local envCF = CFrame.new(0, envY, envZ)
    P("Balloon", Vector3.new(23.0, envR * 2, envR * 2), envCF * CFrame.Angles(0, math.pi / 2, 0), envCol, SMOOTH, { shape = Enum.PartType.Cylinder })
    P("BalloonNoseCap", Vector3.new(envR * 2, envR * 2, envR * 2), envCF * CFrame.new(0, 0, 11.5), envCol, SMOOTH, { shape = Enum.PartType.Ball })
    P("BalloonTailCap", Vector3.new(envR * 2, envR * 2, envR * 2), envCF * CFrame.new(0, 0, -11.5), envCol, SMOOTH, { shape = Enum.PartType.Ball })
    for _, dz in ipairs({ -7.5, -2.5, 2.5, 7.5 }) do
        P("BalloonRing", Vector3.new(1.3, envR * 2 + 0.35, envR * 2 + 0.35), envCF * CFrame.new(0, 0, dz) * CFrame.Angles(0, math.pi / 2, 0), armor, METAL, { shape = Enum.PartType.Cylinder })
    end
    P("BalloonNose", Vector3.new(3.4, 3.4, 3.4), CFrame.new(0, envY, envZ + 18.9), armor, METAL, { shape = Enum.PartType.Ball })
    P("BalloonTail", Vector3.new(3.0, 3.0, 3.0), CFrame.new(0, envY, envZ - 18.6), armor, METAL, { shape = Enum.PartType.Ball })
    P("BalloonFinV", Vector3.new(0.45, 5.4, 3.6), CFrame.new(0, envY, envZ - 16.6), armor, METAL, {})
    P("BalloonFinH", Vector3.new(5.4, 0.45, 3.6), CFrame.new(0, envY, envZ - 16.6), armor, METAL, {})
    P("BalloonKeel", Vector3.new(2.2, 1.6, 28.0), CFrame.new(0, 10.6, 1.0), hull2, METAL, {})
    for _, sx in ipairs({ -1, 1 }) do
        strut("CableA", Vector3.new(sx * 5.6, 12.4, 12), Vector3.new(sx * 8.4, 4.3, 12), 0.22, dark, METAL)
        strut("CableB", Vector3.new(sx * 5.6, 12.4, -10), Vector3.new(sx * 8.4, 4.3, -10), 0.22, dark, METAL)
        strut("KeelCable", Vector3.new(sx * 1.0, 9.9, 1.0), Vector3.new(sx * 2.0, 7.9, 11.6), 0.2, dark, METAL)
    end
    strut("CableFront", Vector3.new(0, 15.4, 17.8), Vector3.new(0, 4.3, 17.8), 0.22, dark, METAL)
    strut("CableRear", Vector3.new(0, 15.4, -15.8), Vector3.new(0, 4.3, -15.0), 0.22, dark, METAL)
    -- heavy tail boom with H tail fins
    local tail = {
        { w = 15.0, y0 = 2.4, y1 = 5.2, z0 = -26.5, z1 = -22.5, col = hull2 },
        { w = 11.0, y0 = 2.8, y1 = 5.4, z0 = -29.7, z1 = -26.4, col = armor },
        { w = 7.2,  y0 = 3.3, y1 = 5.4, z0 = -32.2, z1 = -29.5, col = hull2 },
        { w = 4.2,  y0 = 3.5, y1 = 5.1, z0 = -34.8, z1 = -32.0, col = armor },
    }
    for i, n in ipairs(tail) do
        P("Tail" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    for _, sx in ipairs({ -1, 1 }) do
        local finCF = CFrame.new(sx * 6.0, 8.7, -30.6)
        P("TailFin", Vector3.new(0.8, 6.2, 5.2), finCF, armor, METAL, {})
        P("TailFinEdge", Vector3.new(0.88, 0.5, 0.5), finCF * CFrame.new(0, 2.9, -2.3), red, NEON, {})
        P("TailFinLight", Vector3.new(0.5, 0.4, 0.4), finCF * CFrame.new(0, 3.2, 0.8), warm, NEON, { shape = Enum.PartType.Ball })
    end
    P("TailCrossBar", Vector3.new(12.8, 0.8, 3.2), CFrame.new(0, 11.9, -30.6), hull2, SMOOTH, { collide = true })
    -- three heavy engines on each side
    for _, sx in ipairs({ -1, 1 }) do
        for _, ez in ipairs({ -15.5, -7.5, 0.5 }) do
            local ex, ey = sx * 12.6, -2.4
            local rot = CFrame.new(ex, ey, ez) * CFrame.Angles(0, -math.pi / 2, 0)
            P("EnginePod", Vector3.new(6.4, 3.4, 3.4), rot, hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            P("EngineIntake", Vector3.new(0.8, 3.8, 3.8), rot * CFrame.new(3.2, 0, 0), armor, SMOOTH, { shape = Enum.PartType.Cylinder })
            P("EngineNozzle", Vector3.new(1.4, 2.8, 2.8), rot * CFrame.new(-3.6, 0, 0), dark, METAL, { shape = Enum.PartType.Cylinder })
            P("EngineGlow", Vector3.new(0.2, 2.4, 2.4), rot * CFrame.new(-4.35, 0, 0), warm, NEON, { shape = Enum.PartType.Cylinder })
            P("EngineRing", Vector3.new(0.28, 3.6, 3.6), rot * CFrame.new(-1.2, 0, 0), yellow, NEON, { shape = Enum.PartType.Cylinder })
            P("EnginePylon", Vector3.new(3.4, 1.8, 3.2), CFrame.new(sx * 10.2, ey + 0.5, ez), armor, SMOOTH, { collide = true })
        end
    end
    -- ===== INTERIOR: armored cargo hold =====
    for i = -3, 3 do
        P("HazardStripe", Vector3.new(1.5, 0.05, 0.6), CFrame.new(i * 2.4, -3.92, -20.4), (i % 2 == 0) and yellow or dark, SMOOTH, {})
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("WallPlate", Vector3.new(0.3, 1.9, 38), CFrame.new(sx * 8.29, -3.0, -2), armor, METAL, {})
        P("WallPipe", Vector3.new(36, 0.45, 0.45), CFrame.new(sx * 4.4, 2.75, -2.5) * CFrame.Angles(0, math.pi / 2, 0), steel, METAL, { shape = Enum.PartType.Cylinder })
        for _, pz in ipairs({ -19, -12, -5, 2, 9, 16 }) do
            P("PipeClamp", Vector3.new(0.7, 0.62, 0.4), CFrame.new(sx * 4.4, 2.75, pz), dark, SMOOTH, {})
        end
        P("CraneRail", Vector3.new(0.4, 0.35, 33), CFrame.new(sx * 4.4, 2.95, -4.5), steel, METAL, {})
        for _, cz in ipairs({ -13.0, -6.0 }) do
            P("HoistTrolley", Vector3.new(1.0, 0.3, 0.8), CFrame.new(sx * 4.4, 2.8, cz), yellow, SMOOTH, {})
            P("Chain", Vector3.new(1.8, 0.14, 0.14), CFrame.new(sx * 4.4, 2.0, cz) * CFrame.Angles(0, 0, math.pi / 2), steel, METAL, { shape = Enum.PartType.Cylinder })
            P("ChainHook", Vector3.new(0.45, 0.45, 0.45), CFrame.new(sx * 4.4, 0.95, cz), dark, METAL, { shape = Enum.PartType.Ball })
        end
        for _, wz in ipairs({ 2, -12 }) do
            P("WarnLight", Vector3.new(0.2, 0.3, 0.6), CFrame.new(sx * 8.10, 0.6, wz), red, NEON, {})
        end
    end
    P("CrateA", Vector3.new(3.2, 2.6, 3.2), CFrame.new(-6.4, -2.7, 9.4), hull2, SMOOTH, { collide = true })
    P("CrateB", Vector3.new(2.4, 2.0, 2.4), CFrame.new(-6.4, -0.4, 9.4), armor, SMOOTH, { collide = true })
    P("CrateBStripe", Vector3.new(2.46, 0.2, 2.46), CFrame.new(-6.4, -0.4, 9.4), yellow, NEON, {})
    P("CrateC", Vector3.new(2.2, 1.8, 2.2), CFrame.new(6.6, -3.1, 9.6), hull2, SMOOTH, { collide = true })
    P("CrateD", Vector3.new(2.4, 2.0, 2.4), CFrame.new(-6.5, -3.0, -2.5), armor, SMOOTH, { collide = true })
    P("CrateDStrap", Vector3.new(2.46, 0.22, 2.46), CFrame.new(-6.5, -3.0, -2.5), dark, SMOOTH, {})
    for _, bp in ipairs({ { 6.8, 3.2 }, { 6.8, 1.3 }, { 5.5, 2.2 }, { 6.8, -2.0 } }) do
        P("Barrel", Vector3.new(2.3, 1.3, 1.3), CFrame.new(bp[1], -2.85, bp[2]) * CFrame.Angles(0, 0, math.pi / 2), armor, METAL, { shape = Enum.PartType.Cylinder, collide = true })
    end
    -- ladder on the right wall
    for _, lz in ipairs({ 13.2, 14.4 }) do
        P("LadderRail", Vector3.new(0.14, 6.8, 0.14), CFrame.new(7.98, -0.6, lz), yellow, SMOOTH, {})
    end
    for i = 0, 5 do
        P("LadderRung", Vector3.new(0.12, 0.12, 1.3), CFrame.new(7.98, -3.4 + i * 1.0, 13.8), yellow, SMOOTH, {})
    end
    -- rear wall vent fan
    P("VentRing", Vector3.new(0.3, 2.6, 2.6), CFrame.new(6.3, 1.4, -21.78) * CFrame.Angles(0, math.pi / 2, 0), armor, METAL, { shape = Enum.PartType.Cylinder })
    P("VentHub", Vector3.new(0.6, 0.6, 0.6), CFrame.new(6.3, 1.4, -21.72), dark, METAL, { shape = Enum.PartType.Ball })
    for i = 0, 2 do
        P("VentBlade", Vector3.new(1.1, 0.18, 0.3), CFrame.new(6.3, 1.4, -21.72) * CFrame.Angles(0, 0, i * math.pi / 3), steel, SMOOTH, {})
    end
    for _, lz in ipairs({ -15, -6, 2, 11 }) do
        P("CeilLight", Vector3.new(2.4, 0.12, 0.6), CFrame.new(0, 3.08, lz), warm, NEON, {})
    end
    local function addLight(pos, color, range, brightness)
        local p = P("LightNode", Vector3.new(0.2, 0.1, 0.2), CFrame.new(pos), dark, SMOOTH, { transparency = 1 })
        local l = Instance.new("PointLight")
        l.Color = color; l.Range = range; l.Brightness = brightness; l.Shadows = false
        l.Parent = p
    end
    addLight(Vector3.new(0, 2.4, -8), Color3.fromRGB(255, 120, 70), 22, 1.0)
    addLight(Vector3.new(0, 2.4, 8), Color3.fromRGB(255, 200, 120), 24, 1.2)
    addLight(Vector3.new(0, -2.6, 12), Color3.fromRGB(255, 190, 110), 14, 0.8)
end
-- ZEPHYR: classic wooden air yacht with a promenade roof and skylight
SHIP_DESIGN.ZEPHYR = function(P, strut, pal, meta, opts)
    local hull, hull2, brass, dark, steel = pal.hull, pal.hull2, pal.armor, pal.dark, pal.steel
    local warm, cream = pal.accent, pal.accentHot
    local canvas = Color3.fromRGB(238, 226, 194)
    local tan = Color3.fromRGB(212, 196, 160)
    local velvet = Color3.fromRGB(150, 48, 44)
    local deckWood = Color3.fromRGB(150, 106, 62)
    local ropeCol = Color3.fromRGB(86, 66, 44)
    -- ===== SHELL: wooden yacht hull with tall brass-framed windows =====
    P("Belly", Vector3.new(18.4, 0.6, 41), CFrame.new(0, -5.0, -2), hull, SMOOTH, { collide = true })
    P("KeelBar", Vector3.new(5.0, 0.8, 42), CFrame.new(0, -5.55, -2), hull, SMOOTH, { collide = true })
    P("Deck", Vector3.new(17.2, 0.4, 40.6), CFrame.new(0, -4.2, -2), pal.inFloor, SMOOTH, { collide = true })
    for _, sx in ipairs({ -1, 1 }) do
        P("LowerWall", Vector3.new(1.0, 3.8, 41), CFrame.new(sx * 9.0, -2.9, -2), hull2, SMOOTH, { collide = true })
        P("CreamStripe", Vector3.new(0.12, 0.5, 40.6), CFrame.new(sx * 9.56, -1.5, -2), pal.white, SMOOTH, {})
        P("RubRail", Vector3.new(0.32, 0.32, 41), CFrame.new(sx * 9.62, -3.95, -2), brass, METAL, {})
        for _, pz in ipairs({ -19.0, -10.5, -2.5, 15.5 }) do
            P("Porthole", Vector3.new(0.2, 1.3, 1.3), CFrame.new(sx * 9.54, -2.55, pz), brass, METAL, { shape = Enum.PartType.Cylinder })
            P("PortholeGlass", Vector3.new(0.14, 0.85, 0.85), CFrame.new(sx * 9.62, -2.55, pz), pal.dark, GLASS, { shape = Enum.PartType.Cylinder, transparency = 0.15 })
        end
        -- upper wall with five tall brass-framed windows
        P("UpperLowBand", Vector3.new(1.0, 1.0, 41), CFrame.new(sx * 9.0, -0.5, -2), hull2, SMOOTH, { collide = true })
        P("UpperTopBand", Vector3.new(1.0, 0.2, 41), CFrame.new(sx * 9.0, 3.1, -2), hull2, SMOOTH, { collide = true })
        for _, pr in ipairs({ { -22.5, -18.33 }, { -15.13, -10.97 }, { -7.77, -3.6 }, { -0.4, 3.77 }, { 6.97, 11.13 }, { 14.33, 18.5 } }) do
            P("WallPillar", Vector3.new(1.0, 3.0, pr[2] - pr[1]), CFrame.new(sx * 9.0, 1.5, (pr[1] + pr[2]) / 2), hull2, SMOOTH, { collide = true })
        end
        for _, wz in ipairs({ -16.73, -9.37, -2.0, 5.37, 12.73 }) do
            P("YachtWindow", Vector3.new(0.45, 3.0, 3.2), CFrame.new(sx * 9.0, 1.5, wz), pal.glass, GLASS, { transparency = 0.45, collide = true })
            P("WinFrameTop", Vector3.new(0.2, 0.2, 3.5), CFrame.new(sx * 9.54, 3.04, wz), brass, METAL, {})
            P("WinFrameBot", Vector3.new(0.26, 0.22, 3.5), CFrame.new(sx * 9.56, -0.04, wz), brass, METAL, {})
            P("WinFrameL", Vector3.new(0.18, 3.0, 0.24), CFrame.new(sx * 9.54, 1.5, wz - 1.7), brass, METAL, {})
            P("WinFrameR", Vector3.new(0.18, 3.0, 0.24), CFrame.new(sx * 9.54, 1.5, wz + 1.7), brass, METAL, {})
            P("WinMullion", Vector3.new(0.14, 3.0, 0.14), CFrame.new(sx * 9.52, 1.5, wz), brass, METAL, {})
            P("WinTransom", Vector3.new(0.16, 0.14, 3.2), CFrame.new(sx * 9.53, 2.25, wz), brass, METAL, {})
        end
    end
    -- wooden rear wall with brass door frame and porthole
    P("RearWallL", Vector3.new(6.4, 7.9, 1), CFrame.new(-6.3, -0.75, -22.5), hull2, SMOOTH, { collide = true })
    P("RearWallR", Vector3.new(6.4, 7.9, 1), CFrame.new(6.3, -0.75, -22.5), hull2, SMOOTH, { collide = true })
    P("RearWallTop", Vector3.new(6.2, 0.9, 1), CFrame.new(0, 2.75, -22.5), hull2, SMOOTH, { collide = true })
    P("DoorSill", Vector3.new(6.2, 0.4, 1.0), CFrame.new(0, -4.2, -22.5), dark, METAL, { collide = true })
    P("DoorFrameL", Vector3.new(0.2, 6.5, 0.16), CFrame.new(-3.2, -0.85, -23.06), brass, METAL, {})
    P("DoorFrameR", Vector3.new(0.2, 6.5, 0.16), CFrame.new(3.2, -0.85, -23.06), brass, METAL, {})
    P("DoorFrameTop", Vector3.new(6.6, 0.2, 0.16), CFrame.new(0, 2.39, -23.06), brass, METAL, {})
    P("DoorLampL", Vector3.new(0.14, 0.4, 0.14), CFrame.new(-3.55, 2.3, -23.1), warm, NEON, {})
    P("DoorLampR", Vector3.new(0.14, 0.4, 0.14), CFrame.new(3.55, 2.3, -23.1), warm, NEON, {})
    P("RearPorthole", Vector3.new(0.24, 1.9, 1.9), CFrame.new(6.2, 1.1, -23.08) * CFrame.Angles(0, math.pi / 2, 0), brass, METAL, { shape = Enum.PartType.Cylinder })
    P("RearPortholeGlass", Vector3.new(0.3, 1.3, 1.3), CFrame.new(6.2, 1.1, -23.14) * CFrame.Angles(0, math.pi / 2, 0), dark, GLASS, { shape = Enum.PartType.Cylinder, transparency = 0.15 })
    -- bow front: wooden pillars, three tall windows, transom bars
    P("FrontLower", Vector3.new(19.0, 4.8, 1.0), CFrame.new(0, -2.4, 18.5), hull2, SMOOTH, { collide = true })
    for _, pl in ipairs({ { -8.45, 2.1 }, { -2.9, 1.0 }, { 2.9, 1.0 }, { 8.45, 2.1 } }) do
        P("FrontPillar", Vector3.new(pl[2], 3.2, 1.0), CFrame.new(pl[1], 1.6, 18.5), hull2, SMOOTH, { collide = true })
    end
    for _, w in ipairs({ { -5.4, 4.0 }, { 0, 4.8 }, { 5.4, 4.0 } }) do
        P("FrontGlass", Vector3.new(w[2], 3.2, 0.45), CFrame.new(w[1], 1.6, 18.5), pal.glass, GLASS, { transparency = 0.45, collide = true })
        P("FrontTransom", Vector3.new(w[2] + 0.1, 0.16, 0.2), CFrame.new(w[1], 2.25, 18.72), brass, METAL, {})
        P("FrontMullion", Vector3.new(0.16, 3.2, 0.2), CFrame.new(w[1], 1.6, 18.74), brass, METAL, {})
    end
    P("FrontTopRail", Vector3.new(19.0, 0.22, 1.1), CFrame.new(0, 3.1, 18.5), hull2, SMOOTH, { collide = true })
    P("FrontBand", Vector3.new(17.0, 0.3, 0.14), CFrame.new(0, -1.2, 19.0), brass, METAL, {})
    -- promenade roof deck with lift opening and skylight over the lounge
    P("RoofL", Vector3.new(7.2, 0.8, 42.5), CFrame.new(-6.4, 3.6, -1.75), hull2, SMOOTH, { collide = true })
    P("RoofR", Vector3.new(7.2, 0.8, 42.5), CFrame.new(6.4, 3.6, -1.75), hull2, SMOOTH, { collide = true })
    P("RoofFrontA", Vector3.new(5.6, 0.8, 5.3), CFrame.new(0, 3.6, 0.85), deckWood, SMOOTH, { collide = true })
    P("RoofSkylight", Vector3.new(5.6, 0.5, 7.0), CFrame.new(0, 3.6, 7.0), pal.glass, GLASS, { transparency = 0.4, collide = true })
    P("RoofFrontB", Vector3.new(5.6, 0.8, 9.0), CFrame.new(0, 3.6, 15.0), deckWood, SMOOTH, { collide = true })
    P("RoofRear", Vector3.new(5.6, 0.8, 15.8), CFrame.new(0, 3.6, -15.1), deckWood, SMOOTH, { collide = true })
    -- roof deck seams and brass railing around the promenade
    for i = 0, 10 do
        local sz = -21 + i * 4.0
        for _, sx in ipairs({ -1, 1 }) do
            P("RoofSeam", Vector3.new(7.0, 0.05, 0.09), CFrame.new(sx * 6.4, 4.03, sz), dark, SMOOTH, {})
        end
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("RoofRail", Vector3.new(0.14, 0.14, 41.5), CFrame.new(sx * 9.6, 5.1, -1.7), brass, METAL, {})
        P("RoofRailMid", Vector3.new(0.1, 0.1, 41.5), CFrame.new(sx * 9.6, 4.55, -1.7), brass, METAL, {})
        for i = 0, 10 do
            P("RailPost", Vector3.new(1.15, 0.16, 0.16), CFrame.new(sx * 9.6, 4.58, -22 + i * 4.1) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
        end
    end
    P("RoofRailFront", Vector3.new(19.3, 0.14, 0.14), CFrame.new(0, 5.1, 19.4), brass, METAL, {})
    P("RoofRailFrontMid", Vector3.new(19.3, 0.1, 0.1), CFrame.new(0, 4.55, 19.4), brass, METAL, {})
    for i = 0, 4 do
        P("RailPostF", Vector3.new(1.15, 0.16, 0.16), CFrame.new(-9.4 + i * 4.7, 4.58, 19.4) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
    end
    -- glazed skylight lantern over the lounge (x +-3.0, z 3.6..10.4)
    for _, sx in ipairs({ -1, 1 }) do
        P("SkyGlassSide", Vector3.new(0.18, 2.0, 6.8), CFrame.new(sx * 3.0, 5.0, 7.0), pal.glass, GLASS, { transparency = 0.5 })
        P("SkyRibSide", Vector3.new(0.26, 0.18, 7.0), CFrame.new(sx * 3.0, 6.0, 7.0), brass, METAL, {})
        P("SkySill", Vector3.new(0.32, 0.2, 7.0), CFrame.new(sx * 3.0, 4.06, 7.0), brass, METAL, {})
        for _, rz in ipairs({ 4.0, 7.0, 10.0 }) do
            P("SkyPost", Vector3.new(0.2, 2.0, 0.2), CFrame.new(sx * 3.0, 5.0, rz), brass, METAL, {})
        end
    end
    for _, rz in ipairs({ 3.6, 10.4 }) do
        P("SkyGlassEnd", Vector3.new(6.0, 2.0, 0.18), CFrame.new(0, 5.0, rz), pal.glass, GLASS, { transparency = 0.5 })
        P("SkyRibEnd", Vector3.new(6.2, 0.2, 0.26), CFrame.new(0, 6.0, rz), brass, METAL, {})
    end
    P("SkyRoofGlass", Vector3.new(6.2, 0.2, 7.0), CFrame.new(0, 6.1, 7.0), pal.glass, GLASS, { transparency = 0.5 })
    P("SkyRidge", Vector3.new(0.3, 0.26, 7.2), CFrame.new(0, 6.25, 7.0), brass, METAL, {})
    P("SkyDomeL", Vector3.new(3.4, 0.18, 7.0), CFrame.new(-1.6, 6.55, 7.0) * CFrame.Angles(0, 0, 0.35), pal.glass, GLASS, { transparency = 0.45 })
    P("SkyDomeR", Vector3.new(3.4, 0.18, 7.0), CFrame.new(1.6, 6.55, 7.0) * CFrame.Angles(0, 0, -0.35), pal.glass, GLASS, { transparency = 0.45 })
    -- twin brass-trimmed steam funnels behind the lift
    for _, sx in ipairs({ -1, 1 }) do
        P("Funnel", Vector3.new(2.6, 1.5, 1.5), CFrame.new(sx * 1.7, 5.3, -14.0) * CFrame.Angles(0, 0, math.pi / 2), dark, METAL, { shape = Enum.PartType.Cylinder, collide = true })
        P("FunnelBand", Vector3.new(0.35, 1.65, 1.65), CFrame.new(sx * 1.7, 6.45, -14.0) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
        P("FunnelTop", Vector3.new(0.2, 1.2, 1.2), CFrame.new(sx * 1.7, 6.68, -14.0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(20, 16, 14), SMOOTH, { shape = Enum.PartType.Cylinder })
    end
    -- roof benches and deck lamps
    for _, sx in ipairs({ -1, 1 }) do
        P("BenchSeat", Vector3.new(3.6, 0.25, 1.2), CFrame.new(sx * 6.3, 4.65, 14.6), pal.inTrim, SMOOTH, { collide = true })
        P("BenchBack", Vector3.new(3.6, 1.1, 0.2), CFrame.new(sx * 6.3, 5.15, 15.2), pal.inTrim, SMOOTH, {})
        P("BenchCushion", Vector3.new(3.3, 0.14, 1.0), CFrame.new(sx * 6.3, 4.82, 14.55), velvet, SMOOTH, {})
        for _, lx in ipairs({ -1.5, 1.5 }) do
            P("BenchLeg", Vector3.new(0.2, 0.55, 1.0), CFrame.new(sx * 6.3 + lx, 4.3, 14.6), brass, METAL, {})
        end
        P("DeckLampPost", Vector3.new(1.7, 0.16, 0.16), CFrame.new(sx * 9.6, 5.0, 19.2) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
        local bulb = P("DeckLampGlobe", Vector3.new(0.5, 0.5, 0.5), CFrame.new(sx * 9.6, 6.0, 19.2), cream, NEON, { shape = Enum.PartType.Ball })
        local dl = Instance.new("PointLight")
        dl.Color = Color3.fromRGB(255, 214, 150); dl.Range = 20; dl.Brightness = 0.9; dl.Shadows = false
        dl.Parent = bulb
    end
    -- canvas balloon: long envelope (cylinder + rounded end caps) with net bands
    local envY, envZ, envR = 15.5, 1.0, 6.8
    local envCF = CFrame.new(0, envY, envZ)
    P("Balloon", Vector3.new(25.0, envR * 2, envR * 2), envCF * CFrame.Angles(0, math.pi / 2, 0), canvas, SMOOTH, { shape = Enum.PartType.Cylinder })
    P("BalloonNoseCap", Vector3.new(envR * 2, envR * 2, envR * 2), envCF * CFrame.new(0, 0, 12.5), canvas, SMOOTH, { shape = Enum.PartType.Ball })
    P("BalloonTailCap", Vector3.new(envR * 2, envR * 2, envR * 2), envCF * CFrame.new(0, 0, -12.5), canvas, SMOOTH, { shape = Enum.PartType.Ball })
    for _, dz in ipairs({ -10.0, -5.0, 0.0, 5.0, 10.0 }) do
        P("NetBand", Vector3.new(0.9, envR * 2 + 0.22, envR * 2 + 0.22), envCF * CFrame.new(0, 0, dz) * CFrame.Angles(0, math.pi / 2, 0), tan, SMOOTH, { shape = Enum.PartType.Cylinder })
    end
    P("BalloonNose", Vector3.new(3.0, 3.0, 3.0), CFrame.new(0, envY, 20.0), brass, METAL, { shape = Enum.PartType.Ball })
    P("BalloonTail", Vector3.new(2.6, 2.6, 2.6), CFrame.new(0, envY, -18.0), brass, METAL, { shape = Enum.PartType.Ball })
    P("BalloonFinV", Vector3.new(0.35, 4.4, 3.0), CFrame.new(0, envY, -16.2), hull2, SMOOTH, {})
    P("BalloonFinVTip", Vector3.new(0.4, 0.4, 3.1), CFrame.new(0, envY + 2.2, -16.2), brass, METAL, {})
    P("TopMast", Vector3.new(3.0, 0.14, 0.14), CFrame.new(0, 23.8, 1.0) * CFrame.Angles(0, 0, math.pi / 2), dark, METAL, { shape = Enum.PartType.Cylinder })
    P("TopFlag", Vector3.new(1.6, 1.0, 0.08), CFrame.new(0.85, 25.3, 1.0), velvet, SMOOTH, {})
    for _, sx in ipairs({ -1, 1 }) do
        strut("SuspRopeA", Vector3.new(sx * 4.6, 11.0, 1.0), Vector3.new(sx * 9.0, 4.3, 1.0), 0.16, ropeCol, SMOOTH)
        for _, z in ipairs({ 13.0, -11.0 }) do
            strut("SuspRopeB", Vector3.new(sx * 3.6, 11.8, z), Vector3.new(sx * 9.0, 4.3, z), 0.16, ropeCol, SMOOTH)
        end
    end
    strut("SuspRopeBow", Vector3.new(0, 13.6, 18.6), Vector3.new(0, 4.3, 17.8), 0.16, ropeCol, SMOOTH)
    strut("SuspRopeStern", Vector3.new(0, 13.6, -16.6), Vector3.new(0, 4.3, -15.5), 0.16, ropeCol, SMOOTH)
    -- four outrigger propellers on wooden arms
    for _, sx in ipairs({ -1, 1 }) do
        for _, pz in ipairs({ 8.0, -8.0 }) do
            local px, py = sx * 13.2, -1.6
            P("PropArm", Vector3.new(3.8, 0.55, 0.8), CFrame.new(sx * 11.2, py, pz), hull2, SMOOTH, { collide = true })
            P("PropArmBand", Vector3.new(0.32, 0.62, 0.86), CFrame.new(sx * 12.2, py, pz), brass, METAL, {})
            local rot = CFrame.new(px, py, pz) * CFrame.Angles(0, -math.pi / 2, 0)
            P("PropPod", Vector3.new(2.8, 1.5, 1.5), rot, hull, METAL, { shape = Enum.PartType.Cylinder, collide = true })
            P("PropBand", Vector3.new(0.3, 1.6, 1.6), rot * CFrame.new(0.9, 0, 0), brass, METAL, { shape = Enum.PartType.Cylinder })
            P("PropSpinner", Vector3.new(0.7, 0.7, 0.7), rot * CFrame.new(1.55, 0, 0), brass, METAL, { shape = Enum.PartType.Ball })
            for i = 0, 3 do
                P("PropBlade", Vector3.new(0.22, 3.2, 0.2), CFrame.new(px, py, pz + 1.3) * CFrame.Angles(0, 0, i * math.pi / 4), dark, SMOOTH, {})
            end
        end
    end
    -- wooden bow with gunwale rails and bowsprit
    local bow = {
        { w = 17.0, y0 = -4.4, y1 = -0.6, z0 = 19.0, z1 = 22.0, col = hull },
        { w = 13.5, y0 = -4.2, y1 = -1.0, z0 = 21.8, z1 = 24.4, col = hull2 },
        { w = 9.5,  y0 = -3.9, y1 = -1.5, z0 = 24.2, z1 = 26.4, col = hull },
        { w = 5.5,  y0 = -3.6, y1 = -2.0, z0 = 26.2, z1 = 28.2, col = hull2 },
        { w = 2.4,  y0 = -3.3, y1 = -2.4, z0 = 28.0, z1 = 29.6, col = hull },
    }
    for i, n in ipairs(bow) do
        P("Bow" .. i, Vector3.new(n.w, n.y1 - n.y0, n.z1 - n.z0), CFrame.new(0, (n.y0 + n.y1) / 2, (n.z0 + n.z1) / 2), n.col, SMOOTH, { collide = true })
    end
    P("BowDeckStripe", Vector3.new(15.0, 0.12, 0.4), CFrame.new(0, -0.62, 20.5), brass, METAL, {})
    strut("Bowsprit", Vector3.new(0, -2.6, 27.2), Vector3.new(0, 0.5, 34.4), 0.42, hull2, SMOOTH)
    P("BowspritBand", Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, -0.25, 32.4), brass, METAL, { shape = Enum.PartType.Ball })
    P("BowspritTip", Vector3.new(0.65, 0.65, 0.65), CFrame.new(0, 0.52, 34.5), brass, METAL, { shape = Enum.PartType.Ball })
    strut("JibStay", Vector3.new(0, 0.5, 34.3), Vector3.new(0, 4.3, 19.2), 0.12, ropeCol, SMOOTH)
    for _, sx in ipairs({ -1, 1 }) do
        P("BowRail", Vector3.new(0.16, 0.16, 3.2), CFrame.new(sx * 8.2, 0.1, 20.6), brass, METAL, {})
        P("BowRailPostA", Vector3.new(0.14, 0.9, 0.14), CFrame.new(sx * 8.2, -0.35, 19.2), brass, METAL, {})
        P("BowRailPostB", Vector3.new(0.14, 0.9, 0.14), CFrame.new(sx * 8.2, -0.35, 22.0), brass, METAL, {})
        P("BowRail2", Vector3.new(0.16, 0.16, 2.6), CFrame.new(sx * 6.2, -0.35, 23.1), brass, METAL, {})
        P("BowRailPostC", Vector3.new(0.14, 0.95, 0.14), CFrame.new(sx * 6.2, -0.8, 24.3), brass, METAL, {})
        P("BowRailPostD", Vector3.new(0.14, 0.95, 0.14), CFrame.new(sx * 6.2, -0.8, 21.9), brass, METAL, {})
    end
    -- tail boom, brass-banded rudder and elevator fins
    P("Tail1", Vector3.new(9.0, 1.3, 4.0), CFrame.new(0, 3.85, -25.0), hull2, SMOOTH, { collide = true })
    P("Tail2", Vector3.new(5.5, 1.1, 4.5), CFrame.new(0, 3.85, -29.2), hull, SMOOTH, { collide = true })
    P("Tail3", Vector3.new(3.4, 1.0, 3.8), CFrame.new(0, 3.85, -32.6), hull2, SMOOTH, { collide = true })
    P("TailStrap", Vector3.new(5.6, 1.2, 0.3), CFrame.new(0, 3.85, -27.4), brass, METAL, {})
    P("Rudder", Vector3.new(0.45, 3.4, 2.8), CFrame.new(0, 6.0, -32.6), hull2, SMOOTH, {})
    P("RudderTrim", Vector3.new(0.52, 0.4, 2.5), CFrame.new(0, 4.55, -32.6), brass, METAL, {})
    P("RudderCap", Vector3.new(0.55, 0.6, 2.2), CFrame.new(0, 7.9, -32.6), brass, METAL, {})
    P("ElevatorFin", Vector3.new(7.5, 0.35, 2.4), CFrame.new(0, 3.95, -33.6), hull2, SMOOTH, { collide = true })
    P("ElevatorTipL", Vector3.new(0.4, 0.45, 2.5), CFrame.new(-3.7, 3.95, -33.6), brass, METAL, {})
    P("ElevatorTipR", Vector3.new(0.4, 0.45, 2.5), CFrame.new(3.7, 3.95, -33.6), brass, METAL, {})
    -- ===== INTERIOR: wood-panelled lounge =====
    for i = 0, 23 do
        P("Plank", Vector3.new(16.8, 0.04, 1.55), CFrame.new(0, -3.97, -21 + i * 1.7), (i % 2 == 0) and Color3.fromRGB(104, 68, 38) or Color3.fromRGB(88, 56, 30), SMOOTH, {})
    end
    P("Carpet", Vector3.new(3.6, 0.06, 14.0), CFrame.new(0, -3.94, 6.0), velvet, SMOOTH, {})
    P("CarpetRear", Vector3.new(2.6, 0.06, 11.0), CFrame.new(0, -3.94, -15.5), velvet, SMOOTH, {})
    -- sofa, coffee table with tea, armchair
    P("SofaBase", Vector3.new(2.8, 1.2, 5.2), CFrame.new(-7.2, -3.3, 4.0), pal.seat, SMOOTH, { collide = true })
    P("SofaBack", Vector3.new(0.7, 2.2, 5.2), CFrame.new(-8.25, -1.9, 4.0), pal.seatLt, SMOOTH, { collide = true })
    for _, az in ipairs({ 1.55, 6.45 }) do
        P("SofaArm", Vector3.new(2.8, 1.6, 0.6), CFrame.new(-7.2, -2.1, az), pal.seatLt, SMOOTH, { collide = true })
    end
    P("TableTop", Vector3.new(2.0, 0.24, 3.0), CFrame.new(-4.3, -2.75, 4.0), pal.inTrim, SMOOTH, { collide = true })
    for _, lx in ipairs({ -5.1, -3.5 }) do
        for _, lz in ipairs({ 2.8, 5.2 }) do
            P("TableLeg", Vector3.new(0.22, 1.2, 0.22), CFrame.new(lx, -3.4, lz), dark, METAL, { collide = true })
        end
    end
    P("TeaPot", Vector3.new(0.35, 0.5, 0.5), CFrame.new(-4.5, -2.5, 4.2) * CFrame.Angles(0, 0, math.pi / 2), pal.white, SMOOTH, { shape = Enum.PartType.Cylinder })
    P("TeaCup", Vector3.new(0.25, 0.3, 0.3), CFrame.new(-4.0, -2.55, 3.4) * CFrame.Angles(0, 0, math.pi / 2), pal.white, SMOOTH, { shape = Enum.PartType.Cylinder })
    P("ChairBase", Vector3.new(2.8, 1.2, 3.2), CFrame.new(7.2, -3.3, 4.5), pal.seat, SMOOTH, { collide = true })
    P("ChairBack", Vector3.new(0.7, 2.2, 3.2), CFrame.new(8.25, -1.9, 4.5), pal.seatLt, SMOOTH, { collide = true })
    for _, az in ipairs({ 3.05, 5.95 }) do
        P("ChairArm", Vector3.new(2.8, 1.6, 0.6), CFrame.new(7.2, -2.1, az), pal.seatLt, SMOOTH, { collide = true })
    end
    -- bed in the right rear, bookshelf on the left rear
    P("BedFrame", Vector3.new(3.6, 0.7, 5.6), CFrame.new(6.4, -3.55, -14.0), pal.inTrim, SMOOTH, { collide = true })
    P("Mattress", Vector3.new(3.2, 0.5, 5.2), CFrame.new(6.4, -2.95, -14.0), Color3.fromRGB(240, 230, 205), SMOOTH, { collide = true })
    P("Pillow", Vector3.new(2.4, 0.3, 1.0), CFrame.new(6.4, -2.6, -11.9), pal.white, SMOOTH, { collide = true })
    P("Blanket", Vector3.new(3.3, 0.12, 2.6), CFrame.new(6.4, -2.66, -15.4), velvet, SMOOTH, {})
    P("NightStand", Vector3.new(1.2, 1.4, 1.2), CFrame.new(8.0, -3.3, -17.2), pal.inTrim, SMOOTH, { collide = true })
    P("BedLampStem", Vector3.new(0.5, 0.12, 0.12), CFrame.new(8.0, -2.4, -17.2) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
    local bedBulb = P("BedLampShade", Vector3.new(0.5, 0.4, 0.5), CFrame.new(8.0, -2.05, -17.2), warm, NEON, {})
    P("ShelfBack", Vector3.new(0.25, 4.2, 6.6), CFrame.new(-8.42, -1.8, -14.0), pal.inFloor, SMOOTH, {})
    local bookCols = { Color3.fromRGB(150, 52, 48), Color3.fromRGB(64, 96, 120), Color3.fromRGB(184, 150, 70), Color3.fromRGB(86, 116, 78) }
    for s = 0, 3 do
        local sy = -3.4 + s * 1.15
        P("ShelfBoard", Vector3.new(0.9, 0.14, 6.4), CFrame.new(-8.0, sy, -14.0), brass, METAL, {})
        for b = 0, 8 do
            if ((s + b) % 5) ~= 4 then
                local bh = 0.8 + ((s * 3 + b) % 3) * 0.12
                P("Book", Vector3.new(0.55, bh, 0.46), CFrame.new(-7.98, sy + 0.07 + bh / 2, -16.9 + b * 0.7), bookCols[((s + b) % 4) + 1], SMOOTH, {})
            end
        end
    end
    -- wooden dashboard with chart display and steering wheel
    P("DashWood", Vector3.new(7.2, 1.2, 1.2), CFrame.new(0, -1.5, 17.2), pal.inTrim, SMOOTH, { collide = true })
    P("DashBrassTop", Vector3.new(7.6, 0.12, 1.3), CFrame.new(0, -0.86, 17.2), brass, METAL, {})
    local scrCF = opts.screenCF
    P("ChartFrame", Vector3.new(6.1, 2.4, 0.16), scrCF * CFrame.new(0, 0, 0.12), brass, METAL, {})
    for _, sx in ipairs({ -1, 1 }) do
        P("ChartStand", Vector3.new(0.22, 1.3, 0.22), CFrame.new(sx * 2.4, -0.25, 17.6), brass, METAL, {})
    end
    local wheelCF = CFrame.new(0, 0.95, 15.9) * CFrame.Angles(-0.45, 0, 0)
    for i = 0, 7 do
        local ang = i * math.pi / 4
        P("WheelRim", Vector3.new(0.9, 0.22, 0.2), wheelCF * CFrame.new(math.cos(ang) * 1.05, math.sin(ang) * 1.05, 0) * CFrame.Angles(0, 0, ang + math.pi / 2), pal.inTrim, SMOOTH, {})
    end
    for _, ang in ipairs({ 0, math.pi / 2, math.pi, 3 * math.pi / 2 }) do
        P("WheelSpoke", Vector3.new(0.95, 0.13, 0.13), wheelCF * CFrame.new(math.cos(ang) * 0.5, math.sin(ang) * 0.5, 0) * CFrame.Angles(0, 0, ang), brass, METAL, {})
    end
    P("WheelHub", Vector3.new(0.45, 0.45, 0.45), wheelCF * CFrame.new(0, 0, 0.05), brass, METAL, { shape = Enum.PartType.Ball })
    strut("WheelColumn", Vector3.new(0, -0.9, 16.5), Vector3.new(0, 0.9, 15.95), 0.28, dark, SMOOTH)
    -- curtains, wainscot, sconces, beams, chandelier and lanterns
    for _, wz in ipairs({ -16.73, -9.37, -2.0, 5.37, 12.73 }) do
        for _, sx in ipairs({ -1, 1 }) do
            for _, dz in ipairs({ -1.62, 1.62 }) do
                P("Curtain", Vector3.new(0.16, 2.9, 0.5), CFrame.new(sx * 8.36, 1.4, wz + dz), velvet, SMOOTH, {})
            end
        end
    end
    for _, sx in ipairs({ -1, 1 }) do
        P("Wainscot", Vector3.new(0.12, 1.8, 38), CFrame.new(sx * 8.43, -3.05, -2), pal.inFloor, SMOOTH, {})
        for _, lz in ipairs({ 10, -1, -11 }) do
            P("SconceBase", Vector3.new(0.2, 0.5, 0.5), CFrame.new(sx * 8.4, 1.6, lz) * CFrame.Angles(0, math.pi / 2, 0), brass, METAL, { shape = Enum.PartType.Cylinder })
            local sb = P("SconceBulb", Vector3.new(0.32, 0.32, 0.32), CFrame.new(sx * 8.15, 1.85, lz), warm, NEON, { shape = Enum.PartType.Ball })
            if lz ~= -1 then
                local l = Instance.new("PointLight")
                l.Color = Color3.fromRGB(255, 200, 130); l.Range = 15; l.Brightness = 1.1; l.Shadows = false
                l.Parent = sb
            end
        end
    end
    for _, bz in ipairs({ -19, -11, -3, 5, 13 }) do
        P("CeilBeam", Vector3.new(17, 0.35, 0.5), CFrame.new(0, 3.12, bz), pal.inTrim, SMOOTH, {})
    end
    P("ChandChain", Vector3.new(0.5, 0.1, 0.1), CFrame.new(0, 3.15, 7.0) * CFrame.Angles(0, 0, math.pi / 2), brass, METAL, { shape = Enum.PartType.Cylinder })
    P("ChandBody", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 2.75, 7.0), brass, METAL, { shape = Enum.PartType.Ball })
    for i = 0, 5 do
        local ang = i * math.pi / 3
        P("ChandArm", Vector3.new(1.4, 0.1, 0.1), CFrame.new(0, 2.75, 7.0) * CFrame.Angles(0, -ang, 0) * CFrame.new(0.7, 0, 0), brass, METAL, { shape = Enum.PartType.Cylinder })
        P("ChandCandle", Vector3.new(0.32, 0.36, 0.32), CFrame.new(math.cos(ang) * 1.4, 2.95, 7.0 + math.sin(ang) * 1.4), cream, NEON, {})
    end
    local chandNode = P("ChandLight", Vector3.new(0.2, 0.1, 0.2), CFrame.new(0, 2.6, 7.0), dark, SMOOTH, { transparency = 1 })
    local cl = Instance.new("PointLight")
    cl.Color = Color3.fromRGB(255, 214, 150); cl.Range = 26; cl.Brightness = 1.4; cl.Shadows = false
    cl.Parent = chandNode
    for _, lz in ipairs({ 8.5, -10.5 }) do
        P("LanternChain", Vector3.new(0.5, 0.1, 0.1), CFrame.new(0, 2.95, lz) * CFrame.Angles(0, 0, math.pi / 2), dark, METAL, { shape = Enum.PartType.Cylinder })
        P("LanternCap", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 2.55, lz), brass, METAL, { shape = Enum.PartType.Ball })
        local lb = P("LanternGlow", Vector3.new(0.4, 0.5, 0.4), CFrame.new(0, 2.35, lz), cream, NEON, {})
        local l = Instance.new("PointLight")
        l.Color = Color3.fromRGB(255, 210, 150); l.Range = 24; l.Brightness = 1.3; l.Shadows = false
        l.Parent = lb
    end
    P("RopeCoil", Vector3.new(0.22, 1.3, 1.3), CFrame.new(-5.6, -3.88, -19.5) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(205, 190, 160), SMOOTH, { shape = Enum.PartType.Cylinder })
    local bedLight = Instance.new("PointLight")
    bedLight.Color = Color3.fromRGB(255, 205, 140); bedLight.Range = 12; bedLight.Brightness = 0.9; bedLight.Shadows = false
    bedLight.Parent = bedBulb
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
    if ship.ropeDrum then
        local drumCF = cf * CFrame.new(0, 3.3, -32.75) * CFrame.Angles(ship.drumAngle or 0, 0, 0)
        ship.ropeDrum.CFrame = drumCF
        if ship.ropeDrumBolt then ship.ropeDrumBolt.CFrame = drumCF * CFrame.new(0.71, 0.2, 0) end
        if ship.ropeDrumBolt2 then ship.ropeDrumBolt2.CFrame = drumCF * CFrame.new(0.71, -0.2, 0) end
    end
    local gear = ship.gear or 1
    local gearSolid = gear > 0.5
    for _, e in ipairs(ship.gearParts or {}) do
        e.part.CFrame = cf * e.retracted:Lerp(e.extended, gear)
        if e.part.CanCollide ~= (gearSolid and e.collide == true) then
            e.part.CanCollide = gearSolid and e.collide == true
            e.part.CanQuery = gearSolid and e.collide == true
            e.part.CanTouch = gearSolid and e.collide == true
        end
    end
end

local function refreshScreen(ship)
    if not ship.screenLabel then return end
    local map = { approach = "INBOUND", descend = "DESCENDING", landed = "LANDED", pilot = "PILOTING", hover = "HOVERING", autoland = "LANDING" }
    local stText = map[ship.state] or "STANDBY"
    if ship.autopilot then stText = "AUTOPILOT" end
    ship.screenLabel.Text = string.format(
        "%s // FLIGHT CONTROL\nSTATUS  : %s\nALT     : %4.0f STUDS   SPEED : %3.0f\nW/S THRUST  A/D TURN  Q/E LIFT  P AUTO  G MODE  SPACE EJECT",
        ship.displayName or "HAWK", stText, ship.pivot.Position.Y, ship.speed or 0
    )
end

-- ===========================================================================
-- HUD + status
-- ===========================================================================
local function buildHud()
    for _, oldName in ipairs({ "HawkHUD", "KestrelHUD" }) do
        local old = player.PlayerGui:FindFirstChild(oldName)
        if old then old:Destroy() end
    end
    local gui = Instance.new("ScreenGui")
    gui.Name = "HawkHUD"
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
    title.Text = (SHIP_META[shipKind] or SHIP_META.HAWK).name .. " // AIRSHIP LINK"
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

    hud = { gui = gui, status = status, title = title }
end

local function updateHudTitle()
    if hud and hud.title then
        local meta = SHIP_META[shipKind] or SHIP_META.HAWK
        hud.title.Text = meta.name .. " // AIRSHIP LINK"
    end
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
        word, color = "LINKED", (SHIP_PAL[shipKind] and SHIP_PAL[shipKind].accentHot) or COL.cyanHot
    else
        word, color = "READY", (SHIP_PAL[shipKind] and SHIP_PAL[shipKind].accent) or COL.cyan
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
local function drawRope(ship, a, b)
    local rope = ship.ropePart
    if not rope then return end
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

local function updateRopeVisual(ship, anchor, hrp)
    if not ship.ropeAttached or not hrp then
        if ship.ropePart then ship.ropePart.Transparency = 1 end
        return
    end
    drawRope(ship, anchor, hrp.Position + Vector3.new(0, ROPE_HAND_UP, 0))
end

-- The free rope hangs straight down from the rear winch and stops above the ground.
local function ropeFreeLen(ship, anchor)
    local len = ROPE_FREE_LEN
    local gy = groundYUnder(ship.model, anchor.X, anchor.Z, anchor.Y + 2)
    if gy then len = math.min(len, anchor.Y - ROPE_HAND_UP - (gy + 3.0)) end
    return math.max(0, len)
end

-- Can the player grab the hanging rope from here? (anywhere near the rope while it hangs)
local function ropeCanGrab(ship, hrp)
    if not hrp or ship.pilotHum or ship.ropeAttached then return false end
    if ship.state == "landed" then return false end
    local anchor = ship.pivot * ROPE_ANCHOR_LOCAL
    local len = ropeFreeLen(ship, anchor)
    if len < ROPE_MIN then return false end
    local bottom = anchor - Vector3.new(0, len, 0)
    local handY = math.clamp(hrp.Position.Y + ROPE_HAND_UP, bottom.Y, anchor.Y)
    local nearest = Vector3.new(anchor.X, handY, anchor.Z)
    return (nearest - hrp.Position).Magnitude <= ROPE_ATTACH_RANGE
end

local function attachRope(ship, hum, hrp)
    if not ship.ropePart or not hrp then return end
    local anchor = ship.pivot * ROPE_ANCHOR_LOCAL
    ship.ropeLen = math.clamp(ropeFreeLen(ship, anchor), ROPE_MIN, ROPE_MAX)
    ship.ropeAttached = true
    if ship.ropeHook then ship.ropeHook.Transparency = 1 end
    pcall(function() hum.PlatformStand = true end)
    -- snap onto the bottom of the rope at once so the attach feels clean and does not fall first
    local hangPos = anchor - Vector3.new(0, ship.ropeLen + ROPE_HAND_UP, 0)
    hrp.CFrame = CFrame.new(hangPos) * (hrp.CFrame - hrp.CFrame.Position)
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    updateRopeVisual(ship, anchor, hrp)
    setStatus("On rope — W reel in to climb aboard, S lower, R let go")
end

local function detachRope(ship, hum)
    if not ship.ropeAttached then return end
    ship.ropeAttached = false
    ship.ropeLen = ROPE_FREE_LEN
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

-- reel all the way in to step onto the roof at the rear of the tail, above the winch
local function climbAboardFromRope(ship, hum, hrp)
    if not ship.ropeAttached then return end
    detachRope(ship, hum)
    if hum then pcall(function() hum.PlatformStand = false end) end
    if hrp then
        hrp.CFrame = ship.pivot * CFrame.new(0, 8.65, -30.2) * CFrame.Angles(0, math.pi, 0)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
    end
    setStatus("Climbed onto the roof")
end

-- ===========================================================================
-- Radio tool
-- ===========================================================================
-- Radio model styles: each airship design has its own radio look
local SHIP_RADIO = {
    HAWK = { handle = Color3.fromRGB(24, 26, 33), pad = Color3.fromRGB(42, 48, 60), body = Color3.fromRGB(34, 38, 48),
        top = Color3.fromRGB(78, 90, 108), back = Color3.fromRGB(52, 60, 76), face = Color3.fromRGB(14, 18, 26),
        screenBg = Color3.fromRGB(6, 12, 18), key1 = COL.amber, key2 = Color3.fromRGB(96, 108, 126),
        ptt = Color3.fromRGB(220, 140, 36), antenna = Color3.fromRGB(52, 58, 72), tip = COL.amber,
        clip = Color3.fromRGB(20, 24, 32), antennaLen = 1.2 },
    MANTA = { handle = Color3.fromRGB(18, 30, 56), pad = Color3.fromRGB(36, 54, 88), body = Color3.fromRGB(26, 62, 116),
        top = Color3.fromRGB(210, 225, 245), back = Color3.fromRGB(18, 42, 84), face = Color3.fromRGB(10, 16, 30),
        screenBg = Color3.fromRGB(6, 12, 24), key1 = Color3.fromRGB(255, 138, 36), key2 = Color3.fromRGB(150, 175, 210),
        ptt = Color3.fromRGB(255, 138, 36), antenna = Color3.fromRGB(44, 88, 146), tip = Color3.fromRGB(255, 138, 36),
        clip = Color3.fromRGB(18, 42, 84), antennaLen = 0.55 },
    LEVIATHAN = { handle = Color3.fromRGB(42, 26, 22), pad = Color3.fromRGB(74, 44, 34), body = Color3.fromRGB(92, 48, 38),
        top = Color3.fromRGB(78, 82, 90), back = Color3.fromRGB(70, 36, 28), face = Color3.fromRGB(18, 16, 16),
        screenBg = Color3.fromRGB(14, 10, 8), key1 = Color3.fromRGB(255, 190, 40), key2 = Color3.fromRGB(150, 140, 124),
        ptt = Color3.fromRGB(255, 96, 44), antenna = Color3.fromRGB(78, 82, 90), tip = Color3.fromRGB(255, 96, 44),
        clip = Color3.fromRGB(60, 34, 28), antennaLen = 1.7 },
    ZEPHYR = { handle = Color3.fromRGB(120, 78, 44), pad = Color3.fromRGB(146, 100, 58), body = Color3.fromRGB(110, 72, 42),
        top = Color3.fromRGB(196, 160, 96), back = Color3.fromRGB(92, 60, 34), face = Color3.fromRGB(236, 224, 196),
        screenBg = Color3.fromRGB(26, 20, 12), key1 = Color3.fromRGB(255, 196, 92), key2 = Color3.fromRGB(160, 120, 60),
        ptt = Color3.fromRGB(196, 160, 96), antenna = Color3.fromRGB(140, 100, 56), tip = Color3.fromRGB(255, 196, 92),
        clip = Color3.fromRGB(78, 50, 28), antennaLen = 1.5 },
}

local SHIP_RADIO_DECO = {
    MANTA = function(rp, pal)
        rp("WingletL", Vector3.new(0.7, 0.16, 0.42), CFrame.new(-0.72, 1.62, 0.02) * CFrame.Angles(0, 0, 0.22), pal.accent, SMOOTH)
        rp("WingletR", Vector3.new(0.7, 0.16, 0.42), CFrame.new(0.72, 1.62, 0.02) * CFrame.Angles(0, 0, -0.22), pal.accent, SMOOTH)
        rp("BodyStripe", Vector3.new(0.9, 0.1, 0.04), CFrame.new(0, 1.86, -0.26), pal.white, SMOOTH)
        rp("BodyStripe2", Vector3.new(0.9, 0.1, 0.04), CFrame.new(0, 0.66, -0.26), pal.accent, SMOOTH)
    end,
    LEVIATHAN = function(rp, pal)
        rp("ArmorL", Vector3.new(0.14, 1.2, 0.4), CFrame.new(-0.58, 1.16, 0), pal.armor, METAL)
        rp("ArmorR", Vector3.new(0.14, 1.2, 0.4), CFrame.new(0.58, 1.16, 0), pal.armor, METAL)
        rp("WarnStripe", Vector3.new(0.96, 0.14, 0.04), CFrame.new(0, 1.9, -0.27), pal.accent, NEON)
        rp("Bumper", Vector3.new(0.96, 0.16, 0.48), CFrame.new(0, 0.5, 0), pal.armor, METAL)
        for i = 1, 4 do
            rp("Rivet", Vector3.new(0.1, 0.1, 0.1), CFrame.new((i % 2 == 0) and 0.3 or -0.3, (i <= 2) and 1.72 or 0.6, -0.28), pal.steel, METAL, { shape = Enum.PartType.Ball })
        end
    end,
    ZEPHYR = function(rp, pal)
        rp("CompassRim", Vector3.new(0.07, 0.56, 0.56), CFrame.new(0, 2.08, 0) * CFrame.Angles(0, 0, math.pi / 2), pal.armor, METAL, { shape = Enum.PartType.Cylinder })
        rp("CompassFace", Vector3.new(0.05, 0.44, 0.44), CFrame.new(0, 2.12, 0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(240, 232, 210), SMOOTH, { shape = Enum.PartType.Cylinder })
        rp("CompassNeedle", Vector3.new(0.04, 0.36, 0.06), CFrame.new(0, 2.16, 0) * CFrame.Angles(0, 0.6, 0), pal.dark, SMOOTH)
        rp("BrassBandTop", Vector3.new(1.04, 0.12, 0.52), CFrame.new(0, 1.84, 0), pal.armor, METAL)
        rp("BrassBandBottom", Vector3.new(1.04, 0.12, 0.52), CFrame.new(0, 0.52, 0), pal.armor, METAL)
    end,
}

local function buildRadioTool()
    local tool = Instance.new("Tool")
    tool.Name = "Airship Radio"
    tool.RequiresHandle = true
    tool.CanBeDropped = false
    local meta = SHIP_META[shipKind] or SHIP_META.HAWK
    local rc = SHIP_RADIO[shipKind] or SHIP_RADIO.HAWK
    local pal = SHIP_PAL[shipKind] or { accent = COL.cyan, accentHot = COL.cyanHot, armor = COL.armor, dark = COL.dark, steel = COL.steel, white = COL.white }
    tool.ToolTip = "Call the " .. meta.name .. " airship"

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
    local handle = rp("Handle", Vector3.new(0.55, 1.15, 0.45), CFrame.new(0, 0, 0), rc.handle, SMOOTH)
    rp("GripPadL", Vector3.new(0.08, 0.82, 0.34), CFrame.new(-0.29, 0, 0), rc.pad, SMOOTH)
    rp("GripPadR", Vector3.new(0.08, 0.82, 0.34), CFrame.new(0.29, 0, 0), rc.pad, SMOOTH)

    rp("Body", Vector3.new(1.02, 1.36, 0.5), CFrame.new(0, 1.16, 0), rc.body, SMOOTH)
    rp("BodyTop", Vector3.new(0.9, 0.22, 0.42), CFrame.new(0, 1.93, 0), rc.top, SMOOTH)
    rp("BodyBack", Vector3.new(0.7, 0.95, 0.1), CFrame.new(0, 1.12, 0.29), rc.back, SMOOTH)
    rp("Faceplate", Vector3.new(0.86, 1.12, 0.08), CFrame.new(0, 1.16, -0.27), rc.face, SMOOTH)

    local screen = rp("Screen", Vector3.new(0.72, 0.52, 0.05), CFrame.new(0, 1.42, -0.305), rc.screenBg, SMOOTH)
    local sg = Instance.new("SurfaceGui")
    sg.Face = Enum.NormalId.Front
    sg.CanvasSize = Vector2.new(144, 104)
    sg.LightInfluence = 0
    sg.Parent = screen
    local slbl = Instance.new("TextLabel")
    slbl.Size = UDim2.fromScale(1, 1)
    slbl.BackgroundTransparency = 1
    slbl.Text = "LINK\nREADY"
    slbl.TextColor3 = pal.accentHot
    slbl.Font = Enum.Font.Code
    slbl.TextScaled = true
    slbl.TextXAlignment = Enum.TextXAlignment.Center
    slbl.Parent = sg

    local keys = {
        { -0.16, 0.94 }, { 0.16, 0.94 },
        { -0.16, 0.74 }, { 0.16, 0.74 },
    }
    for i, kp in ipairs(keys) do
        rp("Key" .. i, Vector3.new(0.22, 0.13, 0.05), CFrame.new(kp[1], kp[2], -0.3), (i == 1) and rc.key1 or rc.key2, SMOOTH)
    end

    local led = rp("LED", Vector3.new(0.13, 0.13, 0.13), CFrame.new(-0.36, 1.9, -0.19), rc.tip, NEON, { shape = Enum.PartType.Ball })

    for i = 1, 3 do
        rp("Grille" .. i, Vector3.new(0.05, 0.05, 0.3), CFrame.new(0.53, 1.38 - (i - 1) * 0.14, -0.02), rc.screenBg, SMOOTH)
    end
    rp("PTT", Vector3.new(0.1, 0.34, 0.24), CFrame.new(-0.56, 1.28, -0.02), rc.ptt, SMOOTH)
    local alen = rc.antennaLen or 1.2
    rp("Antenna", Vector3.new(alen, 0.09, 0.09), CFrame.new(0.32, 2.0 + alen / 2, 0.1) * CFrame.Angles(0, 0, math.pi / 2), rc.antenna, SMOOTH, { shape = Enum.PartType.Cylinder })
    rp("AntennaTip", Vector3.new(0.17, 0.17, 0.17), CFrame.new(0.32, 2.0 + alen + 0.06, 0.1), rc.tip, NEON, { shape = Enum.PartType.Ball })
    rp("Clip", Vector3.new(0.36, 0.72, 0.09), CFrame.new(0, 1.0, 0.32), rc.clip, SMOOTH)
    local deco = SHIP_RADIO_DECO[shipKind]
    if deco then deco(rp, pal) end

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
        if menuOpen then
            if toggleMenu then toggleMenu(false) end
            return
        end
        local now = tick()
        if now - (radioRef.lastClick or 0) < 0.6 then return end
        radioRef.lastClick = now
        beep:Play()
        requestShip()
    end)

    return tool, slbl, led, sounds
end

local function giveRadio(keepEquipped)
    local backpack = player:FindFirstChildOfClass("Backpack")
    local char = player.Character
    local wasEquipped = char ~= nil and char:FindFirstChild("Airship Radio") ~= nil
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
    if keepEquipped and wasEquipped and char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then pcall(function() hum:EquipTool(tool) end) end
    end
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
    ship.approachVy = 0
    ship.turnVel = 0
    ship.targetYaw = yaw
    ship.pitch, ship.speed = 0, 0
    ship.autopilot = false
    ship.state = "approach"
    ship.doorTarget = 0
    if fromCF then
        -- fresh ship: start on the flight line to the hover point, nose forward
        local to = ship.hoverPos - fromCF.Position
        local flat = Vector3.new(to.X, 0, to.Z)
        ship.yaw = flat.Magnitude > 1e-3 and math.atan2(flat.X, flat.Z) or yaw
        ship.roll = 0
        ship.gear = 0
        applyPivot(ship, CFrame.new(fromCF.Position) * CFrame.Angles(0, ship.yaw, 0))
    end
    -- existing ship keeps its heading here and turns smoothly during the flight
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
            cx, cz, gy = fitRearOnGround(shipRef and shipRef.model, cx, cz, dir, gy)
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
        shipRef = buildShip(shipKind)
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

    -- smooth vertical speed: ease toward the hover height
    local wantVy = math.clamp(delta.Y * 1.2, -16, 26)
    ship.approachVy = (ship.approachVy or 0) + math.clamp(wantVy - (ship.approachVy or 0), -30 * dt, 30 * dt)
    local vy = ship.approachVy * dt

    -- heading: nose on the flight line, then ease to the landing heading near the pad
    local flightYaw = hDist > 1e-3 and math.atan2(horiz.X, horiz.Z) or ship.targetYaw
    local desiredYaw = flightYaw
    if hDist < 24 then
        local blend = math.clamp(hDist / 24, 0, 1)
        desiredYaw = flightYaw + wrapAngle(ship.targetYaw - flightYaw) * (1 - blend)
    end
    local dyaw = wrapAngle(desiredYaw - ship.yaw)
    local wantTurn = math.clamp(dyaw * 2.2, -1.3, 1.3)
    ship.turnVel = (ship.turnVel or 0) + math.clamp(wantTurn - (ship.turnVel or 0), -2.5 * dt, 2.5 * dt)
    local turn = ship.turnVel * dt
    if math.abs(turn) > math.abs(dyaw) then
        turn = dyaw
        ship.turnVel = 0
    end
    ship.yaw = ship.yaw + turn

    -- slow down while the nose is still turning toward the flight line
    local align = math.clamp(1 - math.abs(dyaw) / math.pi, 0.15, 1)
    ship.approachSpeed = (ship.approachSpeed or 0) + APPROACH_ACCEL * align * dt
    local speed = ship.approachSpeed * align
    if hDist < 28 then speed = math.min(speed, math.max(16, APPROACH_SPEED * (hDist / 28))) end
    local hStep = math.min(hDist, speed * dt)
    local newPos = pos + Vector3.new(0, vy, 0)
    if hDist > 1e-3 then newPos = newPos + horiz.Unit * hStep end
    ship.speed = hStep / math.max(dt, 1e-3)
    local rollTarget = -(ship.turnVel or 0) / 1.3 * 0.14
    ship.roll = ship.roll + (rollTarget - ship.roll) * math.min(1, dt * 3.0)
    applyPivot(ship, CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0) * CFrame.Angles(0, 0, ship.roll))

    if (target - newPos).Magnitude < 0.9 and math.abs(wrapAngle(ship.targetYaw - ship.yaw)) < 0.02 then
        ship.turnVel = 0
        ship.yaw = ship.targetYaw
        ship.state = "descend"
        ship.descFrom = CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0)
        ship.descT = 0
        ship.doorTarget = 0
        setStatus("Descending — stand clear of the landing zone")
    end
end

local function updateDescend(ship, dt)
    ship.descT = math.min(1, ship.descT + dt / DESCEND_TIME)
    local t = ship.descT
    local s = t * t * (3 - 2 * t)
    ship.roll = (ship.roll or 0) * math.max(0, 1 - dt * 5)
    local fromPos = ship.descFrom.Position
    local toPos = ship.landCF.Position
    local pos = fromPos:Lerp(toPos, s)
    applyPivot(ship, CFrame.new(pos) * CFrame.Angles(0, ship.targetYaw, 0) * CFrame.Angles(0, 0, ship.roll))
    if t >= 1 then
        ship.state = "landed"
        ship.doorTarget = 1
        ship.speed = 0
        ship.roll = 0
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
                e.part.Color = ship.haloColor or COL.cyan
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
        return "Autopilot ON (" .. label .. ") — G mode, P stop and land, E at rear door opens ramp to jump out"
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

-- Find the nearest solid surface below or near the ship, within radius studs.
-- Returns Vector3(x, surfaceY, z) or nil when there is no surface in range.
local function findLandingSurface(ship, radius)
    local pos = ship.pivot.Position
    local ringStep = 16
    local ringCount = math.ceil(radius / ringStep)
    for ring = 0, ringCount do
        local r = math.min(ring * ringStep, radius)
        local steps = ring == 0 and 1 or math.max(8, math.ceil(2 * math.pi * r / 16))
        local best, bestDist = nil, math.huge
        for i = 0, steps - 1 do
            local ang = (i / steps) * math.pi * 2
            local cx = pos.X + math.cos(ang) * r
            local cz = pos.Z + math.sin(ang) * r
            local gy = groundYUnder(ship.model, cx, cz, pos.Y + 60)
            if gy and gy + G.landOffset <= pos.Y + 3 then
                local dx, dz = cx - pos.X, cz - pos.Z
                local d = dx * dx + dz * dz
                if d < bestDist then
                    bestDist = d
                    best = Vector3.new(cx, gy, cz)
                end
            end
        end
        if best then return best end
    end
    return nil
end

-- Shift the landing spot forward so the rear door and ramp rest on the surface, not over air.
local function extendLandingSpot(ship, spot, dist)
    local pos = ship.pivot.Position
    local dx, dz = spot.X - pos.X, spot.Z - pos.Z
    local m = math.sqrt(dx * dx + dz * dz)
    local fx, fz
    if m > 1e-3 then
        fx, fz = dx / m, dz / m
    else
        fx, fz = math.sin(ship.yaw), math.cos(ship.yaw)
    end
    local fwd = Vector3.new(fx, 0, fz)
    local ex, ez = spot.X + fx * dist, spot.Z + fz * dist
    local gy = groundYUnder(ship.model, ex, ez, spot.Y + 40)
    if gy and math.abs(gy - spot.Y) <= 8 then
        ex, ez, gy = fitRearOnGround(ship.model, ex, ez, fwd, gy)
        return Vector3.new(ex, gy, ez)
    end
    local sx, sz, sy = fitRearOnGround(ship.model, spot.X, spot.Z, fwd, spot.Y)
    return Vector3.new(sx, sy, sz)
end

local function setAutopilot(ship, on)
    if on then
        initAutoMode(ship)
        ship.autopilot = true
        ship.autolandSpot = nil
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
                local spot = findLandingSurface(ship, AUTOLAND_SEARCH_RADIUS)
                if spot then
                    spot = extendLandingSpot(ship, spot, AUTOLAND_FORWARD)
                    ship.autolandSpot = spot
                    ship.autolandSpeed = 0
                    ship.state = "autoland"
                    setStatus("Autopilot off — flying to the nearest surface to land (P turns autopilot back on)")
                else
                    ship.autolandSpot = nil
                    ship.speed, ship.roll, ship.pitch = 0, 0, 0
                    ship.state = "hover"
                    setStatus(string.format("Autopilot off — no landing surface within %d studs, staying in hover", AUTOLAND_SEARCH_RADIUS))
                end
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
    local spot = ship.autolandSpot
    if not spot then
        spot = findLandingSurface(ship, AUTOLAND_SEARCH_RADIUS)
        if spot then
            spot = extendLandingSpot(ship, spot, AUTOLAND_FORWARD)
            ship.autolandSpeed = 0
        end
        ship.autolandSpot = spot
    end
    if not spot then
        ship.speed, ship.roll, ship.pitch = 0, 0, 0
        ship.state = "hover"
        setStatus(string.format("No landing surface within %d studs — staying in hover", AUTOLAND_SEARCH_RADIUS))
        return
    end

    -- fly toward the landing spot first, then descend once over it
    local dx, dz = spot.X - pos.X, spot.Z - pos.Z
    local dist = math.sqrt(dx * dx + dz * dz)
    local overSpot = dist <= 6
    local targetYaw = (dist > 1) and math.atan2(dx, dz) or ship.yaw
    local turn = math.clamp(wrapAngle(targetYaw - ship.yaw), -1.3 * dt, 1.3 * dt)
    ship.yaw = ship.yaw + turn
    ship.autolandSpeed = (ship.autolandSpeed or 0) + APPROACH_ACCEL * dt
    local wantSpeed = 0
    if dist > 3 then
        wantSpeed = math.min(ship.autolandSpeed, math.max(10, dist * 1.5))
    end
    ship.speed = ship.speed + (wantSpeed - ship.speed) * math.min(1, dt * 1.6)
    local step = math.min(dist, ship.speed * dt)
    local newPos = pos
    if dist > 1e-3 then
        newPos = newPos + Vector3.new(dx / dist, 0, dz / dist) * step
    end

    local sink = overSpot and AUTOLAND_SINK or 0
    local newY = newPos.Y - sink * dt
    local gyHere = groundYUnder(ship.model, newPos.X, newPos.Z, newPos.Y + 80)
    if gyHere then ship.lastGroundY = gyHere end
    if not overSpot and gyHere and newY < gyHere + G.landOffset + 12 then
        newY = gyHere + G.landOffset + 12
    end
    newPos = Vector3.new(newPos.X, newY, newPos.Z)

    local rollTarget = -(turn / math.max(dt, 1e-4)) / 1.3 * 0.12
    ship.roll = ship.roll + (rollTarget - ship.roll) * math.min(1, dt * 2.5)
    ship.pitch = ship.pitch + ((overSpot and 0.01 or 0.05) - ship.pitch) * math.min(1, dt * 2)

    if overSpot then
        local gy = groundYUnder(ship.model, newPos.X, newPos.Z, newPos.Y + 80) or spot.Y
        if newPos.Y <= gy + G.landOffset + 0.05 then
            newPos = Vector3.new(spot.X, gy + G.landOffset, spot.Z)
            ship.landCF = CFrame.new(newPos) * CFrame.Angles(0, ship.yaw, 0)
            ship.speed, ship.roll, ship.pitch = 0, 0, 0
            ship.state = "landed"
            ship.autolandSpot = nil
            ship.doorTarget = 1
            applyPivot(ship, ship.landCF)
            if radioRef and radioRef.ping then radioRef.ping:Play() end
            setStatus("Landed — walk up the rear ramp and press E at the pilot seat")
            return
        end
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
local function isCharacterBodyPart(part, ch, hrp)
    if part == hrp then return true end
    if part.Parent == ch then return true end
    if part:FindFirstAncestorOfClass("Accessory") then return true end
    return false
end

local function updateHeldToolCollision(ship, ch, carried, hrp)
    local saved = ship.toolCollideSaved
    if not saved then saved = {}; ship.toolCollideSaved = saved end
    if not carried or not ch then
        for part, orig in pairs(saved) do
            if part and part.Parent then part.CanCollide = orig end
        end
        ship.toolCollideSaved = {}
        return {}
    end
    local active = {}
    local external = {}
    local function addPart(p)
        if not p or not p:IsA("BasePart") or active[p] then return end
        active[p] = true
        if saved[p] == nil then saved[p] = p.CanCollide end
        p.CanCollide = false
    end
    -- normal Roblox tools held by the character
    for _, t in ipairs(ch:GetChildren()) do
        if t:IsA("Tool") then
            for _, p in ipairs(t:GetDescendants()) do
                if p:IsA("BasePart") then addPart(p) end
            end
        end
    end
    -- custom held items (models welded to the hand, or items parented outside the character)
    if hrp then
        local ok, connected = pcall(function() return hrp:GetConnectedParts(true) end)
        if ok and connected then
            for _, p in ipairs(connected) do
                if p:IsA("BasePart") and not p.Anchored
                    and not p:IsDescendantOf(ship.model)
                    and not isCharacterBodyPart(p, ch, hrp)
                    and (p.Position - hrp.Position).Magnitude <= 12 then
                    addPart(p)
                    if not p:IsDescendantOf(ch) then
                        table.insert(external, p)
                    end
                end
            end
        end
    end
    -- restore any part that was held last frame but is no longer held
    local stale = {}
    for part, orig in pairs(saved) do
        if active[part] == nil then table.insert(stale, part) end
    end
    for _, part in ipairs(stale) do
        local orig = saved[part]
        if part and part.Parent then part.CanCollide = orig end
        saved[part] = nil
    end
    return external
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
        local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -16, 0), floorParams)
        if hit and hit.Instance:IsDescendantOf(ship.model) then
            aboard = true
            if hit.Instance.Name == "Ramp" then
                onRamp = true
            end
        elseif lp and hum.FloorMaterial ~= Enum.Material.Air
            and lp.X > -8.9 and lp.X < 8.9 and lp.Z > -22.3 and lp.Z < 18.4
            and lp.Y > -3.4 and lp.Y < 4.2 then
            -- fallback: inside the cabin when the floor ray misses; not in the air or outside the hull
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

    -- standing on the roof / rear tail top (not inside the cabin)
    local onRoof = aboard and lp ~= nil and hum ~= nil and hrp ~= nil and hum.Health > 0
        and lp.Y > 4.6 and math.abs(lp.X) < 12 and lp.Z > -34 and lp.Z < 29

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

        -- R on the roof: grab the rope at the rear panel; press R again to let go
        if keyDown(Enum.KeyCode.R) then
            if not ship.ropeLatch then
                ship.ropeLatch = true
                if ship.ropeAttached then
                    if (ship.ropeLen or ROPE_MAX) <= ROPE_CLIMB_LEN and hum and hrp and hum.Health > 0 then
                        climbAboardFromRope(ship, hum, hrp)
                    else
                        detachRope(ship, hum)
                    end
                elseif hum and hrp and hum.Health > 0 and ropeCanGrab(ship, hrp) then
                    attachRope(ship, hum, hrp)
                end
            end
        else
            ship.ropeLatch = false
        end

        -- door hint
        if nearDoor and not onLift and not ship.ropeAttached and not nearNow then
            if not ship.doorHint then
                ship.doorHint = true
                if ship.doorTarget == 1 then
                    setStatus("Rear door open — E closes it")
                else
                    setStatus("Rear door closed — E opens it")
                end
            end
        elseif not nearDoor then
            ship.doorHint = false
        end

        -- rope hint (near the hanging rear rope)
        if not onLift and not nearNow and hum and hrp and hum.Health > 0 and ropeCanGrab(ship, hrp) then
            if not ship.ropeHint then
                ship.ropeHint = true
                setStatus("Rear rope — press R to grab the rope")
            end
        elseif ship.ropeHint then
            ship.ropeHint = false
            if not ship.nearSeat and not ship.doorHint then
                setStatus(ship.state == "landed" and "Landed — walk up the rear ramp and press E at the pilot seat"
                    or "Hovering — press P for autopilot, E at the seat to fly, or LMB to recall")
            end
        end

        -- panic button on the rear wall left of the door: press F for emergency speed
        local panicPos = ship.pivot * Vector3.new(-4.4, -1.1, -21.7)
        local nearPanic = hum ~= nil and hrp ~= nil and hum.Health > 0
            and (hrp.Position - panicPos).Magnitude < 5.5
        if keyDown(Enum.KeyCode.F) then
            if not ship.panicLatch then
                ship.panicLatch = true
                if nearPanic then
                    if (ship.damageBoost or 0) > 0 then
                        clearDamageBoost(ship)
                    else
                        addDamageBoost(ship, "PANIC button")
                    end
                end
            end
        else
            ship.panicLatch = false
        end
        if nearPanic and ship.pilotHum == nil then
            if not ship.panicHint then
                ship.panicHint = true
                if (ship.damageBoost or 0) > 0 then
                    setStatus("Panic button — press F to turn panic off")
                else
                    setStatus("Panic button — press F: speed 500, autopilot straight line")
                end
            end
        elseif ship.panicHint then
            ship.panicHint = false
            if not ship.nearSeat and not ship.doorHint then
                setStatus(ship.state == "landed" and "Landed — walk up the rear ramp and press E at the pilot seat"
                    or "Hovering — press P for autopilot, E at the seat to fly, or LMB to recall")
            end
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

    -- rope: hangs from the rear winch in the air; W/S reels the hanging player in and out
    if ship.ropeAttached then
        if not hum or not hrp or hum.Health <= 0 then
            ship.ropeAttached = false
            ship.ropeLen = ROPE_FREE_LEN
            if ship.ropePart then ship.ropePart.Transparency = 1 end
            if hum then pcall(function() hum.PlatformStand = false end) end
        else
            local reel = (keyDown(Enum.KeyCode.W) and -1 or 0) + (keyDown(Enum.KeyCode.S) and 1 or 0)
            local climbed = false
            if reel ~= 0 then
                local prevLen = ship.ropeLen
                ship.ropeLen = math.clamp(ship.ropeLen + reel * ROPE_SPEED * dt, ROPE_MIN, ROPE_MAX)
                ship.drumAngle = (ship.drumAngle or 0) + (ship.ropeLen - prevLen) * 5
                applyPivot(ship, ship.pivot)
                if reel < 0 and ship.ropeLen <= ROPE_MIN + 0.05 then
                    climbAboardFromRope(ship, hum, hrp)
                    climbed = true
                end
            end
            if not climbed then
                local anchor = ship.pivot * ROPE_ANCHOR_LOCAL
                local hangPos = anchor - Vector3.new(0, ship.ropeLen + ROPE_HAND_UP, 0)
                local gy = groundYUnder(ship.model, hangPos.X, hangPos.Z, anchor.Y + 2)
                if gy then
                    local floorY = gy + 3.0
                    if hangPos.Y < floorY then
                        local maxLen = math.max(ROPE_MIN, anchor.Y - ROPE_HAND_UP - floorY)
                        if ship.ropeLen > maxLen then ship.ropeLen = maxLen end
                        hangPos = anchor - Vector3.new(0, ship.ropeLen + ROPE_HAND_UP, 0)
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
    elseif ship.ropePart then
        -- free rope hanging from the rear winch while the ship is in the air
        local anchor = ship.pivot * ROPE_ANCHOR_LOCAL
        local len = (ship.state ~= "landed") and ropeFreeLen(ship, anchor) or 0
        if len >= ROPE_MIN then
            local bottom = anchor - Vector3.new(0, len, 0)
            drawRope(ship, anchor, bottom)
            if ship.ropeHook then
                ship.ropeHook.CFrame = CFrame.new(bottom)
                ship.ropeHook.Transparency = 0
            end
        else
            ship.ropePart.Transparency = 1
            if ship.ropeHook then ship.ropeHook.Transparency = 1 end
        end
    end

    -- carry a passenger who is not in a seat along with the moving ship (move, turn, roll and bob)
    local carried = aboard and hrp and ship.pilotHum == nil and ship.state ~= "pilot" and not ship.ropeAttached
    local externalHeld = updateHeldToolCollision(ship, ch, carried == true, hrp)
    if carried then
        local delta = ship.pivot * prevPivot:Inverse()
        if ch and ch:IsA("Model") then
            -- move the whole character, including held tools and accessories, so they do not lag or glitch
            ch:PivotTo(delta * ch:GetPivot())
        else
            hrp.CFrame = delta * hrp.CFrame
        end
        -- also move held items that are parented outside the character model
        for _, p in ipairs(externalHeld or {}) do
            if p and p.Parent then p.CFrame = delta * p.CFrame end
        end
        -- stop idle passengers from sliding off because of inertia or held item forces
        if hum and hum.MoveDirection.Magnitude < 0.05 and hum.FloorMaterial ~= Enum.Material.Air then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
    end

    -- landing gear: retract in flight, extend near the ground like an aircraft
    local shipPos = ship.pivot.Position
    local groundNow = groundYUnder(ship.model, shipPos.X, shipPos.Z, shipPos.Y + 80)
    local agl = groundNow and (shipPos.Y - (groundNow + G.landOffset)) or 999
    local wantGear = 1
    if ship.state == "landed" or ship.state == "descend" then
        wantGear = 1
    elseif ship.state == "approach" then
        wantGear = (agl <= 12) and 1 or 0
    elseif ship.state == "autoland" then
        wantGear = (agl <= 12) and 1 or 0
    elseif ship.state == "pilot" or ship.state == "hover" then
        wantGear = (agl <= GEAR_GROUND_CLEAR) and 1 or 0
    end
    local gearDiff = wantGear - (ship.gear or 1)
    if math.abs(gearDiff) > 0.0005 then
        ship.gear = math.clamp((ship.gear or 1) + math.clamp(gearDiff, -GEAR_SPEED * dt, GEAR_SPEED * dt), 0, 1)
        applyPivot(ship, ship.pivot)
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

addDamageBoost = function(ship, reason)
    if (ship.damageBoost or 0) <= 0 then
        ship.prePanicMode = ship.autoMode
    end
    ship.damageBoost = DAMAGE_BOOST
    ship.autoMode = "line"
    local pb = ship.model and ship.model:FindFirstChild("PanicButton")
    if pb then pb.Color = Color3.fromRGB(255, 220, 90) end
    if ship.autopilot and (ship.state == "hover" or ship.state == "pilot") then
        initAutoMode(ship)
    end
    if ship.state == "pilot" or (ship.state == "hover" and ship.autopilot) then
        ship.speed = math.max(ship.speed or 0, PANIC_SPEED)
    end
    setStatus(string.format("%s — airship speed %d, autopilot mode straight line (F at the panic button turns panic off)", reason or "Boost", PANIC_SPEED))
end

clearDamageBoost = function(ship)
    ship.damageBoost = 0
    ship.autoMode = ship.prePanicMode or "circle"
    ship.prePanicMode = nil
    local pb = ship.model and ship.model:FindFirstChild("PanicButton")
    if pb then pb.Color = Color3.fromRGB(255, 55, 45) end
    if ship.autopilot and (ship.state == "hover" or ship.state == "pilot") then
        initAutoMode(ship)
    end
    if ship.state == "hover" or ship.state == "pilot" then
        ship.speed = math.min(ship.speed or 0, PILOT_MAX_SPD)
    end
    setStatus(string.format("Panic off — airship speed %d, autopilot mode %s", PILOT_MAX_SPD, AUTO_LABEL[ship.autoMode] or AUTO_LABEL.circle))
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
            addDamageBoost(ship, "Hit inside the ship")
        end
    end)
end

-- ===========================================================================
-- Ship selection menu (E with the radio in hand) + airship switch
-- ===========================================================================
local menuGui = nil
local menuButtons = {}
local inputConn = nil

local function destroyShipOnly()
    if not shipRef then return end
    if shipRef.ropeAttached then
        local ch = player.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if hum then pcall(function() hum.PlatformStand = false end) end
    end
    if shipRef.toolCollideSaved then
        for part, orig in pairs(shipRef.toolCollideSaved) do
            if part and part.Parent then part.CanCollide = orig end
        end
        shipRef.toolCollideSaved = {}
    end
    if shipRef.model then shipRef.model:Destroy() end
    shipRef = nil
end

local function isMenuBlocked()
    local s = shipRef
    if not s or not s.model then return false end
    if s.pilotHum then return true end
    local ch = player.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if not (hum and hrp and hum.Health > 0) then return false end
    local lp = s.pivot:PointToObjectSpace(hrp.Position)
    if lp.X > -9.5 and lp.X < 9.5 and lp.Z > -25 and lp.Z < 20 and lp.Y > -4.8 and lp.Y < 5.0 then return true end
    local seatPos = s.pivot * Vector3.new(0, -2.1, 13.6)
    if (hrp.Position - seatPos).Magnitude < 7.5 then return true end
    return false
end

local function refreshMenuButtons()
    for kind, entry in pairs(menuButtons) do
        local sel = (kind == shipKind)
        local pal = SHIP_PAL[kind]
        local accent = pal and pal.accent or COL.cyan
        entry.btn.BackgroundColor3 = sel and Color3.fromRGB(26, 44, 58) or Color3.fromRGB(15, 20, 30)
        entry.bar.BackgroundColor3 = sel and accent or Color3.fromRGB(48, 58, 74)
        entry.name.TextColor3 = sel and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(186, 198, 218)
        entry.desc.TextColor3 = sel and Color3.fromRGB(214, 224, 240) or Color3.fromRGB(132, 146, 168)
        entry.tag.Text = sel and "SELECTED" or ""
        entry.tag.TextColor3 = accent
    end
end

toggleMenu = function(force)
    if not menuGui then return end
    local want = force
    if want == nil then want = not menuOpen end
    menuOpen = want and true or false
    menuGui.Enabled = menuOpen
    if menuOpen then refreshMenuButtons() end
end

local function selectShipKind(kind)
    if not SHIP_META[kind] then return end
    if (SHIP_META[kind].name == (shipRef and shipRef.displayName or nil)) and kind == shipKind then
        refreshMenuButtons()
        return
    end
    -- keep a ship that is in the air with you inside; land first
    if shipRef and shipRef.model and shipRef.state ~= "landed" and shipRef.state ~= "pilot" then
        local ch = player.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if hrp then
            local lp = shipRef.pivot:PointToObjectSpace(hrp.Position)
            if lp.X > -10 and lp.X < 10 and lp.Z > -25 and lp.Z < 19 and lp.Y > -5 and lp.Y < 6 then
                setStatus("Land the airship first, then pick a new design")
                return
            end
        end
    end
    if shipRef and shipRef.state ~= "pilot" then
        destroyShipOnly()
    end
    shipKind = kind
    getgenv().__HAWK_KIND = kind
    giveRadio(true)
    updateHudTitle()
    refreshMenuButtons()
    setStatus(SHIP_META[kind].name .. " selected — press LMB with the radio to call it")
end

local function buildMenuGui()
    local gui = Instance.new("ScreenGui")
    gui.Name = "AirshipMenu"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.Enabled = false
    gui.Parent = player.PlayerGui
    local frame = Instance.new("Frame")
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Position = UDim2.new(0.5, 0, 0.5, -20)
    frame.Size = UDim2.new(0, 470, 0, 452)
    frame.BackgroundColor3 = Color3.fromRGB(10, 15, 24)
    frame.BackgroundTransparency = 0.08
    frame.BorderSizePixel = 0
    frame.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 12)
    corner.Parent = frame
    local title = Instance.new("TextLabel")
    title.Position = UDim2.new(0, 18, 0, 12)
    title.Size = UDim2.new(1, -70, 0, 26)
    title.BackgroundTransparency = 1
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Text = "SELECT AIRSHIP"
    title.TextColor3 = COL.cyan
    title.Font = Enum.Font.GothamBold
    title.TextSize = 18
    title.Parent = frame
    local sub = Instance.new("TextLabel")
    sub.Position = UDim2.new(0, 18, 0, 38)
    sub.Size = UDim2.new(1, -36, 0, 18)
    sub.BackgroundTransparency = 1
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.Text = "E with the radio in hand opens and closes this menu"
    sub.TextColor3 = Color3.fromRGB(140, 154, 176)
    sub.Font = Enum.Font.GothamMedium
    sub.TextSize = 12
    sub.Parent = frame
    local close = Instance.new("TextButton")
    close.AnchorPoint = Vector2.new(1, 0)
    close.Position = UDim2.new(1, -14, 0, 12)
    close.Size = UDim2.new(0, 28, 0, 28)
    close.BackgroundColor3 = Color3.fromRGB(28, 36, 50)
    close.BorderSizePixel = 0
    close.Text = "X"
    close.TextColor3 = Color3.fromRGB(220, 230, 245)
    close.Font = Enum.Font.GothamBold
    close.TextSize = 14
    close.Parent = frame
    local closeCorner = Instance.new("UICorner")
    closeCorner.CornerRadius = UDim.new(0, 6)
    closeCorner.Parent = close
    close.MouseButton1Click:Connect(function() toggleMenu(false) end)
    for i, kind in ipairs(SHIP_ORDER) do
        local meta = SHIP_META[kind]
        local btn = Instance.new("TextButton")
        btn.Position = UDim2.new(0, 18, 0, 66 + (i - 1) * 86)
        btn.Size = UDim2.new(1, -36, 0, 78)
        btn.BackgroundColor3 = Color3.fromRGB(15, 20, 30)
        btn.BorderSizePixel = 0
        btn.Text = ""
        btn.AutoButtonColor = false
        btn.Parent = frame
        local bc = Instance.new("UICorner")
        bc.CornerRadius = UDim.new(0, 8)
        bc.Parent = btn
        local bar = Instance.new("Frame")
        bar.Size = UDim2.new(0, 6, 1, -14)
        bar.Position = UDim2.new(0, 10, 0, 7)
        bar.BackgroundColor3 = Color3.fromRGB(48, 58, 74)
        bar.BorderSizePixel = 0
        bar.Parent = btn
        local barc = Instance.new("UICorner")
        barc.CornerRadius = UDim.new(1, 0)
        barc.Parent = bar
        local nameLbl = Instance.new("TextLabel")
        nameLbl.Position = UDim2.new(0, 26, 0, 8)
        nameLbl.Size = UDim2.new(1, -110, 0, 24)
        nameLbl.BackgroundTransparency = 1
        nameLbl.TextXAlignment = Enum.TextXAlignment.Left
        nameLbl.Text = meta.name
        nameLbl.TextColor3 = Color3.fromRGB(186, 198, 218)
        nameLbl.Font = Enum.Font.GothamBold
        nameLbl.TextSize = 17
        nameLbl.Parent = btn
        local descLbl = Instance.new("TextLabel")
        descLbl.Position = UDim2.new(0, 26, 0, 34)
        descLbl.Size = UDim2.new(1, -40, 0, 36)
        descLbl.BackgroundTransparency = 1
        descLbl.TextXAlignment = Enum.TextXAlignment.Left
        descLbl.TextYAlignment = Enum.TextYAlignment.Top
        descLbl.TextWrapped = true
        descLbl.Text = meta.desc
        descLbl.TextColor3 = Color3.fromRGB(132, 146, 168)
        descLbl.Font = Enum.Font.GothamMedium
        descLbl.TextSize = 12
        descLbl.Parent = btn
        local tag = Instance.new("TextLabel")
        tag.AnchorPoint = Vector2.new(1, 0)
        tag.Position = UDim2.new(1, -12, 0, 10)
        tag.Size = UDim2.new(0, 78, 0, 18)
        tag.BackgroundTransparency = 1
        tag.TextXAlignment = Enum.TextXAlignment.Right
        tag.Text = ""
        tag.TextColor3 = COL.cyan
        tag.Font = Enum.Font.GothamBold
        tag.TextSize = 11
        tag.Parent = btn
        btn.MouseButton1Click:Connect(function() selectShipKind(kind) end)
        menuButtons[kind] = { btn = btn, bar = bar, name = nameLbl, desc = descLbl, tag = tag }
    end
    local foot = Instance.new("TextLabel")
    foot.Position = UDim2.new(0, 18, 1, -30)
    foot.Size = UDim2.new(1, -36, 0, 18)
    foot.BackgroundTransparency = 1
    foot.TextXAlignment = Enum.TextXAlignment.Left
    foot.Text = "LMB with the radio calls the selected airship · E closes the menu"
    foot.TextColor3 = Color3.fromRGB(110, 124, 146)
    foot.Font = Enum.Font.GothamMedium
    foot.TextSize = 11
    foot.Parent = frame
    menuGui = gui
    refreshMenuButtons()
end

inputConn = UIS.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode ~= Enum.KeyCode.E then return end
    if not radioRef or not radioRef.tool then return end
    local ch = player.Character
    if not ch or radioRef.tool.Parent ~= ch then return end
    if isMenuBlocked() then return end
    toggleMenu()
end)

-- ===========================================================================
-- Teardown + startup
-- ===========================================================================
local function destroyAll()
    if healthConn then healthConn:Disconnect(); healthConn = nil end
    healthHum = nil
    healthLast = nil
    unbindPilotCam()
    if conn then conn:Disconnect(); conn = nil end
    destroyShipOnly()
    if inputConn then inputConn:Disconnect(); inputConn = nil end
    if menuGui then menuGui:Destroy(); menuGui = nil end
    menuButtons = {}
    menuOpen = false
    if hud and hud.gui then hud.gui:Destroy() end
    hud = nil
    if radioRef then
        for _, s in ipairs(radioRef.sounds or {}) do s:Destroy() end
        if radioRef.tool then radioRef.tool:Destroy() end
    end
    radioRef = nil
    for _, oldName in ipairs({ "AirshipHUD", "KestrelHUD", "HawkHUD" }) do
        local oldHud = player.PlayerGui:FindFirstChild(oldName)
        if oldHud then oldHud:Destroy() end
    end
    if getgenv().__KESTREL then getgenv().__KESTREL = nil end
    if getgenv().__HAWK then getgenv().__HAWK = nil end
end

if getgenv().__KESTREL and getgenv().__KESTREL.destroy then pcall(getgenv().__KESTREL.destroy) end
if getgenv().__HAWK and getgenv().__HAWK.destroy then pcall(getgenv().__HAWK.destroy) end
if getgenv().__AIRSHIP and getgenv().__AIRSHIP.destroy then pcall(getgenv().__AIRSHIP.destroy); getgenv().__AIRSHIP = nil end

getgenv().__HAWK = {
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
        panicOn = function() if shipRef then addDamageBoost(shipRef, "PANIC button") end end,
        panicOff = function() if shipRef then clearDamageBoost(shipRef) end end,
        selectKind = function(kind) selectShipKind(kind) end,
        toggleMenu = function(force) toggleMenu(force) end,
        getKind = function() return shipKind end,
    },
}

getgenv().__KESTREL = getgenv().__HAWK

buildHud()
buildMenuGui()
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

print("[HAWK] Airship Radio ready. Equip it and press LMB to call the ship.")
