-- Copyright (c) 2026-2027 Steven Stogrin and THEORY. MIT licence, see LICENSE in the source repository.
-- Simulated controller smoke test for the My Leviton drivers (Lua 5.1, like Control4).
-- Run from the repo root:  lua src/test_harness.lua
-- Loads each driver with a fake C4 API, starts it, and checks the GitHub updater and
-- Driver Hub add-ons, the bridge lookup in the device drivers, and the main actions.

local ROOT = (arg and arg[1]) or 'src'
local failures, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then failures = failures + 1; print('FAIL: ' .. msg) end
end

local function readFile(p)
  local f = assert(io.open(p, 'r'), 'cannot open ' .. p)
  local s = f:read('*a'); f:close(); return s
end

-- default property values from driver.xml
local function xmlDefaults(xml)
  local props = {}
  for block in xml:gmatch('<property>(.-)</property>') do
    local name = block:match('<name>(.-)</name>')
    local def = block:match('<default>(.-)</default>') or ''
    if name then props[name] = def end
  end
  return props
end

local function newController(dir, file, deviceId)
  local env = setmetatable({}, { __index = _G })
  env._G = env
  local sim = { hidden = {}, props = {}, sent = {}, timers = {}, printed = {}, urls = 0, devicesByFile = {}, proxiesByName = {} }
  local xml = readFile(dir .. '/driver.xml')
  env.Properties = xmlDefaults(xml)
  env.PersistData = {}
  env.print = function(...)
    local t = {}
    for i = 1, select('#', ...) do t[#t + 1] = tostring((select(i, ...))) end
    sim.printed[#sim.printed + 1] = table.concat(t, ' ')
  end
  local function timer(ms, fn, rep)
    local t = { ms = ms, fn = fn, rep = rep, live = true }
    function t:Cancel() self.live = false end
    sim.timers[#sim.timers + 1] = t
    return t
  end
  local urlObj = {}
  urlObj.__index = urlObj
  function urlObj:SetOptions() return self end
  function urlObj:OnDone(fn) self.done = fn; return self end
  function urlObj:Custom() sim.urls = sim.urls + 1; return self end
  function urlObj:Get() sim.urls = sim.urls + 1; return self end
  local C4 = {
    GetDeviceID = function() return deviceId end,
    GetDriverFileName = function() return file end,
    UpdateProperty = function(_, n, v) env.Properties[n] = tostring(v); sim.props[n] = tostring(v) end,
    UpdatePropertyList = function() end,
    SetTimer = function(_, ms, fn, rep) return timer(ms, fn, rep) end,
    SendToDevice = function(_, id, cmd, params) sim.sent[#sim.sent + 1] = { id = id, cmd = cmd, params = params or {} } end,
    GetDevicesByC4iName = function(_, name) return sim.devicesByFile[name] or {} end,
    GetProxyDevicesByName = function(_, name) return sim.proxiesByName[name] or {} end,
    GetBoundProviderDevice = function() return 0 end,
    url = function() return setmetatable({}, urlObj) end,
    GetTime = function() return os.time() * 1000 end,
    SetPropertyAttribs = function(_, n, a) sim.hidden[n] = (a == 1) or nil end,
  }
  setmetatable(C4, { __index = function() return function() end end })
  env.C4 = C4
  env.require = function(name)
    local chunk = assert(loadstring(readFile(dir .. '/' .. name .. '.lua'), name))
    setfenv(chunk, env)
    return chunk()
  end
  local chunk = assert(loadstring(readFile(dir .. '/driver.lua'), file))
  setfenv(chunk, env)
  chunk()
  sim.env = env
  function sim.fire(ms)  -- run every live timer due within ms
    for _, t in ipairs(sim.timers) do
      if t.live and t.ms <= ms then
        if not t.rep then t.live = false end
        local ok, e = pcall(t.fn, t)
        if not ok then check(false, file .. ' timer error: ' .. tostring(e)) end
      end
    end
  end
  function sim.lastSent(cmd)
    for i = #sim.sent, 1, -1 do if sim.sent[i].cmd == cmd then return sim.sent[i] end end
  end
  return sim
end

local HUB = 900
local DRIVERS = {
  { dir = 'bridge',  file = 'my_leviton_bridge.c4z',     actions = { 'status_report', 'devices_report' } },
  { dir = 'breaker', file = 'leviton_smart_breaker.c4z', actions = { 'device_report' } },
  { dir = 'outlet',  file = 'leviton_smart_outlet.c4z',  actions = { 'device_report' } },
  { dir = 'dimmer',  file = 'leviton_smart_dimmer.c4z',  actions = { 'device_report' } },
  { dir = 'fan',     file = 'leviton_smart_fan.c4z',     actions = { 'device_report' } },
}

for n, d in ipairs(DRIVERS) do
  local sim = newController(ROOT .. '/' .. d.dir, d.file, 100 + n)
  local env = sim.env
  local name = d.dir
  local ok, e = pcall(function()
    if env.OnDriverInit then env.OnDriverInit() end
    env.OnDriverLateInit()
  end)
  check(ok, name .. ' start: ' .. tostring(e))

  -- version: YYYY.MM.DD.N in Lua, YYYYMMDDNN in driver.xml
  check(tostring(env.DRIVER_VERSION):match('^%d%d%d%d%.%d%d%.%d%d%.%d+$') ~= nil, name .. ' DRIVER_VERSION format')
  local y, m, dd, b = env.DRIVER_VERSION:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$')
  local xmlVer = readFile(ROOT .. '/' .. d.dir .. '/driver.xml'):match('<version>(%d+)</version>')
  check(xmlVer == string.format('%s%s%s%02d', y, m, dd, tonumber(b)), name .. ' xml version ' .. tostring(xmlVer) .. ' matches ' .. env.DRIVER_VERSION)
  check(env.Properties['Current Version'] == env.DRIVER_VERSION, name .. ' Current Version property')
  check(env.Properties['Driver Version'] == nil, name .. ' old Driver Version property removed')
  check(env.UPDATE_REPO == 'theoryav/control4-leviton', name .. ' update repo')
  check(env.TheoryUpdater and env.TheoryUpdater.cfg and env.TheoryUpdater.cfg.file == d.file, name .. ' updater file name')

  -- updater action goes to the add-on, not the driver
  ok, e = pcall(env.ExecuteCommand, 'LUA_ACTION', { ACTION = 'UpdCheck' })
  check(ok, name .. ' UpdCheck: ' .. tostring(e))
  check(sim.urls >= 1, name .. ' UpdCheck requests releases.json')

  -- Driver Hub: hello -> register with our actions; run each action
  sim.sent = {}
  env.ExecuteCommand('HUB_HELLO', { HUB = tostring(HUB), CAPTURE = '1' })
  local reg = sim.lastSent('HUB_REGISTER')
  local st = sim.lastSent('HUB_STATE')
  check(reg and reg.id == HUB, name .. ' registers with hub')
  for _, a in ipairs(d.actions) do
    check(reg and reg.params.DATA:find('"' .. a .. '"', 1, true) ~= nil, name .. ' offers ' .. a)
    sim.sent = {}
    env.ExecuteCommand('HUB_RUN_ACTION', { HUB = tostring(HUB), REQ = 'r1', ACTION = a, ARGS = '{}' })
    local res = sim.lastSent('HUB_ACTION_RESULT')
    check(res and res.params.OK == '1', name .. ' ' .. a .. ' succeeds')
    check(res and not tostring(res.params.DATA):lower():find('password', 1, true), name .. ' ' .. a .. ' has no password field')
  end
  check(reg and reg.params.DATA:find('update_check', 1, true) ~= nil, name .. ' offers update actions through hub')
  check(st ~= nil, name .. ' pushes state on hello')

  -- debug lines reach the hub while it listens, but are not printed with Debug Mode Off
  sim.printed, sim.sent = {}, {}
  env.dbg('hello', 'hub')
  sim.fire(1500)
  check(sim.lastSent('HUB_LOG') ~= nil, name .. ' dbg forwarded to hub while capturing')
  check(#sim.printed == 0, name .. ' dbg not printed while Debug Mode is Off')
  env.Properties['Debug Mode'] = 'On'
  env.dbg('now printed')
  check(#sim.printed == 1, name .. ' dbg printed while Debug Mode is On')

  -- Debug Mode auto-off is 10 minutes
  env.OnPropertyChanged('Debug Mode')
  local found10 = false
  for _, t in ipairs(sim.timers) do if t.live and t.ms == 10 * 60 * 1000 then found10 = true end end
  check(found10, name .. ' Debug Mode 10 minute timer')

  -- non-hub commands still reach the driver
  if d.dir == 'bridge' then
    sim.printed = {}
    ok, e = pcall(env.ExecuteCommand, 'LUA_ACTION', { ACTION = 'PrintBreakers' })
    check(ok and #sim.printed >= 1, name .. ' Print Devices still works: ' .. tostring(e))
  else
    -- bridge lookup: new file name first, old name as fallback
    env.B = env.B; local state = env.B or env.O
    state.helloBridge = nil
    sim.devicesByFile['my_leviton_bridge.c4z'] = { [555] = 'My Leviton Bridge' }
    check(env.FindBridge() == 555, name .. ' finds my_leviton_bridge.c4z')
    sim.devicesByFile['my_leviton_bridge.c4z'] = nil
    sim.devicesByFile['theory_my_leviton_bridge.c4z'] = { [444] = 'My Leviton Bridge' }
    check(env.FindBridge() == 444, name .. ' still finds theory_my_leviton_bridge.c4z')
    sim.devicesByFile['theory_my_leviton_bridge.c4z'] = nil
    sim.devicesByFile['my_leviton_bridge.c4z'] = { [555] = 'My Leviton Bridge' }
    sim.sent = {}
    ok, e = pcall(env.ExecuteCommand, 'LUA_ACTION', { ACTION = 'Turn On' })
    check(ok, name .. ' Turn On action runs: ' .. tostring(e))
  end
end

-- Settings the current choices leave unused are hidden (and come back)
do
  local sim = newController(ROOT .. '/breaker', 'leviton_smart_breaker.c4z', 150)
  local env = sim.env
  env.OnDriverInit(); env.OnDriverLateInit()
  check(sim.hidden['Allow Remote On'], 'hide: Allow Remote On hidden for Gen 1 (Auto, no cloud data yet)')
  check(sim.hidden['LED Low Power Color'] and sim.hidden['LED High Power Color'] and not sim.hidden['LED On Color'],
    'hide: power level colours hidden while LED Mode is On/Off')
  env.Properties['LED Mode'] = 'Power Levels'; env.OnPropertyChanged('LED Mode')
  check(not sim.hidden['LED Medium Power Color'] and sim.hidden['LED On Color'], 'hide: Power Levels shows level colours, hides On colour')
  env.Properties['Breaker Generation'] = 'Gen 2 (remote off and on)'; env.OnPropertyChanged('Breaker Generation')
  check(not sim.hidden['Allow Remote On'], 'hide: Allow Remote On shown for Gen 2')
  check(sim.hidden['Stable Days'], 'hide: Stable Days hidden while Automatic Updates is Off')
  env.Properties['Automatic Updates'] = 'On'; env.OnPropertyChanged('Automatic Updates')
  check(not sim.hidden['Stable Days'], 'hide: Stable Days shown with Automatic Updates On')
end

print(string.format('%d checks, %d failed', checks, failures))
if failures > 0 then os.exit(1) end
