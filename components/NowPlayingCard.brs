sub init()
    m.root = m.top.findNode("root")
    m.logo = m.top.findNode("logo")
    m.channel = m.top.findNode("channel")
    m.category = m.top.findNode("category")
    m.title = m.top.findNode("title")
    m.live = m.top.findNode("live")
    m.times = m.top.findNode("times")
    m.leftLabel = m.top.findNode("left")
    m.barTrack = m.top.findNode("barTrack")
    m.barFill = m.top.findNode("barFill")
    m.noEpgPill = m.top.findNode("noEpgPill")
    m.noEpg = m.top.findNode("noEpg")
    m.clock = m.top.findNode("clock")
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
    m.category.text = ""
    if info.category <> invalid then m.category.text = info.category

    p = info.program
    hasProgram = false
    if type(p) = "roArray" then hasProgram = (p.Count() >= 3)
    for each node in [m.title, m.live, m.times, m.leftLabel, m.barTrack, m.barFill, m.nextLabel]
        node.visible = hasProgram
    end for
    m.noEpgPill.visible = not hasProgram
    m.noEpg.visible = not hasProgram
    if not hasProgram then return

    m.title.text = p[2]
    total = p[1] - p[0]
    done = now - p[0]
    fill = 0
    if total > 0 and done > 0 then fill = Int(840 * done / total)
    if fill > 840 then fill = 840
    m.barFill.width = fill
    m.times.text = FormatRange(p[0], p[1])
    m.leftLabel.text = FormatLeftShort(p[1] - now)

    n = info.upNext
    hasNext = false
    if type(n) = "roArray" then hasNext = (n.Count() >= 3)
    if hasNext
        m.nextLabel.text = "Up next " + FormatClock(n[0]).Replace(" AM", "").Replace(" PM", "") + "  -  " + n[2]
    else
        m.nextLabel.text = ""
    end if
end sub

' "18m left" / "1h 05m left"
function FormatLeftShort(seconds as Integer) as String
    mins = Int((seconds + 59) / 60)
    if mins < 60 then return StrI(mins).Trim() + "m left"
    rest = mins mod 60
    pad = ""
    if rest < 10 then pad = "0"
    return StrI(Int(mins / 60)).Trim() + "h " + pad + StrI(rest).Trim() + "m left"
end function

sub onShow()
    render()
    m.hideTimer.control = "stop"
    m.hideTimer.control = "start"
    if m.shown then return
    m.shown = true
    m.fade.duration = 0.15
    m.fadeKeys.keyValue = [m.root.opacity, 1.0]
    m.fade.control = "start"
end sub

sub onHide()
    m.hideTimer.control = "stop"
    if not m.shown then return
    m.shown = false
    m.fade.duration = 0.25
    m.fadeKeys.keyValue = [m.root.opacity, 0.0]
    m.fade.control = "start"
end sub
