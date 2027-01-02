-- 有个果：窗口按视频真实画面比例贴合
-- 桥接：app 写 /tmp/hongguo-player.txt → "宽 高 active"；读文件 <0.1ms（defaults 8ms / AX 轮询会拖死 eventtap）
-- 规则：仅沉浸播放页贴 · 手动调整窗口按改动的维度等比贴合（只改宽以宽为准、只改高以高为准、宽高都改以宽为主），进入时只缩不放大 · 仅"进入沉浸"或"用户调整窗口大小"时允许自动居中一次（开关关则不居中） · 纯移动窗口不动 · 同剧比例不变不动
local M = {}
local okPerf, modPerf = pcall(require, "modules.perf")
local perf = okPerf and modPerf or { wrap = function(_, fn) return fn end }

local APP_ID = "com.ooiua.hongguo.ios"
local STATE_FILE = "/tmp/hongguo-player.txt"
-- 退出沉浸播放：app 写这个文件请求一次性恢复 16:9（推荐页/传统模式不写、也不贴合）
local RESET_FILE = "/tmp/hongguo-window-reset.txt"
-- 自动居中开关（app 设置页写入）："1" 开 / "0" 关
local AUTOCENTER_FILE = "/tmp/hongguo-autocenter.txt"
-- 自动贴合开关（app 设置页写入）："1" 开 / "0" 关；读不到按开处理
local AUTOFIT_FILE = "/tmp/hongguo-autofit.txt"
local PAD = 12
local MIN_W, MIN_H = 300, 300 -- 兜底最小尺寸，与 app 侧最小尺寸一致
local TOL = 0.01              -- 比例差 <1% 视为已对齐
local DEBOUNCE = 0.5          -- 窗口停稳多久后复贴
local RETRY_GAP = 1.5         -- 同一目标重复尝试的最小间隔
local TICK = 0.15             -- 单定时器 tick：poll / watch 各每 2 tick 一次（0.3s）
local WIN_TTL = 2             -- 窗口对象缓存时长，避免每 tick 跨进程取窗口
local ZOOM_LINEAR = math.sqrt(1.2)

local lastFrame = nil   -- ⌥⌘R 还原目标
local autoOn = true
local lastSig, lastRatio
local lastSeenFrame, pendingSince = 0, 0
local lastTarget, lastTargetAt = nil, 0
local lastReset = nil
local winCache, winCacheAt = nil, 0
local inSession = false     -- 是否已进入沉浸播放会话
local centerPending = false -- 进入沉浸后首次贴合允许居中一次
local sawResize = false     -- 用户调整了窗口大小（非移动）
local resizeBase = nil      -- 本次拖动的起始帧，用于判断改的是宽还是高
local lastApplied = nil     -- 本模块 setFrame 的目标尺寸，用于区分用户缩放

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

-- 设置窗口是独立场景，标题固定为「设置」，不参与贴合/居中
local SETTINGS_TITLE = "设置"

local function isSettingsWindow(win)
    if not win then return false end
    local ok, t = pcall(function() return win:title() end)
    return ok and t == SETTINGS_TITLE
end

local function hongguoWindow()
    local now = hs.timer.secondsSinceEpoch()
    if winCache and now - winCacheAt < WIN_TTL then return winCache end
    local app = hs.application.get(APP_ID)
    local win = app and (app:mainWindow() or app:focusedWindow())
    if isSettingsWindow(win) then
        win = nil
        for _, w in ipairs(app:allWindows()) do
            if not isSettingsWindow(w) then win = w; break end
        end
    end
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

-- 尺寸基准：带拖动起始帧 base 时按改动的维度贴合——只改宽按宽、只改高按高、宽高都改以宽为主；
-- 无 base（进入沉浸 / 切换比例 / 手动贴合）时只缩不放大；撞最小尺寸反推另一边
local function fitSize(win, old, vw, vh, base)
    local area = screenArea(win, old)
    local r = vw / vh
    local w, h
    if base and (old.w ~= base.w or old.h ~= base.h) then
        local dw = math.abs(old.w - base.w)
        local dh = math.abs(old.h - base.h)
        if dh > 0 and dw == 0 then
            h = old.h
            w = h * r
        else
            w = old.w
            h = w / r
        end
    else
        w = math.min(old.w, old.h * r)
        h = w / r
    end
    if w < MIN_W then w = MIN_W; h = w / r end
    if h < MIN_H then h = MIN_H; w = h * r end
    local maxW, maxH = area.w - PAD * 2, area.h - PAD * 2
    if w > maxW or h > maxH then
        local s = math.min(maxW / w, maxH / h)
        w, h = w * s, h * s
    end
    return math.floor(w), math.floor(h)
end

-- 自动居中开关：读不到按关处理（保持旧的 y 原位行为）
local function autoCenterOn()
    local f = io.open(AUTOCENTER_FILE, "r")
    if not f then return false end
    local line = f:read("*l")
    f:close()
    return line == "1"
end

-- 自动贴合开关：读不到按开处理
local function autoFitOn()
    local f = io.open(AUTOFIT_FILE, "r")
    if not f then return true end
    local line = f:read("*l")
    f:close()
    return line ~= "0"
end

-- opts.center=true：水平+垂直居中（自动居中开关打开且本次触发允许时）
-- 默认：保持原位置（x、y 仅做屏幕边界收拢），不居中；退出沉浸恢复 16:9 也走默认，不触发居中
local function place(win, old, w, h, opts)
    opts = opts or {}
    local area = screenArea(win, old)
    local cx = math.floor(area.x + (area.w - w) / 2)
    local cy = math.floor(area.y + (area.h - h) / 2)
    local x = math.max(area.x + PAD, math.min(old.x, area.x + area.w - w - PAD))
    local y = math.max(area.y + PAD, math.min(old.y, area.y + area.h - h - PAD))
    if opts.center then
        x, y = cx, cy
    end
    return { x = x, y = y, w = w, h = h }
end

local function sameFrame(a, b)
    return a and b and a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

local function aligned(frame, vw, vh)
    local want = vw / vh
    return math.abs(frame.w / frame.h - want) / want < TOL
end

-- 所有触发源共用的贴合入口；allowCenter 仅在进入沉浸 / 用户调整大小时为 true
local function fit(win, vw, vh, remember, allowCenter, base)
    local current = frameOf(win)
    if not current then return end
    local centerNow = allowCenter and autoCenterOn()
    if aligned(current, vw, vh) then
        -- 已对齐：不缩放；仅在本次允许且开关打开时居中一次
        if not centerNow then return end
        local target = place(win, current, current.w, current.h, { center = true })
        if sameFrame(current, target) then return end
        lastApplied = { w = target.w, h = target.h }
        win:setFrame(target, 0.16)
        return
    end

    if not autoFitOn() then
        -- 自动贴合关闭：只保留可选的居中，不改变窗口尺寸和比例
        if not centerNow then return end
        local target = place(win, current, current.w, current.h, { center = true })
        if sameFrame(current, target) then return end
        lastApplied = { w = target.w, h = target.h }
        win:setFrame(target, 0.16)
        return
    end

    local w, h = fitSize(win, current, vw, vh, base)
    local target = place(win, current, w, h, { center = centerNow })
    if sameFrame(current, target) then return end

    local now = hs.timer.secondsSinceEpoch()
    if lastTarget and sameFrame(lastTarget, target) and (now - lastTargetAt) < RETRY_GAP then return end
    lastTarget, lastTargetAt = target, now

    if remember then lastFrame = { id = win:id(), frame = current } end
    lastApplied = { w = target.w, h = target.h }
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
    local target = place(win, old, w, h, { center = autoCenterOn() })
    lastApplied = { w = target.w, h = target.h }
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

-- 一次性恢复默认 16:9：只在请求变化时执行，恢复后不再自动贴合
local function handleReset()
    local f = io.open(RESET_FILE, "r")
    if not f then return end
    local req = f:read("*l")
    f:close()
    if not req or req == lastReset then return end
    lastReset = req
    local ww, hh = req:match("^(%d+) (%d+)")
    if not ww then return end
    local win = hongguoWindow()
    if not win then return end
    local current = frameOf(win)
    if not current then return end
    local w, h = tonumber(ww), tonumber(hh)
    if aligned(current, w, h) then return end
    -- 以当前（沉浸模式）窗口高度的 2/3 为新高度，按 16:9 推宽度；保持原位置，不居中
    local r = w / h
    local nh = math.floor(current.h * 2 / 3)
    local nw = math.floor(nh * r)
    if nw < MIN_W then nw = MIN_W; nh = math.floor(nw / r) end
    if nh < MIN_H then nh = MIN_H; nw = math.floor(nh * r) end
    local area = screenArea(win, current)
    local maxW, maxH = area.w - PAD * 2, area.h - PAD * 2
    if nw > maxW or nh > maxH then
        local sc = math.min(maxW / nw, maxH / nh)
        nw, nh = math.floor(nw * sc), math.floor(nh * sc)
    end
    local target = place(win, current, nw, nh)
    lastTarget, lastTargetAt = nil, 0
    lastSig, lastRatio = nil, nil
    lastApplied = { w = target.w, h = target.h }
    win:setFrame(target, 0.16)
end

-- ① 进入沉浸 / 比例变化才贴；进入时允许自动居中一次
local function poll()
    handleReset()
    local vw, vh = activeState()
    if not vw or vw <= 0 or vh <= 0 then
        inSession, centerPending = false, false
        lastSig, lastRatio = nil, nil
        lastSeenFrame, sawResize, resizeBase = nil, false, nil
        return
    end
    if not inSession then
        -- 从推荐页进入沉浸播放页：重置状态，本次允许居中和贴合一次
        inSession = true
        centerPending = true
        lastSig, lastRatio = nil, nil
        lastTarget, lastSeenFrame, sawResize, resizeBase = nil, nil, false, nil
    end
    local sig = vw .. "x" .. vh
    if sig == lastSig then return end
    local win = hongguoWindow()
    if not win then return end
    lastSig = sig
    local ratio = string.format("%.4f", vw / vh)
    if ratio == lastRatio then
        -- 同比例：仅进入时要贴/居中一次
        if centerPending then
            fit(win, vw, vh, true, true)
            centerPending = false
        end
        return
    end
    lastRatio = ratio
    lastTarget = nil -- 新比例：允许重新尝试
    local allowCenter = centerPending
    centerPending = false
    fit(win, vw, vh, true, allowCenter)
end

-- ② 只在用户调整窗口大小后停稳 0.5s 才复贴并允许居中一次；纯移动窗口不干预
local function watch()
    if not autoOn then return end
    if not inSession then return end
    local vw, vh = activeState()
    if not vw then lastSeenFrame, sawResize, resizeBase = nil, false, nil; return end
    local win = hongguoWindow()
    if not win then lastSeenFrame = nil; return end
    local now = hs.timer.secondsSinceEpoch()
    local f = frameOf(win)
    if not f then lastSeenFrame = nil; return end

    if not lastSeenFrame or not sameFrame(f, lastSeenFrame) then
        if lastSeenFrame and (f.w ~= lastSeenFrame.w or f.h ~= lastSeenFrame.h) then
            -- 本模块自己 setFrame 造成的尺寸变化不算用户调整
            local isSelf = lastApplied and lastApplied.w == f.w and lastApplied.h == f.h
            if not isSelf then
                if not sawResize then resizeBase = lastSeenFrame end
                sawResize = true
            end
        end
        lastSeenFrame, pendingSince = f, now
        return
    end
    if now - pendingSince < DEBOUNCE then return end
    if not sawResize then return end
    sawResize = false
    local base = resizeBase
    resizeBase = nil
    if win:isFullScreen() then return end
    fit(win, vw, vh, true, true, base)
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
