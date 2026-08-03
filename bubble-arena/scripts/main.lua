-- 爆泡竞技场
-- TapTap Maker 单机泡泡爆破竞技 MVP，基于 templates/scaffold-2d.lua。

local UI = require("urhox-libs/UI")

local DESIGN_W, DESIGN_H = 450, 800
local COLS, ROWS = 11, 13
local CELL = 34
local BOARD_X = (DESIGN_W - COLS * CELL) * 0.5
local BOARD_Y = 96
local ROUND_TIME = 180
local TOTAL_WAVES = 3

local EMPTY, WALL, CRATE = 0, 1, 2

local vg_ = nil
local uiRoot_ = nil
local scoreLabel_ = nil
local timerLabel_ = nil
local statsLabel_ = nil
local comboLabel_ = nil
local noticeLabel_ = nil
local resultPanel_ = nil
local resultTitle_ = nil
local resultText_ = nil

local dpr_, logicalW_, logicalH_ = 1.0, DESIGN_W * 1.0, DESIGN_H * 1.0
local drawScale_, offsetX_, offsetY_ = 1.0, 0.0, 0.0
local elapsed_ = 0.0
local roundTimer_ = ROUND_TIME * 1.0
local score_ = 0
local combo_ = 0
local maxCombo_ = 0
local comboTimer_ = 0.0
local wave_ = 1
local waveDelay_ = 0.0
local graceTimer_ = 0.0
local noticeTimer_ = 0.0
local gameState_ = "playing"
local map_ = {}
local player_ = nil
local bots_ = {}
local bombs_ = {}
local flames_ = {}
local pickups_ = {}
local particles_ = {}
local heldMove_ = { up = false, down = false, left = false, right = false }

local DIRECTIONS = {
    { dc = 0, dr = -1, name = "up" },
    { dc = 0, dr = 1, name = "down" },
    { dc = -1, dr = 0, name = "left" },
    { dc = 1, dr = 0, name = "right" },
}

local function Clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

local function CellKey(col, row)
    return tostring(col) .. ":" .. tostring(row)
end

local function BrawlForgeTheme()
    return UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/NotoSansSC-Black.ttf",
                bold = "Fonts/NotoSansSC-Black.ttf",
            }},
        },
        colors = {
            primary = {32, 205, 255, 255},
            primaryHover = {93, 224, 255, 255},
            primaryPressed = {11, 145, 214, 255},
            secondary = {125, 73, 255, 255},
            secondaryHover = {158, 112, 255, 255},
            secondaryPressed = {91, 45, 219, 255},
            background = {8, 20, 48, 255},
            surface = {17, 43, 85, 248},
            surfaceHover = {28, 65, 123, 255},
            text = {255, 255, 255, 255},
            textSecondary = {213, 226, 255, 255},
            textDisabled = {157, 166, 198, 255},
            disabled = {57, 71, 107, 255},
            disabledText = {139, 150, 184, 255},
            border = {5, 13, 31, 255},
            borderFocus = {111, 231, 255, 255},
            success = {67, 213, 44, 255},
            warning = {255, 198, 26, 255},
            error = {245, 50, 45, 255},
            info = {70, 199, 255, 255},
            overlay = {7, 16, 28, 187},
        },
        radius = { none = 0, sm = 5, md = 8, lg = 12, xl = 16, full = 9999 },
        componentDefaults = {
            borderRadius = 8,
            fontWeight = "bold",
        },
        components = {
            Button = {
                borderWidth = 2,
                borderRadius = 10,
                borderColor = {5, 13, 31, 255},
                height = 54,
                fontSize = 15,
                fontWeight = "bold",
                boxShadow = {
                    { x = 0, y = 5, blur = 0, color = {3, 9, 24, 180} },
                    { x = 0, y = 7, blur = 14, color = {0, 0, 0, 80} },
                },
            },
            Card = {
                borderWidth = 2,
                borderRadius = 16,
                borderColor = {111, 231, 255, 180},
                backgroundColor = {17, 43, 85, 252},
                boxShadow = {{ x = 0, y = 12, blur = 28, color = {0, 0, 0, 135} }},
            },
        },
    })
end

local function RecalcLayout()
    local graphics = GetGraphics()
    local physicalW, physicalH = graphics:GetWidth(), graphics:GetHeight()
    dpr_ = graphics:GetDPR()
    logicalW_, logicalH_ = physicalW / dpr_, physicalH / dpr_
    drawScale_ = math.min(logicalW_ / DESIGN_W, logicalH_ / DESIGN_H)
    local screenW = logicalW_ / drawScale_
    local screenH = logicalH_ / drawScale_
    offsetX_ = (screenW - DESIGN_W) * 0.5
    offsetY_ = (screenH - DESIGN_H) * 0.5
end

local function IsInside(col, row)
    return col >= 1 and col <= COLS and row >= 1 and row <= ROWS
end

local function FindBombAt(col, row)
    for index, bomb in ipairs(bombs_) do
        if bomb.col == col and bomb.row == row then
            return bomb, index
        end
    end
    return nil, nil
end

local function FindPickupAt(col, row)
    for index, pickup in ipairs(pickups_) do
        if pickup.col == col and pickup.row == row then
            return pickup, index
        end
    end
    return nil, nil
end

local function IsBlocked(col, row)
    if not IsInside(col, row) then return true end
    if map_[row][col] ~= EMPTY then return true end
    local bomb = FindBombAt(col, row)
    return bomb ~= nil
end

local function CountAliveBots()
    local count = 0
    for _, bot in ipairs(bots_) do
        if bot.alive then count = count + 1 end
    end
    return count
end

local function SpawnParticles(col, row, color, count)
    local centerX = BOARD_X + (col - 0.5) * CELL
    local centerY = BOARD_Y + (row - 0.5) * CELL
    for _ = 1, count do
        local angle = math.random() * math.pi * 2
        local speed = 30 + math.random() * 80
        particles_[#particles_ + 1] = {
            x = centerX,
            y = centerY,
            vx = math.cos(angle) * speed,
            vy = math.sin(angle) * speed,
            life = 0.45 + math.random() * 0.35,
            maxLife = 0.8,
            color = color,
        }
    end
end

local function ShowNotice(text, duration)
    noticeTimer_ = duration or 1.5
    if noticeLabel_ then
        noticeLabel_:SetText(text)
        noticeLabel_:Show()
    end
end

local function AddScore(baseScore)
    if comboTimer_ > 0 then
        combo_ = combo_ + 1
    else
        combo_ = 1
    end
    comboTimer_ = 3.5
    maxCombo_ = math.max(maxCombo_, combo_)
    local multiplier = math.min(4, 1 + math.floor((combo_ - 1) / 3))
    score_ = score_ + baseScore * multiplier
end

local function UpdateHUD()
    if not scoreLabel_ then return end
    scoreLabel_:SetText("得分 " .. tostring(score_))
    timerLabel_:SetText(string.format("%02d:%02d",
        math.floor(math.max(0, roundTimer_) / 60),
        math.floor(math.max(0, roundTimer_) % 60)))
    if player_ then
        statsLabel_:SetText(string.format(
            "生命 %d   波次 %d/%d   水泡 %d/%d   威力 %d   对手 %d%s",
            player_.lives, wave_, TOTAL_WAVES, player_.bombsActive, player_.bombMax,
            player_.range, CountAliveBots(), player_.shield > 0 and "   护盾" or ""))
    end
    if comboLabel_ then
        if combo_ >= 2 and comboTimer_ > 0 then
            local multiplier = math.min(4, 1 + math.floor((combo_ - 1) / 3))
            comboLabel_:SetText(string.format("连击 %d  ×%d", combo_, multiplier))
        else
            comboLabel_:SetText("第 " .. tostring(wave_) .. " 波")
        end
    end
end

local function ShowResult(title, message)
    gameState_ = "ended"
    resultTitle_:SetText(title)
    resultText_:SetText(message)
    resultPanel_:Show()
    heldMove_.up, heldMove_.down = false, false
    heldMove_.left, heldMove_.right = false, false
end

local function SafeCells()
    local safe = {}
    local starts = {
        {2, 2, 1, 0, 0, 1},
        {COLS - 1, 2, -1, 0, 0, 1},
        {2, ROWS - 1, 1, 0, 0, -1},
        {COLS - 1, ROWS - 1, -1, 0, 0, -1},
    }
    for _, start in ipairs(starts) do
        safe[CellKey(start[1], start[2])] = true
        safe[CellKey(start[1] + start[3], start[2] + start[4])] = true
        safe[CellKey(start[1] + start[5], start[2] + start[6])] = true
    end
    return safe
end

local function BuildMap()
    map_ = {}
    local safe = SafeCells()
    for row = 1, ROWS do
        map_[row] = {}
        for col = 1, COLS do
            local border = row == 1 or row == ROWS or col == 1 or col == COLS
            local pillar = col % 2 == 1 and row % 2 == 1
            if border or pillar then
                map_[row][col] = WALL
            elseif not safe[CellKey(col, row)] and math.random() < 0.58 then
                map_[row][col] = CRATE
            else
                map_[row][col] = EMPTY
            end
        end
    end
end

local function NewCharacter(col, row, color, isPlayer)
    return {
        col = col,
        row = row,
        spawnCol = col,
        spawnRow = row,
        alive = true,
        color = color,
        isPlayer = isPlayer == true,
        bombMax = isPlayer and 2 or 1,
        bombsActive = 0,
        range = isPlayer and 2 or 2,
        speed = isPlayer and 1 or 1,
        lives = isPlayer and 3 or 1,
        shield = 0,
        invulnerable = isPlayer and 2.2 or 0.0,
        moveTimer = 0.0,
        thinkTimer = 0.15 + math.random() * 0.18,
        bombCooldown = isPlayer and 0.0 or 1.0,
        escapeTimer = 0.0,
        lastBombCol = col,
        lastBombRow = row,
    }
end

local function SpawnWave(wave)
    local spawns = {
        {COLS - 1, 2, {245, 50, 45, 255}},
        {2, ROWS - 1, {214, 53, 255, 255}},
        {COLS - 1, ROWS - 1, {67, 213, 44, 255}},
    }
    bots_ = {}
    for index = 1, math.min(wave, #spawns) do
        local spawn = spawns[index]
        local bot = NewCharacter(spawn[1], spawn[2], spawn[3], false)
        bot.range = math.min(3, 1 + wave)
        bot.speed = wave >= 3 and 2 or 1
        bot.thinkTimer = 0.35 + index * 0.08
        bot.bombCooldown = 1.1 + index * 0.18
        bots_[#bots_ + 1] = bot
    end
    graceTimer_ = 1.8
    ShowNotice("第 " .. tostring(wave) .. " 波 · 准备！", 1.8)
    UpdateHUD()
end

function StartNewRound()
    roundTimer_ = ROUND_TIME * 1.0
    score_ = 0
    combo_, maxCombo_, comboTimer_ = 0, 0, 0.0
    wave_, waveDelay_, graceTimer_ = 1, 0.0, 2.2
    gameState_ = "playing"
    bombs_, flames_, pickups_, particles_ = {}, {}, {}, {}
    heldMove_ = { up = false, down = false, left = false, right = false }
    BuildMap()
    player_ = NewCharacter(2, 2, {52, 185, 255, 255}, true)
    SpawnWave(wave_)
    if resultPanel_ then resultPanel_:Hide() end
    UpdateHUD()
end

local function CollectPickup(entity)
    local pickup, index = FindPickupAt(entity.col, entity.row)
    if not pickup then return end
    if pickup.kind == "capacity" then
        entity.bombMax = math.min(5, entity.bombMax + 1)
    elseif pickup.kind == "range" then
        entity.range = math.min(6, entity.range + 1)
    elseif pickup.kind == "speed" then
        entity.speed = math.min(5, entity.speed + 1)
    else
        entity.shield = 1
    end
    table.remove(pickups_, index)
    if entity.isPlayer then
        AddScore(100)
        SpawnParticles(entity.col, entity.row, {255, 198, 26, 255}, 12)
        if pickup.kind == "shield" then ShowNotice("获得护盾！", 1.2) end
        UpdateHUD()
    end
end

local function TryMove(entity, dc, dr)
    if not entity or not entity.alive then return false end
    local targetCol, targetRow = entity.col + dc, entity.row + dr
    if IsBlocked(targetCol, targetRow) then return false end
    entity.col, entity.row = targetCol, targetRow
    CollectPickup(entity)
    return true
end

local function TryPlayerMove(dc, dr)
    if gameState_ ~= "playing" then return false end
    local moved = TryMove(player_, dc, dr)
    if moved then
        player_.moveTimer = math.max(0.06, 0.135 - (player_.speed - 1) * 0.016)
    end
    return moved
end

local function PlaceBomb(entity)
    if gameState_ ~= "playing" or not entity or not entity.alive then return false end
    if not entity.isPlayer and graceTimer_ > 0 then return false end
    if entity.bombsActive >= entity.bombMax then return false end
    if FindBombAt(entity.col, entity.row) then return false end
    bombs_[#bombs_ + 1] = {
        col = entity.col,
        row = entity.row,
        fuse = entity.isPlayer and 2.1 or 2.4,
        range = entity.range,
        owner = entity,
        pulse = math.random() * math.pi * 2,
    }
    entity.bombsActive = entity.bombsActive + 1
    entity.escapeTimer = entity.isPlayer and 0.0 or 1.7
    entity.lastBombCol, entity.lastBombRow = entity.col, entity.row
    if entity.isPlayer then UpdateHUD() end
    return true
end

local function AddFlame(col, row)
    for _, flame in ipairs(flames_) do
        if flame.col == col and flame.row == row then
            flame.time = 0.58
            return
        end
    end
    flames_[#flames_ + 1] = { col = col, row = row, time = 0.58 }
end

local function MaybeDropPickup(col, row)
    if math.random() >= 0.46 then return end
    local roll = math.random()
    local kind = roll < 0.27 and "capacity"
        or (roll < 0.54 and "range"
        or (roll < 0.80 and "speed" or "shield"))
    pickups_[#pickups_ + 1] = { col = col, row = row, kind = kind, pulse = 0.0 }
end

local function DestroyCrate(col, row, owner)
    map_[row][col] = EMPTY
    MaybeDropPickup(col, row)
    SpawnParticles(col, row, {255, 146, 3, 255}, 10)
    if owner and owner.isPlayer then
        AddScore(50)
    end
end

local function TriggerBombAt(col, row)
    local bomb = FindBombAt(col, row)
    if bomb then bomb.fuse = 0 end
end

local function ExplodeBomb(index)
    local bomb = bombs_[index]
    if not bomb then return end
    table.remove(bombs_, index)
    if bomb.owner then
        bomb.owner.bombsActive = math.max(0, bomb.owner.bombsActive - 1)
    end
    AddFlame(bomb.col, bomb.row)
    SpawnParticles(bomb.col, bomb.row, {111, 231, 255, 255}, 18)

    for _, direction in ipairs(DIRECTIONS) do
        for distance = 1, bomb.range do
            local col = bomb.col + direction.dc * distance
            local row = bomb.row + direction.dr * distance
            if not IsInside(col, row) or map_[row][col] == WALL then break end
            AddFlame(col, row)
            TriggerBombAt(col, row)
            if map_[row][col] == CRATE then
                DestroyCrate(col, row, bomb.owner)
                break
            end
        end
    end
    UpdateHUD()
end

local function IsFlameAt(col, row)
    for _, flame in ipairs(flames_) do
        if flame.col == col and flame.row == row then return true end
    end
    return false
end

local function BlastReaches(originCol, originRow, range, col, row)
    if originCol ~= col and originRow ~= row then return false end
    local dc = col == originCol and 0 or (col > originCol and 1 or -1)
    local dr = row == originRow and 0 or (row > originRow and 1 or -1)
    local distance = math.abs(col - originCol) + math.abs(row - originRow)
    if distance > range then return false end
    for step = 1, distance do
        local checkCol = originCol + dc * step
        local checkRow = originRow + dr * step
        if not IsInside(checkCol, checkRow) or map_[checkRow][checkCol] == WALL then
            return false
        end
        if map_[checkRow][checkCol] == CRATE then
            return false
        end
    end
    return true
end

local function IsDangerous(col, row, horizon)
    if IsFlameAt(col, row) then return true end
    horizon = horizon or 1.35
    for _, bomb in ipairs(bombs_) do
        if bomb.fuse <= horizon and BlastReaches(bomb.col, bomb.row, bomb.range, col, row) then
            return true
        end
    end
    return false
end

local function FindSafeRespawn()
    local bestCol, bestRow, bestDistance = 2, 2, math.huge
    for row = 2, ROWS - 1 do
        for col = 2, COLS - 1 do
            local distance = math.abs(col - 2) + math.abs(row - 2)
            if distance < bestDistance and not IsBlocked(col, row)
                and not IsDangerous(col, row, 2.5) then
                bestCol, bestRow, bestDistance = col, row, distance
            end
        end
    end
    return bestCol, bestRow
end

local function CompleteWave()
    if wave_ >= TOTAL_WAVES then
        score_ = score_ + 1000
        ShowResult("三波通关！", string.format(
            "竞技场已清空\n得分 %d\n最高连击 %d", score_, maxCombo_))
    else
        score_ = score_ + wave_ * 400
        roundTimer_ = math.min(ROUND_TIME, roundTimer_ + 15)
        wave_ = wave_ + 1
        waveDelay_ = 2.2
        graceTimer_ = 3.0
        ShowNotice("波次完成 · 奖励时间 +15 秒", 2.0)
    end
end

local function KillCharacter(entity)
    if not entity.alive or entity.invulnerable > 0 then return end
    if entity.shield > 0 then
        entity.shield = 0
        entity.invulnerable = 1.3
        SpawnParticles(entity.col, entity.row, {111, 231, 255, 255}, 18)
        if entity.isPlayer then ShowNotice("护盾抵挡了水浪！", 1.3) end
        UpdateHUD()
        return
    end

    SpawnParticles(entity.col, entity.row, entity.color, 24)
    if entity.isPlayer then
        entity.lives = entity.lives - 1
        combo_, comboTimer_ = 0, 0.0
        if entity.lives > 0 then
            entity.col, entity.row = FindSafeRespawn()
            entity.invulnerable = 2.2
            heldMove_.up, heldMove_.down = false, false
            heldMove_.left, heldMove_.right = false, false
            ShowNotice("重新出发 · 剩余生命 " .. tostring(entity.lives), 1.8)
        else
            entity.alive = false
            ShowResult("挑战结束", string.format(
                "三次机会已用完\n得分 %d\n最高连击 %d", score_, maxCombo_))
        end
    else
        entity.alive = false
        AddScore(250)
        if CountAliveBots() == 0 and player_.alive then CompleteWave() end
    end
    UpdateHUD()
end

local function HasCrateNearby(entity)
    for _, direction in ipairs(DIRECTIONS) do
        local col, row = entity.col + direction.dc, entity.row + direction.dr
        if IsInside(col, row) and map_[row][col] == CRATE then return true end
    end
    return false
end

local function BotCanAttackPlayer(bot)
    if not player_.alive then return false end
    return BlastReaches(bot.col, bot.row, bot.range, player_.col, player_.row)
end

local function BotCellScore(bot, col, row)
    if IsDangerous(col, row, 1.6) then return -1000 end
    local score = math.random() * 1.5
    local pickup = FindPickupAt(col, row)
    if pickup then score = score + 7 end

    if bot.escapeTimer > 0 then
        score = score + (math.abs(col - bot.lastBombCol) + math.abs(row - bot.lastBombRow)) * 3
    elseif player_ and player_.alive then
        score = score - (math.abs(col - player_.col) + math.abs(row - player_.row)) * 0.22
    end

    for _, bomb in ipairs(bombs_) do
        local distance = math.abs(col - bomb.col) + math.abs(row - bomb.row)
        score = score + math.min(distance, 5) * 0.08
        if BlastReaches(bomb.col, bomb.row, bomb.range, col, row) then
            score = score - math.max(0, 3.0 - bomb.fuse) * 4
        end
    end
    return score
end

local function UpdateBot(bot, dt)
    if not bot.alive or gameState_ ~= "playing" then return end
    if graceTimer_ > 0 then return end
    bot.thinkTimer = bot.thinkTimer - dt
    bot.bombCooldown = math.max(0, bot.bombCooldown - dt)
    bot.escapeTimer = math.max(0, bot.escapeTimer - dt)
    if bot.thinkTimer > 0 then return end
    bot.thinkTimer = math.max(0.11, 0.29 - bot.speed * 0.025) + math.random() * 0.12

    if bot.bombCooldown <= 0 and bot.bombsActive < bot.bombMax
        and not IsDangerous(bot.col, bot.row, 1.0)
        and (HasCrateNearby(bot) or BotCanAttackPlayer(bot)) then
        if PlaceBomb(bot) then bot.bombCooldown = 1.25 + math.random() * 0.75 end
    end

    local bestDirection, bestScore = nil, -math.huge
    for _, direction in ipairs(DIRECTIONS) do
        local col, row = bot.col + direction.dc, bot.row + direction.dr
        if not IsBlocked(col, row) then
            local score = BotCellScore(bot, col, row)
            if score > bestScore then
                bestDirection, bestScore = direction, score
            end
        end
    end
    if bestDirection then TryMove(bot, bestDirection.dc, bestDirection.dr) end
end

local function UpdateMovement(dt)
    if not player_ or not player_.alive then return end
    player_.moveTimer = math.max(0, player_.moveTimer - dt)
    if player_.moveTimer > 0 then return end

    local dc, dr = 0, 0
    if heldMove_.up or input:GetKeyDown(KEY_W) or input:GetKeyDown(KEY_UP) then dr = -1
    elseif heldMove_.down or input:GetKeyDown(KEY_S) or input:GetKeyDown(KEY_DOWN) then dr = 1
    elseif heldMove_.left or input:GetKeyDown(KEY_A) or input:GetKeyDown(KEY_LEFT) then dc = -1
    elseif heldMove_.right or input:GetKeyDown(KEY_D) or input:GetKeyDown(KEY_RIGHT) then dc = 1 end

    if dc ~= 0 or dr ~= 0 then
        if not TryPlayerMove(dc, dr) then player_.moveTimer = 0.08 end
    end
end

local function UpdateBombs(dt)
    for _, bomb in ipairs(bombs_) do
        bomb.fuse = bomb.fuse - dt
        bomb.pulse = bomb.pulse + dt * 8
    end
    local index = 1
    while index <= #bombs_ do
        if bombs_[index].fuse <= 0 then
            ExplodeBomb(index)
        else
            index = index + 1
        end
    end
end

local function UpdateEffects(dt)
    if player_ then player_.invulnerable = math.max(0, player_.invulnerable - dt) end
    for _, bot in ipairs(bots_) do
        bot.invulnerable = math.max(0, bot.invulnerable - dt)
    end
    if comboTimer_ > 0 then
        comboTimer_ = math.max(0, comboTimer_ - dt)
        if comboTimer_ == 0 then combo_ = 0 end
    end
    if noticeTimer_ > 0 then
        noticeTimer_ = math.max(0, noticeTimer_ - dt)
        if noticeTimer_ == 0 and noticeLabel_ then noticeLabel_:Hide() end
    end
    for index = #flames_, 1, -1 do
        flames_[index].time = flames_[index].time - dt
        if flames_[index].time <= 0 then table.remove(flames_, index) end
    end
    for _, pickup in ipairs(pickups_) do pickup.pulse = pickup.pulse + dt * 4 end
    for index = #particles_, 1, -1 do
        local particle = particles_[index]
        particle.life = particle.life - dt
        particle.x = particle.x + particle.vx * dt
        particle.y = particle.y + particle.vy * dt
        particle.vy = particle.vy + 80 * dt
        if particle.life <= 0 then table.remove(particles_, index) end
    end
end

local function CheckFlameHits()
    if player_.alive and IsFlameAt(player_.col, player_.row) then KillCharacter(player_) end
    for _, bot in ipairs(bots_) do
        if bot.alive and IsFlameAt(bot.col, bot.row) then KillCharacter(bot) end
    end
end

local function UpdateGame(dt)
    elapsed_ = elapsed_ + dt
    UpdateEffects(dt)
    if gameState_ ~= "playing" then return end
    roundTimer_ = math.max(0, roundTimer_ - dt)
    graceTimer_ = math.max(0, graceTimer_ - dt)
    if waveDelay_ > 0 then
        waveDelay_ = math.max(0, waveDelay_ - dt)
        if waveDelay_ == 0 then SpawnWave(wave_) end
    end
    UpdateMovement(dt)
    for _, bot in ipairs(bots_) do UpdateBot(bot, dt) end
    UpdateBombs(dt)
    CheckFlameHits()
    if roundTimer_ <= 0 and gameState_ == "playing" then
        ShowResult("时间到", "坚持到了最后\n得分 " .. tostring(score_))
    end
    UpdateHUD()
end

local function SetHeldDirection(name, down)
    heldMove_[name] = down
    if down and gameState_ == "playing" then
        for _, direction in ipairs(DIRECTIONS) do
            if direction.name == name then
                TryPlayerMove(direction.dc, direction.dr)
                break
            end
        end
    end
end

local function DirectionButton(text, name, left, bottom)
    return UI.Button {
        text = text,
        variant = "secondary",
        position = "absolute",
        left = left,
        bottom = bottom,
        width = 62,
        height = 58,
        fontSize = 22,
        backgroundGradient = {
            direction = 180,
            from = {125,73,255,255},
            to = {70,39,188,255},
        },
        onPointerDown = function() SetHeldDirection(name, true) end,
        onPointerUp = function() SetHeldDirection(name, false) end,
        onPointerCancel = function() SetHeldDirection(name, false) end,
    }
end

local function CreateUI()
    local cyanGradient = {
        direction = 180,
        from = {42,219,255,255},
        to = {9,132,218,255},
    }
    local dangerGradient = {
        direction = 180,
        from = {255,91,112,255},
        to = {213,35,76,255},
    }

    scoreLabel_ = UI.Label {
        text = "得分 0",
        position = "absolute", top = 18, left = 26, width = 130,
        fontSize = 16, fontWeight = "bold",
        textStroke = {width = 2, color = {10,16,32,255}},
    }
    timerLabel_ = UI.Label {
        text = "03:00",
        position = "absolute", top = 13, left = 158, width = 134,
        fontSize = 24, fontWeight = "bold", textAlign = "center",
        fontColor = {255,198,26,255},
        textStroke = {width = 2, color = {10,16,32,255}},
    }
    comboLabel_ = UI.Label {
        text = "第 1 波",
        position = "absolute", top = 19, right = 26, width = 130,
        fontSize = 13.5, fontWeight = "bold", textAlign = "right",
        fontColor = {111,231,255,255},
        textStroke = {width = 2, color = {10,16,32,255}},
    }
    statsLabel_ = UI.Label {
        text = "",
        position = "absolute", top = 61, left = 20, width = 410,
        fontSize = 9.5, fontWeight = "bold", textAlign = "center",
        fontColor = {213,226,255,255},
        textStroke = {width = 1, color = {10,16,32,255}},
    }
    noticeLabel_ = UI.Label {
        text = "", visible = false,
        position = "absolute", top = 260, left = 55, width = 340, height = 62,
        fontSize = 20, fontWeight = "bold", textAlign = "center",
        padding = 12, backgroundColor = {10,16,32,225},
        borderWidth = 2, borderColor = {111,231,255,255}, borderRadius = 12,
        fontColor = {255,198,26,255},
        textStroke = {width = 2, color = {10,16,32,255}},
        pointerEvents = "none",
    }

    resultTitle_ = UI.Label {
        text = "竞技胜利", width = "100%", fontSize = 24,
        fontWeight = "bold", textAlign = "center",
        fontColor = {255,198,26,255},
        textStroke = {width = 2, color = {10,16,32,255}},
    }
    resultText_ = UI.Label {
        text = "", width = "100%", fontSize = 13.5,
        fontWeight = "bold", textAlign = "center",
        whiteSpace = "normal", lineHeight = 1.5,
    }
    resultPanel_ = UI.Panel {
        visible = false,
        position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center", alignItems = "center",
        backgroundColor = {7,16,28,205},
        children = {
            UI.Card {
                variant = "elevated",
                width = 340, padding = 28, gap = 18, alignItems = "center",
                children = {
                    resultTitle_,
                    resultText_,
                    UI.Button {
                        text = "再来一局", variant = "success", width = 230,
                        backgroundGradient = cyanGradient,
                        textColor = {5,13,31,255},
                        onClick = function() StartNewRound() end,
                    },
                },
            },
        },
    }

    local designRoot = UI.SafeAreaView {
        nativeMenuInset = true,
        width = DESIGN_W, height = DESIGN_H,
        pointerEvents = "box-none",
        children = {
            UI.Panel {
                position = "absolute", top = 8, left = 12, right = 12, height = 45,
                pointerEvents = "none",
                backgroundColor = {5,13,31,224},
                borderWidth = 2, borderColor = {42,219,255,150}, borderRadius = 12,
            },
            UI.Panel {
                position = "absolute", top = 57, left = 18, right = 18, height = 27,
                pointerEvents = "none",
                backgroundColor = {10,27,58,220},
                borderWidth = 1, borderColor = {125,73,255,150}, borderRadius = 8,
            },
            UI.Panel {
                position = "absolute", left = 10, bottom = 14, width = 214, height = 206,
                pointerEvents = "none",
                backgroundColor = {5,13,31,210},
                borderWidth = 2, borderColor = {125,73,255,150}, borderRadius = 18,
            },
            UI.Label {
                text = "移动控制", position = "absolute", left = 26, bottom = 194,
                width = 180, fontSize = 10, textAlign = "center",
                fontColor = {190,175,255,230}, pointerEvents = "none",
            },
            UI.Panel {
                position = "absolute", right = 12, bottom = 40, width = 202, height = 166,
                pointerEvents = "none",
                backgroundColor = {5,13,31,210},
                borderWidth = 2, borderColor = {255,91,112,145}, borderRadius = 18,
            },
            UI.Label {
                text = "爆破技能", position = "absolute", right = 25, bottom = 185,
                width = 176, fontSize = 10, textAlign = "center",
                fontColor = {255,157,170,230}, pointerEvents = "none",
            },
            scoreLabel_, timerLabel_, comboLabel_, statsLabel_,
            DirectionButton("↑", "up", 84, 139),
            DirectionButton("←", "left", 18, 77),
            DirectionButton("→", "right", 150, 77),
            DirectionButton("↓", "down", 84, 15),
            UI.Button {
                text = "放置泡泡",
                variant = "danger",
                position = "absolute", right = 32, bottom = 68,
                width = 162, height = 94, fontSize = 18,
                backgroundGradient = dangerGradient,
                onPointerDown = function() PlaceBomb(player_) end,
            },
            UI.Label {
                text = "触屏按住移动 · 点击放泡 / WASD + 空格",
                position = "absolute", bottom = 14, left = 224, width = 214,
                fontSize = 8.5, textAlign = "center",
                fontColor = {213,226,255,190},
            },
            noticeLabel_,
            resultPanel_,
        },
    }

    uiRoot_ = UI.Panel {
        width = "100%", height = "100%",
        justifyContent = "center", alignItems = "center",
        pointerEvents = "box-none",
        children = {designRoot},
    }
    UI.SetRoot(uiRoot_)
end

local function DrawBackground(ctx)
    local screenW, screenH = logicalW_ / drawScale_, logicalH_ / drawScale_
    nvgBeginPath(ctx)
    nvgRect(ctx, -offsetX_, -offsetY_, screenW, screenH)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, -offsetY_, 0, DESIGN_H + offsetY_,
        nvgRGBA(5, 13, 31, 255), nvgRGBA(17, 54, 105, 255)))
    nvgFill(ctx)
    for i = -4, 18 do
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, i * 54, -offsetY_)
        nvgLineTo(ctx, i * 54 + 260, DESIGN_H + offsetY_)
        nvgStrokeWidth(ctx, 2)
        nvgStrokeColor(ctx, nvgRGBA(111,231,255,15))
        nvgStroke(ctx)
    end
    nvgBeginPath(ctx)
    nvgCircle(ctx, 64, 170, 150)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, 64, 170, 5, 150,
        nvgRGBA(125,73,255,42), nvgRGBA(125,73,255,0)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, 405, 530, 170)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, 405, 530, 5, 170,
        nvgRGBA(42,219,255,34), nvgRGBA(42,219,255,0)))
    nvgFill(ctx)
end

local function DrawBoardFrame(ctx)
    local boardW, boardH = COLS * CELL, ROWS * CELL
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, BOARD_X - 11, BOARD_Y - 11, boardW + 22, boardH + 22, 12)
    nvgFillColor(ctx, nvgRGBA(0,5,18,190))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, BOARD_X - 6, BOARD_Y - 6, boardW + 12, boardH + 12, 8)
    nvgFillColor(ctx, nvgRGBA(5,13,31,255))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2)
    nvgStrokeColor(ctx, nvgRGBA(42,219,255,165))
    nvgStroke(ctx)
end

local function DrawFloorCell(ctx, x, y, col, row)
    local even = (col + row) % 2 == 0
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, CELL, CELL)
    nvgFillColor(ctx, even and nvgRGBA(22,78,132,255) or nvgRGBA(29,96,153,255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, x + 2, y + 2, CELL - 4, 2)
    nvgFillColor(ctx, nvgRGBA(111,231,255,35))
    nvgFill(ctx)
end

local function DrawWall(ctx, x, y)
    nvgBeginPath(ctx)
    nvgRect(ctx, x + 2, y + 2, CELL - 4, CELL - 4)
    nvgFillColor(ctx, nvgRGBA(12,27,66,255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, x + 5, y + 5, CELL - 12, CELL - 12)
    nvgFillColor(ctx, nvgRGBA(44,72,133,255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, x + 5, y + 5)
    nvgLineTo(ctx, x + CELL - 7, y + 5)
    nvgStrokeWidth(ctx, 3)
    nvgStrokeColor(ctx, nvgRGBA(111,231,255,130))
    nvgStroke(ctx)
end

local function DrawCrate(ctx, x, y)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, x + 3, y + 3, CELL - 6, CELL - 6, 5)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, x, y, x, y + CELL,
        nvgRGBA(255,151,42,255), nvgRGBA(194,62,12,255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2)
    nvgStrokeColor(ctx, nvgRGBA(92,30,9,255))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, x + 7, y + 7, CELL - 14, CELL - 14, 3)
    nvgFillColor(ctx, nvgRGBA(255,186,62,255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, x + 8, y + 9)
    nvgLineTo(ctx, x + CELL - 8, y + CELL - 9)
    nvgMoveTo(ctx, x + CELL - 8, y + 9)
    nvgLineTo(ctx, x + 8, y + CELL - 9)
    nvgStrokeWidth(ctx, 5)
    nvgStrokeColor(ctx, nvgRGBA(174,65,13,255))
    nvgStroke(ctx)
    for _, bolt in ipairs({{8,8}, {CELL - 8,8}, {8,CELL - 8}, {CELL - 8,CELL - 8}}) do
        nvgBeginPath(ctx)
        nvgCircle(ctx, x + bolt[1], y + bolt[2], 1.6)
        nvgFillColor(ctx, nvgRGBA(255,226,135,255))
        nvgFill(ctx)
    end
end

local function DrawMap(ctx)
    DrawBoardFrame(ctx)
    for row = 1, ROWS do
        for col = 1, COLS do
            local x = BOARD_X + (col - 1) * CELL
            local y = BOARD_Y + (row - 1) * CELL
            DrawFloorCell(ctx, x, y, col, row)
            if map_[row][col] == WALL then DrawWall(ctx, x, y)
            elseif map_[row][col] == CRATE then DrawCrate(ctx, x, y) end
        end
    end
end

local function DrawPickup(ctx, pickup)
    local cx = BOARD_X + (pickup.col - 0.5) * CELL
    local cy = BOARD_Y + (pickup.row - 0.5) * CELL
    local pulse = 1 + math.sin(pickup.pulse) * 0.12
    local color = pickup.kind == "capacity" and {214,53,255}
        or (pickup.kind == "range" and {255,198,26}
        or (pickup.kind == "speed" and {67,213,44}
        or {111,231,255}))

    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, 15 * pulse)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, cx, cy, 2, 15 * pulse,
        nvgRGBA(color[1],color[2],color[3],90), nvgRGBA(color[1],color[2],color[3],0)))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - 11, cy - 11, 22, 22, 7)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, cx, cy - 11, cx, cy + 11,
        nvgRGBA(color[1],color[2],color[3],255),
        nvgRGBA(math.floor(color[1] * 0.52),math.floor(color[2] * 0.52),math.floor(color[3] * 0.52),255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2.5)
    nvgStrokeColor(ctx, nvgRGBA(5,13,31,255))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    if pickup.kind == "speed" then
        nvgMoveTo(ctx, cx - 7, cy - 5)
        nvgLineTo(ctx, cx - 1, cy)
        nvgLineTo(ctx, cx - 7, cy + 5)
        nvgMoveTo(ctx, cx, cy - 5)
        nvgLineTo(ctx, cx + 6, cy)
        nvgLineTo(ctx, cx, cy + 5)
    elseif pickup.kind == "range" then
        nvgMoveTo(ctx, cx - 7, cy)
        nvgLineTo(ctx, cx + 7, cy)
        nvgMoveTo(ctx, cx - 7, cy)
        nvgLineTo(ctx, cx - 3, cy - 4)
        nvgMoveTo(ctx, cx - 7, cy)
        nvgLineTo(ctx, cx - 3, cy + 4)
        nvgMoveTo(ctx, cx + 7, cy)
        nvgLineTo(ctx, cx + 3, cy - 4)
        nvgMoveTo(ctx, cx + 7, cy)
        nvgLineTo(ctx, cx + 3, cy + 4)
    elseif pickup.kind == "shield" then
        nvgMoveTo(ctx, cx, cy - 7)
        nvgLineTo(ctx, cx + 6, cy - 4)
        nvgLineTo(ctx, cx + 5, cy + 3)
        nvgLineTo(ctx, cx, cy + 7)
        nvgLineTo(ctx, cx - 5, cy + 3)
        nvgLineTo(ctx, cx - 6, cy - 4)
        nvgClosePath(ctx)
    else
        nvgCircle(ctx, cx - 4, cy + 1, 3.5)
        nvgCircle(ctx, cx + 4, cy + 1, 3.5)
        nvgMoveTo(ctx, cx - 1, cy - 2)
        nvgLineTo(ctx, cx + 2, cy - 6)
    end
    nvgStrokeWidth(ctx, 2.4)
    nvgStrokeColor(ctx, nvgRGBA(255,255,255,255))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - 6, cy - 8, 8, 3, 1.5)
    nvgFillColor(ctx, nvgRGBA(255,255,255,105))
    nvgFill(ctx)
end

local function DrawBomb(ctx, bomb)
    local cx = BOARD_X + (bomb.col - 0.5) * CELL
    local cy = BOARD_Y + (bomb.row - 0.5) * CELL
    local radius = 11.5 + math.sin(bomb.pulse) * 1.3
    nvgBeginPath(ctx)
    nvgEllipse(ctx, cx, cy + 12, 10, 3.5)
    nvgFillColor(ctx, nvgRGBA(0,0,0,100))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, radius)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, cx - 4, cy - 5, 2, radius,
        nvgRGBA(183,247,255,255), nvgRGBA(18,92,194,255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 3)
    nvgStrokeColor(ctx, nvgRGBA(5,13,31,255))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgCircle(ctx, cx - 4, cy - 4, 3)
    nvgFillColor(ctx, nvgRGBA(255,255,255,150))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, cx + 5, cy - 9)
    nvgLineTo(ctx, cx + 9, cy - 13)
    nvgLineTo(ctx, cx + 7, cy - 16)
    nvgStrokeWidth(ctx, 3)
    nvgStrokeColor(ctx, nvgRGBA(255,198,26,255))
    nvgStroke(ctx)

    local danger = bomb.fuse < 0.75
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx + 7, cy - 16, danger and 4.5 or 3)
    nvgFillColor(ctx, danger and nvgRGBA(255,72,84,255) or nvgRGBA(255,218,75,255))
    nvgFill(ctx)
end

local function DrawFlame(ctx, flame)
    local x = BOARD_X + (flame.col - 1) * CELL
    local y = BOARD_Y + (flame.row - 1) * CELL
    local alpha = Clamp(flame.time / 0.58, 0, 1)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, x + 2, y + 12, CELL - 4, 10, 5)
    nvgRoundedRect(ctx, x + 12, y + 2, 10, CELL - 4, 5)
    nvgFillColor(ctx, nvgRGBA(32,205,255, math.floor(215 * alpha)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, x + CELL * 0.5, y + CELL * 0.5, 13 + 4 * alpha)
    nvgFillPaint(ctx, nvgRadialGradient(ctx,
        x + CELL * 0.5, y + CELL * 0.5, 2, 15,
        nvgRGBA(255,255,255,math.floor(245 * alpha)),
        nvgRGBA(111,231,255,0)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, x + CELL * 0.5, y + CELL * 0.5, 5 + 3 * alpha)
    nvgFillColor(ctx, nvgRGBA(255,255,255,math.floor(250 * alpha)))
    nvgFill(ctx)
end

local function DrawCharacter(ctx, character)
    if not character.alive then return end
    local cx = BOARD_X + (character.col - 0.5) * CELL
    local cy = BOARD_Y + (character.row - 0.5) * CELL
    local bob = math.sin(elapsed_ * 8 + character.col) * 1.2
    cy = cy + bob
    nvgBeginPath(ctx)
    nvgEllipse(ctx, cx, cy + 13, 10, 4)
    nvgFillColor(ctx, nvgRGBA(0,0,0,90))
    nvgFill(ctx)
    local r, g, b = character.color[1], character.color[2], character.color[3]

    nvgBeginPath(ctx)
    nvgCircle(ctx, cx - 7, cy + 10, 4)
    nvgCircle(ctx, cx + 7, cy + 10, 4)
    nvgFillColor(ctx, nvgRGBA(5,13,31,255))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - 10, cy - 2, 20, 17, 7)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, cx, cy - 2, cx, cy + 15,
        nvgRGBA(r,g,b,255),
        nvgRGBA(math.floor(r * 0.62),math.floor(g * 0.62),math.floor(b * 0.62),255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2.5)
    nvgStrokeColor(ctx, nvgRGBA(5,13,31,255))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy - 5, 11.5)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, cx - 4, cy - 9, 2, 13,
        nvgRGBA(math.min(255,r + 70),math.min(255,g + 70),math.min(255,b + 70),255),
        nvgRGBA(r,g,b,255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2.5)
    nvgStrokeColor(ctx, nvgRGBA(5,13,31,255))
    nvgStroke(ctx)

    if character.isPlayer then
        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, cx - 8, cy - 9, 16, 9, 4.5)
        nvgFillPaint(ctx, nvgLinearGradient(ctx, cx, cy - 9, cx, cy,
            nvgRGBA(205,250,255,255), nvgRGBA(35,160,215,255)))
        nvgFill(ctx)
        nvgStrokeWidth(ctx, 1.5)
        nvgStrokeColor(ctx, nvgRGBA(5,13,31,255))
        nvgStroke(ctx)
        nvgBeginPath(ctx)
        nvgCircle(ctx, cx - 4, cy - 5, 1.5)
        nvgCircle(ctx, cx + 4, cy - 5, 1.5)
        nvgFillColor(ctx, nvgRGBA(5,28,48,255))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, cx, cy - 17)
        nvgLineTo(ctx, cx, cy - 20)
        nvgStrokeWidth(ctx, 2)
        nvgStrokeColor(ctx, nvgRGBA(111,231,255,255))
        nvgStroke(ctx)
    else
        nvgBeginPath(ctx)
        nvgCircle(ctx, cx - 4, cy - 6, 2.6)
        nvgCircle(ctx, cx + 4, cy - 6, 2.6)
        nvgFillColor(ctx, nvgRGBA(255,255,255,255))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgCircle(ctx, cx - 3.5, cy - 5.5, 1.2)
        nvgCircle(ctx, cx + 3.5, cy - 5.5, 1.2)
        nvgFillColor(ctx, nvgRGBA(5,13,31,255))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, cx - 7, cy - 11)
        nvgLineTo(ctx, cx - 2, cy - 9)
        nvgMoveTo(ctx, cx + 7, cy - 11)
        nvgLineTo(ctx, cx + 2, cy - 9)
        nvgMoveTo(ctx, cx - 4, cy + 1)
        nvgLineTo(ctx, cx + 4, cy + 1)
        nvgStrokeWidth(ctx, 1.8)
        nvgStrokeColor(ctx, nvgRGBA(5,13,31,255))
        nvgStroke(ctx)
    end

    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy + 8, 3)
    nvgFillColor(ctx, character.isPlayer and nvgRGBA(111,231,255,255)
        or nvgRGBA(255,225,142,235))
    nvgFill(ctx)
    if character.isPlayer then
        nvgBeginPath(ctx)
        nvgCircle(ctx, cx, cy, 15 + math.sin(elapsed_ * 5))
        nvgStrokeWidth(ctx, 2)
        nvgStrokeColor(ctx, nvgRGBA(111,231,255,180))
        nvgStroke(ctx)
    end
    if character.shield > 0 then
        nvgBeginPath(ctx)
        nvgCircle(ctx, cx, cy, 18 + math.sin(elapsed_ * 7) * 1.5)
        nvgStrokeWidth(ctx, 3)
        nvgStrokeColor(ctx, nvgRGBA(111,231,255,220))
        nvgStroke(ctx)
    elseif character.invulnerable > 0 then
        nvgBeginPath(ctx)
        nvgCircle(ctx, cx, cy, 17 + math.sin(elapsed_ * 10) * 2)
        nvgStrokeWidth(ctx, 2)
        nvgStrokeColor(ctx, nvgRGBA(255,198,26,210))
        nvgStroke(ctx)
    end
end

local function DrawParticles(ctx)
    for _, particle in ipairs(particles_) do
        local alpha = Clamp(particle.life / particle.maxLife, 0, 1)
        nvgBeginPath(ctx)
        nvgRect(ctx, particle.x - 2, particle.y - 2, 4, 4)
        nvgFillColor(ctx, nvgRGBA(
            particle.color[1], particle.color[2], particle.color[3],
            math.floor(255 * alpha)))
        nvgFill(ctx)
    end
end

function HandleNanoVGRender()
    if not vg_ then return end
    RecalcLayout()
    nvgBeginFrame(vg_, logicalW_, logicalH_, dpr_)
    nvgScale(vg_, drawScale_, drawScale_)
    DrawBackground(vg_)
    nvgTranslate(vg_, offsetX_, offsetY_)
    if #map_ > 0 then
        DrawMap(vg_)
        for _, pickup in ipairs(pickups_) do DrawPickup(vg_, pickup) end
        for _, bomb in ipairs(bombs_) do DrawBomb(vg_, bomb) end
        for _, flame in ipairs(flames_) do DrawFlame(vg_, flame) end
        DrawCharacter(vg_, player_)
        for _, bot in ipairs(bots_) do DrawCharacter(vg_, bot) end
        DrawParticles(vg_)
    end
    nvgEndFrame(vg_)
end

local function BootGame()
    math.randomseed(os.time())
    local gameGraphics = GetGraphics()
    local gameInput = GetInput()
    gameGraphics.windowTitle = "爆泡竞技场"
    gameInput.mouseMode = MM_ABSOLUTE
    gameInput.mouseVisible = true
    RecalcLayout()

    vg_ = nvgCreate(1)
    if not vg_ then
        error("Failed to create NanoVG context")
    end
    nvgSetRenderOrder(vg_, 10)

    UI.Init({
        theme = BrawlForgeTheme(),
        scale = UI.Scale.DESIGN_RESOLUTION(DESIGN_W, DESIGN_H),
    })
    CreateUI()
    StartNewRound()

    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("KeyDown", "HandleKeyDown")
    SubscribeToEvent(vg_, "NanoVGRender", "HandleNanoVGRender")
    SubscribeToEvent("ScreenMode", "HandleScreenMode")
    print("=== 爆泡竞技场 started ===")
end

function Start()
    local ok, message = pcall(BootGame)
    if not ok then
        print("ERROR: 爆泡竞技场启动失败: " .. tostring(message))
    end
end

function Stop()
    pcall(UI.Shutdown)
    if vg_ then nvgDelete(vg_); vg_ = nil end
end

function HandleUpdate(eventType, eventData)
    UpdateGame(eventData["TimeStep"]:GetFloat())
end

function HandleKeyDown(eventType, eventData)
    local key = eventData["Key"]:GetInt()
    if key == KEY_SPACE then
        PlaceBomb(player_)
    elseif key == KEY_R and gameState_ == "ended" then
        StartNewRound()
    end
end

function HandleScreenMode()
    RecalcLayout()
end
