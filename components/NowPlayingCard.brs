sub init()
    m.root = m.top.findNode("root")
    m.bg = m.top.findNode("bg")
    m.clock = m.top.findNode("clock")
    m.logo = m.top.findNode("logo")
    m.channel = m.top.findNode("channel")
    m.title = m.top.findNode("title")
    m.barTrack = m.top.findNode("barTrack")
    m.barFill = m.top.findNode("barFill")
    m.live = m.top.findNode("live")
    m.times = m.top.findNode("times")
    m.leftLabel = m.top.findNode("left")
    m.divider = m.top.findNode("divider")
    m.nextLabel = m.top.findNode("next")
    m.fade = m.top.findNode("fade")
    m.fadeKeys = m.top.findNode("fadeKeys")
    m.hideTimer = m.top.findNode("hideTimer")
    m.hideTimer.observeField("fire", "onHide")
    m.shown = false
end sub

sub render()
    info = m.top.info
    if info = invalid then return
    now = NowSeconds()
    m.clock.text = FormatClock(now)
    m.logo.uri = info.logo
    m.channel.text = info.channel
    p = info.program
    hasProgram = false
    if type(p) = "roArray" then hasProgram = (p.Count() >= 3)
    for each node in [m.barTrack, m.barFill, m.live, m.times, m.leftLabel, m.divider, m.nextLabel]
        node.visible = hasProgram
    end for
    if not hasProgram
        m.title.text = "No program info"
        m.bg.height = 150
        return
    end if

    m.bg.height = 270
    m.title.text = p[2]
    total = p[1] - p[0]
    done = now - p[0]
    if total > 0 and done > 0
        fill = Int(584 * done / total)
        if fill > 584 then fill = 584
        m.barFill.width = fill
    else
        m.barFill.width = 0
    end if
    m.times.text = FormatRange(p[0], p[1])
    m.leftLabel.text = FormatLeft(p[1] - now)
    n = info.upNext
    hasNext = false
    if type(n) = "roArray" then hasNext = (n.Count() >= 3)
    if hasNext
        m.nextLabel.text = "Up next " + FormatClock(n[0]) + "    " + n[2]
    else
        m.nextLabel.text = "Up next: no listing"
    end if
end sub

sub onShow()
    render()
    m.hideTimer.control = "stop"
    m.hideTimer.control = "start"
    if m.shown then return
    m.shown = true
    m.fadeKeys.keyValue = [m.root.opacity, 1.0]
    m.fade.control = "start"
end sub

sub onHide()
    m.hideTimer.control = "stop"
    if not m.shown then return
    m.shown = false
    m.fadeKeys.keyValue = [m.root.opacity, 0.0]
    m.fade.control = "start"
end sub
