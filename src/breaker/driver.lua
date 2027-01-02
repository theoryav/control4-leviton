-- Copyright (c) 2026-2027 Steven Stogrin and THEORY. MIT licence, see LICENSE in the source repository.
---------------------------------------------------------------------------
-- Minimal JSON encode/decode (pure Lua 5.1). JSON null decodes to JSON.null
-- (a sentinel) so "field present but null" can be told apart from missing.
---------------------------------------------------------------------------
JSON = { null = setmetatable({}, { __tostring = function() return 'null' end }) }

do
  local escapes = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
                    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

  local function encStr(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
      return escapes[c] or string.format('\\u%04x', c:byte())
    end) .. '"'
  end

  local function isArray(t)
    local n = 0
    for k in pairs(t) do
      if type(k) ~= 'number' or k < 1 or math.floor(k) ~= k then return false end
      n = n + 1
    end
    return n == #t
  end

  local function enc(v)
    local tv = type(v)
    if v == nil or v == JSON.null then return 'null'
    elseif tv == 'boolean' then return tostring(v)
    elseif tv == 'number' then
      if v ~= v or v == math.huge or v == -math.huge then return 'null' end
      if math.floor(v) == v and math.abs(v) < 1e15 then return string.format('%.0f', v) end
      return string.format('%.10g', v)
    elseif tv == 'string' then return encStr(v)
    elseif tv == 'table' then
      local out = {}
      if next(v) ~= nil and isArray(v) then
        for i = 1, #v do out[i] = enc(v[i]) end
        return '[' .. table.concat(out, ',') .. ']'
      end
      for k, val in pairs(v) do out[#out + 1] = encStr(tostring(k)) .. ':' .. enc(val) end
      return '{' .. table.concat(out, ',') .. '}'
    end
    return 'null'
  end
  JSON.encode = enc

  local function utf8(cp)
    if cp < 0x80 then return string.char(cp)
    elseif cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
    else return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64) end
  end

  function JSON.decode(s)
    if type(s) ~= 'string' then return nil end
    local pos = 1
    local function ws() pos = s:find('[^ \t\r\n]', pos) or (#s + 1) end
    local val
    local function err(m) error('JSON: ' .. m .. ' at ' .. pos, 0) end
    local function str()
      pos = pos + 1
      local buf = {}
      while true do
        local c = s:sub(pos, pos)
        if c == '' then err('unterminated string') end
        if c == '"' then pos = pos + 1; break end
        if c == '\\' then
          local e = s:sub(pos + 1, pos + 1)
          local map = { b = '\b', f = '\f', n = '\n', r = '\r', t = '\t' }
          if e == 'u' then
            buf[#buf + 1] = utf8(tonumber(s:sub(pos + 2, pos + 5), 16) or 63)
            pos = pos + 6
          else
            buf[#buf + 1] = map[e] or e
            pos = pos + 2
          end
        else
          local stop = s:find('["\\]', pos) or (#s + 1)
          buf[#buf + 1] = s:sub(pos, stop - 1)
          pos = stop
        end
      end
      return table.concat(buf)
    end
    function val()
      ws()
      local c = s:sub(pos, pos)
      if c == '{' then
        local t = {}
        pos = pos + 1; ws()
        if s:sub(pos, pos) == '}' then pos = pos + 1; return t end
        while true do
          ws()
          if s:sub(pos, pos) ~= '"' then err('expected key') end
          local k = str(); ws()
          if s:sub(pos, pos) ~= ':' then err('expected :') end
          pos = pos + 1
          t[k] = val(); ws()
          local d = s:sub(pos, pos); pos = pos + 1
          if d == '}' then return t end
          if d ~= ',' then err('expected , or }') end
        end
      elseif c == '[' then
        local t = {}
        pos = pos + 1; ws()
        if s:sub(pos, pos) == ']' then pos = pos + 1; return t end
        while true do
          t[#t + 1] = val(); ws()
          local d = s:sub(pos, pos); pos = pos + 1
          if d == ']' then return t end
          if d ~= ',' then err('expected , or ]') end
        end
      elseif c == '"' then return str()
      elseif s:sub(pos, pos + 3) == 'true' then pos = pos + 4; return true
      elseif s:sub(pos, pos + 4) == 'false' then pos = pos + 5; return false
      elseif s:sub(pos, pos + 3) == 'null' then pos = pos + 4; return JSON.null
      else
        local num = s:match('^-?%d+%.?%d*[eE]?[-+]?%d*', pos)
        if not num or num == '' then err('unexpected character') end
        pos = pos + #num
        return tonumber(num)
      end
    end
    local ok, res = pcall(val)
    if ok then return res end
    return nil, res
  end
end

-- Value helpers: treat JSON null like nil
function jv(v) if v == JSON.null then return nil end return v end
function idstr(v)
  v = jv(v)
  if v == nil then return nil end
  if type(v) == 'number' then return string.format('%.0f', v) end
  return tostring(v)
end
---------------------------------------------------------------------------
-- Leviton Smart Breaker - THEORY
-- One instance per breaker. Appears as a Light V2 switch:
--   Off = remote trip, On = remote on (Gen 2 breakers only).
-- All cloud traffic goes through the "My Leviton Bridge" driver.
---------------------------------------------------------------------------
DRIVER_VERSION = '2027.01.01.2'
UPDATE_REPO = 'theoryav/control4-leviton'
require('hub_reporter')
require('theory_updater')
BRIDGE_C4Z = 'my_leviton_bridge.c4z'
OLD_BRIDGE_C4Z = 'theory_my_leviton_bridge.c4z'  -- name used up to bridge 2.3.2
PROXY = 5001
BTN_TOP, BTN_BOTTOM, BTN_TOGGLE = 300, 301, 302
TRIG_LOW, TRIG_MED, TRIG_HIGH = 310, 311, 312

B = {
  bridge = nil,          -- bridge device id (number)
  breakerId = '',
  data = nil,            -- last LEV_UPDATE payload
  on = nil,              -- nil until first update
  bridgeOnline = false,
  labels = {}, ids = {},
  lastCmds = {},
  lastPush = {},         -- de-dupe keypad presses
  aboveThreshold = nil,
  powerLevel = nil,      -- 'LOW' | 'MEDIUM' | 'HIGH'
  regTimer = nil,
}

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------
function dbg(...)
  local on = Properties['Debug Mode'] == 'On'
  local hub = HubReporter and HubReporter.capture
  if on or hub then
    local t = {}
    for i = 1, select('#', ...) do t[#t + 1] = tostring(select(i, ...)) end
    if on then print('[Leviton Breaker ' .. tostring(C4:GetDeviceID()) .. '] ' .. table.concat(t, ' ')) end
    if hub then HubReporter.Log('debug', table.concat(t, ' ')) end
  end
end

function setProp(name, value)
  value = tostring(value == nil and '' or value)
  if Properties[name] ~= value then C4:UpdateProperty(name, value) end
end

function KillTimer(t) if t and t.Cancel then pcall(function() t:Cancel() end) end return nil end

function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')) end

function persistSave()
  PersistData = PersistData or {}
  PersistData.LEVB = { breakerId = B.breakerId }
end

function recordCommand(src, cmd, params)
  if Properties['Debug Mode'] ~= 'On' then return end
  local p = {}
  for k, v in pairs(params or {}) do p[#p + 1] = k .. '=' .. tostring(v) end
  table.sort(p)
  table.insert(B.lastCmds, 1, os.date('%H:%M:%S') .. ' ' .. src .. ' ' .. tostring(cmd) ..
    (#p > 0 and (' {' .. table.concat(p, ', ') .. '}') or ''))
  while #B.lastCmds > 10 do table.remove(B.lastCmds) end
  setProp('Last Commands Received', table.concat(B.lastCmds, ' | '))
end

---------------------------------------------------------------------------
-- Bridge link
---------------------------------------------------------------------------
function FindBridge()
  -- 1. Autobound "My Leviton Device Links" connection
  local bound = nil
  pcall(function() bound = C4:GetBoundProviderDevice(C4:GetDeviceID(), 1) end)
  if tonumber(bound) and tonumber(bound) > 0 then return tonumber(bound) end
  -- 2. The bridge agent told us where it is (LEV_HELLO)
  if B.helloBridge then return B.helloBridge end
  -- 3. Look it up by driver file name, then by proxy name
  local found = nil
  local function scan(t)
    for k, v in pairs(t or {}) do
      local cand = tonumber(k) or tonumber(v)
      if cand and cand ~= C4:GetDeviceID() and (not found or cand < found) then found = cand end
    end
  end
  pcall(function() scan(C4:GetDevicesByC4iName(BRIDGE_C4Z)) end)
  if not found then pcall(function() scan(C4:GetProxyDevicesByName('my_leviton_bridge')) end) end
  if not found then pcall(function() scan(C4:GetDevicesByC4iName(OLD_BRIDGE_C4Z)) end) end
  if not found then pcall(function() scan(C4:GetProxyDevicesByName('theory_my_leviton_bridge')) end) end
  return found
end

function ToBridge(cmd, params)
  B.bridge = FindBridge()
  if not B.bridge then
    setProp('Bridge', 'Not found')
    setProp('Status', 'No My Leviton Bridge found - add it under Agents')
    return false
  end
  setProp('Bridge', 'My Leviton Bridge (device ' .. tostring(B.bridge) .. ')')
  params = params or {}
  params.CHILD = tostring(C4:GetDeviceID())
  dbg('->bridge', B.bridge, cmd, params.ACTION or '')
  C4:SendToDevice(B.bridge, cmd, params)
  return true
end

function Register()
  ToBridge('LEV_REGISTER', { BREAKER_ID = B.breakerId or '' })
end

---------------------------------------------------------------------------
-- Generation / permissions
---------------------------------------------------------------------------
function Generation()
  local g = Properties['Breaker Generation'] or ''
  if g:find('^Gen 1') then return 1 end
  if g:find('^Gen 2') then return 2 end
  -- Auto: trust what the Leviton cloud reports
  if B.data and B.data.CAN_REMOTE_ON == '1' then return 2 end
  return 1
end

---------------------------------------------------------------------------
-- State reporting
---------------------------------------------------------------------------
function ReportLevel()
  local lvl = B.on and '100' or '0'
  C4:SendToProxy(PROXY, 'LIGHT_LEVEL', lvl, 'NOTIFY')
  C4:SendToProxy(PROXY, 'LIGHT_BRIGHTNESS_CHANGED', { LIGHT_BRIGHTNESS_CURRENT = lvl })
  UpdateLEDs()
end

---------------------------------------------------------------------------
-- Keypad LEDs: three states
--   ON      -> steady,  "LED On Color"
--   OFF     -> "LED Off Color" (remote / manual off)
--   TRIPPED -> "LED Tripped Color", flashing if "Flash LED When Tripped" = Yes
-- Colors use the Control4 Security Light format (nested COLOR_STR, NOTIFY).
-- The tripped state swaps the button's ON color for the tripped color and
-- flashes by toggling MATCH_LED_STATE (works even if a keypad ignores colors).
---------------------------------------------------------------------------
LED_BINDINGS = { BTN_TOP, BTN_BOTTOM, BTN_TOGGLE }

function ColorProp(prop, def)
  local v = Properties[prop] or ''
  local r, g, b = v:match('(%d+)%s*,%s*(%d+)%s*,%s*(%d+)')
  if r then return string.format('%02x%02x%02x', tonumber(r), tonumber(g), tonumber(b)) end
  if v:match('^#?%x%x%x%x%x%x$') then return (v:gsub('#', '')):lower() end
  return def
end

-- Hide settings the current choices leave unused (shown again as soon as they
-- matter). Runs at start-up, because Composer shows every property again after
-- an update or a restart, and whenever the generation or LED Mode changes.
function ShowHide()
  local function show(name, on) pcall(C4.SetPropertyAttribs, C4, name, on and 0 or 1) end
  show('Allow Remote On', Generation() == 2)
  local levels = UsePowerLevels()
  show('LED On Color', not levels)
  show('LED Low Power Color', levels)
  show('LED Medium Power Color', levels)
  show('LED High Power Color', levels)
end

function UsePowerLevels() return (Properties['LED Mode'] or ''):find('^Power') ~= nil end

function LedMode()
  if B.on == nil then return 'OFF' end
  if B.on then
    if UsePowerLevels() and B.powerLevel then return 'ON_' .. B.powerLevel end
    return 'ON'
  end
  if B.data and B.data.REMOTE_STATE ~= 'RemoteOFF' then return 'TRIPPED' end
  return 'OFF'
end

function SendButtonColors(binding)
  local mode = LedMode()
  local onC = ColorProp('LED On Color', '0000ff')
  if mode == 'TRIPPED' then onC = ColorProp('LED Tripped Color', 'ff0000')
  elseif mode == 'ON_LOW' then onC = ColorProp('LED Low Power Color', '00ff00')
  elseif mode == 'ON_MEDIUM' then onC = ColorProp('LED Medium Power Color', 'ffa500')
  elseif mode == 'ON_HIGH' then onC = ColorProp('LED High Power Color', 'ff0000') end
  local offC = ColorProp('LED Off Color', '000000')
  C4:SendToProxy(binding, 'BUTTON_COLORS', { ON_COLOR = { COLOR_STR = onC }, OFF_COLOR = { COLOR_STR = offC } }, 'NOTIFY')
end

function SetLeds(state)
  for _, b in ipairs(LED_BINDINGS) do C4:SendToProxy(b, 'MATCH_LED_STATE', { STATE = state }) end
end

function StopFlash()
  B.flashTimer = KillTimer(B.flashTimer)
end

function UpdateLEDs(force)
  local mode = LedMode()
  -- Already flashing for this state: leave the timer running (no stutter on each poll)
  if not force and mode == 'TRIPPED' and mode == B.ledMode and B.flashTimer then return end
  if mode ~= B.ledMode or force then
    B.ledMode = mode
    for _, b in ipairs(LED_BINDINGS) do SendButtonColors(b) end
  end
  StopFlash()
  if mode:find('^ON') then
    SetLeds('1')
  elseif mode == 'TRIPPED' then
    SetLeds('1')
    if Properties['Flash LED When Tripped'] ~= 'No' then
      local lit = true
      B.flashTimer = C4:SetTimer(500, function()
        lit = not lit
        SetLeds(lit and '1' or '0')
      end, true)
    end
  else
    SetLeds('0')
  end
end

---------------------------------------------------------------------------
-- Power levels: LOW = 0..Low Max, MEDIUM = above Low Max..Medium Max,
-- HIGH = above Medium Max. Drive LED colors (LED Mode = Power Levels),
-- events, the POWER_LEVEL variable and the three trigger outputs.
---------------------------------------------------------------------------
LEVEL_INFO = {
  LOW = { event = 'Power Level Low', binding = TRIG_LOW, text = 'Low' },
  MEDIUM = { event = 'Power Level Medium', binding = TRIG_MED, text = 'Medium' },
  HIGH = { event = 'Power Level High', binding = TRIG_HIGH, text = 'High' },
}

function PowerLevelFor(watts)
  local lowMax = tonumber(Properties['Low Max Level (W)']) or 100
  local medMax = tonumber(Properties['Medium Max Level (W)']) or 1000
  if medMax < lowMax then medMax = lowMax end
  watts = tonumber(watts) or 0
  if watts <= lowMax then return 'LOW' end
  if watts <= medMax then return 'MEDIUM' end
  return 'HIGH'
end

function PulseTrigger(binding)
  C4:SendToProxy(binding, 'DO_PUSH', {})
  C4:SetTimer(250, function() C4:SendToProxy(binding, 'DO_CLICK', {}) end)
end

-- fire = false: just recalculate (startup / settings change), no events or triggers
function UpdatePowerLevel(fire)
  if not B.data then return end
  local lvl = PowerLevelFor(B.data.POWER)
  local prev = B.powerLevel
  B.powerLevel = lvl
  setProp('Current Power Level', LEVEL_INFO[lvl].text)
  C4:SetVariable('POWER_LEVEL', LEVEL_INFO[lvl].text)
  if fire and prev ~= nil and prev ~= lvl then
    dbg('Power level', prev, '->', lvl)
    C4:FireEvent(LEVEL_INFO[lvl].event)
    PulseTrigger(LEVEL_INFO[lvl].binding)
  end
end

function StateText(d, on)
  if on then return 'On' end
  if d.REMOTE_STATE == 'RemoteOFF' then return 'Off (remote trip)' end
  if d.STATE == 'ManualOFF' then return 'Off (manual)' end
  return 'Off / Tripped (' .. tostring(d.STATE) .. ')'
end

function OnUpdate(d)
  B.data = d
  local on = d.ON == '1'
  local was = B.on
  B.on = on

  setProp('Breaker ID', d.ID)
  setProp('State', StateText(d, on))
  setProp('Power (W)', d.POWER)
  setProp('Current (A)', d.CURRENT)
  setProp('Voltage (V)', d.VOLTAGE)
  setProp('Energy (kWh)', d.ENERGY)
  setProp('Breaker Info', string.format('%s | Position %s | %sA %s-pole | Model %s | S/N %s',
    d.PANEL, d.POSITION, d.RATING, d.POLES, d.MODEL, d.SERIAL))
  setProp('Cloud Reports Remote On', d.CAN_REMOTE_ON == '1' and 'Yes (Gen 2)' or 'No (Gen 1)')
  setProp('Effective Generation', Generation() == 2 and 'Gen 2 - off and on' or 'Gen 1 - remote off only')
  pcall(ShowHide)
  setProp('Last Update', os.date('%Y-%m-%d %H:%M:%S'))
  if d.LABEL and d.LABEL ~= '' and Properties['Breaker'] ~= d.LABEL then setProp('Breaker', d.LABEL) end
  setProp('Status', d.PANEL_ONLINE == '1' and 'OK' or 'Hub offline - showing last known state')

  C4:SetVariable('BREAKER_ON', on and '1' or '0')
  C4:SetVariable('BREAKER_STATE', d.STATE or '')
  C4:SetVariable('REMOTE_STATE', d.REMOTE_STATE or '')
  C4:SetVariable('POWER_W', tostring(math.floor((tonumber(d.POWER) or 0) + 0.5)))
  C4:SetVariable('CURRENT_A', tostring(tonumber(d.CURRENT) or 0))
  C4:SetVariable('VOLTAGE_V', tostring(tonumber(d.VOLTAGE) or 0))

  UpdatePowerLevel(true)
  ReportLevel()

  if was ~= nil and was ~= on then
    if on then
      C4:FireEvent('Breaker On')
    else
      C4:FireEvent('Breaker Off')
      if d.REMOTE_STATE == 'RemoteOFF' then C4:FireEvent('Breaker Turned Off Remotely')
      else C4:FireEvent('Breaker Tripped') end
    end
  end

  local thr = tonumber(Properties['Power Threshold (W)']) or 0
  if thr > 0 and tonumber(d.POWER) then
    local above = tonumber(d.POWER) > thr
    if B.aboveThreshold ~= nil and above ~= B.aboveThreshold then
      C4:FireEvent(above and 'Power Above Threshold' or 'Power Below Threshold')
    end
    B.aboveThreshold = above
  end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
function Refuse(reason, event)
  setProp('Last Command Result', os.date('%H:%M:%S') .. ' ' .. reason)
  if event then C4:FireEvent(event) end
  -- Snap the UI back to the real state
  ReportLevel()
end

function Do(action)
  if B.breakerId == '' then Refuse('No breaker selected') return end
  if action == 'TOGGLE' then action = B.on and 'OFF' or 'ON' end

  if action == 'OFF' then
    if Properties['Allow Remote Off'] == 'No' then Refuse('Remote off is disabled in properties') return end
    if B.on == false then ReportLevel() return end
  elseif action == 'ON' then
    if Generation() ~= 2 then
      Refuse('Gen 1 breaker - must be turned back on at the panel', 'Remote On Not Supported')
      return
    end
    if Properties['Allow Remote On'] == 'No' then Refuse('Remote on is disabled in properties') return end
    if B.on == true then ReportLevel() return end
  end

  setProp('Last Command Result', os.date('%H:%M:%S') .. ' Sending ' .. action .. '...')
  if not ToBridge('LEV_CONTROL', { BREAKER_ID = B.breakerId, ACTION = action }) then
    Refuse('No bridge', 'Command Failed')
  end
end

function HandleLevel(level)
  level = tonumber(level) or 0
  Do(level > 0 and 'ON' or 'OFF')
end

-- Keypad button links (300 top/on, 301 bottom/off, 302 toggle)
function HandleButton(binding, kind)
  if kind ~= 'DO_PUSH' then return end
  local now = (C4.GetTime and C4:GetTime()) or (os.time() * 1000)
  if B.lastPush[binding] and now - B.lastPush[binding] < 400 then return end
  B.lastPush[binding] = now
  if binding == BTN_TOP then Do('ON')
  elseif binding == BTN_BOTTOM then Do('OFF')
  elseif binding == BTN_TOGGLE then Do('TOGGLE') end
end

-- Proxy BUTTON_ACTION: BUTTON_ID 0=Top 1=Bottom 2=Toggle; ACTION 1=press 2=release(click)
function HandleButtonAction(p)
  local id, act = tonumber(p.BUTTON_ID), tonumber(p.ACTION)
  local key = 'proxy' .. tostring(id)
  if act == 1 then
    B.lastPush[key] = true
  elseif act == 2 or act == 0 then
    if B.lastPush[key] then B.lastPush[key] = nil return end
  else
    return
  end
  if id == 0 then Do('ON') elseif id == 1 then Do('OFF') elseif id == 2 then Do('TOGGLE') end
  C4:SendToProxy(PROXY, 'BUTTON_ACTION', p, 'NOTIFY')
end

function ReceivedFromProxy(binding, cmd, params)
  params = params or {}
  if binding == 1 then ExecuteCommand(cmd, params) return end
  recordCommand('Proxy' .. tostring(binding), cmd, params)
  if binding == PROXY then
    if cmd == 'ON' then Do('ON')
    elseif cmd == 'OFF' then Do('OFF')
    elseif cmd == 'TOGGLE' then Do('TOGGLE')
    elseif cmd == 'SET_LEVEL' or cmd == 'RAMP_TO_LEVEL' then HandleLevel(params.LEVEL)
    elseif cmd == 'DYNAMIC_ON' then Do('ON')
    elseif cmd == 'DYNAMIC_OFF' then Do('OFF')
    elseif cmd == 'SET_BRIGHTNESS_TARGET' then HandleLevel(params.LIGHT_BRIGHTNESS_TARGET)
    elseif cmd == 'BUTTON_ACTION' then HandleButtonAction(params)
    elseif cmd == 'GET_LIGHT_LEVEL' or cmd == 'GET_CONNECTED_STATE' then ReportLevel()
    elseif cmd == 'BLINK_LED_START' then Blink(true)
    elseif cmd == 'BLINK_LED_STOP' then Blink(false)
    end
  elseif binding == BTN_TOP or binding == BTN_BOTTOM or binding == BTN_TOGGLE then
    if cmd == 'DO_PUSH' or cmd == 'DO_CLICK' or cmd == 'DO_RELEASE' then HandleButton(binding, cmd)
    elseif cmd == 'REQUEST_BUTTON_COLORS' then SendButtonColors(binding); UpdateLEDs() end
  end
end

function Blink(on)
  if B.breakerId == '' then return end
  ToBridge('LEV_CONTROL', { BREAKER_ID = B.breakerId, ACTION = on and 'BLINK_ON' or 'BLINK_OFF' })
end

function OnBindingChanged(binding, connected)
  if binding == 1 and connected then C4:SetTimer(1000, function() Register() end) return end
  if connected and (binding == BTN_TOP or binding == BTN_BOTTOM or binding == BTN_TOGGLE) then
    C4:SetTimer(500, function() SendButtonColors(binding); UpdateLEDs() end)
  end
end

---------------------------------------------------------------------------
-- Messages from the bridge (C4:SendToDevice -> ExecuteCommand)
---------------------------------------------------------------------------
function ApplyList(labels, ids)
  B.labels, B.ids = {}, {}
  for l in (labels or ''):gmatch('[^\n]+') do B.labels[#B.labels + 1] = l end
  for i in (ids or ''):gmatch('[^\n]+') do B.ids[#B.ids + 1] = i end
  C4:UpdatePropertyList('Breaker', table.concat(B.labels, ','))
  for i, id in ipairs(B.ids) do
    if id == B.breakerId and Properties['Breaker'] ~= B.labels[i] then setProp('Breaker', B.labels[i]) end
  end
end

function ExecuteCommand(cmd, params)
  params = params or {}
  if cmd == 'LUA_ACTION' then
    local a = params.ACTION
    recordCommand('Action', a, {})
    if a == 'Refresh Breaker List' or a == 'RefreshList' then ToBridge('LEV_GET_LIST', {}); ToBridge('LEV_REFRESH', {})
    elseif a == 'Blink Breaker LED' or a == 'BlinkOn' then Blink(true)
    elseif a == 'Stop Blinking Breaker LED' or a == 'BlinkOff' then Blink(false)
    elseif a == 'Turn Off' or a == 'TripOff' then Do('OFF')
    elseif a == 'Turn On' or a == 'TurnOn' then Do('ON')
    elseif a == 'Toggle' then Do('TOGGLE')
    end
    return
  end
  recordCommand('Device', cmd, params)

  if cmd == 'LEV_HELLO' then
    local id = tonumber(params.BRIDGE or '')
    if id then
      B.helloBridge = id
      Register()
    end
  elseif cmd == 'LEV_ASSIGN' then
    if params.ID and params.ID ~= '' and params.ID ~= B.breakerId then
      B.breakerId = params.ID
      B.on, B.data, B.aboveThreshold, B.powerLevel = nil, nil, nil, nil
      persistSave()
      setProp('Breaker ID', B.breakerId)
      Register()
    end
  elseif cmd == 'LEV_UPDATE' then
    if params.ID == B.breakerId then OnUpdate(params) end
  elseif cmd == 'LEV_LIST' then
    ApplyList(params.LABELS, params.IDS)
  elseif cmd == 'LEV_MISSING' then
    setProp('Status', 'Selected breaker not found on the My Leviton account')
  elseif cmd == 'LEV_RESULT' then
    local ok = params.OK == '1'
    setProp('Last Command Result', os.date('%H:%M:%S') .. ' ' .. tostring(params.ACTION) .. ': ' .. (ok and 'sent' or ('FAILED - ' .. tostring(params.MSG))))
    if not ok then C4:FireEvent('Command Failed'); ReportLevel() end
  elseif cmd == 'LEV_BRIDGE_STATUS' then
    local online = params.ONLINE == '1'
    if B.bridgeOnline and not online then C4:FireEvent('Communication Lost') end
    B.bridgeOnline = online
    C4:SetVariable('ONLINE', online and '1' or '0')
    if not online then setProp('Status', 'Bridge offline: ' .. tostring(params.STATUS)) end
  -- Programming commands (driver <commands>)
  elseif cmd == 'Off' or cmd == 'Trip Off' then Do('OFF')
  elseif cmd == 'On' or cmd == 'Turn On' then Do('ON')
  elseif cmd == 'Toggle' then Do('TOGGLE')
  elseif cmd == 'Start LED Blink' then Blink(true)
  elseif cmd == 'Stop LED Blink' then Blink(false)
  end
end

---------------------------------------------------------------------------
-- Properties / lifecycle
---------------------------------------------------------------------------
function OnPropertyChanged(name)
  local v = Properties[name]
  if name == 'Debug Mode' then StartDebugTimer() return end
  if name == 'Breaker' then
    for i, l in ipairs(B.labels) do
      if l == v then
        if B.ids[i] ~= B.breakerId then
          B.breakerId = B.ids[i]
          B.on, B.data, B.aboveThreshold, B.powerLevel = nil, nil, nil, nil
          persistSave()
          setProp('Breaker ID', B.breakerId)
          Register()
        end
        return
      end
    end
  elseif name == 'Breaker Generation' then
    setProp('Effective Generation', Generation() == 2 and 'Gen 2 - off and on' or 'Gen 1 - remote off only')
    pcall(ShowHide)
  elseif name == 'LED On Color' or name == 'LED Off Color' or name == 'LED Tripped Color'
      or name == 'Flash LED When Tripped' or name == 'LED Mode'
      or name == 'LED Low Power Color' or name == 'LED Medium Power Color' or name == 'LED High Power Color' then
    if name == 'LED Mode' then pcall(ShowHide) end
    UpdateLEDs(true)
  elseif name == 'Low Max Level (W)' or name == 'Medium Max Level (W)' then
    local lo, me = tonumber(Properties['Low Max Level (W)']) or 0, tonumber(Properties['Medium Max Level (W)']) or 0
    if me < lo then setProp('Medium Max Level (W)', lo) end
    UpdatePowerLevel(false)
    UpdateLEDs(true)
  end
end

function OnDriverInit()
  C4:AddVariable('BREAKER_ON', '0', 'BOOL', true)
  C4:AddVariable('BREAKER_STATE', '', 'STRING', true)
  C4:AddVariable('REMOTE_STATE', '', 'STRING', true)
  C4:AddVariable('POWER_W', '0', 'NUMBER', true)
  C4:AddVariable('CURRENT_A', '0', 'FLOAT', true)
  C4:AddVariable('VOLTAGE_V', '0', 'FLOAT', true)
  C4:AddVariable('ONLINE', '0', 'BOOL', true)
  C4:AddVariable('POWER_LEVEL', '', 'STRING', true)
end

-- Debug output slows the controller: Debug Mode always switches itself off after 10 minutes
-- (also after a controller restart that left it On).
function StartDebugTimer()
  B.debugTimer = KillTimer(B.debugTimer)
  if Properties['Debug Mode'] == 'On' then
    B.debugTimer = C4:SetTimer(10 * 60 * 1000, function()
      B.debugTimer = nil
      C4:UpdateProperty('Debug Mode', 'Off')
      setProp('Last Commands Received', '')
    end)
  else
    setProp('Last Commands Received', '')
  end
end

function OnDriverLateInit()
  StartDebugTimer()
  HubSetup()
  local p = (PersistData or {}).LEVB or {}
  B.breakerId = p.breakerId or ''
  setProp('Breaker ID', B.breakerId)
  setProp('Status', 'Connecting to bridge...')
  setProp('Effective Generation', Generation() == 2 and 'Gen 2 - off and on' or 'Gen 1 - remote off only')
  pcall(ShowHide)
  C4:SetTimer(5000, function() Register() end)
  -- Re-register periodically so a reloaded bridge picks us back up
  B.regTimer = C4:SetTimer(5 * 60 * 1000, function() Register() end, true)
end

---------------------------------------------------------------------------
-- Driver Hub (read-only reports for Claude) and GitHub updates
---------------------------------------------------------------------------
REPORT_PROPS = { 'Bridge', 'Breaker', 'Breaker ID', 'Breaker Generation', 'Effective Generation', 'Allow Remote Off', 'Allow Remote On', 'Flash LED When Tripped', 'Low Max Level (W)', 'Medium Max Level (W)', 'Current Power Level', 'Power Threshold (W)', 'Status', 'State', 'Power (W)', 'Current (A)', 'Voltage (V)', 'Energy (kWh)', 'Cloud Reports Remote On', 'Breaker Info', 'Last Update', 'Last Command Result', 'Last Commands Received' }

function PropertyReport(title)
  local lines = { title .. ' ' .. DRIVER_VERSION .. ' (device ' .. tostring(C4:GetDeviceID()) .. ')' }
  for _, n in ipairs(REPORT_PROPS) do
    local v = Properties[n]
    if v ~= nil and v ~= '' then lines[#lines + 1] = n .. ': ' .. tostring(v) end
  end
  return table.concat(lines, '\n')
end

function HubSetup()
  HubReporter.Setup({
    name = 'Leviton Smart Breaker',
    version = DRIVER_VERSION,
    actions = {
      { id = 'device_report', label = 'Device Report', readonly = true,
        description = 'Status, state, linked bridge, device info and last command result',
        run = function() return PropertyReport('Leviton Smart Breaker') end },
    },
    state = function()
      return { status = Properties['Status'], state = Properties['State'], bridge = Properties['Bridge'] }
    end,
  })
  TheoryUpdater.Setup({ repo = UPDATE_REPO, version = DRIVER_VERSION, log = function(m) dbg('Updater:', m) end })
end

-- keep the hub's state snapshot fresh while it is listening
local onUpdateBase = OnUpdate
function OnUpdate(...)
  local r = onUpdateBase(...)
  if HubReporter and HubReporter.capture then HubReporter.PushState() end
  return r
end

function OnDriverDestroyed()
  KillTimer(B.debugTimer)
  KillTimer(B.regTimer)
  StopFlash()
  if B.bridge then C4:SendToDevice(B.bridge, 'LEV_UNREGISTER', { CHILD = tostring(C4:GetDeviceID()) }) end
end
