sub init()
    m.video = m.top.findNode("video")
    m.panel = m.top.findNode("panel")
    m.categoryList = m.top.findNode("categoryList")
    m.channelList = m.top.findNode("channelList")
    m.status = m.top.findNode("status")
    m.hint = m.top.findNode("hint")
    m.nowPlayingGroup = m.top.findNode("nowPlayingGroup")
    m.nowPlaying = m.top.findNode("nowPlaying")
    m.loading = m.top.findNode("loading")
    m.optionsMenu = m.top.findNode("optionsMenu")
    m.optionsMenu.observeField("cycle", "onMenuCycle")
    m.optionsMenu.observeField("selected", "onMenuSelected")
    m.optionsMenu.observeField("closed", "onMenuClosed")
    m.panelAnim = m.top.findNode("panelAnim")
    m.panelSlide = m.top.findNode("panelSlide")
    m.panelFade = m.top.findNode("panelFade")
    m.barAnim = m.top.findNode("barAnim")
    m.barFade = m.top.findNode("barFade")
    m.barTimer = m.top.findNode("barTimer")
    m.barTimer.observeField("fire", "onBarTimer")
    m.panelShown = true
    m.barShown = false
    ' Hidden until the first load finishes, so the loading screen shows the video behind it.
    m.panel.visible = false

    m.nowCard = m.top.findNode("nowCard")
    m.guide = m.top.findNode("guide")
    m.guide.observeField("action", "onGuideAction")
    m.guideOpen = false
    m.guideData = invalid
    m.countdown = invalid
    m.guideRow = CreateObject("roSGNode", "ContentNode")
    m.guideRow.id = "guide"
    m.guideRow.title = "Guide"

    m.categoryList.observeField("itemFocused", "onCategoryFocused")
    m.categoryList.observeField("itemSelected", "onCategorySelected")
    m.channelList.observeField("itemSelected", "onChannelSelected")
    m.channelList.observeField("itemFocused", "updateHint")
    m.video.observeField("state", "onVideoState")
    applySubtitles()

    ' Playback helpers: a stall watchdog and a short delay before re-opening the stream
    ' after quality changes, so stepping through options doesn't restart it on every press.
    m.playToken = 0
    m.variantTask = invalid
    m.stallTimer = CreateObject("roSGNode", "Timer")
    m.stallTimer.duration = 20
    m.stallTimer.observeField("fire", "onStallTimer")
    m.top.appendChild(m.stallTimer)
    m.qualityTimer = CreateObject("roSGNode", "Timer")
    m.qualityTimer.duration = 1.2
    m.qualityTimer.observeField("fire", "onQualityTimer")
    m.top.appendChild(m.qualityTimer)

    ' Program guide data (refreshed every 30 min) and reminder checks (every 5 s).
    m.guideRefresh = CreateObject("roSGNode", "Timer")
    m.guideRefresh.duration = 1800
    m.guideRefresh.repeat = true
    m.guideRefresh.observeField("fire", "loadGuideData")
    m.top.appendChild(m.guideRefresh)
    m.guideRefresh.control = "start"
    m.reminderTimer = CreateObject("roSGNode", "Timer")
    m.reminderTimer.duration = 5
    m.reminderTimer.repeat = true
    m.reminderTimer.observeField("fire", "checkReminders")
    m.top.appendChild(m.reminderTimer)
    loadReminders()
    m.reminderTimer.control = "start"
    loadGuideData()

    m.channels = []
    m.allContent = invalid
    m.listRows = invalid
    m.favRows = []
    m.searchActive = false
    m.task = invalid
    m.channelByUrl = {}
    m.channelByFavKey = {}
    m.rowNames = []
    m.playing = invalid
    loadFavorites()

    ' Resume the last watched channel in the background while the playlist loads.
    last = loadLastChannel()
    if last <> invalid then playItem(last)

    m.askedQuality = true
    m.pendingContentId = invalid
    m.sourceDialog = invalid
    initTip()
    dsec = CreateObject("roRegistrySection", "FreeCinemaDebug")
    if dsec.Exists("last")
        dsec.Delete("last")
        dsec.Flush()
    end if

    ' Start straight into the last source. Only the very first run (or after the
    ' Roku's saved data is wiped) asks which source to use.
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("source") or sec.Exists("playlistUrl")
        m.launchFlow = false
        loadPlaylist()
    else
        m.launchFlow = true
        m.loading.message = "Choose a source"
        showSourcePicker()
    end if
end sub

' The quality picker waits until the loading screen has faded, so the brand animation is visible.
sub askQualityOnce()
    if m.askedQuality then return
    m.askedQuality = true
    showQualityPicker()
end sub

' ---------- Playlist loading ----------

' ---------- Sources ----------

' Index into PlaylistSources(), or -1 for a custom URL typed on the device.
function getSourceIndex() as Integer
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("source")
        index = sec.Read("source").ToInt()
        if index = -1 or (index >= 0 and index < PlaylistSources().Count()) then return index
    else if sec.Exists("playlistUrl")
        return -1
    end if
    return 0
end function

sub saveSourceIndex(index as Integer)
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("source", StrI(index).Trim())
    sec.Flush()
end sub

function getSourceName() as String
    index = getSourceIndex()
    if index = -1 then return "Custom playlist"
    return PlaylistSources()[index].name
end function

function getPlaylistUrl() as String
    index = getSourceIndex()
    if index >= 0 then return PlaylistSources()[index].url
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("playlistUrl") then return sec.Read("playlistUrl")
    return ""
end function

sub savePlaylistUrl(url as String)
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("playlistUrl", url)
    sec.Flush()
    saveSourceIndex(-1)
end sub

' The country filter is remembered per source; it defaults to the source's own setting.
function getCountry() as String
    index = getSourceIndex()
    sec = CreateObject("roRegistrySection", "FreeCinema")
    key = "country_" + StrI(index).Trim()
    if sec.Exists(key) then return sec.Read(key)
    if index >= 0 then return PlaylistSources()[index].country
    return ""
end function

sub saveCountry(country as String)
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("country_" + StrI(getSourceIndex()).Trim(), country)
    sec.Flush()
end sub

sub showSourcePicker()
    current = getSourceIndex()
    labels = []
    sources = PlaylistSources()
    for i = 0 to sources.Count() - 1
        label = sources[i].name
        if i = current then label = label + "   (last used)"
        labels.Push(label)
    end for
    m.sourceHasCustom = false
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("playlistUrl") and sec.Read("playlistUrl") <> ""
        label = "Custom playlist"
        if current = -1 then label = label + "   (last used)"
        labels.Push(label)
        m.sourceHasCustom = true
    end if
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = "Choose a source"
    dialog.message = ["Pick which channel list to load."]
    dialog.buttons = labels
    dialog.observeFieldScoped("buttonSelected", "onSourceButton")
    dialog.observeFieldScoped("wasClosed", "onSourceClosed")
    m.sourceDialog = dialog
    m.top.dialog = dialog
end sub

sub onSourceButton()
    index = m.top.dialog.buttonSelected
    if index >= PlaylistSources().Count() then index = -1
    saveSourceIndex(index)
    m.sourceDialog = invalid
    m.top.dialog.close = true
    loadPlaylist()
end sub

' Closed without a choice: a deep link loads the last source; Back at launch exits the app;
' Back from the * menu keeps the current channels.
sub onSourceClosed()
    if m.sourceDialog = invalid then return
    m.sourceDialog = invalid
    if m.deepLinkClosing = true
        m.deepLinkClosing = false
        loadPlaylist()
    else if m.launchFlow
        m.top.exitApp = true
    else if m.channels.Count() = 0
        loadPlaylist()
    else
        restoreFocus()
    end if
end sub

function getFilesUrl() as String
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("filesUrl") then return sec.Read("filesUrl")
    return DefaultFilesUrl()
end function

function getDavUrl() as String
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("davUrl") then return sec.Read("davUrl")
    return ""
end function

function getDavRemoteUrl() as String
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("davRemoteUrl") then return sec.Read("davRemoteUrl")
    return ""
end function

' DLNA discovery is on unless turned off in the menu.
function isDlnaOn() as Boolean
    sec = CreateObject("roRegistrySection", "FreeCinema")
    return not (sec.Exists("dlna") and sec.Read("dlna") = "off")
end function

sub saveSetting(key as String, value as String)
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write(key, value)
    sec.Flush()
end sub

sub loadPlaylist()
    url = getPlaylistUrl()
    if url = "" and getFilesUrl() = "" and getDavUrl() = "" and getDavRemoteUrl() = ""
        showStatus("No source URL set yet." + chr(10) + "Press * on your remote to set a playlist, files website, or NAS WebDAV URL.")
        return
    end if

    showStatus("Loading channels...")
    m.loading.message = "Loading " + getSourceName()
    if m.task <> invalid
        m.task.unobserveField("rows")
        m.task.unobserveField("error")
        m.task.control = "stop"
    end if
    m.task = CreateObject("roSGNode", "PlaylistTask")
    m.task.observeField("rows", "onRowsLoaded")
    m.task.observeField("error", "onLoadError")
    m.task.url = url
    m.task.country = getCountry()
    m.task.filesUrl = getFilesUrl()
    m.task.davUrl = getDavUrl()
    m.task.davRemoteUrl = getDavRemoteUrl()
    m.task.dlna = isDlnaOn()
    m.task.control = "run"
end sub

sub onRowsLoaded()
    if m.task.rows = invalid then return
    m.channels = m.task.channels
    if m.channels = invalid then m.channels = []
    m.allContent = m.task.rows
    m.channelByUrl = {}
    m.channelByFavKey = {}
    for each ch in m.channels
        m.channelByUrl[ch.url] = ch
        if ch.favKey <> invalid then m.channelByFavKey[ch.favKey] = ch
    end for
    m.rowNames = []
    for i = 0 to m.allContent.getChildCount() - 1
        m.rowNames.Push(m.allContent.getChild(i).id)
    end for
    seedDefaultFavorites()
    refreshFavoriteRows()

    m.searchActive = false
    showLists(allRows(), firstCategoryIndex(), 0)
    revealPlayingChannel()
    m.panel.visible = true
    if m.playing <> invalid then setBarVisible(true)
    m.loading.dismiss = true
    m.launchFlow = false
    if m.top.dialog = invalid then m.categoryList.setFocus(true)
    if m.pendingContentId <> invalid then playPendingDeepLink()
end sub

' Shows rows (array of row ContentNodes whose children are channels) in the two-column panel.
' The category column gets its own small render-thread node list that only mirrors titles,
' so the row nodes themselves are never re-parented or modified.
sub showLists(rows as Object, categoryIndex as Integer, channelIndex as Integer)
    m.listRows = rows
    titles = CreateObject("roSGNode", "ContentNode")
    for each row in rows
        t = titles.CreateChild("ContentNode")
        t.title = row.title
        t.id = row.id
    end for
    m.categoryList.content = titles
    if categoryIndex >= rows.Count() then categoryIndex = 0
    if rows.Count() > 0
        m.categoryList.jumpToItem = categoryIndex
        m.channelList.content = rows[categoryIndex]
        if channelIndex < rows[categoryIndex].getChildCount() then m.channelList.jumpToItem = channelIndex
    else
        m.channelList.content = invalid
    end if
    m.status.visible = false
    m.categoryList.visible = true
    m.channelList.visible = true
    updateHint()
end sub

sub onCategoryFocused()
    if m.listRows = invalid then return
    index = m.categoryList.itemFocused
    if index < 0 or index >= m.listRows.Count() then return
    row = m.listRows[index]
    if m.channelList.content = invalid or not row.isSameNode(m.channelList.content)
        m.channelList.content = row
        m.channelList.jumpToItem = 0
    end if
end sub

' ---------- Tip ----------

' For the first few launches (until the menu has been opened) the hint points to the * menu.
sub initTip()
    sec = CreateObject("roRegistrySection", "FreeCinema")
    launches = 0
    if sec.Exists("launches") then launches = sec.Read("launches").ToInt()
    launches = launches + 1
    sec.Write("launches", StrI(launches).Trim())
    sec.Flush()
    m.showTip = launches <= 5 and not sec.Exists("menuUsed")
end sub

sub markMenuUsed()
    if m.showTip <> true then return
    m.showTip = false
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("menuUsed", "1")
    sec.Flush()
end sub

' ---------- Settings helpers ----------

' Moves an index by delta with wrap-around and stores it in the registry.
function stepSetting(key as String, current as Integer, count as Integer, delta as Integer) as Integer
    index = (current + delta + count) mod count
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write(key, StrI(index).Trim())
    sec.Flush()
    return index
end function

' ---------- Subtitles ----------

' Roku caption modes; "When mute" shows subtitles only while the TV is muted.
function subtitleModes() as Object
    return [
        { mode: "Off",       label: "Off" }
        { mode: "On",        label: "On" }
        { mode: "When mute", label: "When muted" }
    ]
end function

function getSubtitleIndex() as Integer
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("subtitles")
        index = sec.Read("subtitles").ToInt()
        if index >= 0 and index < subtitleModes().Count() then return index
    end if
    return 0
end function

' Caption looks, applied through Video.captionStyle. "Premium" is the default:
' clean sans text with a soft shadow on a semi-transparent dark band.
function subtitleStyles() as Object
    return [
        { label: "Premium", style: {
            "Text/Font": "Sans", "Text/Size": "Medium", "Text/Color": "White", "Text/Opacity": "100%",
            "Text/Effect": "Drop shadow (right)",
            "Background/Color": "Black", "Background/Opacity": "50%",
            "Window/Color": "Black", "Window/Opacity": "0%" } }
        { label: "Cinema Gold", style: {
            "Text/Font": "Sans", "Text/Size": "Medium", "Text/Color": "Yellow", "Text/Opacity": "100%",
            "Text/Effect": "Drop shadow (right)",
            "Background/Color": "Black", "Background/Opacity": "25%",
            "Window/Color": "Black", "Window/Opacity": "0%" } }
        { label: "Large", style: {
            "Text/Font": "Sans", "Text/Size": "Large", "Text/Color": "White", "Text/Opacity": "100%",
            "Text/Effect": "Drop shadow (right)",
            "Background/Color": "Black", "Background/Opacity": "75%",
            "Window/Color": "Black", "Window/Opacity": "0%" } }
    ]
end function

function getSubtitleStyleIndex() as Integer
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("subtitleStyle")
        index = sec.Read("subtitleStyle").ToInt()
        if index >= 0 and index < subtitleStyles().Count() then return index
    end if
    return 0
end function

sub stepSubtitleStyle(delta as Integer)
    stepSetting("subtitleStyle", getSubtitleStyleIndex(), subtitleStyles().Count(), delta)
    applySubtitles()
end sub

sub applySubtitles()
    m.video.globalCaptionMode = subtitleModes()[getSubtitleIndex()].mode
    m.video.captionStyle = subtitleStyles()[getSubtitleStyleIndex()].style
end sub

' Cycles Off -> On -> When muted and reports whether the current channel carries subtitles.
sub stepSubtitles(delta as Integer)
    stepSetting("subtitles", getSubtitleIndex(), subtitleModes().Count(), delta)
    applySubtitles()
    updateHint()
end sub

sub cycleSubtitles()
    stepSubtitles(1)
    index = getSubtitleIndex()
    text = "Subtitles: " + subtitleModes()[index].label
    if index > 0 and m.playing <> invalid and not channelHasSubtitles()
        text = text + "  -  this channel doesn't send subtitles"
    end if
    showToast(text)
    updateHint()
end sub

function channelHasSubtitles() as Boolean
    tracks = m.video.availableSubtitleTracks
    return tracks <> invalid and tracks.Count() > 0
end function

' Shows a short message in the now-playing bar, then restores the channel name.
sub showToast(text as String)
    m.nowPlaying.text = text
    m.toastActive = true
    flashBar()
    if m.toastTimer = invalid
        m.toastTimer = CreateObject("roSGNode", "Timer")
        m.toastTimer.duration = 3
        m.toastTimer.observeField("fire", "onToastDone")
    end if
    m.toastTimer.control = "stop"
    m.toastTimer.control = "start"
end sub

sub onToastDone()
    m.toastActive = false
    if m.playing <> invalid and m.video.state = "playing" then m.nowPlaying.text = "Now playing:  " + m.playing.title
end sub

' ---------- Video quality ----------

' Labels and max bandwidth (Kbps) for adaptive streams. 0 = no cap (Auto).
function qualityOptions() as Object
    return [
        { label: "Auto (best available)", short: "Auto",  kbps: 0,    height: 0 }
        { label: "1080p - High",          short: "1080p", kbps: 8000, height: 1080 }
        { label: "720p - Medium",         short: "720p",  kbps: 4500, height: 720 }
        { label: "480p - Low",            short: "480p",  kbps: 2000, height: 480 }
        { label: "360p - Data Saver",     short: "360p",  kbps: 1200, height: 360 }
    ]
end function

function getQualityIndex() as Integer
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("quality")
        index = sec.Read("quality").ToInt()
        if index >= 0 and index < qualityOptions().Count() then return index
    end if
    return 0
end function

sub showQualityPicker()
    current = getQualityIndex()
    labels = []
    options = qualityOptions()
    for i = 0 to options.Count() - 1
        label = options[i].label
        if i = current then label = label + "   (last used)"
        labels.Push(label)
    end for
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = "Video quality"
    dialog.message = ["Lower quality uses less data. Streams that offer only one quality will play as-is."]
    dialog.buttons = labels
    dialog.observeFieldScoped("buttonSelected", "onQualityButton")
    dialog.observeFieldScoped("wasClosed", "onQualityClosed")
    m.top.dialog = dialog
end sub

sub stepQuality(delta as Integer)
    stepSetting("quality", getQualityIndex(), qualityOptions().Count(), delta)
    ' Re-open the stream once the user stops pressing left/right.
    m.qualityTimer.control = "stop"
    m.qualityTimer.control = "start"
    updateHint()
end sub

sub onQualityTimer()
    if m.playing <> invalid then playItem(m.playing)
end sub

sub onQualityButton()
    m.qualityPicked = true
    index = m.top.dialog.buttonSelected
    m.qualityChanged = (index <> getQualityIndex())
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("quality", StrI(index).Trim())
    sec.Flush()
    m.top.dialog.close = true
end sub

sub onQualityClosed()
    ' Back on the launch quality menu returns to the source picker.
    if m.launchFlow and m.qualityPicked <> true
        m.askedQuality = false
        showSourcePicker()
        return
    end if
    m.launchFlow = false
    m.qualityPicked = false
    ' Re-open the current stream only if the quality actually changed.
    if m.qualityChanged = true and m.playing <> invalid then playItem(m.playing)
    m.qualityChanged = false
    restoreFocus()
    updateHint()
end sub

sub restoreFocus()
    if not m.panelShown
        m.top.setFocus(true)
    else if m.channelList.content <> invalid and m.channelList.content.getChildCount() > 0 and m.focusOnChannels = true
        m.channelList.setFocus(true)
    else if m.listRows <> invalid
        m.categoryList.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

function focusedChannel() as Dynamic
    if not m.panelShown or not m.channelList.hasFocus() then return invalid
    row = m.channelList.content
    if row = invalid then return invalid
    return row.getChild(m.channelList.itemFocused)
end function

sub updateHint()
    if m.searchActive
        base = "Back: all channels"
    else
        base = StrI(m.channels.Count()).Trim() + " channels  -  " + qualityOptions()[getQualityIndex()].short + "  -  * Menu"
    end if
    item = focusedChannel()
    if focusedRowIsGuide()
        m.hint.text = base + chr(10) + "OK: open the program guide"
        return
    end if
    if m.showTip = true
        base = base + chr(10) + "Tip: press * to change source, quality or subtitles"
    else if item <> invalid
        if isFavorite(item.url)
            base = base + chr(10) + "Play/Pause: remove favorite"
        else
            base = base + chr(10) + "Play/Pause: add favorite"
        end if
    else if m.playing <> invalid
        base = base + chr(10) + "Back: full screen  -  Replay key: subtitles " + subtitleModes()[getSubtitleIndex()].label
    end if
    m.hint.text = base
end sub

sub toggleFocusedFavorite()
    item = focusedChannel()
    if item = invalid then return
    categoryId = m.channelList.content.id
    channelIndex = m.channelList.itemFocused

    if not toggleFavorite(item.url)
        showMessage("Favorites full", "You can save up to " + StrI(MaxFavorites()).Trim() + " favorites. Remove one first.")
        return
    end if

    ' Favorites rows were rebuilt above the other categories: re-select the same category.
    if not m.searchActive
        rows = allRows()
        categoryIndex = -1
        for i = 0 to rows.Count() - 1
            if rows[i].id = categoryId
                categoryIndex = i
                exit for
            end if
        end for
        if categoryIndex = -1
            categoryIndex = 0
            channelIndex = 0
        end if
        showLists(rows, categoryIndex, channelIndex)
        if m.channelList.content <> invalid and m.channelList.content.getChildCount() > 0
            m.channelList.setFocus(true)
        else
            m.categoryList.setFocus(true)
        end if
    end if
    updateHint()
end sub

sub onLoadError()
    m.panel.visible = true
    m.loading.dismiss = true
    m.launchFlow = false
    showStatus(m.task.error + chr(10) + chr(10) + "Press * to change the playlist URL or reload.")
end sub

sub showStatus(text as String)
    m.categoryList.visible = false
    m.channelList.visible = false
    m.status.text = text
    m.status.visible = true
    showPanel()
end sub

' ---------- Deep links ----------

sub onLaunchArgs()
    args = m.top.launchArgs
    if args = invalid or args.contentId = invalid then return
    m.pendingContentId = args.contentId
    if m.sourceDialog <> invalid
        ' Launched by a deep link: skip the source picker and use the last source.
        m.deepLinkClosing = true
        m.sourceDialog.close = true
    else if m.channels.Count() > 0
        playPendingDeepLink()
    end if
end sub

' Plays the channel named by the deep link (exact name, then partial name, then stream URL) in full screen.
sub playPendingDeepLink()
    if m.pendingContentId = invalid then return
    q = LCase(m.pendingContentId.Trim())
    m.pendingContentId = invalid
    if q = "" then return

    found = invalid
    for each ch in m.channels
        if LCase(ch.name) = q or ch.url = m.pendingContentId
            found = ch
            exit for
        end if
    end for
    if found = invalid
        for each ch in m.channels
            if Instr(1, LCase(ch.name), q) > 0
                found = ch
                exit for
            end if
        end for
    end if
    if found = invalid then return

    item = CreateObject("roSGNode", "ContentNode")
    SetChannelFields(item, found)
    playItem(item)
    hidePanel()
end sub

' Moves the panel to the playing channel: stays in the current category if it's there,
' otherwise uses Favorites (if it's a favorite) or the first category the channel belongs to.
sub revealPlayingChannel()
    if m.playing = invalid or m.searchActive or m.listRows = invalid then return
    url = m.playing.url

    candidates = []
    if m.channelList.content <> invalid then candidates.Push(m.channelList.content.id)
    if isFavorite(url) then candidates.Push("fav:All")
    ch = m.channelByUrl[url]
    if ch <> invalid and ch.cats <> invalid then candidates.Append(ch.cats)

    for each wanted in candidates
        for i = 0 to m.listRows.Count() - 1
            row = m.listRows[i]
            if row.id = wanted
                index = indexOfUrl(row, url)
                if index >= 0
                    if not row.isSameNode(m.channelList.content) then showLists(m.listRows, i, index)
                    m.channelList.jumpToItem = index
                    m.focusOnChannels = true
                    if m.panelShown and m.top.dialog = invalid and not m.optionsMenu.visible then m.channelList.setFocus(true)
                    updateHint()
                    return
                end if
            end if
        end for
    end for
end sub

function indexOfUrl(row as Object, url as String) as Integer
    for i = 0 to row.getChildCount() - 1
        if row.getChild(i).url = url then return i
    end for
    return -1
end function

' ---------- Panel ----------

sub showPanel()
    m.nowCard.hide = true
    if not m.panelShown
        m.panelShown = true
        revealPlayingChannel()
        animatePanel(true)
    end if
    m.barTimer.control = "stop"
    setBarVisible(m.playing <> invalid)
    if m.top.dialog = invalid then restoreFocus()
    updateHint()
end sub

sub hidePanel()
    if m.playing = invalid then return
    m.panelShown = false
    animatePanel(false)
    m.top.setFocus(true)
    flashBar()
end sub

sub animatePanel(show as Boolean)
    if show
        m.panelSlide.keyValue = [[-660, 0], [0, 0]]
        m.panelFade.keyValue = [0.0, 1.0]
    else
        m.panelSlide.keyValue = [[0, 0], [-660, 0]]
        m.panelFade.keyValue = [1.0, 0.0]
    end if
    m.panelAnim.control = "start"
end sub

sub setBarVisible(show as Boolean)
    if show = m.barShown then return
    m.barShown = show
    if show then m.barFade.keyValue = [m.nowPlayingGroup.opacity, 1.0] else m.barFade.keyValue = [m.nowPlayingGroup.opacity, 0.0]
    m.barAnim.control = "start"
end sub

' In full screen the now-playing bar shows briefly, then fades away.
sub flashBar()
    ' In full screen the now-playing card replaces the bar, except for status messages (toasts).
    if not m.panelShown and m.toastActive <> true
        setBarVisible(false)
        showNowCard()
        return
    end if
    setBarVisible(true)
    if not m.panelShown
        m.barTimer.control = "stop"
        m.barTimer.control = "start"
    end if
end sub

sub onBarTimer()
    if not m.panelShown then setBarVisible(false)
end sub

' ---------- Playback ----------

sub onChannelSelected()
    item = m.channelList.content.getChild(m.channelList.itemSelected)
    if item = invalid then return
    ' Selecting the channel that is already on goes full screen.
    if m.playing <> invalid and m.playing.url = item.url and m.video.state = "playing"
        hidePanel()
    else
        playItem(item)
    end if
end sub

sub playItem(item as Object)
    ' Leaving a My Files / NAS / DLNA video keeps its place, so it resumes where it was.
    rememberFilePosition()
    content = CreateObject("roSGNode", "ContentNode")
    content.title = item.title
    content.url = item.url
    content.streamFormat = item.streamFormat
    content.HDPosterUrl = item.HDPosterUrl
    if item.HttpHeaders <> invalid and item.HttpHeaders.Count() > 0 then content.HttpHeaders = item.HttpHeaders
    ' m.playing always keeps the channel's own URL (favorites, resume and "is this playing" use it).
    m.playing = content
    applyVideoRect()
    m.playToken = m.playToken + 1
    m.fallbackTried = false
    m.restartTried = false

    quality = qualityOptions()[getQualityIndex()]
    if quality.kbps > 0 and content.streamFormat = "hls"
        ' Lock to one rendition so the picture doesn't keep switching quality.
        m.video.control = "stop"
        if m.variantTask <> invalid then m.variantTask.unobserveField("result")
        m.variantTask = CreateObject("roSGNode", "VariantTask")
        m.variantTask.url = content.url
        if content.HttpHeaders <> invalid then m.variantTask.headers = content.HttpHeaders
        m.variantTask.maxKbps = quality.kbps
        m.variantTask.maxHeight = quality.height
        m.variantTask.token = m.playToken
        m.variantTask.observeField("result", "onVariantResult")
        m.variantTask.control = "run"
        m.variantPending = true
        ' Never wait on the rendition lookup for long: play the channel's own URL instead.
        m.stallTimer.duration = 6
        m.stallTimer.control = "stop"
        m.stallTimer.control = "start"
    else
        startVideo(content.url, false)
    end if
    m.nowPlaying.text = "Loading  " + item.title + " ..."
    ' During the first load the loading screen covers the bar area; it appears once loading ends.
    if m.panel.visible
        if m.panelShown then setBarVisible(true) else flashBar()
    end if
    saveLastChannel(content)
    updateHint()
end sub

sub onVariantResult()
    r = m.variantTask.result
    if r = invalid or r.token <> m.playToken or m.variantPending <> true then return
    m.variantPending = false
    startVideo(r.url, r.locked)
end sub

' Plays url using the current channel's details. locked = a single fixed rendition was chosen;
' otherwise the channel URL is played with the quality setting as a bandwidth cap.
sub startVideo(url as String, locked as Boolean)
    if m.playing = invalid then return
    vc = CreateObject("roSGNode", "ContentNode")
    vc.title = m.playing.title
    vc.url = url
    vc.streamFormat = m.playing.streamFormat
    vc.HDPosterUrl = m.playing.HDPosterUrl
    if m.playing.HttpHeaders <> invalid and m.playing.HttpHeaders.Count() > 0 then vc.HttpHeaders = m.playing.HttpHeaders
    kbps = qualityOptions()[getQualityIndex()].kbps
    if not locked and kbps > 0 then vc.MaxBandwidth = kbps
    m.lockedVariant = locked
    m.variantPending = false
    m.stallTimer.duration = 20
    if isFileFormat(vc.streamFormat)
        resumeAt = resumePosition(m.playing.url)
        if resumeAt > 0 then vc.PlayStart = resumeAt
    end if
    m.video.content = vc
    m.video.control = "play"
    m.stallTimer.control = "stop"
    m.stallTimer.control = "start"
end sub

' Recovery when a stream errors or stalls: a locked rendition falls back to the channel's own
' adaptive URL; otherwise the stream is restarted once before telling the user.
function recoverPlayback() as Boolean
    if m.playing = invalid then return false
    if m.lockedVariant = true and not m.fallbackTried
        m.fallbackTried = true
        startVideo(m.playing.url, false)
        return true
    end if
    if not m.restartTried
        m.restartTried = true
        startVideo(m.playing.url, false)
        return true
    end if
    return false
end function

sub onStallTimer()
    if m.variantPending = true
        startVideo(m.playing.url, false)
        return
    end if
    state = m.video.state
    if state = "playing" or state = "paused" or m.playing = invalid then return
    if recoverPlayback()
        m.nowPlaying.text = "Reconnecting  " + m.playing.title + " ..."
    else
        m.video.control = "stop"
        m.nowPlaying.text = m.playing.title + " is not responding. Pick another channel."
        showPanel()
    end if
end sub

' Moves up/down within the current channel list while in full screen.
sub zapChannel(delta as Integer)
    row = m.channelList.content
    if row = invalid or row.getChildCount() = 0 then return
    index = m.channelList.itemFocused + delta
    if index < 0 then index = row.getChildCount() - 1
    if index >= row.getChildCount() then index = 0
    m.channelList.jumpToItem = index
    playItem(row.getChild(index))
end sub

sub onVideoState()
    state = m.video.state
    if m.playing = invalid then return
    if state = "playing"
        m.stallTimer.control = "stop"
        if m.toastActive <> true
            m.nowPlaying.text = "Now playing:  " + m.playing.title
            if getSubtitleIndex() = 1 and channelHasSubtitles() then m.nowPlaying.text = m.nowPlaying.text + "   [CC]"
        end if
    else if state = "buffering"
        m.nowPlaying.text = "Loading  " + m.playing.title + " ..."
    else if state = "error" or state = "finished"
        ' Live channels should never "finish"; for them both cases mean the stream dropped.
        ' A file (My Files) that finishes has simply ended.
        if state = "finished" and m.playing.streamFormat <> "hls"
            m.stallTimer.control = "stop"
            forgetFilePosition(m.playing.url)
            showPanel()
            return
        end if
        if recoverPlayback()
            m.nowPlaying.text = "Reconnecting  " + m.playing.title + " ..."
            return
        end if
        m.stallTimer.control = "stop"
        m.nowPlaying.text = m.playing.title + " is unavailable right now. Pick another channel."
        showPanel()
    end if
end sub

sub saveLastChannel(content as Object)
    data = {
        title: content.title
        url: content.url
        streamFormat: content.streamFormat
        logo: content.HDPosterUrl
        headers: content.HttpHeaders
    }
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("lastChannel", FormatJson(data))
    sec.Flush()
end sub

function loadLastChannel() as Dynamic
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if not sec.Exists("lastChannel") then return invalid
    data = ParseJson(sec.Read("lastChannel"))
    if type(data) <> "roAssociativeArray" or data.url = invalid or data.url = "" then return invalid
    item = CreateObject("roSGNode", "ContentNode")
    item.title = data.title
    item.url = data.url
    item.streamFormat = data.streamFormat
    if data.logo <> invalid then item.HDPosterUrl = data.logo
    if type(data.headers) = "roArray" then item.HttpHeaders = data.headers
    return item
end function

' ---------- Search ----------

sub doSearch(query as String)
    q = LCase(query.Trim())
    if q = ""
        clearSearch()
        return
    end if

    results = CreateObject("roSGNode", "ContentNode")
    row = results.CreateChild("ContentNode")
    count = 0
    for each ch in m.channels
        if Instr(1, LCase(ch.name), q) > 0 or Instr(1, LCase(ch.group), q) > 0
            SetChannelFields(row.CreateChild("ContentNode"), ch)
            count = count + 1
        end if
    end for

    if count = 0
        showMessage("No matches", "No channels match """ + query.Trim() + """.")
        return
    end if

    row.title = "Search: " + query.Trim() + "  (" + StrI(count).Trim() + ")"
    m.searchActive = true
    showLists([row], 0, 0)
    m.focusOnChannels = true
    m.channelList.setFocus(true)
    updateHint()
end sub

sub clearSearch()
    m.searchActive = false
    if m.allContent <> invalid
        showLists(allRows(), firstCategoryIndex(), 0)
        m.focusOnChannels = false
        m.categoryList.setFocus(true)
    end if
    updateHint()
end sub

' ---------- Dialogs ----------

' Steps through the built-in sources, plus the custom playlist when one is saved.
sub stepSource(delta as Integer)
    choices = []
    for i = 0 to PlaylistSources().Count() - 1
        choices.Push(i)
    end for
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if sec.Exists("playlistUrl") and sec.Read("playlistUrl") <> "" then choices.Push(-1)
    choice = 0
    for i = 0 to choices.Count() - 1
        if choices[i] = getSourceIndex() then choice = i
    end for
    choice = (choice + delta + choices.Count()) mod choices.Count()
    saveSourceIndex(choices[choice])
end sub

' ---------- Options menu ----------

function menuRow(parent as Object, id as String, title as String, value as String, isToggle as Boolean) as Object
    row = parent.CreateChild("ContentNode")
    row.id = id
    row.title = title
    row.description = value
    if isToggle then row.shortDescriptionLine1 = "toggle" else row.shortDescriptionLine1 = "action"
    return row
end function

function dlnaLabel() as String
    if isDlnaOn() then return "On"
    return "Off"
end function

function hasCountryToggle() as Boolean
    index = getSourceIndex()
    return index >= 0 and PlaylistSources()[index].country <> ""
end function

function countryLabel() as String
    if getCountry() = "" then return "All countries"
    return "US only"
end function

sub showMenu()
    markMenuUsed()
    updateHint()
    m.menuFavoriteItem = focusedChannel()
    root = CreateObject("roSGNode", "ContentNode")
    if m.menuFavoriteItem <> invalid
        if isFavorite(m.menuFavoriteItem.url)
            menuRow(root, "favorite", "Remove from favorites", m.menuFavoriteItem.title, false)
        else
            menuRow(root, "favorite", "Add to favorites", m.menuFavoriteItem.title, false)
        end if
    end if
    m.menuStartSource = getSourceIndex()
    menuRow(root, "source", "Source", getSourceName(), true)
    menuRow(root, "subtitles", "Subtitles", subtitleModes()[getSubtitleIndex()].label, true)
    menuRow(root, "subtitleStyle", "Subtitle style", subtitleStyles()[getSubtitleStyleIndex()].label, true)
    menuRow(root, "quality", "Video quality", qualityOptions()[getQualityIndex()].short, true)
    if hasCountryToggle() then menuRow(root, "country", "Countries", countryLabel(), true)
    menuRow(root, "guide", "Program guide", "", false)
    menuRow(root, "reminders", "Reminders", StrI(m.reminders.Count()).Trim() + " set", false)
    menuRow(root, "picture", "Picture size", pictureLabel(), true)
    menuRow(root, "search", "Search channels", "", false)
    menuRow(root, "url", "Set playlist URL", "", false)
    menuRow(root, "files", "Set My Files website", "", false)
    menuRow(root, "dlna", "Home media servers (DLNA)", dlnaLabel(), true)
    menuRow(root, "scan", "Scan network for media", "", false)
    menuRow(root, "nas", "Set NAS / WebDAV URL (home)", "", false)
    menuRow(root, "nasRemote", "Set NAS URL (away from home)", "", false)
    menuRow(root, "reload", "Reload playlist", "", false)

    m.optionsMenu.content = root
    m.optionsMenu.visible = true
    m.optionsMenu.active = true
end sub

sub closeMenu()
    m.optionsMenu.visible = false
    m.optionsMenu.active = false
    restoreFocus()
    if m.reloadOnClose = true or m.sourceChanged = true
        m.reloadOnClose = false
        m.sourceChanged = false
        loadPlaylist()
    end if
end sub

sub onMenuClosed()
    closeMenu()
end sub

' A settings row was cycled: change the value and refresh just that row.
sub onMenuCycle()
    c = m.optionsMenu.cycle
    row = m.optionsMenu.content.getChild(c.index)
    if row = invalid then return
    if row.id = "source"
        stepSource(c.delta)
        row.description = getSourceName()
        ' Reload once when the menu closes, and only if the source really changed.
        m.sourceChanged = getSourceIndex() <> m.menuStartSource
    else if row.id = "subtitles"
        stepSubtitles(c.delta)
        row.description = subtitleModes()[getSubtitleIndex()].label
    else if row.id = "subtitleStyle"
        stepSubtitleStyle(c.delta)
        row.description = subtitleStyles()[getSubtitleStyleIndex()].label
    else if row.id = "quality"
        stepQuality(c.delta)
        row.description = qualityOptions()[getQualityIndex()].short
    else if row.id = "picture"
        togglePictureMode()
        row.description = pictureLabel()
    else if row.id = "dlna"
        if isDlnaOn() then saveSetting("dlna", "off") else saveSetting("dlna", "on")
        row.description = dlnaLabel()
        m.reloadOnClose = true
    else if row.id = "country"
        if getCountry() = "" then saveCountry("us") else saveCountry("")
        row.description = countryLabel()
        m.reloadOnClose = true
    end if
end sub

sub onMenuSelected()
    row = m.optionsMenu.content.getChild(m.optionsMenu.selected)
    if row = invalid then return
    action = row.id
    closeMenu()
    if action = "favorite"
        ' Same path as the Play/Pause key, so the panel is rebuilt and focus kept.
        toggleFocusedFavorite()
    else if action = "source"
        showSourcePicker()
    else if action = "search"
        showKeyboard("Search channels", "", "search")
    else if action = "url"
        showKeyboard("Playlist URL (M3U)", getPlaylistUrl(), "url")
    else if action = "files"
        showKeyboard("My Files website URL", getFilesUrl(), "files")
    else if action = "nas"
        showKeyboard("NAS WebDAV URL  e.g. http://user:pass@192.168.1.20:5005/videos", getDavUrl(), "nas")
    else if action = "guide"
        openGuide()
    else if action = "reminders"
        showRemindersList()
    else if action = "picture"
        togglePictureMode()
    else if action = "scan"
        startNetworkScan()
    else if action = "nasRemote"
        showKeyboard("Remote NAS URL  e.g. https://user:pass@nii-linux.tailnet.ts.net/", getDavRemoteUrl(), "nasRemote")
    else if action = "reload"
        loadPlaylist()
    end if
end sub

' ---------- Network scan (NAS / shared drives) ----------

sub startNetworkScan()
    if m.scanTask <> invalid
        m.scanTask.unobserveField("done")
        m.scanTask.unobserveField("progress")
        m.scanTask.control = "stop"
    end if
    showToast("Scanning your network for media servers and shared drives...")
    m.scanTask = CreateObject("roSGNode", "NetScanTask")
    m.scanTask.observeField("progress", "onScanProgress")
    m.scanTask.observeField("done", "onScanDone")
    m.scanTask.control = "run"
end sub

sub onScanProgress()
    showToast(m.scanTask.progress)
end sub

sub onScanDone()
    if m.scanTask.done <> true then return
    m.scanFound = m.scanTask.found
    if m.scanFound = invalid then m.scanFound = []
    if m.scanFound.Count() = 0
        showMessage("Nothing found", "No WebDAV servers or shared drives answered on this network." + chr(10) + chr(10) + "DLNA media servers are found automatically and appear as ""DLNA ..."" categories. For SMB-only shares, start the Ellis TV bridge (scripts/nas-bridge.sh) on that computer, then scan again.")
        return
    end if
    labels = []
    for each f in m.scanFound
        labels.Push(f.label)
    end for
    labels.Push("Cancel")
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = "Found on your network"
    dialog.message = ["Pick a media server to browse. Shared drives (SMB) play through the Ellis TV bridge."]
    dialog.buttons = labels
    dialog.observeFieldScoped("buttonSelected", "onScanPick")
    m.top.dialog = dialog
end sub

sub onScanPick()
    index = m.top.dialog.buttonSelected
    m.top.dialog.close = true
    if index < 0 or index >= m.scanFound.Count() then return
    f = m.scanFound[index]
    if f.kind = "smb"
        showMessage("Shared drive at " + f.ip, "Roku can't play SMB directly. On that computer run the Ellis TV bridge:" + chr(10) + chr(10) + "  ./scripts/nas-bridge.sh" + chr(10) + chr(10) + "with SMB_HOST or MEDIA_DIR and BRIDGE_USER / BRIDGE_PASS in .env, then scan again and pick the bridge.")
        return
    end if
    m.scanServer = f
    if f.login
        showKeyboard("Username for " + f.ip, "", "davUser")
    else
        useScannedServer("", "")
    end if
end sub

' Saves the picked server as the home NAS URL (login embedded, see MyFiles SplitCredentials).
sub useScannedServer(user as String, pass as String)
    url = m.scanServer.url
    if user <> ""
        esc = CreateObject("roUrlTransfer")
        url = "http://" + esc.Escape(user) + ":" + esc.Escape(pass) + "@" + m.scanServer.ip + ":" + StrI(m.scanServer.port).Trim() + "/"
    end if
    saveSetting("davUrl", url)
    showToast("Loading files from " + m.scanServer.ip + " ...")
    loadPlaylist()
end sub

sub showKeyboard(title as String, text as String, purpose as String)
    m.keyboardPurpose = purpose
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = title
    dialog.text = text
    dialog.buttons = ["OK", "Cancel"]
    dialog.observeFieldScoped("buttonSelected", "onKeyboardButton")
    m.top.dialog = dialog
end sub

sub onKeyboardButton()
    dialog = m.top.dialog
    index = dialog.buttonSelected
    text = dialog.text
    dialog.close = true
    if index <> 0 then return

    if m.keyboardPurpose = "search"
        doSearch(text)
    else if m.keyboardPurpose = "url"
        savePlaylistUrl(text.Trim())
        loadPlaylist()
    else if m.keyboardPurpose = "files"
        sec = CreateObject("roRegistrySection", "FreeCinema")
        sec.Write("filesUrl", text.Trim())
        sec.Flush()
        loadPlaylist()
    else if m.keyboardPurpose = "nas"
        saveSetting("davUrl", text.Trim())
        loadPlaylist()
    else if m.keyboardPurpose = "nasRemote"
        saveSetting("davRemoteUrl", text.Trim())
        loadPlaylist()
    else if m.keyboardPurpose = "davUser"
        m.scanUser = text.Trim()
        showKeyboard("Password for " + m.scanServer.ip, "", "davPass")
        if m.top.dialog.textEditBox <> invalid then m.top.dialog.textEditBox.secureMode = true
    else if m.keyboardPurpose = "davPass"
        useScannedServer(m.scanUser, text)
    end if
end sub

sub showMessage(title as String, text as String)
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = title
    dialog.message = [text]
    dialog.buttons = ["OK"]
    dialog.observeFieldScoped("buttonSelected", "onMessageButton")
    m.top.dialog = dialog
end sub

sub onMessageButton()
    m.top.dialog.close = true
end sub

' ---------- Remote keys ----------

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.optionsMenu.visible then return true

    ' Replay (the curved-arrow key) toggles subtitles from anywhere.
    if key = "replay"
        cycleSubtitles()
        return true
    end if

    ' Full screen: Up/Down zaps, OK shows what's on, Rewind opens the guide, any other key brings the panel back.
    if not m.panelShown
        if key = "up"
            zapChannel(-1)
        else if key = "down"
            zapChannel(1)
        else if key = "OK"
            showNowCard()
        else if key = "rewind"
            openGuide()
        else if key = "options"
            showPanel()
            showMenu()
        else
            showPanel()
        end if
        return true
    end if

    if key = "options"
        showMenu()
        return true
    end if

    if key = "right" and m.categoryList.hasFocus() and focusedRowIsGuide()
        openGuide()
        return true
    end if

    if key = "right" and m.categoryList.hasFocus()
        if m.channelList.content <> invalid and m.channelList.content.getChildCount() > 0
            m.focusOnChannels = true
            m.channelList.setFocus(true)
            updateHint()
        end if
        return true
    end if

    if key = "left" and m.channelList.hasFocus()
        m.focusOnChannels = false
        m.categoryList.setFocus(true)
        updateHint()
        return true
    end if

    if key = "play" and m.channelList.hasFocus()
        toggleFocusedFavorite()
        return true
    end if

    if key = "back"
        if m.searchActive
            clearSearch()
            return true
        end if
        if m.playing <> invalid
            hidePanel()
            return true
        end if
    end if

    return false
end function

' ---------- Program guide ----------

' Category to show at launch: the first real one, skipping the "Guide" entry.
function firstCategoryIndex() as Integer
    if m.guideRow <> invalid and allRows().Count() > 1 then return 1
    return 0
end function

function focusedRowIsGuide() as Boolean
    if m.listRows = invalid or not m.categoryList.hasFocus() then return false
    index = m.categoryList.itemFocused
    if index < 0 or index >= m.listRows.Count() then return false
    return m.listRows[index].id = "guide"
end function

sub onCategorySelected()
    if focusedRowIsGuide() then openGuide()
end sub

sub loadGuideData()
    if m.guideTask <> invalid then return
    m.guideTask = CreateObject("roSGNode", "GuideTask")
    m.guideTask.url = GuideUrl()
    m.guideTask.observeField("done", "onGuideData")
    m.guideTask.control = "run"
end sub

sub onGuideData()
    ' Read the field once: every read copies the whole guide across threads.
    data = m.guideTask.guide
    m.guideTask = invalid
    if data <> invalid
        if data.Count() > 0 then m.guideData = data
    end if
end sub

function programsFor(url as Dynamic) as Dynamic
    if m.guideData = invalid then return invalid
    key = GuideKeyFor(url)
    if key = "" then return invalid
    return m.guideData[key]
end function

' Bottom-right card with the current and next show (or "No program info").
sub showNowCard()
    if m.playing = invalid then return
    progs = programsFor(m.playing.url)
    i = ProgramIndexAt(progs, NowSeconds())
    current = invalid
    upNext = invalid
    if i >= 0
        current = progs[i]
        if i + 1 < progs.Count() then upNext = progs[i + 1]
    end if
    m.nowCard.info = { channel: m.playing.title, category: playingCategory(), logo: m.playing.HDPosterUrl, program: current, upNext: upNext }
    m.nowCard.show = true
end sub

' Categories the guide can show (everything except the Guide entry and empty rows).
function guideCategories() as Object
    cats = []
    if m.listRows = invalid then return cats
    for each row in m.listRows
        if row.id <> "guide" and row.getChildCount() > 0 then cats.Push(row)
    end for
    return cats
end function

sub openGuide()
    cats = guideCategories()
    if cats.Count() = 0 then return
    ' Start with the category on screen (or the playing channel's favorites/first category).
    m.guideCatIndex = 0
    current = m.channelList.content
    for i = 0 to cats.Count() - 1
        if current <> invalid
            if cats[i].isSameNode(current) then m.guideCatIndex = i
        end if
    end for
    m.guideOpen = true
    m.optionsMenu.visible = false
    m.nowCard.hide = true
    setBarVisible(false)
    m.panel.visible = false
    m.guide.visible = true
    applyVideoRect()
    fillGuide()
    m.guide.setFocus(true)
end sub

sub fillGuide()
    cats = guideCategories()
    if cats.Count() = 0 then return
    if m.guideCatIndex >= cats.Count() then m.guideCatIndex = 0
    row = cats[m.guideCatIndex]
    m.guideChannels = []
    start = 0
    for i = 0 to row.getChildCount() - 1
        item = row.getChild(i)
        m.guideChannels.Push({ title: item.title, url: item.url, logo: item.HDPosterUrl, programs: programsFor(item.url), genres: guideGenres(item.url) })
        if m.playing <> invalid
            if item.url = m.playing.url then start = i
        end if
    end for
    name = row.title
    split = Instr(1, name, "  (")
    if split > 0 then name = Left(name, split - 1)
    watching = "nothing"
    if m.playing <> invalid then watching = m.playing.title
    m.guide.category = name
    m.guide.watching = watching
    m.guide.reminders = reminderIds()
    m.guide.startIndex = start
    m.guide.channels = m.guideChannels
end sub

sub closeGuide()
    m.guideOpen = false
    m.guide.visible = false
    m.panel.visible = true
    applyVideoRect()
    if m.panelShown
        restoreFocus()
        setBarVisible(m.playing <> invalid)
    else
        m.top.setFocus(true)
        showNowCard()
    end if
end sub

sub onGuideAction()
    a = m.guide.action
    if a = invalid then return
    ch = invalid
    if m.guideChannels <> invalid
        if a.index >= 0 and a.index < m.guideChannels.Count() then ch = m.guideChannels[a.index]
    end if
    if a.kind = "close"
        closeGuide()
    else if a.kind = "filter"
        m.guideCatIndex = m.guideCatIndex + 1
        fillGuide()
    else if a.kind = "watch" and ch <> invalid
        item = CreateObject("roSGNode", "ContentNode")
        source = m.channelByUrl[ch.url]
        if source <> invalid
            SetChannelFields(item, source)
        else
            item.title = ch.title
            item.url = ch.url
            item.HDPosterUrl = ch.logo
            item.streamFormat = "hls"
        end if
        closeGuide()
        playItem(item)
        hidePanel()
    else if a.kind = "remind" and ch <> invalid
        showReminderCard(ch, a.program)
    else if a.kind = "quickRemind" and ch <> invalid
        id = ReminderId(ch.url, a.program[0])
        if findReminder(id) <> invalid
            removeReminder(id)
        else if not addReminder(ch, a.program, reminderDefaults())
            showMessage("Reminders full", "You can keep up to " + StrI(MaxReminders()).Trim() + " reminders. Remove one from * > Reminders.")
        end if
        m.guide.reminders = reminderIds()
    end if
end sub

sub showReminderCard(ch as Object, p as Object)
    id = ReminderId(ch.url, p[0])
    existing = findReminder(id)
    d = reminderDefaults()
    if existing <> invalid then d = { auto: existing.auto, countdown: existing.countdown, lead: existing.lead }
    card = CreateObject("roSGNode", "ReminderCard")
    m.top.appendChild(card)
    m.reminderCard = card
    m.reminderCtx = { ch: ch, p: p, id: id }
    card.observeField("result", "onReminderCardResult")
    card.info = { title: p[2], channel: ch.title, start: p[0], exists: existing <> invalid, auto: d.auto, countdown: d.countdown, lead: d.lead }
    card.setFocus(true)
end sub

sub onReminderCardResult()
    card = m.reminderCard
    if card = invalid then return
    res = card.result
    ctx = m.reminderCtx
    m.top.removeChild(card)
    m.reminderCard = invalid
    if res.action = "set"
        if not addReminder(ctx.ch, ctx.p, res)
            showMessage("Reminders full", "You can keep up to " + StrI(MaxReminders()).Trim() + " reminders. Remove one from * > Reminders.")
        end if
    else if res.action = "cancel"
        removeReminder(ctx.id)
    end if
    if m.guideOpen then m.guide.reminders = reminderIds()
    refocusAfterOverlay()
end sub

' * > Reminders: pick one to delete it.
sub showRemindersList()
    if m.reminders.Count() = 0
        showMessage("Reminders", "No reminders set. Open the Guide and press OK on a show that hasn't started yet.")
        return
    end if
    m.reminders.SortBy("start")
    labels = []
    for each r in m.reminders
        labels.Push(FormatClock(r.start) + "   " + r.title + "  (" + r.channel + ")")
    end for
    labels.Push("Close")
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = "Reminders"
    dialog.message = ["Pick a reminder to delete it."]
    dialog.buttons = labels
    dialog.observeFieldScoped("buttonSelected", "onReminderListPick")
    m.top.dialog = dialog
end sub

sub onReminderListPick()
    index = m.top.dialog.buttonSelected
    m.top.dialog.close = true
    if index < 0 or index >= m.reminders.Count() then return
    removeReminder(m.reminders[index].id)
    showToast("Reminder deleted")
end sub


' Category name for the HUD: the row being browsed if it holds the channel, else the channel's first category.
function playingCategory() as String
    if m.playing = invalid then return ""
    row = m.channelList.content
    if row <> invalid
        if indexOfUrl(row, m.playing.url) >= 0
            name = row.title
            split = Instr(1, name, "  (")
            if split > 0 then name = Left(name, split - 1)
            return name
        end if
    end if
    ch = m.channelByUrl[m.playing.url]
    if ch = invalid then return ""
    if ch.cats = invalid then return ""
    if ch.cats.Count() = 0 then return ""
    return ch.cats[0]
end function

' Up to two genre names for the guide's details line, e.g. "Sitcoms  -  Old School".
function guideGenres(url as String) as String
    ch = m.channelByUrl[url]
    if ch = invalid then return ""
    if ch.cats = invalid then return ""
    names = []
    for each c in ch.cats
        if names.Count() < 2 then names.Push(c)
    end for
    return names.Join("  -  ")
end function
