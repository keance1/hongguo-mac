-- 有个果：窗口按视频真实画面比例贴合
-- 桥接：app 写 /tmp/hongguo-player.txt → "宽 高 active"；读文件 <0.1ms（defaults 8ms / AX 轮询会拖死 eventtap）
-- 规则：仅播放页贴 · 只缩不放大 · 横向居中到所在屏、y 留原位 · 停稳 0.5s 复贴 · 同剧比例不变不动
local M = {}
local perf = require("modules.perf")

local APP_ID = "com.ooiua.hongguo.ios"
local STATE_FILE = "/tmp/hongguo-player.txt"
local PAD = 12
local MIN_W, MIN_H = 500, 320 -- 实测 setSize 下限（400 钳到 500，300 钳到 310）
local TOL = 0.01              -- 比例差 <1% 视为已对齐
local DEBOUNCE = 0.5          -- 窗口停稳多久后复贴
local RETRY_GAP = 5           -- 同一目标重复尝试的最小间隔
local TICK = 0.15             -- 单定时器 tick：poll / watch 各每 2 tick 一次（0.3s）
local WIN_TTL = 2             -- 窗口对象缓存时长，避免每 tick 跨进程取窗口
local ZOOM_LINEAR = math.sqrt(1.2)

local lastFrame = nil   -- ⌥⌘R 还原目标
local autoOn = true
local lastSig, lastRatio
local lastSeenFrame, settledFrame
local pendingSince = 0
local lastTarget, lastTargetAt = nil, 0
local winCache, winCacheAt = nil, 0

local function readState()
    local f = io.open(STATE_FILE, "r")
    if not f then return nil end
    local line = f:read("*l")
    f:close()
    if not line then return nil end
    -- 注意：不能写 `line and line:match(...)`——and 会把多返回值截成 1 个
    local w, h, a = line:match("^(%d+) (%d+) ([01])$")
    if not w then return nil end
    return tonumber(w), tonumber(h), a == "1"
end

-- 便宜的状态判断：先读它，不活跃就完全不碰 AX
local function activeState()
    local vw, vh, active = readState()
    if vw and active then return vw, vh end
end

local function hongguoWindow()
    local now = hs.timer.secondsSinceEpoch()
    if winCache and now - winCacheAt < WIN_TTL then return winCache end
    local app = hs.application.get(APP_ID)
    local win = app and (app:mainWindow() or app:focusedWindow())
    winCache, winCacheAt = win, now
    return win
end

local function frameOf(win)
    local ok, f = pcall(function() return win:frame() end)
    if ok then return f end
    winCache = nil
end

local function screenArea(win, f)
    local cx = f.x + f.w / 2 -- 按窗口中心判屏：跨屏时 hs 默认按面积占比会挑错
    for _, s in ipairs(hs.screen.allScreens()) do
        local a = s:frame()
        if cx >= a.x and cx < a.x + a.w then return a end
    end
    return win:screen():frame()
end

-- 只缩不放大：以当前窗口为上限取最大等比尺寸；撞物理最小尺寸时反推另一边
local function fitSize(win, old, vw, vh)
    local area = screenArea(win, old)
    local r = vw / vh
    local w = math.min(old.w, old.h * r)
    local h = w / r
    if w < MIN_W then w = MIN_W; h = w / r end
    if h < MIN_H then h = MIN_H; w = h * r end
    local maxW, maxH = area.w - PAD * 2, area.h - PAD * 2
    if w > maxW or h > maxH then
        local s = math.min(maxW / w, maxH / h)
        w, h = w * s, h * s
    end
    return math.floor(w), math.floor(h)
end

-- 横向居中到窗口所在屏，y 留在原位（越界才收回来）
local function place(win, old, w, h)
    local area = screenArea(win, old)
    return {
        x = math.floor(area.x + (area.w - w) / 2),
        y = math.max(area.y + PAD, math.min(old.y, area.y + area.h - h - PAD)),
        w = w, h = h,
    }
end

local function sameFrame(a, b)
    return a and b and a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

local function aligned(frame, vw, vh)
    local want = vw / vh
    return math.abs(frame.w / frame.h - want) / want < TOL
end

-- 所有触发源共用的贴合入口
local function fit(win, vw, vh, remember)
    local current = frameOf(win)
    if not current then return end
    if aligned(current, vw, vh) then return end

    local w, h = fitSize(win, current, vw, vh)
    local target = place(win, current, w, h)
    if sameFrame(current, target) then return end

    local now = hs.timer.secondsSinceEpoch()
    if lastTarget and sameFrame(lastTarget, target) and (now - lastTargetAt) < RETRY_GAP then return end
    lastTarget, lastTargetAt = target, now

    if remember then lastFrame = { id = win:id(), frame = current } end
    win:setFrame(target, 0.16)
end

-- ⌘⇧K 手动贴合
local function fitNow(silent)
    local win = hongguoWindow()
    if not win then
        if not silent then hs.alert.show("先把有个果切到前台") end
        return
    end
    local vw, vh = activeState()
    if not vw then
        if not silent then hs.alert.show("进播放页才能贴，首页不贴") end
        return
    end
    local old = frameOf(win)
    if not old then return end
    lastFrame = { id = win:id(), frame = old }
    local w, h = fitSize(win, old, vw, vh)
    local target = place(win, old, w, h)
    win:setFrame(target, 0.16)
    return target
end

local function restore()
    local win = hongguoWindow()
    if not win then hs.alert.show("先把有个果切到前台") return end
    if not lastFrame or lastFrame.id ~= win:id() then
        hs.alert.show("还没有贴合记录，先按 ⌘⇧K")
        return
    end
    win:setFrame(lastFrame.frame, 0.16)
    lastFrame = nil
end

-- ① 进播放页 / 比例变化才贴（同剧切集比例不变不动）
local function poll()
    local vw, vh = activeState()
    if not vw then lastSig = nil; return end
    local sig = vw .. "x" .. vh
    if sig == lastSig then return end
    local win = hongguoWindow()
    if not win then return end
    lastSig = sig
    local ratio = string.format("%.4f", vw / vh)
    if ratio == lastRatio then return end
    lastRatio = ratio
    lastTarget, settledFrame = nil, nil -- 新比例：允许重新尝试
    fit(win, vw, vh, true)
end

-- ② 手动拖完窗口，停稳 0.5s 后复贴
local function watch()
    if not autoOn then return end
    local vw, vh = activeState()
    if not vw then lastSeenFrame, settledFrame = nil, nil; return end
    local win = hongguoWindow()
    if not win then lastSeenFrame = nil; return end
    local now = hs.timer.secondsSinceEpoch()
    local f = frameOf(win)
    if not f then lastSeenFrame = nil; return end

    if not lastSeenFrame or not sameFrame(f, lastSeenFrame) then
        lastSeenFrame, pendingSince = f, now
        return
    end
    if now - pendingSince < DEBOUNCE then return end
    -- 已停稳且已对齐才跳过；停稳但未对齐（上次 setFrame 未生效）允许重试（fit 内有 5s 间隔）
    if settledFrame and sameFrame(f, settledFrame) and aligned(f, vw, vh) then return end
    settledFrame = f
    if win:isFullScreen() then return end

    fit(win, vw, vh, true)
end

-- ⌘⇧Y / ⌘⇧X：面积 ×1.2 / ÷1.2，仅本 app 前台时生效
local function zoomWindow(scale)
    local app = hs.application.get(APP_ID)
    if not app or not app:isFrontmost() then return end
    local win = hongguoWindow()
    if not win then return end
    local old = frameOf(win)
    if not old or win:isFullScreen() then return end

    local area = screenArea(win, old)
    local minScale = math.max(MIN_W / old.w, MIN_H / old.h)
    local maxScale = math.min((area.w - PAD * 2) / old.w, (area.h - PAD * 2) / old.h)
    scale = math.min(math.max(scale, minScale), maxScale)

    local w, h = math.floor(old.w * scale), math.floor(old.h * scale)
    local x = math.floor(area.x + (area.w - w) / 2)
    local y = math.max(area.y + PAD, math.min(old.y, area.y + area.h - h - PAD))
    win:setFrame({ x = x, y = y, w = w, h = h }, 0.12)
end

local hotkeys = {
    hs.hotkey.bind({ "cmd", "shift" }, "y", perf.wrap("有个果窗口放大", function() zoomWindow(ZOOM_LINEAR) end)),
    hs.hotkey.bind({ "cmd", "shift" }, "x", perf.wrap("有个果窗口缩小", function() zoomWindow(1 / ZOOM_LINEAR) end)),
    hs.hotkey.bind({ "cmd", "shift" }, "k", perf.wrap("有个果贴合画面比例", function() fitNow(false) end)),
    hs.hotkey.bind({ "alt", "cmd" }, "R", perf.wrap("有个果还原窗口尺寸", restore)),
    hs.hotkey.bind({ "alt", "cmd" }, "A", perf.wrap("有个果自动贴合开关", function()
        autoOn = not autoOn
        if autoOn then lastRatio, lastSig = nil, nil end
        hs.alert.show("有个果：自动贴合" .. (autoOn and "开" or "关"))
    end)),
}

-- 单定时器：奇 tick 查比例，偶 tick 查窗口停稳
local tickN = 0
local timer = hs.timer.doEvery(TICK, perf.wrap("有个果自动贴合", function()
    tickN = tickN + 1
    if tickN % 2 == 1 then poll() else watch() end
end))

function M.stop()
    if timer then timer:stop(); timer = nil end
    for _, h in ipairs(hotkeys) do h:delete() end
    hotkeys = {}
end

return M
