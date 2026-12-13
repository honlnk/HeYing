-- 测试用 Rime Lua 上下文模拟器。只用于验证 heying_notifier.lua 的跨进程行为。
-- 用法: lua mock_rime.lua <typing|burst|double-init|select|hello-with-prefix|
--                            hello-only|multi-session|confirmed-select> ；
-- HOME 指向隔离的假用户目录，HEYING_LUA_DIR 指向仓库 Resources/rime。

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

-- librime 里每个 Squirrel 输入客户端都有独立的 session / engine / context；
-- 模拟器以工厂构造多个互不相干的上下文（multi-session 模式使用）。
local function make_context()
  local ctx = {
    input = "",
    ascii = false,
    commit_text = "",
    update_notifier = notifier(),
    commit_notifier = notifier(),
    select_notifier = notifier(),
    option_update_notifier = notifier(),
    composition = nil
  }
  function ctx:get_option(name)
    if name == "ascii_mode" then
      return self.ascii
    end
    return false
  end
  function ctx:get_commit_text()
    return self.commit_text
  end
  return ctx
end

local context = make_context()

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

-- status 对应 librime SegmentStatus 的 Lua 字符串（kVoid/kGuess/kSelected/kConfirmed）。
-- fluid_editor 完整选字后 OnSelect 将段置为 kConfirmed 且只触发 select_notifier。
local function segment(text, finish, status)
  return {
    status = status or "kSelected",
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

-- 真实 Context::Commit() 的序列是 commit_notifier → Clear()（空组合 update）。
-- burst 模式刻意只用 fire_commit 测「缺 Clear」语义；需要真实序列时用本函数。
local function fire_commit_with_clear(text, code, ascii)
  fire_commit(text, code, ascii)
  fire_update("", ascii, nil, 0)
end

-- 模拟一次物理按键按下：走插件处理器入口，驱动按键代数递增。
local function press_key()
  plugin.func({ release = function()
    return false
  end }, env)
end

-- 模拟 Context::Select / ConfirmCurrentSelection：只触发 select_notifier。
local function fire_select(code, ascii, selected, consumed, status)
  context.input = code or ""
  context.ascii = ascii and true or false
  if selected ~= nil and selected ~= "" then
    set_composition({ segment(selected, consumed or #code, status) })
  else
    set_composition(nil)
  end
  context.select_notifier:fire(context)
end

local function fire_option(ascii)
  context.ascii = ascii and true or false
  context.option_update_notifier:fire(context, "ascii_mode")
end

-- 除 multi-session（自管两个独立 env / context）外，其余模式对应单一 session：
-- 引擎创建组件实例时调用一次 init。
if mode ~= "multi-session" then
  plugin.init(env)
end

if mode == "typing" then
  fire_update("heyk", false, "鹤", 2)
  fire_select("heyk", false, "鹤", 2)
  fire_commit_with_clear("鹤影", "heyk", false)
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
elseif mode == "select" then
  -- 模拟 fluid_editor 的选择路径：物理按键推进代数，组合中重复初始化
  -- 产生携带已选前缀的 hello，随后只有 select 快照而没有 commit。
  press_key()
  press_key()
  fire_select("he", false, "鹤", 2)
  press_key()
  fire_update("y", false, nil, 0)
elseif mode == "hello-with-prefix" then
  -- 组合进行中重新部署：hello 携带已选前缀与已消耗长度。
  fire_select("he", false, "鹤", 2)
  plugin.init(env)
elseif mode == "hello-only" then
  -- init 已经写入 hello；不再触发其他事件。
elseif mode == "multi-session" then
  -- 两个 App 并存：各自 session / engine / context / env（librime-lua 为每个
  -- lua_processor 组件实例创建独立 env 并各调用一次 init）。第二个 session 的
  -- init 不得断开第一个 session 的回调；任一 session 退出只断自己的回调。
  local contextA = make_context()
  local contextB = make_context()
  local envA = { engine = { context = contextA } }
  local envB = { engine = { context = contextB } }
  plugin.init(envA)
  plugin.init(envB)
  -- App A 打字：不能因为 B 的 init 而静默。
  contextA.input = "ni"
  contextA.update_notifier:fire(contextA)
  -- App A 退出（controller deinit → fini(env)）：只能断 A 自己的回调。
  plugin.fini(envA)
  -- App B 随后上屏：事件必须照常上报。
  contextB.input = "hao"
  contextB.commit_text = "好"
  contextB.commit_notifier:fire(contextB)
  plugin.fini(envB)
  return
elseif mode == "confirmed-select" then
  -- fluid_editor 完整选字：OnSelect 将段置为 kConfirmed 且只触发 select_notifier，
  -- 快照必须同样携带已选前缀与已消耗长度。
  fire_select("heyk", false, "鹤影", 4, "kConfirmed")
else
  io.stderr:write("unknown mode: " .. mode .. "\n")
  os.exit(3)
end

plugin.fini(env)
