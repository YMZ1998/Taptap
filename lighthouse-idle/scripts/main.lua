-- 雾海灯塔：长明
-- TapTap Maker idle game vertical slice. Based on templates/scaffold-2d.lua.

local UI = require("urhox-libs/UI")

local DESIGN_W, DESIGN_H = 450, 800
local SAVE_PATH = "idle_lighthouse_save.json"
local ROUTES = {
    { name = "近岸航线", threshold = 0 },
    { name = "蓝礁航线", threshold = 250 },
    { name = "鲸落航线", threshold = 2500 },
    { name = "极夜航线", threshold = 25000 },
}

local vg_ = nil
local uiRoot_ = nil
local sparksLabel_ = nil
local incomeLabel_ = nil
local routeLabel_ = nil
local routeProgress_ = nil
local routeHint_ = nil
local focusButton_ = nil
local lensLevel_ = nil
local lensEffect_ = nil
local lensButton_ = nil
local beaconLevel_ = nil
local beaconEffect_ = nil
local beaconButton_ = nil
local bellLevel_ = nil
local bellEffect_ = nil
local bellButton_ = nil
local offlinePanel_ = nil
local offlineTitle_ = nil
local offlineText_ = nil

local dpr_, logicalW_, logicalH_ = 1.0, DESIGN_W * 1.0, DESIGN_H * 1.0
local drawScale_, offsetX_, offsetY_ = 1.0, 0.0, 0.0
local elapsed_ = 0
local focusCooldown_ = 0
local saveTimer_ = 0
local routePulse_ = 0
local lighthousePulse_ = 0
local offlineSeconds_ = 0
local offlineReward_ = 0
local ships_ = {}
local particles_ = {}
local shipTimer_ = 0

local data_ = {
    sparks = 0,
    total = 0,
    lens = 1,
    beacon = 0,
    bell = 0,
    route = 1,
    lastSave = 0,
}

local function Clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

local function FormatNumber(value)
    value = math.max(0, value or 0)
    local units = {"", "K", "M", "B", "T", "Qa", "Qi"}
    local unit = 1
    while value >= 1000 and unit < #units do
        value = value / 1000
        unit = unit + 1
    end
    if unit == 1 then
        return tostring(math.floor(value + 0.5))
    end
    if value >= 100 then return string.format("%.0f%s", value, units[unit]) end
    if value >= 10 then return string.format("%.1f%s", value, units[unit]) end
    return string.format("%.2f%s", value, units[unit])
end

local function LensIncome()
    return 1 + 0.65 * (data_.lens - 1)
end

local function BeaconMultiplier()
    return 1 + 0.25 * data_.beacon
end

local function RouteMultiplier()
    return 2 ^ (data_.route - 1)
end

local function IncomePerSecond()
    return LensIncome() * BeaconMultiplier() * RouteMultiplier()
end

local function LensCost()
    return math.floor(10 * (1.58 ^ (data_.lens - 1)) + 0.5)
end

local function BeaconCost()
    return math.floor(60 * (1.82 ^ data_.beacon) + 0.5)
end

local function BellCost()
    return math.floor(180 * (2.05 ^ data_.bell) + 0.5)
end

local function OfflineCapSeconds()
    return 2 * 3600 + data_.bell * 30 * 60
end

local function RecalcLayout()
    local graphics = GetGraphics()
    local physW, physH = graphics:GetWidth(), graphics:GetHeight()
    dpr_ = graphics:GetDPR()
    logicalW_, logicalH_ = physW / dpr_, physH / dpr_
    drawScale_ = math.min(logicalW_ / DESIGN_W, logicalH_ / DESIGN_H)
    local screenW, screenH = logicalW_ / drawScale_, logicalH_ / drawScale_
    offsetX_ = (screenW - DESIGN_W) * 0.5
    offsetY_ = (screenH - DESIGN_H) * 0.5
end

local function AstroonTheme()
    return UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/Inter-Regular.ttf",
                bold = "Fonts/Inter-Bold.ttf",
            }},
        },
        colors = {
            primary = {255, 213, 79, 255},
            primaryHover = {255, 224, 102, 255},
            primaryPressed = {240, 160, 48, 255},
            secondary = {74, 139, 245, 255},
            secondaryHover = {91, 156, 246, 255},
            secondaryPressed = {51, 102, 204, 255},
            background = {26, 17, 64, 255},
            surface = {42, 31, 94, 245},
            surfaceHover = {61, 42, 138, 255},
            text = {255, 255, 255, 255},
            textSecondary = {255, 255, 255, 170},
            textDisabled = {255, 255, 255, 64},
            disabled = {61, 42, 138, 255},
            disabledText = {255, 255, 255, 85},
            border = {255, 255, 255, 24},
            success = {46, 204, 113, 255},
            warning = {255, 217, 61, 255},
            error = {255, 71, 87, 255},
            info = {61, 214, 232, 255},
            overlay = {0, 0, 0, 180},
        },
        radius = { sm = 6, md = 10, lg = 16, xl = 20, full = 9999 },
        componentDefaults = { borderRadius = 10 },
        components = {
            Button = {
                borderRadius = 9999,
                height = 44,
                fontSize = 10.5,
                fontWeight = "bold",
                glowShadow = {
                    alpha = { default = 90, hover = 125 },
                    blur = { default = 10, hover = 15 },
                    offset = { default = {0, 3}, hover = {0, 3} },
                    pressed = { color = {0,0,0,64}, blur = 5, offset = {0,2} },
                },
            },
            ProgressBar = {
                height = 10,
                borderWidth = 0,
                borderRadius = 9999,
                fillGradient = {
                    direction = "to-right",
                    from = {61,214,232,255},
                    to = {74,139,245,255},
                },
            },
        },
    })
end

local function SaveGame()
    data_.lastSave = os.time()
    local file = File(SAVE_PATH, FILE_WRITE)
    if not file:IsOpen() then
        print("WARNING: save file could not be opened")
        return
    end
    file:WriteString(cjson.encode(data_))
    file:Close()
    saveTimer_ = 0
end

local function ValidateSave()
    data_.sparks = math.max(0, tonumber(data_.sparks) or 0)
    data_.total = math.max(0, tonumber(data_.total) or 0)
    data_.lens = math.max(1, math.floor(tonumber(data_.lens) or 1))
    data_.beacon = math.max(0, math.floor(tonumber(data_.beacon) or 0))
    data_.bell = math.max(0, math.floor(tonumber(data_.bell) or 0))
    data_.route = Clamp(math.floor(tonumber(data_.route) or 1), 1, #ROUTES)
    data_.lastSave = math.max(0, math.floor(tonumber(data_.lastSave) or 0))
end

local function UpdateRoute(showEffect)
    local oldRoute = data_.route
    while data_.route < #ROUTES
        and data_.total >= ROUTES[data_.route + 1].threshold do
        data_.route = data_.route + 1
    end
    if showEffect and data_.route > oldRoute then
        routePulse_ = 1.5
        lighthousePulse_ = 1.2
    end
end

local function LoadGame()
    if not fileSystem:FileExists(SAVE_PATH) then
        data_.lastSave = os.time()
        return
    end
    local file = File(SAVE_PATH, FILE_READ)
    if not file:IsOpen() then return end
    local raw = file:ReadString()
    file:Close()
    local ok, loaded = pcall(cjson.decode, raw)
    if ok and type(loaded) == "table" then
        data_ = loaded
        ValidateSave()
    else
        print("WARNING: damaged save ignored")
        data_.lastSave = os.time()
        return
    end

    local now = os.time()
    offlineSeconds_ = Clamp(now - data_.lastSave, 0, OfflineCapSeconds())
    if offlineSeconds_ >= 60 then
        offlineReward_ = IncomePerSecond() * offlineSeconds_ * 0.75
        data_.sparks = data_.sparks + offlineReward_
        data_.total = data_.total + offlineReward_
        UpdateRoute(false)
    end
    data_.lastSave = now
    SaveGame()
end

local function RouteProgress()
    if data_.route >= #ROUTES then return 1 end
    local current = ROUTES[data_.route].threshold
    local target = ROUTES[data_.route + 1].threshold
    return Clamp((data_.total - current) / (target - current), 0, 1)
end

local function UpdateUI()
    if not sparksLabel_ then return end
    sparksLabel_:SetText(FormatNumber(data_.sparks) .. " 星火")
    incomeLabel_:SetText("每秒 +" .. FormatNumber(IncomePerSecond()))
    routeLabel_:SetText(ROUTES[data_.route].name .. "  ×" .. FormatNumber(RouteMultiplier()))

    if data_.route < #ROUTES then
        local nextRoute = ROUTES[data_.route + 1]
        routeHint_:SetText("下一航线：" .. nextRoute.name .. "  " ..
            FormatNumber(data_.total) .. " / " .. FormatNumber(nextRoute.threshold))
    else
        routeHint_:SetText("所有航线已照亮")
    end
    routeProgress_:SetValue(RouteProgress())

    lensLevel_:SetText("Lv." .. data_.lens)
    lensEffect_:SetText("基础 " .. FormatNumber(LensIncome()) .. "/秒")
    lensButton_:SetText("升级 " .. FormatNumber(LensCost()))
    lensButton_:SetDisabled(data_.sparks < LensCost())

    beaconLevel_:SetText("Lv." .. data_.beacon)
    beaconEffect_:SetText("产量 ×" .. string.format("%.2f", BeaconMultiplier()))
    beaconButton_:SetText("升级 " .. FormatNumber(BeaconCost()))
    beaconButton_:SetDisabled(data_.sparks < BeaconCost())

    bellLevel_:SetText("Lv." .. data_.bell)
    bellEffect_:SetText("离线 " .. string.format("%.1f", OfflineCapSeconds() / 3600) .. "小时")
    bellButton_:SetText("升级 " .. FormatNumber(BellCost()))
    bellButton_:SetDisabled(data_.sparks < BellCost())

    if focusCooldown_ > 0 then
        focusButton_:SetText("聚光 " .. string.format("%.1f", focusCooldown_) .. "s")
        focusButton_:SetDisabled(true)
    else
        focusButton_:SetText("聚光 +" .. FormatNumber(LensIncome() * 5))
        focusButton_:SetDisabled(false)
    end
end

local function BuyUpgrade(kind)
    local cost = 0
    if kind == "lens" then cost = LensCost()
    elseif kind == "beacon" then cost = BeaconCost()
    else cost = BellCost() end
    if data_.sparks < cost then return end
    data_.sparks = data_.sparks - cost
    if kind == "lens" then data_.lens = data_.lens + 1
    elseif kind == "beacon" then data_.beacon = data_.beacon + 1
    else data_.bell = data_.bell + 1 end
    lighthousePulse_ = 0.55
    SaveGame()
    UpdateUI()
end

local function FocusLight()
    if focusCooldown_ > 0 then return end
    local reward = LensIncome() * 5
    data_.sparks = data_.sparks + reward
    data_.total = data_.total + reward
    focusCooldown_ = 4
    lighthousePulse_ = 0.8
    for i = 1, 18 do
        local a = math.random() * math.pi * 2
        local speed = 30 + math.random() * 80
        particles_[#particles_ + 1] = {
            x = DESIGN_W / 2, y = 390,
            vx = math.cos(a) * speed,
            vy = math.sin(a) * speed,
            life = 0.7, maxLife = 0.7,
        }
    end
    UpdateRoute(true)
    UpdateUI()
end

local function MakeUpgradeCard(title, levelLabel, effectLabel, button)
    return UI.Panel {
        flexGrow = 1, flexBasis = 0, flexShrink = 1,
        padding = 8, gap = 5, alignItems = "center",
        backgroundColor = {42,31,94,245},
        children = {
            UI.Label { text = title, fontSize = 10.5, fontWeight = "bold" },
            levelLabel,
            effectLabel,
            button,
        },
    }
end

local function CreateUI()
    local goldGradient = {
        direction = 180,
        from = {255,213,79,255},
        to = {240,160,48,255},
    }
    local blueGradient = {
        direction = 180,
        from = {74,139,245,255},
        to = {51,102,204,255},
    }

    sparksLabel_ = UI.Label {
        text = "0 星火", fontSize = 21, fontWeight = "bold",
        textShadow = { offsetX = 0, offsetY = 2, blur = 7, color = {255,213,79,90} },
    }
    incomeLabel_ = UI.Label { text = "每秒 +1", fontSize = 10.5, fontColor = {61,214,232,255} }
    routeLabel_ = UI.Label { text = "近岸航线 ×1", fontSize = 10.5, fontColor = {255,255,255,170} }
    routeProgress_ = UI.ProgressBar { value = 0, max = 1, width = "100%", showLabel = false }
    routeHint_ = UI.Label {
        text = "下一航线：蓝礁航线", width = "100%",
        fontSize = 9, fontColor = {255,255,255,170}, textAlign = "center",
    }
    focusButton_ = UI.Button {
        text = "轻触聚光 +5", variant = "primary", width = 190, height = 56,
        textColor = {26,17,64,255}, backgroundGradient = goldGradient,
        onPointerDown = function() FocusLight() end,
    }

    lensLevel_ = UI.Label { text = "Lv.1", fontSize = 9, fontColor = {255,255,255,170} }
    lensEffect_ = UI.Label { text = "基础 1/秒", fontSize = 8.5, fontColor = {61,214,232,255} }
    lensButton_ = UI.Button {
        text = "升级 10", variant = "secondary", width = "100%", height = 50,
        backgroundGradient = blueGradient,
        onClick = function() BuyUpgrade("lens") end,
    }
    beaconLevel_ = UI.Label { text = "Lv.0", fontSize = 9, fontColor = {255,255,255,170} }
    beaconEffect_ = UI.Label { text = "产量 ×1.00", fontSize = 8.5, fontColor = {61,214,232,255} }
    beaconButton_ = UI.Button {
        text = "升级 60", variant = "secondary", width = "100%", height = 50,
        backgroundGradient = blueGradient,
        onClick = function() BuyUpgrade("beacon") end,
    }
    bellLevel_ = UI.Label { text = "Lv.0", fontSize = 9, fontColor = {255,255,255,170} }
    bellEffect_ = UI.Label { text = "离线 2.0小时", fontSize = 8.5, fontColor = {61,214,232,255} }
    bellButton_ = UI.Button {
        text = "升级 180", variant = "secondary", width = "100%", height = 50,
        backgroundGradient = blueGradient,
        onClick = function() BuyUpgrade("bell") end,
    }

    offlineTitle_ = UI.Label { text = "灯塔从未熄灭", fontSize = 16.5, fontWeight = "bold" }
    offlineText_ = UI.Label {
        text = "", width = "100%", whiteSpace = "normal", textAlign = "center",
        fontSize = 10.5, lineHeight = 1.5, fontColor = {255,255,255,170},
    }
    offlinePanel_ = UI.Panel {
        visible = false,
        position = "absolute", top = 0, right = 0, bottom = 0, left = 0,
        justifyContent = "center", alignItems = "center",
        backgroundColor = {8,6,26,190},
        children = {
            UI.Panel {
                width = "84%", maxWidth = 360, padding = 28, gap = 16, alignItems = "center",
                backgroundColor = {42,31,94,250},
                children = {
                    offlineTitle_, offlineText_,
                    UI.Button {
                        text = "收下星火", variant = "primary", width = "100%", height = 54,
                        textColor = {26,17,64,255}, backgroundGradient = goldGradient,
                        onClick = function()
                            offlinePanel_:Hide()
                            UpdateUI()
                        end,
                    },
                },
            },
        },
    }

    local upgradeRow = UI.Panel {
        flexDirection = "row", gap = 8, width = "100%",
        children = {
            MakeUpgradeCard("镜片", lensLevel_, lensEffect_, lensButton_),
            MakeUpgradeCard("航标", beaconLevel_, beaconEffect_, beaconButton_),
            MakeUpgradeCard("雾钟", bellLevel_, bellEffect_, bellButton_),
        },
    }

    uiRoot_ = UI.Panel {
        width = "100%", height = "100%", pointerEvents = "box-none",
        children = {
            UI.SafeAreaView {
                nativeMenuInset = true, width = "100%", height = "100%",
                pointerEvents = "box-none",
                children = {
                    UI.Panel {
                        position = "absolute", top = 12, left = 16, right = 16,
                        alignItems = "center", pointerEvents = "none",
                        children = { sparksLabel_, incomeLabel_, routeLabel_ },
                    },
                    UI.Panel {
                        position = "absolute", bottom = 286, left = 0, right = 0,
                        alignItems = "center", children = { focusButton_ },
                    },
                    UI.Panel {
                        position = "absolute", bottom = 16, left = 12, right = 12,
                        gap = 10,
                        children = {
                            UI.Panel {
                                padding = 10, gap = 6, backgroundColor = {42,31,94,230},
                                children = { routeHint_, routeProgress_ },
                            },
                            upgradeRow,
                        },
                    },
                },
            },
            offlinePanel_,
        },
    }
    UI.SetRoot(uiRoot_)
end

local function SpawnShip()
    ships_[#ships_ + 1] = {
        x = 30 + math.random() * 390,
        y = 115,
        progress = 0,
        speed = 0.08 + math.random() * 0.035,
        phase = math.random() * math.pi * 2,
    }
end

local function UpdateVisuals(dt)
    shipTimer_ = shipTimer_ + dt
    if shipTimer_ >= 1.7 then
        shipTimer_ = 0
        SpawnShip()
    end
    for i = #ships_, 1, -1 do
        local s = ships_[i]
        s.progress = s.progress + s.speed * dt
        local t = Clamp(s.progress, 0, 1)
        s.x = s.x + (DESIGN_W / 2 - s.x) * dt * 0.055
        s.y = 115 + t * 315 + math.sin(t * math.pi) * 45
        if s.progress >= 1 then
            particles_[#particles_ + 1] = {
                x = DESIGN_W / 2, y = 430,
                vx = -15 + math.random() * 30, vy = -30 - math.random() * 35,
                life = 0.7, maxLife = 0.7,
            }
            table.remove(ships_, i)
        end
    end
    for i = #particles_, 1, -1 do
        local p = particles_[i]
        p.life = p.life - dt
        p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
        if p.life <= 0 then table.remove(particles_, i) end
    end
end

local function UpdateGame(dt)
    elapsed_ = elapsed_ + dt
    focusCooldown_ = math.max(0, focusCooldown_ - dt)
    routePulse_ = math.max(0, routePulse_ - dt)
    lighthousePulse_ = math.max(0, lighthousePulse_ - dt)
    saveTimer_ = saveTimer_ + dt

    local earned = IncomePerSecond() * dt
    data_.sparks = data_.sparks + earned
    data_.total = data_.total + earned
    UpdateRoute(true)
    UpdateVisuals(dt)
    UpdateUI()
    if saveTimer_ >= 10 then SaveGame() end
end

local function DrawBackground(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, DESIGN_W, DESIGN_H)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, 0, 0, DESIGN_H,
        nvgRGBA(26,17,64,255), nvgRGBA(45,27,105,255)))
    nvgFill(ctx)

    for i = 1, 20 do
        local x = (i * 97) % DESIGN_W
        local y = 70 + (i * 47) % 420
        local alpha = 28 + 20 * math.sin(elapsed_ * 0.7 + i)
        nvgBeginPath(ctx)
        nvgCircle(ctx, x, y, 1.1)
        nvgFillColor(ctx, nvgRGBA(150,200,240, math.floor(alpha)))
        nvgFill(ctx)
    end

    for i = 0, 6 do
        local y = 155 + i * 58
        nvgBeginPath(ctx)
        for x = -20, DESIGN_W + 20, 16 do
            local wave = math.sin(x * 0.038 + elapsed_ * 0.35 + i) * 4
            if x == -20 then nvgMoveTo(ctx, x, y + wave) else nvgLineTo(ctx, x, y + wave) end
        end
        nvgStrokeColor(ctx, nvgRGBA(61,214,232,16))
        nvgStrokeWidth(ctx, 1.3)
        nvgStroke(ctx)
    end
end

local function DrawLight(ctx)
    local pulse = 1 + math.max(routePulse_, lighthousePulse_) * 0.12
    local beam = nvgLinearGradient(ctx, DESIGN_W / 2, 410, DESIGN_W / 2, 65,
        nvgRGBA(255,213,79,100), nvgRGBA(255,213,79,0))
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, DESIGN_W / 2 - 13, 410)
    nvgLineTo(ctx, DESIGN_W / 2 - 150 * pulse, 70)
    nvgLineTo(ctx, DESIGN_W / 2 + 150 * pulse, 70)
    nvgLineTo(ctx, DESIGN_W / 2 + 13, 410)
    nvgClosePath(ctx)
    nvgFillPaint(ctx, beam)
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, DESIGN_W / 2 - 34, 640)
    nvgLineTo(ctx, DESIGN_W / 2 - 19, 412)
    nvgLineTo(ctx, DESIGN_W / 2 + 19, 412)
    nvgLineTo(ctx, DESIGN_W / 2 + 34, 640)
    nvgClosePath(ctx)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, DESIGN_W / 2 - 34, 0, DESIGN_W / 2 + 34, 0,
        nvgRGBA(235,230,225,255), nvgRGBA(116,105,150,255)))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, DESIGN_W / 2 - 29, 392, 58, 40, 9)
    nvgFillColor(ctx, nvgRGBA(42,31,94,255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, DESIGN_W / 2, 411, 12 + lighthousePulse_ * 5)
    nvgFillColor(ctx, nvgRGBA(255,213,79,255))
    nvgFill(ctx)
end

local function DrawShips(ctx)
    for _, s in ipairs(ships_) do
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, s.x, s.y - 10)
        nvgLineTo(ctx, s.x + 8, s.y + 8)
        nvgLineTo(ctx, s.x, s.y + 5)
        nvgLineTo(ctx, s.x - 8, s.y + 8)
        nvgClosePath(ctx)
        nvgFillColor(ctx, nvgRGBA(220,237,245,235))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgRect(ctx, s.x - 1.5, s.y - 5, 3, 8)
        nvgFillColor(ctx, nvgRGBA(61,214,232,255))
        nvgFill(ctx)
    end
end

local function DrawParticles(ctx)
    for _, p in ipairs(particles_) do
        local alpha = Clamp(p.life / p.maxLife, 0, 1)
        nvgBeginPath(ctx)
        nvgCircle(ctx, p.x, p.y, 2 + alpha * 2)
        nvgFillColor(ctx, nvgRGBA(255,213,79, math.floor(230 * alpha)))
        nvgFill(ctx)
    end
end

function HandleNanoVGRender()
    if not vg_ then return end
    RecalcLayout()
    nvgBeginFrame(vg_, logicalW_, logicalH_, dpr_)
    nvgScale(vg_, drawScale_, drawScale_)
    nvgTranslate(vg_, offsetX_, offsetY_)
    DrawBackground(vg_)
    DrawLight(vg_)
    DrawShips(vg_)
    DrawParticles(vg_)
    if routePulse_ > 0 then
        nvgBeginPath(vg_)
        nvgRect(vg_, 0, 0, DESIGN_W, DESIGN_H)
        nvgFillColor(vg_, nvgRGBA(255,213,79, math.floor(45 * routePulse_)))
        nvgFill(vg_)
    end
    nvgEndFrame(vg_)
end

function Start()
    math.randomseed(os.time())
    GetGraphics().windowTitle = "雾海灯塔：长明"
    GetInput().mouseMode = MM_ABSOLUTE
    GetInput().mouseVisible = true
    RecalcLayout()
    LoadGame()

    vg_ = nvgCreate(1)
    if not vg_ then
        print("ERROR: Failed to create NanoVG context")
        return
    end
    nvgSetRenderOrder(vg_, 10)

    UI.Init({
        theme = AstroonTheme(),
        scale = UI.Scale.DESIGN_RESOLUTION(DESIGN_W, DESIGN_H),
    })
    CreateUI()
    UpdateUI()

    if offlineReward_ > 0 then
        offlineTitle_:SetText("灯塔从未熄灭")
        offlineText_:SetText(string.format(
            "离开 %d 小时 %d 分钟\n自动引航获得 %s 星火",
            math.floor(offlineSeconds_ / 3600),
            math.floor((offlineSeconds_ % 3600) / 60),
            FormatNumber(offlineReward_)
        ))
        offlinePanel_:Show()
    end

    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent(vg_, "NanoVGRender", "HandleNanoVGRender")
    SubscribeToEvent("ScreenMode", "HandleScreenMode")
    print("=== 雾海灯塔：长明 started ===")
end

function Stop()
    SaveGame()
    UI.Shutdown()
    if vg_ then nvgDelete(vg_); vg_ = nil end
end

function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()
    UpdateGame(dt)
end

function HandleScreenMode()
    RecalcLayout()
end
