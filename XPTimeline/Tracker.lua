local _, ns = ...

local pendingQuestXP = 0
local pendingQuestExpire = 0
local lastMobHint = nil
local lastMobHintExpire = 0
local lastQuestDialogTitle = nil
local lastQuestDialogID = nil
local zoneCheckToken = 0
local sessionStartTime = time()
local sessionXP = 0
local activeSession = nil

local function Now()
    return time()
end

local function NextEventId()
    local id = ns.db.counters.nextEventId or 1
    ns.db.counters.nextEventId = id + 1
    return id
end

local function NextRunId()
    local id = ns.db.counters.nextRunId or 1
    ns.db.counters.nextRunId = id + 1
    return id
end

local function TrimEventsIfNeeded()
    local maxEvents = (ns.db.settings and ns.db.settings.maxEvents) or 0
    if maxEvents <= 0 then return end -- unlimited local logging
    local events = ns.db.events
    if #events > maxEvents then
        local removeCount = #events - maxEvents
        for i = 1, removeCount do
            table.remove(events, 1)
        end
    end
end

function ns.GetLastEvent()
    if not ns.db or not ns.db.events or #ns.db.events == 0 then return nil end
    return ns.db.events[#ns.db.events]
end

local function GetContextMetadata()
    local subzone = GetSubZoneText and ns.SafeString(GetSubZoneText(), "") or ""
    local mapID = nil
    if C_Map and C_Map.GetBestMapForUnit then
        mapID = ns.SafeNumber(C_Map.GetBestMapForUnit("player"), nil)
    end
    local groupSize = GetNumGroupMembers and ns.SafeNumber(GetNumGroupMembers(), 0) or 0
    if groupSize <= 0 then groupSize = 1 end
    local rested = ns.SafeNumber(GetXPExhaustion and GetXPExhaustion(), 0) or 0
    return subzone, mapID, groupSize, rested
end

function ns.GetActiveRun()
    local runId = ns.db and ns.db.activeRunId
    if not runId then return nil end
    for i = #ns.db.runs, 1, -1 do
        local r = ns.db.runs[i]
        if r.id == runId then
            return r
        end
    end
    return nil
end

function ns.GetRunById(runId)
    if not runId or not ns.db then return nil end
    for i = #ns.db.runs, 1, -1 do
        local r = ns.db.runs[i]
        if r.id == runId then
            return r
        end
    end
    return nil
end

function ns.GetSessionStats()
    return {
        startTime = sessionStartTime,
        elapsed = math.max(0, Now() - sessionStartTime),
        xp = sessionXP,
    }
end

function ns.GetTimeToLevel()
    local elapsed = math.max(0, Now() - sessionStartTime)
    local currentXP = ns.SafeNumber(UnitXP and UnitXP("player"), 0) or 0
    local maxXP = ns.SafeNumber(UnitXPMax and UnitXPMax("player"), 1) or 1
    if maxXP <= 0 then maxXP = 1 end
    local remaining = math.max(0, maxXP - currentXP)
    if remaining <= 0 then return 0, "Max" end
    if sessionXP <= 0 or elapsed < 10 then
        return nil, "Next Big Bang"
    end
    local xpPerSec = sessionXP / elapsed
    if xpPerSec <= 0 then return nil, "Next Big Bang" end
    local xpPerHour = xpPerSec * 3600
    if xpPerHour < 1000 then
        return nil, "Next Big Bang"
    end
    local ttl = remaining / xpPerSec
    return ttl, ns.FormatDuration(ttl)
end

function ns.GetCompletedQuestsXP()
    local totalXP = 0
    local quests = {}

    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local num = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, num do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID then
                local qid = info.questID
                local isComplete = false
                if C_QuestLog.IsComplete then
                    isComplete = C_QuestLog.IsComplete(qid) and true or false
                elseif info.isComplete then
                    isComplete = true
                end
                if isComplete then
                    local rewardXP = 0
                    if GetQuestLogRewardXP then
                        rewardXP = ns.SafeNumber(GetQuestLogRewardXP(qid), 0) or 0
                    end
                    if rewardXP > 0 then
                        totalXP = totalXP + rewardXP
                        table.insert(quests, {
                            questID = qid,
                            title = ns.SafeString(info.title, "Quest #" .. tostring(qid)),
                            xp = rewardXP,
                        })
                    end
                end
            end
        end
    end

    return totalXP, quests
end

local function GetPlayerSnapshot()
    local level = ns.SafeNumber(UnitLevel and UnitLevel("player"), 1) or 1
    local xp = ns.SafeNumber(UnitXP and UnitXP("player"), 0) or 0
    local maxXP = ns.SafeNumber(UnitXPMax and UnitXPMax("player"), 1) or 1
    if maxXP <= 0 then maxXP = 1 end
    local rested = ns.SafeNumber(GetXPExhaustion and GetXPExhaustion(), 0) or 0
    return level, xp, maxXP, rested
end

local function AppendEvent(ev)
    ev.id = NextEventId()
    ev.ts = ev.ts or Now()
    ev.isoTime = ev.isoTime or date("!%Y-%m-%dT%H:%M:%SZ", ev.ts)
    ev.zone = ev.zone or ns.GetCurrentZoneLabel()
    local subzone, mapID, groupSize, rested = GetContextMetadata()
    if ev.subzone == nil then ev.subzone = subzone end
    if ev.mapID == nil then ev.mapID = mapID end
    if ev.groupSize == nil then ev.groupSize = groupSize end
    if ev.rested == nil then ev.rested = rested end
    if ev.runId == nil then
        local active = ns.GetActiveRun()
        if active then
            ev.runId = active.id
            ev.instanceType = active.instanceType
            ev.instanceName = active.name
        end
    end
    table.insert(ns.db.events, ev)
    TrimEventsIfNeeded()
    if XPTimelineAccountDB then
        XPTimelineAccountDB.lastUpdated = ev.ts
    end
    return ev
end

local function CreditActiveRun(amount, category)
    if amount <= 0 then return end
    local run = ns.GetActiveRun()
    if not run then return end
    run.totalXP = (run.totalXP or 0) + amount
    if category == "quest" then
        run.questXP = (run.questXP or 0) + amount
    elseif category == "kill" then
        run.killXP = (run.killXP or 0) + amount
    else
        run.otherXP = (run.otherXP or 0) + amount
    end
end

local function RecordXP(amount, kind, extra)
    amount = math.floor((tonumber(amount) or 0) + 0.5)
    if amount <= 0 then return end

    local level, xp, maxXP = GetPlayerSnapshot()
    sessionXP = sessionXP + amount
    if activeSession then
        activeSession.totalXP = (activeSession.totalXP or 0) + amount
        activeSession.endLevel = level
        activeSession.lastUpdate = Now()
        if kind == "quest" then
            activeSession.questXP = (activeSession.questXP or 0) + amount
        elseif kind == "kill" then
            activeSession.killXP = (activeSession.killXP or 0) + amount
        else
            activeSession.otherXP = (activeSession.otherXP or 0) + amount
        end
    end

    local active = ns.GetActiveRun()
    local ev = {
        kind = kind, -- "quest", "kill", "other"
        xp = amount,
        level = level,
        xpAfter = xp,
        maxXP = maxXP,
        pctOfLevel = (amount / maxXP) * 100,
        zone = active and active.name or ns.GetCurrentZoneLabel(),
        runId = active and active.id or nil,
        instanceType = active and active.instanceType or "world",
        instanceName = active and active.name or nil,
    }

    if extra then
        for k, v in pairs(extra) do
            ev[k] = v
        end
    end

    AppendEvent(ev)
    CreditActiveRun(amount, kind)
    ns.FireUpdate("xp")
end

local function StartRun(name, instanceType, difficultyName)
    local counts = ns.db.counters.instanceCounts
    counts[name] = (counts[name] or 0) + 1
    local runNumber = counts[name]

    local level, xp, maxXP = GetPlayerSnapshot()
    local now = Now()

    local run = {
        id = NextRunId(),
        name = name,
        runNumber = runNumber,
        instanceType = instanceType, -- "party" or "raid"
        difficulty = difficultyName or "",
        startTime = now,
        endTime = nil,
        status = "active",
        startLevel = level,
        startXP = xp,
        startMaxXP = maxXP,
        endLevel = level,
        endXP = xp,
        totalXP = 0,
        questXP = 0,
        killXP = 0,
        otherXP = 0,
        bosses = {},
        tempOutside = false,
    }

    table.insert(ns.db.runs, run)
    ns.db.activeRunId = run.id

    AppendEvent({
        kind = "instance_enter",
        ts = now,
        xp = 0,
        level = level,
        xpAfter = xp,
        maxXP = maxXP,
        zone = name,
        runId = run.id,
        runNumber = runNumber,
        instanceType = instanceType,
        instanceName = name,
        difficulty = difficultyName or "",
    })

    local label = (instanceType == "raid") and "Raid" or "Dungeon"
    ns.Print(string.format("Entered %s: %s (Run #%d)", label, name, runNumber))
    ns.FireUpdate("run_start")
    return run
end

local function EndActiveRun()
    local run = ns.GetActiveRun()
    if not run then return end

    local level, xp, maxXP = GetPlayerSnapshot()
    local now = Now()

    run.endTime = now
    run.endLevel = level
    run.endXP = xp
    run.status = "completed"
    run.tempOutside = false
    ns.db.activeRunId = nil

    AppendEvent({
        kind = "instance_exit",
        ts = now,
        xp = run.totalXP or 0,
        questXP = run.questXP or 0,
        killXP = run.killXP or 0,
        otherXP = run.otherXP or 0,
        duration = math.max(0, now - (run.startTime or now)),
        level = level,
        xpAfter = xp,
        maxXP = maxXP,
        zone = run.name,
        runId = run.id,
        runNumber = run.runNumber,
        instanceType = run.instanceType,
        instanceName = run.name,
        difficulty = run.difficulty,
        bossCount = run.bosses and #run.bosses or 0,
    })

    local label = (run.instanceType == "raid") and "Raid" or "Dungeon"
    ns.Print(string.format(
        "Finished %s: %s #%d — %s XP in %s (%s quests, %s mobs/other)",
        label,
        run.name,
        run.runNumber or 1,
        ns.FormatNumber(run.totalXP or 0),
        ns.FormatDuration(now - (run.startTime or now)),
        ns.FormatNumber(run.questXP or 0),
        ns.FormatNumber((run.killXP or 0) + (run.otherXP or 0))
    ))
    ns.FireUpdate("run_end")
end

local function EvaluateInstanceState()
    if not IsInInstance or not GetInstanceInfo then return end

    local inInstance, instanceType = IsInInstance()
    local name, instType, _, difficultyName = GetInstanceInfo()
    local effectiveType = ns.SafeString(instType or instanceType, "none")
    name = ns.SafeString(name, "")
    difficultyName = ns.SafeString(difficultyName, "")

    local isTrackedInstance = inInstance and (effectiveType == "party" or effectiveType == "raid") and name ~= ""
    local active = ns.GetActiveRun()

    if isTrackedInstance then
        if active then
            if active.name == name and active.instanceType == effectiveType then
                -- Resuming same run (e.g. after corpse run or /reload)
                active.tempOutside = false
                if difficultyName ~= "" and (not active.difficulty or active.difficulty == "") then
                    active.difficulty = difficultyName
                end
                return
            else
                -- Switched straight from one dungeon/raid to another
                EndActiveRun()
            end
        end
        StartRun(name, effectiveType, difficultyName)
    else
        if active then
            local isDead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
            if isDead then
                active.tempOutside = true
            else
                EndActiveRun()
            end
        end
    end
end

local function ScheduleInstanceCheck(delay)
    zoneCheckToken = zoneCheckToken + 1
    local myToken = zoneCheckToken
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or 0.5, function()
            if myToken == zoneCheckToken then
                EvaluateInstanceState()
            end
        end)
    else
        EvaluateInstanceState()
    end
end

local function ParseCombatXPMsg(msg)
    msg = ns.SafeString(msg, nil)
    if not msg or msg == "" then return nil end

    -- Common English patterns:
    -- "Defias Bandit dies, you gain 85 experience."
    -- "Defias Bandit dies, you gain 170 experience. (+85 exp Rested bonus)"
    -- "You gain 150 experience."
    local mob = msg:match("^(.+) dies, you gain %d+")
    if not mob then
        mob = msg:match("^You discover (.+): %d+")
        if mob then
            return { kind = "other", sourceName = "Discovery: " .. mob }
        end
    end
    if mob then
        return { kind = "kill", sourceName = mob }
    end
    return nil
end

local function SyncPlayerXPState()
    local level, xp, maxXP, rested = GetPlayerSnapshot()
    local state = ns.db.state
    state.lastLevel = level
    state.lastXP = xp
    state.lastMaxXP = maxXP
    state.lastRested = rested
    return level, xp, maxXP
end

local function ProcessXPDelta()
    local state = ns.db.state
    local prevLevel = state.lastLevel
    local prevXP = state.lastXP
    local prevMaxXP = state.lastMaxXP

    local newLevel, newXP, newMaxXP = GetPlayerSnapshot()

    -- First snapshot initialization
    if prevLevel == nil or prevXP == nil or prevMaxXP == nil then
        SyncPlayerXPState()
        return
    end

    local delta = 0
    if newLevel > prevLevel then
        -- Account for overflow XP across level-up
        delta = math.max(0, (prevMaxXP - prevXP)) + newXP
    elseif newLevel == prevLevel then
        delta = newXP - prevXP
    else
        delta = 0
    end

    -- Save new snapshot immediately
    SyncPlayerXPState()

    if delta <= 0 then
        return
    end

    -- Subtract any XP already recorded by a recent QUEST_TURNED_IN event
    local nowGt = GetTime and GetTime() or 0
    if pendingQuestXP > 0 and nowGt <= pendingQuestExpire then
        if delta <= pendingQuestXP then
            pendingQuestXP = pendingQuestXP - delta
            if pendingQuestXP <= 0 then
                pendingQuestExpire = 0
            end
            return
        else
            delta = delta - pendingQuestXP
            pendingQuestXP = 0
            pendingQuestExpire = 0
        end
    else
        pendingQuestXP = 0
        pendingQuestExpire = 0
    end

    if delta <= 0 then
        return
    end

    -- Enrich with optional mob/discovery name hint
    local kind = "kill"
    local extra = nil
    if lastMobHint and nowGt <= lastMobHintExpire then
        kind = lastMobHint.kind or "kill"
        extra = { sourceName = lastMobHint.sourceName }
        lastMobHint = nil
        lastMobHintExpire = 0
    end

    RecordXP(delta, kind, extra)
end

function ns.InitTracker()
    sessionStartTime = Now()
    sessionXP = 0
    ns.CacheQuestLogTitles()
    local level = SyncPlayerXPState()
    local sessId = ns.db.counters.nextSessionId or 1
    ns.db.counters.nextSessionId = sessId + 1
    activeSession = {
        id = sessId,
        startTime = sessionStartTime,
        endTime = nil,
        startLevel = level,
        endLevel = level,
        totalXP = 0,
        questXP = 0,
        killXP = 0,
        otherXP = 0,
        zone = ns.GetCurrentZoneLabel(),
    }
    ns.db.sessions = ns.db.sessions or {}
    table.insert(ns.db.sessions, activeSession)
end

function ns.HandleEvent(event, ...)
    if event == "PLAYER_LOGIN" then
        ns.CacheQuestLogTitles()
        SyncPlayerXPState()
        ScheduleInstanceCheck(0.8)
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin, isReloadingUI = ...
        if isInitialLogin or isReloadingUI then
            SyncPlayerXPState()
            ns.CacheQuestLogTitles()
        else
            ProcessXPDelta()
        end
        ScheduleInstanceCheck(0.6)
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        ScheduleInstanceCheck(0.4)
    elseif event == "PLAYER_LOGOUT" then
        SyncPlayerXPState()
        if activeSession then
            local level = GetPlayerSnapshot()
            activeSession.endTime = Now()
            activeSession.endLevel = level
            activeSession.duration = math.max(0, activeSession.endTime - (activeSession.startTime or activeSession.endTime))
        end
        if XPTimelineAccountDB then
            XPTimelineAccountDB.lastUpdated = Now()
        end
    elseif event == "QUEST_LOG_UPDATE" then
        ns.CacheQuestLogTitles()
    elseif event == "QUEST_ACCEPTED" then
        local arg1, arg2 = ...
        local questID = ns.SafeNumber(arg2, nil) or ns.SafeNumber(arg1, nil)
        if questID then
            ns.GetQuestTitle(questID)
        end
    elseif event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
        local title = GetTitleText and ns.SafeString(GetTitleText(), nil) or nil
        local qid = GetQuestID and ns.SafeNumber(GetQuestID(), nil) or nil
        if title and title ~= "" then
            lastQuestDialogTitle = title
            lastQuestDialogID = qid
            if qid then
                ns.db.questCache[qid] = title
            end
        end
    elseif event == "QUEST_TURNED_IN" then
        local questID, xpReward, moneyReward = ...
        questID = ns.SafeNumber(questID, nil)
        xpReward = ns.SafeNumber(xpReward, 0) or 0
        moneyReward = ns.SafeNumber(moneyReward, 0) or 0

        local title = questID and ns.GetQuestTitle(questID) or nil
        if (not title or title == "") and lastQuestDialogTitle then
            if not lastQuestDialogID or not questID or lastQuestDialogID == questID then
                title = lastQuestDialogTitle
            end
        end
        if not title or title == "" then
            title = questID and ("Quest #" .. tostring(questID)) or "Quest Turn-In"
        end
        lastQuestDialogTitle = nil
        lastQuestDialogID = nil

        if xpReward > 0 then
            pendingQuestXP = pendingQuestXP + xpReward
            pendingQuestExpire = (GetTime and GetTime() or 0) + 2.5

            RecordXP(xpReward, "quest", {
                questID = questID,
                questTitle = title,
                moneyReward = moneyReward,
            })
        else
            -- Still log zero-XP quest turn-in in the timeline for completeness if desired
            local level, xp, maxXP = GetPlayerSnapshot()
            local active = ns.GetActiveRun()
            AppendEvent({
                kind = "quest",
                xp = 0,
                level = level,
                xpAfter = xp,
                maxXP = maxXP,
                pctOfLevel = 0,
                questID = questID,
                questTitle = title,
                moneyReward = moneyReward,
                zone = active and active.name or ns.GetCurrentZoneLabel(),
                runId = active and active.id or nil,
                instanceType = active and active.instanceType or "world",
                instanceName = active and active.name or nil,
            })
            ns.FireUpdate("xp")
        end
    elseif event == "PLAYER_LEVEL_UP" then
        local newLevel = ns.SafeNumber((...), nil)
        ProcessXPDelta()
        local level, xp, maxXP = GetPlayerSnapshot()
        newLevel = newLevel or level
        local active = ns.GetActiveRun()
        AppendEvent({
            kind = "levelup",
            xp = 0,
            newLevel = newLevel,
            level = newLevel,
            xpAfter = xp,
            maxXP = maxXP,
            zone = active and active.name or ns.GetCurrentZoneLabel(),
            runId = active and active.id or nil,
            instanceType = active and active.instanceType or "world",
            instanceName = active and active.name or nil,
        })
        ns.FireUpdate("levelup")
    elseif event == "PLAYER_XP_UPDATE" then
        local unit = ...
        if unit and unit ~= "player" then return end
        ProcessXPDelta()
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        local msg = ...
        local parsed = ParseCombatXPMsg(msg)
        if parsed then
            lastMobHint = parsed
            lastMobHintExpire = (GetTime and GetTime() or 0) + 1.5
        end
    elseif event == "ENCOUNTER_END" then
        local _, encounterName, _, _, success = ...
        success = ns.SafeNumber(success, 0)
        encounterName = ns.SafeString(encounterName, nil)
        if success == 1 and encounterName and encounterName ~= "" then
            local run = ns.GetActiveRun()
            if run then
                run.bosses = run.bosses or {}
                table.insert(run.bosses, {
                    name = encounterName,
                    ts = Now(),
                })
                local level, xp, maxXP = GetPlayerSnapshot()
                AppendEvent({
                    kind = "boss",
                    xp = 0,
                    bossName = encounterName,
                    level = level,
                    xpAfter = xp,
                    maxXP = maxXP,
                    zone = run.name,
                    runId = run.id,
                    instanceType = run.instanceType,
                    instanceName = run.name,
                })
                ns.FireUpdate("boss")
            end
        end
    end
end

function ns.DeleteRun(runId)
    if not ns.db then return end
    for i = #ns.db.runs, 1, -1 do
        if ns.db.runs[i].id == runId then
            if ns.db.activeRunId == runId then
                ns.db.activeRunId = nil
            end
            table.remove(ns.db.runs, i)
            break
        end
    end
    for i = #ns.db.events, 1, -1 do
        if ns.db.events[i].runId == runId then
            table.remove(ns.db.events, i)
        end
    end
    ns.FireUpdate("delete_run")
end

function ns.DeleteBackup(backupId)
    if not ns.db or not ns.db.backups then return end
    for i = #ns.db.backups, 1, -1 do
        if ns.db.backups[i].id == backupId then
            table.remove(ns.db.backups, i)
            break
        end
    end
    ns.FireUpdate("backup_delete")
end

function ns.ClearAllData()
    if not ns.db then return end

    -- Automatically create a read-only backup before wiping live data (if there is anything to back up)
    local evCount = #(ns.db.events or {})
    local runCount = #(ns.db.runs or {})
    if evCount > 0 or runCount > 0 then
        local totalXP = 0
        for _, ev in ipairs(ns.db.events or {}) do
            if ev.kind == "quest" or ev.kind == "kill" or ev.kind == "other" then
                totalXP = totalXP + (ev.xp or 0)
            end
        end
        ns.db.backups = ns.db.backups or {}
        local nextBackupId = (#ns.db.backups > 0 and ((ns.db.backups[#ns.db.backups].id or 0) + 1)) or 1
        local now = Now()
        table.insert(ns.db.backups, {
            id = nextBackupId,
            createdAt = now,
            charKey = ns.charKey or "Unknown",
            label = string.format("%s — %s", ns.charKey or "Unknown", date("%Y-%m-%d %H:%M", now)),
            eventCount = evCount,
            runCount = runCount,
            totalXP = totalXP,
            events = ns.DeepCopy(ns.db.events),
            runs = ns.DeepCopy(ns.db.runs),
            sessions = ns.DeepCopy(ns.db.sessions or {}),
        })
        ns.Print(string.format("Saved backup #%d (%d events, %d runs) before resetting.", nextBackupId, evCount, runCount))
    end

    wipe(ns.db.events)
    wipe(ns.db.runs)
    if ns.db.sessions then wipe(ns.db.sessions) end
    wipe(ns.db.counters.instanceCounts)
    ns.db.counters.nextEventId = 1
    ns.db.counters.nextRunId = 1
    ns.db.counters.nextSessionId = 1
    ns.db.activeRunId = nil
    sessionXP = 0
    sessionStartTime = Now()
    local level = SyncPlayerXPState()
    activeSession = {
        id = 1,
        startTime = sessionStartTime,
        endTime = nil,
        startLevel = level,
        endLevel = level,
        totalXP = 0,
        questXP = 0,
        killXP = 0,
        otherXP = 0,
        zone = ns.GetCurrentZoneLabel(),
    }
    ns.db.sessions = ns.db.sessions or {}
    table.insert(ns.db.sessions, activeSession)
    ns.db.counters.nextSessionId = 2
    -- If currently inside a dungeon/raid, keep tracking fresh
    ScheduleInstanceCheck(0.2)
    ns.FireUpdate("clear")
end

function ns.ComputeTotals()
    local totals = {
        allXP = 0,
        questXP = 0,
        killXP = 0,
        otherXP = 0,
        dungeonXP = 0,
        raidXP = 0,
        worldXP = 0,
        questCount = 0,
        dungeonRuns = 0,
        raidRuns = 0,
        byInstance = {}, -- [name] = { name, instanceType, runs, totalXP, questXP, otherXP, totalDuration }
    }

    for _, ev in ipairs(ns.db.events) do
        if ev.kind == "quest" then
            totals.allXP = totals.allXP + (ev.xp or 0)
            totals.questXP = totals.questXP + (ev.xp or 0)
            totals.questCount = totals.questCount + 1
            if ev.instanceType == "party" then
                totals.dungeonXP = totals.dungeonXP + (ev.xp or 0)
            elseif ev.instanceType == "raid" then
                totals.raidXP = totals.raidXP + (ev.xp or 0)
            else
                totals.worldXP = totals.worldXP + (ev.xp or 0)
            end
        elseif ev.kind == "kill" then
            totals.allXP = totals.allXP + (ev.xp or 0)
            totals.killXP = totals.killXP + (ev.xp or 0)
            if ev.instanceType == "party" then
                totals.dungeonXP = totals.dungeonXP + (ev.xp or 0)
            elseif ev.instanceType == "raid" then
                totals.raidXP = totals.raidXP + (ev.xp or 0)
            else
                totals.worldXP = totals.worldXP + (ev.xp or 0)
            end
        elseif ev.kind == "other" then
            totals.allXP = totals.allXP + (ev.xp or 0)
            totals.otherXP = totals.otherXP + (ev.xp or 0)
            if ev.instanceType == "party" then
                totals.dungeonXP = totals.dungeonXP + (ev.xp or 0)
            elseif ev.instanceType == "raid" then
                totals.raidXP = totals.raidXP + (ev.xp or 0)
            else
                totals.worldXP = totals.worldXP + (ev.xp or 0)
            end
        end
    end

    local now = Now()
    for _, run in ipairs(ns.db.runs) do
        if run.instanceType == "raid" then
            totals.raidRuns = totals.raidRuns + 1
        else
            totals.dungeonRuns = totals.dungeonRuns + 1
        end
        local key = (run.instanceType or "party") .. ":" .. (run.name or "Unknown")
        local entry = totals.byInstance[key]
        if not entry then
            entry = {
                name = run.name or "Unknown",
                instanceType = run.instanceType or "party",
                runs = 0,
                totalXP = 0,
                questXP = 0,
                otherXP = 0,
                totalDuration = 0,
            }
            totals.byInstance[key] = entry
        end
        entry.runs = entry.runs + 1
        entry.totalXP = entry.totalXP + (run.totalXP or 0)
        entry.questXP = entry.questXP + (run.questXP or 0)
        entry.otherXP = entry.otherXP + (run.killXP or 0) + (run.otherXP or 0)
        local endT = run.endTime or now
        entry.totalDuration = entry.totalDuration + math.max(0, endT - (run.startTime or endT))
    end

    return totals
end
