-- 鹤影 Rime Lua 插件
-- 职责：在输入法内部以零阻塞、零磁盘落盘的方式，把上屏文字、剩余编码与中英文状态
-- 追加到鹤影挂载的纯内存交换盘。鹤影未运行时直接跳过，不创建、不等待、不弹窗。
--
-- 事件协议（制表符分隔、单行、全部文本字段使用十六进制 UTF-8）：
--   <kind>\t<unix秒>\t<编码hex>\t<ascii 0|1>\t<上屏文字hex>\t<已选前缀文字hex>\t<已消耗编码长度>\t<按键代数>
-- kind: h=hello, u=编码/组合更新, c=上屏, o=中英文开关变化, s=候选选择快照
-- 按键代数：插件处理器每收到一次物理按下事件就递增；同一物理键事件内合成的
-- 后续事件（如 auto-select 的 Commit → Clear → set_input(rest)）携带相同代数，
-- 新物理按键递增。鹤影据此区分「部分上屏的剩余编码」与「新敲按键的新组合」。
-- select 快照的必要性：librime 的 Context::Select / ConfirmCurrentSelection 只触发
-- select_notifier——fluid_editor 下空格选字不产生 commit，部分选择也不产生 update。

local M = {}

local HOME = os.getenv("HOME") or ""
local IPC_DIR = HOME .. "/Library/Caches/com.honlnk.heying/ipc"
local HEARTBEAT_FILE = IPC_DIR .. "/heartbeat"
local EVENTS_FILE = IPC_DIR .. "/events.log"
local EVENTS_OVERFLOW = IPC_DIR .. "/events.overflow.log"
local MAX_EVENTS_BYTES = 65536
local HEARTBEAT_TIMEOUT = 5

-- 按键代数是全局单调计数器：librime-lua 对整个输入法服务只创建一个 Lua 实例，
-- 模块级状态被所有 session 共享，跨 session 共享代数反而保证归属判定一致。
local key_epoch = 0

local function now()
  return os.time()
end

local function hex_encode(value)
  if value == nil then
    return ""
  end
  local ok, text = pcall(tostring, value)
  if not ok or text == nil then
    return ""
  end
  local parts = {}
  for i = 1, #text do
    parts[#parts + 1] = string.format("%02x", string.byte(text, i))
  end
  return table.concat(parts)
end

local function read_heartbeat()
  local file = io.open(HEARTBEAT_FILE, "r")
  if not file then
    return nil
  end
  local ok, contents = pcall(file.read, file, "*a")
  file:close()
  if not ok or not contents then
    return nil
  end
  return tonumber(contents)
end

local function is_online()
  -- 每次事件都重新读取心跳，不再做跨秒缓存：
  -- 鹤影退出时会先删除心跳并锁住挂载点，缓存会让插件在退出后继续写入。
  local heartbeat = read_heartbeat()
  if heartbeat == nil then
    return false
  end
  return math.abs(now() - heartbeat) <= HEARTBEAT_TIMEOUT
end

-- 超过 64KB 时把当前日志原子改名为 overflow，再写新日志。
-- 读取方会先排空并删除 overflow；它存在期间不做第二次轮转，避免覆盖未读数据。
local function rotate_if_needed(file)
  local size = file:seek("end") or 0
  if size <= MAX_EVENTS_BYTES then
    return file
  end
  file:close()

  local pending = io.open(EVENTS_OVERFLOW, "r")
  if pending ~= nil then
    pending:close()
    return io.open(EVENTS_FILE, "a")
  end

  os.rename(EVENTS_FILE, EVENTS_OVERFLOW)
  return io.open(EVENTS_FILE, "a")
end

local function append_event(kind, code, ascii_mode, text, selected_text, consumed, epoch)
  if not is_online() then
    return
  end

  local line = table.concat({
    kind,
    tostring(now()),
    hex_encode(code or ""),
    ascii_mode and "1" or "0",
    hex_encode(text or ""),
    hex_encode(selected_text or ""),
    tostring(consumed or 0),
    tostring(epoch or 0)
  }, "\t"):gsub("\n", "") .. "\n"

  local file = io.open(EVENTS_FILE, "a")
  if not file then
    return
  end
  file = rotate_if_needed(file)
  if not file then
    return
  end
  pcall(file.write, file, line)
  file:close()
end

local function safe(value, fallback)
  if value == nil then
    return fallback
  end
  return value
end

local function ascii_mode(context)
  local ok, value = pcall(function()
    return context:get_option("ascii_mode")
  end)
  if ok then
    return value and true or false
  end
  return false
end

local function selected_prefix(context)
  local selected = ""
  local consumed = 0
  local ok = pcall(function()
    local composition = context.composition
    if composition == nil then
      return
    end
    local segmentation = composition:toSegmentation()
    if segmentation == nil then
      return
    end
    local segments = segmentation:get_segments()
    if segments == nil then
      return
    end
    for _, segment in ipairs(segments) do
      local status = segment.status
      if status == "kSelected" or status == "kConfirmed" then
        local candidate = segment:get_selected_candidate()
        if candidate ~= nil then
          selected = selected .. safe(candidate.text, "")
        end
        local finish = segment._end or 0
        if finish > consumed then
          consumed = finish
        end
      end
    end
  end)
  if not ok then
    return "", 0
  end
  return selected, consumed
end

local function on_update(context)
  local ok = pcall(function()
    local code = context.input or ""
    local ascii = ascii_mode(context)
    local selected, consumed = selected_prefix(context)
    append_event("u", code, ascii, "", selected, consumed, key_epoch)
  end)
  if not ok then
    -- 输入法内部的任何异常都不能冒泡到引擎。
    return
  end
end

-- 只读快照：Context::Select / ConfirmCurrentSelection 只触发 select_notifier，
-- 部分选择可继续组合而不产生 update / commit。回调内任何异常都被隔离。
local function on_select(context)
  pcall(function()
    local code = context.input or ""
    local ascii = ascii_mode(context)
    local selected, consumed = selected_prefix(context)
    append_event("s", code, ascii, "", selected, consumed, key_epoch)
  end)
end

local function on_commit(context)
  pcall(function()
    local code = context.input or ""
    local ascii = ascii_mode(context)
    local text = ""
    local text_ok, commit_text = pcall(function()
      return context:get_commit_text()
    end)
    if text_ok and commit_text ~= nil then
      text = commit_text
    end
    if text == "" and code == "" then
      return
    end
    append_event("c", code, ascii, text, "", 0, key_epoch)
  end)
end

local function on_option(context, option)
  if option ~= "ascii_mode" then
    return
  end
  pcall(function()
    local code = context.input or ""
    append_event("o", code, ascii_mode(context), "", "", 0, key_epoch)
  end)
end

local function connect(target, name, callback, store)
  local ok, handle = pcall(function()
    return target[name]:connect(callback)
  end)
  if ok and handle ~= nil then
    store[#store + 1] = handle
  end
end

local function disconnect_all(connections)
  for _, handle in ipairs(connections or {}) do
    pcall(function()
      handle:disconnect()
    end)
  end
end

function M.init(env)
  -- librime-lua 为每个 lua_processor 组件实例创建独立的 env 表：每个 Squirrel
  -- 输入客户端（App）都有自己的 session / engine / context，各自调用一次 init。
  -- 连接句柄必须挂在 env 上而不是模块级——模块级状态被所有 session 共享，
  -- 第二个 session 的 init 会把第一个 session 的回调全部断开，其事件静默丢失；
  -- 任一 controller 销毁时的 fini 也只应断开自己的回调。
  -- 同一 env 重复 init（部署刷新）时先断开本实例旧回调，避免重复上报。
  if env.connections ~= nil then
    disconnect_all(env.connections)
  end
  env.connections = {}
  local ok, context = pcall(function()
    return env.engine.context
  end)
  if not ok or context == nil then
    return
  end

  connect(context, "update_notifier", function(ctx)
    on_update(ctx)
  end, env.connections)
  connect(context, "commit_notifier", function(ctx)
    on_commit(ctx)
  end, env.connections)
  connect(context, "select_notifier", function(ctx)
    on_select(ctx)
  end, env.connections)
  connect(context, "option_update_notifier", function(ctx, option)
    on_option(ctx, option)
  end, env.connections)

  -- 部署 / 引擎启动时上报一次 hello（携带进行中组合的已选前缀），让鹤影知道
  -- 插件已生效；离线时自动跳过。
  pcall(function()
    local selected, consumed = selected_prefix(context)
    append_event("h", context.input or "", ascii_mode(context), "", selected, consumed, key_epoch)
  end)
end

-- librime-lua 组件销毁时以 fini(env) 调用（lua_gears.cc：void_call(fini_, env_)）。
function M.fini(env)
  if env == nil or env.connections == nil then
    return
  end
  disconnect_all(env.connections)
  env.connections = nil
end

function M.func(key, _env)
  -- kNoop：只观察，不拦截任何按键。本处理器经 "@before 0" 注入到用户 processors
  -- 列表首位；librime 还会在整条处理器链最前插入 Switcher（其热键在到达本处理器
  -- 之前被消费，这类按键不产生组合事件、不递增代数）。每个经过这里的物理按下
  -- 事件递增按键代数，供事件归属判定。
  pcall(function()
    if not key:release() then
      key_epoch = key_epoch + 1
    end
  end)
  return 2
end

return M
