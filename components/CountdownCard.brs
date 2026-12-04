sub init()
    m.ring = m.top.findNode("ring")
    m.secondsLabel = m.top.findNode("seconds")
    m.head = m.top.findNode("head")
    m.title = m.top.findNode("title")
    m.subLabel = m.top.findNode("sub")
    m.buttons = m.top.findNode("buttons")
    m.tick = m.top.findNode("tick")
    m.tick.observeField("fire", "onTick")
end sub

sub onInfo()
    info = m.top.info
    if info = invalid then return
    m.auto = true
    if GetInterface(info.auto, "ifBoolean") <> invalid then m.auto = info.auto
    m.total = 10
    if GetInterface(info.seconds, "ifInt") <> invalid
        if info.seconds > 0 then m.total = info.seconds
    end if
    m.remaining = m.total
    late = false
    if GetInterface(info.late, "ifBoolean") <> invalid then late = info.late

    if late then m.head.text = "REMINDER  -  ALREADY STARTED" else m.head.text = "REMINDER  -  STARTING NOW"
    m.title.text = info.title + " on " + info.channel
    if m.auto
        m.labels = ["Switch now", "Cancel", "Snooze 5 min"]
        m.actions = ["switch", "cancel", "snooze"]
        m.subLabel.text = "Switching channel when the countdown ends"
        m.ring.visible = true
        m.secondsLabel.visible = true
        m.tick.control = "start"
    else
        m.labels = ["Watch now", "Dismiss", "Snooze 5 min"]
        m.actions = ["switch", "cancel", "snooze"]
        m.subLabel.text = "Press OK on Watch now to switch"
        m.ring.visible = false
        m.secondsLabel.visible = false
    end if
    ' Cancel / Dismiss first, so one OK never switches by accident.
    m.focus = 1
    renderRing()
    renderButtons()
end sub

sub renderRing()
    m.secondsLabel.text = StrI(m.remaining).Trim()
    frame = Int(m.remaining * 10 / m.total + 0.5)
    if frame < 0 then frame = 0
    if frame > 10 then frame = 10
    m.ring.uri = "pkg:/images/ring_" + StrI(frame).Trim() + ".png"
end sub

sub renderButtons()
    m.buttons.removeChildrenIndex(m.buttons.getChildCount(), 0)
    x = 0
    for i = 0 to m.labels.Count() - 1
        w = 200
        if i = m.focus
            edge = m.buttons.createChild("Rectangle")
            edge.translation = [x - 4, -4]
            edge.width = w + 8
            edge.height = 64
            edge.color = "0xF5C518FF"
        end if
        button = m.buttons.createChild("Rectangle")
        button.translation = [x, 0]
        button.width = w
        button.height = 56
        if i = m.focus then button.color = "0xFFFFFFFF" else button.color = "0x2A2D38FF"
        label = m.buttons.createChild("Label")
        label.translation = [x, 0]
        label.width = w
        label.height = 56
        label.horizAlign = "center"
        label.vertAlign = "center"
        label.font = "font:SmallestBoldSystemFont"
        if i = m.focus then label.color = "0x111111FF" else label.color = "0xFFFFFFFF"
        label.text = m.labels[i]
        x = x + w + 20
    end for
end sub

sub onTick()
    m.remaining = m.remaining - 1
    if m.remaining <= 0
        m.remaining = 0
        renderRing()
        finish("switch")
        return
    end if
    renderRing()
end sub

sub finish(action as String)
    m.tick.control = "stop"
    m.top.result = action
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return true
    if key = "left" and m.focus > 0
        m.focus = m.focus - 1
        renderButtons()
    else if key = "right" and m.focus < m.labels.Count() - 1
        m.focus = m.focus + 1
        renderButtons()
    else if key = "OK"
        finish(m.actions[m.focus])
    else if key = "back"
        finish("cancel")
    end if
    return true
end function
