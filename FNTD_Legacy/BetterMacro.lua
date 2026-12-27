--========================================================
-- §1 Constants and default config
--========================================================
local PLACE_LOBBY = 105214520989640
local PLACE_GAME = 101431280897474
local SCRIPT_VERSION = 1.0
if game.PlaceId ~= PLACE_LOBBY and game.PlaceId ~= PLACE_GAME then return end -- do not load
local TARGET_PLACES = {
    [PLACE_LOBBY] = "lobby",
    [PLACE_GAME] = "game",
}

local ROOT_DIR = "BetterMacro"
local CONFIG_PATH = ROOT_DIR .. "/config.json"
local MACRO_DIR = ROOT_DIR .. "/macros"
local STATE_PATH = ROOT_DIR .. "/state.json"
local SCRIPT_URL = "https://raw.githubusercontent.com/brawler-567/RobloxScripts/refs/heads/main/FNTD_Legacy/BetterMacro.lua"
local STATE_MAX_AGE = 300

local DefaultConfig = {
    autoReload = true,
    scriptPath = "BetterMacro/BetterMacro.lua",
    ui = {
        width = 680,
        height = 520,
        scale = 1,
        toggleKey = "RightShift",
        x = -1,
        y = -1,
    },
    lobby = {
        preferredCabin = "auto",
        modes = {
            story = {
                name = "Story",
                defaultGame = "1",
                games = { "1", "2" },
                nights = { 1, 2, 3, 4, 5, 6 },
                difficulties = { 1, 2, 3, 4, 5 },
                cabins = { "S1_1", "S1_2" },
                positions = {
                    S1_1 = { x = -971.1, y = 4.3, z = -82 },
                    S1_2 = { x = -1145.9, y = 4.3, z = -60 },
                },
            },
            endless = {
                name = "Endless",
                defaultGame = "99",
                games = { "99" },
                nights = { 1, 2 },
                difficulties = { 1 },
                cabins = { "S1_Endless" },
                positions = {
                    S1_Endless = { x = -904.4, y = 4.3, z = -181 },
                },
            },
            event = {
                name = "Event",
                defaultGame = "800",
                games = { "800", "801" },
                nights = { 1, 2, 3, 4, 5 },
                difficulties = { 1, 2, 3, 4, 5 },
                cabins = { "S1_Event", "S1_Event_2" },
                positions = {
                    S1_Event = { x = 5556.6, y = 180.1, z = -54 },
                    S1_Event_2 = { x = 5601.3, y = 180.2, z = 47.5 },
                },
                doubleMapReady = true,
            },
            eventEndless = {
                name = "Event Endless",
                defaultGame = "999",
                games = { "999" },
                nights = { 1 },
                difficulties = { 1 },
                cabins = { "S1_EventEndless" },
                positions = {
                    S1_EventEndless = { x = 5164.708984375, y = -74.50410461425781, z = 275 },
                },
                noVote = true,
                hasModifier = true,
                doubleMapReady = true,
            },
        },
        elevatorFolder = "Lobby.Gameplay.Elevators",
    },
    record = {
        allowedRemotes = {
            "Main.SkipWave",
            "Towers.SummonTower",
            "Towers.Upgrade",
            "Towers.Sell",
        },
        preset = { mode = "story", game = "1", night = 1, difficulty = 1, modifier = "Nice" },
    },
    rejoin = {
        enabled = true,
        completedRemote = "Main.Completed",
        playAgainRemote = "Main.PlayAgain.Event",
    },
    playback = {
        stepTimeout = 3,
        autoSpeed = true,
    },
}

local unpackFn = table.unpack or unpack

--========================================================
-- §2 Util - shared helpers
--========================================================
local Util = {}

function Util:service(name)
    local ok, svc = pcall(function() return game:GetService(name) end)
    if not ok then return nil end
    if type(cloneref) == "function" then
        local ok2, ref = pcall(cloneref, svc)
        if ok2 and ref then return ref end
    end
    return svc
end

function Util:copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = self:copy(val) end
    return out
end

-- Keep only keys present in defaults (legacy fields are dropped cleanly).
function Util:merge(src, defaults)
    local out = {}
    for k, dv in pairs(defaults) do
        local sv = nil
        if type(src) == "table" then sv = src[k] end
        if type(dv) == "table" then
            if #dv > 0 then
                out[k] = (type(sv) == "table" and #sv > 0) and self:copy(sv) or self:copy(dv)
            else
                out[k] = self:merge(type(sv) == "table" and sv or {}, dv)
            end
        elseif sv ~= nil and type(sv) == type(dv) then
            out[k] = sv
        else
            out[k] = dv
        end
    end
    return out
end

function Util:pack(...)
    return { n = select("#", ...), ... }
end

function Util:unpack(t, first, last)
    return unpackFn(t, first or 1, last or t.n or #t)
end

function Util:trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function Util:number(n)
    local num = tonumber(n) or 0
    if math.abs(num - math.floor(num + 0.5)) < 1e-6 then
        return tostring(math.floor(num + 0.5))
    end
    return (string.format("%.3f", num):gsub("0+$", ""):gsub("%.$", ""))
end

function Util:duration(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    return string.format("%02d:%02d", math.floor(sec / 60), sec % 60)
end

--========================================================
-- §3 Host - services, place, single-instance guard
--========================================================
local Host = {
    alive = true, placeKind = "", placeId = 0,
    players = nil :: any, player = nil :: any, uis = nil :: any,
    tween = nil :: any, coreGui = nil :: any, http = nil :: any,
    replicated = nil :: any, workspace = nil :: any, env = nil :: any,
}

function Host:init()
    self.players = Util:service("Players")
    self.uis = Util:service("UserInputService")
    self.tween = Util:service("TweenService")
    self.coreGui = Util:service("CoreGui")
    self.http = Util:service("HttpService")
    self.replicated = Util:service("ReplicatedStorage")
    self.workspace = Util:service("Workspace")
    self.player = self.players and self.players.LocalPlayer
    if not self.player then
        task.spawn(function()
            local deadline = os.clock() + 20
            while self.alive and not self.player and os.clock() < deadline do
                self.player = self.players and self.players.LocalPlayer
                if self.player then break end
                task.wait(0.1)
            end
        end)
    end
    self.placeId = tonumber(game.PlaceId) or 0
    self.placeKind = TARGET_PLACES[self.placeId]

    local ok, env = pcall(function() return getgenv and getgenv() or nil end)
    self.env = (ok and type(env) == "table") and env or ((type(shared) == "table") and shared or {})
    local prev = self.env.__BetterMacroDestroy
    if type(prev) == "function" then pcall(prev) end
end

--========================================================
-- §4 JsonFile - JSON files in the executor workspace
--========================================================
local JsonFile = {}

function JsonFile:exists(path)
    if type(isfile) ~= "function" then return false end
    local ok, res = pcall(isfile, path)
    return ok and res == true
end

function JsonFile:folder(path)
    if type(isfolder) ~= "function" or type(makefolder) ~= "function" then return false end
    local ok, exists = pcall(isfolder, path)
    if ok and exists then return true end
    local acc = ""
    for part in string.gmatch(path, "[^/\\]+") do
        acc = (acc == "") and part or (acc .. "/" .. part)
        local okE, ex = pcall(isfolder, acc)
        if not (okE and ex) then pcall(makefolder, acc) end
    end
    local okF, fin = pcall(isfolder, path)
    return okF and fin == true
end

function JsonFile:read(path)
    if type(readfile) ~= "function" or not self:exists(path) then return nil end
    local ok, raw = pcall(readfile, path)
    if not ok or type(raw) ~= "string" or #raw == 0 then return nil end
    local ok2, decoded = pcall(function() return Host.http:JSONDecode(raw) end)
    if ok2 and type(decoded) == "table" then return decoded end
    return nil
end

function JsonFile:write(path, tbl)
    if type(writefile) ~= "function" then return false, "writefile is not available" end
    local dir = path:match("^(.*)[/\\][^/\\]+$")
    if dir then self:folder(dir) end
    local okEnc, raw = pcall(function() return Host.http:JSONEncode(tbl) end)
    if not okEnc then return false, tostring(raw) end
    local ok, err = pcall(writefile, path, raw)
    if not ok then return false, tostring(err) end
    return true
end

function JsonFile:remove(path)
    if type(delfile) == "function" then
        pcall(delfile, path)
        if not self:exists(path) then return true end
    end
    return self:write(path, { deleted = true })
end

--========================================================
-- §5 Log - ring buffer with subscriber fan-out
--========================================================
local Log = { entries = {}, subs = {}, max = 120 }

function Log:line(kind, text)
    local entry = {
        kind = kind or "info",
        text = tostring(text),
        time = (os.date and os.date("%H:%M:%S")) or "",
    }
    table.insert(self.entries, 1, entry)
    while #self.entries > self.max do table.remove(self.entries) end
    for _, fn in ipairs(self.subs) do pcall(fn, entry) end
    if kind == "err" or kind == "warn" then warn("[BetterMacro] " .. entry.text) end
end

function Log:subscribe(fn)
    table.insert(self.subs, fn)
end

--========================================================
-- §6 Config - config.json
--========================================================
local Config = { data = DefaultConfig, scheduled = false }

function Config:load()
    self.data = Util:merge(JsonFile:read(CONFIG_PATH) or {}, DefaultConfig)
    self:sanitize()
    return self.data
end

function Config:sanitize()
    local c = self.data

    local u = c.ui
    u.width = math.clamp(tonumber(u.width) or 680, 580, 1400)
    u.height = math.clamp(tonumber(u.height) or 520, 420, 1000)
    u.scale = math.clamp(tonumber(u.scale) or 1, 0.75, 1.25)
    u.x = tonumber(u.x) or -1
    u.y = tonumber(u.y) or -1
    if type(u.toggleKey) ~= "string" or u.toggleKey == "" then u.toggleKey = "RightShift" end

    if type(c.scriptPath) ~= "string" or c.scriptPath == "" then
        c.scriptPath = DefaultConfig.scriptPath
    end

    local l = c.lobby
    if type(l.modes) ~= "table" then l.modes = {} end
    for modeKey, def in pairs(DefaultConfig.lobby.modes) do
        local m = l.modes[modeKey]
        if type(m) ~= "table" then m = {}; l.modes[modeKey] = m end
        local cabins, seen = {}, {}
        for _, name in ipairs(type(m.cabins) == "table" and m.cabins or {}) do
            name = Util:trim(name)
            if name ~= "" and not seen[name] then
                seen[name] = true
                table.insert(cabins, name)
            end
        end
        if #cabins == 0 then cabins = Util:copy(def.cabins) end
        m.cabins = cabins
        if type(m.positions) ~= "table" then m.positions = {} end
        for name, pdef in pairs(def.positions) do
            local p = m.positions[name]
            if type(p) ~= "table" then p = {}; m.positions[name] = p end
            p.x = tonumber(p.x) or pdef.x
            p.y = tonumber(p.y) or pdef.y
            p.z = tonumber(p.z) or pdef.z
        end
        if type(m.name) ~= "string" or m.name == "" then m.name = def.name end
        if type(m.defaultGame) ~= "string" or m.defaultGame == "" then
            m.defaultGame = def.defaultGame or (def.games and def.games[1]) or "1"
        end
        for _, listKey in ipairs({ "games", "nights", "difficulties" }) do
            local dlist = def[listKey]
            local list = m[listKey]
            if type(list) ~= "table" or #list == 0 then
                m[listKey] = Util:copy(dlist)
            else
                local out = {}
                for _, v in ipairs(list) do
                    if listKey == "games" then
                        local s = Util:trim(tostring(v))
                        if s ~= "" then table.insert(out, s) end
                    else
                        local num = math.floor(tonumber(v) or 0)
                        if num > 0 then table.insert(out, num) end
                    end
                end
                if #out == 0 then m[listKey] = Util:copy(dlist) else m[listKey] = out end
            end
        end
        m.noVote = def.noVote
        m.hasModifier = def.hasModifier
        m.doubleMapReady = def.doubleMapReady
    end
    if type(l.preferredCabin) ~= "string" then l.preferredCabin = "auto" end
    if type(l.elevatorFolder) ~= "string" or l.elevatorFolder == "" then
        l.elevatorFolder = DefaultConfig.lobby.elevatorFolder
    end

    local rec = c.record
    local allowed = {}
    for _, path in ipairs(type(rec.allowedRemotes) == "table" and rec.allowedRemotes or {}) do
        if type(path) == "string" and path ~= "" and not path:find("PlayAgain") and path ~= "Misc.MapReady" then
            table.insert(allowed, path)
        end
    end
    if #allowed == 0 then allowed = Util:copy(DefaultConfig.record.allowedRemotes) end
    rec.allowedRemotes = allowed
    local preset = rec.preset
    if type(preset.mode) ~= "string" or not l.modes[preset.mode] then
        preset.mode = "story"
    end
    local modeDef = l.modes[preset.mode]

    local games = type(modeDef.games) == "table" and modeDef.games or { "1" }
    preset.game = tostring(preset.game or games[1] or "1")
    local okGame = false
    for _, g in ipairs(games) do
        if tostring(g) == preset.game then okGame = true; break end
    end
    if not okGame then preset.game = tostring(games[1] or "1") end

    local nights = type(modeDef.nights) == "table" and modeDef.nights or { 1 }
    local n = math.floor(tonumber(preset.night) or nights[1] or 1)
    local okNight = false
    for _, v in ipairs(nights) do
        if tonumber(v) == n then okNight = true; break end
    end
    if not okNight then n = tonumber(nights[1]) or 1 end
    preset.night = n

    local diffs = type(modeDef.difficulties) == "table" and modeDef.difficulties or { 1 }
    local d = math.floor(tonumber(preset.difficulty) or diffs[1] or 1)
    local okDiff = false
    for _, v in ipairs(diffs) do
        if tonumber(v) == d then okDiff = true; break end
    end
    if not okDiff then d = tonumber(diffs[1]) or 1 end
    preset.difficulty = d

    if type(preset.modifier) ~= "string" or (preset.modifier ~= "Nice" and preset.modifier ~= "Naughty") then
        preset.modifier = "Nice"
    end

    local rj = c.rejoin
    rj.enabled = rj.enabled ~= false
    if type(rj.completedRemote) ~= "string" or rj.completedRemote == "" then
        rj.completedRemote = DefaultConfig.rejoin.completedRemote
    end
    if type(rj.playAgainRemote) ~= "string" or rj.playAgainRemote == "" then
        rj.playAgainRemote = DefaultConfig.rejoin.playAgainRemote
    end

    local p = c.playback
    p.stepTimeout = math.clamp(tonumber(p.stepTimeout) or 3, 0.5, 15)
    p.autoSpeed = p.autoSpeed == true
end

function Config:saveNow()
    local ok, err = JsonFile:write(CONFIG_PATH, self.data)
    if not ok then warn("[BetterMacro] Failed to save config: " .. tostring(err)) end
    return ok, err
end

function Config:save(delay)
    if self.scheduled then return end
    self.scheduled = true
    task.delay(delay or 0.35, function()
        self.scheduled = false
        self:saveNow()
    end)
end

--========================================================
-- §7 Macros - saved macro list on disk
--========================================================
local Macros = { dir = MACRO_DIR, items = {}, byId = {} }

function Macros:path(id)
    return self.dir .. "/" .. id .. ".json"
end

function Macros:clean(m)
    if type(m) ~= "table" or m.deleted then return nil end
    local id = tostring(m.id or "")
    if id == "" or not id:match("^[%w_%-]+$") then return nil end
    m.id = id
    m.name = Util:trim(m.name)
    if m.name == "" then m.name = "Macro" end
    m.name = m.name:sub(1, 48)
    m.steps = type(m.steps) == "table" and m.steps or {}
    m.createdAt = tonumber(m.createdAt) or os.time()
    m.updatedAt = tonumber(m.updatedAt) or m.createdAt
    m.loop = nil
    m.version = 3
    if type(m.meta) ~= "table" then m.meta = {} end
    for _, k in ipairs({ "game", "night", "difficulty" }) do
        if m.meta[k] ~= nil then m.meta[k] = Util:trim(tostring(m.meta[k])) end
    end

    m.meta.mode = type(m.meta.mode) == "string" and m.meta.mode or "story"
    m.meta.autoSpeed = m.meta.autoSpeed == true

    local clean = {}
    for _, step in ipairs(m.steps) do
        if step.path ~= "Misc.MapReady" then table.insert(clean, step) end
    end
    m.steps = clean

    local last = m.steps[#m.steps]
    m.duration = tonumber(m.duration) or (last and tonumber(last.t)) or 0
    for _, step in ipairs(m.steps) do
        step.t = tonumber(step.t) or 0
        step.kind = step.kind or "remote"
        if not step.place then step.place = "game" end
    end
    return m
end

function Macros:reload()
    self.items, self.byId = {}, {}
    local files = {}
    if type(listfiles) == "function" and type(isfolder) == "function" then
        local okF, isDir = pcall(isfolder, self.dir)
        if okF and isDir then
            local okL, listed = pcall(listfiles, self.dir)
            if okL and type(listed) == "table" then files = listed end
        end
    end
    for _, p in ipairs(files) do
        local base = tostring(p):match("([^/\\]+)$") or tostring(p)
        if base:match("%.json$") then
            local m = self:clean(JsonFile:read(self.dir .. "/" .. base))
            if m then
                table.insert(self.items, m)
                self.byId[m.id] = m
            end
        end
    end
    table.sort(self.items, function(a, b)
        if a.createdAt == b.createdAt then return a.id > b.id end
        return a.createdAt > b.createdAt
    end)
end

function Macros:save(m)
    m.updatedAt = os.time()
    local ok, err = JsonFile:write(self:path(m.id), m)
    if not ok then Log:line("err", "Failed to save macro: " .. tostring(err)) end
    return ok
end

function Macros:remove(id)
    JsonFile:remove(self:path(id))
    self:reload()
end

function Macros:create(name)
    local id = "m" .. tostring(os.time()) .. "_" .. tostring(math.random(1000, 9999))
    return self:clean({
        id = id,
        name = name,
        steps = {},
        createdAt = os.time(),
        meta = { autoSpeed = false },
    })
end

--========================================================
-- §8 State - cross-teleport resume marker
--========================================================
local State = { path = STATE_PATH, maxAge = STATE_MAX_AGE }

function State:read()
    local st = JsonFile:read(self.path)
    if type(st) ~= "table" or type(st.mode) ~= "string" or st.mode == "idle" then return nil end
    return st
end

function State:write(st)
    if st == nil then
        JsonFile:remove(self.path)
        return
    end
    st.updatedAt = os.time()
    JsonFile:write(self.path, st)
end

function State:fresh()
    local st = self:read()
    if not st then return nil end
    if os.time() - (tonumber(st.updatedAt) or 0) > self.maxAge then return nil end
    return st
end

--========================================================
-- §9 Codec - JSON-safe encoding of remote arguments
--========================================================
local Codec = { maxDepth = 4 }

function Codec:findChild(parent, name, index)
    if not parent or type(name) ~= "string" then return nil end
    index = tonumber(index) or 1
    if index <= 1 then
        local direct = parent:FindFirstChild(name)
        if direct then return direct end
    end
    local low = string.lower(name)
    local seen = 0
    for _, ch in ipairs(parent:GetChildren()) do
        if string.lower(tostring(ch.Name)) == low then
            seen = seen + 1
            if seen == index then return ch end
        end
    end
    return nil
end

-- 1-based occurrence of inst among same-named siblings (nil if unique or unknown).
function Codec:siblingIndex(inst)
    local ok, name = pcall(function() return inst.Name end)
    if not ok or type(name) ~= "string" then return nil end
    local okK, kids = pcall(function() return inst.Parent:GetChildren() end)
    if not okK or type(kids) ~= "table" then return nil end
    local idx = 0
    for _, ch in ipairs(kids) do
        if tostring(ch.Name) == name then
            idx = idx + 1
            if ch == inst then return idx end
        end
    end
    return nil
end

function Codec:resolveInstance(path, index)
    if type(path) ~= "string" or path == "" then return nil end
    local parts = {}
    for part in string.gmatch(path, "[^%.]+") do table.insert(parts, part) end
    local cur = game
    local first = true
    for i, part in ipairs(parts) do
        local last = i == #parts
        if not (first and (part == "Game" or part == "game")) then
            if cur == game and part == "Workspace" and Host.workspace then
                cur = Host.workspace
            else
                cur = self:findChild(cur, part, last and index or nil)
            end
            if not cur then return nil end
        end
        first = false
    end
    if cur == game then return nil end
    return cur
end

function Codec:encode(v, seen, depth)
    local tv = typeof(v)
    if tv == "nil" then return { t = "nil" } end
    if tv == "number" then
        if v ~= v then return { t = "string", v = "nan" } end
        if v == math.huge then return { t = "string", v = "inf" } end
        if v == -math.huge then return { t = "string", v = "-inf" } end
        return { t = "number", v = v }
    end
    if tv == "string" or tv == "boolean" then return { t = tv, v = v } end
    if tv == "CFrame" then return { t = "CFrame", c = { v:GetComponents() } } end
    if tv == "Vector3" then return { t = "Vector3", v = { v.X, v.Y, v.Z } } end
    if tv == "Vector2" then return { t = "Vector2", v = { v.X, v.Y } } end
    if tv == "Color3" then return { t = "Color3", v = { v.R, v.G, v.B } } end
    if tv == "EnumItem" then
        local ok, enumName = pcall(function() return tostring(v.EnumType) end)
        return { t = "Enum", e = ok and enumName or "", n = v.Name }
    end
    if tv == "Instance" then
        local ok, full = pcall(function() return v:GetFullName() end)
        local e = { t = "Instance", p = ok and full or tostring(v) }
        local ix = ok and self:siblingIndex(v) or nil
        if type(ix) == "number" and ix > 1 then e.ix = ix end
        return e
    end
    if tv == "table" then
        depth = depth or 0
        if depth >= self.maxDepth then return { t = "nil" } end
        seen = seen or {}
        if seen[v] then return { t = "nil" } end
        seen[v] = true
        local items = {}
        if #v > 0 then
            for i = 1, #v do items[i] = self:encode(v[i], seen, depth + 1) end
            seen[v] = nil
            return { t = "array", items = items }
        end
        for k, val in pairs(v) do
            table.insert(items, { k = self:encode(k, seen, depth + 1), v = self:encode(val, seen, depth + 1) })
        end
        seen[v] = nil
        return { t = "map", items = items }
    end
    return { t = "string", v = tostring(v) }
end

function Codec:decode(e)
    if type(e) ~= "table" then return e end
    local t = e.t
    if t == "nil" then return nil end
    if t == "string" or t == "number" or t == "boolean" then return e.v end
    if t == "CFrame" then
        if type(e.c) == "table" and #e.c >= 12 then
            local ok, cf = pcall(CFrame.new, unpackFn(e.c, 1, 12))
            if ok then return cf end
        end
        return nil
    end
    if t == "Vector3" then
        return type(e.v) == "table" and Vector3.new(e.v[1], e.v[2], e.v[3]) or nil
    end
    if t == "Vector2" then
        return type(e.v) == "table" and Vector2.new(e.v[1], e.v[2]) or nil
    end
    if t == "Color3" then
        return type(e.v) == "table" and Color3.new(e.v[1], e.v[2], e.v[3]) or nil
    end
    if t == "Enum" then
        local ok, enum = pcall(function() return Enum[e.e] end)
        if ok and enum then
            local ok2, item = pcall(function() return enum[e.n] end)
            if ok2 then return item end
        end
        return nil
    end
    if t == "Instance" then return self:resolveInstance(e.p, e.ix) end
    if t == "array" or t == "map" then
        local out = {}
        for i, sub in ipairs(e.items or {}) do
            if t == "array" then
                out[i] = self:decode(sub)
            else
                local k, val = self:decode(sub.k), self:decode(sub.v)
                if k ~= nil and val ~= nil then out[k] = val end
            end
        end
        return out
    end
    return nil
end

-- Returns args array, count, and whether an Instance argument failed to resolve.
function Codec:decodeArgs(enc)
    local args, missing = {}, false
    local n = type(enc) == "table" and #enc or 0
    for i = 1, n do
        local v = self:decode(enc[i])
        if type(enc[i]) == "table" and enc[i].t == "Instance" and v == nil then missing = true end
        args[i] = v
    end
    return args, n, missing
end

function Codec:readable(e)
    if type(e) ~= "table" then return tostring(e) end
    local t = e.t
    if t == "string" then return string.format("%q", tostring(e.v)) end
    if t == "number" then return Util:number(e.v) end
    if t == "boolean" then return tostring(e.v) end
    if t == "nil" then return "nil" end
    if t == "Instance" then
        local p = tostring(e.p or "?")
        return p:match("([^%.]+)$") or p
    end
    if t == "CFrame" and type(e.c) == "table" then
        return ("CFrame(%s, %s, %s)"):format(Util:number(e.c[1]), Util:number(e.c[2]), Util:number(e.c[3]))
    end
    if t == "Vector3" and type(e.v) == "table" then
        return ("Vector3(%s, %s, %s)"):format(Util:number(e.v[1]), Util:number(e.v[2]), Util:number(e.v[3]))
    end
    if t == "Enum" then return tostring(e.n) end
    return t or "?"
end

function Codec:text(encArgs, from)
    local parts = {}
    for i = from or 1, type(encArgs) == "table" and #encArgs or 0 do
        table.insert(parts, self:readable(encArgs[i]))
    end
    return table.concat(parts, ", ")
end

--========================================================
-- §10 Remotes - lookup, naming, signal identification
--========================================================
local Remotes = { index = setmetatable({}, { __mode = "k" }) }

function Remotes:root()
    return Host.replicated and Host.replicated:FindFirstChild("Remotes")
end

function Remotes:findPath(root, path)
    local cur = root
    for part in string.gmatch(path, "[^%.]+") do
        if not cur then return nil end
        cur = cur:FindFirstChild(part)
    end
    return cur
end

function Remotes:find(path)
    if type(path) ~= "string" or path == "" then return nil end
    local root = self:root()
    if not root then return nil end
    local obj = self:findPath(root, path)
    if obj and (obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") or obj:IsA("UnreliableRemoteEvent")) then
        return obj
    end
    return nil
end

function Remotes:signal(remote, name)
    if not remote then return nil end
    local ok, sig = pcall(function() return remote[name] end)
    if ok and sig ~= nil then return sig end
    local ok2, ch = pcall(function() return remote:FindFirstChild(name) end)
    if ok2 then return ch end
    return nil
end

-- "ReplicatedStorage.Remotes.Main.Speed" -> "Main.Speed"
function Remotes:strip(full)
    if type(full) ~= "string" then return nil end
    local idx = full:find("Remotes.", 1, true)
    if idx then return full:sub(idx + 8) end
    return nil
end

function Remotes:classify(path)
    path = tostring(path or "")
    if path == "Main.Exit" or path:match("%.Exit$") then return "exit" end
    if path == "Main.Elevator" or path:match("%.Elevator$") then return "elevator" end
    if path:find("PlayAgain") then return "playAgain" end
    if path:find("SkipWave") then return "skip" end
    if path:find("SummonTower") then return "place" end
    if path:find("Sell") then return "sell" end
    if path:find("Upgrade") then return "upgrade" end
    if path:find("TowerStar") then return "star" end
    if path:find("Speed") then return "speed" end
    if path:find("Vote") then return "vote" end
    return "remote"
end

function Remotes:describe(path, method, encArgs)
    local tag = self:classify(path)
    local first = encArgs and encArgs[1] or {}
    if tag == "place" then return "Place " .. Codec:readable(first) end
    if tag == "sell" then return "Sell " .. Codec:readable(first) end
    if tag == "upgrade" then return "Upgrade " .. Codec:readable(first) end
    if tag == "star" then return "Star " .. Codec:readable(first) end
    if tag == "speed" then
        if type(first) == "table" and first.t == "string" and first.v == "Toggle" then return "Speed toggle" end
        return "Speed " .. Codec:text(encArgs)
    end
    if tag == "vote" then return "Vote (" .. Codec:text(encArgs) .. ")" end
    if tag == "skip" then
        if type(first) == "table" and first.t == "string" and first.v == "Voted" then return "Skip wave" end
        return "Skip wave " .. Codec:text(encArgs)
    end
    if tag == "playAgain" then return "Play again" end
    if tag == "exit" then return "Exit " .. Codec:text(encArgs) end
    if tag == "elevator" then return "Elevator " .. Codec:text(encArgs) end
    local name = tostring(path):match("([^%.]+)$") or tostring(path)
    local argsText = Codec:text(encArgs)
    if argsText ~= "" then return name .. "(" .. argsText .. ")" end
    return name .. " -> " .. tostring(method or "FireServer")
end

--========================================================
-- §11 Reloader - queue_on_teleport auto-reload
--========================================================
local Reloader = { armed = false, sourcePath = nil, lastError = nil }

local function parseScriptVersion(src)
    if type(src) ~= "string" then return nil end
    local v = src:match("local%s+SCRIPT_VERSION%s*=%s*(%d+%.?%d*)")
    return v and tonumber(v) or nil
end

function Reloader:readSelf()
    if type(isfile) ~= "function" or type(readfile) ~= "function" then
        return nil, "readfile is not available in this executor"
    end
    local p = Config.data.scriptPath
    if type(p) ~= "string" or p == "" then
        return nil, "script path is empty"
    end
    if JsonFile:exists(p) then
        local ok, src = pcall(readfile, p)
        if ok and type(src) == "string" and #src > 0 then return src, p end
    end
    return nil, "script file was not found: " .. p
end

function Reloader:ensureSelf()
    if type(writefile) ~= "function" or type(isfile) ~= "function" then return end
    local target = Config.data.scriptPath
    if type(target) ~= "string" or target == "" then return end
    local dir = target:match("^(.*)[/\\][^/\\]+$")
    if dir then JsonFile:folder(dir) end

    local localExists = isfile(target)
    local localVersion = nil
    if localExists then
        local ok, src = pcall(readfile, target)
        if ok and type(src) == "string" then
            localVersion = parseScriptVersion(src)
        end
    end

    local remoteSrc = nil
    local okFetch, res = pcall(function() return game:HttpGet(SCRIPT_URL) end)
    if okFetch and type(res) == "string" and #res > 0 then
        remoteSrc = res
    end
    local remoteVersion = remoteSrc and parseScriptVersion(remoteSrc) or nil

    local shouldWrite = false
    if not localExists then
        shouldWrite = true
    elseif remoteVersion and (not localVersion or remoteVersion > localVersion) then
        shouldWrite = true
    end

    if shouldWrite then
        if remoteSrc then
            local ok, err = pcall(writefile, target, remoteSrc)
            if ok then
                Log:line("info", ("Script written: %s (v%s)"):format(target, tostring(remoteVersion or "?")))
            else
                Log:line("err", "Failed to write script: " .. tostring(err))
            end
        else
            Log:line("warn", "Cannot create/update script: fetch failed")
        end
    end
end

function Reloader:arm(force)
    if not Config.data.autoReload then
        self.armed = false
        return false, "disabled in settings"
    end
    if type(queue_on_teleport) ~= "function" then
        self.lastError = "queue_on_teleport is not available"
        return false, self.lastError
    end
    if self.armed and not force then return true end
    local src, pathOrErr = self:readSelf()
    if not src then
        self.lastError = pathOrErr
        return false, pathOrErr
    end
    local ok, err = pcall(queue_on_teleport, src)
    if ok then
        self.armed = true
        self.sourcePath = pathOrErr
        self.lastError = nil
        return true
    end
    self.lastError = tostring(err)
    return false, self.lastError
end

function Reloader:status()
    if not Config.data.autoReload then return "off" end
    if self.armed then
        local name = tostring(self.sourcePath or ""):match("([^/\\]+)$")
        return name and ("on · " .. name) or "on"
    end
    return "off · " .. tostring(self.lastError or "disabled")
end

local Engine, UI

--========================================================
-- §12 Lobby - cabin choice and character teleport
--========================================================
local Lobby = { entering = false }

function Lobby:mode(modeKey)
    local modes = Config.data.lobby.modes
    if type(modes) == "table" and type(modeKey) == "string" and modes[modeKey] then
        return modes[modeKey], modeKey
    end
    if type(modes) == "table" and modes.story then
        return modes.story, "story"
    end
    return { cabins = {}, positions = {} }, "story"
end

function Lobby:position(name, modeKey)
    local mode = self:mode(modeKey)
    local pos = mode.positions and mode.positions[name]
    if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) and tonumber(pos.z) then
        return Vector3.new(tonumber(pos.x), tonumber(pos.y), tonumber(pos.z))
    end
    return nil
end

function Lobby:character()
    local players = Host.players
    local player = Host.player
    if not player and players then
        player = players.LocalPlayer
        if player then Host.player = player end
    end
    if not player then return nil, nil end
    local ok, char = pcall(function() return player.Character end)
    char = ok and char or nil
    local hrp = nil
    if char then
        local okH, h = pcall(function() return char:FindFirstChild("HumanoidRootPart") end)
        hrp = okH and h or nil
    end
    return char, hrp
end

function Lobby:enter(modeKey)
    if Host.placeKind ~= "lobby" then return false, nil end
    local mode, resolvedKey = self:mode(modeKey)
    local names = mode.cabins
    if type(names) ~= "table" or #names == 0 then
        Log:line("warn", "No cabin configured for mode: " .. tostring(resolvedKey))
        return false, nil
    end
    if self.entering then return true, names[1] end
    self.entering = true
    local token = Engine.token

    local accepted = nil
    local conn = nil
    local exitRemote = nil
    local waitUntil = os.clock() + 10
    while Host.alive and Engine:still(token) and os.clock() < waitUntil do
        exitRemote = Remotes:find("Main.Exit")
        if exitRemote then break end
        task.wait(0.1)
    end

    if exitRemote then
        local exitSig = Remotes:signal(exitRemote, "OnClientEvent")
        if exitSig and type(exitSig.Connect) == "function" then
            conn = exitSig:Connect(function(...)
                local arg1, arg2 = ...
                Log:line("info", ("Main.Exit event: %s, %s"):format(tostring(arg1), tostring(arg2)))
                if type(arg1) == "string" and arg2 then
                    accepted = arg1
                end
            end)
        else
            Log:line("warn", "Main.Exit OnClientEvent unavailable; blind teleport only")
        end
    else
        Log:line("warn", "Main.Exit remote not found; blind teleport only")
    end

    local function isActive()
        return Host.alive and Engine:still(token) and (Engine:isMode("recording") or Engine:isMode("playing"))
    end

    local deadline = os.clock() + 10
    while isActive() and not accepted do
        local _, hrp = self:character()
        if hrp then break end
        if os.clock() > deadline then break end
        task.wait(0.1)
    end

    local idx = 1
    local pref = Config.data.lobby.preferredCabin
    if type(pref) == "string" and pref ~= "auto" then
        for i, n in ipairs(names) do
            if n == pref then idx = i; break end
        end
    end

    local ok, err = pcall(function()
        repeat
            if not isActive() or accepted then break end
            local cabin = names[idx]
            local pos = self:position(cabin, resolvedKey)
            if pos then
                local _, hrp = self:character()
                if hrp then
                    pcall(function() hrp.CFrame = CFrame.new(pos.X, pos.Y, pos.Z) end)
                    local waitStartUntil = os.clock() + 0.5
                    while os.clock() < waitStartUntil and isActive() and not accepted do
                        task.wait(0.05)
                    end
                    if isActive() and not accepted then
                        local startRemote = Remotes:find("Main.Start")
                        if startRemote then
                            pcall(function() startRemote:FireServer(cabin) end)
                            Log:line("info", "Main.Start sent for " .. tostring(cabin))
                        end
                    end
                end
                local untilT = os.clock() + 3.0
                while os.clock() < untilT and isActive() and not accepted do
                    task.wait(0.1)
                end
            else
                Log:line("warn", "Cabin position not found: " .. tostring(cabin))
            end
            idx = idx + 1
            if idx > #names then idx = 1 end
        until not isActive() or accepted
    end)

    if conn then pcall(function() conn:Disconnect() end) end
    self.entering = false

    if err then
        Log:line("err", "Lobby enter error: " .. tostring(err))
        return false, nil
    end
    if accepted then
        Log:line("info", "Entered cabin " .. tostring(accepted))
        return true, accepted
    end
    if isActive() then Log:line("warn", "Failed to enter cabin (no Exit event)") end
    return false, nil
end

--========================================================
-- §13 Hooks - game events + remote capture (FireServer/InvokeServer)
--========================================================
local Hooks = {
    active = false,
    hooked = {},
    originals = {},
    namecallInstalled = false,
    namecallOriginal = nil,
    namecallFn = nil,
    mapOrigin = nil,
    mapReadyAt = 0,
    mapReadySeq = 0,
    skipFirstMapReady = false,
    matchStartsAt = 0,
    matchStartsAtConn = nil,
    valuesConnected = false,
    completedSeq = 0,
    watchGen = 0,
    mapConnected = false,
    doneConnected = false,
    conns = {},
    lastError = nil,
}

function Hooks:watch()
    self:unwatch()
    self.watchGen = self.watchGen + 1
    local gen = self.watchGen
    local function connect()
        if not self.mapConnected then
            local mapRemote = Remotes:find("Misc.MapReady")
            local mapSig = Remotes:signal(mapRemote, "OnClientEvent")
            if mapSig and type(mapSig.Connect) == "function" then
                local conn = mapSig:Connect(function(arg)
                    if typeof(arg) == "Vector3" then
                        if self.skipFirstMapReady then
                            self.skipFirstMapReady = false
                            return
                        end
                        self.mapOrigin = arg
                        self.mapReadyAt = os.clock()
                        self.mapReadySeq = self.mapReadySeq + 1
                        Engine:onMapReady()
                    end
                end)
                table.insert(self.conns, conn)
                self.mapConnected = true
            end
        end
        if not self.doneConnected then
            local doneRemote = Remotes:find(Config.data.rejoin.completedRemote)
            local doneSig = Remotes:signal(doneRemote, "OnClientEvent")
            if doneSig and type(doneSig.Connect) == "function" then
                local conn = doneSig:Connect(function()
                    self.completedSeq = self.completedSeq + 1
                    Engine:onCompleted()
                end)
                table.insert(self.conns, conn)
                self.doneConnected = true
            end
        end
        if not self.valuesConnected then
            local values = Host.replicated and Host.replicated:FindFirstChild("Values")
            if values then
                local function handleMatchStartsAt()
                    local v = values:GetAttribute("MatchStartsAt")
                    if v ~= nil then
                        self.matchStartsAt = v
                        Engine:onMatchStartsAt(v)
                    else
                        self.matchStartsAt = 0
                    end
                end
                local ok, conn = pcall(function()
                    return values:GetAttributeChangedSignal("MatchStartsAt"):Connect(handleMatchStartsAt)
                end)
                if ok and conn then
                    self.matchStartsAtConn = conn
                    self.valuesConnected = true
                    handleMatchStartsAt()
                end
            end
        end
        return self.mapConnected and self.doneConnected
    end
    if connect() then return end
    task.spawn(function()
        local deadline = os.clock() + 20
        while Host.alive and self.watchGen == gen and os.clock() < deadline do
            task.wait(0.1)
            if connect() then return end
        end
        if Host.alive and self.watchGen == gen then
            Log:line("warn", "Hooks:watch timeout (map=" .. tostring(self.mapConnected) .. " done=" .. tostring(self.doneConnected) .. ")")
        end
    end)
end

function Hooks:unwatch()
    self.watchGen = self.watchGen + 1
    self.mapConnected = false
    self.doneConnected = false
    self.skipFirstMapReady = false
    if self.matchStartsAtConn then
        pcall(function() self.matchStartsAtConn:Disconnect() end)
        self.matchStartsAtConn = nil
    end
    self.valuesConnected = false
    self.matchStartsAt = 0
    for _, conn in ipairs(self.conns) do
        pcall(function() conn:Disconnect() end)
    end
    self.conns = {}
end

function Hooks:installMethod(method)
    if self.originals[method] then return true end
    if type(hookfunction) ~= "function" then return false end
    local root = Remotes:root()
    if not root then
        self.lastError = "remotes not loaded"
        return false
    end
    local sample = nil
    for _, d in ipairs(root:GetDescendants()) do
        if method == "FireServer" then
            if (d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent")) and type(d[method]) == "function" then
                sample = d
                break
            end
        elseif method == "InvokeServer" then
            if d:IsA("RemoteFunction") and type(d[method]) == "function" then
                sample = d
                break
            end
        end
    end
    if not sample then
        self.lastError = "no remote sample for " .. method
        return false
    end
    local fn = sample[method]
    if type(fn) ~= "function" then return false end
    local probe = {}
    local seen = false
    local wrapper = function(inst, ...)
        if inst == probe then
            seen = true
            return nil
        end
        return Engine:onRemoteCall(method, inst, ...)
    end
    local ok, orig = pcall(hookfunction, fn, wrapper)
    if not ok then
        self.lastError = "hookfunction failed: " .. tostring(orig)
        return false
    end
    pcall(fn, probe)
    if not seen then
        self.lastError = "hookfunction did not intercept " .. method
        return false
    end
    self.originals[method] = orig
    self.hooked[method] = true
    Log:line("info", "Capture hook installed: " .. method)
    return true
end

function Hooks:installNamecall()
    if self.namecallInstalled then return true end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
        self.lastError = "no namecall hook support"
        return false
    end
    local hooks = self
    if not self.namecallFn then
        self.namecallFn = function(inst, ...)
            local m = getnamecallmethod()
            if m == "FireServer" or m == "InvokeServer" then
                return Engine:onRemoteCall(m, inst, ...)
            end
            return hooks:passThrough(m or "", inst, ...)
        end
    end
    local ok, orig = pcall(hookmetamethod, game, "__namecall", self.namecallFn)
    if not ok or type(orig) ~= "function" then
        self.lastError = "hookmetamethod failed: " .. tostring(orig)
        return false
    end
    self.namecallOriginal = orig
    self.namecallInstalled = true
    Log:line("info", "Capture hook installed: namecall")
    return true
end

function Hooks:install()
    if self.active then return true end
    if not Remotes:root() then
        self.lastError = "remotes not loaded"
        return false
    end
    self.lastError = nil

    if self:installNamecall() then
        self.active = true
        return true
    end

    if self:installMethod("FireServer") or self:installMethod("InvokeServer") then
        self.active = true
        Log:line("warn", "fallback hook")
        return true
    end
    Log:line("err", "Capture hooks unavailable: " .. tostring(self.lastError))
    return false
end

function Hooks:passThrough(method, inst, ...)
    local orig = self.originals[method]
    if orig then return orig(inst, ...) end
    if self.namecallOriginal then return self.namecallOriginal(inst, ...) end
    return nil
end

function Hooks:disable()
    if self.namecallInstalled and self.namecallOriginal then
        pcall(hookmetamethod, game, "__namecall", self.namecallOriginal)
        self.namecallInstalled = false
        self.namecallOriginal = nil
    end
    if type(restorefunction) == "function" then
        for _, orig in pairs(self.originals) do
            pcall(restorefunction, orig)
        end
    end
    self.originals = {}
    self.hooked = {}
    self.active = false
end

--========================================================
-- §14 Engine - recording, playback, resume, popup flow
--========================================================
local LOBBY_RECORD_DELAY = 1.0
local LOBBY_PLAY_DELAY = 0.5
local PLAY_AGAIN_SETTLE = 4.0

Engine = {
    mode = "idle",
    macro = nil,
    state = nil,
    token = 0,
    subs = {},
    popup = nil,
    recAwaitingMap = false,
    recAwaitingMatchStart = false,
    recMapBaseline = 0,
    recStartClock = 0,
    playIndex = 0,
    playTotal = 0,
    playAnchor = 0,
    status = "Idle",
    voteServerSeq = 0,
}

function Engine:isMode(m)
    return self.mode == m
end

function Engine:still(token)
    return Host.alive and self.token == token
end

function Engine:subscribe(fn)
    table.insert(self.subs, fn)
end

function Engine:emit()
    for _, fn in ipairs(self.subs) do pcall(fn, self) end
end

function Engine:setStatus(text)
    self.status = text
end

function Engine:argv(v, fallback)
    if v == nil then return fallback end
    return tostring(v)
end

function Engine:recElapsed()
    if self.recAwaitingMap or self.recAwaitingMatchStart then return 0 end
    if (self.recStartClock or 0) <= 0 then return 0 end
    return math.max(0, workspace:GetServerTimeNow() - self.recStartClock)
end

function Engine:beginRecClock(startAt)
    self.recStartClock = startAt or Hooks.matchStartsAt or workspace:GetServerTimeNow()
    self.recAwaitingMap = false
    self.recAwaitingMatchStart = false
    if self.state then
        self.state.elapsed = 0
        State:write(self.state)
    end
    self:setStatus("Recording")
    self:emit()
    UI:refresh()
    Log:line("info", ("Recording clock started @ %.3f"):format(self.recStartClock))
    self:autoSpeedOnRecord()
end

function Engine:isAllowed(rel)
    if rel == "Main.Exit" or rel == "Main.Elevator" or rel == "Misc.MapReady" or rel == "Main.Completed" then return false end
    if rel:find("PlayAgain", 1, true) then return false end
    for _, p in ipairs(Config.data.record.allowedRemotes or {}) do
        if p == rel then return true end
    end
    return false
end

function Engine:onRemoteCall(method, inst, ...)
    local callTime = workspace:GetServerTimeNow()
    local results = Util:pack(Hooks:passThrough(method, inst, ...))
    local okFull, full = pcall(function() return inst:GetFullName() end)
    local rel = (okFull and type(full) == "string") and Remotes:strip(full) or nil
    if rel == "Main.Vote" and method == "FireServer" then
        self.voteServerSeq = (self.voteServerSeq or 0) + 1
    end
    if self:isMode("recording") then
        local args = Util:pack(...)
        local ok, err = pcall(self.recordRemote, self, method, inst, args, callTime)
        if not ok then Log:line("err", "Capture error: " .. tostring(err)) end
    elseif self:isMode("playing") then
        if rel == "Main.Leave" then
            Log:line("info", "Player left match; playback stopped")
            self:stop()
        end
    end
    return Util:unpack(results, 1, results.n)
end

function Engine:recordRemote(method, inst, packed, callTime)
    local macro = self.macro
    if not macro then return end
    local ok, full = pcall(function() return inst:GetFullName() end)
    if not ok or type(full) ~= "string" then return end
    local rel = Remotes:strip(full)
    if not rel then return end
    if rel == "Misc.MapReady" then return end
    macro.meta = macro.meta or {}
    local n = packed.n
    if rel == "Main.ModifierVote" then
        local mod = self:argv(packed[1], macro.meta.modifier or "Nice")
        if mod == "Nice" or mod == "Naughty" then
            macro.meta.modifier = mod
        end
        self:emit()
        UI:refresh()
        return
    end
    if rel == "Main.Vote" then
        macro.meta.game = self:argv(packed[1], macro.meta.game or "1")
        macro.meta.night = self:argv(packed[2], macro.meta.night or "1")
        macro.meta.difficulty = self:argv(packed[3], macro.meta.difficulty or "1")
        self:emit()
        UI:refresh()
        return
    end
    if rel == "Main.Speed" then
        if packed[1] == "Toggle" then
            macro.meta.autoSpeed = true
            local t = 0
            if self.recStartClock and self.recStartClock > 0 and callTime then
                t = callTime - self.recStartClock
            end
            if type(macro.meta.speedEvents) ~= "table" then macro.meta.speedEvents = {} end
            table.insert(macro.meta.speedEvents, { t = t, value = "Toggle" })
            self:emit()
            UI:refresh()
        end
        return
    end
    if self.recAwaitingMap or self.recAwaitingMatchStart then return end
    if (self.recStartClock or 0) <= 0 then return end
    if not self:isAllowed(rel) then return end
    local enc = {}
    for i = 1, n do
        local v = packed[i]
        if v == nil then
            enc[i] = { t = "nil" }
        else
            enc[i] = Codec:encode(v, {}, 0)
        end
    end
    local t = callTime and (callTime - self.recStartClock) or self:recElapsed()
    local step = {
        kind = "remote",
        path = rel,
        method = method,
        args = enc,
        t = t,
        place = "game",
        tag = Remotes:classify(rel),
        label = Remotes:describe(rel, method, enc),
    }
    local origin = Hooks.mapOrigin
    if origin then step.spawn = { origin.X, origin.Y, origin.Z } end
    table.insert(macro.steps, step)
    if t > (tonumber(macro.duration) or 0) then macro.duration = t end
    if self.state then
        self.state.elapsed = t
        self.state.macro = macro
    end
    self:emit()
    UI:refresh()
    Log:line("step", ("+ %.2fs  %s"):format(t, tostring(step.label or rel)))
end

function Engine:ensureHooks(token)
    if Hooks.active then return end
    local t = token or self.token
    task.spawn(function()
        local deadline = os.clock() + 20
        while Host.alive and self.token == t and not Hooks.active and os.clock() < deadline do
            if Hooks:install() then return end
            task.wait(0.2)
        end
    end)
end

function Engine:startTicker()
    local token = self.token
    local lastSteps = 0
    task.spawn(function()
        while self:still(token) and (self:isMode("recording") or self:isMode("playing")) do
            task.wait(0.5)
            if not self:still(token) then break end
            local st = self.state
            if st then
                if self:isMode("recording") then
                    st.elapsed = self:recElapsed()
                    local n = self.macro and #(self.macro.steps or {}) or 0
                    if n ~= lastSteps then
                        st.macro = self.macro
                        lastSteps = n
                    end
                end
                st.place = Host.placeKind
                State:write(st)
            end
            self:emit()
            UI:refresh()
        end
    end)
end

function Engine:fireVote(meta)
    if type(meta) ~= "table" or meta.game == nil then return false end
    local modes = Config.data.lobby.modes
    local md = (modes and type(meta.mode) == "string") and modes[meta.mode] or nil
    if md and md.noVote then
        return false
    end
    local gameArg, nightArg, diffArg = tostring(meta.game), tonumber(meta.night) or 1, tonumber(meta.difficulty) or 1
    local function attempt()
        local remote = Remotes:find("Main.Vote")
        if not remote then return nil end
        return pcall(function() remote:FireServer(gameArg, nightArg, diffArg) end)
    end
    local first = attempt()
    if first ~= nil then return first end
    local token = self.token
    if self.voteToken == token then return false end
    self.voteToken = token
    task.spawn(function()
        local deadline = os.clock() + 8
        while Host.alive and self.token == token and os.clock() < deadline do
            task.wait(0.1)
            if (self.voteServerSeq or 0) > 0 then break end
            local res = attempt()
            if res ~= nil then
                if res then Log:line("info", "Main.Vote sent after remotes loaded") end
                break
            end
        end
        if self.voteToken == token then self.voteToken = nil end
    end)
    return false
end

function Engine:fireModifierVote(meta)
    if type(meta) ~= "table" then return false end
    local modifier = meta.modifier or "Nice"
    if modifier ~= "Nice" and modifier ~= "Naughty" then
        modifier = "Nice"
    end
    local remote = Remotes:find("Main.ModifierVote")
    if not remote then
        Log:line("warn", "ModifierVote remote not found")
        return false
    end
    local ok = pcall(function() remote:FireServer(modifier) end)
    if ok then
        Log:line("info", "ModifierVote sent: " .. modifier)
    end
    return ok
end

function Engine:fireSpeed()
    local remote = Remotes:find("Main.Speed")
    if not remote then return false end
    return pcall(function() remote:FireServer("Toggle") end)
end

function Engine:autoSpeedOnRecord()
    local macro = self.macro
    if not macro then return false end
    macro.meta = macro.meta or {}
    if macro.meta.autoSpeed ~= true then return false end
    local md = Config.data.lobby.modes and Config.data.lobby.modes[macro.meta.mode]
    if md and md.hasModifier then
        return false
    end
    return self:fireSpeed()
end

function Engine:firePlayAgain()
    if Config.data.rejoin.enabled == false then return false end
    local remote = Remotes:find(Config.data.rejoin.playAgainRemote)
    if not remote then return false end
    return pcall(function() remote:FireServer(true) end)
end

function Engine:startRecording()
    if not self:isMode("idle") then
        UI:toast("Busy: " .. tostring(self.mode))
        return false
    end
    local name = UI:macroName()
    if not name or name == "" then name = "Macro " .. os.date("%H:%M:%S") end
    local macro = Macros:create(name)
    local preset = Config.data.record.preset
    macro.meta = {
        mode = preset.mode or "story",
        game = tostring(preset.game or 1),
        night = tostring(preset.night or 1),
        difficulty = tostring(preset.difficulty or 1),
        modifier = preset.modifier or "Nice",
        autoSpeed = Config.data.playback.autoSpeed == true,
    }
    macro.steps = {}
    macro.duration = 0
    self.token = self.token + 1
    local token = self.token
    self.macro = macro
    self.popup = nil
    UI:hidePopup()
    self.recStartClock = 0
    Reloader:arm(true)
    if Host.placeKind == "game" then
        if Hooks.mapReadySeq > 0 or (self.voteServerSeq or 0) > 0 then
            Log:line("warn", "Cannot start recording: vote already sent or map already ready")
            UI:toast("Too late: vote sent or map ready")
            return false
        end
        self.mode = "recording"
        self.recAwaitingMap = false
        self.recMapBaseline = Hooks.mapReadySeq
        self.state = { mode = "record", macroId = macro.id, name = macro.name, place = "game", elapsed = 0, macro = macro }
        State:write(self.state)
        self:ensureHooks(token)
        self:fireVote(macro.meta)
        if Hooks.matchStartsAt > 0 then
            self:beginRecClock(Hooks.matchStartsAt)
        else
            self.recAwaitingMatchStart = true
        end
        local md = Config.data.lobby.modes and Config.data.lobby.modes[macro.meta.mode]
        if md and md.hasModifier then
            task.delay(0.2, function()
                if self:still(token) and self:isMode("recording") then
                    self:fireModifierVote(macro.meta)
                    if macro.meta.autoSpeed then self:fireSpeed() end
                end
            end)
        end
        self:setStatus("Recording · waiting for map")
        self:startTicker()
        Log:line("info", "Recording started in game: " .. macro.name)
    elseif Host.placeKind == "lobby" then
        self.mode = "recording"
        self.recAwaitingMap = false
        self.state = { mode = "record", macroId = macro.id, name = macro.name, place = "game", elapsed = 0, macro = macro }
        State:write(self.state)
        self:ensureHooks(token)
        self:setStatus("Recording · entering cabin")
        self:startTicker()
        task.delay(LOBBY_RECORD_DELAY, function()
            if not self:still(token) or not self:isMode("recording") then return end
            if Host.placeKind ~= "lobby" then return end
            Lobby:enter(macro.meta.mode)
            self:setStatus("Recording · entering match")
            self:emit()
            UI:refresh()
        end)
        Log:line("info", "Recording armed in lobby: " .. macro.name)
    end
    self:emit()
    UI:refresh()
    return true
end

function Engine:finishRecording(reason)
    if not self:isMode("recording") then return end
    local macro = self.macro
    self.mode = "idle"
    self.token = self.token + 1
    self.recAwaitingMap = false
    self.recAwaitingMatchStart = false
    self.voteServerSeq = 0
    Hooks:disable()
    self.state = nil
    State:write(nil)
    if macro then
        macro.steps = macro.steps or {}
        local last = 0
        for _, s in ipairs(macro.steps) do
            local t = tonumber(s.t) or 0
            if t > last then last = t end
        end
        local total = last
        if (self.recStartClock or 0) > 0 then
            local elapsed = workspace:GetServerTimeNow() - self.recStartClock
            if elapsed > total then total = elapsed end
        end
        macro.duration = total
        macro.meta = macro.meta or {}
        if reason == "Completed" then
            Macros:save(macro)
        end
        if Host.placeKind == "game" then
            self.popup = {
                kind = "record",
                macroId = macro.id,
                name = macro.name,
                steps = #macro.steps,
                duration = macro.duration,
                meta = macro.meta,
                reason = reason or "Completed",
            }
        else
            self.popup = nil
        end
        Log:line("info", ("Recording finished: %s (%d steps, %s, %s)"):format(
            tostring(macro.name), #macro.steps, Util:duration(macro.duration), tostring(reason or "Completed")))
    end
    self.macro = nil
    self:setStatus("Idle")
    Macros:reload()
    self:emit()
    if self.popup then
        UI:showPopup(self.popup)
    else
        UI:hidePopup()
    end
    UI:refresh()
end

function Engine:onMapReady()
    self.voteServerSeq = 0
    if self:isMode("recording") and self.recAwaitingMap and Hooks.mapReadySeq > self.recMapBaseline then
        local md = self.macro and Config.data.lobby.modes and Config.data.lobby.modes[self.macro.meta.mode]
        if md and md.hasModifier then
            local token = self.token
            task.delay(2.0, function()
                if self:still(token) and self:isMode("recording") then
                    self:fireModifierVote(self.macro.meta)
                    if self.macro.meta.autoSpeed then
                        self:fireSpeed()
                    end
                end
            end)
        end
        if Hooks.matchStartsAt > 0 then
            self:beginRecClock(Hooks.matchStartsAt)
        else
            self.recAwaitingMatchStart = true
        end
    end
    self:emit()
    UI:refresh()
end

function Engine:onMatchStartsAt(v)
    if self:isMode("recording") and self.recAwaitingMatchStart then
        self:beginRecClock(v)
    end
    self:emit()
    UI:refresh()
end

function Engine:onCompleted()
    if self:isMode("recording") then
        self:finishRecording("Completed")
    end
end

function Engine:playAgain()
    local popup = self.popup
    if not popup then return end
    Macros:reload()
    local macro = Macros.byId[popup.macroId]
    self.popup = nil
    UI:hidePopup()
    if not macro then
        UI:toast("Macro not found")
        self:emit()
        return
    end
    if Host.placeKind == "game" then
        Hooks.matchStartsAt = 0
        if macro.meta and (macro.meta.mode == "event" or macro.meta.mode == "eventEndless") then
            Hooks.skipFirstMapReady = true
        end
        self:firePlayAgain()
        self.mode = "playing"
        self.macro = macro
        self.token = self.token + 1
        local token = self.token
        self.state = { mode = "play", macroId = macro.id, name = macro.name, place = "game", elapsed = 0 }
        State:write(self.state)
        Reloader:arm(true)
        self:setStatus("Play Again sent")
        self:startTicker()
        Log:line("info", "Play Again sent; playback armed for the next round")
        self:emit()
        UI:refresh()
        task.spawn(function()
            self:playLoop(macro, token)
        end)
    elseif Host.placeKind == "lobby" then
        self:lobbyPlay(macro)
    else
        --if i will add new places like trading plaza or afk area
    end
end

function Engine:closePopup()
    self.popup = nil
    UI:hidePopup()
    self:emit()
end

function Engine:stop()
    local was = self.mode
    self.mode = "idle"
    self.token = self.token + 1
    self.recAwaitingMap = false
    self.recAwaitingMatchStart = false
    self.voteServerSeq = 0
    Hooks:disable()
    self.state = nil
    State:write(nil)
    self.macro = nil
    self.popup = nil
    self.playIndex = 0
    self.playTotal = 0
    self.playAnchor = 0
    self:setStatus("Idle")
    UI:hidePopup()
    self:emit()
    UI:refresh()
    if was ~= "idle" then Log:line("info", "Stopped") end
end

function Engine:sleep(sec, token)
    local untilT = os.clock() + sec
    while os.clock() < untilT do
        if not self:still(token) or not self:isMode("playing") then return false end
        task.wait(math.min(0.1, math.max(0.01, untilT - os.clock())))
    end
    return self:still(token) and self:isMode("playing")
end

function Engine:waitMapReady(baseline, token)
    while self:still(token) and self:isMode("playing") do
        if Hooks.mapReadySeq > baseline then return true end
        task.wait(0.05)
    end
    return false
end

function Engine:shiftValue(v, dx, dy, dz, depth)
    depth = depth or 0
    if depth > 4 then return v end
    local tv = typeof(v)
    if tv == "CFrame" then
        local ok, comps = pcall(function() return { v:GetComponents() } end)
        if ok and type(comps) == "table" and #comps == 12 then
            return CFrame.new(
                comps[1] + dx, comps[2] + dy, comps[3] + dz,
                comps[4], comps[5], comps[6], comps[7], comps[8], comps[9], comps[10], comps[11], comps[12]
            )
        end
        return v
    elseif tv == "Vector3" then
        return Vector3.new(v.X + dx, v.Y + dy, v.Z + dz)
    elseif tv == "table" then
        local out = {}
        for k, val in pairs(v) do
            out[k] = self:shiftValue(val, dx, dy, dz, depth + 1)
        end
        return out
    end
    return v
end

function Engine:shiftArgs(args, n, step, origin)
    local spawn = step.spawn
    if type(spawn) ~= "table" or #spawn ~= 3 or not origin then return args end
    local dx, dy, dz = origin.X - spawn[1], origin.Y - spawn[2], origin.Z - spawn[3]
    if math.abs(dx) + math.abs(dy) + math.abs(dz) < 1e-4 then return args end
    for i = 1, n do
        args[i] = self:shiftValue(args[i], dx, dy, dz, 0)
    end
    return args
end

function Engine:fireStep(step, origin, preArgs, preN, preMissing)
    local remote = Remotes:find(step.path)
    if not remote then
        Log:line("warn", "Remote not found: " .. tostring(step.path))
        return false
    end
    local args, n, missing
    if preArgs then
        args, n, missing = preArgs, preN or 0, preMissing == true
    else
        args, n, missing = Codec:decodeArgs(step.args)
    end
    if missing then
        Log:line("warn", "Skipped " .. tostring(step.label or step.path) .. " (target instance missing)")
        return false
    end
    args = self:shiftArgs(args, n, step, origin)
    local method = step.method or "FireServer"
    local ok, err
    if method == "InvokeServer" then
        ok, err = pcall(function() return remote:InvokeServer(Util:unpack(args, 1, n)) end)
    else
        ok, err = pcall(remote.FireServer, remote, Util:unpack(args, 1, n))
    end
    if not ok then
        Log:line("err", "Replay failed for " .. tostring(step.label or step.path) .. ": " .. tostring(err))
        return false
    end
    return true
end

function Engine:playLoop(macro, token)
    local mapBaseline = Hooks.mapReadySeq
    while self:still(token) and self:isMode("playing") do
        if Hooks.mapReadySeq > 0 and macro.meta and
           (macro.meta.mode == "event" or macro.meta.mode == "eventEndless") then
            Hooks.skipFirstMapReady = true
        end
        self:fireVote(macro.meta)
        self.playAnchor = 0
        self:setStatus("Playing · Waiting for map ready")
        self:emit()
        UI:refresh()
        if not self:waitMapReady(mapBaseline, token) then return end

        local md = Config.data.lobby.modes and Config.data.lobby.modes[macro.meta.mode]
        local isEventEndless = md and md.hasModifier
        local speedEvents = type(macro.meta.speedEvents) == "table" and macro.meta.speedEvents or {}
        local hasSpeedEvents = #speedEvents > 0

        if isEventEndless then
            task.delay(3.0, function()
                if not self:still(token) or not self:isMode("playing") then return end
                self:fireModifierVote(macro.meta)
                if macro.meta.autoSpeed and not hasSpeedEvents then
                    self:fireSpeed()
                end
            end)
        end

        local mpDeadline = os.clock() + 30
        while self:still(token) and Hooks.matchStartsAt <= 0 and os.clock() < mpDeadline do
            task.wait(0.05)
        end
        if not self:still(token) then return end
        local anchor = Hooks.matchStartsAt
        if anchor <= 0 then
            Log:line("warn", "MatchStartsAt not received")
            return
        end
        local origin = Hooks.mapOrigin
        self.playAnchor = anchor
        self:setStatus("Playing")
        self:emit()
        UI:refresh()

        local completedBaseline = Hooks.completedSeq

        if not isEventEndless and macro.meta.autoSpeed and not hasSpeedEvents then
            local waitStart = anchor - workspace:GetServerTimeNow()
            if waitStart > 0 then
                task.delay(waitStart, function()
                    if self:still(token) and self:isMode("playing") then
                        self:fireSpeed()
                    end
                end)
            else
                self:fireSpeed()
            end
        end

        local speedIdx = 1
        local function fireDueSpeeds(untilT)
            while speedIdx <= #speedEvents do
                local ev = speedEvents[speedIdx]
                local evDue = anchor + (tonumber(ev.t) or 0)
                if evDue > untilT then break end
                local waitEv = evDue - workspace:GetServerTimeNow()
                if waitEv > 0 then
                    if not self:sleep(waitEv, token) then return false end
                end
                self:fireSpeed()
                speedIdx = speedIdx + 1
            end
            return true
        end

        local steps = macro.steps or {}
        self.playTotal = #steps
        self.playIndex = 0
        for _, step in ipairs(steps) do
            if not self:still(token) or not self:isMode("playing") then return end
            if Hooks.completedSeq ~= completedBaseline then break end
            if (step.place or "game") == "game" then
                local due = anchor + (tonumber(step.t) or 0)
                if not fireDueSpeeds(due) then return end
                local pArgs, pN, pMissing = Codec:decodeArgs(step.args)
                local waitFor = due - workspace:GetServerTimeNow()
                if waitFor > 0 then
                    if not self:sleep(waitFor, token) then return end
                end
                self:fireStep(step, origin, pArgs, pN, pMissing)
            end
            self.playIndex = self.playIndex + 1
            if self.state then self.state.elapsed = tonumber(step.t) or 0 end
            self:emit()
        end
        if not fireDueSpeeds(math.huge) then return end
        self:setStatus("Playing · waiting for match end")
        self:emit()
        UI:refresh()
        while self:still(token) and self:isMode("playing") and Hooks.completedSeq == completedBaseline do
            task.wait(0.1)
        end
        if not self:still(token) or not self:isMode("playing") then return end
        Hooks.matchStartsAt = 0
        mapBaseline = Hooks.mapReadySeq
        self:firePlayAgain()
        self:setStatus("Playing · Play Again sent")
        self:emit()
        UI:refresh()
        Log:line("info", "Match completed; Play Again sent")
        if not self:sleep(PLAY_AGAIN_SETTLE, token) then return end
    end
end

function Engine:gamePlay(macro)
    self.mode = "playing"
    self.macro = macro
    self.token = self.token + 1
    local token = self.token
    self.state = { mode = "play", macroId = macro.id, name = macro.name, place = "game", elapsed = 0 }
    State:write(self.state)
    Reloader:arm(true)
    self:ensureHooks(token)
    self:setStatus("Playing · starting")
    self:startTicker()
    self:emit()
    UI:refresh()
    Log:line("info", "Playback started: " .. tostring(macro.name))
    task.spawn(function()
        self:playLoop(macro, token)
    end)
end

function Engine:lobbyPlay(macro)
    self.mode = "playing"
    self.macro = macro
    self.token = self.token + 1
    local token = self.token
    self.playIndex = 0
    self.playTotal = 0
    self.playAnchor = 0
    self.state = { mode = "play", macroId = macro.id, name = macro.name, place = "lobby", elapsed = 0 }
    State:write(self.state)
    Reloader:arm(true)
    self:ensureHooks(token)
    self:setStatus("Playing · entering cabin")
    self:startTicker()
    self:emit()
    UI:refresh()
    task.delay(LOBBY_PLAY_DELAY, function()
        if not self:still(token) or not self:isMode("playing") then return end
        Lobby:enter(macro.meta and macro.meta.mode or Config.data.record.preset.mode)
        self:setStatus("Playing · waiting for match")
        self:emit()
        UI:refresh()
    end)
    Log:line("info", "Playback armed in lobby: " .. tostring(macro.name))
end

function Engine:startPlayback(macroId)
    if not self:isMode("idle") then
        UI:toast("Busy: " .. tostring(self.mode))
        return false
    end
    Macros:reload()
    local macro = Macros.byId[macroId]
    if not macro then
        UI:toast("Macro not found")
        return false
    end
    self.popup = nil
    UI:hidePopup()
    if Host.placeKind == "lobby" then
        self:lobbyPlay(macro)
    elseif Host.placeKind == "game" then
        self:gamePlay(macro)
    else
        --if i will add new places like trading plaza or afk area
    end
    return true
end

function Engine:boot()
    local st = State:fresh()
    self.token = self.token + 1
    if not st then return end
    Macros:reload()
    local macro = (st.macroId and Macros.byId[st.macroId]) or st.macro
    if macro then
        macro = Macros:clean(macro)
    end
    if not macro then
        State:write(nil)
        Log:line("warn", "Resume state referenced a missing macro; cleared")
        return
    end
    if st.mode == "record" then
        if Host.placeKind == "game" then
            self.mode = "recording"
            self.macro = macro
            self.recAwaitingMap = true
            self.recMapBaseline = Hooks.mapReadySeq
            st.place = "game"
            st.elapsed = 0
            self.state = st
            State:write(st)
            Reloader:arm(true)
            self:ensureHooks(self.token)
            self:fireVote(macro.meta)
            self:setStatus("Recording · waiting for map")
            self:startTicker()
            Log:line("info", "Recording resumed in game: " .. tostring(macro.name))
            self:emit()
            UI:refresh()
        elseif Host.placeKind == "lobby" and st.place == "game" then
            self.macro = macro
            self.mode = "recording"
            self:finishRecording("Returned to lobby")
        else
            self.state = nil
            State:write(nil)
        end
    elseif st.mode == "play" then
        if Host.placeKind == "lobby" then
            if st.place == "game" then
                Log:line("warn", "Returned to lobby during playback; resuming")
            end
            self:lobbyPlay(macro)
        elseif Host.placeKind == "game" then
            self:gamePlay(macro)
        else
            --if i will add new places like trading plaza or afk area
        end
    else
        self.state = nil
        State:write(nil)
    end
end

--========================================================
-- §15 Theme + Kit - view helpers
--========================================================
local Theme = {
    bg = Color3.fromRGB(15, 17, 27),
    panel = Color3.fromRGB(24, 27, 42),
    panel2 = Color3.fromRGB(34, 38, 58),
    stroke = Color3.fromRGB(55, 62, 96),
    text = Color3.fromRGB(238, 241, 252),
    dim = Color3.fromRGB(152, 160, 190),
    accent = Color3.fromRGB(122, 106, 255),
    good = Color3.fromRGB(72, 196, 132),
    warn = Color3.fromRGB(255, 190, 90),
    bad = Color3.fromRGB(240, 96, 110),
    font = Enum.Font.GothamMedium,
    fontBold = Enum.Font.GothamBold,
}

local Kit = { baseColors = setmetatable({}, { __mode = "k" }) }

function Kit:new(class, props, parent)
    local ok, inst = pcall(Instance.new, class)
    if not ok or not inst then return nil end
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then pcall(function() inst[k] = v end) end
        end
    end
    if parent then pcall(function() inst.Parent = parent end) end
    return inst
end

function Kit:lighten(c, f)
    return Color3.new(
        math.clamp(c.R + (1 - c.R) * f, 0, 1),
        math.clamp(c.G + (1 - c.G) * f, 0, 1),
        math.clamp(c.B + (1 - c.B) * f, 0, 1)
    )
end

function Kit:corner(inst, radius)
    return self:new("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, inst)
end

function Kit:stroke(inst, color, thickness)
    return self:new("UIStroke", { Color = color or Theme.stroke, Thickness = thickness or 1 }, inst)
end

function Kit:tween(inst, props, time, style)
    if not inst or not Host.tween then return nil end
    local ok, tw = pcall(function()
        return Host.tween:Create(inst, TweenInfo.new(time or 0.18, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
    end)
    if ok and tw then
        pcall(function() tw:Play() end)
        return tw
    end
    for k, v in pairs(props) do pcall(function() inst[k] = v end) end
    return nil
end

function Kit:text(parent, text, pos, size, color, textSize, bold, align)
    return self:new("TextLabel", {
        BackgroundTransparency = 1,
        Position = pos,
        Size = size,
        Text = text or "",
        TextColor3 = color or Theme.text,
        TextSize = textSize or 14,
        Font = bold and Theme.fontBold or Theme.font,
        TextXAlignment = align or Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        RichText = false,
    }, parent)
end

function Kit:button(parent, text, pos, size, opts)
    opts = opts or {}
    local base = opts.color or Theme.accent
    local btn = self:new("TextButton", {
        Position = pos,
        Size = size or UDim2.new(0, 120, 0, 34),
        BackgroundColor3 = opts.color or Theme.accent,
        BorderSizePixel = 0,
        Text = text or "",
        TextColor3 = opts.textColor or Theme.text,
        TextSize = opts.textSize or 14,
        Font = Theme.fontBold,
        AutoButtonColor = false,
        ClipsDescendants = true,
    }, parent)
    if not btn then return nil end
    self.baseColors[btn] = base
    self:corner(btn, opts.radius or 9)
    if opts.onClick then
        UI:connect(btn.MouseButton1Click:Connect(function()
            local ok, err = pcall(opts.onClick)
            if not ok then Log:line("err", "Button '" .. tostring(text) .. "': " .. tostring(err)) end
        end))
    end
    if opts.hover ~= false then
        UI:connect(btn.MouseEnter:Connect(function()
            local cur = self.baseColors[btn] or base
            self:tween(btn, { BackgroundColor3 = self:lighten(cur, 0.2) }, 0.12)
        end))
        UI:connect(btn.MouseLeave:Connect(function()
            local cur = self.baseColors[btn] or base
            self:tween(btn, { BackgroundColor3 = cur }, 0.16)
        end))
    end
    return btn
end

function Kit:setButtonColor(btn, color)
    if not btn then return end
    self.baseColors[btn] = color
    pcall(function() btn.BackgroundColor3 = color end)
end

function Kit:textbox(parent, placeholder, pos, size)
    local box = self:new("TextBox", {
        Position = pos,
        Size = size or UDim2.new(0, 240, 0, 36),
        BackgroundColor3 = Theme.panel2,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = placeholder or "",
        PlaceholderColor3 = Theme.dim,
        TextColor3 = Theme.text,
        TextSize = 14,
        Font = Theme.font,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    if box then self:corner(box, 8) end
    return box
end

function Kit:panel(parent, pos, size, color, radius, border)
    local frame = self:new("Frame", {
        Position = pos,
        Size = size,
        BackgroundColor3 = color or Theme.panel,
        BorderSizePixel = 0,
        ClipsDescendants = false,
    }, parent)
    if not frame then return nil end
    self:corner(frame, radius or 12)
    if border ~= false then self:stroke(frame, Theme.stroke, 1) end
    return frame
end

--========================================================
-- §16 UI - CoreGui menu, HUD pill, popup, toast
--========================================================
local DIFFICULTY_NAMES = { "Easy", "Medium", "Hard", "Impossible", "Nightmare" }

UI = {
    built = false,
    conns = {},
    pickers = {},
    toggles = {},
    logLines = {},
    windowOpen = true,
    activeTab = "macros",
    toastToken = 0,
    logDirty = false,
    macroCards = {},
    playButtons = {},
    closed = false,
    savedPos = nil,
    windowIsGroup = false,
    menuTween = nil,
    reopenGui = nil,
    reopenBtn = nil,
}

function UI:connect(conn)
    if conn then table.insert(self.conns, conn) end
    return conn
end

function UI:difficultyName(v)
    return DIFFICULTY_NAMES[tonumber(v) or 1] or tostring(v)
end

function UI:init()
    if not Host.coreGui then return end
    self:buildMain()
    self:buildHud()
    self:buildPopup()
    self:buildToast()
    if Host.uis.TouchEnabled then
        self:buildReopen() -- mobile show button
    end
    self:bindToggleKey()
    self:bindDrag()
    self.built = true
    for i = #Log.entries, 1, -1 do self:appendLog(Log.entries[i]) end
    self:syncPickers()
    self:syncSettings()
    self:refreshMacros()
    self:refresh()
    Log:subscribe(function(entry) self:appendLog(entry) end)
    Engine:subscribe(function() self:refresh() end)
end

function UI:buildMain()
    local gui = Kit:new("ScreenGui", {
        Name = "BetterMacro_Main",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 50,
        Enabled = true,
    }, Host.coreGui)
    self.gui = gui

    local w = Kit:new("CanvasGroup", {
        Name = "Window",
        Position = UDim2.new(0.5, -340, 0.5, -260),
        Size = UDim2.new(0, 680, 0, 520),
        BackgroundColor3 = Theme.bg,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        GroupTransparency = 0,
    }, gui)
    if not w then
        w = Kit:new("Frame", {
            Name = "Window",
            Position = UDim2.new(0.5, -340, 0.5, -260),
            Size = UDim2.new(0, 680, 0, 520),
            BackgroundColor3 = Theme.bg,
            BorderSizePixel = 0,
            ClipsDescendants = true,
        }, gui)
    end
    self.window = w
    self.windowIsGroup = (w ~= nil and w:IsA("CanvasGroup"))
    Kit:corner(w, 16)
    Kit:stroke(w, Theme.stroke, 1.5)

    -- header
    local header = Kit:new("Frame", {
        Name = "Header",
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 0, 56),
        BackgroundColor3 = Theme.panel,
        BorderSizePixel = 0,
        Active = false,
    }, w)
    local logo = Kit:new("Frame", {
        Position = UDim2.new(0, 18, 0, 22),
        Size = UDim2.new(0, 12, 0, 12),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        Active = false,
    }, header)
    Kit:corner(logo, 6)
    Kit:text(header, "BetterMacro", UDim2.new(0, 40, 0, 14), UDim2.new(0, 140, 0, 28), Theme.text, 18, true)
    Kit:text(header, string.format("v%.2f", SCRIPT_VERSION), UDim2.new(0, 152, 0, 22), UDim2.new(0, 60, 0, 20), Theme.dim, 12, false)
    self.headerStatus = Kit:text(header, "Idle", UDim2.new(0, 214, 0, 18), UDim2.new(1, -294, 0, 20), Theme.dim, 13, false)
    Kit:button(header, "–", UDim2.new(1, -84, 0, 15), UDim2.new(0, 30, 0, 26), {
        color = Theme.panel2, radius = 8, textSize = 16, hover = true,
        onClick = function() self:toggleWindow() end,
    })
    Kit:button(header, "×", UDim2.new(1, -46, 0, 15), UDim2.new(0, 30, 0, 26), {
        color = Theme.panel2, radius = 8, textSize = 16, hover = true,
        onClick = function() self:closeMenu() end,
    })

    local dragArea = Kit:new("Frame", {
        Name = "DragArea",
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, -60, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
    }, header)
    self.dragArea = dragArea
    self:connect(dragArea.InputBegan:Connect(function(input)
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
            self.dragState = {
                start = Vector2.new(input.Position.X, input.Position.Y),
                pos = self.window.Position,
            }
        end
    end))

    -- tabs
    local tabs = Kit:new("Frame", {
        Name = "Tabs",
        Position = UDim2.new(0, 16, 0, 62),
        Size = UDim2.new(1, -32, 0, 32),
        BackgroundTransparency = 1,
        Active = false,
    }, w)
    self.tabsFrame = tabs
    self.tabButtons = {}
    local names = { { "macros", "Macros" }, { "activity", "Activity" }, { "settings", "Settings" } }
    for i, item in ipairs(names) do
        local key, label = item[1], item[2]
        local btn = Kit:button(tabs, label, UDim2.new(0, (i - 1) * 116, 0, 0), UDim2.new(0, 110, 0, 30), {
            color = key == self.activeTab and Theme.accent or Theme.panel2, radius = 9, textSize = 13,
            onClick = function() self:switchTab(key) end,
        })
        self.tabButtons[key] = btn
    end

    -- pages
    local pages = Kit:new("Frame", {
        Name = "Pages",
        Position = UDim2.new(0, 16, 0, 102),
        Size = UDim2.new(1, -32, 1, -118),
        BackgroundTransparency = 1,
        Active = false,
    }, w)
    self.pagesFrame = pages
    self.pages = {}
    for _, key in ipairs({ "macros", "activity", "settings" }) do
        local page = Kit:new("Frame", {
            Name = key,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Visible = key == self.activeTab,
            Active = false,
        }, pages)
        self.pages[key] = page
    end
    self:buildMacrosPage(self.pages.macros)
    self:buildActivityPage(self.pages.activity)
    self:buildSettingsPage(self.pages.settings)
end

function UI:buildMacrosPage(page)
    local card = Kit:panel(page, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 80), Theme.panel, 12)
    self.macrosCard = card
    Kit:text(card, "New recording", UDim2.new(0, 14, 0, 10), UDim2.new(0, 200, 0, 20), Theme.text, 15, true)
    self.nameBox = Kit:textbox(card, "Macro name", UDim2.new(0, 14, 0, 36), UDim2.new(0, 300, 0, 36))
    Kit:button(card, "Start recording", UDim2.new(1, -154, 0, 36), UDim2.new(0, 140, 0, 36), {
        color = Theme.accent, radius = 10,
        onClick = function() Engine:startRecording() end,
    })

    self.savedLabel = Kit:text(page, "Saved macros", UDim2.new(0, 2, 0, 222), UDim2.new(0, 200, 0, 20), Theme.dim, 13, true)
    local list = Kit:new("ScrollingFrame", {
        Name = "MacroList",
        Position = UDim2.new(0, 0, 0, 246),
        Size = UDim2.new(1, 0, 1, -246),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = Theme.stroke,
    }, page)
    self.macroList = list
    self:newListLayout(list, 8)
    self:rebuildPickers()
end

function UI:rebuildPickers()
    local card = self.macrosCard
    if not card then return end
    for _, row in ipairs(self.pickerRows or {}) do
        pcall(function() row:Destroy() end)
    end
    self.pickerRows = {}
    self.pickers = {}

    local preset = Config.data.record.preset
    local modeKey = preset.mode or "story"
    local modeDef = Config.data.lobby.modes and Config.data.lobby.modes[modeKey] or {}

    local function addRow(key, title, y, options)
        local row = Kit:new("Frame", {
            Position = UDim2.new(0, 14, 0, y),
            Size = UDim2.new(1, -28, 0, 26),
            BackgroundTransparency = 1,
            Active = false,
        }, card)
        Kit:text(row, title, UDim2.new(0, 0, 0, 0), UDim2.new(0, 76, 0, 26), Theme.dim, 13, false)
        local holder = {}
        local x = 80
        for _, opt in ipairs(options) do
            local width = opt.w or 32
            local btn = Kit:button(row, opt.label, UDim2.new(0, x, 0, 0), UDim2.new(0, width, 0, 26), {
                color = Theme.panel2, radius = 7, textSize = 12, hover = false,
                onClick = function()
                    Config.data.record.preset[key] = opt.value
                    if key == "mode" then
                        local mdef = Config.data.lobby.modes[opt.value]
                        if mdef then
                            local g = mdef.defaultGame or (mdef.games and mdef.games[1]) or "1"
                            local n = (mdef.nights and mdef.nights[1]) or 1
                            local d = (mdef.difficulties and mdef.difficulties[1]) or 1
                            Config.data.record.preset.game = tostring(g)
                            Config.data.record.preset.night = n
                            Config.data.record.preset.difficulty = d
                        end
                        Config:save()
                        self:rebuildPickers()
                        self:syncPickers()
                    else
                        Config:save()
                        self:syncPickers()
                    end
                end,
            })
            x = x + width + 8
            table.insert(holder, { button = btn, value = opt.value })
        end
        table.insert(self.pickerRows, row)
        self.pickers[key] = holder
        return y + 34
    end

    local y = 80
    y = addRow("mode", "Mode", y, {
        { label = "Story", value = "story", w = 58 },
        { label = "Endless", value = "endless", w = 68 },
        { label = "Event", value = "event", w = 58 },
        { label = "Event Endless", value = "eventEndless", w = 100 },
    })

    if modeKey == "eventEndless" then
        y = addRow("modifier", "Modifier", y, {
            { label = "Nice", value = "Nice", w = 58 },
            { label = "Naughty", value = "Naughty", w = 72 },
        })
    else
        local games = modeDef.games
        if type(games) ~= "table" or #games == 0 then games = { "1" } end
        if #games > 1 then
            local opts = {}
            for i, g in ipairs(games) do
                table.insert(opts, { label = tostring(i), value = tostring(g), w = 44 })
            end
            y = addRow("game", "Game", y, opts)
        end

        local nights = modeDef.nights
        if type(nights) ~= "table" or #nights == 0 then nights = { 1 } end
        local nopts = {}
        for _, n in ipairs(nights) do
            table.insert(nopts, { label = tostring(n), value = n, w = 32 })
        end
        y = addRow("night", "Night", y, nopts)

        local diffs = modeDef.difficulties
        if type(diffs) ~= "table" or #diffs == 0 then diffs = { 1 } end
        if #diffs > 1 then
            local names = { [1] = "Easy", [2] = "Medium", [3] = "Hard", [4] = "Impossible", [5] = "Nightmare" }
            local widths = { [1] = 58, [2] = 68, [3] = 56, [4] = 84, [5] = 86 }
            local dopts = {}
            for _, dval in ipairs(diffs) do
                local di = tonumber(dval) or 1
                table.insert(dopts, { label = names[di] or tostring(dval), value = di, w = widths[di] or 60 })
            end
            y = addRow("difficulty", "Difficulty", y, dopts)
        end
    end

    local cardHeight = y + 8
    pcall(function() card.Size = UDim2.new(1, 0, 0, cardHeight) end)
    local labelY = cardHeight + 6
    pcall(function() self.savedLabel.Position = UDim2.new(0, 2, 0, labelY) end)
    local listY = labelY + 24
    pcall(function()
        self.macroList.Position = UDim2.new(0, 0, 0, listY)
        self.macroList.Size = UDim2.new(1, 0, 1, -listY)
    end)
end

function UI:newListLayout(parent, gap)
    local layout = Kit:new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, gap or 6),
    }, parent)
    return layout
end

function UI:buildActivityPage(page)
    local frame = Kit:panel(page, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0), Theme.panel, 12)
    local scroll = Kit:new("ScrollingFrame", {
        Name = "LogList",
        Position = UDim2.new(0, 10, 0, 8),
        Size = UDim2.new(1, -20, 1, -16),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = Theme.stroke,
    }, frame)
    self.logFrame = scroll
    self.logLayout = self:newListLayout(scroll, 2)
end

function UI:buildSettingsPage(page)
    local card = Kit:panel(page, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 250), Theme.panel, 12)
    Kit:text(card, "Settings", UDim2.new(0, 14, 0, 10), UDim2.new(0, 200, 0, 20), Theme.text, 15, true)
    self:toggleRow(card, 42, "Auto inject",
        function() return Config.data.autoReload == true end,
        function(v) Config.data.autoReload = v end)
    self:toggleRow(card, 82, "Auto Speed",
        function() return Config.data.playback.autoSpeed == true end,
        function(v) Config.data.playback.autoSpeed = v end)
    self:toggleRow(card, 122, "Auto Play Again",
        function() return Config.data.rejoin.enabled ~= false end,
        function(v) Config.data.rejoin.enabled = v end)
    Kit:text(card, "Macros folder: " .. MACRO_DIR, UDim2.new(0, 14, 0, 166), UDim2.new(1, -28, 0, 20), Theme.dim, 12, false)
    Kit:text(card, "Config: " .. CONFIG_PATH, UDim2.new(0, 14, 0, 188), UDim2.new(1, -28, 0, 20), Theme.dim, 12, false)
    Kit:button(card, "Save config", UDim2.new(1, -134, 0, 206), UDim2.new(0, 120, 0, 32), {
        color = Theme.accent, radius = 9,
        onClick = function()
            Config:saveNow()
            self:toast("Config saved")
        end,
    })
end

function UI:toggleRow(parent, y, labelText, getter, setter)
    local row = Kit:new("Frame", {
        Position = UDim2.new(0, 14, 0, y),
        Size = UDim2.new(1, -28, 0, 32),
        BackgroundTransparency = 1,
        Active = false,
    }, parent)
    Kit:text(row, labelText, UDim2.new(0, 0, 0, 0), UDim2.new(1, -84, 0, 32), Theme.text, 14, false)
    local btn = Kit:button(row, "Off", UDim2.new(1, -72, 0, 2), UDim2.new(0, 72, 0, 28), {
        color = Theme.panel2, radius = 8, textSize = 13, hover = false,
        onClick = function()
            setter(not getter())
            Config:save()
            self:syncSettings()
        end,
    })
    table.insert(self.toggles, { button = btn, getter = getter })
end

function UI:buildHud()
    local gui = Kit:new("ScreenGui", {
        Name = "BetterMacro_HUD",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 100,
        Enabled = true,
    }, Host.coreGui)
    self.hudGui = gui
    local pill = Kit:new("Frame", {
        Name = "Pill",
        Position = UDim2.new(0.5, -160, 0, 16),
        Size = UDim2.new(0, 320, 0, 40),
        BackgroundColor3 = Theme.panel,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
    }, gui)
    self.hudPill = pill
    Kit:corner(pill, 20)
    Kit:stroke(pill, Theme.accent, 1.5)
    local dot = Kit:new("Frame", {
        Position = UDim2.new(0, 14, 0, 16),
        Size = UDim2.new(0, 8, 0, 8),
        BackgroundColor3 = Theme.bad,
        BorderSizePixel = 0,
        Active = false,
    }, pill)
    Kit:corner(dot, 4)
    self.hudLabel = Kit:text(pill, "Idle", UDim2.new(0, 30, 0, 0), UDim2.new(1, -106, 0, 40), Theme.text, 13, true)
    Kit:button(pill, "STOP", UDim2.new(1, -70, 0, 6), UDim2.new(0, 58, 0, 28), {
        color = Theme.bad, radius = 14, textSize = 12, hover = true,
        textColor = Color3.new(1, 1, 1),
        onClick = function() Engine:stop() end,
    })
end

function UI:buildPopup()
    local gui = Kit:new("ScreenGui", {
        Name = "BetterMacro_Popup",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 200,
        Enabled = true,
    }, Host.coreGui)
    self.popupGui = gui
    local scrim = Kit:new("Frame", {
        Name = "Scrim",
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
    }, gui)
    self.popupScrim = scrim
    local card = Kit:panel(scrim, UDim2.new(0.5, -210, 0.5, -115), UDim2.new(0, 420, 0, 230), Theme.panel, 16)
    self.popupCard = card
    Kit:text(card, "Recording finished", UDim2.new(0, 22, 0, 18), UDim2.new(1, -44, 0, 24), Theme.text, 18, true)
    self.popupTitle = Kit:text(card, "", UDim2.new(0, 22, 0, 54), UDim2.new(1, -44, 0, 20), Theme.accent, 14, true)
    local body = Kit:text(card, "", UDim2.new(0, 22, 0, 78), UDim2.new(1, -44, 0, 62), Theme.dim, 13, false)
    if body then
        body.TextWrapped = true
        body.TextYAlignment = Enum.TextYAlignment.Top
        body.TextTruncate = Enum.TextTruncate.None
    end
    self.popupBody = body
    Kit:button(card, "Play Again", UDim2.new(0, 22, 0, 166), UDim2.new(0, 176, 0, 42), {
        color = Theme.accent, radius = 10, textSize = 14,
        onClick = function() Engine:playAgain() end,
    })
    Kit:button(card, "Close", UDim2.new(1, -198, 0, 166), UDim2.new(0, 176, 0, 42), {
        color = Theme.panel2, radius = 10, textSize = 14,
        onClick = function() Engine:closePopup() end,
    })
end

function UI:buildToast()
    local gui = Kit:new("ScreenGui", {
        Name = "BetterMacro_Toast",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 300,
        Enabled = true,
    }, Host.coreGui)
    self.toastGui = gui
    local w, h, r = 320, 40, 12
    local frame = Kit:new("Frame", {
        Name = "Toast",
        Position = UDim2.new(0.5, -w/2, 1, -64),
        Size = UDim2.new(0, w, 0, h),
        BackgroundColor3 = Theme.panel2,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
    }, gui)
    self.toastFrame = frame
    Kit:corner(frame, r)
    self.toastLabel = Kit:text(frame, "", UDim2.new(0, 12, 0, 0), UDim2.new(1, -24, 1, 0), Theme.text, 13, false, Enum.TextXAlignment.Center)

    local bt = 1
    local bc = Theme.accent
    local arcN = 8

    local eps = {}
    local function addEP(x0, y0, x1, y1)
        local dx, dy = x1 - x0, y1 - y0
        local len = math.sqrt(dx*dx + dy*dy)
        if len < 0.01 then return end
        table.insert(eps, { x0, y0, x1, y1 })
    end
    local function addArcEP(cx, cy, rr, a0, a1)
        for i = 0, arcN - 1 do
            local s0 = a0 + (a1 - a0) * i / arcN
            local s1 = a0 + (a1 - a0) * (i + 1) / arcN
            local x0, y0 = cx + rr * math.cos(s0), cy + rr * math.sin(s0)
            local x1, y1 = cx + rr * math.cos(s1), cy + rr * math.sin(s1)
            addEP(x0, y0, x1, y1)
        end
    end

    addEP(w/2, h, w - r, h)
    addArcEP(w - r, h - r, r, math.pi/2, 0)
    addEP(w, h - r, w, r)
    addArcEP(w - r, r, r, 0, -math.pi/2)
    addEP(w - r, 0, w/2, 0)

    local eps2 = {}
    for _, ep in ipairs(eps) do
        table.insert(eps2, { w - ep[1], ep[2], w - ep[3], ep[4] })
    end

    local function buildPen(epList)
        local pen = {}
        local acc = 0
        for _, ep in ipairs(epList) do
            local x0, y0, x1, y1 = ep[1], ep[2], ep[3], ep[4]
            local dx, dy = x1 - x0, y1 - y0
            local len = math.sqrt(dx*dx + dy*dy)
            local isHoriz = math.abs(dy) < 0.01
            local isVert = math.abs(dx) < 0.01
            local f, initSize, targetSize
            if isHoriz then
                local ax = dx > 0 and 0 or 1
                f = Kit:new("Frame", {
                    BackgroundColor3 = bc,
                    BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(ax, 0.5),
                    Position = UDim2.new(0, x0, 0, y0),
                    Size = UDim2.new(0, 0, 0, bt),
                    Rotation = 0,
                    ZIndex = 3,
                }, frame)
                initSize = UDim2.new(0, 0, 0, bt)
                targetSize = UDim2.new(0, len, 0, bt)
            elseif isVert then
                local ay = dy > 0 and 0 or 1
                f = Kit:new("Frame", {
                    BackgroundColor3 = bc,
                    BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(0.5, ay),
                    Position = UDim2.new(0, x0, 0, y0),
                    Size = UDim2.new(0, bt, 0, 0),
                    Rotation = 0,
                    ZIndex = 3,
                }, frame)
                initSize = UDim2.new(0, bt, 0, 0)
                targetSize = UDim2.new(0, bt, 0, len)
            else
                local mx, my = (x0+x1)/2, (y0+y1)/2
                local ang = math.deg(math.atan2(dy, dx))
                f = Kit:new("Frame", {
                    BackgroundColor3 = bc,
                    BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(0.5, 0.5),
                    Position = UDim2.new(0, mx, 0, my),
                    Size = UDim2.new(0, 0, 0, bt),
                    Rotation = ang,
                    ZIndex = 3,
                }, frame)
                initSize = UDim2.new(0, 0, 0, bt)
                targetSize = UDim2.new(0, len, 0, bt)
            end
            table.insert(pen, {
                frame = f,
                len = len,
                startLen = acc,
                initSize = initSize,
                targetSize = targetSize,
            })
            acc = acc + len
        end
        return pen, acc
    end

    local pen1, len1 = buildPen(eps)
    local pen2 = buildPen(eps2)
    self.toastPens = { pen1, pen2 }
    self.toastPenLen = len1
    self.toastTweens = {}
end

function UI:buildReopen()
    if not Host.coreGui then return end
    local gui = Kit:new("ScreenGui", {
        Name = "BetterMacro_Reopen",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 40,
        Enabled = true,
    }, Host.coreGui)
    if not gui then return end
    self.reopenGui = gui
    local btn = Kit:button(gui, "BetterMacro", UDim2.new(0.5, 0, 0, 16), UDim2.new(0, 116, 0, 32), {
        color = Theme.panel, radius = 16, textSize = 12, hover = false,
        onClick = function() self:toggleMenu() end,
    })
    if not btn then return end
    btn.AnchorPoint = Vector2.new(0.5, 0)
    btn.Visible = false
    Kit:stroke(btn, Theme.accent, 1.2)
    self.reopenBtn = btn
end

function UI:bindToggleKey()
    if not Host.uis then return end
    local ok, sig = pcall(function() return Host.uis.InputBegan end)
    if not ok or not sig or type(sig.Connect) ~= "function" then return end
    self:connect(sig:Connect(function(input, processed)
        if processed then return end
        local okKey, code = pcall(function() return input.KeyCode end)
        if okKey and code == Enum.KeyCode.RightShift then self:toggleMenu() end
    end))
end

function UI:bindDrag()
    if not Host.uis then return end
    local ok1, changed = pcall(function() return Host.uis.InputChanged end)
    if ok1 and changed and type(changed.Connect) == "function" then
        self:connect(changed:Connect(function(input)
            local st = self.dragState
            if not st or not self.window then return end
            local ut = input.UserInputType
            if ut ~= Enum.UserInputType.MouseMovement and ut ~= Enum.UserInputType.Touch then return end
            local dx = input.Position.X - st.start.X
            local dy = input.Position.Y - st.start.Y
            local p = st.pos
            self.window.Position = UDim2.new(
                p.X.Scale, p.X.Offset + dx,
                p.Y.Scale, p.Y.Offset + dy)
        end))
    end
    local ok2, ended = pcall(function() return Host.uis.InputEnded end)
    if ok2 and ended and type(ended.Connect) == "function" then
        self:connect(ended:Connect(function(input)
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                self.dragState = nil
            end
        end))
    end
end

function UI:switchTab(name)
    if not self.pages or not self.pages[name] then return end
    self.activeTab = name
    for key, page in pairs(self.pages) do
        pcall(function() page.Visible = key == name end)
    end
    for key, btn in pairs(self.tabButtons or {}) do
        local on = key == name
        Kit:setButtonColor(btn, on and Theme.accent or Theme.panel2)
        pcall(function() btn.TextColor3 = on and Color3.new(1, 1, 1) or Theme.dim end)
    end
    local page = self.pages[name]
    if page then self:popIn(page) end
end

function UI:popIn(inst)
    if not inst then return end
    pcall(function() inst.Position = UDim2.new(0, 0, 0, 6) end)
    Kit:tween(inst, { Position = UDim2.new(0, 0, 0, 0) }, 0.18)
end

function UI:toggleWindow(force)
    local open = force
    if open == nil then open = not self.windowOpen end
    self.windowOpen = open
    if not self.window then return end
    local pagesFrame, tabsFrame = self.pagesFrame, self.tabsFrame
    if open then
        if pagesFrame then pcall(function() pagesFrame.Visible = true end) end
        if tabsFrame then pcall(function() tabsFrame.Visible = true end) end
        self:switchTab(self.activeTab or "macros")
        pcall(function() self.window.Size = UDim2.new(0, 680, 0, 56) end)
        Kit:tween(self.window, { Size = UDim2.new(0, 680, 0, 520) }, 0.22, Enum.EasingStyle.Back)
    else
        if pagesFrame then pcall(function() pagesFrame.Visible = false end) end
        if tabsFrame then pcall(function() tabsFrame.Visible = false end) end
        Kit:tween(self.window, { Size = UDim2.new(0, 680, 0, 56) }, 0.2)
    end
end

function UI:cancelMenuTween()
    if self.menuTween then
        pcall(function() self.menuTween:Cancel() end)
        self.menuTween = nil
    end
end

function UI:closeMenu()
    if self.closed then return end
    self.closed = true
    self.dragState = nil
    if self.reopenBtn then pcall(function() self.reopenBtn.Visible = false end) end
    if not self.window then return end
    self:cancelMenuTween()
    local pos = self.window.Position
    self.savedPos = pos
    local props = { Position = UDim2.new(pos.X.Scale, pos.X.Offset, 1.5, 0) }
    if self.windowIsGroup then props.GroupTransparency = 1 end
    self.menuTween = Kit:tween(self.window, props, 0.22, Enum.EasingStyle.Quad)
    task.delay(0.24, function()
        if self.closed and self.gui then
            pcall(function() self.gui.Enabled = false end)
        end
        if self.closed and self.reopenBtn then
            pcall(function() self.reopenBtn.Visible = true end)
        end
    end)
end

function UI:openMenu()
    if not self.closed then return end
    self.closed = false
    if self.reopenBtn then pcall(function() self.reopenBtn.Visible = false end) end
    if not self.window then return end
    self:cancelMenuTween()
    if self.gui then pcall(function() self.gui.Enabled = true end) end
    local target = self.savedPos or UDim2.new(0.5, -340, 0.5, -260)
    local start = { Position = UDim2.new(target.X.Scale, target.X.Offset, 1.5, 0) }
    if self.windowIsGroup then start.GroupTransparency = 1 end
    for k, v in pairs(start) do pcall(function() self.window[k] = v end) end
    local props = { Position = target }
    if self.windowIsGroup then props.GroupTransparency = 0 end
    self.menuTween = Kit:tween(self.window, props, 0.3, Enum.EasingStyle.Back)
end

function UI:toggleMenu()
    if self.closed then self:openMenu() else self:closeMenu() end
end

function UI:syncPickers()
    local preset = Config.data.record.preset
    for key, holder in pairs(self.pickers or {}) do
        local cur = preset[key]
        for _, item in ipairs(holder) do
            local on = item.value == cur
            pcall(function() item.button.BackgroundColor3 = on and Theme.accent or Theme.panel2 end)
            pcall(function() item.button.TextColor3 = on and Color3.new(1, 1, 1) or Theme.dim end)
        end
    end
end

function UI:syncSettings()
    for _, t in ipairs(self.toggles or {}) do
        local ok, on = pcall(t.getter)
        on = ok and on == true
        if t.button then
            pcall(function() t.button.Text = on and "On" or "Off" end)
            pcall(function() t.button.BackgroundColor3 = on and Theme.good or Theme.panel2 end)
        end
    end
end

function UI:refreshMacros()
    if not self.macroList then return end
    for _, card in ipairs(self.macroCards) do pcall(function() card:Destroy() end) end
    self.macroCards = {}
    self.playButtons = {}
    local items = Macros.items or {}
    if #items == 0 then
        local empty = Kit:text(self.macroList, "No macros yet. Record one above.", UDim2.new(0, 0, 0, 0), UDim2.new(1, -8, 0, 28), Theme.dim, 13, false)
        table.insert(self.macroCards, empty)
        return
    end
    local order = 0
    for _, m in ipairs(items) do
        order = order + 1
        local meta = m.meta or {}
        local card = Kit:panel(self.macroList, UDim2.new(0, 0, 0, 0), UDim2.new(1, -6, 0, 62), Theme.panel2, 10, false)
        if card then
            pcall(function() card.LayoutOrder = order end)
            Kit:text(card, tostring(m.name or m.id), UDim2.new(0, 12, 0, 8), UDim2.new(1, -150, 0, 20), Theme.text, 14, true)
            local modeKey = meta.mode or "story"
            local modeDef = Config.data.lobby.modes and Config.data.lobby.modes[modeKey]
            local modeName = modeDef and modeDef.name or tostring(modeKey)
            local sub
            if modeKey == "eventEndless" then
                sub = ("%s · %s · %d steps · %s"):format(
                    modeName, tostring(meta.modifier or "Nice"),
                    #(m.steps or {}), Util:duration(m.duration or 0))
            else
                local gameLabel = tostring(meta.game or "1")
                if modeDef and type(modeDef.games) == "table" then
                    for gi, gv in ipairs(modeDef.games) do
                        if tostring(gv) == gameLabel then gameLabel = tostring(gi); break end
                    end
                end
                sub = ("%s · Game %s · Night %s · %s · %d steps · %s"):format(
                    modeName, gameLabel, tostring(meta.night or "1"), self:difficultyName(meta.difficulty),
                    #(m.steps or {}), Util:duration(m.duration or 0))
            end
            Kit:text(card, sub, UDim2.new(0, 12, 0, 30), UDim2.new(1, -150, 0, 18), Theme.dim, 12, false)
            local id = m.id
            local playBtn = Kit:button(card, "Play", UDim2.new(1, -140, 0, 14), UDim2.new(0, 62, 0, 34), {
                color = Theme.accent, radius = 9, textSize = 13,
                onClick = function() Engine:startPlayback(id) end,
            })
            if playBtn then self.playButtons[id] = playBtn end
            Kit:button(card, "Delete", UDim2.new(1, -72, 0, 14), UDim2.new(0, 62, 0, 34), {
                color = Theme.bad, radius = 9, textSize = 12,
                onClick = function()
                    if Engine.macro and Engine.macro.id == id
                        and (Engine:isMode("playing") or Engine:isMode("recording")) then
                        Engine:stop()
                    end
                    Macros:remove(id)
                    self:refreshMacros()
                    self:toast("Macro deleted")
                end,
            })
            table.insert(self.macroCards, card)
        end
    end
    self:syncMacroButtons()
end

function UI:syncMacroButtons()
    local playingId = (Engine:isMode("playing") and Engine.macro) and Engine.macro.id or nil
    for id, btn in pairs(self.playButtons or {}) do
        local on = id == playingId
        pcall(function()
            btn.Text = on and "Playing" or "Play"
            btn.TextSize = on and 11 or 13
        end)
    end
end

function UI:appendLog(entry)
    if not self.logFrame then return end
    local color = Theme.dim
    if entry.kind == "err" then color = Theme.bad elseif entry.kind == "warn" then color = Theme.warn
    elseif entry.kind == "step" then color = Theme.accent elseif entry.kind == "info" then color = Theme.text end
    local line = Kit:text(self.logFrame, ("%s  %s"):format(tostring(entry.time or ""), tostring(entry.text or "")),
        UDim2.new(0, 4, 0, 0), UDim2.new(1, -12, 0, 20), color, 13, false)
    if not line then return end
    table.insert(self.logLines, line)
    while #self.logLines > 60 do
        local old = table.remove(self.logLines, 1)
        pcall(function() old:Destroy() end)
    end
    self.logDirty = true
end

function UI:syncHud()
    local show = Engine:isMode("recording") or Engine:isMode("playing")
    if self.hudPill then pcall(function() self.hudPill.Visible = show end) end
    if self.hudLabel then
        local text = Engine.status or "Idle"
        if Engine:isMode("recording") and Engine.macro then
            text = ("%s · %s · %d steps"):format(text, Util:duration(Engine:recElapsed()), #(Engine.macro.steps or {}))
        elseif Engine:isMode("playing") and Engine.playTotal > 0 then
            local total = 0
            local m = Engine.macro
            if m then
                total = tonumber(m.duration) or 0
                if total <= 0 and type(m.steps) == "table" and #m.steps > 0 then
                    total = tonumber(m.steps[#m.steps].t) or 0
                end
            end
            local elapsed = 0
            if (Engine.playAnchor or 0) > 0 then
                elapsed = math.max(0, workspace:GetServerTimeNow() - Engine.playAnchor)
                if total > 0 and elapsed > total then elapsed = total end
            elseif Engine.playIndex >= Engine.playTotal and total > 0 then
                elapsed = total
            end
            text = ("%s · %s/%s · %d/%d"):format(
                text, Util:duration(elapsed), Util:duration(total),
                Engine.playIndex, Engine.playTotal)
        end
        pcall(function() self.hudLabel.Text = text end)
    end
    if self.reopenBtn then
        local y = show and 64 or 16
        pcall(function() self.reopenBtn.Position = UDim2.new(0.5, 0, 0, y) end)
    end
end

function UI:syncStatus()
    local status = Engine.status or "Idle"
    if self.headerStatus then
        local inject = Reloader:status()
        pcall(function() self.headerStatus.Text = ("%s  ·  inject %s"):format(status, inject) end)
    end
    if self.logDirty and self.logFrame then
        self.logDirty = false
        pcall(function() self.logFrame.CanvasSize = UDim2.new(0, 0, 0, #self.logLines * 22 + 8) end)
    end
end

function UI:refresh()
    if not self.built then return end
    pcall(function() self:syncHud() end)
    pcall(function() self:syncStatus() end)
    pcall(function() self:syncMacroButtons() end)
end

function UI:showPopup(info)
    if not self.built or not self.popupScrim then return end
    self.popupInfo = info
    if info then
        local meta = info.meta or {}
        local reason = info.reason or "Completed"
        if self.popupTitle then self.popupTitle.Text = tostring(info.name or "Macro") end
        if self.popupBody then
            local modeKey = meta.mode or "story"
            local modeDef = Config.data.lobby.modes and Config.data.lobby.modes[modeKey]
            if modeKey == "eventEndless" then
                self.popupBody.Text = ("%d steps · %s\nModifier: %s\nEnded: %s"):format(
                    tonumber(info.steps) or 0, Util:duration(info.duration or 0),
                    tostring(meta.modifier or "Nice"),
                    tostring(reason))
            else
                local gameLabel = tostring(meta.game or "1")
                if modeDef and type(modeDef.games) == "table" then
                    for gi, gv in ipairs(modeDef.games) do
                        if tostring(gv) == gameLabel then gameLabel = tostring(gi); break end
                    end
                end
                self.popupBody.Text = ("%d steps · %s\nGame %s · Night %s · %s\nEnded: %s"):format(
                    tonumber(info.steps) or 0, Util:duration(info.duration or 0),
                    gameLabel, tostring(meta.night or "1"), self:difficultyName(meta.difficulty),
                    tostring(reason))
            end
        end
    end
    pcall(function() self.popupScrim.Visible = true end)
    if self.popupCard then
        pcall(function() self.popupCard.Size = UDim2.new(0, 380, 0, 210) end)
        Kit:tween(self.popupCard, { Size = UDim2.new(0, 420, 0, 230) }, 0.2, Enum.EasingStyle.Back)
    end
end

function UI:hidePopup()
    if self.popupScrim then pcall(function() self.popupScrim.Visible = false end) end
end

function UI:resetToastBorder()
    if self.toastTweens then
        for _, tw in ipairs(self.toastTweens) do
            pcall(function() tw:Cancel() end)
        end
        self.toastTweens = {}
    end
    if self.toastPens then
        for _, pen in ipairs(self.toastPens) do
            for _, seg in ipairs(pen) do
                pcall(function() seg.frame.Size = seg.initSize end)
            end
        end
    end
end

function UI:animateToastBorder(token)
    if not self.toastPens then return end
    local totalLen = self.toastPenLen
    if totalLen <= 0 then return end
    local totalDur = 2.0
    local speed = totalLen / totalDur

    for _, pen in ipairs(self.toastPens) do
        for _, seg in ipairs(pen) do
            local startTime = seg.startLen / speed
            local dur = seg.len / speed
            local ti = TweenInfo.new(dur, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, startTime)
            local ok, tw = pcall(function()
                return Host.tween:Create(seg.frame, ti, { Size = seg.targetSize })
            end)
            if ok and tw then
                pcall(function() tw:Play() end)
                table.insert(self.toastTweens, tw)
            end
        end
    end

    task.wait(totalDur)
    if self.toastToken ~= token then return end
    if self.toastFrame then
        pcall(function() self.toastFrame.Visible = false end)
    end
end

function UI:toast(msg)
    if not self.built or not self.toastLabel then return end
    self.toastToken = self.toastToken + 1
    local token = self.toastToken
    pcall(function() self.toastLabel.Text = tostring(msg) end)
    pcall(function() self.toastFrame.Visible = true end)
    self:resetToastBorder()
    task.spawn(function()
        self:animateToastBorder(token)
    end)
end

function UI:macroName()
    if not self.nameBox then return "" end
    local ok, text = pcall(function() return self.nameBox.Text end)
    if not ok or type(text) ~= "string" then return "" end
    return Util:trim(text)
end

function UI:destroy()
    for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
    self.conns = {}
    for _, key in ipairs({ "gui", "hudGui", "popupGui", "toastGui", "reopenGui" }) do
        local g = self[key]
        if g then pcall(function() g:Destroy() end) end
        self[key] = nil
    end
    self.reopenBtn = nil
    self.built = false
end

--========================================================
-- §17 App - boot and teardown
--========================================================
local App = {}

function App:boot()
    Host:init()
    Config:load()
    Macros:reload()
    UI:init()
    Host.env.__BetterMacroDestroy = function() App:destroy() end

    local preSt = State:fresh()
    if preSt and preSt.mode ~= "idle" then
        local preMacro = (preSt.macroId and Macros.byId[preSt.macroId]) or preSt.macro
        local preMode = preMacro and preMacro.meta and preMacro.meta.mode
        local preMd = preMode and Config.data.lobby.modes and Config.data.lobby.modes[preMode]
        if preMd and preMd.doubleMapReady then
            Hooks.skipFirstMapReady = true
            Log:line("info", "Pre-set skipFirstMapReady for " .. tostring(preMode))
        end
    end

    Hooks:watch()
    Engine:boot()
    Engine:ensureHooks()
    Reloader:ensureSelf()
    if not Host.alive then return end
    Reloader:arm(false)
    Log:line("info", ("BetterMacro ready (%s)"):format(Host.placeKind))
    UI:refresh()
end

function App:destroy()
    Host.alive = false
    Engine.token = Engine.token + 1
    Engine.mode = "idle"
    Hooks:disable()
    Hooks:unwatch()
    UI:destroy()
    if Host.env and Host.env.__BetterMacroDestroy then
        Host.env.__BetterMacroDestroy = nil
    end
end

App:boot()
