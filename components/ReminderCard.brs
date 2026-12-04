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
    autoText = "Off"
    if m.auto then autoText = "On"
    rows = [
        { label: "Switch to channel automatically", value: autoText }
        { label: "Countdown before switching", value: StrI(CountdownChoices()[m.countIdx]).Trim() + " seconds" }
        { label: "Start the countdown", value: LeadChoices()[m.leadIdx].label }
    ]
    if m.exists
        rows.Push({ label: "Cancel reminder", value: "OK" })
    else
        rows.Push({ label: "Set reminder", value: "OK" })
    end if
    for i = 0 to rows.Count() - 1
        y = i * 96
        isFocus = (i = m.focus)
        if isFocus
            addRect(-4, y - 4, 576, 84, "0xF5C518FF")
            addRect(0, y, 568, 76, "0xFFFFFFFF")
        else
            addRect(0, y, 568, 76, "0x1C1E27FF")
        end if
        labelColor = "0xFFFFFFFF"
        valueColor = "0x9AA0B4FF"
        if isFocus
            labelColor = "0x111111FF"
            valueColor = "0x555555FF"
        end if
        addLabel(22, y, 360, 76, rows[i].label, labelColor, "left")
        value = rows[i].value
        if isFocus and i < 3 then value = "<  " + value + "  >"
        addLabel(330, y, 216, 76, value, valueColor, "right")
    end for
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
