local addonName, ns = ...
ns = ns or {}
_G[addonName] = ns

ns.name = addonName
ns.version = "0.0.1"
ns.author = "Kornilio Tribalis"
ns.MEDIA_PATH = "Interface\\AddOns\\XPTimeline\\Media\\"
ns.ICON_PATH = ns.MEDIA_PATH .. "icon"

ns.COLORS = {
    accent     = { 0.00, 0.82, 0.70, 1.0 },
    accentHex  = "ff00d1b2",
    quest      = { 0.98, 0.78, 0.22, 1.0 },
    questHex   = "fffac738",
    dungeon    = { 0.35, 0.65, 1.00, 1.0 },
    dungeonHex = "ff59a6ff",
    raid       = { 0.95, 0.42, 0.25, 1.0 },
    raidHex    = "fff26b40",
    kill       = { 0.72, 0.76, 0.82, 1.0 },
    killHex    = "ffb8c2d1",
    levelup    = { 0.45, 0.95, 0.55, 1.0 },
    levelupHex = "ff73f28c",
    other      = { 0.68, 0.55, 0.95, 1.0 },
    otherHex   = "ffad8cf2",
    bg         = { 0.07, 0.08, 0.11, 0.96 },
    panel      = { 0.11, 0.12, 0.16, 0.95 },
    panelAlt   = { 0.14, 0.15, 0.20, 0.95 },
    border     = { 0.24, 0.27, 0.34, 0.95 },
    text       = { 0.92, 0.94, 0.97, 1.0 },
    muted      = { 0.58, 0.62, 0.70, 1.0 },
    danger     = { 0.92, 0.32, 0.32, 1.0 },
    green      = { 0.28, 0.82, 0.48, 1.0 },
}

local DEFAULT_DB = {
    version = 1,
    settings = {
        groupKills = true,
        showHypotheticalXP = false,
        showMiniBar = false,
        liveBarLocked = false,
        liveBarMinimal = false,
        liveBarBlizzardStyle = false,
        showMinimapButton = true,
        minimapAngle = 220,
        maxEvents = 0, -- 0 = unlimited local logging (never discard events)
    },
    frame = {
        point = "CENTER",
        relativePoint = "CENTER",
        x = 0,
        y = 0,
        width = 760,
        height = 540,
    },
    miniBar = {
        point = "TOP",
        relativePoint = "TOP",
        x = 0,
        y = -80,
        width = 640,
        height = 22,
    },
    counters = {
        nextEventId = 1,
        nextRunId = 1,
        nextSessionId = 1,
        instanceCounts = {}, -- ["Deadmines"] = 2
    },
    events = {},       -- chronological list of ALL timeline events (unlimited)
    runs = {},         -- chronological list of dungeon/raid runs
    sessions = {},     -- chronological list of play sessions
    backups = {},      -- backups created automatically on Reset All Data
    activeRunId = nil, -- runId of currently active dungeon/raid run
    questCache = {},   -- [questID] = "Quest Title"
    state = {
        lastLevel = nil,
        lastXP = nil,
        lastMaxXP = nil,
        lastRested = nil,
    },
}

local function CopyDefaults(dst, src)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

function ns.DeepCopy(src, seen)
    if type(src) ~= "table" then return src end
    seen = seen or {}
    if seen[src] then return seen[src] end
    local dst = {}
    seen[src] = dst
    for k, v in pairs(src) do
        dst[ns.DeepCopy(k, seen)] = ns.DeepCopy(v, seen)
    end
    return dst
end

function ns.IsSecret(val)
    if issecretvalue then
        return issecretvalue(val)
    end
    return false
end

function ns.SafeString(val, fallback)
    if val == nil or ns.IsSecret(val) then
        return fallback
    end
    if type(val) == "string" then
        return val
    end
    return tostring(val)
end

function ns.SafeNumber(val, fallback)
    if val == nil or ns.IsSecret(val) then
        return fallback
    end
    local n = tonumber(val)
    if n then return n end
    return fallback
end

function ns.FormatNumber(n)
    n = math.floor((tonumber(n) or 0) + 0.5)
    local sign = n < 0 and "-" or ""
    local s = tostring(math.abs(n))
    local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if formatted:sub(1, 1) == "," then
        formatted = formatted:sub(2)
    end
    return sign .. formatted
end

function ns.FormatShortNumber(n)
    n = tonumber(n) or 0
    local abs = math.abs(n)
    if abs >= 1000000 then
        return string.format("%.2fM", n / 1000000)
    elseif abs >= 10000 then
        return string.format("%.1fk", n / 1000)
    elseif abs >= 1000 then
        return string.format("%.2fk", n / 1000)
    end
    return tostring(math.floor(n + 0.5))
end

function ns.FormatDuration(seconds)
    seconds = math.max(0, math.floor((tonumber(seconds) or 0) + 0.5))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    if h > 0 then
        return string.format("%dh %02dm %02ds", h, m, s)
    elseif m > 0 then
        return string.format("%dm %02ds", m, s)
    else
        return string.format("%ds", s)
    end
end

function ns.FormatTimestamp(ts)
    if not ts then return "--:--:--" end
    return date("%H:%M:%S", ts)
end

function ns.FormatDateTime(ts)
    if not ts then return "--" end
    return date("%Y-%m-%d %H:%M", ts)
end

function ns.FormatXPPerHour(xp, seconds)
    xp = tonumber(xp) or 0
    seconds = tonumber(seconds) or 0
    if xp <= 0 or seconds < 10 then
        return "--"
    end
    return ns.FormatShortNumber((xp / seconds) * 3600) .. "/hr"
end

function ns.GetCurrentZoneLabel()
    local zone = GetRealZoneText and ns.SafeString(GetRealZoneText(), "") or ""
    if zone == "" and GetZoneText then
        zone = ns.SafeString(GetZoneText(), "") or ""
    end
    if zone == "" then
        zone = "Unknown"
    end
    return zone
end

function ns.Print(msg)
    print("|c" .. ns.COLORS.accentHex .. "XPTimeline|r: " .. tostring(msg))
end

-- Simple callback bus so UI reacts cleanly to tracker updates
local listeners = {}
function ns.RegisterCallback(key, fn)
    listeners[key] = fn
end

function ns.FireUpdate(reason)
    for _, fn in pairs(listeners) do
        local ok, err = pcall(fn, reason)
        if not ok and geterrorhandler then
            geterrorhandler()(err)
        end
    end
end

function ns.InitDB()
    if type(XPTimelineDB) ~= "table" then
        XPTimelineDB = {}
    end
    ns.db = CopyDefaults(XPTimelineDB, DEFAULT_DB)

    if type(XPTimelineAccountDB) ~= "table" then
        XPTimelineAccountDB = {}
    end
    if type(XPTimelineAccountDB.characters) ~= "table" then
        XPTimelineAccountDB.characters = {}
    end

    local charName = UnitName and ns.SafeString(UnitName("player"), "Unknown") or "Unknown"
    local realmName = GetRealmName and ns.SafeString(GetRealmName(), "Unknown") or "Unknown"
    ns.charKey = charName .. "-" .. realmName

    local _, classFile = UnitClass and UnitClass("player")
    local raceName = UnitRace and ns.SafeString(UnitRace("player"), "") or ""
    local faction = UnitFactionGroup and ns.SafeString(UnitFactionGroup("player"), "") or ""

    ns.db.meta = ns.db.meta or {}
    ns.db.meta.character = charName
    ns.db.meta.realm = realmName
    ns.db.meta.charKey = ns.charKey
    ns.db.meta.class = ns.SafeString(classFile, "")
    ns.db.meta.race = raceName
    ns.db.meta.faction = faction
    ns.db.meta.addonVersion = ns.version
    ns.db.meta.lastLogin = time()
    ns.db.meta.level = UnitLevel and ns.SafeNumber(UnitLevel("player"), 1) or 1

    -- Keep account-wide reference so all characters' complete logs are archived independently
    XPTimelineAccountDB.version = 1
    XPTimelineAccountDB.lastUpdated = time()
    XPTimelineAccountDB.characters[ns.charKey] = {
        meta = ns.db.meta,
        events = ns.db.events,
        runs = ns.db.runs,
        sessions = ns.db.sessions,
    }
end

local function EscapeCSV(v)
    local s = tostring(v == nil and "" or v)
    if s:find('[,"\n\r]') then
        return '"' .. s:gsub('"', '""') .. '"'
    end
    return s
end

local function EscapeJSON(v)
    local s = tostring(v == nil and "" or v)
    s = s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
    return '"' .. s .. '"'
end

function ns.ExportEventsCSV()
    local lines = {
        "id,timestamp,iso_time,kind,xp,level,xp_after,max_xp,pct_of_level,zone,subzone,map_id,instance_type,instance_name,run_id,quest_id,quest_title,source_name,boss_name,group_size,rested_xp"
    }
    for _, ev in ipairs(ns.db.events or {}) do
        table.insert(lines, table.concat({
            EscapeCSV(ev.id),
            EscapeCSV(ev.ts),
            EscapeCSV(ev.isoTime or (ev.ts and date("!%Y-%m-%dT%H:%M:%SZ", ev.ts) or "")),
            EscapeCSV(ev.kind),
            EscapeCSV(ev.xp or 0),
            EscapeCSV(ev.level or ""),
            EscapeCSV(ev.xpAfter or ""),
            EscapeCSV(ev.maxXP or ""),
            EscapeCSV(ev.pctOfLevel and string.format("%.4f", ev.pctOfLevel) or ""),
            EscapeCSV(ev.zone or ""),
            EscapeCSV(ev.subzone or ""),
            EscapeCSV(ev.mapID or ""),
            EscapeCSV(ev.instanceType or "world"),
            EscapeCSV(ev.instanceName or ""),
            EscapeCSV(ev.runId or ""),
            EscapeCSV(ev.questID or ""),
            EscapeCSV(ev.questTitle or ""),
            EscapeCSV(ev.sourceName or ""),
            EscapeCSV(ev.bossName or ""),
            EscapeCSV(ev.groupSize or 1),
            EscapeCSV(ev.rested or 0),
        }, ","))
    end
    return table.concat(lines, "\n")
end

function ns.ExportRunsCSV()
    local lines = {
        "run_id,instance_name,run_number,instance_type,difficulty,status,start_time,end_time,duration_sec,start_level,end_level,total_xp,quest_xp,kill_xp,other_xp,boss_count,bosses"
    }
    local now = time()
    for _, r in ipairs(ns.db.runs or {}) do
        local endT = r.endTime or now
        local dur = math.max(0, endT - (r.startTime or endT))
        local bossNames = {}
        for _, b in ipairs(r.bosses or {}) do
            table.insert(bossNames, b.name or "Boss")
        end
        table.insert(lines, table.concat({
            EscapeCSV(r.id),
            EscapeCSV(r.name or ""),
            EscapeCSV(r.runNumber or 1),
            EscapeCSV(r.instanceType or ""),
            EscapeCSV(r.difficulty or ""),
            EscapeCSV(r.status or ""),
            EscapeCSV(r.startTime or ""),
            EscapeCSV(r.endTime or ""),
            EscapeCSV(dur),
            EscapeCSV(r.startLevel or ""),
            EscapeCSV(r.endLevel or ""),
            EscapeCSV(r.totalXP or 0),
            EscapeCSV(r.questXP or 0),
            EscapeCSV(r.killXP or 0),
            EscapeCSV(r.otherXP or 0),
            EscapeCSV(#bossNames),
            EscapeCSV(table.concat(bossNames, "; ")),
        }, ","))
    end
    return table.concat(lines, "\n")
end

function ns.ExportJSON()
    local parts = {}
    table.insert(parts, "{")
    table.insert(parts, '"character":' .. EscapeJSON(ns.charKey or "Unknown") .. ",")
    table.insert(parts, '"exportedAt":' .. tostring(time()) .. ",")
    table.insert(parts, '"events":[')
    for i, ev in ipairs(ns.db.events or {}) do
        local row = string.format(
            '{"id":%d,"ts":%d,"isoTime":%s,"kind":%s,"xp":%d,"level":%d,"zone":%s,"subzone":%s,"instanceType":%s,"instanceName":%s,"runId":%s,"questId":%s,"questTitle":%s,"sourceName":%s,"bossName":%s}',
            ev.id or 0,
            ev.ts or 0,
            EscapeJSON(ev.isoTime or ""),
            EscapeJSON(ev.kind or ""),
            ev.xp or 0,
            ev.level or 0,
            EscapeJSON(ev.zone or ""),
            EscapeJSON(ev.subzone or ""),
            EscapeJSON(ev.instanceType or "world"),
            EscapeJSON(ev.instanceName or ""),
            ev.runId and tostring(ev.runId) or "null",
            ev.questID and tostring(ev.questID) or "null",
            EscapeJSON(ev.questTitle or ""),
            EscapeJSON(ev.sourceName or ""),
            EscapeJSON(ev.bossName or "")
        )
        table.insert(parts, row .. (i < #ns.db.events and "," or ""))
    end
    table.insert(parts, "],")
    table.insert(parts, '"runs":[')
    for i, r in ipairs(ns.db.runs or {}) do
        local row = string.format(
            '{"id":%d,"name":%s,"runNumber":%d,"instanceType":%s,"startTime":%d,"endTime":%s,"totalXP":%d,"questXP":%d,"killXP":%d,"otherXP":%d}',
            r.id or 0,
            EscapeJSON(r.name or ""),
            r.runNumber or 1,
            EscapeJSON(r.instanceType or ""),
            r.startTime or 0,
            r.endTime and tostring(r.endTime) or "null",
            r.totalXP or 0,
            r.questXP or 0,
            r.killXP or 0,
            r.otherXP or 0
        )
        table.insert(parts, row .. (i < #ns.db.runs and "," or ""))
    end
    table.insert(parts, "]}")
    return table.concat(parts, "")
end

function ns.GetQuestTitle(questID)
    if not questID then return nil end
    if ns.db and ns.db.questCache and ns.db.questCache[questID] then
        return ns.db.questCache[questID]
    end
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local title = ns.SafeString(C_QuestLog.GetTitleForQuestID(questID), nil)
        if title and title ~= "" then
            if ns.db and ns.db.questCache then
                ns.db.questCache[questID] = title
            end
            return title
        end
    end
    if C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetLogIndexForQuestID then
        local idx = C_QuestLog.GetLogIndexForQuestID(questID)
        if idx then
            local info = C_QuestLog.GetInfo(idx)
            if info and info.title then
                local title = ns.SafeString(info.title, nil)
                if title and title ~= "" then
                    if ns.db and ns.db.questCache then
                        ns.db.questCache[questID] = title
                    end
                    return title
                end
            end
        end
    end
    if GetQuestLogTitle then
        -- Legacy fallback if present
        local i = 1
        while true do
            local title, _, _, _, _, _, _, id = GetQuestLogTitle(i)
            if not title then break end
            if id == questID then
                title = ns.SafeString(title, nil)
                if title and title ~= "" then
                    if ns.db and ns.db.questCache then
                        ns.db.questCache[questID] = title
                    end
                    return title
                end
                break
            end
            i = i + 1
        end
    end
    return nil
end

function ns.CacheQuestLogTitles()
    if not ns.db or not ns.db.questCache then return end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local num = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, num do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID and info.title then
                local title = ns.SafeString(info.title, nil)
                if title and title ~= "" then
                    ns.db.questCache[info.questID] = title
                end
            end
        end
    end
end

-- Event bootstrap
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_LOGOUT")
eventFrame:RegisterEvent("PLAYER_XP_UPDATE")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("QUEST_TURNED_IN")
eventFrame:RegisterEvent("QUEST_DETAIL")
eventFrame:RegisterEvent("QUEST_PROGRESS")
eventFrame:RegisterEvent("QUEST_COMPLETE")
eventFrame:RegisterEvent("QUEST_ACCEPTED")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("ENCOUNTER_END")
eventFrame:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loadedName = ...
        if loadedName == addonName then
            ns.InitDB()
            if ns.InitTracker then ns.InitTracker() end
            if ns.InitUI then ns.InitUI() end
        end
        return
    end

    if not ns.db then return end

    if ns.HandleEvent then
        ns.HandleEvent(event, ...)
    end
end)

-- Slash commands
SLASH_XPTIMELINE1 = "/xpt"
SLASH_XPTIMELINE2 = "/xptimeline"
SlashCmdList["XPTIMELINE"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "help" then
        ns.Print("Commands:")
        print("  /xpt - Toggle the XP Timeline window")
        print("  /xpt runs - Open the Dungeons & Raids tab")
        print("  /xpt summary - Open the Summary tab")
        print("  /xpt bar (or live / mini) - Toggle the draggable Live Timeline Bar")
        print("  /xpt minimap - Toggle the minimap icon")
        print("  /xpt export - Open the CSV/JSON data export window")
        print("  /xpt reset - Clear all saved timeline history")
    elseif msg == "runs" then
        if ns.ShowMainFrame then ns.ShowMainFrame("runs") end
    elseif msg == "summary" then
        if ns.ShowMainFrame then ns.ShowMainFrame("summary") end
    elseif msg == "mini" or msg == "bar" or msg == "live" then
        if ns.ToggleMiniBar then ns.ToggleMiniBar() end
    elseif msg == "minimal" then
        if ns.ToggleLiveBarMinimal then ns.ToggleLiveBarMinimal() end
    elseif msg == "blizz" or msg == "blizzard" then
        if ns.ToggleLiveBarBlizzardStyle then ns.ToggleLiveBarBlizzardStyle() end
    elseif msg == "minimap" then
        if ns.ToggleMinimapButton then ns.ToggleMinimapButton() end
    elseif msg == "export" then
        if ns.ShowExportFrame then ns.ShowExportFrame("events_csv") end
    elseif msg == "reset" then
        if ns.ClearAllData then
            ns.ClearAllData()
            ns.Print("All XP timeline data cleared.")
        end
    else
        if ns.ToggleMainFrame then ns.ToggleMainFrame() end
    end
end
