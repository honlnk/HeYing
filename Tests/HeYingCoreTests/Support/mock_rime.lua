-- 测试用 Rime Lua 上下文模拟器。只用于验证 heying_notifier.lua 的跨进程行为。
-- 用法: lua mock_rime.lua <typing|burst|option> ；HOME 指向隔离的假用户目录，
-- HEYING_LUA_DIR 指向仓库 Resources/rime。

local mode = arg[1] or "typing"
local luaDir = os.getenv("HEYING_LUA_DIR")
if luaDir == nil or luaDir == "" then
  io.stderr:write("HEYING_LUA_DIR missing\n")
  os.exit(2)
end
package.path = luaDir .. "/?.lua;" .. package.path

local plugin = require("heying_notifier")

local function notifier()
  local n = { callbacks = {} }
  function n:connect(callback)
    table.insert(self.callbacks, callback)
    return {
      disconnect = function()
        for index, current in ipairs(self.callbacks) do
          if current == callback then
            table.remove(self.callbacks, index)
            break
          end
        end
      end
    }
  end
  function n:fire(...)
    local arguments = { ... }
    -- 复制一份，避免回调内断开连接时扰动遍历。
    local snapshot = {}
    for index, callback in ipairs(self.callbacks) do
      snapshot[index] = callback
    end
    for _, callback in ipairs(snapshot) do
      callback(table.unpack(arguments))
    end
  end
  return n
end

local context = {
  input = "",
  ascii = false,
  commit_text = "",
  update_notifier = notifier(),
  commit_notifier = notifier(),
  option_update_notifier = notifier(),
  composition = nil
}

function context:get_option(name)
  if name == "ascii_mode" then
    return self.ascii
  end
  return false
end

function context:get_commit_text()
  return self.commit_text
end

local env = { engine = { context = context } }

local function set_composition(segments)
  if segments == nil then
    context.composition = nil
    return
  end
  context.composition = {
    toSegmentation = function()
      return {
        get_segments = function()
          return segments
        end
      }
    end
  }
end

local function segment(text, finish)
  return {
    status = "kSelected",
    _end = finish,
    get_selected_candidate = function()
      return { text = text }
    end
  }
end

local function fire_update(code, ascii, selected, consumed)
  context.input = code or ""
  context.ascii = ascii and true or false
  if selected ~= nil and selected ~= "" then
    set_composition({ segment(selected, consumed or #code) })
  else
    set_composition(nil)
  end
  context.update_notifier:fire(context)
end

local function fire_commit(text, code, ascii)
  context.input = code or ""
  context.ascii = ascii and true or false
  context.commit_text = text or ""
  context.commit_notifier:fire(context)
end

local function fire_option(ascii)
  context.ascii = ascii and true or false
  context.option_update_notifier:fire(context, "ascii_mode")
end

plugin.init(env)

if mode == "typing" then
  fire_update("heyk", false, "鹤", 2)
  fire_commit("鹤影", "heyk", false)
  fire_update("", false, nil, 0)
  fire_option(true)
  fire_commit("abc", "", true)
elseif mode == "burst" then
  for _ = 1, 800 do
    fire_commit("鹤影", "heyk", false)
  end
elseif mode == "double-init" then
  -- 模拟重复部署 / 重复初始化；未断开旧 notifier 时同一次提交会被上报两次。
  plugin.init(env)
  fire_commit("鹤影", "heyk", false)
elseif mode == "hello-only" then
  -- init 已经写入 hello；不再触发其他事件。
else
  io.stderr:write("unknown mode: " .. mode .. "\n")
  os.exit(3)
end

plugin.fini()
