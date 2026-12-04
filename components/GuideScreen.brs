' Grid geometry (1920x1080 UI).
function GridX() as Integer
    return 380
end function
function GridW() as Integer
    return 1450
end function
function WindowSecs() as Integer
    return 7200
end function
function RowY0() as Integer
    return 400
end function
function RowStep() as Integer
    return 100
end function
function VisibleRows() as Integer
    return 6
end function

sub init()
    m.heroTitle = m.top.findNode("heroTitle")
    m.heroMeta = m.top.findNode("heroMeta")
    m.heroReminder = m.top.findNode("heroReminder")
    m.heroDesc = m.top.findNode("heroDesc")
    m.pipLabel = m.top.findNode("pipLabel")
    m.categoryLabel = m.top.findNode("categoryLabel")
    m.ruler = m.top.findNode("ruler")
    m.rows = m.top.findNode("rows")
    m.nowLine = m.top.findNode("nowLine")
    m.nowTag = m.top.findNode("nowTag")
    m.nowTagText = m.top.findNode("nowTagText")
    m.list = []
    m.sel = 0
    m.topRow = 0
    m.remSet = {}
    ' The scene sets category/reminders before channels, so the time window must exist from the start.
    now = NowSeconds()
    m.nowFloor = now - (now mod 1800)
    m.ws = m.nowFloor
    m.focusT = now
    ' Key presses only move the focus; the grid redraws at most every 50 ms, so holding or
    ' rapidly pressing Left/Right never queues up dozens of full redraws.
    m.renderTimer = CreateObject("roSGNode", "Timer")
    m.renderTimer.duration = 0.05
    m.renderTimer.observeField("fire", "renderAll")
    m.top.appendChild(m.renderTimer)
end sub

sub requestRender()
    if m.renderPending = true then return
    m.renderPending = true
    m.renderTimer.control = "start"
end sub

sub onChannels()
    m.list = m.top.channels
    if m.list = invalid then m.list = []
    m.sel = m.top.startIndex
    if m.sel < 0 or m.sel >= m.list.Count() then m.sel = 0
    m.topRow = m.sel - 2
    if m.topRow < 0 then m.topRow = 0
    now = NowSeconds()
    m.nowFloor = now - (now mod 1800)
    m.ws = m.nowFloor
    m.focusT = now
    renderAll()
end sub

' The focused program on the focused channel, as { index, p } or invalid.
function focused() as Dynamic
    if m.list.Count() = 0 then return invalid
    progs = m.list[m.sel].programs
    if type(progs) <> "roArray" then return invalid
    i = ProgramIndexAt(progs, m.focusT)
    if i < 0
        ' In a gap: take the next program that starts after the focus time.
        for j = 0 to progs.Count() - 1
            if progs[j][0] >= m.focusT
                i = j
                exit for
            end if
        end for
    end if
    if i < 0 then return invalid
    return { index: i, p: progs[i] }
end function

' Keeps the focus time inside the window, moving the window by half hours.
sub fitWindow()
    while m.focusT >= m.ws + WindowSecs()
        m.ws = m.ws + 1800
    end while
    while m.focusT < m.ws and m.ws > m.nowFloor - 1800
        m.ws = m.ws - 1800
    end while
    if m.focusT < m.ws then m.focusT = m.ws
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return true
    count = m.list.Count()
    f = focused()
    if key = "up" or key = "down"
        if count = 0 then return true
        if key = "up" then m.sel = m.sel - 1 else m.sel = m.sel + 1
        if m.sel < 0 then m.sel = count - 1
        if m.sel >= count then m.sel = 0
        if m.sel < m.topRow then m.topRow = m.sel
        if m.sel >= m.topRow + VisibleRows() then m.topRow = m.sel - VisibleRows() + 1
        requestRender()
    else if key = "right"
        progs = invalid
        if count > 0 then progs = m.list[m.sel].programs
        moved = false
        if f <> invalid
            if f.index + 1 < progs.Count()
                m.focusT = progs[f.index + 1][0]
                moved = true
            end if
        end if
        if not moved then m.focusT = m.focusT + 1800
        if m.focusT > m.nowFloor + 6 * 3600 then m.focusT = m.nowFloor + 6 * 3600
        fitWindow()
        requestRender()
    else if key = "left"
        progs = invalid
        if count > 0 then progs = m.list[m.sel].programs
        moved = false
        if f <> invalid
            if f.index > 0
                m.focusT = progs[f.index - 1][0]
                moved = true
            end if
        end if
        if not moved then m.focusT = m.focusT - 1800
        fitWindow()
        requestRender()
    else if key = "fastforward" or key = "rewind"
        shift = WindowSecs()
        if key = "rewind" then shift = -shift
        m.ws = m.ws + shift
        if m.ws < m.nowFloor - 1800 then m.ws = m.nowFloor - 1800
        if m.ws > m.nowFloor + 4 * 3600 then m.ws = m.nowFloor + 4 * 3600
        m.focusT = m.ws + 60
        if key = "rewind" and m.ws <= m.nowFloor then m.focusT = NowSeconds()
        requestRender()
    else if key = "OK"
        if count = 0 then return true
        now = NowSeconds()
        future = false
        if f <> invalid then future = (f.p[0] > now)
        if future then sendAction("remind", f.p) else sendAction("watch", invalid)
    else if key = "play"
        if f <> invalid
            if f.p[0] > NowSeconds() then sendAction("quickRemind", f.p)
        end if
    else if key = "options"
        sendAction("filter", invalid)
    else if key = "back"
        sendAction("close", invalid)
    end if
    return true
end function

sub sendAction(kind as String, program as Dynamic)
    m.top.action = { kind: kind, index: m.sel, program: program }
end sub

sub renderAll()
    m.renderPending = false
    if m.list = invalid then return
    m.remSet = {}
    if m.top.reminders <> invalid
        for each id in m.top.reminders
            m.remSet[id] = true
        end for
    end if
    m.categoryLabel.text = UCase(m.top.category)
    renderRuler()
    renderRows()
    renderHero()
end sub

sub renderRuler()
    m.ruler.removeChildrenIndex(m.ruler.getChildCount(), 0)
    for i = 0 to 3
        label = m.ruler.createChild("Label")
        label.translation = [GridX() + Int(i * GridW() / 4), 346]
        label.font = "font:SmallestSystemFont"
        label.color = "0x94A3B8FF"
        label.text = FormatClock(m.ws + i * 1800)
    end for
    now = NowSeconds()
    inWindow = (now >= m.ws and now < m.ws + WindowSecs())
    m.nowLine.visible = inWindow
    m.nowTag.visible = inWindow
    m.nowTagText.visible = inWindow
    if inWindow
        x = GridX() + Int((now - m.ws) * GridW() / WindowSecs())
        m.nowLine.translation = [x - 2, RowY0()]
        m.nowLine.height = VisibleRows() * RowStep() - 8
        m.nowTag.translation = [x - 36, 372]
        m.nowTagText.translation = [x - 36, 372]
        m.nowTagText.text = "NOW"
    end if
end sub

sub renderRows()
    m.rows.removeChildrenIndex(m.rows.getChildCount(), 0)
    we = m.ws + WindowSecs()
    now = NowSeconds()
    f = focused()
    for r = 0 to VisibleRows() - 1
        i = m.topRow + r
        if i >= m.list.Count() then exit for
        ch = m.list[i]
        y = RowY0() + r * RowStep()
        isSel = (i = m.sel)
        ' Channels without listings stay selectable but are dimmed to ~45%.
        hasListings = (type(ch.programs) = "roArray")
        if isSel then addRect(80, y, 292, 92, "0x182030FF")
        logo = m.rows.createChild("Poster")
        logo.translation = [92, y + 12]
        logo.width = 118
        logo.height = 68
        logo.loadWidth = 118
        logo.loadHeight = 68
        logo.loadDisplayMode = "scaleToFit"
        logo.failedBitmapUri = "pkg:/images/default_logo.png"
        logo.uri = ch.logo
        nameColor = "0xF8FAFCFF"
        if not hasListings
            logo.opacity = 0.45
            nameColor = "0xF8FAFC73"
        end if
        addLabel(222, y, 146, 92, ch.title, nameColor, true)

        drawn = 0
        progs = ch.programs
        if type(progs) = "roArray"
            for each p in progs
                if p[1] > m.ws and p[0] < we
                    x0 = p[0]
                    if x0 < m.ws then x0 = m.ws
                    x1 = p[1]
                    if x1 > we then x1 = we
                    x = GridX() + Int((x0 - m.ws) * GridW() / WindowSecs())
                    w = Int((x1 - x0) * GridW() / WindowSecs()) - 6
                    if w >= 10
                        isFocus = false
                        if isSel and f <> invalid then isFocus = (f.p[0] = p[0])
                        drawProgram(x, y, w, p, isFocus, p[0] <= now and now < p[1], m.remSet.DoesExist(ch.url + "|" + StrI(p[0]).Trim()))
                        drawn = drawn + 1
                    end if
                end if
            end for
        end if
        if drawn = 0
            if isSel
                addRect(GridX() - 4, y - 4, GridW() + 2, 100, "0x38BDF8FF")
                addRect(GridX(), y, GridW() - 6, 92, "0x182030FF")
            else
                addRect(GridX(), y, GridW() - 6, 92, "0x11162273")
            end if
            addLabel(GridX() + 18, y, GridW() - 40, 92, "No program info", "0x64748BFF", false)
        end if
    end for
end sub

sub drawProgram(x as Integer, y as Integer, w as Integer, p as Object, isFocus as Boolean, airing as Boolean, hasReminder as Boolean)
    if isFocus
        addRect(x - 4, y - 4, w + 8, 100, "0x38BDF8FF")
        addRect(x, y, w, 92, "0x182030FF")
    else if airing
        addRect(x, y, w, 92, "0x151B28FF")
    else
        addRect(x, y, w, 92, "0x111622FF")
    end if
    textColor = "0x94A3B8FF"
    if isFocus or airing then textColor = "0xF8FAFCFF"
    if w > 40 then addLabel(x + 14, y, w - 28, 92, p[2], textColor, false)
    if hasReminder then addRect(x + w - 20, y + 10, 10, 10, "0xF59E0BFF")
end sub

sub addRect(x as Integer, y as Integer, w as Integer, h as Integer, color as String)
    rect = m.rows.createChild("Rectangle")
    rect.translation = [x, y]
    rect.width = w
    rect.height = h
    rect.color = color
end sub

sub addLabel(x as Integer, y as Integer, w as Integer, h as Integer, text as String, color as String, wrap as Boolean)
    label = m.rows.createChild("Label")
    label.translation = [x, y]
    label.width = w
    label.height = h
    label.vertAlign = "center"
    label.wrap = wrap
    if wrap then label.maxLines = 2
    label.font = "font:SmallestSystemFont"
    label.color = color
    label.text = text
end sub

sub renderHero()
    m.pipLabel.text = "Watching: " + m.top.watching
    if m.list = invalid or m.list.Count() = 0
        m.heroTitle.text = "No channels in this category"
        m.heroMeta.text = "Press * to pick another category"
        m.heroReminder.text = ""
        m.heroDesc.text = ""
        return
    end if
    ch = m.list[m.sel]
    f = focused()
    if f = invalid
        m.heroTitle.text = ch.title
        m.heroMeta.text = "No program info for this channel"
        m.heroReminder.text = ""
        m.heroDesc.text = "OK to watch"
        return
    end if
    p = f.p
    now = NowSeconds()
    meta = FormatRange(p[0], p[1]) + "      " + ch.title
    if ch.genres <> invalid
        if ch.genres <> "" then meta = meta + "      " + ch.genres
    end if
    if p[0] > now then meta = meta + "      Starts " + FormatStartsIn(p[0] - now)
    if p[0] <= now and now < p[1] then meta = meta + "      On now"
    m.heroTitle.text = p[2]
    m.heroMeta.text = meta
    if m.remSet.DoesExist(ch.url + "|" + StrI(p[0]).Trim())
        m.heroReminder.text = "Reminder set"
    else if p[0] > now
        m.heroReminder.text = "OK to set a reminder"
    else
        m.heroReminder.text = ""
    end if
    m.heroDesc.text = p[3]
end sub
