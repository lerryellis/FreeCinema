' Favorites are stored in the registry as a JSON array of stream URLs (registry space is ~16KB,
' so only URLs are saved) and resolved against the loaded playlist. They are shown at the top
' of the main content as "Favorites - All" plus one row per genre/network the channel belongs to.

function MaxFavorites() as Integer
    return 100
end function

sub loadFavorites()
    m.favorites = []
    m.favSet = {}
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if not sec.Exists("favorites") then return
    saved = ParseJson(sec.Read("favorites"))
    if type(saved) <> "roArray" then return
    for each url in saved
        if type(url) = "roString" or type(url) = "String"
            m.favorites.Push(url)
            m.favSet[url] = true
        end if
    end for
end sub

sub saveFavorites()
    sec = CreateObject("roRegistrySection", "FreeCinema")
    sec.Write("favorites", FormatJson(m.favorites))
    sec.Flush()
end sub

' Adds each DefaultFavorites() name the first time it appears in any loaded source.
' Restored names are remembered in "favSeeded" (same registry), so a wipe brings the backup back
' while favorites you remove later stay removed.
sub seedDefaultFavorites()
    sec = CreateObject("roRegistrySection", "FreeCinema")
    done = {}
    if sec.Exists("favSeeded")
        saved = ParseJson(sec.Read("favSeeded"))
        if type(saved) = "roArray"
            for each name in saved
                done[name] = true
            end for
        end if
    end if
    wanted = {}
    for each name in DefaultFavorites()
        if not done.DoesExist(LCase(name)) then wanted[LCase(name)] = true
    end for
    if wanted.Count() = 0 then return

    added = 0
    for each ch in m.channels
        key = LCase(ch.name)
        if wanted.DoesExist(key) and m.favorites.Count() < MaxFavorites()
            if not isFavorite(ch.url)
                m.favorites.Push(ch.url)
                m.favSet[ch.url] = true
            end if
            wanted.Delete(key)
            done[key] = true
            added = added + 1
        end if
    end for
    if added = 0 then return
    saveFavorites()
    sec.Write("favSeeded", FormatJson(done.Keys()))
    sec.Flush()
end sub

function isFavorite(url as String) as Boolean
    return m.favSet.DoesExist(url)
end function

' Adds or removes the channel; returns false if the favorites list is full.
function toggleFavorite(url as String) as Boolean
    if isFavorite(url)
        m.favSet.Delete(url)
        kept = []
        for each u in m.favorites
            if u <> url then kept.Push(u)
        end for
        m.favorites = kept
    else
        if m.favorites.Count() >= MaxFavorites() then return false
        m.favorites.Push(url)
        m.favSet[url] = true
    end if
    saveFavorites()
    refreshFavoriteRows()
    return true
end function

function favoriteRowCount() as Integer
    if m.favRows = invalid then return 0
    return m.favRows.Count()
end function

' Rebuilds m.favRows (render-thread nodes shown above the categories). The loaded playlist rows
' were created by the PlaylistTask thread and must never be modified here: changing them after
' the task has finished blocks the render thread forever (the UI freeze).
sub refreshFavoriteRows()
    m.favRows = []
    if m.allContent = invalid then return

    favs = []
    for each url in m.favorites
        ch = m.channelByUrl[url]
        if ch <> invalid then favs.Push(ch)
    end for
    if favs.Count() = 0 then return
    favs.SortBy("name", "i")

    m.favRows.Push(makeFavoriteRow("All", favs))
    for each name in m.rowNames
        matches = []
        for each ch in favs
            if channelInRow(ch, name) then matches.Push(ch)
        end for
        if matches.Count() > 0 then m.favRows.Push(makeFavoriteRow(name, matches))
    end for
end sub

' All rows for the panel: favorites first, then the playlist categories.
function allRows() as Object
    rows = []
    ' "Guide" opens the program guide; it has no channels of its own.
    if m.guideRow <> invalid then rows.Push(m.guideRow)
    if m.favRows <> invalid then rows.Append(m.favRows)
    if m.allContent <> invalid
        for i = 0 to m.allContent.getChildCount() - 1
            rows.Push(m.allContent.getChild(i))
        end for
    end if
    return rows
end function

function makeFavoriteRow(name as String, channels as Object) as Object
    row = CreateObject("roSGNode", "ContentNode")
    row.id = "fav:" + name
    if name = "All" then label = "Favorites" else label = "Fav " + name
    row.title = label + "  (" + StrI(channels.Count()).Trim() + ")"
    for each ch in channels
        SetChannelFields(row.CreateChild("ContentNode"), ch)
    end for
    return row
end function

function channelInRow(ch as Object, name as String) as Boolean
    if ch.cats = invalid then return false
    for each c in ch.cats
        if c = name then return true
    end for
    return false
end function
