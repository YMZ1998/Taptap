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
            secondary = {35, 160, 183, 255},
            secondaryHover = {55, 187, 207, 255},
            secondaryPressed = {22, 119, 151, 255},
            background = {5, 18, 32, 255},
            surface = {13, 35, 55, 248},
            surfaceHover = {20, 53, 78, 255},
            text = {255, 255, 255, 255},
            textSecondary = {194, 218, 225, 210},
            textDisabled = {255, 255, 255, 64},
            disabled = {28, 54, 70, 255},
            disabledText = {255, 255, 255, 85},
            border = {107, 205, 210, 48},
            success = {46, 204, 113, 255},
            warning = {255, 217, 61, 255},
            error = {255, 71, 87, 255},
            info = {61, 214, 232, 255},
            overlay = {0, 0, 0, 180},
        },
        radius = { sm = 6, md = 10, lg = 16, xl = 22, full = 9999 },
        componentDefaults = { borderRadius = 12 },
        components = {
            Button = {
                borderRadius = 9999,
                height = 44,
                fontSize = 10.5,
                fontWeight = "bold",
                glowShadow = {
                    alpha = { default = 70, hover = 115 },
                    blur = { default = 12, hover = 18 },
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
                    from = {75,226,215,255},
                    to = {35,160,183,255},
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

local function MakeUpgradeCard(title, symbol, accent, levelLabel, effectLabel, button)
    return UI.Panel {
        flexGrow = 1, flexBasis = 0, flexShrink = 1,
        padding = 9, gap = 5, alignItems = "center",
        backgroundColor = {10,30,48,245},
        borderWidth = 1, borderColor = accent, borderRadius = 15,
        children = {
            UI.Panel {
                width = 38, height = 38,
                justifyContent = "center", alignItems = "center",
                backgroundColor = {accent[1], accent[2], accent[3], 42},
                borderWidth = 1, borderColor = accent, borderRadius = 19,
                children = {
                    UI.Label {
                        text = symbol, fontSize = 16, fontWeight = "bold",
                        fontColor = accent,
                    },
                },
            },
            UI.Label { text = title, fontSize = 11.5, fontWeight = "bold" },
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
        from = {35,160,183,255},
        to = {22,119,151,255},
    }

    sparksLabel_ = UI.Label {
        text = "0 星火", fontSize = 25, fontWeight = "bold",
        textShadow = { offsetX = 0, offsetY = 2, blur = 7, color = {255,213,79,90} },
    }
    incomeLabel_ = UI.Label { text = "每秒 +1", fontSize = 11, fontColor = {75,226,215,255} }
    routeLabel_ = UI.Label { text = "近岸航线 ×1", fontSize = 10.5, fontColor = {194,218,225,255} }
    routeProgress_ = UI.ProgressBar { value = 0, max = 1, width = "100%", showLabel = false }
    routeHint_ = UI.Label {
        text = "下一航线：蓝礁航线", width = "100%",
        fontSize = 9, fontColor = {255,255,255,170}, textAlign = "center",
    }
    focusButton_ = UI.Button {
        text = "轻触聚光 +5", variant = "primary", width = "100%", height = 58,
        fontSize = 13.5,
        textColor = {26,24,16,255}, backgroundGradient = goldGradient,
        onPointerDown = function() FocusLight() end,
    }

    lensLevel_ = UI.Label { text = "Lv.1", fontSize = 9, fontColor = {194,218,225,220} }
    lensEffect_ = UI.Label { text = "基础 1/秒", fontSize = 8.5, fontColor = {75,226,215,255} }
    lensButton_ = UI.Button {
        text = "升级 10", variant = "secondary", width = "100%", height = 50,
        backgroundGradient = blueGradient,
        onClick = function() BuyUpgrade("lens") end,
    }
    beaconLevel_ = UI.Label { text = "Lv.0", fontSize = 9, fontColor = {194,218,225,220} }
    beaconEffect_ = UI.Label { text = "产量 ×1.00", fontSize = 8.5, fontColor = {75,226,215,255} }
    beaconButton_ = UI.Button {
        text = "升级 60", variant = "secondary", width = "100%", height = 50,
        backgroundGradient = blueGradient,
        onClick = function() BuyUpgrade("beacon") end,
    }
    bellLevel_ = UI.Label { text = "Lv.0", fontSize = 9, fontColor = {194,218,225,220} }
    bellEffect_ = UI.Label { text = "离线 2.0小时", fontSize = 8.5, fontColor = {75,226,215,255} }
    bellButton_ = UI.Button {
        text = "升级 180", variant = "secondary", width = "100%", height = 50,
        backgroundGradient = blueGradient,
        onClick = function() BuyUpgrade("bell") end,
    }

    offlineTitle_ = UI.Label { text = "灯塔从未熄灭", fontSize = 16.5, fontWeight = "bold" }
    offlineText_ = UI.Label {
        text = "", width = "100%", whiteSpace = "normal", textAlign = "center",
        fontSize = 10.5, lineHeight = 1.5, fontColor = {194,218,225,220},
    }
    offlinePanel_ = UI.Panel {
        visible = false,
        position = "absolute", top = 0, right = 0, bottom = 0, left = 0,
        justifyContent = "center", alignItems = "center",
        backgroundColor = {2,10,18,210},
        children = {
            UI.Panel {
                width = "84%", maxWidth = 360, padding = 28, gap = 16, alignItems = "center",
                backgroundColor = {13,35,55,252},
                borderWidth = 2, borderColor = {255,213,79,150}, borderRadius = 20,
                children = {
                    offlineTitle_, offlineText_,
                    UI.Button {
                        text = "收下星火", variant = "primary", width = "100%", height = 54,
                        textColor = {26,24,16,255}, backgroundGradient = goldGradient,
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
            MakeUpgradeCard("镜片", "镜", {75,226,215,210},
                lensLevel_, lensEffect_, lensButton_),
            MakeUpgradeCard("航标", "标", {92,168,255,210},
                beaconLevel_, beaconEffect_, beaconButton_),
            MakeUpgradeCard("雾钟", "钟", {255,213,79,210},
                bellLevel_, bellEffect_, bellButton_),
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
                        padding = 12, gap = 3,
                        alignItems = "center", pointerEvents = "none",
                        backgroundColor = {7,25,42,225},
                        borderWidth = 1, borderColor = {75,226,215,100}, borderRadius = 18,
                        children = {
                            UI.Label {
                                text = "灯塔星火", fontSize = 9, letterSpacing = 1.5,
                                fontColor = {194,218,225,190},
                            },
                            sparksLabel_,
                            UI.Panel {
                                flexDirection = "row", gap = 16, alignItems = "center",
                                children = { incomeLabel_, routeLabel_ },
                            },
                        },
                    },
                    UI.Panel {
                        position = "absolute", top = 116, left = 42, right = 42,
                        padding = 12, gap = 7, alignItems = "center",
                        backgroundColor = {7,25,42,218},
                        borderWidth = 1, borderColor = {255,213,79,110}, borderRadius = 18,
                        children = {
                            UI.Label {
                                text = "守护航线 · 点亮迷雾",
                                fontSize = 9.5, fontColor = {255,232,154,225},
                            },
                            focusButton_,
                        },
                    },
                    UI.Panel {
                        position = "absolute", bottom = 12, left = 12, right = 12,
                        gap = 10,
                        children = {
                            UI.Panel {
                                padding = 10, gap = 6, backgroundColor = {7,25,42,230},
                                borderWidth = 1, borderColor = {75,226,215,80}, borderRadius = 14,
                                children = {
                                    UI.Label {
                                        text = "航线进度", width = "100%", textAlign = "center",
                                        fontSize = 9, fontWeight = "bold",
                                        fontColor = {75,226,215,255},
                                    },
                                    routeHint_, routeProgress_,
                                },
                            },
                            UI.Label {
                                text = "设施升级", width = "100%", textAlign = "center",
                                fontSize = 9.5, fontWeight = "bold",
                                fontColor = {194,218,225,220},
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
        variant = math.random(1, 3),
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
        nvgRGBA(4,16,30,255), nvgRGBA(11,54,70,255)))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgCircle(ctx, 352, 115, 46)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, 342, 105, 3, 50,
        nvgRGBA(255,245,204,210), nvgRGBA(138,195,205,0)))
    nvgFill(ctx)

    for i = 1, 20 do
        local x = (i * 97) % DESIGN_W
        local y = 70 + (i * 47) % 420
        local alpha = 28 + 20 * math.sin(elapsed_ * 0.7 + i)
        nvgBeginPath(ctx)
        nvgCircle(ctx, x, y, 0.8 + (i % 3) * 0.35)
        nvgFillColor(ctx, nvgRGBA(177,226,235, math.floor(alpha)))
        nvgFill(ctx)
    end

    for i = 0, 6 do
        local y = 155 + i * 58
        nvgBeginPath(ctx)
        for x = -20, DESIGN_W + 20, 16 do
            local wave = math.sin(x * 0.038 + elapsed_ * 0.35 + i) * 4
            if x == -20 then nvgMoveTo(ctx, x, y + wave) else nvgLineTo(ctx, x, y + wave) end
        end
        nvgStrokeColor(ctx, nvgRGBA(75,226,215,14 + i * 3))
        nvgStrokeWidth(ctx, 1.3)
        nvgStroke(ctx)
    end

    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 520, DESIGN_W, 280)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, 520, 0, 800,
        nvgRGBA(5,38,55,40), nvgRGBA(2,17,28,180)))
    nvgFill(ctx)
end

local function DrawLight(ctx)
    local pulse = 1 + math.max(routePulse_, lighthousePulse_) * 0.12
    local beamTopX = DESIGN_W / 2 + math.sin(elapsed_ * 0.42) * 92
    local beam = nvgLinearGradient(ctx, DESIGN_W / 2, 410, DESIGN_W / 2, 65,
        nvgRGBA(255,213,79,110), nvgRGBA(255,238,170,0))
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, DESIGN_W / 2 - 13, 410)
    nvgLineTo(ctx, beamTopX - 115 * pulse, 70)
    nvgLineTo(ctx, beamTopX + 115 * pulse, 70)
    nvgLineTo(ctx, DESIGN_W / 2 + 13, 410)
    nvgClosePath(ctx)
    nvgFillPaint(ctx, beam)
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgEllipse(ctx, DESIGN_W / 2, 648, 72, 18)
    nvgFillColor(ctx, nvgRGBA(3,17,27,230))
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

    for i = 0, 3 do
        local y = 470 + i * 43
        local halfTop = 16 + (y - 412) * 0.065
        local halfBottom = halfTop + 3
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, DESIGN_W / 2 - halfTop, y)
        nvgLineTo(ctx, DESIGN_W / 2 + halfTop, y)
        nvgLineTo(ctx, DESIGN_W / 2 + halfBottom, y + 17)
        nvgLineTo(ctx, DESIGN_W / 2 - halfBottom, y + 17)
        nvgClosePath(ctx)
        nvgFillColor(ctx, nvgRGBA(28,86,101,125))
        nvgFill(ctx)
    end

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, DESIGN_W / 2 - 29, 392, 58, 40, 9)
    nvgFillColor(ctx, nvgRGBA(10,36,54,255))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2)
    nvgStrokeColor(ctx, nvgRGBA(75,226,215,150))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, DESIGN_W / 2 - 36, 394)
    nvgLineTo(ctx, DESIGN_W / 2, 372)
    nvgLineTo(ctx, DESIGN_W / 2 + 36, 394)
    nvgClosePath(ctx)
    nvgFillColor(ctx, nvgRGBA(5,24,39,255))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgCircle(ctx, DESIGN_W / 2, 411, 26 + lighthousePulse_ * 9)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, DESIGN_W / 2, 411, 2,
        26 + lighthousePulse_ * 9,
        nvgRGBA(255,238,170,150), nvgRGBA(255,213,79,0)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, DESIGN_W / 2, 411, 10 + lighthousePulse_ * 4)
    nvgFillColor(ctx, nvgRGBA(255,222,96,255))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, DESIGN_W / 2 - 38, 436)
    nvgLineTo(ctx, DESIGN_W / 2 + 38, 436)
    nvgStrokeWidth(ctx, 3)
    nvgStrokeColor(ctx, nvgRGBA(194,218,225,210))
    nvgStroke(ctx)
end

local function DrawSeaProps(ctx)
    local buoys = {
        {82, 318, {255,91,112}},
        {365, 344, {75,226,215}},
    }
    for index, buoy in ipairs(buoys) do
        local bob = math.sin(elapsed_ * 1.8 + index * 2.4) * 2
        local x, y, color = buoy[1], buoy[2] + bob, buoy[3]
        nvgBeginPath(ctx)
        nvgCircle(ctx, x, y, 15)
        nvgFillPaint(ctx, nvgRadialGradient(ctx, x, y, 2, 15,
            nvgRGBA(color[1],color[2],color[3],55),
            nvgRGBA(color[1],color[2],color[3],0)))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, x - 6, y + 7)
        nvgLineTo(ctx, x, y - 5)
        nvgLineTo(ctx, x + 6, y + 7)
        nvgClosePath(ctx)
        nvgFillColor(ctx, nvgRGBA(color[1],color[2],color[3],240))
        nvgFill(ctx)
        nvgStrokeWidth(ctx, 1.5)
        nvgStrokeColor(ctx, nvgRGBA(4,16,30,255))
        nvgStroke(ctx)
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, x, y - 5)
        nvgLineTo(ctx, x, y - 12)
        nvgStrokeWidth(ctx, 1.5)
        nvgStrokeColor(ctx, nvgRGBA(194,218,225,230))
        nvgStroke(ctx)
        nvgBeginPath(ctx)
        nvgCircle(ctx, x, y - 13, 2.5)
        nvgFillColor(ctx, nvgRGBA(255,229,128,245))
        nvgFill(ctx)
    end

    nvgBeginPath(ctx)
    nvgEllipse(ctx, 50, 548, 42, 13)
    nvgEllipse(ctx, 406, 575, 48, 14)
    nvgFillColor(ctx, nvgRGBA(3,19,29,205))
    nvgFill(ctx)
end

local function DrawShips(ctx)
    for _, s in ipairs(ships_) do
        local x = s.x
        local y = s.y + math.sin(elapsed_ * 3 + s.phase) * 1.8

        nvgBeginPath(ctx)
        nvgMoveTo(ctx, x - 10, y + 9)
        nvgLineTo(ctx, x - 4, y + 15)
        nvgMoveTo(ctx, x + 10, y + 9)
        nvgLineTo(ctx, x + 4, y + 15)
        nvgStrokeWidth(ctx, 1.5)
        nvgStrokeColor(ctx, nvgRGBA(75,226,215,70))
        nvgStroke(ctx)

        nvgBeginPath(ctx)
        nvgMoveTo(ctx, x - 11, y + 5)
        nvgLineTo(ctx, x + 11, y + 5)
        nvgLineTo(ctx, x + 7, y + 11)
        nvgLineTo(ctx, x - 7, y + 11)
        nvgClosePath(ctx)
        local hullColor = s.variant == 1 and nvgRGBA(224,237,236,245)
            or (s.variant == 2 and nvgRGBA(255,176,82,245)
            or nvgRGBA(92,168,255,245))
        nvgFillColor(ctx, hullColor)
        nvgFill(ctx)
        nvgStrokeWidth(ctx, 1.8)
        nvgStrokeColor(ctx, nvgRGBA(4,16,30,255))
        nvgStroke(ctx)

        if s.variant == 1 then
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, x, y + 4)
            nvgLineTo(ctx, x, y - 12)
            nvgStrokeWidth(ctx, 1.8)
            nvgStrokeColor(ctx, nvgRGBA(194,218,225,255))
            nvgStroke(ctx)
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, x + 1, y - 11)
            nvgLineTo(ctx, x + 9, y + 2)
            nvgLineTo(ctx, x + 1, y + 2)
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(255,244,203,245))
            nvgFill(ctx)
        elseif s.variant == 2 then
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, x - 7, y - 3, 14, 8, 2)
            nvgFillColor(ctx, nvgRGBA(235,230,210,245))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgRect(ctx, x - 5, y - 1, 3, 3)
            nvgRect(ctx, x + 2, y - 1, 3, 3)
            nvgFillColor(ctx, nvgRGBA(35,160,183,255))
            nvgFill(ctx)
        else
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, x - 5, y - 4, 10, 9, 2)
            nvgFillColor(ctx, nvgRGBA(224,237,236,245))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, x, y - 4)
            nvgLineTo(ctx, x, y - 11)
            nvgLineTo(ctx, x + 5, y - 7)
            nvgStrokeWidth(ctx, 1.5)
            nvgStrokeColor(ctx, nvgRGBA(255,213,79,255))
            nvgStroke(ctx)
        end

        nvgBeginPath(ctx)
        nvgCircle(ctx, x - 5, y + 7, 1.2)
        nvgCircle(ctx, x + 5, y + 7, 1.2)
        nvgFillColor(ctx, nvgRGBA(255,242,180,255))
        nvgFill(ctx)
    end
end

local function DrawParticles(ctx)
    for _, p in ipairs(particles_) do
        local alpha = Clamp(p.life / p.maxLife, 0, 1)
        nvgBeginPath(ctx)
        nvgCircle(ctx, p.x, p.y, 6 + alpha * 3)
        nvgFillPaint(ctx, nvgRadialGradient(ctx, p.x, p.y, 1, 8,
            nvgRGBA(255,232,142,math.floor(120 * alpha)),
            nvgRGBA(255,213,79,0)))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, p.x, p.y - 4)
        nvgLineTo(ctx, p.x + 3, p.y)
        nvgLineTo(ctx, p.x, p.y + 4)
        nvgLineTo(ctx, p.x - 3, p.y)
        nvgClosePath(ctx)
        nvgFillColor(ctx, nvgRGBA(255,232,142, math.floor(245 * alpha)))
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
    DrawSeaProps(vg_)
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
