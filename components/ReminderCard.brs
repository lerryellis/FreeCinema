function CountdownChoices() as Object
    return [5, 10, 15, 30]
end function

function LeadChoices() as Object
    return [{ label: "At start time", mins: 0 }, { label: "1 min before", mins: 1 }, { label: "5 min before", mins: 5 }]
end function

sub init()
    m.title = m.top.findNode("title")
    m.subLabel = m.top.findNode("sub")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.focus = 0
end sub

sub onInfo()
    info = m.top.info
    if info = invalid then return
    ' Missing fields are invalid, and comparing invalid with a Boolean or number is a runtime error.
    m.auto = true
    if GetInterface(info.auto, "ifBoolean") <> invalid then m.auto = info.auto
    m.countIdx = 1
    if GetInterface(info.countdown, "ifInt") <> invalid
        for i = 0 to CountdownChoices().Count() - 1
            if CountdownChoices()[i] = info.countdown then m.countIdx = i
        end for
    end if
    m.leadIdx = 0
    if GetInterface(info.lead, "ifInt") <> invalid
        for i = 0 to LeadChoices().Count() - 1
            if LeadChoices()[i].mins = info.lead then m.leadIdx = i
        end for
    end if
    m.exists = false
    if GetInterface(info.exists, "ifBoolean") <> invalid then m.exists = info.exists
    m.focus = 0
    if m.exists then m.focus = 3
    m.title.text = info.title + "  " + FormatClock(info.start)
    m.subLabel.text = info.channel + "  -  starts " + FormatStartsIn(info.start - NowSeconds())
    render()
end sub

sub render()
    m.rowsGroup.removeChildrenIndex(m.rowsGroup.getChildCount(), 0)

    ' Row 0: auto-switch toggle.
    rowBox(0, m.focus = 0)
    addLabel(22, 0, 400, 76, "Auto-switch channel", "0xF8FAFCFF", "left")
    if m.auto
        addRect(474, 19, 72, 38, "0x38BDF8FF")
        addRect(508, 23, 34, 30, "0xFFFFFFFF")
    else
        addRect(474, 19, 72, 38, "0x334155FF")
        addRect(478, 23, 34, 30, "0x94A3B8FF")
    end if

    ' Row 1: countdown length.
    rowBox(96, m.focus = 1)
    addLabel(22, 96, 360, 76, "Countdown before switch", "0xF8FAFCFF", "left")
    value = StrI(CountdownChoices()[m.countIdx]).Trim() + " seconds"
    if m.focus = 1 then value = "<  " + value + "  >"
    addLabel(370, 96, 176, 76, value, "0x94A3B8FF", "right")

    ' Row 2: when the countdown starts, as three pills.
    addLabel(2, 186, 400, 34, "Start the countdown", "0x94A3B8FF", "left")
    x = 0
    for i = 0 to LeadChoices().Count() - 1
        w = 182
        selected = (i = m.leadIdx)
        if selected and m.focus = 2 then addRect(x - 4, 222, w + 8, 60, "0x38BDF8FF")
        if selected
            addRect(x, 226, w, 52, "0x1B3A4FFF")
        else
            addRect(x, 226, w, 52, "0x090C12FF")
        end if
        color = "0x94A3B8FF"
        if selected then color = "0xF8FAFCFF"
        addLabel(x, 226, w, 52, LeadChoices()[i].label, color, "center")
        x = x + w + 11
    end for

    ' Row 3: solid button.
    if m.focus = 3 then addRect(-4, 304, 576, 84, "0x38BDF8FF")
    addRect(0, 308, 568, 76, "0xF8FAFCFF")
    label = "Set reminder"
    if m.exists then label = "Cancel reminder"
    addLabel(0, 308, 568, 76, label, "0x090C12FF", "center")
end sub

sub rowBox(y as Integer, isFocus as Boolean)
    if isFocus
        addRect(-4, y - 4, 576, 84, "0x38BDF8FF")
        addRect(0, y, 568, 76, "0x182030FF")
    else
        addRect(0, y, 568, 76, "0x090C12FF")
    end if
end sub

sub addRect(x as Integer, y as Integer, w as Integer, h as Integer, color as String)
    rect = m.rowsGroup.createChild("Rectangle")
    rect.translation = [x, y]
    rect.width = w
    rect.height = h
    rect.color = color
end sub

sub addLabel(x as Integer, y as Integer, w as Integer, h as Integer, text as String, color as String, align as String)
    label = m.rowsGroup.createChild("Label")
    label.translation = [x, y]
    label.width = w
    label.height = h
    label.vertAlign = "center"
    label.horizAlign = align
    label.wrap = false
    label.font = "font:SmallestSystemFont"
    label.color = color
    label.text = text
end sub

sub change(delta as Integer)
    if m.focus = 0
        m.auto = not m.auto
    else if m.focus = 1
        m.countIdx = (m.countIdx + delta + CountdownChoices().Count()) mod CountdownChoices().Count()
    else if m.focus = 2
        m.leadIdx = (m.leadIdx + delta + LeadChoices().Count()) mod LeadChoices().Count()
    end if
    render()
end sub

sub finish(action as String)
    m.top.result = { action: action, auto: m.auto, countdown: CountdownChoices()[m.countIdx], lead: LeadChoices()[m.leadIdx].mins }
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return true
    if key = "up" and m.focus > 0
        m.focus = m.focus - 1
        render()
    else if key = "down" and m.focus < 3
        m.focus = m.focus + 1
        render()
    else if key = "left"
        change(-1)
    else if key = "right"
        change(1)
    else if key = "OK"
        if m.focus = 3
            if m.exists then finish("cancel") else finish("set")
        else
            change(1)
        end if
    else if key = "back"
        finish("close")
    end if
    return true
end function
