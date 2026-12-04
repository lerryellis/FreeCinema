' Channel reminders and picture size (scene scope). Reminders are kept small in the registry
' (the Roku gives each app ~16 KB in total): { id, url, channel, title, start, ends, due, auto, countdown, lead }.

function MaxReminders() as Integer
    return 20
end function

function ReminderId(url as String, start as Integer) as String
    return url + "|" + StrI(start).Trim()
end function

sub loadReminders()
    m.reminders = []
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if not sec.Exists("reminders") then return
    saved = ParseJson(sec.Read("reminders"))
    if type(saved) <> "roArray" then return
    now = NowSeconds()
    for each r in saved
        if type(r) = "roAssociativeArray"
            if r.url <> invalid and GetInterface(r.ends, "ifInt") <> invalid
                if r.ends > now then m.reminders.Push(r)
            end if
        end if
    end for
end sub

sub saveReminders()
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("reminders", FormatJson(m.reminders))
    sec.Flush()
end sub

function reminderIds() as Object
    ids = []
    for each r in m.reminders
        ids.Push(r.id)
    end for
    return ids
end function

function findReminder(id as String) as Dynamic
    for each r in m.reminders
        if r.id = id then return r
    end for
    return invalid
end function

sub removeReminder(id as String)
    kept = []
    for each r in m.reminders
        if r.id <> id then kept.Push(r)
    end for
    m.reminders = kept
    saveReminders()
end sub

' Defaults for new reminders: last used settings, else auto-switch with a 10 s countdown at start time.
function reminderDefaults() as Object
    d = { auto: true, countdown: 10, lead: 0 }
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("reminderDefaults")
        saved = ParseJson(sec.Read("reminderDefaults"))
        if type(saved) = "roAssociativeArray" then d.Append(saved)
    end if
    return d
end function

' Returns false when the list is full.
function addReminder(ch as Object, p as Object, settings as Object) as Boolean
    id = ReminderId(ch.url, p[0])
    removeReminder(id)
    if m.reminders.Count() >= MaxReminders() then return false
    m.reminders.Push({
        id: id
        url: ch.url
        channel: ch.title
        title: p[2]
        start: p[0]
        ends: p[1]
        due: p[0] - settings.lead * 60
        auto: settings.auto
        countdown: settings.countdown
        lead: settings.lead
    })
    saveReminders()
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("reminderDefaults", FormatJson({ auto: settings.auto, countdown: settings.countdown, lead: settings.lead }))
    sec.Flush()
    return true
end function

' Runs every 5 seconds: shows the countdown for the first reminder that is due.
sub checkReminders()
    if m.countdown <> invalid or m.reminderCard <> invalid or m.top.dialog <> invalid then return
    if m.reminders = invalid or m.reminders.Count() = 0 then return
    now = NowSeconds()
    for each r in m.reminders
        if now >= r.due
            removeReminder(r.id)
            ' Skip reminders missed while the Roku was off (show over, or due over 30 min ago).
            if now < r.ends and now - r.due < 1800 then showCountdown(r)
            return
        end if
    end for
end sub

sub showCountdown(r as Object)
    m.countdownReminder = r
    card = CreateObject("roSGNode", "CountdownCard")
    m.top.appendChild(card)
    card.observeField("result", "onCountdownResult")
    card.info = { title: r.title, channel: r.channel, seconds: r.countdown, auto: r.auto, late: NowSeconds() > r.start + 60 }
    m.countdown = card
    card.setFocus(true)
end sub

sub onCountdownResult()
    card = m.countdown
    if card = invalid then return
    action = card.result
    r = m.countdownReminder
    m.top.removeChild(card)
    m.countdown = invalid
    m.countdownReminder = invalid
    if action = "switch"
        switchToReminder(r)
    else
        if action = "snooze"
            r.due = NowSeconds() + 300
            m.reminders.Push(r)
            saveReminders()
            showToast("Reminder snoozed for 5 minutes")
        end if
        refocusAfterOverlay()
    end if
end sub

sub switchToReminder(r as Object)
    item = CreateObject("roSGNode", "ContentNode")
    ch = m.channelByUrl[r.url]
    if ch <> invalid
        SetChannelFields(item, ch)
    else
        item.title = r.channel
        item.url = r.url
        item.streamFormat = "hls"
    end if
    if m.guideOpen = true then closeGuide()
    playItem(item)
    hidePanel()
end sub

' Focus back to whatever is on screen after a countdown or reminder card closes.
sub refocusAfterOverlay()
    if m.guideOpen = true
        m.guide.setFocus(true)
    else
        restoreFocus()
    end if
end sub

' ---------- Picture size ----------

' "fit" or "zoom" for a channel: a saved choice, else Zoom for Old School channels.
function pictureModeFor(url as Dynamic) as String
    if url = invalid then return "fit"
    key = pictureKey(url)
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("picture")
        saved = ParseJson(sec.Read("picture"))
        if type(saved) = "roAssociativeArray"
            if saved.DoesExist(key) then return saved[key]
        end if
    end if
    ch = m.channelByUrl[url]
    if ch = invalid then return "fit"
    if ch.cats <> invalid
        for each c in ch.cats
            if c = "Old School" then return "zoom"
        end for
    end if
    return "fit"
end function

function pictureKey(url as String) as String
    key = GuideKeyFor(url)
    if key = "" then key = Right(url, 40)
    return key
end function

sub savePictureMode(url as String, mode as String)
    sec = CreateObject("roRegistrySection", "FreeCinema")
    saved = {}
    if sec.Exists("picture")
        parsed = ParseJson(sec.Read("picture"))
        if type(parsed) = "roAssociativeArray" then saved = parsed
    end if
    ' Keep the registry small: forget everything once 40 channels have custom sizes.
    if saved.Count() >= 40 then saved = {}
    saved[pictureKey(url)] = mode
    sec.Write("picture", FormatJson(saved))
    sec.Flush()
end sub

function pictureLabel() as String
    if m.playing = invalid then return "Fit"
    if pictureModeFor(m.playing.url) = "zoom" then return "Zoom"
    return "Fit"
end function

sub togglePictureMode()
    if m.playing = invalid then return
    if pictureModeFor(m.playing.url) = "zoom" then savePictureMode(m.playing.url, "fit") else savePictureMode(m.playing.url, "zoom")
    applyVideoRect()
end sub

' Video placement: the guide's live window, or full screen. Zoom makes the video 4:3-sized
' (1920x1440, centred) so 4:3 pictures fill the width; 16:9 pictures still fit the screen exactly.
sub applyVideoRect()
    if m.guideOpen = true
        m.video.translation = [1330, 50]
        m.video.width = 500
        m.video.height = 283
    else if pictureModeIsZoom()
        m.video.translation = [0, -180]
        m.video.width = 1920
        m.video.height = 1440
    else
        m.video.translation = [0, 0]
        m.video.width = 1920
        m.video.height = 1080
    end if
end sub

function pictureModeIsZoom() as Boolean
    if m.playing = invalid then return false
    return pictureModeFor(m.playing.url) = "zoom"
end function

' ---------- Resume positions for files (My Files, NAS, DLNA) ----------
' Kept small for the 16 KB registry: { "<FavKey of url>": seconds } for the last 10 files.

function isFileFormat(format as Dynamic) as Boolean
    if format = invalid then return false
    return format <> "hls" and format <> "dash"
end function

function loadResumeMap() as Object
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("resume")
        saved = ParseJson(sec.Read("resume"))
        if type(saved) = "roAssociativeArray" then return saved
    end if
    return {}
end function

sub saveResumeMap(map as Object)
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("resume", FormatJson(map))
    sec.Flush()
end sub

sub rememberFilePosition()
    if m.playing = invalid then return
    if not isFileFormat(m.playing.streamFormat) then return
    position = Int(m.video.position)
    if position < 15 then return
    map = loadResumeMap()
    if map.Count() >= 10 and not map.DoesExist(FavKey(m.playing.url)) then map = {}
    map[FavKey(m.playing.url)] = position
    saveResumeMap(map)
end sub

function resumePosition(url as String) as Integer
    map = loadResumeMap()
    key = FavKey(url)
    if not map.DoesExist(key) then return 0
    value = map[key]
    if GetInterface(value, "ifInt") = invalid then return 0
    ' Start a few seconds early so the viewer gets their bearings.
    if value > 5 then return value - 5
    return 0
end function

sub forgetFilePosition(url as String)
    map = loadResumeMap()
    key = FavKey(url)
    if map.DoesExist(key)
        map.Delete(key)
        saveResumeMap(map)
    end if
end sub
