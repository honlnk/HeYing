-- 鹤影 Rime Lua 插件
-- 职责：在输入法内部以零阻塞、零磁盘落盘的方式，把上屏文字、剩余编码与中英文状态
-- 追加到鹤影挂载的纯内存交换盘。鹤影未运行时直接跳过，不创建、不等待、不弹窗。
--
-- 事件协议（制表符分隔、单行、全部文本字段使用十六进制 UTF-8）：
--   <kind>\t<unix秒>\t<编码hex>\t<ascii 0|1>\t<上屏文字hex>\t<已选前缀文字hex>\t<已消耗编码长度>
-- kind: h=hello, u=编码/组合更新, c=上屏, o=中英文开关变化

local M = {}

local HOME = os.getenv("HOME") or ""
local IPC_DIR = HOME .. "/Library/Caches/com.honlnk.heying/ipc"
local HEARTBEAT_FILE = IPC_DIR .. "/heartbeat"
local EVENTS_FILE = IPC_DIR .. "/events.log"
local MAX_EVENTS_BYTES = 65536
local HEARTBEAT_CHECK_INTERVAL = 2
local HEARTBEAT_TIMEOUT = 5

local cached_online = false
local last_heartbeat_check = 0
local connections = {}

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
  local current = now()
  if current - last_heartbeat_check < HEARTBEAT_CHECK_INTERVAL then
    return cached_online
  end
  last_heartbeat_check = current

  local heartbeat = read_heartbeat()
  if heartbeat == nil then
    cached_online = false
    return false
  end
  cached_online = math.abs(current - heartbeat) <= HEARTBEAT_TIMEOUT
  return cached_online
end

local function append_event(kind, code, ascii_mode, text, selected_text, consumed)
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
    tostring(consumed or 0)
  }, "\t"):gsub("\n", "") .. "\n"

  local file = io.open(EVENTS_FILE, "a")
  if not file then
    return
  end
  local size = file:seek("end") or 0
  if size > MAX_EVENTS_BYTES then
    file:close()
    file = io.open(EVENTS_FILE, "w")
    if not file then
      return
    end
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
    append_event("u", code, ascii, "", selected, consumed)
  end)
  if not ok then
    -- 输入法内部的任何异常都不能冒泡到引擎。
    return
  end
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
    append_event("c", code, ascii, text, "", 0)
  end)
end

local function on_option(context, option)
  if option ~= "ascii_mode" then
    return
  end
  pcall(function()
    local code = context.input or ""
    append_event("o", code, ascii_mode(context), "", "", 0)
  end)
end

local function connect(target, name, callback)
  local ok, handle = pcall(function()
    return target[name]:connect(callback)
  end)
  if ok and handle ~= nil then
    connections[#connections + 1] = handle
  end
end

function M.init(env)
  connections = {}
  local ok, context = pcall(function()
    return env.engine.context
  end)
  if not ok or context == nil then
    return
  end

  connect(context, "update_notifier", function(ctx)
    on_update(ctx)
  end)
  connect(context, "commit_notifier", function(ctx)
    on_commit(ctx)
  end)
  connect(context, "option_update_notifier", function(ctx, option)
    on_option(ctx, option)
  end)

  -- 部署 / 引擎启动时上报一次 hello，让鹤影知道插件已生效；离线时自动跳过。
  pcall(function()
    append_event("h", context.input or "", ascii_mode(context), "", "", 0)
  end)
end

function M.fini()
  for _, handle in ipairs(connections) do
    pcall(function()
      handle:disconnect()
    end)
  end
  connections = {}
end

function M.func(_key, _env)
  -- kNoop：只观察，不拦截任何按键。
  return 2
end

return M
