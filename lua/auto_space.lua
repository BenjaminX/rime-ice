-- 中英文混输自动加空格（盘古之白）
-- 用法：engine/processors 第一位加入 - lua_processor@*auto_space
--
-- 覆盖两种输入路径：
--   1. 经 Rime 上屏的内容（中文候选、melt_eng 英文候选、Shift/回车上屏的编码、标点）
--      → 通过 commit_notifier（group 0，先于引擎真正上屏执行）在前面补一个空格
--   2. 英文模式（ascii_mode）下直接敲进 App 的字母
--      → 在 processor 里拦截首个字母，连同空格一起上屏
--
-- 规则：只在「中文 ↔ 英文字母」交界处加空格；数字、标点、空格、回车等都会重置状态。
-- 局限：Rime 感知不到鼠标点击、切换窗口，此后第一次输入可能多出一个空格。

local M = {}

local CJK_HEAD = "^[\228-\233][\128-\191][\128-\191]"
local CJK_TAIL = "[\228-\233][\128-\191][\128-\191]$"

local function kind_of_head(s)
    if s:find(CJK_HEAD) then return "cn" end
    if s:find("^%a") then return "en" end
    return nil
end

local function kind_of_tail(s)
    if s:find(CJK_TAIL) then return "cn" end
    if s:find("%a$") then return "en" end
    return nil
end

local function need_space(prev, cur)
    return (prev == "cn" and cur == "en") or (prev == "en" and cur == "cn")
end

function M.init(env)
    env.last = nil -- 上一次上屏内容末尾的类型："cn" | "en" | nil
    local ctx = env.engine.context
    -- group 0：grouped slot 先于引擎自身（未分组）的 commit 回调执行，
    -- 此时 commit_text(" ") 会排在真正的上屏文字之前
    env.conn = ctx.commit_notifier:connect(function(c)
        local text = c:get_commit_text()
        if not text or text == "" then return end
        if need_space(env.last, kind_of_head(text)) then
            env.engine:commit_text(" ")
        end
        env.last = kind_of_tail(text)
    end, 0)
end

function M.fini(env)
    if env.conn then env.conn:disconnect() end
end

function M.func(key, env)
    if key:release() then return 2 end

    local code = key.keycode
    -- 纯修饰键（Shift/Ctrl/Alt/Cmd/Caps 等）不影响状态，Shift 切换中英时不能重置
    if code >= 0xffe1 and code <= 0xffee then return 2 end

    local ctx = env.engine.context
    if ctx:is_composing() then return 2 end -- 组字中的按键，交给 commit_notifier 处理

    if key:ctrl() or key:alt() or key:super() then
        env.last = nil
        return 2
    end

    local is_letter = (code >= 0x41 and code <= 0x5a) or (code >= 0x61 and code <= 0x7a)

    if ctx:get_option("ascii_mode") then
        if is_letter then
            if env.last == "cn" then
                env.engine:commit_text(" " .. string.char(code))
                env.last = "en"
                return 1
            end
            env.last = "en"
        else
            env.last = nil -- 空格、数字、符号、回车、退格、方向键等
        end
        return 2
    end

    -- 中文模式：字母会进入组字，由 commit_notifier 处理；
    -- 其余直接发给 App 的键（空格、回车、退格、方向键、数字）重置状态。
    -- 标点由 punctuator 经 commit 上屏，commit_notifier 会再更新状态。
    if not is_letter then
        env.last = nil
    end
    return 2
end

return M
