--========================================================
-- §0 Checking closures and environment variables
--========================================================
if game.PlaceId ~= 105214520989640 and game.PlaceId ~= 101431280897474 then return end -- do not load
while not game.Players.LocalPlayer do task.wait() end
local UID = tostring(game.Players.LocalPlayer.UserId)
if type(makefolder) ~= "function" or type(isfolder) ~= "function" or type(isfile) ~= "function" or type(readfile) ~= "function" or type(writefile) ~= "function" or type(delfile) ~= "function" or type(listfiles) ~= "function" or type(queue_on_teleport) ~= "function" or type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
    warn("Your executor doesn't support functions")
    return
end
--========================================================
-- §1 Constants and default config
--========================================================
local PLACE_LOBBY = 105214520989640
local PLACE_GAME = 101431280897474
local SCRIPT_VERSION = 1.11
local TARGET_PLACES = {
    [PLACE_LOBBY] = "lobby",
    [PLACE_GAME] = "game",
}
local ROOT_DIR = "BetterMacro"
local CONFIG_PATH = ROOT_DIR .. "/config_" .. UID .. ".json"
local MACRO_DIR = ROOT_DIR .. "/macros"
local STATE_PATH = ROOT_DIR .. "/state_" .. UID .. ".json"
local SCRIPT_URL = "https://raw.githubusercontent.com/brawler-567/RobloxScripts/refs/heads/main/FNTD_Legacy/BetterMacro.lua"
local STATE_MAX_AGE = 300

local DefaultConfig = {
    autoReload = true,
    removeDecor = false,
    antiAfk = false,
    scriptPath = "BetterMacro/BetterMacro.lua",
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
                    S1_EventEndless = { x = 5165.9, y = -74.5, z = 274.6 },
                },
                noVote = true,
                hasModifier = true,
                doubleMapReady = true,
            },
        },
    },
    record = {
        allowedRemotes = {
            "Main.SkipWave",
            "Towers.SummonTower",
            "Towers.Upgrade",
            "Towers.Sell",
            "Towers.Target",
        },
        preset = { mode = "story", game = "1", night = 1, difficulty = 1, modifier = "Nice" },
    },
    rejoin = {
        enabled = true,
        completedRemote = "Main.Completed",
        playAgainRemote = "Main.PlayAgain.Event",
    },
    playback = {
        autoSpeed = true,
    },
}

local unpackFn = table.unpack or unpack

--========================================================
-- §2 Util - shared helpers
--========================================================
local Util = {}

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
    self.players = cloneref and cloneref(game:GetService("Players")) or game:GetService("Players")
    self.uis = cloneref and cloneref(game:GetService("UserInputService")) or game:GetService("UserInputService")
    self.tween = cloneref and cloneref(game:GetService("TweenService")) or game:GetService("TweenService")
    self.coreGui = cloneref and cloneref(game:GetService("CoreGui")) or game:GetService("CoreGui")
    self.http = cloneref and cloneref(game:GetService("HttpService")) or game:GetService("HttpService")
    self.replicated = cloneref and cloneref(game:GetService("ReplicatedStorage")) or game:GetService("ReplicatedStorage")
    self.workspace = cloneref and cloneref(game:GetService("Workspace")) or game:GetService("Workspace")
    self.player = self.players.LocalPlayer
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
    local ok, res = pcall(isfile, path)
    return ok and res == true
end

function JsonFile:folder(path)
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
    if not self:exists(path) then return nil end
    local ok, raw = pcall(readfile, path)
    if not ok or type(raw) ~= "string" or #raw == 0 then return nil end
    local ok2, decoded = pcall(function() return Host.http:JSONDecode(raw) end)
    if ok2 and type(decoded) == "table" then return decoded end
    return nil
end

function JsonFile:write(path, tbl)
    local dir = path:match("^(.*)[/\\][^/\\]+$")
    if dir then self:folder(dir) end
    local okEnc, raw = pcall(function() return Host.http:JSONEncode(tbl) end)
    if not okEnc then return false, tostring(raw) end
    local ok, err = pcall(writefile, path, raw)
    if not ok then return false, tostring(err) end
    return true
end

function JsonFile:remove(path)
    pcall(delfile, path)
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
    c.lobby.modes = Util:copy(DefaultConfig.lobby.modes)
    c.record.allowedRemotes = Util:copy(DefaultConfig.record.allowedRemotes)

    local function pick(list, value)
        for _, v in ipairs(list) do
            if tostring(v) == tostring(value) then return v end
        end
        return list[1]
    end
    local preset = c.record.preset
    if not c.lobby.modes[preset.mode] then preset.mode = "story" end
    local mode = c.lobby.modes[preset.mode]
    preset.game = pick(mode.games, preset.game)
    preset.night = pick(mode.nights, preset.night)
    preset.difficulty = pick(mode.difficulties, preset.difficulty)
    preset.modifier = pick({ "Nice", "Naughty" }, preset.modifier)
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
    end
    return m
end

function Macros:reload()
    self.items, self.byId = {}, {}
    local files = {}
    local okL, listed = pcall(listfiles, self.dir)
    if okL and type(listed) == "table" then files = listed end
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
local Remotes = {}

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
    if path == "Towers.Target" then return "Target " .. Codec:readable(first) end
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

function Reloader:ensureSelf()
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

function Reloader:arm()
    if self.armed or not Config.data.autoReload then return end
    local path = Config.data.scriptPath
    if not JsonFile:exists(path) then
        self.lastError = "script file was not found"
    else
        local ok, err = pcall(queue_on_teleport, ("loadstring(readfile(%q))()"):format(path))
        self.armed = ok
        self.lastError = not ok and tostring(err) or nil
    end
end
function Reloader:status()
    if not Config.data.autoReload then return "off" end
    return self.armed and "on" or ("off · " .. tostring(self.lastError or "disabled"))
end

local Engine, UI, Units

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
    local char = Host.player.Character
    return char, char and char:FindFirstChild("HumanoidRootPart")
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
    local function isActive()
        return Host.alive and Engine:still(token) and (Engine:isMode("recording") or Engine:isMode("playing"))
    end

    local function waitFor(check, timeout)
        local untilT = os.clock() + timeout
        repeat
            local result = check()
            if result then return result end
            task.wait(0.05)
        until os.clock() >= untilT or not isActive()
        return nil
    end

    local conn = nil
    local ok, result = pcall(function()
        local exitRemote = waitFor(function() return Remotes:find("Main.Exit") end, 10)
        local exitSig = exitRemote and Remotes:signal(exitRemote, "OnClientEvent")
        if not exitSig then
            Log:line("warn", "Main.Exit unavailable")
            return nil
        end

        local current = nil
        local entered = nil
        conn = exitSig:Connect(function(arg1, arg2)
            Log:line("info", ("Main.Exit event: %s, %s"):format(tostring(arg1), tostring(arg2)))
            if arg2 == false then
                entered = nil
            else
                entered = type(arg1) == "string" and arg1 or current
            end
        end)

        waitFor(function()
            local _, hrp = self:character()
            return hrp
        end, 10)

        local idx = table.find(names, Config.data.lobby.preferredCabin) or 1

        while isActive() do
            current = names[idx]
            local pos = self:position(current, resolvedKey)
            local _, hrp = self:character()

            if pos and hrp then
                entered = nil
                hrp.CFrame = CFrame.new(pos.X, pos.Y, pos.Z)

                if waitFor(function() return entered end, 3) then
                    task.wait(0.5)
                    local startRemote = Remotes:find("Main.Start")
                    if entered and startRemote and isActive() then
                        startRemote:FireServer(entered)
                        Log:line("info", "Main.Start sent for " .. entered)
                        return entered
                    end
                end
            else
                Log:line("warn", "No position or character for cabin: " .. tostring(current))
                task.wait(0.5)
            end

            idx = idx % #names + 1
        end
        return nil
    end)

    if conn then conn:Disconnect() end
    self.entering = false

    if not ok then
        Log:line("err", "Lobby enter error: " .. tostring(result))
        return false, nil
    end
    if result then return true, result end
    return false, nil
end

--========================================================
-- §13 Hooks - game events + remote capture (FireServer/InvokeServer)
--========================================================
local Hooks = {
    active = false,
    namecallInstalled = false,
    namecallOriginal = nil,
    namecallFn = nil,
    mapCount = 0,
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
                    if typeof(arg) ~= "Vector3" then return end
                    self.mapCount = self.mapCount + 1
                    Engine:onMapReady()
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
                local function handleValue(v)
                    if type(v) == "number" and v > 0 then
                        self.matchStartsAt = v
                        Engine:onMatchStartsAt(v)
                    else
                        self.matchStartsAt = 0
                    end
                end
                local ok, conn = pcall(function()
                    return values:GetAttributeChangedSignal("MatchStartsAt"):Connect(function()
                        handleValue(values:GetAttribute("MatchStartsAt"))
                    end)
                end)
                if ok and conn then
                    self.matchStartsAtConn = conn
                    self.valuesConnected = true
                    handleValue(values:GetAttribute("MatchStartsAt"))  -- начальное чтение, тоже инкрементит seq если раунд уже идёт
                end
            end
        end
        return self.mapConnected and self.doneConnected and self.valuesConnected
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

function Hooks:installNamecall()
    if self.namecallInstalled then return true end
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
    if not Remotes:root() then return false end
    self.active = self:installNamecall()
    if not self.active then Log:line("err", "Capture hook unavailable: " .. tostring(self.lastError)) end
    return self.active
end

function Hooks:passThrough(_, inst, ...)
    return self.namecallOriginal(inst, ...)
end

function Hooks:disable()
    if self.namecallInstalled then
        pcall(hookmetamethod, game, "__namecall", self.namecallOriginal)
        self.namecallInstalled = false
    end
    self.active = false
end

--========================================================
-- §14 Engine - recording, playback, resume, popup flow
--========================================================
local LOBBY_RECORD_DELAY = 1.0
local LOBBY_PLAY_DELAY = 0.5

Engine = {
    mode = "idle",
    macro = nil,
    state = nil,
    token = 0,
    popup = nil,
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

function Engine:setStatus(text)
    self.status = text
end

function Engine:argv(v, fallback)
    if v == nil then return fallback end
    return tostring(v)
end

function Engine:recElapsed()
    if (self.recStartClock or 0) <= 0 then return 0 end
    return math.max(0, workspace:GetServerTimeNow() - self.recStartClock)
end

function Engine:beginRecClock(startAt)
    self.recStartClock = startAt or Hooks.matchStartsAt or workspace:GetServerTimeNow()
    self:setStatus("Recording")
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
    local callTime = workspace.GetServerTimeNow(workspace)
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
        UI:refresh()
        return
    end
    if rel == "Main.Vote" then
        macro.meta.game = self:argv(packed[1], macro.meta.game or "1")
        macro.meta.night = self:argv(packed[2], macro.meta.night or "1")
        macro.meta.difficulty = self:argv(packed[3], macro.meta.difficulty or "1")
        UI:refresh()
        return
    end
    if rel == "Main.Speed" then
        if packed[1] == "Toggle" then
            local t = 0
            if self.recStartClock and self.recStartClock > 0 and callTime then
                t = callTime - self.recStartClock
            end
            if type(macro.meta.speedEvents) ~= "table" then macro.meta.speedEvents = {} end
            table.insert(macro.meta.speedEvents, { t = t, value = "Toggle" })
            UI:refresh()
        end
        return
    end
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
        path = rel,
        method = method,
        args = enc,
        t = t,
        label = Remotes:describe(rel, method, enc),
    }
    local origin = self:mapAnchor()
    if origin then
        step.anchor = { origin.X, origin.Y, origin.Z }
    end
    if Units.info and (rel == "Towers.SummonTower" or rel == "Towers.Upgrade") and Units:money() < Units:cost(step) then
        return
    end
    table.insert(macro.steps, step)
    if t > (tonumber(macro.duration) or 0) then macro.duration = t end
    UI:refresh()
    Log:line("step", ("+ %.2fs  %s"):format(t, tostring(step.label or rel)))
end

function Engine:recordAuto(tower, priority)
    if not self:isMode("recording") or not self.macro or (self.recStartClock or 0) <= 0 then return end
    local t = self:recElapsed()
    local label = ("Auto %s: %s"):format(tower.Name, priority == 0 and "OFF" or priority)
    table.insert(self.macro.steps, {
        path = "Units.Auto",
        args = { Codec:encode(tower), Codec:encode(priority) },
        t = t,
        label = label,
    })
    self.macro.duration = math.max(tonumber(self.macro.duration) or 0, t)
    UI:refresh()
    Log:line("step", ("+ %.2fs  %s"):format(t, label))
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
    task.spawn(function()
        local nextSave = 0
        while self:still(token) and not self:isMode("idle") do
            if self.state and os.clock() >= nextSave then
                nextSave = os.clock() + 10
                self.state.macro = self:isMode("recording") and self.macro or nil
                self.state.place = Host.placeKind
                State:write(self.state)
            end
            UI:refresh()
            task.wait(0.5)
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
    return remote ~= nil and pcall(remote.FireServer, remote, "Toggle")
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
    local remote = Remotes:find(Config.data.rejoin.playAgainRemote)
    if not remote then return false end
    return pcall(function() remote:FireServer(true) end)
end

function Engine:armRecording(macro)
    self.mode = "recording"
    self.macro = macro
    self.state = { mode = "record", macroId = macro.id, name = macro.name, place = "game" }
    State:write(self.state)
    Reloader:arm()
    self:ensureHooks(self.token)
    self:setStatus("Recording · waiting for match start")
    self:startTicker()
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
    self.macro = macro
    self.popup = nil
    UI:hidePopup()
    self.recStartClock = 0
    if Host.placeKind == "game" then
        if Hooks.matchStartsAt > 0 or (self.voteServerSeq or 0) > 0 then
            Log:line("warn", "Cannot start recording: vote already sent or match started")
            UI:toast("Too late: vote sent or match started")
            return false
        end
        self:armRecording(macro)
        self:fireVote(macro.meta)
        Log:line("info", "Recording started in game: " .. macro.name)
    elseif Host.placeKind == "lobby" then
        self:armRecording(macro)
        self:setStatus("Recording · entering cabin")
        local token = self.token
        task.delay(LOBBY_RECORD_DELAY, function()
            if not self:still(token) or not self:isMode("recording") then return end
            if Host.placeKind ~= "lobby" then return end
            Lobby:enter(macro.meta.mode)
            self:setStatus("Recording · entering match")
            UI:refresh()
        end)
        Log:line("info", "Recording armed in lobby: " .. macro.name)
    end
    UI:refresh()
    return true
end

function Engine:finishRecording(reason)
    if not self:isMode("recording") then return end
    local macro = self.macro
    self.mode = "idle"
    self.token = self.token + 1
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
    UI:refreshMacros()
    if self.popup then
        UI:showPopup(self.popup)
    else
        UI:hidePopup()
    end
    UI:refresh()
end

function Engine:removeDecor()
    if not Config.data.removeDecor or Host.placeKind ~= "game" then return end
    local keep = { Deco = true, Part = true }
    local extraY = { 1211.111572265625, 1187.205078125 }
    local batch = 30
    local count = 0
    local map = workspace:FindFirstChild("Map")
    local deco = map and map:FindFirstChild("Deco")
    if not deco then return end
    local function clean(parent)
        for _, obj in ipairs(parent:GetChildren()) do
            local extra = false
            if obj.Name == "Part" and obj:IsA("BasePart") then
                for _, y in ipairs(extraY) do
                    if math.abs(obj.Position.Y - y) < 0.01 then extra = true end
                end
            end
            local folder = obj:IsA("Model") or obj:IsA("Folder")
            if not extra and not keep[obj.Name] and folder then
                clean(obj)
            end
            if extra or (not keep[obj.Name] and (not folder or #obj:GetChildren() == 0)) then
                obj:Destroy()
                count += 1
                if count % batch == 0 then task.wait() end
            end
        end
    end
    task.spawn(clean, deco)
end

function Engine:onMapReady()
    if not (self:isMode("recording") or self:isMode("playing")) then return end
    local macro = self.macro
    local md = macro and Config.data.lobby.modes[macro.meta.mode]
    if not (md and md.hasModifier) then return end
    if Hooks.mapCount % (md.doubleMapReady and 2 or 1) ~= 0 then return end

    local token = self.token
    task.delay(3, function()
        if not self:still(token) then return end
        self:removeDecor()
        self:fireModifierVote(macro.meta)
        if macro.meta.autoSpeed then self:fireSpeed() end
    end)
end

function Engine:onMatchStartsAt(v)
    if Host.placeKind == "game" and self:isMode("recording") and self.recStartClock <= 0 then
        self:beginRecClock(v)
    end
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
        return
    end
    if Host.placeKind == "game" then
        Hooks.matchStartsAt = 0
        self:firePlayAgain()
        Log:line("info", "Play Again sent; playback armed for the next round")
        self:gamePlay(macro)
    elseif Host.placeKind == "lobby" then
        self:lobbyPlay(macro)
    else
        --if i will add new places like trading plaza or afk area
    end
end

function Engine:closePopup()
    self.popup = nil
    UI:hidePopup()
end

function Engine:stop()
    local was = self.mode
    self.mode = "idle"
    self.token = self.token + 1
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
    UI:refresh()
    if was ~= "idle" then Log:line("info", "Stopped") end
end

function Engine:mapAnchor()
    local map = workspace:FindFirstChild("Map")
    local area = map and map:FindFirstChild("TowerArea")
    if not area then return nil end
    local minV, maxV, count = nil, nil, 0
    for _, part in ipairs(area:GetDescendants()) do
        if part:IsA("BasePart") then
            local p = part.Position
            minV = minV and Vector3.new(math.min(minV.X, p.X), math.min(minV.Y, p.Y), math.min(minV.Z, p.Z)) or p
            maxV = maxV and Vector3.new(math.max(maxV.X, p.X), math.max(maxV.Y, p.Y), math.max(maxV.Z, p.Z)) or p
            count = count + 1
        end
    end
    if count == 0 then return nil end
    local pos = (minV + maxV) / 2
    if not self.lastAnchor or (self.lastAnchor - pos).Magnitude > 0.01 then
        self.lastAnchor = pos
        Log:line("info", ("Map anchor: %s (%d parts)"):format(tostring(pos), count))
    end
    return pos
end

function Engine:shiftValue(v, offset)
    local tv = typeof(v)
    if tv == "CFrame" or tv == "Vector3" then return v + offset end
    if tv == "table" then
        local out = {}
        for k, val in pairs(v) do out[k] = self:shiftValue(val, offset) end
        return out
    end
    return v
end

function Engine:fireStep(step, jitter)
    local name = tostring(step.label or step.path)
    if step.path == "Units.Auto" then
        local args, _, missing = Codec:decodeArgs(step.args)
        if missing then
            Log:line("warn", "Skipped " .. name .. " (target instance missing)")
        else
            Units:setPriority(args[1], args[2])
        end
        return
    end
    local remote = Remotes:find(step.path)
    if not remote then
        Log:line("warn", "Remote not found: " .. tostring(step.path))
        return
    end
    local args, n, missing = Codec:decodeArgs(step.args)
    if missing then
        Log:line("warn", "Skipped " .. name .. " (target instance missing)")
        return
    end
    local origin = self:mapAnchor()
    local a = step.anchor
    if origin and a then
        local offset = origin - Vector3.new(a[1], a[2], a[3])
        for i = 1, n do args[i] = self:shiftValue(args[i], offset) end
    end
    if jitter then
        for i = 1, n do args[i] = self:shiftValue(args[i], jitter) end
    end
    local ok, err = pcall(remote[step.method or "FireServer"], remote, Util:unpack(args, 1, n))
    if not ok then Log:line("err", "Replay failed for " .. name .. ": " .. tostring(err)) end
end

function Engine:ownCount(name)
    local folder = workspace:FindFirstChild("Towers")
    local count = 0
    for _, tower in ipairs(folder and folder:GetChildren() or {}) do
        if tower.Name == name and tower:GetAttribute("Owner") == Host.player.UserId then
            count += 1
        end
    end
    return count
end

function Engine:buyStep(step, token, completed)
    local place = step.path == "Towers.SummonTower"
    local arg = step.args[1]
    local label = tostring(step.label or step.path)
    local done

    if place then
        local before = self:ownCount(arg.v)
        local info = Units.info[arg.v]
        if info and info.Max and before >= info.Max then
            Log:line("warn", "Skipped " .. label .. " (unit limit)")
            return
        end
        done = function() return self:ownCount(arg.v) > before end
    else
        local tower = Codec:resolveInstance(arg.p, arg.ix)
        if not tower then
            Log:line("warn", "Skipped " .. label .. " (target instance missing)")
            return
        end
        if not Units:price(tower) then return end -- уже максимум
        local level = tower:GetAttribute("Upgrade")
        done = function() return tower:GetAttribute("Upgrade") ~= level end
    end

    local function ready()
        return completed() or (not Units.busy and Units:money() >= Units:cost(step))
    end

    local failed, radius, jitter = 0, 0, nil
    while self:waitUntil(token, ready) and not completed() do
        local started = os.clock()
        self:fireStep(step, jitter)
        if not self:waitUntil(token, function() return done() or os.clock() - started > 1 end) then return end
        if done() then return end

        failed += os.clock() - started
        if failed >= 10 then
            if not place or radius >= 5 then
                Log:line("warn", "Failed: " .. label)
                return
            end
            radius += 0.1
            local angle = math.random() * math.pi * 2
            jitter = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
        end
    end
end

function Engine:waitUntil(token, check)
    while self:still(token) and self:isMode("playing") do
        if check() then return true end
        task.wait(0.05)
    end
    return false
end

function Engine:playLoop(macro, token)
    local md = Config.data.lobby.modes[macro.meta.mode]
    self.playAnchor, self.playIndex, self.playTotal = 0, 0, #macro.steps
    self:setStatus("Playing · Waiting for match start")
    UI:refresh()

    local anchor
    local function readAnchor()
        local ts = Hooks.matchStartsAt
        if ts > 0 and ts >= workspace:GetServerTimeNow() - 30 then anchor = ts end
        return anchor
    end
    if not readAnchor() then
        self:fireVote(macro.meta)
        local deadline = os.clock() + 60
        if not self:waitUntil(token, function() return readAnchor() or os.clock() > deadline end) then return end
    end
    if not anchor then
        Log:line("warn", "MatchStartsAt not received")
        self:stop()
        return
    end

    local timeline = {}
    for _, step in ipairs(macro.steps) do table.insert(timeline, { t = step.t, step = step }) end
    for _, ev in ipairs(macro.meta.speedEvents or {}) do table.insert(timeline, { t = tonumber(ev.t) or 0 }) end
    table.sort(timeline, function(a, b) return a.t < b.t end)

    if macro.meta.autoSpeed and not (md and md.hasModifier) then self:fireSpeed() end
    self.playAnchor = anchor
    self:setStatus("Playing")
    local baseline = Hooks.completedSeq
    local function completed() return Hooks.completedSeq ~= baseline end

    for _, item in ipairs(timeline) do
        local function due() return completed() or workspace:GetServerTimeNow() >= anchor + item.t end
        if not self:waitUntil(token, due) then return end
        if completed() then break end
        if item.step then
            local path = item.step.path
            if Units.info and (path == "Towers.SummonTower" or path == "Towers.Upgrade") then
                Units.hold = true
                self:buyStep(item.step, token, completed)
                Units.hold = false
                if not self:still(token) then return end
                if completed() then break end
            else
                self:fireStep(item.step)
            end
            self.playIndex = self.playIndex + 1
            UI:refresh()
        else
            self:fireSpeed()
        end
    end

    self:setStatus("Playing · waiting for match end")
    UI:refresh()
    if not self:waitUntil(token, completed) then return end
    if Config.data.rejoin.enabled and self:firePlayAgain() then
        self:setStatus("Playing · Play Again sent")
        Log:line("info", "Match completed; Play Again sent")
        UI:refresh()
    else
        self:stop()
    end
end

function Engine:gamePlay(macro)
    self.mode = "playing"
    self.macro = macro
    self.token = self.token + 1
    local token = self.token
    self.state = { mode = "play", macroId = macro.id, name = macro.name, place = "game", elapsed = 0 }
    State:write(self.state)
    Reloader:arm()
    self:ensureHooks(token)
    self:setStatus("Playing · starting")
    self:startTicker()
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
    Reloader:arm()
    self:ensureHooks(token)
    self:setStatus("Playing · entering cabin")
    self:startTicker()
    UI:refresh()
    task.delay(LOBBY_PLAY_DELAY, function()
        if not self:still(token) or not self:isMode("playing") then return end
        Lobby:enter(macro.meta and macro.meta.mode or Config.data.record.preset.mode)
        self:setStatus("Playing · waiting for match")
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
            self:armRecording(macro)
            self:fireVote(macro.meta)
            Log:line("info", "Recording resumed in game: " .. tostring(macro.name))
            if Hooks.matchStartsAt > 0 then self:beginRecClock(Hooks.matchStartsAt) end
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

function UI:gameLabel(meta)
    local label = tostring(meta.game or "1")
    local modeDef = Config.data.lobby.modes[meta.mode or "story"]
    if modeDef and type(modeDef.games) == "table" then
        for gi, gv in ipairs(modeDef.games) do
            if tostring(gv) == label then return tostring(gi) end
        end
    end
    return label
end

function UI:macroSubtitle(meta, steps, duration)
    local modeKey = meta.mode or "story"
    local modeDef = Config.data.lobby.modes[modeKey]
    local modeName = modeDef and modeDef.name or modeKey
    if modeKey == "eventEndless" then
        return ("%s · %s · %d steps · %s"):format(
            modeName, tostring(meta.modifier or "Nice"), steps, Util:duration(duration))
    end
    return ("%s · Game %s · Night %s · %s · %d steps · %s"):format(
        modeName, self:gameLabel(meta), tostring(meta.night or "1"),
        self:difficultyName(meta.difficulty), steps, Util:duration(duration))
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
        Size = UDim2.new(1, -92, 1, 0),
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
            local widths = { [1] = 58, [2] = 68, [3] = 56, [4] = 84, [5] = 86 }
            local dopts = {}
            for _, dval in ipairs(diffs) do
                local di = tonumber(dval) or 1
                table.insert(dopts, { label = self:difficultyName(di), value = di, w = widths[di] or 60 })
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
    local card = Kit:panel(page, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 330), Theme.panel, 12)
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
    self:toggleRow(card, 162, "Remove decor (Event Endless)",
        function() return Config.data.removeDecor == true end,
        function(v)
            Config.data.removeDecor = v
            if Engine.macro and Engine.macro.meta.mode == "eventEndless" then Engine:removeDecor() end
        end)
    self:toggleRow(card, 202, "Anti AFK",
        function() return Config.data.antiAfk == true end,
        function(v) Config.data.antiAfk = v end)
    Kit:text(card, "Macros folder: " .. MACRO_DIR, UDim2.new(0, 14, 0, 246), UDim2.new(1, -28, 0, 20), Theme.dim, 12, false)
    Kit:text(card, "Config: " .. CONFIG_PATH, UDim2.new(0, 14, 0, 268), UDim2.new(1, -28, 0, 20), Theme.dim, 12, false)
    Kit:button(card, "Save config", UDim2.new(1, -134, 0, 286), UDim2.new(0, 120, 0, 32), {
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
    }, Host.coreGui)
    self.toastGui = gui
    local frame = Kit:new("Frame", {
        Position = UDim2.new(0.5, -160, 1, -64),
        Size = UDim2.new(0, 320, 0, 40),
        BackgroundColor3 = Theme.panel2,
        BorderSizePixel = 0,
        Visible = false,
    }, gui)
    self.toastFrame = frame
    Kit:corner(frame, 12)
    local stroke = Kit:stroke(frame, Theme.accent, 1.5)
    self.toastGradient = Kit:new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(0.499, 0),
            NumberSequenceKeypoint.new(0.5, 1),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, stroke)
    self.toastLabel = Kit:text(frame, "", UDim2.new(0, 12, 0, 0), UDim2.new(1, -24, 1, 0), Theme.text, 13, false, Enum.TextXAlignment.Center)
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
            Kit:text(card, self:macroSubtitle(meta, #(m.steps or {}), m.duration or 0),
                UDim2.new(0, 12, 0, 30), UDim2.new(1, -150, 0, 18), Theme.dim, 12, false)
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
end

function UI:syncHud()
    local show = Engine:isMode("recording") or Engine:isMode("playing")
    if self.hudPill then pcall(function() self.hudPill.Visible = show end) end
    if self.hudLabel then
        local text = Engine.status or "Idle"
        if Engine:isMode("recording") and Engine.macro then
            text = ("%s · %s · %d steps"):format(text, Util:duration(Engine:recElapsed()), #(Engine.macro.steps or {}))
        elseif Engine:isMode("playing") and Engine.playAnchor > 0 then
            local total = Engine.macro and tonumber(Engine.macro.duration) or 0
            local elapsed = math.max(0, workspace:GetServerTimeNow() - Engine.playAnchor)
            if total > 0 then elapsed = math.min(elapsed, total) end
            local label = Engine.playIndex >= Engine.playTotal and "Ending" or "Playing"
            text = ("%s · %s/%s · %d/%d"):format(
                label, Util:duration(elapsed), Util:duration(total),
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
            self.popupBody.Text = self:macroSubtitle(meta, tonumber(info.steps) or 0, tonumber(info.duration) or 0) .. ("\nEnded: %s"):format(reason)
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

function UI:toast(msg)
    if not self.built or not self.toastLabel then return end
    self.toastToken = self.toastToken + 1
    local token = self.toastToken
    if self.toastTween then self.toastTween:Cancel() end
    self.toastLabel.Text = tostring(msg)
    self.toastGradient.Offset = Vector2.new(-0.5, 0)
    self.toastFrame.Visible = true
    self.toastTween = Kit:tween(self.toastGradient, { Offset = Vector2.new(0.5, 0) }, 2, Enum.EasingStyle.Linear)
    task.delay(2, function()
        if self.toastToken == token and self.toastFrame then self.toastFrame.Visible = false end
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
-- §18 Units Overview
--========================================================
Units = { cards = {}, priority = {}, order = 0, open = false, hold = false, busy = false }
local UNITS_TARGET = { First = "1st", Last = "Lst", Closest = "Cls", Strongest = "Str", Weakest = "Wk" }
local UNITS_SUFFIX = { K = 1e3, M = 1e6, B = 1e9 }
local UNITS_WIDTH = 256
local UNITS_TAB = 28

function Units:money()
    local stats = Host.player:FindFirstChild("leaderstats")
    local money = stats and stats:FindFirstChild("Money")
    if not money then return 0 end
    local text = tostring(money.Value):gsub("[%$,%s]", "")
    local num, suffix = text:match("^([%d%.]+)(%a?)")
    if not num then return 0 end
    return (tonumber(num) or 0) * (UNITS_SUFFIX[suffix:upper()] or 1)
end

function Units:price(tower)
    local info = self.info and self.info[tower.Name]
    local nextUp = info and info.Upgrades[(tower:GetAttribute("Upgrade") or 0) + 2]
    return nextUp and tonumber(nextUp.Price)
end

function Units:cost(step)
    local arg = step.args and step.args[1]
    if not arg then return 0 end
    if step.path == "Towers.SummonTower" then
        local info = self.info and self.info[arg.v]
        return info and tonumber(info.PlacePrice) or 0
    end
    if step.path == "Towers.Upgrade" then
        local tower = Codec:resolveInstance(arg.p, arg.ix)
        return tower and self:price(tower) or 0
    end
    return 0
end

function Units:fire(name, tower)
    local remote = Remotes:find("Towers." .. name)
    if remote and tower.Parent then remote.FireServer(remote, tower) end
end

function Units:click(name, tower)
    local remote = Remotes:find("Towers." .. name)
    if not remote or not tower.Parent then return end
    if Engine:isMode("recording") then
        Engine:recordRemote("FireServer", remote, Util:pack(tower), Host.workspace:GetServerTimeNow())
    end
    self:fire(name, tower)
end

function Units:setPriority(tower, priority)
    self.priority[tower] = priority > 0 and priority or nil
    self:refresh(tower)
end

function Units:refresh(tower)
    local card = self.cards[tower]
    if not card then return end
    local level = (tower:GetAttribute("Upgrade") or 0) + 1
    local price = self:price(tower)
    local priority = self.priority[tower]
    card.label.Text = "Lv" .. level .. (price and (" · $" .. price) or " · MAX")
    card.target.Text = UNITS_TARGET[tower:GetAttribute("Priority")] or "?"
    card.auto.Text = "AUTO: " .. (priority or "OFF")
    Kit:setButtonColor(card.auto, priority and Theme.good or Theme.panel)
end

function Units:add(tower)
    for _ = 1, 20 do
        if tower:GetAttribute("Owner") then break end
        task.wait(0.1)
    end
    if not Host.alive or not tower.Parent or self.cards[tower] then return end
    if tower:GetAttribute("Owner") ~= Host.player.UserId then return end

    self.order += 1
    local card = { order = self.order }
    card.frame = Kit:new("Frame", {
        BackgroundColor3 = Theme.panel2, BorderSizePixel = 0, LayoutOrder = self.order,
    }, self.list)
    Kit:corner(card.frame, 8)
    local info = self.info[tower.Name]
    local image = Kit:new("ImageLabel", {
        Size = UDim2.fromOffset(76, 76), BackgroundTransparency = 1, Image = info and info.Image or "",
    }, card.frame)
    card.label = Kit:text(image, "", UDim2.fromOffset(0, 62), UDim2.fromOffset(76, 14),
        Theme.text, 10, true, Enum.TextXAlignment.Center)

    local function button(text, x, y, w, color, onClick)
        return Kit:button(card.frame, text, UDim2.fromOffset(x, y), UDim2.fromOffset(w, 22), {
            color = color, radius = 5, textSize = 11, hover = false, onClick = onClick,
        })
    end
    button("▲", 0, 78, 24, Theme.good, function() self:click("Upgrade", tower) end)
    button("x", 26, 78, 24, Theme.bad, function() self:click("Sell", tower) end)
    card.target = button("", 52, 78, 24, Theme.accent, function() self:click("Target", tower) end)
    card.auto = button("", 0, 102, 76, Theme.panel, function()
        local priority = ((self.priority[tower] or 0) + 1) % 6
        Engine:recordAuto(tower, priority)
        self:setPriority(tower, priority)
    end)

    self.cards[tower] = card
    UI:connect(tower:GetAttributeChangedSignal("Upgrade"):Connect(function() self:refresh(tower) end))
    UI:connect(tower:GetAttributeChangedSignal("Priority"):Connect(function() self:refresh(tower) end))
    self:refresh(tower)
end

function Units:remove(tower)
    self.priority[tower] = nil
    local card = self.cards[tower]
    if card then
        card.frame:Destroy()
        self.cards[tower] = nil
    end
end

function Units:pick()
    local best, bestPrice, bestPriority, bestOrder
    for tower, card in pairs(self.cards) do
        local priority = self.priority[tower]
        local price = priority and self:price(tower)
        if price and (not best
            or priority < bestPriority
            or (priority == bestPriority and (price < bestPrice
            or (price == bestPrice and card.order < bestOrder)))) then
            best, bestPrice, bestPriority, bestOrder = tower, price, priority, card.order
        end
    end
    return best, bestPrice
end

function Units:autoLoop()
    while Host.alive do
        local tower, price = self:pick()
        if tower and not self.hold and self:money() >= price then
            local level = tower:GetAttribute("Upgrade")
            self.busy = true
            self:fire("Upgrade", tower)
            local started = os.clock()
            repeat task.wait(0.1)
            until tower:GetAttribute("Upgrade") ~= level or not tower.Parent or os.clock() - started > 1
            self.busy = false
            if tower:GetAttribute("Upgrade") ~= level then
                Log:line("info", "Auto upgrade: " .. tower.Name)
            end
        end
        task.wait(0.25)
    end
end

function Units:build()
    self.gui = Kit:new("ScreenGui", { Name = "BetterMacro_Units", ResetOnSpawn = false, DisplayOrder = 45 }, Host.coreGui)
    local holder = Kit:new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(1, -UNITS_TAB, 0.5, 0),
        Size = UDim2.new(0, UNITS_TAB + UNITS_WIDTH, 0.6, 0), BackgroundTransparency = 1,
    }, self.gui)
    local panel = Kit:panel(holder, UDim2.fromOffset(UNITS_TAB, 0), UDim2.new(0, UNITS_WIDTH, 1, 0), Theme.bg, 14)
    self.list = Kit:new("ScrollingFrame", {
        Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -12, 1, -16),
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, panel)
    Kit:new("UIGridLayout", {
        CellSize = UDim2.fromOffset(76, 124), CellPadding = UDim2.fromOffset(6, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, self.list)

    local tab
    tab = Kit:button(holder, "<", UDim2.fromScale(0, 0.5), UDim2.fromOffset(UNITS_TAB, 60), {
        color = Theme.panel, radius = 8, hover = false,
        onClick = function()
            self.open = not self.open
            tab.Text = self.open and ">" or "<"
            local x = self.open and -(UNITS_TAB + UNITS_WIDTH) or -UNITS_TAB
            Kit:tween(holder, { Position = UDim2.new(1, x, 0.5, 0) }, 0.2)
        end,
    })
    tab.AnchorPoint = Vector2.new(0, 0.5)
end

function Units:init()
    if Host.placeKind ~= "game" then return end
    task.spawn(function()
        local configs = Host.replicated:WaitForChild("Configs", 20)
        local ok, info = pcall(function() return require(configs:WaitForChild("Towers", 20)) end)
        local folder = Host.workspace:WaitForChild("Towers", 20)
        if not Host.alive then return end
        if not ok or not folder then
            Log:line("err", "Units menu unavailable: " .. tostring(not ok and info or "no Towers folder"))
            return
        end
        self.info = info
        self:build()
        UI:connect(folder.ChildAdded:Connect(function(tower) self:add(tower) end))
        UI:connect(folder.ChildRemoved:Connect(function(tower) self:remove(tower) end))
        for _, tower in ipairs(folder:GetChildren()) do
            task.spawn(self.add, self, tower)
        end
        self:autoLoop()
    end)
end

function Units:destroy()
    if self.gui then self.gui:Destroy() end
    self.gui = nil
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
    Units:init()
    local virtualUser = cloneref and cloneref(game:GetService("VirtualUser")) or game:GetService("VirtualUser")
    UI:connect(Host.player.Idled:Connect(function()
        if not Config.data.antiAfk then return end
        virtualUser:CaptureController()
        virtualUser:ClickButton2(Vector2.new())
    end))
    Host.env.__BetterMacroDestroy = function() App:destroy() end
    Hooks:watch()
    Engine:boot()
    Engine:ensureHooks()
    Reloader:ensureSelf()
    if not Host.alive then return end
    Reloader:arm()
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
    Units:destroy()
    if Host.env and Host.env.__BetterMacroDestroy then
        Host.env.__BetterMacroDestroy = nil
    end
end

App:boot()

print([[


 __ )   ____| __ __| __ __|  ____|   _ \    \  |     \      ___|   _ \    _ \  
 __ \   __|      |      |    __|    |   |  |\/ |    _ \    |      |   |  |   | 
 |   |  |        |      |    |      __ <   |   |   ___ \   |      __ <   |   | 
____/  _____|   _|     _|   _____| _| \_\ _|  _| _/    _\ \____| _| \_\ \___/  


]])
