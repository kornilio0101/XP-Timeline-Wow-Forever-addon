local _, ns = ...

local C = ns.COLORS
local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

local mainFrame
local miniBar
local minimapButton
local exportFrame
local sessionModal
local currentTab = "timeline"
local timelineFilter = "all"     -- "all", "quest", "dungeon", "raid", "world"
local runsFilter = "all"         -- "all", "party", "raid"
local scopedRunId = nil          -- when non-nil, Timeline filters to a specific run
local scopedEventIds = nil       -- when non-nil, Timeline filters to clicked bar session events
local scopedEventLabel = nil     -- display label for clicked bar session filter
local selectedBackupId = nil     -- read-only backup currently inspected in Old Data tab
local selectedBackupLevel = nil  -- selected level button inside Old Data tab
local selectedBackupSegIds = nil -- clicked segment filter inside Old Data tab
local selectedCharKey = nil      -- character filter in All Characters tab
local selectedCharLevel = nil    -- selected level button inside All Characters tab
local selectedCharSegIds = nil   -- clicked segment filter inside All Characters tab

local timelineRows = {}
local runCards = {}
local summaryRows = {}
local backupRows = {}
local backupDetailRows = {}
local backupLevelBtns = {}
local backupPreviewSegs = {}
local charRows = {}
local charDetailRows = {}
local charLevelBtns = {}
local charPreviewSegs = {}
local chartBars = {}
local chartBands = {}
local liveChartBars = {}
local liveChartBands = {}

local function ApplyBackdrop(frame, bg, border)
    if not frame.SetBackdrop then return end
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    local b = bg or C.bg
    local e = border or C.border
    frame:SetBackdropColor(b[1], b[2], b[3], b[4])
    frame:SetBackdropBorderColor(e[1], e[2], e[3], e[4])
end

local function CreateStyledButton(parent, label, width, height, onClick)
    local btn = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    btn:SetSize(width, height)
    ApplyBackdrop(btn, C.panelAlt, C.border)

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetText(label)
    fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
    btn.label = fs

    btn:SetScript("OnEnter", function(self)
        if not self.active then
            self:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 0.9)
            self:SetBackdropColor(0.18, 0.20, 0.26, 0.98)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if self.active then
            self:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
            self:SetBackdropColor(0.06, 0.24, 0.23, 0.98)
        else
            self:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], C.border[4])
            self:SetBackdropColor(C.panelAlt[1], C.panelAlt[2], C.panelAlt[3], C.panelAlt[4])
        end
    end)
    if onClick then
        btn:SetScript("OnClick", onClick)
    end

    function btn:SetActive(active)
        self.active = active
        if active then
            self:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
            self:SetBackdropColor(0.06, 0.24, 0.23, 0.98)
            self.label:SetTextColor(1, 1, 1, 1)
        else
            self:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], C.border[4])
            self:SetBackdropColor(C.panelAlt[1], C.panelAlt[2], C.panelAlt[3], C.panelAlt[4])
            self.label:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
        end
    end

    return btn
end

local function AttachTooltip(btn, title, body)
    btn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(title, 1, 1, 1)
        if body and body ~= "" then
            GameTooltip:AddLine(body, C.muted[1], C.muted[2], C.muted[3], true)
        end
        GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function CreateLabel(parent, font, text, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
    if text then fs:SetText(text) end
    local col = color or C.text
    fs:SetTextColor(col[1], col[2], col[3], col[4] or 1)
    return fs
end

-- Session Analyzer Modal: click any grouped kill session (or segment) to inspect mob breakdown & individual kills
local function BuildSessionModal()
    local f = CreateFrame("Frame", "XPTimelineSessionModal", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(560, 440)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(420, 300, 1000, 800)
    elseif f.SetMinResize then
        f:SetMinResize(420, 300)
    end
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    ApplyBackdrop(f, C.bg, C.border)
    f:Hide()
    tinsert(UISpecialFrames, "XPTimelineSessionModal")

    local topStrip = f:CreateTexture(nil, "ARTWORK")
    topStrip:SetPoint("TOPLEFT", 1, -1)
    topStrip:SetPoint("TOPRIGHT", -1, -1)
    topStrip:SetHeight(2)
    topStrip:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)

    f.title = CreateLabel(f, "GameFontNormalLarge", "Session Analysis", C.text)
    f.title:SetPoint("TOPLEFT", 12, -10)

    local closeBtn = CreateStyledButton(f, "X", 24, 22, function() f:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -9)

    f.meta = CreateLabel(f, "GameFontDisableSmall", "", C.muted)
    f.meta:SetPoint("TOPLEFT", 12, -34)
    f.meta:SetPoint("TOPRIGHT", -12, -34)
    f.meta:SetJustifyH("LEFT")

    f.summaryLine = CreateLabel(f, "GameFontHighlightSmall", "", C.accent)
    f.summaryLine:SetPoint("TOPLEFT", 12, -52)
    f.summaryLine:SetPoint("TOPRIGHT", -12, -52)
    f.summaryLine:SetJustifyH("LEFT")

    local mobHeader = CreateLabel(f, "GameFontHighlightSmall", "MOB / SOURCE BREAKDOWN", C.text)
    mobHeader:SetPoint("TOPLEFT", 12, -76)

    local mobBg = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    mobBg:SetPoint("TOPLEFT", 12, -94)
    mobBg:SetPoint("TOPRIGHT", -12, -94)
    mobBg:SetHeight(140)
    ApplyBackdrop(mobBg, { 0.05, 0.06, 0.08, 0.96 }, C.border)

    local mobSf = CreateFrame("ScrollFrame", nil, mobBg, "UIPanelScrollFrameTemplate")
    mobSf:SetPoint("TOPLEFT", 6, -6)
    mobSf:SetPoint("BOTTOMRIGHT", -26, 6)
    local mobSc = CreateFrame("Frame", nil, mobSf)
    mobSf:SetScrollChild(mobSc)
    f.mobSf = mobSf
    f.mobSc = mobSc
    f.mobRows = {}

    local logHeader = CreateLabel(f, "GameFontHighlightSmall", "INDIVIDUAL EVENTS IN SESSION", C.text)
    logHeader:SetPoint("TOPLEFT", 12, -244)

    local logBg = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    logBg:SetPoint("TOPLEFT", 12, -262)
    logBg:SetPoint("BOTTOMRIGHT", -12, 12)
    ApplyBackdrop(logBg, { 0.05, 0.06, 0.08, 0.96 }, C.border)

    local logSf = CreateFrame("ScrollFrame", nil, logBg, "UIPanelScrollFrameTemplate")
    logSf:SetPoint("TOPLEFT", 6, -6)
    logSf:SetPoint("BOTTOMRIGHT", -26, 6)
    local logSc = CreateFrame("Frame", nil, logSf)
    logSf:SetScrollChild(logSc)
    f.logSf = logSf
    f.logSc = logSc
    f.logRows = {}

    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        if f._lastTitle and f._lastEvents then
            ns.ShowSessionAnalysis(f._lastTitle, f._lastEvents)
        end
    end)

    f:SetScript("OnSizeChanged", function()
        if not f:IsShown() then return end
        local mw = math.max(200, f.mobSf:GetWidth() - 6)
        local lw = math.max(200, f.logSf:GetWidth() - 6)
        f.mobSc:SetWidth(mw)
        f.logSc:SetWidth(lw)
        for _, r in ipairs(f.mobRows) do
            if r:IsShown() then
                r:SetWidth(mw)
                if r.share then
                    r.bar:SetWidth(math.max(2, math.floor(mw * r.share)))
                end
            end
        end
        for _, r in ipairs(f.logRows) do
            if r:IsShown() then
                r:SetWidth(lw)
            end
        end
    end)

    return f
end

function ns.ShowSessionAnalysis(titleText, rawEvents)
    if not rawEvents or #rawEvents == 0 then return end
    if not sessionModal then
        sessionModal = BuildSessionModal()
    end
    local f = sessionModal
    f._lastTitle = titleText
    f._lastEvents = rawEvents

    local totalXP = 0
    local minTs, maxTs = nil, nil
    local zones = {}
    local zoneList = {}
    local byMob = {}
    local minLvl, maxLvl = nil, nil
    local restedCount = 0

    for _, ev in ipairs(rawEvents) do
        local xp = ev.xp or 0
        totalXP = totalXP + xp
        if ev.ts then
            if not minTs or ev.ts < minTs then minTs = ev.ts end
            if not maxTs or ev.ts > maxTs then maxTs = ev.ts end
        end
        if ev.level then
            if not minLvl or ev.level < minLvl then minLvl = ev.level end
            if not maxLvl or ev.level > maxLvl then maxLvl = ev.level end
        end
        if ev.zone and ev.zone ~= "" and not zones[ev.zone] then
            zones[ev.zone] = true
            table.insert(zoneList, ev.zone)
        end
        if (ev.rested or 0) > 0 then
            restedCount = restedCount + 1
        end
        local name = ev.questTitle or ev.sourceName or ev.bossName or (ev.kind == "kill" and "Unknown Mob" or (ev.kind or "XP Gain"))
        local entry = byMob[name]
        if not entry then
            entry = { name = name, count = 0, xp = 0 }
            byMob[name] = entry
        end
        entry.count = entry.count + 1
        entry.xp = entry.xp + xp
    end

    local dur = (minTs and maxTs) and math.max(0, maxTs - minTs) or 0
    local lvlStr = (minLvl == maxLvl) and ("Lv " .. tostring(minLvl or "?")) or string.format("Lv %s -> %s", tostring(minLvl or "?"), tostring(maxLvl or "?"))
    local maxXP = ns.SafeNumber(UnitXPMax and UnitXPMax("player"), 1) or 1
    if maxXP <= 0 then maxXP = 1 end

    f.title:SetText(titleText or string.format("%d× Event Session", #rawEvents))
    f.meta:SetText(string.format(
        "%s – %s (%s)  •  %s  •  %s",
        ns.FormatTimestamp(minTs),
        ns.FormatTimestamp(maxTs),
        ns.FormatDuration(dur),
        lvlStr,
        table.concat(zoneList, ", ")
    ))
    f.summaryLine:SetText(string.format(
        "Total: +%s XP  (%.2f%% of current Lv)  •  %d kills/events  •  %s  •  Rested ticks: %d",
        ns.FormatNumber(totalXP),
        (totalXP / maxXP) * 100,
        #rawEvents,
        ns.FormatXPPerHour(totalXP, dur),
        restedCount
    ))

    -- Populate mob breakdown rows
    for _, r in ipairs(f.mobRows) do r:Hide() end
    local mobList = {}
    for _, entry in pairs(byMob) do
        table.insert(mobList, entry)
    end
    table.sort(mobList, function(a, b)
        if a.xp ~= b.xp then return a.xp > b.xp end
        return a.count > b.count
    end)

    local mw = math.max(200, f.mobSf:GetWidth() - 6)
    local my = 0
    for i, entry in ipairs(mobList) do
        local row = f.mobRows[i]
        if not row then
            row = CreateFrame("Frame", nil, f.mobSc, BACKDROP_TEMPLATE)
            row:SetHeight(24)
            ApplyBackdrop(row, C.panel, { 0.16, 0.18, 0.24, 0.6 })

            row.bar = row:CreateTexture(nil, "BACKGROUND")
            row.bar:SetPoint("TOPLEFT", 1, -1)
            row.bar:SetPoint("BOTTOMLEFT", 1, 1)
            row.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.18)

            row.name = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
            row.name:SetPoint("LEFT", 8, 0)
            row.name:SetWidth(235)
            row.name:SetJustifyH("LEFT")
            if row.name.SetWordWrap then row.name:SetWordWrap(false) end

            row.count = CreateLabel(row, "GameFontNormalSmall", "", C.muted)
            row.count:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
            row.count:SetWidth(52)

            row.avg = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
            row.avg:SetPoint("LEFT", row.count, "RIGHT", 6, 0)
            row.avg:SetWidth(86)

            row.xp = CreateLabel(row, "GameFontNormalSmall", "", C.accent)
            row.xp:SetPoint("RIGHT", -8, 0)
            row.xp:SetJustifyH("RIGHT")

            f.mobRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.mobSc, "TOPLEFT", 0, -my)
        row:SetWidth(mw)
        local share = totalXP > 0 and (entry.xp / totalXP) or 0
        row.share = share
        row.bar:SetWidth(math.max(2, math.floor(mw * share)))
        row.name:SetText(entry.name)
        row.count:SetText(string.format("%d×", entry.count))
        row.avg:SetText(string.format("avg %s", ns.FormatNumber(math.floor(entry.xp / math.max(1, entry.count) + 0.5))))
        row.xp:SetText(string.format("+%s (%.1f%%)", ns.FormatNumber(entry.xp), share * 100))
        row:Show()
        my = my + 26
    end
    f.mobSc:SetWidth(mw)
    f.mobSc:SetHeight(math.max(26, my))

    -- Populate individual event log
    for _, r in ipairs(f.logRows) do r:Hide() end
    local lw = math.max(200, f.logSf:GetWidth() - 6)
    local ly = 0
    for i, ev in ipairs(rawEvents) do
        local row = f.logRows[i]
        if not row then
            row = CreateFrame("Frame", nil, f.logSc)
            row:SetHeight(18)

            row.ts = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
            row.ts:SetPoint("LEFT", 4, 0)
            row.ts:SetWidth(58)

            row.name = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
            row.name:SetPoint("LEFT", row.ts, "RIGHT", 6, 0)
            row.name:SetWidth(280)
            row.name:SetJustifyH("LEFT")
            if row.name.SetWordWrap then row.name:SetWordWrap(false) end

            row.xp = CreateLabel(row, "GameFontNormalSmall", "", C.accent)
            row.xp:SetPoint("RIGHT", -6, 0)
            row.xp:SetJustifyH("RIGHT")

            f.logRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.logSc, "TOPLEFT", 0, -ly)
        row:SetWidth(lw)
        local nm = ev.questTitle or ev.sourceName or ev.bossName or (ev.kind == "kill" and "Unknown Mob" or (ev.kind or "XP"))
        row.ts:SetText(ns.FormatTimestamp(ev.ts))
        row.name:SetText(nm .. (ev.subzone and ev.subzone ~= "" and ("  (" .. ev.subzone .. ")") or ""))
        row.xp:SetText("+" .. ns.FormatNumber(ev.xp or 0) .. " XP")
        row:Show()
        ly = ly + 19
    end
    f.logSc:SetWidth(lw)
    f.logSc:SetHeight(math.max(20, ly))

    f:Show()
end

-- Build filtered & optionally kill-grouped display list for the timeline (newest first)
local function BuildTimelineEntries()
    local events = ns.db.events
    local groupKills = ns.db.settings.groupKills
    local filtered = {}

    for i = 1, #events do
        local ev = events[i]
        local include = false

        if scopedEventIds then
            include = (ev.id and scopedEventIds[ev.id]) and true or false
        elseif scopedRunId then
            include = (ev.runId == scopedRunId)
        elseif timelineFilter == "all" then
            include = true
        elseif timelineFilter == "quest" then
            include = (ev.kind == "quest")
        elseif timelineFilter == "dungeon" then
            include = (ev.instanceType == "party")
        elseif timelineFilter == "raid" then
            include = (ev.instanceType == "raid")
        elseif timelineFilter == "world" then
            include = (ev.instanceType == "world" or ev.instanceType == nil)
        end

        if include then
            table.insert(filtered, ev)
        end
    end

    -- Group consecutive kill events with nothing else in between (regardless of elapsed/AFK time)
    local processed = {}
    for i = 1, #filtered do
        local ev = filtered[i]
        local prev = processed[#processed]
        if groupKills
            and ev.kind == "kill"
            and prev
            and prev.kind == "kill_group"
            and prev.runId == ev.runId
            and prev.instanceType == ev.instanceType
        then
            prev.xp = (prev.xp or 0) + (ev.xp or 0)
            prev.pctOfLevel = (prev.pctOfLevel or 0) + (ev.pctOfLevel or 0)
            prev.count = (prev.count or 1) + 1
            prev.endTs = ev.ts
            prev.level = ev.level
            prev.xpAfter = ev.xpAfter
            prev.maxXP = ev.maxXP
            if ev.zone and ev.zone ~= "" then
                prev.zone = ev.zone
            end
            if ev.sourceName then
                prev.lastSource = ev.sourceName
            end
            table.insert(prev.rawEvents, ev)
        elseif groupKills and ev.kind == "kill" then
            table.insert(processed, {
                kind = "kill_group",
                id = ev.id,
                ts = ev.ts,
                endTs = ev.ts,
                xp = ev.xp or 0,
                pctOfLevel = ev.pctOfLevel or 0,
                count = 1,
                zone = ev.zone,
                level = ev.level,
                xpAfter = ev.xpAfter,
                maxXP = ev.maxXP,
                runId = ev.runId,
                instanceType = ev.instanceType,
                instanceName = ev.instanceName,
                lastSource = ev.sourceName,
                rawEvents = { ev },
            })
        else
            table.insert(processed, ev)
        end
    end

    -- Reverse so newest appears at the top
    local newestFirst = {}
    for i = #processed, 1, -1 do
        table.insert(newestFirst, processed[i])
    end
    return newestFirst, filtered
end

-- Shared helper: renders a continuous, gapless, level-proportional segmented XP bar
-- synced 1:1 with UnitXP("player") / UnitXPMax("player").
local function RenderProportionalXPBar(container, barsPool, markersPool, bottomPad, topPad)
    for _, b in ipairs(barsPool) do b:Hide() end
    for _, m in ipairs(markersPool) do m:Hide() end

    local sidePad = container._fullBleed and 0 or 4
    local width = container:GetWidth() - (sidePad * 2)
    local height = container:GetHeight() - (bottomPad + topPad)
    if width < 20 or height < 2 then return 0, 0, 1, 1 end

    local level = ns.SafeNumber(UnitLevel and UnitLevel("player"), 1) or 1
    local currentXP = ns.SafeNumber(UnitXP and UnitXP("player"), 0) or 0
    local maxXP = ns.SafeNumber(UnitXPMax and UnitXPMax("player"), 1) or 1
    if maxXP <= 0 then maxXP = 1 end
    local rested = ns.SafeNumber(GetXPExhaustion and GetXPExhaustion(), 0) or 0

    -- Initialize background ticks (10% custom / 5% Blizzard style) + rested bar + hyp bubbles + cursor
    local isBlizzStyle = (container._useBlizzStyle and ns.db and ns.db.settings and ns.db.settings.liveBarBlizzardStyle) and true or false
    if not container._xpTicks then
        container._xpTicks = {}
        for t = 1, 19 do
            local tick = container:CreateTexture(nil, "OVERLAY", nil, 1)
            tick:SetTexture(ns.MEDIA_PATH .. "bar_tick")
            container._xpTicks[t] = tick
        end
        container._restedTex = container:CreateTexture(nil, "BACKGROUND", nil, 1)
        container._restedTex:SetColorTexture(0.95, 0.96, 0.98, 0.85)
        container._hypBtn = CreateFrame("Button", nil, container)
        if container._hypBtn.SetClipsChildren then
            container._hypBtn:SetClipsChildren(true)
        end
        container._hypBtn.tex = container._hypBtn:CreateTexture(nil, "ARTWORK", nil, 2)
        container._hypBtn.tex:SetAllPoints()
        container._hypBtn.tex:SetColorTexture(0.24, 0.48, 0.22, 0.92)
        container._hypBtn.topEdge = container._hypBtn:CreateTexture(nil, "OVERLAY", nil, 2)
        container._hypBtn.topEdge:SetPoint("TOPLEFT", 0, 0)
        container._hypBtn.topEdge:SetPoint("TOPRIGHT", 0, 0)
        container._hypBtn.topEdge:SetHeight(1)
        container._hypBtn.topEdge:SetColorTexture(0.55, 0.85, 0.48, 0.90)

        -- Rising animated bubbles inside the hypothetical XP bar (brighter/lighter than bar underneath)
        local bubbles = {}
        for bi = 1, 10 do
            local bub = container._hypBtn:CreateTexture(nil, "OVERLAY", nil, 2)
            bub:SetTexture(ns.MEDIA_PATH .. "bubble")
            if bub.SetBlendMode then
                bub:SetBlendMode("ADD")
            end
            local size = 3 + (bi % 3)
            bub:SetSize(size, size)
            bub:SetVertexColor(0.88, 1.0, 0.72, 0.90)
            bubbles[bi] = {
                tex = bub,
                xFrac = ((bi * 0.19) % 0.92) + 0.04,
                yProg = (bi * 0.13) % 1.0,
                speed = 0.28 + (bi % 4) * 0.12,
                phase = bi * 1.1,
                size = size,
            }
        end
        container._hypBtn._bubbles = bubbles
        container._hypBtn:SetScript("OnUpdate", function(self, elapsed)
            local bw = self:GetWidth() or 0
            local bh = self:GetHeight() or 0
            if bw < 3 or bh < 4 then return end
            for _, b in ipairs(self._bubbles) do
                b.yProg = b.yProg + (elapsed * b.speed)
                if b.yProg > 1.0 then
                    b.yProg = 0
                    b.xFrac = math.random(5, 95) / 100
                end
                local sway = math.sin((b.yProg * 6.28) + b.phase) * 2
                local bx = (b.xFrac * bw) + sway
                local by = b.yProg * (bh - 1)
                local alpha = math.sin(b.yProg * 3.14159) * 0.85
                b.tex:ClearAllPoints()
                b.tex:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", bx - (b.size * 0.5), by)
                b.tex:SetAlpha(math.max(0.05, alpha))
                b.tex:Show()
            end
        end)

        container._hypBtn:SetScript("OnEnter", function(self)
            local h = self.hypData
            if not h then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine("Hypothetical Quest Turn-In XP", 0.65, 1.0, 0.45)
            for _, q in ipairs(h.quests or {}) do
                GameTooltip:AddDoubleLine(
                    q.title or "Quest",
                    "+" .. ns.FormatNumber(q.xp or 0) .. " XP",
                    0.95, 0.95, 0.95,
                    C.quest[1], C.quest[2], C.quest[3]
                )
            end
            GameTooltip:AddLine(" ")
            local projected = h.currentXP + h.totalXP
            if projected >= h.maxXP then
                GameTooltip:AddLine(
                    string.format("Total: +%s XP  ->  LEVEL UP! (+%s overflow)", ns.FormatNumber(h.totalXP), ns.FormatNumber(projected - h.maxXP)),
                    C.levelup[1], C.levelup[2], C.levelup[3]
                )
            else
                GameTooltip:AddLine(
                    string.format("Total: +%s XP  ->  %.1f%% of Lv", ns.FormatNumber(h.totalXP), (projected / h.maxXP) * 100),
                    1, 1, 1
                )
            end
            GameTooltip:Show()
        end)
        container._hypBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        if container._dragTarget then
            container._hypBtn:RegisterForDrag("LeftButton")
            container._hypBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            container._hypBtn:SetScript("OnDragStart", function()
                if not ns.db.settings.liveBarLocked then
                    container._dragTarget:StartMoving()
                end
            end)
            container._hypBtn:SetScript("OnDragStop", function()
                container._dragTarget:StopMovingOrSizing()
                if container._dragTarget._SavePos then
                    container._dragTarget._SavePos()
                end
            end)
            container._hypBtn:SetScript("OnClick", function(_, button)
                if button == "RightButton" then
                    ns.ShowMainFrame("summary")
                end
            end)
        end
        container._hypBtn:Hide()
        container._cursorTex = container:CreateTexture(nil, "OVERLAY", nil, 2)
        container._cursorTex:SetColorTexture(1, 1, 1, 0.85)
    end

    local leftX = sidePad
    local curEdgeX = leftX + math.floor((math.min(currentXP, maxXP) / maxXP) * width + 0.5)

    -- Rested XP region extending right of currentXP
    if rested > 0 and currentXP < maxXP then
        local restedEndXP = math.min(maxXP, currentXP + rested)
        local rEndX = leftX + math.floor((restedEndXP / maxXP) * width + 0.5)
        container._restedTex:ClearAllPoints()
        container._restedTex:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", curEdgeX, bottomPad)
        container._restedTex:SetSize(math.max(1, rEndX - curEdgeX), height)
        container._restedTex:Show()
    else
        container._restedTex:Hide()
    end

    -- Collect current-level XP events (after the most recent levelup event)
    local allEvents = (ns.db and ns.db.events) or {}
    local startIdx = 1
    for i = #allEvents, 1, -1 do
        if allEvents[i].kind == "levelup" then
            startIdx = i + 1
            break
        end
    end

    local segments = {}
    local rawTrackedSum = 0
    local markers = {} -- { kind, xpPos, ev }
    local canMergePrevKill = false
    local groupKills = ns.db and ns.db.settings and ns.db.settings.groupKills

    for i = startIdx, #allEvents do
        local ev = allEvents[i]
        if ev.kind == "quest" or ev.kind == "kill" or ev.kind == "other" then
            if (ev.level == nil or ev.level == level) and (ev.xp or 0) > 0 then
                local displayXP = ev.xp
                -- If this was an overflow event right across a level-up, show the portion earned in this level
                if #segments == 0 and ev.xpAfter and ev.xpAfter < ev.xp and ev.xpAfter > 0 then
                    displayXP = ev.xpAfter
                end

                local prevSeg = segments[#segments]
                if groupKills
                    and ev.kind == "kill"
                    and canMergePrevKill
                    and prevSeg
                    and prevSeg.ev.kind == "kill"
                    and prevSeg.ev.runId == ev.runId
                    and prevSeg.ev.instanceType == ev.instanceType
                then
                    prevSeg.displayXP = prevSeg.displayXP + displayXP
                    prevSeg.count = (prevSeg.count or 1) + 1
                    prevSeg.totalXP = (prevSeg.totalXP or 0) + (ev.xp or 0)
                    prevSeg.endTs = ev.ts
                    if ev.sourceName then
                        prevSeg.lastSource = ev.sourceName
                    end
                    if ev.zone and ev.zone ~= "" then
                        prevSeg.lastZone = ev.zone
                    end
                    table.insert(prevSeg.rawEvents, ev)
                else
                    table.insert(segments, {
                        ev = ev,
                        displayXP = displayXP,
                        totalXP = ev.xp or 0,
                        count = 1,
                        startTs = ev.ts,
                        endTs = ev.ts,
                        lastSource = ev.sourceName,
                        lastZone = ev.zone,
                        rawEvents = { ev },
                    })
                end
                canMergePrevKill = (ev.kind == "kill")
                rawTrackedSum = rawTrackedSum + displayXP
            end
        elseif ev.kind == "instance_enter" or ev.kind == "instance_exit" or ev.kind == "boss" then
            canMergePrevKill = false
            if ev.level == nil or ev.level == level then
                table.insert(markers, {
                    kind = ev.kind,
                    ev = ev,
                    trackedPos = rawTrackedSum,
                })
            end
        end
    end

    -- Build final draw list (with optional prior untracked XP segment on the left so right edge matches UnitXP)
    local drawList = {}
    local scaleFactor = 1.0
    local priorXP = 0

    if rawTrackedSum < currentXP then
        priorXP = currentXP - rawTrackedSum
        table.insert(drawList, {
            isPrior = true,
            displayXP = priorXP,
        })
    elseif rawTrackedSum > currentXP and rawTrackedSum > 0 then
        scaleFactor = currentXP / rawTrackedSum
    end

    for _, seg in ipairs(segments) do
        table.insert(drawList, seg)
    end

    local cumXP = 0
    local barIdx = 0

    local function GetBar(idx)
        local bar = barsPool[idx]
        if not bar then
            bar = CreateFrame("Button", nil, container)
            bar.tex = bar:CreateTexture(nil, "ARTWORK")
            bar.tex:SetAllPoints()
            -- Subtle Blizzard status-bar top gloss highlight
            bar.gloss = bar:CreateTexture(nil, "OVERLAY", nil, 0)
            bar.gloss:SetPoint("TOPLEFT", 0, 0)
            bar.gloss:SetPoint("TOPRIGHT", 0, 0)
            bar.gloss:SetHeight(math.max(1, math.floor(height * 0.35)))
            bar.gloss:SetColorTexture(1, 1, 1, 0.16)
            bar:SetScript("OnEnter", function(self)
                local seg = self.segData
                if not seg then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:ClearLines()
                if seg.isPrior then
                    GameTooltip:AddLine("Prior XP (Current Level)", C.muted[1], C.muted[2], C.muted[3])
                    GameTooltip:AddLine(string.format("%s XP  (%.2f%% of level)", ns.FormatNumber(seg.displayXP), (seg.displayXP / maxXP) * 100), 1, 1, 1)
                    GameTooltip:AddLine("Earned before tracking started", C.muted[1], C.muted[2], C.muted[3])
                else
                    local d = seg.ev
                    if d.kind == "quest" then
                        GameTooltip:AddLine("Quest: " .. (d.questTitle or "Quest Turn-In"), C.quest[1], C.quest[2], C.quest[3])
                        GameTooltip:AddLine(string.format("+%s XP  (%.2f%% of level)", ns.FormatNumber(d.xp or 0), ((d.xp or 0) / maxXP) * 100), 1, 1, 1)
                    elseif d.kind == "other" then
                        GameTooltip:AddLine(d.sourceName or "Discovery / Other XP", C.other[1], C.other[2], C.other[3])
                        GameTooltip:AddLine(string.format("+%s XP  (%.2f%% of level)", ns.FormatNumber(d.xp or 0), ((d.xp or 0) / maxXP) * 100), 1, 1, 1)
                    else
                        local count = seg.count or 1
                        local label = (count > 1)
                            and string.format("%d× Mob Kills", count)
                            or (seg.lastSource or d.sourceName or "Mob Kill")
                        if d.instanceType == "raid" then
                            GameTooltip:AddLine(label .. " (Raid)", C.raid[1], C.raid[2], C.raid[3])
                        elseif d.instanceType == "party" then
                            GameTooltip:AddLine(label .. " (Dungeon)", C.dungeon[1], C.dungeon[2], C.dungeon[3])
                        else
                            GameTooltip:AddLine(label, 1, 1, 1)
                        end
                        local xpShown = seg.totalXP or d.xp or 0
                        GameTooltip:AddLine(string.format("+%s XP  (%.2f%% of level)", ns.FormatNumber(xpShown), (xpShown / maxXP) * 100), C.accent[1], C.accent[2], C.accent[3])
                        if count > 1 then
                            if seg.lastSource then
                                GameTooltip:AddLine("Last target: " .. seg.lastSource, C.muted[1], C.muted[2], C.muted[3])
                            end
                            GameTooltip:AddLine(string.format("%s – %s (%s)", ns.FormatTimestamp(seg.startTs), ns.FormatTimestamp(seg.endTs), ns.FormatDuration(math.max(0, (seg.endTs or 0) - (seg.startTs or 0)))), C.muted[1], C.muted[2], C.muted[3])
                        end
                    end
                    if not (seg.ev.kind == "kill" and (seg.count or 1) > 1) then
                        GameTooltip:AddLine(string.format("%s  •  %s", ns.FormatTimestamp(d.ts), d.zone or ""), C.muted[1], C.muted[2], C.muted[3])
                    else
                        GameTooltip:AddLine(seg.lastZone or d.zone or "", C.muted[1], C.muted[2], C.muted[3])
                    end
                end
                GameTooltip:Show()
            end)
            bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
            bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            if container._dragTarget then
                bar:RegisterForDrag("LeftButton")
                bar:SetScript("OnDragStart", function()
                    if not ns.db.settings.liveBarLocked then
                        container._dragTarget:StartMoving()
                    end
                end)
                bar:SetScript("OnDragStop", function()
                    container._dragTarget:StopMovingOrSizing()
                    if container._dragTarget._SavePos then
                        container._dragTarget._SavePos()
                    end
                end)
            end
            bar:SetScript("OnClick", function(self, button)
                if button == "RightButton" and container._dragTarget then
                    ns.ShowMainFrame("summary")
                    return
                end
                local seg = self.segData
                if not seg or seg.isPrior or not seg.rawEvents then return end
                local count = seg.count or 1
                local d = seg.ev
                local title = (d.kind == "quest") and ("Quest: " .. (d.questTitle or "Quest"))
                    or (count > 1 and string.format("%d× Mob Kills", count) or (seg.lastSource or d.sourceName or "XP Event"))
                if container._filterListOnClick then
                    local ids = {}
                    for _, rawEv in ipairs(seg.rawEvents) do
                        if rawEv.id then ids[rawEv.id] = true end
                    end
                    scopedRunId = nil
                    scopedEventIds = ids
                    scopedEventLabel = title
                    ns.SwitchTab("timeline")
                else
                    ns.ShowSessionAnalysis(title, seg.rawEvents)
                end
            end)
            barsPool[idx] = bar
        end
        return bar
    end

    -- Draw flush left-to-right segments (zero gaps!)
    for _, seg in ipairs(drawList) do
        local effectiveXP = seg.isPrior and seg.displayXP or (seg.displayXP * scaleFactor)
        local x0 = math.floor((cumXP / maxXP) * width + 0.5)
        cumXP = cumXP + effectiveXP
        local x1 = math.floor((cumXP / maxXP) * width + 0.5)
        local segW = x1 - x0

        if segW > 0 then
            barIdx = barIdx + 1
            local bar = GetBar(barIdx)
            bar.segData = seg
            bar.maxXP = maxXP

            local col = C.kill
            local alpha = 0.88
            if seg.isPrior then
                col = { 0.30, 0.34, 0.42, 1.0 }
                alpha = 0.72
            elseif seg.ev.kind == "quest" then
                col = C.quest
                alpha = 0.96
            elseif seg.ev.kind == "other" then
                col = C.other
                alpha = 0.92
            elseif seg.ev.instanceType == "raid" then
                col = C.raid
                alpha = 0.94
            elseif seg.ev.instanceType == "party" then
                col = C.dungeon
                alpha = 0.94
            else
                col = C.accent
                alpha = 0.86
            end

            bar:ClearAllPoints()
            bar:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", leftX + x0, bottomPad)
            bar:SetSize(segW, height)
            bar.tex:SetColorTexture(col[1], col[2], col[3], alpha)
            if bar.gloss then
                bar.gloss:SetHeight(math.max(1, math.floor(height * 0.35)))
            end
            bar:Show()
        end
    end

    -- Subtle 1-px vertical markers for dungeon/raid enter/exit/boss at their exact XP position (no gaps!)
    for i, mk in ipairs(markers) do
        local posXP = priorXP + (mk.trackedPos * scaleFactor)
        local mx = leftX + math.floor((math.min(posXP, maxXP) / maxXP) * width + 0.5)
        local m = markersPool[i]
        if not m then
            m = CreateFrame("Button", nil, container)
            m.tex = m:CreateTexture(nil, "OVERLAY", nil, 3)
            m.tex:SetAllPoints()
            m:SetScript("OnEnter", function(self)
                local d = self.markerData
                if not d then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:ClearLines()
                if d.kind == "instance_enter" then
                    local t = d.instanceType == "raid" and "Raid" or "Dungeon"
                    GameTooltip:AddLine("Entered " .. t .. ": " .. (d.instanceName or d.zone or ""), C.dungeon[1], C.dungeon[2], C.dungeon[3])
                elseif d.kind == "instance_exit" then
                    local t = d.instanceType == "raid" and "Raid" or "Dungeon"
                    GameTooltip:AddLine("Finished " .. t .. ": " .. (d.instanceName or d.zone or ""), C.dungeon[1], C.dungeon[2], C.dungeon[3])
                    GameTooltip:AddLine("Run Total: " .. ns.FormatNumber(d.xp or 0) .. " XP", 1, 1, 1)
                elseif d.kind == "boss" then
                    GameTooltip:AddLine("Boss Defeated: " .. (d.bossName or "Boss"), C.raid[1], C.raid[2], C.raid[3])
                end
                GameTooltip:AddLine(ns.FormatTimestamp(d.ts), C.muted[1], C.muted[2], C.muted[3])
                GameTooltip:Show()
            end)
            m:SetScript("OnLeave", function() GameTooltip:Hide() end)
            markersPool[i] = m
        end
        m.markerData = mk.ev
        local isRaid = (mk.ev.instanceType == "raid")
        local col = (mk.kind == "boss") and C.raid or (isRaid and C.raid or C.dungeon)
        m:ClearAllPoints()
        m:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", mx, bottomPad)
        m:SetSize(2, height)
        m.tex:SetColorTexture(col[1], col[2], col[3], 1)
        m:Show()
    end

    -- Vertical divider ticks removed per user preference
    for t = 1, 19 do
        container._xpTicks[t]:Hide()
    end

    -- Crisp current XP cursor line synced to the regular XP bar
    container._cursorTex:ClearAllPoints()
    container._cursorTex:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", math.min(leftX + width - 1, curEdgeX), bottomPad)
    container._cursorTex:SetSize(1, height)
    container._cursorTex:SetShown(currentXP > 0 and currentXP < maxXP)

    -- Hypothetical completed-quest turn-in XP preview extending right of currentXP
    local showHyp = ns.db and ns.db.settings and ns.db.settings.showHypotheticalXP
    if showHyp and ns.GetCompletedQuestsXP then
        local hypXP, hypQuests = ns.GetCompletedQuestsXP()
        if hypXP > 0 and currentXP < maxXP then
            local hypEndXP = math.min(maxXP, currentXP + hypXP)
            local hEndX = leftX + math.floor((hypEndXP / maxXP) * width + 0.5)
            local hypW = math.max(2, hEndX - curEdgeX)
            container._hypBtn.hypData = {
                totalXP = hypXP,
                quests = hypQuests,
                currentXP = currentXP,
                maxXP = maxXP,
            }
            container._hypBtn:ClearAllPoints()
            container._hypBtn:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", curEdgeX, bottomPad)
            container._hypBtn:SetSize(hypW, height)
            container._hypBtn:Show()
        else
            container._hypBtn:Hide()
        end
    else
        container._hypBtn:Hide()
    end

    return #segments, level, currentXP, maxXP
end

-- Update the top visual timeline bar chart (gapless & proportional to current level XP)
local function RefreshTimelineChart(container)
    local segCount, level, currentXP, maxXP = RenderProportionalXPBar(container, chartBars, chartBands, 4, 20)
    local pct = (currentXP / maxXP) * 100
    container.emptyText:SetShown(currentXP <= 0 and segCount == 0)
    container.rangeText:SetText(string.format(
        "Lv %d  •  %s / %s XP (%.1f%%)",
        level,
        ns.FormatShortNumber(currentXP),
        ns.FormatShortNumber(maxXP),
        pct
    ))
end

-- Create or reuse a Timeline list row
local function GetTimelineRow(parent, idx)
    local row = timelineRows[idx]
    if row then return row end

    row = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    row:SetHeight(40)
    ApplyBackdrop(row, C.panel, { 0.18, 0.20, 0.26, 0.7 })

    row.accent = row:CreateTexture(nil, "ARTWORK")
    row.accent:SetPoint("TOPLEFT", 1, -1)
    row.accent:SetPoint("BOTTOMLEFT", 1, 1)
    row.accent:SetWidth(3)

    row.timeText = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
    row.timeText:SetPoint("LEFT", 10, 0)
    row.timeText:SetWidth(58)
    row.timeText:SetJustifyH("LEFT")

    row.badge = CreateLabel(row, "GameFontNormalSmall", "", C.accent)
    row.badge:SetPoint("LEFT", row.timeText, "RIGHT", 4, 0)
    row.badge:SetWidth(64)
    row.badge:SetJustifyH("LEFT")

    row.titleText = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
    row.titleText:SetPoint("LEFT", row.badge, "RIGHT", 4, 6)
    row.titleText:SetPoint("RIGHT", row, "RIGHT", -125, 6)
    row.titleText:SetJustifyH("LEFT")
    if row.titleText.SetWordWrap then row.titleText:SetWordWrap(false) end

    row.subText = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
    row.subText:SetPoint("LEFT", row.badge, "RIGHT", 4, -8)
    row.subText:SetPoint("RIGHT", row, "RIGHT", -125, -8)
    row.subText:SetJustifyH("LEFT")
    if row.subText.SetWordWrap then row.subText:SetWordWrap(false) end

    row.xpText = CreateLabel(row, "GameFontNormal", "", C.accent)
    row.xpText:SetPoint("RIGHT", row, "RIGHT", -10, 6)
    row.xpText:SetJustifyH("RIGHT")

    row.pctText = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
    row.pctText:SetPoint("RIGHT", row, "RIGHT", -10, -8)
    row.pctText:SetJustifyH("RIGHT")

    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        local d = self.data
        if not d then return end
        self:SetBackdropColor(0.15, 0.17, 0.22, 0.98)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        if d.kind == "quest" then
            GameTooltip:AddLine(d.questTitle or "Quest Turn-In", C.quest[1], C.quest[2], C.quest[3])
            if d.questID then GameTooltip:AddLine("Quest ID: " .. tostring(d.questID), C.muted[1], C.muted[2], C.muted[3]) end
            GameTooltip:AddLine("XP Awarded: +" .. ns.FormatNumber(d.xp or 0), 1, 1, 1)
            GameTooltip:AddLine(string.format("Progress: %.2f%% of level %s", d.pctOfLevel or 0, tostring(d.level or "?")), C.muted[1], C.muted[2], C.muted[3])
        elseif d.kind == "kill_group" then
            GameTooltip:AddLine(string.format("%d× Kill XP", d.count or 1), C.text[1], C.text[2], C.text[3])
            GameTooltip:AddLine("Total XP: +" .. ns.FormatNumber(d.xp or 0), C.accent[1], C.accent[2], C.accent[3])
            if d.lastSource then GameTooltip:AddLine("Last target: " .. d.lastSource, C.muted[1], C.muted[2], C.muted[3]) end
            GameTooltip:AddLine(string.format("Window: %s – %s", ns.FormatTimestamp(d.ts), ns.FormatTimestamp(d.endTs or d.ts)), C.muted[1], C.muted[2], C.muted[3])
        elseif d.kind == "instance_exit" then
            local t = d.instanceType == "raid" and "Raid" or "Dungeon"
            GameTooltip:AddLine(string.format("Finished %s: %s #%d", t, d.instanceName or d.zone or "", d.runNumber or 1), C.dungeon[1], C.dungeon[2], C.dungeon[3])
            GameTooltip:AddLine("Total XP: " .. ns.FormatNumber(d.xp or 0), 1, 1, 1)
            GameTooltip:AddLine("Quest XP: " .. ns.FormatNumber(d.questXP or 0), C.quest[1], C.quest[2], C.quest[3])
            GameTooltip:AddLine("Mob/Other XP: " .. ns.FormatNumber((d.killXP or 0) + (d.otherXP or 0)), C.muted[1], C.muted[2], C.muted[3])
            GameTooltip:AddLine("Duration: " .. ns.FormatDuration(d.duration or 0) .. "  |  " .. ns.FormatXPPerHour(d.xp or 0, d.duration or 0), C.muted[1], C.muted[2], C.muted[3])
        elseif d.kind == "instance_enter" then
            local t = d.instanceType == "raid" and "Raid" or "Dungeon"
            GameTooltip:AddLine(string.format("Entered %s: %s #%d", t, d.instanceName or d.zone or "", d.runNumber or 1), C.dungeon[1], C.dungeon[2], C.dungeon[3])
            if d.difficulty and d.difficulty ~= "" then
                GameTooltip:AddLine("Difficulty: " .. d.difficulty, C.muted[1], C.muted[2], C.muted[3])
            end
        else
            GameTooltip:AddLine(d.bossName or d.sourceName or d.zone or "XP Event", 1, 1, 1)
            if (d.xp or 0) > 0 then
                GameTooltip:AddLine("+" .. ns.FormatNumber(d.xp) .. " XP", C.accent[1], C.accent[2], C.accent[3])
            end
        end
        GameTooltip:AddLine(string.format("%s  •  %s", ns.FormatDateTime(d.ts), d.zone or ""), C.muted[1], C.muted[2], C.muted[3])
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
        local d = self.data
        if d and (d.kind == "instance_enter" or d.kind == "instance_exit") then
            self:SetBackdropColor(0.09, 0.13, 0.19, 0.96)
        elseif d and d.kind == "levelup" then
            self:SetBackdropColor(0.09, 0.17, 0.12, 0.96)
        else
            self:SetBackdropColor(C.panel[1], C.panel[2], C.panel[3], C.panel[4])
        end
        GameTooltip:Hide()
    end)
    row:SetScript("OnMouseUp", function(self, button)
        if button ~= "LeftButton" then return end
        local d = self.data
        if not d then return end
        if d.kind == "kill_group" and d.rawEvents then
            local title = ((d.count or 1) > 1)
                and string.format("%d× Mob Kills Session", d.count)
                or (d.lastSource and ("Kill: " .. d.lastSource) or "Mob Kill")
            ns.ShowSessionAnalysis(title, d.rawEvents)
        elseif d.kind == "kill" or d.kind == "quest" or d.kind == "other" then
            local title = d.questTitle or d.sourceName or "XP Event"
            ns.ShowSessionAnalysis(title, { d })
        elseif (d.kind == "instance_enter" or d.kind == "instance_exit") and d.runId then
            scopedRunId = d.runId
            ns.SwitchTab("timeline")
        end
    end)

    timelineRows[idx] = row
    return row
end

-- Create or reuse a Run Card in the Dungeons & Raids tab
local function GetRunCard(parent, idx)
    local card = runCards[idx]
    if card then return card end

    card = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    card:SetHeight(78)
    ApplyBackdrop(card, C.panel, C.border)

    card.accent = card:CreateTexture(nil, "ARTWORK")
    card.accent:SetPoint("TOPLEFT", 1, -1)
    card.accent:SetPoint("BOTTOMLEFT", 1, 1)
    card.accent:SetWidth(4)

    card.typeBadge = CreateLabel(card, "GameFontNormalSmall", "", C.dungeon)
    card.typeBadge:SetPoint("TOPLEFT", 12, -10)

    card.titleText = CreateLabel(card, "GameFontHighlight", "", C.text)
    card.titleText:SetPoint("LEFT", card.typeBadge, "RIGHT", 8, 0)

    card.statusText = CreateLabel(card, "GameFontNormalSmall", "", C.green)
    card.statusText:SetPoint("LEFT", card.titleText, "RIGHT", 10, 0)

    card.metaText = CreateLabel(card, "GameFontDisableSmall", "", C.muted)
    card.metaText:SetPoint("TOPLEFT", 12, -31)

    -- Stacked breakdown micro-bar (quest vs mob/other)
    card.barBg = card:CreateTexture(nil, "BACKGROUND")
    card.barBg:SetPoint("BOTTOMLEFT", 12, 12)
    card.barBg:SetSize(250, 6)
    card.barBg:SetColorTexture(0.18, 0.20, 0.26, 1)

    card.barQuest = card:CreateTexture(nil, "ARTWORK")
    card.barQuest:SetPoint("LEFT", card.barBg, "LEFT", 0, 0)
    card.barQuest:SetSize(1, 6)
    card.barQuest:SetColorTexture(C.quest[1], C.quest[2], C.quest[3], 0.95)

    card.barOther = card:CreateTexture(nil, "ARTWORK")
    card.barOther:SetPoint("LEFT", card.barQuest, "RIGHT", 0, 0)
    card.barOther:SetSize(1, 6)
    card.barOther:SetColorTexture(C.dungeon[1], C.dungeon[2], C.dungeon[3], 0.85)

    card.breakdownText = CreateLabel(card, "GameFontDisableSmall", "", C.muted)
    card.breakdownText:SetPoint("LEFT", card.barBg, "RIGHT", 10, 0)

    card.xpBig = CreateLabel(card, "GameFontNormalLarge", "", C.accent)
    card.xpBig:SetPoint("TOPRIGHT", -14, -10)
    card.xpBig:SetJustifyH("RIGHT")

    card.rateText = CreateLabel(card, "GameFontDisableSmall", "", C.muted)
    card.rateText:SetPoint("TOPRIGHT", -14, -31)
    card.rateText:SetJustifyH("RIGHT")

    card.viewBtn = CreateStyledButton(card, "Timeline", 68, 22)
    card.viewBtn:SetPoint("BOTTOMRIGHT", -48, 8)

    card.delBtn = CreateStyledButton(card, "X", 28, 22)
    card.delBtn:SetPoint("BOTTOMRIGHT", -12, 8)

    card:EnableMouse(true)
    card:SetScript("OnEnter", function(self)
        local r = self.runData
        if not r then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        local t = r.instanceType == "raid" and "Raid" or "Dungeon"
        GameTooltip:AddLine(string.format("%s #%d (%s)", r.name or "Instance", r.runNumber or 1, t), 1, 1, 1)
        GameTooltip:AddLine("Total XP: " .. ns.FormatNumber(r.totalXP or 0), C.accent[1], C.accent[2], C.accent[3])
        GameTooltip:AddLine("Quest XP: " .. ns.FormatNumber(r.questXP or 0), C.quest[1], C.quest[2], C.quest[3])
        GameTooltip:AddLine("Mob/Other XP: " .. ns.FormatNumber((r.killXP or 0) + (r.otherXP or 0)), C.muted[1], C.muted[2], C.muted[3])
        if r.bosses and #r.bosses > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Bosses Defeated:", C.raid[1], C.raid[2], C.raid[3])
            for _, b in ipairs(r.bosses) do
                GameTooltip:AddLine("  - " .. (b.name or "Boss") .. " (" .. ns.FormatTimestamp(b.ts) .. ")", 0.9, 0.9, 0.9)
            end
        end
        GameTooltip:Show()
    end)
    card:SetScript("OnLeave", function() GameTooltip:Hide() end)

    runCards[idx] = card
    return card
end

local function RefreshHeaderAndXPBar()
    if not mainFrame then return end

    local level = ns.SafeNumber(UnitLevel and UnitLevel("player"), 1) or 1
    local xp = ns.SafeNumber(UnitXP and UnitXP("player"), 0) or 0
    local maxXP = ns.SafeNumber(UnitXPMax and UnitXPMax("player"), 1) or 1
    if maxXP <= 0 then maxXP = 1 end
    local pct = (xp / maxXP) * 100

    mainFrame.xpBar:SetMinMaxValues(0, maxXP)
    mainFrame.xpBar:SetValue(xp)

    local sess = ns.GetSessionStats()
    local _, ttlStr = ns.GetTimeToLevel()
    local hypSuffix = ""
    if ns.db.settings.showHypotheticalXP and ns.GetCompletedQuestsXP then
        local hypXP = ns.GetCompletedQuestsXP()
        if hypXP > 0 then
            hypSuffix = string.format("   •   |cff96f259+%s ready|r", ns.FormatShortNumber(hypXP))
            if mainFrame.xpBarHyp and xp < maxXP then
                local barW = mainFrame.xpBar:GetWidth() - 2
                local xStart = 1 + math.floor((xp / maxXP) * barW + 0.5)
                local xEnd = 1 + math.floor((math.min(maxXP, xp + hypXP) / maxXP) * barW + 0.5)
                mainFrame.xpBarHyp:ClearAllPoints()
                mainFrame.xpBarHyp:SetPoint("TOPLEFT", mainFrame.xpBar, "TOPLEFT", xStart, -1)
                mainFrame.xpBarHyp:SetPoint("BOTTOMLEFT", mainFrame.xpBar, "BOTTOMLEFT", xStart, 1)
                mainFrame.xpBarHyp:SetWidth(math.max(2, xEnd - xStart))
                mainFrame.xpBarHyp:Show()
            elseif mainFrame.xpBarHyp then
                mainFrame.xpBarHyp:Hide()
            end
        elseif mainFrame.xpBarHyp then
            mainFrame.xpBarHyp:Hide()
        end
    elseif mainFrame.xpBarHyp then
        mainFrame.xpBarHyp:Hide()
    end
    mainFrame.xpText:SetText(string.format(
        "Lv %d  •  %s / %s (%.1f%%)  •  +%s (%s)  •  TTL: %s%s",
        level,
        ns.FormatShortNumber(xp),
        ns.FormatShortNumber(maxXP),
        pct,
        ns.FormatShortNumber(sess.xp),
        ns.FormatXPPerHour(sess.xp, sess.elapsed),
        ttlStr,
        hypSuffix
    ))

    local active = ns.GetActiveRun()
    if active then
        local elapsed = math.max(0, time() - (active.startTime or time()))
        local tag = (active.instanceType == "raid") and "RAID" or "DUNGEON"
        local col = (active.instanceType == "raid") and C.raidHex or C.dungeonHex
        mainFrame.activeBadge:SetText(string.format(
            "|c%s%s|r %s #%d  •  %s XP  •  %s",
            col, tag, active.name or "", active.runNumber or 1,
            ns.FormatShortNumber(active.totalXP or 0),
            ns.FormatDuration(elapsed)
        ))
        mainFrame.activeBadgeFrame:Show()
    else
        mainFrame.activeBadgeFrame:Hide()
    end
end

local function RefreshTimelineTab()
    if not mainFrame or not mainFrame.timelinePage then return end
    local page = mainFrame.timelinePage

    -- Filter button active states
    for key, btn in pairs(page.filterButtons) do
        btn:SetActive(scopedRunId == nil and scopedEventIds == nil and timelineFilter == key)
    end
    if mainFrame.groupBtn then
        mainFrame.groupBtn:SetActive(ns.db.settings.groupKills)
    end
    if mainFrame.hypBtn then
        mainFrame.hypBtn:SetActive(ns.db.settings.showHypotheticalXP)
    end

    -- Run-scoped or session-scoped indicator pill
    if scopedEventIds then
        page.scopeBtn.label:SetText(string.format("Session: %s  [x]", scopedEventLabel or "Filtered"))
        page.scopeBtn:SetWidth(math.max(130, page.scopeBtn.label:GetStringWidth() + 22))
        page.scopeBtn:Show()
    elseif scopedRunId then
        local r = ns.GetRunById(scopedRunId)
        if r then
            page.scopeBtn.label:SetText(string.format("Run: %s #%d  [x]", r.name or "", r.runNumber or 1))
            page.scopeBtn:SetWidth(math.max(130, page.scopeBtn.label:GetStringWidth() + 20))
            page.scopeBtn:Show()
        else
            scopedRunId = nil
            page.scopeBtn:Hide()
        end
    else
        page.scopeBtn:Hide()
    end

    local entries = BuildTimelineEntries()
    RefreshTimelineChart(page.chart)

    local content = page.scrollChild
    local rowWidth = math.max(200, page.scrollFrame:GetWidth() - 10)
    local y = 0

    for i, r in ipairs(timelineRows) do
        r:Hide()
    end

    if #entries == 0 then
        page.emptyText:Show()
        content:SetHeight(100)
        return
    end
    page.emptyText:Hide()

    for i, ev in ipairs(entries) do
        local row = GetTimelineRow(content, i)
        row.data = ev
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        row:SetWidth(rowWidth)

        row.timeText:SetText(ns.FormatTimestamp(ev.ts))

        local accCol = C.kill
        local bgCol = C.panel
        local badgeText = "XP"
        local title = ""
        local sub = ""
        local xpStr = ""
        local pctStr = ""

        if ev.kind == "quest" then
            accCol = C.quest
            badgeText = "|c" .. C.questHex .. "QUEST|r"
            title = ev.questTitle or "Quest Turn-In"
            local locTag = ev.instanceName and (ev.instanceName .. (ev.instanceType == "raid" and " (Raid)" or " (Dungeon)")) or (ev.zone or "")
            sub = string.format("%s  •  Lv %s", locTag, tostring(ev.level or "?"))
            xpStr = (ev.xp or 0) > 0 and ("|c" .. C.questHex .. "+" .. ns.FormatNumber(ev.xp) .. " XP|r") or "|cff888888(No XP)|r"
            pctStr = (ev.xp or 0) > 0 and string.format("%.1f%% of Lv", ev.pctOfLevel or 0) or ""
        elseif ev.kind == "kill_group" then
            if ev.instanceType == "raid" then
                accCol = C.raid
                badgeText = "|c" .. C.raidHex .. "RAID|r"
            elseif ev.instanceType == "party" then
                accCol = C.dungeon
                badgeText = "|c" .. C.dungeonHex .. "DUNGEON|r"
            else
                accCol = C.kill
                badgeText = "|c" .. C.killHex .. "KILL|r"
            end
            local count = ev.count or 1
            if count > 1 then
                title = string.format("%d× Mob Kills", count)
                if ev.lastSource then
                    title = title .. " (last: " .. ev.lastSource .. ")"
                end
                local span = math.max(0, (ev.endTs or ev.ts) - (ev.ts or 0))
                sub = string.format("%s  •  over %s  •  Lv %s", ev.zone or "", ns.FormatDuration(span), tostring(ev.level or "?"))
            else
                title = ev.lastSource and ("Kill: " .. ev.lastSource) or "Mob Kill"
                sub = string.format("%s  •  Lv %s", ev.zone or "", tostring(ev.level or "?"))
            end
            xpStr = "+" .. ns.FormatNumber(ev.xp or 0) .. " XP"
            pctStr = string.format("%.1f%% of Lv", ev.pctOfLevel or 0)
        elseif ev.kind == "kill" or ev.kind == "other" then
            accCol = (ev.kind == "other") and C.other or C.kill
            badgeText = (ev.kind == "other") and ("|c" .. C.otherHex .. "OTHER|r") or ("|c" .. C.killHex .. "KILL|r")
            title = ev.sourceName or (ev.kind == "other" and "Discovery / Other XP" or "Mob Kill")
            sub = string.format("%s  •  Lv %s", ev.zone or "", tostring(ev.level or "?"))
            xpStr = "+" .. ns.FormatNumber(ev.xp or 0) .. " XP"
            pctStr = string.format("%.1f%% of Lv", ev.pctOfLevel or 0)
        elseif ev.kind == "instance_enter" then
            local isRaid = (ev.instanceType == "raid")
            accCol = isRaid and C.raid or C.dungeon
            bgCol = { 0.09, 0.13, 0.19, 0.96 }
            badgeText = isRaid and ("|c" .. C.raidHex .. "ENTER|r") or ("|c" .. C.dungeonHex .. "ENTER|r")
            title = string.format("Entered %s: %s #%d", isRaid and "Raid" or "Dungeon", ev.instanceName or ev.zone or "", ev.runNumber or 1)
            sub = (ev.difficulty and ev.difficulty ~= "" and (ev.difficulty .. "  •  ") or "") .. "Lv " .. tostring(ev.level or "?")
            xpStr = "|cff8899aaRUN START|r"
            pctStr = ""
        elseif ev.kind == "instance_exit" then
            local isRaid = (ev.instanceType == "raid")
            accCol = isRaid and C.raid or C.dungeon
            bgCol = { 0.09, 0.13, 0.19, 0.96 }
            badgeText = isRaid and ("|c" .. C.raidHex .. "DONE|r") or ("|c" .. C.dungeonHex .. "DONE|r")
            title = string.format("Finished %s: %s #%d", isRaid and "Raid" or "Dungeon", ev.instanceName or ev.zone or "", ev.runNumber or 1)
            sub = string.format(
                "%s  •  Quests: %s  •  Mobs/Other: %s  •  Bosses: %d",
                ns.FormatDuration(ev.duration or 0),
                ns.FormatNumber(ev.questXP or 0),
                ns.FormatNumber((ev.killXP or 0) + (ev.otherXP or 0)),
                ev.bossCount or 0
            )
            xpStr = "|c" .. (isRaid and C.raidHex or C.dungeonHex) .. ns.FormatNumber(ev.xp or 0) .. " XP|r"
            pctStr = ns.FormatXPPerHour(ev.xp or 0, ev.duration or 0)
        elseif ev.kind == "levelup" then
            accCol = C.levelup
            bgCol = { 0.09, 0.17, 0.12, 0.96 }
            badgeText = "|c" .. C.levelupHex .. "LVL UP|r"
            title = "Reached Level " .. tostring(ev.newLevel or ev.level or "?") .. "!"
            sub = ev.zone or ""
            xpStr = "|c" .. C.levelupHex .. "LEVEL " .. tostring(ev.newLevel or ev.level or "?") .. "|r"
            pctStr = ""
        elseif ev.kind == "boss" then
            accCol = C.raid
            badgeText = "|c" .. C.raidHex .. "BOSS|r"
            title = "Defeated: " .. (ev.bossName or "Boss")
            sub = ev.zone or ""
            xpStr = "|c" .. C.raidHex .. "SLAIN|r"
            pctStr = ""
        end

        row.accent:SetColorTexture(accCol[1], accCol[2], accCol[3], 1)
        row:SetBackdropColor(bgCol[1], bgCol[2], bgCol[3], bgCol[4])
        row.badge:SetText(badgeText)
        row.titleText:SetText(title)
        row.subText:SetText(sub)
        row.xpText:SetText(xpStr)
        row.pctText:SetText(pctStr)

        row:Show()
        y = y + 43
    end

    content:SetWidth(rowWidth)
    content:SetHeight(math.max(40, y))
end

local function RefreshRunsTab()
    if not mainFrame or not mainFrame.runsPage then return end
    local page = mainFrame.runsPage

    for key, btn in pairs(page.filterButtons) do
        btn:SetActive(runsFilter == key)
    end

    for _, card in ipairs(runCards) do card:Hide() end

    local runs = {}
    for i = #ns.db.runs, 1, -1 do
        local r = ns.db.runs[i]
        if runsFilter == "all" or r.instanceType == runsFilter then
            table.insert(runs, r)
        end
    end

    if #runs == 0 then
        page.emptyText:Show()
        page.scrollChild:SetHeight(100)
        return
    end
    page.emptyText:Hide()

    local cardWidth = math.max(250, page.scrollFrame:GetWidth() - 10)
    local now = time()
    local y = 0

    for i, r in ipairs(runs) do
        local card = GetRunCard(page.scrollChild, i)
        card.runData = r
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", page.scrollChild, "TOPLEFT", 0, -y)
        card:SetWidth(cardWidth)

        local isRaid = (r.instanceType == "raid")
        local accCol = isRaid and C.raid or C.dungeon
        local accHex = isRaid and C.raidHex or C.dungeonHex
        local isActive = (r.status == "active" and ns.db.activeRunId == r.id)
        local endT = r.endTime or now
        local dur = math.max(0, endT - (r.startTime or endT))

        card.accent:SetColorTexture(accCol[1], accCol[2], accCol[3], 1)
        card.typeBadge:SetText(string.format("|c%s[%s]|r", accHex, isRaid and "RAID" or "DUNGEON"))
        card.titleText:SetText(string.format("%s  #%d", r.name or "Unknown", r.runNumber or 1))
        if isActive then
            card.statusText:SetText("|c" .. C.accentHex .. "• IN PROGRESS|r")
        else
            card.statusText:SetText("")
        end

        local lvlRange = (r.startLevel == r.endLevel)
            and ("Lv " .. tostring(r.startLevel or "?"))
            or string.format("Lv %s -> %s", tostring(r.startLevel or "?"), tostring(r.endLevel or "?"))
        local bossCount = r.bosses and #r.bosses or 0
        card.metaText:SetText(string.format(
            "%s  •  %s  •  %s  •  %d boss%s",
            ns.FormatDateTime(r.startTime),
            ns.FormatDuration(dur),
            lvlRange,
            bossCount,
            bossCount == 1 and "" or "es"
        ))

        local total = r.totalXP or 0
        local qXP = r.questXP or 0
        local oXP = (r.killXP or 0) + (r.otherXP or 0)
        local barW = 240
        card.barBg:SetWidth(barW)
        if total > 0 then
            local qW = math.max(0, math.floor((qXP / total) * barW))
            local oW = math.max(0, barW - qW)
            card.barQuest:SetWidth(math.max(qW > 0 and 2 or 0, qW))
            card.barOther:SetWidth(math.max(oW > 0 and 2 or 0, oW))
            card.barQuest:SetShown(qW > 0)
            card.barOther:SetShown(oW > 0)
            card.barOther:SetColorTexture(accCol[1], accCol[2], accCol[3], 0.85)
        else
            card.barQuest:Hide()
            card.barOther:Hide()
        end

        card.breakdownText:SetText(string.format(
            "|c%sQ: %s|r   •   Mob/Other: %s",
            C.questHex, ns.FormatNumber(qXP), ns.FormatNumber(oXP)
        ))

        card.xpBig:SetText("|c" .. accHex .. ns.FormatNumber(total) .. " XP|r")
        card.rateText:SetText(ns.FormatXPPerHour(total, dur))

        card.viewBtn:SetScript("OnClick", function()
            scopedRunId = r.id
            ns.SwitchTab("timeline")
        end)
        card.delBtn:SetScript("OnClick", function()
            ns.DeleteRun(r.id)
        end)

        card:Show()
        y = y + 84
    end

    page.scrollChild:SetWidth(cardWidth)
    page.scrollChild:SetHeight(math.max(60, y))
end

local function RefreshSummaryTab()
    if not mainFrame or not mainFrame.summaryPage then return end
    local page = mainFrame.summaryPage
    local t = ns.ComputeTotals()

    page.kpiTotal.value:SetText(ns.FormatNumber(t.allXP))
    page.kpiQuest.value:SetText(ns.FormatNumber(t.questXP))
    page.kpiQuest.sub:SetText(string.format("%d quest turn-in%s", t.questCount, t.questCount == 1 and "" or "s"))
    page.kpiDungeon.value:SetText(ns.FormatNumber(t.dungeonXP))
    page.kpiDungeon.sub:SetText(string.format("%d run%s", t.dungeonRuns, t.dungeonRuns == 1 and "" or "s"))
    page.kpiRaid.value:SetText(ns.FormatNumber(t.raidXP))
    page.kpiRaid.sub:SetText(string.format("%d run%s", t.raidRuns, t.raidRuns == 1 and "" or "s"))
    page.worldSummary:SetText(string.format(
        "Open World XP: %s   •   Mob Kill XP: %s   •   Discovery/Other XP: %s   •   Logged Events: %s (Unlimited)",
        ns.FormatNumber(t.worldXP),
        ns.FormatNumber(t.killXP),
        ns.FormatNumber(t.otherXP),
        ns.FormatNumber(#(ns.db.events or {}))
    ))

    for _, row in ipairs(summaryRows) do row:Hide() end

    local list = {}
    for _, entry in pairs(t.byInstance) do
        table.insert(list, entry)
    end
    table.sort(list, function(a, b)
        return (a.totalXP or 0) > (b.totalXP or 0)
    end)

    if #list == 0 then
        page.emptyText:Show()
        page.scrollChild:SetHeight(60)
        return
    end
    page.emptyText:Hide()

    local width = math.max(250, page.scrollFrame:GetWidth() - 10)
    local y = 0
    for i, entry in ipairs(list) do
        local row = summaryRows[i]
        if not row then
            row = CreateFrame("Frame", nil, page.scrollChild, BACKDROP_TEMPLATE)
            row:SetHeight(32)
            ApplyBackdrop(row, C.panel, { 0.18, 0.20, 0.26, 0.7 })

            row.name = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
            row.name:SetPoint("LEFT", 10, 0)
            row.name:SetWidth(220)
            row.name:SetJustifyH("LEFT")

            row.runs = CreateLabel(row, "GameFontNormalSmall", "", C.muted)
            row.runs:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
            row.runs:SetWidth(75)

            row.total = CreateLabel(row, "GameFontNormalSmall", "", C.accent)
            row.total:SetPoint("LEFT", row.runs, "RIGHT", 6, 0)
            row.total:SetWidth(110)

            row.avg = CreateLabel(row, "GameFontNormalSmall", "", C.text)
            row.avg:SetPoint("LEFT", row.total, "RIGHT", 6, 0)
            row.avg:SetWidth(110)

            row.rate = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
            row.rate:SetPoint("RIGHT", -10, 0)

            summaryRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", page.scrollChild, "TOPLEFT", 0, -y)
        row:SetWidth(width)

        local isRaid = (entry.instanceType == "raid")
        local col = isRaid and C.raidHex or C.dungeonHex
        local avgXP = entry.runs > 0 and math.floor(entry.totalXP / entry.runs) or 0
        row.name:SetText(string.format("|c%s%s|r  %s", col, isRaid and "[R]" or "[D]", entry.name))
        row.runs:SetText(string.format("%d run%s", entry.runs, entry.runs == 1 and "" or "s"))
        row.total:SetText(ns.FormatNumber(entry.totalXP) .. " XP")
        row.avg:SetText("Avg: " .. ns.FormatNumber(avgXP))
        row.rate:SetText(ns.FormatXPPerHour(entry.totalXP, entry.totalDuration))

        row:Show()
        y = y + 35
    end
    page.scrollChild:SetWidth(width)
    page.scrollChild:SetHeight(math.max(40, y))
end

local function RefreshLiveBarChart()
    if not miniBar or not miniBar.chart then return end
    local segCount, _, currentXP = RenderProportionalXPBar(miniBar.chart, liveChartBars, liveChartBands, 2, 2)
    miniBar.chart.emptyText:SetShown(currentXP <= 0 and segCount == 0)
end

local function RefreshMiniBar()
    if not miniBar then return end
    if not ns.db.settings.showMiniBar then
        miniBar:Hide()
        return
    end
    miniBar:Show()

    local sess = ns.GetSessionStats()
    local _, ttlStr = ns.GetTimeToLevel()
    local rateStr = ns.FormatXPPerHour(sess.xp, sess.elapsed)

    if miniBar.leftPillText then
        miniBar.leftPillText:SetText(string.format("+ %s xp  %s", ns.FormatShortNumber(sess.xp), rateStr))
    end
    if miniBar.rightPillText then
        miniBar.rightPillText:SetText("Ding: " .. ttlStr)
    end
    if miniBar.grip then
        miniBar.grip:SetShown(not ns.db.settings.liveBarLocked)
    end

    RefreshLiveBarChart()
end

local function RefreshFooterControls()
    if not mainFrame then return end
    if mainFrame.groupBtn then
        mainFrame.groupBtn:SetActive(ns.db.settings.groupKills)
    end
    if mainFrame.hypBtn then
        mainFrame.hypBtn:SetActive(ns.db.settings.showHypotheticalXP)
    end
    if mainFrame.liveBarToggle then
        mainFrame.liveBarToggle.label:SetText(ns.db.settings.showMiniBar and "Live Bar: ON" or "Live Bar: OFF")
        mainFrame.liveBarToggle:SetActive(ns.db.settings.showMiniBar)
    end
    if mainFrame.lockBarToggle then
        mainFrame.lockBarToggle.label:SetText(ns.db.settings.liveBarLocked and "Bar Locked" or "Bar Unlocked")
        mainFrame.lockBarToggle:SetActive(ns.db.settings.liveBarLocked)
    end
    if mainFrame.minimapToggle then
        mainFrame.minimapToggle.label:SetText(ns.db.settings.showMinimapButton and "Minimap Icon: ON" or "Minimap Icon: OFF")
        mainFrame.minimapToggle:SetActive(ns.db.settings.showMinimapButton)
    end
end

local function CollectUniqueLevels(events)
    local seen = {}
    local levels = {}
    for _, ev in ipairs(events or {}) do
        local lvl = ev.level
        if lvl and not seen[lvl] then
            seen[lvl] = true
            table.insert(levels, lvl)
        end
    end
    table.sort(levels)
    return levels
end

local function RenderLevelButtons(parent, btnPool, levels, activeLevel, onSelect)
    for _, btn in ipairs(btnPool) do btn:Hide() end
    local x = 0
    for i, lvl in ipairs(levels) do
        local btn = btnPool[i]
        if not btn then
            btn = CreateStyledButton(parent, "", 48, 20)
            btnPool[i] = btn
        end
        btn.label:SetText("Lv " .. tostring(lvl))
        btn:SetActive(lvl == activeLevel)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
        btn:SetScript("OnClick", function() onSelect(lvl) end)
        btn:Show()
        x = x + 52
    end
    return #levels > 0
end

local function RenderPreviewBar(container, segPool, events, targetLevel, charMeta, onSegClick)
    for _, btn in ipairs(segPool) do btn:Hide() end
    if not container then return end
    local w = container:GetWidth() - 4
    local h = container:GetHeight() - 4
    if w < 20 or h < 4 then return end

    local lvlEvents = {}
    local maxXP = 1
    local curXP = 0
    local trackedSum = 0
    local canMerge = false
    for _, ev in ipairs(events or {}) do
        if ev.level == targetLevel and (ev.kind == "quest" or ev.kind == "kill" or ev.kind == "other") and (ev.xp or 0) > 0 then
            local prev = lvlEvents[#lvlEvents]
            if ev.kind == "kill" and canMerge and prev and prev.kind == "kill" and prev.runId == ev.runId and prev.instanceType == ev.instanceType then
                prev.xp = prev.xp + ev.xp
                prev.count = (prev.count or 1) + 1
                prev.lastSource = ev.sourceName or prev.lastSource
                table.insert(prev.rawEvents, ev)
            else
                table.insert(lvlEvents, {
                    kind = ev.kind,
                    xp = ev.xp,
                    runId = ev.runId,
                    instanceType = ev.instanceType,
                    questTitle = ev.questTitle,
                    sourceName = ev.sourceName,
                    lastSource = ev.sourceName,
                    zone = ev.zone,
                    count = 1,
                    rawEvents = { ev },
                })
            end
            canMerge = (ev.kind == "kill")
            trackedSum = trackedSum + ev.xp
            if ev.maxXP and ev.maxXP > maxXP then maxXP = ev.maxXP end
            if ev.xpAfter and ev.xpAfter >= curXP then curXP = ev.xpAfter end
        elseif ev.level == targetLevel and (ev.kind == "instance_enter" or ev.kind == "instance_exit" or ev.kind == "boss") then
            canMerge = false
        end
    end
    if curXP <= 0 then curXP = trackedSum end
    if maxXP < curXP then maxXP = curXP end
    if maxXP <= 0 then maxXP = 1 end

    local drawList = {}
    local scaleFactor = 1.0
    if trackedSum < curXP then
        table.insert(drawList, { isPrior = true, xp = curXP - trackedSum })
    elseif trackedSum > curXP and trackedSum > 0 then
        scaleFactor = curXP / trackedSum
    end
    for _, seg in ipairs(lvlEvents) do
        table.insert(drawList, seg)
    end

    local cumXP = 0
    local idx = 0
    for _, seg in ipairs(drawList) do
        local eff = seg.isPrior and seg.xp or (seg.xp * scaleFactor)
        local x0 = math.floor((cumXP / maxXP) * w + 0.5)
        cumXP = cumXP + eff
        local x1 = math.floor((cumXP / maxXP) * w + 0.5)
        local sw = x1 - x0
        if sw > 0 then
            idx = idx + 1
            local b = segPool[idx]
            if not b then
                b = CreateFrame("Button", nil, container)
                b.tex = b:CreateTexture(nil, "ARTWORK")
                b.tex:SetAllPoints()
                b:SetScript("OnEnter", function(self)
                    local s = self.segData
                    if not s then return end
                    GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    GameTooltip:ClearLines()
                    if s.isPrior then
                        GameTooltip:AddLine("Prior XP (untracked)", C.muted[1], C.muted[2], C.muted[3])
                        GameTooltip:AddLine(ns.FormatNumber(s.xp) .. " XP", 1, 1, 1)
                    else
                        local title = (s.kind == "quest") and ("Quest: " .. (s.questTitle or "Quest"))
                            or ((s.count or 1) > 1 and string.format("%d× Mob Kills", s.count) or (s.lastSource or s.sourceName or "XP Gain"))
                        GameTooltip:AddLine(title, s.kind == "quest" and C.quest[1] or C.accent[1], s.kind == "quest" and C.quest[2] or C.accent[2], s.kind == "quest" and C.quest[3] or C.accent[3])
                        GameTooltip:AddLine(string.format("+%s XP (%.1f%%)", ns.FormatNumber(s.xp or 0), ((s.xp or 0) / maxXP) * 100), 1, 1, 1)
                        if s.zone then GameTooltip:AddLine(s.zone, C.muted[1], C.muted[2], C.muted[3]) end
                        GameTooltip:AddLine("Click to filter events below", C.muted[1], C.muted[2], C.muted[3])
                    end
                    GameTooltip:Show()
                end)
                b:SetScript("OnLeave", function() GameTooltip:Hide() end)
                segPool[idx] = b
            end
            b.segData = seg
            local col = C.accent
            if seg.isPrior then
                col = { 0.30, 0.34, 0.42 }
            elseif seg.kind == "quest" then
                col = C.quest
            elseif seg.kind == "other" then
                col = C.other
            elseif seg.instanceType == "raid" then
                col = C.raid
            elseif seg.instanceType == "party" then
                col = C.dungeon
            end
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 2 + x0, 2)
            b:SetSize(sw, h)
            b.tex:SetColorTexture(col[1], col[2], col[3], seg.isPrior and 0.7 or 0.94)
            b:SetScript("OnClick", function(self)
                if not self.segData or self.segData.isPrior or not onSegClick then return end
                onSegClick(self.segData)
            end)
            b:Show()
        end
    end

    if container.label then
        local pct = math.min(100, (curXP / maxXP) * 100)
        container.label:SetText(string.format(
            "Lv %s  •  %s / %s XP (%.1f%%)",
            tostring(targetLevel or (charMeta and charMeta.level) or "?"),
            ns.FormatShortNumber(curXP),
            ns.FormatShortNumber(maxXP),
            pct
        ))
    end
end

local function RefreshOldDataTab()
    if not mainFrame or not mainFrame.oldDataPage then return end
    local page = mainFrame.oldDataPage

    for _, r in ipairs(backupRows) do r:Hide() end
    for _, r in ipairs(backupDetailRows) do r:Hide() end
    for _, b in ipairs(backupLevelBtns) do b:Hide() end

    local backups = ns.db.backups or {}
    if #backups == 0 then
        page.emptyBackups:Show()
        page.detailEmpty:Show()
        page.detailTitle:SetText("BACKUP CONTENTS (READ-ONLY)")
        page.backupScrollChild:SetHeight(40)
        page.detailScrollChild:SetHeight(40)
        return
    end
    page.emptyBackups:Hide()

    local bw = math.max(200, page.backupScrollFrame:GetWidth() - 8)
    local by = 0
    local selectedBackup = nil

    for i = #backups, 1, -1 do
        local bk = backups[i]
        if bk.id == selectedBackupId then
            selectedBackup = bk
        end
        local idx = #backups - i + 1
        local row = backupRows[idx]
        if not row then
            row = CreateFrame("Frame", nil, page.backupScrollChild, BACKDROP_TEMPLATE)
            row:SetHeight(34)
            ApplyBackdrop(row, C.panel, { 0.18, 0.20, 0.26, 0.75 })

            row.label = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
            row.label:SetPoint("LEFT", 10, 0)
            row.label:SetWidth(220)
            row.label:SetJustifyH("LEFT")

            row.meta = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
            row.meta:SetPoint("LEFT", row.label, "RIGHT", 6, 0)
            row.meta:SetWidth(230)
            row.meta:SetJustifyH("LEFT")

            row.viewBtn = CreateStyledButton(row, "View", 56, 22)
            row.viewBtn:SetPoint("RIGHT", -40, 0)

            row.delBtn = CreateStyledButton(row, "X", 26, 22)
            row.delBtn:SetPoint("RIGHT", -8, 0)
            AttachTooltip(row.delBtn, "Deselect Backup", "Closes this backup view. Backups are never deleted.")

            backupRows[idx] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", page.backupScrollChild, "TOPLEFT", 0, -by)
        row:SetWidth(bw)
        row.label:SetText(string.format("#%d  %s", bk.id or idx, bk.label or ns.FormatDateTime(bk.createdAt)))
        row.meta:SetText(string.format("%d events  •  %d runs  •  %s XP", bk.eventCount or #(bk.events or {}), bk.runCount or #(bk.runs or {}), ns.FormatNumber(bk.totalXP or 0)))
        row.viewBtn:SetActive(selectedBackupId == bk.id)
        row.viewBtn:SetScript("OnClick", function()
            selectedBackupId = bk.id
            selectedBackupLevel = nil
            selectedBackupSegIds = nil
            RefreshOldDataTab()
        end)
        row.delBtn:SetShown(selectedBackupId == bk.id)
        row.delBtn:SetScript("OnClick", function()
            selectedBackupId = nil
            selectedBackupLevel = nil
            selectedBackupSegIds = nil
            RefreshOldDataTab()
        end)
        row:Show()
        by = by + 37
    end
    page.backupScrollChild:SetWidth(bw)
    page.backupScrollChild:SetHeight(math.max(40, by))

    if not selectedBackup then
        page.previewBar:Hide()
        page.clearSegBtn:Hide()
        page.detailTitle:SetText("SELECT A BACKUP TO INSPECT (READ-ONLY — LIVE DATA IS UNTOUCHED)")
        page.detailEmpty:Show()
        page.detailScrollChild:SetHeight(40)
        return
    end

    local allEvs = selectedBackup.events or {}
    local levels = CollectUniqueLevels(allEvs)
    if #levels > 0 then
        local found = false
        for _, lv in ipairs(levels) do
            if lv == selectedBackupLevel then found = true; break end
        end
        if not found then selectedBackupLevel = levels[#levels] end
    else
        selectedBackupLevel = nil
    end

    page.previewBar:Show()
    RenderPreviewBar(page.previewBar, backupPreviewSegs, allEvs, selectedBackupLevel, nil, function(seg)
        local ids = {}
        for _, rEv in ipairs(seg.rawEvents or {}) do
            if rEv.id then ids[rEv.id] = true end
        end
        selectedBackupSegIds = ids
        RefreshOldDataTab()
    end)
    page.clearSegBtn:SetShown(selectedBackupSegIds ~= nil)

    RenderLevelButtons(page.levelBar, backupLevelBtns, levels, selectedBackupLevel, function(lvl)
        selectedBackupLevel = lvl
        selectedBackupSegIds = nil
        RefreshOldDataTab()
    end)

    local dw = math.max(200, page.detailScrollFrame:GetWidth() - 8)
    local dy = 0
    local rIdx = 0
    for i = #allEvs, 1, -1 do
        local ev = allEvs[i]
        local matchLevel = (selectedBackupLevel == nil or ev.level == selectedBackupLevel)
        local matchSeg = (selectedBackupSegIds == nil or (ev.id and selectedBackupSegIds[ev.id]))
        if matchLevel and matchSeg then
            rIdx = rIdx + 1
            local row = backupDetailRows[rIdx]
            if not row then
                row = CreateFrame("Frame", nil, page.detailScrollChild)
                row:SetHeight(20)
                row.ts = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
                row.ts:SetPoint("LEFT", 4, 0)
                row.ts:SetWidth(112)
                row.desc = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
                row.desc:SetPoint("LEFT", row.ts, "RIGHT", 6, 0)
                row.desc:SetPoint("RIGHT", row, "RIGHT", -96, 0)
                row.desc:SetJustifyH("LEFT")
                if row.desc.SetWordWrap then row.desc:SetWordWrap(false) end
                row.xp = CreateLabel(row, "GameFontNormalSmall", "", C.accent)
                row.xp:SetPoint("RIGHT", -6, 0)
                row.xp:SetJustifyH("RIGHT")
                backupDetailRows[rIdx] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", page.detailScrollChild, "TOPLEFT", 0, -dy)
            row:SetWidth(dw)
            row.ts:SetText(ns.FormatDateTime(ev.ts))
            local label = ev.questTitle or ev.sourceName or ev.bossName or (ev.kind == "instance_enter" and ("Entered " .. (ev.instanceName or ""))) or (ev.kind == "instance_exit" and ("Finished " .. (ev.instanceName or ""))) or (ev.kind == "levelup" and ("Level Up -> " .. tostring(ev.newLevel or ev.level or ""))) or (ev.kind or "XP")
            row.desc:SetText(label .. "  (" .. (ev.zone or "") .. ")")
            row.xp:SetText((ev.xp or 0) > 0 and ("+" .. ns.FormatNumber(ev.xp) .. " XP") or "")
            row:Show()
            dy = dy + 21
        end
    end

    page.detailEmpty:SetShown(rIdx == 0)
    page.detailTitle:SetText(string.format(
        "|c%sREAD-ONLY BACKUP #%d|r  •  Lv %s  (%d event%s shown)",
        C.questHex,
        selectedBackup.id or 0,
        tostring(selectedBackupLevel or "?"),
        rIdx,
        rIdx == 1 and "" or "s"
    ))
    page.detailScrollChild:SetWidth(dw)
    page.detailScrollChild:SetHeight(math.max(40, dy))
end

local function RefreshAllCharsTab()
    if not mainFrame or not mainFrame.allCharsPage then return end
    local page = mainFrame.allCharsPage

    for _, r in ipairs(charRows) do r:Hide() end
    for _, r in ipairs(charDetailRows) do r:Hide() end
    for _, b in ipairs(charLevelBtns) do b:Hide() end

    local charsTable = (XPTimelineAccountDB and XPTimelineAccountDB.characters) or {}
    local list = {}
    local totalAllXP = 0
    local totalAllRuns = 0
    for key, data in pairs(charsTable) do
        local cXP = 0
        for _, ev in ipairs(data.events or {}) do
            if ev.kind == "quest" or ev.kind == "kill" or ev.kind == "other" then
                cXP = cXP + (ev.xp or 0)
            end
        end
        local cRuns = #(data.runs or {})
        totalAllXP = totalAllXP + cXP
        totalAllRuns = totalAllRuns + cRuns
        table.insert(list, {
            key = key,
            data = data,
            xp = cXP,
            runs = cRuns,
            events = #(data.events or {}),
            lastLogin = (data.meta and data.meta.lastLogin) or 0,
        })
    end
    table.sort(list, function(a, b) return a.xp > b.xp end)

    page.headerSummary:SetText(string.format(
        "%d character%s  •  Account Total: %s XP  •  %d total runs",
        #list, #list == 1 and "" or "s",
        ns.FormatNumber(totalAllXP),
        totalAllRuns
    ))
    page.showAllBtn:SetShown(selectedCharKey ~= nil)

    local cw = math.max(200, page.charScrollFrame:GetWidth() - 8)
    local cy = 0
    local activeEntry = nil
    for i, item in ipairs(list) do
        if selectedCharKey == item.key then
            activeEntry = item
        end
        local row = charRows[i]
        if not row then
            row = CreateFrame("Button", nil, page.charScrollChild, BACKDROP_TEMPLATE)
            row:SetHeight(32)
            ApplyBackdrop(row, C.panel, { 0.18, 0.20, 0.26, 0.75 })

            row.name = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
            row.name:SetPoint("LEFT", 10, 0)
            row.name:SetWidth(210)
            row.name:SetJustifyH("LEFT")

            row.meta = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
            row.meta:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
            row.meta:SetWidth(210)
            row.meta:SetJustifyH("LEFT")

            row.xp = CreateLabel(row, "GameFontNormalSmall", "", C.accent)
            row.xp:SetPoint("RIGHT", -10, 0)
            row.xp:SetJustifyH("RIGHT")

            charRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", page.charScrollChild, "TOPLEFT", 0, -cy)
        row:SetWidth(cw)

        local isSelected = (selectedCharKey == item.key)
        row:SetBackdropColor(isSelected and 0.08 or C.panel[1], isSelected and 0.22 or C.panel[2], isSelected and 0.22 or C.panel[3], 0.96)
        local m = item.data.meta or {}
        local lvl = m.level and ("Lv " .. tostring(m.level)) or "Lv ?"
        local cls = m.class and m.class ~= "" and m.class or ""
        local curTag = (item.key == ns.charKey) and (" |c" .. C.accentHex .. "(Current)|r") or ""
        row.name:SetText(item.key .. curTag)
        row.meta:SetText(string.format("%s %s  •  %d runs  •  %d events", lvl, cls, item.runs, item.events))
        row.xp:SetText(ns.FormatNumber(item.xp) .. " XP")
        row:SetScript("OnClick", function()
            selectedCharKey = item.key
            selectedCharLevel = nil
            selectedCharSegIds = nil
            RefreshAllCharsTab()
        end)
        row:Show()
        cy = cy + 35
    end
    page.charScrollChild:SetWidth(cw)
    page.charScrollChild:SetHeight(math.max(40, cy))

    -- Lower detail pane: character's live-bar preview + level buttons + filtered event list
    local dw = math.max(200, page.detailScrollFrame:GetWidth() - 8)
    local dy = 0
    if activeEntry then
        local allEvs = activeEntry.data.events or {}
        local levels = CollectUniqueLevels(allEvs)
        if #levels > 0 then
            local found = false
            for _, lv in ipairs(levels) do
                if lv == selectedCharLevel then found = true; break end
            end
            if not found then selectedCharLevel = levels[#levels] end
        else
            selectedCharLevel = nil
        end

        page.previewBar:Show()
        RenderPreviewBar(page.previewBar, charPreviewSegs, allEvs, selectedCharLevel, activeEntry.data.meta, function(seg)
            local ids = {}
            for _, rEv in ipairs(seg.rawEvents or {}) do
                if rEv.id then ids[rEv.id] = true end
            end
            selectedCharSegIds = ids
            RefreshAllCharsTab()
        end)
        page.clearSegBtn:SetShown(selectedCharSegIds ~= nil)

        RenderLevelButtons(page.levelBar, charLevelBtns, levels, selectedCharLevel, function(lvl)
            selectedCharLevel = lvl
            selectedCharSegIds = nil
            RefreshAllCharsTab()
        end)

        local rIdx = 0
        for i = #allEvs, 1, -1 do
            local ev = allEvs[i]
            local matchLevel = (selectedCharLevel == nil or ev.level == selectedCharLevel)
            local matchSeg = (selectedCharSegIds == nil or (ev.id and selectedCharSegIds[ev.id]))
            if matchLevel and matchSeg then
                rIdx = rIdx + 1
                local row = charDetailRows[rIdx]
                if not row then
                    row = CreateFrame("Frame", nil, page.detailScrollChild)
                    row:SetHeight(20)
                    row.ts = CreateLabel(row, "GameFontDisableSmall", "", C.muted)
                    row.ts:SetPoint("LEFT", 4, 0)
                    row.ts:SetWidth(112)
                    row.desc = CreateLabel(row, "GameFontHighlightSmall", "", C.text)
                    row.desc:SetPoint("LEFT", row.ts, "RIGHT", 6, 0)
                    row.desc:SetPoint("RIGHT", row, "RIGHT", -96, 0)
                    row.desc:SetJustifyH("LEFT")
                    if row.desc.SetWordWrap then row.desc:SetWordWrap(false) end
                    row.xp = CreateLabel(row, "GameFontNormalSmall", "", C.accent)
                    row.xp:SetPoint("RIGHT", -6, 0)
                    row.xp:SetJustifyH("RIGHT")
                    charDetailRows[rIdx] = row
                end
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", page.detailScrollChild, "TOPLEFT", 0, -dy)
                row:SetWidth(dw)
                row.ts:SetText(ns.FormatDateTime(ev.ts))
                local label = ev.questTitle or ev.sourceName or ev.bossName or (ev.kind == "instance_enter" and ("Entered " .. (ev.instanceName or ""))) or (ev.kind == "instance_exit" and ("Finished " .. (ev.instanceName or ""))) or (ev.kind == "levelup" and ("Level Up -> " .. tostring(ev.newLevel or ev.level or ""))) or (ev.kind or "XP")
                row.desc:SetText(label .. "  (" .. (ev.zone or "") .. ")")
                row.xp:SetText((ev.xp or 0) > 0 and ("+" .. ns.FormatNumber(ev.xp) .. " XP") or "")
                row:Show()
                dy = dy + 21
            end
        end
        page.detailTitle:SetText(string.format("FILTERED: %s  •  Lv %s  (%d event%s shown)", activeEntry.key, tostring(selectedCharLevel or "?"), rIdx, rIdx == 1 and "" or "s"))
        page.detailEmpty:SetShown(rIdx == 0)
    else
        page.previewBar:Hide()
        page.clearSegBtn:Hide()
        page.detailTitle:SetText("CLICK A CHARACTER ABOVE TO VIEW THEIR LIVE BAR AND LEVEL DATA")
        page.detailEmpty:Show()
    end
    page.detailScrollChild:SetWidth(dw)
    page.detailScrollChild:SetHeight(math.max(40, dy))
end

function ns.RefreshUI()
    RefreshMiniBar()
    if not mainFrame or not mainFrame:IsShown() then return end
    RefreshHeaderAndXPBar()
    RefreshFooterControls()
    if currentTab == "timeline" then
        RefreshTimelineTab()
    elseif currentTab == "runs" then
        RefreshRunsTab()
    elseif currentTab == "summary" then
        RefreshSummaryTab()
    elseif currentTab == "olddata" then
        RefreshOldDataTab()
    elseif currentTab == "allchars" then
        RefreshAllCharsTab()
    end
end

function ns.SwitchTab(tab)
    currentTab = tab or "timeline"
    if not mainFrame then return end

    mainFrame.timelinePage:SetShown(currentTab == "timeline")
    mainFrame.runsPage:SetShown(currentTab == "runs")
    mainFrame.summaryPage:SetShown(currentTab == "summary")
    if mainFrame.oldDataPage then mainFrame.oldDataPage:SetShown(currentTab == "olddata") end
    if mainFrame.allCharsPage then mainFrame.allCharsPage:SetShown(currentTab == "allchars") end

    for k, btn in pairs(mainFrame.tabButtons) do
        btn:SetActive(k == currentTab)
    end
    ns.RefreshUI()
end

function ns.ShowMainFrame(tab)
    if not mainFrame then return end
    mainFrame:Show()
    ns.SwitchTab(tab or currentTab)
end

function ns.ToggleMainFrame()
    if not mainFrame then return end
    if mainFrame:IsShown() then
        mainFrame:Hide()
    else
        mainFrame:Show()
        ns.RefreshUI()
    end
end

function ns.ToggleMiniBar()
    ns.db.settings.showMiniBar = not ns.db.settings.showMiniBar
    ns.RefreshUI()
end

function ns.ToggleLiveBarLock()
    ns.db.settings.liveBarLocked = not ns.db.settings.liveBarLocked
    ns.RefreshUI()
end

function ns.CenterMiniBarHorizontal()
    if not miniBar then return end
    local uiH = UIParent:GetHeight() or 768
    local centerY = miniBar:GetTop() and ((miniBar:GetTop() + miniBar:GetBottom()) / 2) or (uiH / 2)
    local offsetY = centerY - (uiH / 2)
    miniBar:ClearAllPoints()
    miniBar:SetPoint("CENTER", UIParent, "CENTER", 0, offsetY)
    ns.db.miniBar.point = "CENTER"
    ns.db.miniBar.relativePoint = "CENTER"
    ns.db.miniBar.x = 0
    ns.db.miniBar.y = offsetY
end

function ns.ToggleLiveBarMinimal()
    ns.db.settings.liveBarMinimal = not ns.db.settings.liveBarMinimal
    if miniBar and miniBar.UpdateLayout then
        miniBar.UpdateLayout()
    end
    ns.RefreshUI()
end

function ns.ToggleLiveBarBlizzardStyle()
    ns.db.settings.liveBarBlizzardStyle = not ns.db.settings.liveBarBlizzardStyle
    if miniBar and miniBar.ApplyBarStyle then
        miniBar.ApplyBarStyle()
    end
    ns.RefreshUI()
end

function ns.ToggleHypotheticalXP()
    ns.db.settings.showHypotheticalXP = not ns.db.settings.showHypotheticalXP
    ns.RefreshUI()
end

function ns.ToggleMinimapButton()
    ns.db.settings.showMinimapButton = not ns.db.settings.showMinimapButton
    if minimapButton then
        minimapButton:SetShown(ns.db.settings.showMinimapButton)
    end
    ns.RefreshUI()
end

local function CreateScrollArea(parent)
    local scrollFrame = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollFrame:SetScrollChild(scrollChild)
    scrollChild:SetSize(100, 100)
    return scrollFrame, scrollChild
end

local function BuildTimelinePage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 12, -96)
    page:SetPoint("BOTTOMRIGHT", -12, 42)

    -- Visual XP timeline strip
    local chart = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    chart:SetPoint("TOPLEFT", 0, 0)
    chart:SetPoint("TOPRIGHT", 0, 0)
    chart:SetHeight(76)
    ApplyBackdrop(chart, { 0.05, 0.06, 0.08, 0.96 }, C.border)

    local chartTitle = CreateLabel(chart, "GameFontDisableSmall", "LEVEL XP TIMELINE  (Amber: Quests  •  Blue: Dungeon  •  Orange: Raid  •  Teal: World  •  Gray: Prior)", C.muted)
    chartTitle:SetPoint("TOPLEFT", 8, -5)

    chart.rangeText = CreateLabel(chart, "GameFontDisableSmall", "", C.muted)
    chart.rangeText:SetPoint("TOPRIGHT", -8, -5)

    chart.emptyText = CreateLabel(chart, "GameFontDisableSmall", "Gain XP, turn in a quest, or enter a dungeon/raid to populate your timeline.", C.muted)
    chart.emptyText:SetPoint("CENTER", 0, -6)
    chart._filterListOnClick = true

    page.chart = chart

    -- Filter bar
    local filters = {
        { key = "all", label = "All", w = 48 },
        { key = "quest", label = "Quests", w = 62 },
        { key = "dungeon", label = "Dungeons", w = 74 },
        { key = "raid", label = "Raids", w = 56 },
        { key = "world", label = "World", w = 56 },
    }
    page.filterButtons = {}
    local fx = 0
    for _, f in ipairs(filters) do
        local btn = CreateStyledButton(page, f.label, f.w, 22, function()
            scopedRunId = nil
            scopedEventIds = nil
            scopedEventLabel = nil
            timelineFilter = f.key
            RefreshTimelineTab()
        end)
        btn:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", fx, -8)
        page.filterButtons[f.key] = btn
        fx = fx + f.w + 4
    end

    page.scopeBtn = CreateStyledButton(page, "", 130, 22, function()
        scopedRunId = nil
        scopedEventIds = nil
        scopedEventLabel = nil
        RefreshTimelineTab()
    end)
    page.scopeBtn:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", fx + 6, -8)
    page.scopeBtn:SetActive(true)
    page.scopeBtn:Hide()

    -- Scroll list
    local listBg = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    listBg:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -36)
    listBg:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    ApplyBackdrop(listBg, { 0.06, 0.07, 0.09, 0.90 }, C.border)

    local sf, sc = CreateScrollArea(listBg)
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -26, 6)
    page.scrollFrame = sf
    page.scrollChild = sc

    page.emptyText = CreateLabel(listBg, "GameFontNormal", "No matching XP events yet.", C.muted)
    page.emptyText:SetPoint("CENTER", 0, 0)

    return page
end

local function BuildRunsPage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 12, -96)
    page:SetPoint("BOTTOMRIGHT", -12, 42)
    page:Hide()

    local filters = {
        { key = "all", label = "All Runs", w = 70 },
        { key = "party", label = "Dungeons", w = 78 },
        { key = "raid", label = "Raids", w = 62 },
    }
    page.filterButtons = {}
    local fx = 0
    for _, f in ipairs(filters) do
        local btn = CreateStyledButton(page, f.label, f.w, 22, function()
            runsFilter = f.key
            RefreshRunsTab()
        end)
        btn:SetPoint("TOPLEFT", page, "TOPLEFT", fx, 0)
        page.filterButtons[f.key] = btn
        fx = fx + f.w + 4
    end

    local hint = CreateLabel(page, "GameFontDisableSmall", "Every dungeon and raid entered is tracked separately. Click 'Timeline' to inspect a run.", C.muted)
    hint:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -4)

    local listBg = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    listBg:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -28)
    listBg:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    ApplyBackdrop(listBg, { 0.06, 0.07, 0.09, 0.90 }, C.border)

    local sf, sc = CreateScrollArea(listBg)
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -26, 6)
    page.scrollFrame = sf
    page.scrollChild = sc

    page.emptyText = CreateLabel(listBg, "GameFontNormal", "No dungeons or raids recorded yet. Enter one to start tracking!", C.muted)
    page.emptyText:SetPoint("CENTER", 0, 0)

    return page
end

local function CreateKPICard(parent, title, color)
    local card = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    card:SetHeight(68)
    ApplyBackdrop(card, C.panel, C.border)

    card.accent = card:CreateTexture(nil, "ARTWORK")
    card.accent:SetPoint("TOPLEFT", 1, -1)
    card.accent:SetPoint("TOPRIGHT", -1, -1)
    card.accent:SetHeight(2)
    card.accent:SetColorTexture(color[1], color[2], color[3], 1)

    card.title = CreateLabel(card, "GameFontDisableSmall", title, C.muted)
    card.title:SetPoint("TOPLEFT", 10, -10)

    card.value = CreateLabel(card, "GameFontNormalLarge", "0", color)
    card.value:SetPoint("LEFT", 10, -2)

    card.sub = CreateLabel(card, "GameFontDisableSmall", "", C.muted)
    card.sub:SetPoint("BOTTOMLEFT", 10, 8)
    return card
end

local function BuildSummaryPage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 12, -96)
    page:SetPoint("BOTTOMRIGHT", -12, 42)
    page:Hide()

    page.kpiTotal = CreateKPICard(page, "TOTAL TRACKED XP", C.accent)
    page.kpiQuest = CreateKPICard(page, "QUEST XP", C.quest)
    page.kpiDungeon = CreateKPICard(page, "DUNGEON XP", C.dungeon)
    page.kpiRaid = CreateKPICard(page, "RAID XP", C.raid)

    local function LayoutKPIs()
        local w = page:GetWidth()
        if w <= 0 then return end
        local gap = 8
        local cardW = (w - gap * 3) / 4
        local cards = { page.kpiTotal, page.kpiQuest, page.kpiDungeon, page.kpiRaid }
        for i, card in ipairs(cards) do
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 1) * (cardW + gap), 0)
            card:SetWidth(cardW)
        end
    end
    page:SetScript("OnSizeChanged", LayoutKPIs)
    LayoutKPIs()

    page.worldSummary = CreateLabel(page, "GameFontNormalSmall", "", C.muted)
    page.worldSummary:SetPoint("TOPLEFT", page, "TOPLEFT", 2, -78)

    local header = CreateLabel(page, "GameFontHighlightSmall", "INSTANCE AVERAGES", C.text)
    header:SetPoint("TOPLEFT", page, "TOPLEFT", 2, -102)

    local listBg = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    listBg:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -120)
    listBg:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    ApplyBackdrop(listBg, { 0.06, 0.07, 0.09, 0.90 }, C.border)

    local sf, sc = CreateScrollArea(listBg)
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -26, 6)
    page.scrollFrame = sf
    page.scrollChild = sc

    page.emptyText = CreateLabel(listBg, "GameFontNormal", "No dungeon or raid runs recorded yet.", C.muted)
    page.emptyText:SetPoint("CENTER", 0, 0)

    return page
end

local function BuildOldDataPage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 12, -96)
    page:SetPoint("BOTTOMRIGHT", -12, 42)
    page:Hide()

    local header = CreateLabel(page, "GameFontHighlightSmall", "SAVED BACKUPS (CREATED AUTOMATICALLY ON RESET ALL DATA)", C.text)
    header:SetPoint("TOPLEFT", 2, 0)

    local listBg = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    listBg:SetPoint("TOPLEFT", 0, -18)
    listBg:SetPoint("TOPRIGHT", 0, -18)
    listBg:SetHeight(112)
    ApplyBackdrop(listBg, { 0.06, 0.07, 0.09, 0.90 }, C.border)

    local bsf, bsc = CreateScrollArea(listBg)
    bsf:SetPoint("TOPLEFT", 6, -6)
    bsf:SetPoint("BOTTOMRIGHT", -26, 6)
    page.backupScrollFrame = bsf
    page.backupScrollChild = bsc
    page.emptyBackups = CreateLabel(listBg, "GameFontNormalSmall", "No backups yet. Backups are created automatically when you click Reset All Data.", C.muted)
    page.emptyBackups:SetPoint("CENTER", 0, 0)

    page.detailTitle = CreateLabel(page, "GameFontHighlightSmall", "SELECT A BACKUP TO INSPECT (READ-ONLY — LIVE DATA IS UNTOUCHED)", C.quest)
    page.detailTitle:SetPoint("TOPLEFT", 2, -140)

    page.clearSegBtn = CreateStyledButton(page, "Show Level", 76, 18, function()
        selectedBackupSegIds = nil
        RefreshOldDataTab()
    end)
    page.clearSegBtn:SetPoint("TOPRIGHT", 0, -138)
    page.clearSegBtn:Hide()

    local previewBar = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    previewBar:SetPoint("TOPLEFT", 0, -156)
    previewBar:SetPoint("TOPRIGHT", 0, -156)
    previewBar:SetHeight(20)
    ApplyBackdrop(previewBar, { 0.05, 0.06, 0.08, 0.95 }, { 0.76, 0.62, 0.34, 0.90 })
    previewBar.label = CreateLabel(previewBar, "GameFontHighlightSmall", "", { 1, 1, 1, 0.95 })
    previewBar.label:SetPoint("CENTER", 0, 0)
    previewBar:Hide()
    page.previewBar = previewBar

    page.levelBar = CreateFrame("Frame", nil, page)
    page.levelBar:SetPoint("TOPLEFT", 0, -182)
    page.levelBar:SetPoint("TOPRIGHT", 0, -182)
    page.levelBar:SetHeight(22)

    local detailBg = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    detailBg:SetPoint("TOPLEFT", 0, -208)
    detailBg:SetPoint("BOTTOMRIGHT", 0, 0)
    ApplyBackdrop(detailBg, { 0.06, 0.07, 0.09, 0.90 }, C.border)

    local dsf, dsc = CreateScrollArea(detailBg)
    dsf:SetPoint("TOPLEFT", 6, -6)
    dsf:SetPoint("BOTTOMRIGHT", -26, 6)
    page.detailScrollFrame = dsf
    page.detailScrollChild = dsc
    page.detailEmpty = CreateLabel(detailBg, "GameFontNormalSmall", "No backup selected.", C.muted)
    page.detailEmpty:SetPoint("CENTER", 0, 0)

    return page
end

local function BuildAllCharsPage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 12, -96)
    page:SetPoint("BOTTOMRIGHT", -12, 42)
    page:Hide()

    page.headerSummary = CreateLabel(page, "GameFontHighlightSmall", "", C.text)
    page.headerSummary:SetPoint("TOPLEFT", 2, 0)

    page.showAllBtn = CreateStyledButton(page, "Clear Filter", 86, 20, function()
        selectedCharKey = nil
        selectedCharLevel = nil
        RefreshAllCharsTab()
    end)
    page.showAllBtn:SetPoint("TOPRIGHT", 0, 2)
    page.showAllBtn:Hide()

    local listBg = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    listBg:SetPoint("TOPLEFT", 0, -20)
    listBg:SetPoint("TOPRIGHT", 0, -20)
    listBg:SetHeight(112)
    ApplyBackdrop(listBg, { 0.06, 0.07, 0.09, 0.90 }, C.border)

    local csf, csc = CreateScrollArea(listBg)
    csf:SetPoint("TOPLEFT", 6, -6)
    csf:SetPoint("BOTTOMRIGHT", -26, 6)
    page.charScrollFrame = csf
    page.charScrollChild = csc

    page.detailTitle = CreateLabel(page, "GameFontHighlightSmall", "CLICK A CHARACTER ABOVE TO VIEW THEIR LIVE BAR AND LEVEL DATA", C.accent)
    page.detailTitle:SetPoint("TOPLEFT", 2, -140)

    page.clearSegBtn = CreateStyledButton(page, "Show Level", 76, 18, function()
        selectedCharSegIds = nil
        RefreshAllCharsTab()
    end)
    page.clearSegBtn:SetPoint("TOPRIGHT", 0, -138)
    page.clearSegBtn:Hide()

    -- Character's proportional XP live-bar preview
    local previewBar = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    previewBar:SetPoint("TOPLEFT", 0, -156)
    previewBar:SetPoint("TOPRIGHT", 0, -156)
    previewBar:SetHeight(20)
    ApplyBackdrop(previewBar, { 0.05, 0.06, 0.08, 0.95 }, { 0.76, 0.62, 0.34, 0.90 })
    previewBar.label = CreateLabel(previewBar, "GameFontHighlightSmall", "", { 1, 1, 1, 0.95 })
    previewBar.label:SetPoint("CENTER", 0, 0)
    previewBar:Hide()
    page.previewBar = previewBar

    page.levelBar = CreateFrame("Frame", nil, page)
    page.levelBar:SetPoint("TOPLEFT", 0, -182)
    page.levelBar:SetPoint("TOPRIGHT", 0, -182)
    page.levelBar:SetHeight(22)

    local detailBg = CreateFrame("Frame", nil, page, BACKDROP_TEMPLATE)
    detailBg:SetPoint("TOPLEFT", 0, -208)
    detailBg:SetPoint("BOTTOMRIGHT", 0, 0)
    ApplyBackdrop(detailBg, { 0.06, 0.07, 0.09, 0.90 }, C.border)

    local dsf, dsc = CreateScrollArea(detailBg)
    dsf:SetPoint("TOPLEFT", 6, -6)
    dsf:SetPoint("BOTTOMRIGHT", -26, 6)
    page.detailScrollFrame = dsf
    page.detailScrollChild = dsc
    page.detailEmpty = CreateLabel(detailBg, "GameFontNormalSmall", "Select a character above to view their XP timeline events.", C.muted)
    page.detailEmpty:SetPoint("CENTER", 0, 0)

    return page
end

local function BuildMainFrame()
    local f = CreateFrame("Frame", "XPTimelineMainFrame", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(ns.db.frame.width or 760, ns.db.frame.height or 540)
    f:SetPoint(
        ns.db.frame.point or "CENTER",
        UIParent,
        ns.db.frame.relativePoint or "CENTER",
        ns.db.frame.x or 0,
        ns.db.frame.y or 0
    )
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(100)
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(620, 420, 1200, 900)
    elseif f.SetMinResize then
        f:SetMinResize(620, 420)
    end
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.frame.point = point
        ns.db.frame.relativePoint = relPoint
        ns.db.frame.x = x
        ns.db.frame.y = y
    end)
    ApplyBackdrop(f, C.bg, C.border)
    f:Hide()

    tinsert(UISpecialFrames, "XPTimelineMainFrame")

    -- Top accent strip
    local topStrip = f:CreateTexture(nil, "ARTWORK")
    topStrip:SetPoint("TOPLEFT", 1, -1)
    topStrip:SetPoint("TOPRIGHT", -1, -1)
    topStrip:SetHeight(2)
    topStrip:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)

    -- Title with custom addon icon
    local iconTex = f:CreateTexture(nil, "ARTWORK")
    iconTex:SetSize(22, 22)
    iconTex:SetPoint("TOPLEFT", 12, -9)
    iconTex:SetTexture(ns.ICON_PATH)

    local title = CreateLabel(f, "GameFontNormalLarge", "|c" .. C.accentHex .. "XP|r Timeline", C.text)
    title:SetPoint("LEFT", iconTex, "RIGHT", 7, 0)

    local authorSub = CreateLabel(f, "GameFontDisableSmall", "by Kornilio Tribalis", C.muted)
    authorSub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 6, 1)

    -- Active dungeon/raid pill badge
    f.activeBadgeFrame = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    f.activeBadgeFrame:SetHeight(22)
    f.activeBadgeFrame:SetWidth(240)
    f.activeBadgeFrame:SetPoint("LEFT", authorSub, "RIGHT", 12, 1)
    ApplyBackdrop(f.activeBadgeFrame, { 0.08, 0.14, 0.22, 0.95 }, C.dungeon)
    f.activeBadge = CreateLabel(f.activeBadgeFrame, "GameFontNormalSmall", "", C.text)
    f.activeBadge:SetPoint("CENTER", 0, 0)
    f.activeBadgeFrame:Hide()

    -- Close & top-right action buttons (Hyp. Quest XP & Group Kills)
    local closeBtn = CreateStyledButton(f, "X", 24, 22, function() f:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -9)

    f.groupBtn = CreateStyledButton(f, "Group Kills", 80, 22, function()
        ns.db.settings.groupKills = not ns.db.settings.groupKills
        ns.RefreshUI()
    end)
    f.groupBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    AttachTooltip(f.groupBtn, "Group Kills", "Combine consecutive mob kills with nothing else in between into a single session.")

    f.hypBtn = CreateStyledButton(f, "Hyp. Quest XP", 94, 22, function()
        ns.ToggleHypotheticalXP()
    end)
    f.hypBtn:SetPoint("RIGHT", f.groupBtn, "LEFT", -4, 0)
    AttachTooltip(f.hypBtn, "Hypothetical Quest XP", "Preview the XP you would gain if you turned in all currently completed quests in your quest log.")

    local centerBarBtn = CreateStyledButton(f, "Center Bar", 76, 22, function()
        if ns.CenterMiniBarHorizontal then
            ns.CenterMiniBarHorizontal()
        end
    end)
    centerBarBtn:SetPoint("RIGHT", f.hypBtn, "LEFT", -4, 0)
    AttachTooltip(centerBarBtn, "Center Bar", "Snap the Live Timeline Bar to the horizontal center of the screen without changing its vertical height.")

    -- Live XP bar
    f.xpBar = CreateFrame("StatusBar", nil, f, BACKDROP_TEMPLATE)
    f.xpBar:SetPoint("TOPLEFT", 12, -38)
    f.xpBar:SetPoint("TOPRIGHT", -12, -38)
    f.xpBar:SetHeight(18)
    f.xpBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    f.xpBar:SetStatusBarColor(C.accent[1], C.accent[2], C.accent[3], 0.55)
    ApplyBackdrop(f.xpBar, { 0.06, 0.07, 0.10, 0.95 }, C.border)

    f.xpBarHyp = f.xpBar:CreateTexture(nil, "ARTWORK", nil, 1)
    f.xpBarHyp:SetColorTexture(0.32, 0.72, 0.28, 0.65)
    f.xpBarHyp:Hide()

    f.xpText = CreateLabel(f.xpBar, "GameFontHighlightSmall", "", C.text)
    f.xpText:SetPoint("CENTER", 0, 0)

    -- Tabs
    f.tabButtons = {}
    local tabs = {
        { key = "timeline", label = "Timeline", w = 80 },
        { key = "runs", label = "Dungeons & Raids", w = 124 },
        { key = "summary", label = "Summary", w = 80 },
        { key = "olddata", label = "Old Data", w = 78 },
        { key = "allchars", label = "All Characters", w = 104 },
    }
    local tx = 12
    for _, t in ipairs(tabs) do
        local btn = CreateStyledButton(f, t.label, t.w, 24, function()
            ns.SwitchTab(t.key)
        end)
        btn:SetPoint("TOPLEFT", 12 + (tx - 12), -64)
        f.tabButtons[t.key] = btn
        tx = tx + t.w + 6
    end

    f.timelinePage = BuildTimelinePage(f)
    f.runsPage = BuildRunsPage(f)
    f.summaryPage = BuildSummaryPage(f)
    f.oldDataPage = BuildOldDataPage(f)
    f.allCharsPage = BuildAllCharsPage(f)

    -- Shared bottom controls bar visible on ALL views
    f.liveBarToggle = CreateStyledButton(f, "Live Bar: OFF", 104, 24, function()
        ns.ToggleMiniBar()
    end)
    f.liveBarToggle:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
    AttachTooltip(f.liveBarToggle, "Live Timeline Bar", "Show or hide the minimal floating XP Timeline Bar on your screen.")

    f.lockBarToggle = CreateStyledButton(f, "Bar Unlocked", 98, 24, function()
        ns.ToggleLiveBarLock()
    end)
    f.lockBarToggle:SetPoint("LEFT", f.liveBarToggle, "RIGHT", 6, 0)
    AttachTooltip(f.lockBarToggle, "Lock / Unlock Bar", "Lock or unlock dragging and horizontal resizing on the Live Timeline Bar.")

    f.minimapToggle = CreateStyledButton(f, "Minimap Icon: ON", 118, 24, function()
        ns.ToggleMinimapButton()
    end)
    f.minimapToggle:SetPoint("LEFT", f.lockBarToggle, "RIGHT", 6, 0)
    AttachTooltip(f.minimapToggle, "Minimap Icon", "Show or hide the XPTimeline icon around the outside edge of your minimap.")

    local clearBtn = CreateStyledButton(f, "Reset All Data", 108, 24, function()
        StaticPopup_Show("XPTIMELINE_CONFIRM_RESET")
    end)
    clearBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 10)
    AttachTooltip(clearBtn, "Reset All Data", "Resets live XP tracking data for this character. An automatic read-only backup is saved in the 'Old Data' tab before anything is cleared.")

    local exportBtn = CreateStyledButton(f, "Export Data (CSV/JSON)", 148, 24, function()
        ns.ShowExportFrame("events_csv")
    end)
    exportBtn:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)
    AttachTooltip(exportBtn, "Export Data", "Open a copyable CSV or JSON export of all logged events and dungeon/raid runs.")

    -- Resize grip
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function()
        -- Anchor to TOPLEFT at exact current screen position so StartSizing('BOTTOMRIGHT') never jumps!
        local left = f:GetLeft()
        local top = f:GetTop()
        local uiTop = UIParent:GetTop()
        if left and top and uiTop then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, top - uiTop)
        end
        f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        local point, _, relPoint, x, y = f:GetPoint()
        ns.db.frame.point = point
        ns.db.frame.relativePoint = relPoint
        ns.db.frame.x = x
        ns.db.frame.y = y
        ns.db.frame.width = f:GetWidth()
        ns.db.frame.height = f:GetHeight()
        ns.RefreshUI()
    end)

    f:SetScript("OnSizeChanged", function()
        if f:IsShown() then
            ns.RefreshUI()
        end
    end)

    return f
end

local function BuildMiniBar()
    local b = CreateFrame("Frame", "XPTimelineMiniBar", UIParent)
    b:SetSize(ns.db.miniBar.width or 640, 22)
    b:SetPoint(
        ns.db.miniBar.point or "TOP",
        UIParent,
        ns.db.miniBar.relativePoint or "TOP",
        ns.db.miniBar.x or 0,
        ns.db.miniBar.y or -80
    )
    b:SetFrameStrata("MEDIUM")
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:SetResizable(true)
    if b.SetResizeBounds then
        b:SetResizeBounds(380, 22, 1400, 22)
    elseif b.SetMinResize then
        b:SetMinResize(380, 22)
    end
    b:EnableMouse(true)
    b:RegisterForDrag("LeftButton")

    local function SavePos()
        local point, _, relPoint, x, y = b:GetPoint()
        ns.db.miniBar.point = point
        ns.db.miniBar.relativePoint = relPoint
        ns.db.miniBar.x = x
        ns.db.miniBar.y = y
    end
    b._SavePos = SavePos

    b:SetScript("OnDragStart", function(self)
        if not ns.db.settings.liveBarLocked then
            self:StartMoving()
        end
    end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePos()
    end)
    b:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            ns.ShowMainFrame("summary")
        end
    end)

    -- Unified transparent rounded gold capsule: [ + X xp  Y/hr | XP Timeline Bar | Ding: TTL ]
    local capsule = CreateFrame("Frame", nil, b)
    capsule:SetAllPoints()
    b.capsule = capsule

    -- Left & right rounded gold end caps (transparent interior!)
    local capL = capsule:CreateTexture(nil, "OVERLAY", nil, 5)
    capL:SetPoint("TOPLEFT", 0, 0)
    capL:SetPoint("BOTTOMLEFT", 0, 0)
    capL:SetWidth(20)
    capL:SetTexture(ns.MEDIA_PATH .. "bar_cap_left")

    local capR = capsule:CreateTexture(nil, "OVERLAY", nil, 5)
    capR:SetPoint("TOPRIGHT", 0, 0)
    capR:SetPoint("BOTTOMRIGHT", 0, 0)
    capR:SetWidth(20)
    capR:SetTexture(ns.MEDIA_PATH .. "bar_cap_right")

    -- Left pill text centered inside left section (+ 662 xp  1.24k/hr)
    b.leftPillText = capsule:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.leftPillText:SetPoint("LEFT", capsule, "LEFT", 8, 0)
    b.leftPillText:SetWidth(114)
    b.leftPillText:SetJustifyH("CENTER")
    b.leftPillText:SetTextColor(1, 1, 1, 1)
    if b.leftPillText.SetShadowOffset then b.leftPillText:SetShadowOffset(1, -1) end
    if b.leftPillText.SetWordWrap then b.leftPillText:SetWordWrap(false) end

    -- Right pill text centered inside right section (Ding: 35h 47m 58s)
    b.rightPillText = capsule:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.rightPillText:SetPoint("RIGHT", capsule, "RIGHT", -8, 0)
    b.rightPillText:SetWidth(120)
    b.rightPillText:SetJustifyH("CENTER")
    b.rightPillText:SetTextColor(1, 1, 1, 1)
    if b.rightPillText.SetShadowOffset then b.rightPillText:SetShadowOffset(1, -1) end
    if b.rightPillText.SetWordWrap then b.rightPillText:SetWordWrap(false) end

    -- Center proportional XP timeline track (tucked seamlessly under the curved gold dividers — zero gap!)
    local chart = CreateFrame("Frame", nil, capsule)
    chart:SetPoint("TOPLEFT", capsule, "TOPLEFT", 120, -2)
    chart:SetPoint("BOTTOMRIGHT", capsule, "BOTTOMRIGHT", -126, 2)
    chart.emptyText = CreateLabel(chart, "GameFontDisableSmall", "", C.muted)
    chart.emptyText:SetPoint("CENTER", 0, 0)
    chart._fullBleed = true
    chart._dragTarget = b
    b.chart = chart

    -- Gold metallic middle top/bottom border drawn OVER segment edges
    local midBorder = capsule:CreateTexture(nil, "OVERLAY", nil, 5)
    midBorder:SetPoint("TOPLEFT", 14, 0)
    midBorder:SetPoint("BOTTOMRIGHT", -14, 0)
    midBorder:SetTexture(ns.MEDIA_PATH .. "bar_mid")

    -- Curved gold bevel dividers flanking the XP bar track (mirrored horizontally, drawn ON TOP of segment edges)
    local divL = capsule:CreateTexture(nil, "OVERLAY", nil, 6)
    divL:SetPoint("TOPLEFT", chart, "TOPLEFT", -4, 2)
    divL:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", -4, -2)
    divL:SetWidth(12)
    divL:SetTexture(ns.MEDIA_PATH .. "bar_divider")
    divL:SetTexCoord(1, 0, 0, 1)

    local divR = capsule:CreateTexture(nil, "OVERLAY", nil, 6)
    divR:SetPoint("TOPRIGHT", chart, "TOPRIGHT", 4, 2)
    divR:SetPoint("BOTTOMRIGHT", chart, "BOTTOMRIGHT", 4, -2)
    divR:SetWidth(12)
    divR:SetTexture(ns.MEDIA_PATH .. "bar_divider")
    divR:SetTexCoord(0, 1, 0, 1)

    -- Horizontal-only resize grip on the right edge
    local grip = CreateFrame("Button", nil, b)
    grip:SetSize(10, 18)
    grip:SetPoint("RIGHT", b, "RIGHT", 4, 0)
    grip:SetFrameLevel(capsule:GetFrameLevel() + 12)
    local gripTex = grip:CreateTexture(nil, "OVERLAY")
    gripTex:SetSize(2, 10)
    gripTex:SetPoint("CENTER", 0, 0)
    gripTex:SetColorTexture(0.95, 0.84, 0.52, 0.55)
    grip:SetScript("OnEnter", function(self)
        gripTex:SetColorTexture(1, 0.95, 0.7, 1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Drag to resize width")
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        gripTex:SetColorTexture(0.95, 0.84, 0.52, 0.55)
        GameTooltip:Hide()
    end)
    grip:SetScript("OnMouseDown", function()
        if not ns.db.settings.liveBarLocked then
            b:StartSizing("RIGHT")
        end
    end)
    grip:SetScript("OnMouseUp", function()
        b:StopMovingOrSizing()
        b:SetHeight(22)
        ns.db.miniBar.width = b:GetWidth()
        ns.db.miniBar.height = 22
        RefreshLiveBarChart()
    end)
    b.grip = grip

    b:SetScript("OnSizeChanged", function()
        if math.abs((b:GetHeight() or 22) - 22) > 0.5 then
            b:SetHeight(22)
        end
        if b:IsShown() then
            RefreshLiveBarChart()
        end
    end)

    b:SetShown(ns.db.settings.showMiniBar)
    return b
end

local function UpdateMinimapButtonPosition()
    if not minimapButton or not Minimap then return end
    local angle = math.rad(ns.db.settings.minimapAngle or 220)
    local mmW = Minimap:GetWidth() or 140
    local mmH = Minimap:GetHeight() or 140
    -- Position cleanly on the OUTSIDE edge of the minimap ring regardless of client minimap size
    local radius = (math.max(mmW, mmH) / 2) + 10
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function BuildMinimapButton()
    if not Minimap then return nil end
    local btn = CreateFrame("Button", "XPTimelineMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", 0, 1)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(ns.ICON_PATH)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            px, py = px / scale, py / scale
            ns.db.settings.minimapAngle = math.deg(math.atan2(py - my, px - mx))
            UpdateMinimapButtonPosition()
        end)
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    btn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            ns.ToggleMiniBar()
        else
            ns.ToggleMainFrame()
        end
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|c" .. C.accentHex .. "XP|r Timeline", 1, 1, 1)
        local sess = ns.GetSessionStats()
        local _, ttlStr = ns.GetTimeToLevel()
        GameTooltip:AddLine("Session: +" .. ns.FormatNumber(sess.xp) .. " XP (" .. ns.FormatXPPerHour(sess.xp, sess.elapsed) .. ")", C.text[1], C.text[2], C.text[3])
        GameTooltip:AddLine("Time to next level: " .. ttlStr, C.accent[1], C.accent[2], C.accent[3])
        local active = ns.GetActiveRun()
        if active then
            GameTooltip:AddLine(string.format("Active: %s #%d (%s XP)", active.name or "", active.runNumber or 1, ns.FormatNumber(active.totalXP or 0)), C.dungeon[1], C.dungeon[2], C.dungeon[3])
        end
        GameTooltip:AddLine("Logged events: " .. ns.FormatNumber(#(ns.db.events or {})), C.muted[1], C.muted[2], C.muted[3])
        GameTooltip:AddLine("Left-click: Toggle window", C.muted[1], C.muted[2], C.muted[3])
        GameTooltip:AddLine("Right-click: Toggle Live Timeline Bar", C.muted[1], C.muted[2], C.muted[3])
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    minimapButton = btn
    UpdateMinimapButtonPosition()
    if C_Timer and C_Timer.After then
        C_Timer.After(1, UpdateMinimapButtonPosition)
    end
    btn:SetShown(ns.db.settings.showMinimapButton)
    return btn
end

local function BuildExportFrame()
    local f = CreateFrame("Frame", "XPTimelineExportFrame", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(640, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    ApplyBackdrop(f, C.bg, C.border)
    f:Hide()
    tinsert(UISpecialFrames, "XPTimelineExportFrame")

    local title = CreateLabel(f, "GameFontNormalLarge", "|c" .. C.accentHex .. "XP|r Timeline — Export Data", C.text)
    title:SetPoint("TOPLEFT", 12, -10)

    local closeBtn = CreateStyledButton(f, "X", 24, 22, function() f:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -9)

    local function SetExportMode(mode)
        for k, btn in pairs(f.modeButtons) do
            btn:SetActive(k == mode)
        end
        local data = ""
        if mode == "events_csv" then
            data = ns.ExportEventsCSV()
        elseif mode == "runs_csv" then
            data = ns.ExportRunsCSV()
        else
            data = ns.ExportJSON()
        end
        f.editBox:SetText(data)
        f.editBox:HighlightText()
        f.editBox:SetFocus()
        f.info:SetText(string.format("Press Ctrl+C to copy  •  All data is also auto-saved locally in WTF\\Account\\<Account>\\SavedVariables\\XPTimeline.lua"))
    end

    f.modeButtons = {}
    local modes = {
        { key = "events_csv", label = "Events CSV", w = 96 },
        { key = "runs_csv", label = "Runs CSV", w = 88 },
        { key = "json", label = "Full JSON", w = 88 },
    }
    local mx = 12
    for _, m in ipairs(modes) do
        local btn = CreateStyledButton(f, m.label, m.w, 22, function() SetExportMode(m.key) end)
        btn:SetPoint("TOPLEFT", mx, -38)
        f.modeButtons[m.key] = btn
        mx = mx + m.w + 6
    end

    local boxBg = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    boxBg:SetPoint("TOPLEFT", 12, -66)
    boxBg:SetPoint("BOTTOMRIGHT", -12, 30)
    ApplyBackdrop(boxBg, { 0.04, 0.05, 0.07, 0.98 }, C.border)

    local sf = CreateFrame("ScrollFrame", nil, boxBg, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -26, 6)

    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject("ChatFontNormal")
    eb:SetWidth(580)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    sf:SetScrollChild(eb)
    f.editBox = eb

    f.info = CreateLabel(f, "GameFontDisableSmall", "", C.muted)
    f.info:SetPoint("BOTTOMLEFT", 12, 10)

    f.SetExportMode = SetExportMode
    return f
end

function ns.ShowExportFrame(mode)
    if not exportFrame then
        exportFrame = BuildExportFrame()
    end
    exportFrame:Show()
    exportFrame.SetExportMode(mode or "events_csv")
end

function ns.InitUI()
    StaticPopupDialogs["XPTIMELINE_CONFIRM_RESET"] = {
        text = "Reset all live XP Timeline data?\nA read-only backup will be saved in the 'Old Data' tab.",
        button1 = "Backup & Reset",
        button2 = "Cancel",
        OnAccept = function()
            ns.ClearAllData()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    mainFrame = BuildMainFrame()
    miniBar = BuildMiniBar()
    BuildMinimapButton()

    ns.RegisterCallback("ui", function()
        ns.RefreshUI()
    end)

    -- Lightweight 1-second timer for live elapsed timers & XP/hr
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(1, function()
            if (mainFrame and mainFrame:IsShown()) or (miniBar and miniBar:IsShown()) then
                ns.RefreshUI()
            end
        end)
    end
end
