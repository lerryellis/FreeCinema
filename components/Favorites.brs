' Favorites are stored in the registry as a JSON array of 16-character fingerprints (MD5 of the
' stream URL, see FavKey in Config.brs). The Roku gives an app ~16 KB of registry in total, and
' fingerprints keep 200 favorites near 4 KB however long the URLs are. They are resolved against the
' loaded playlist (PlaylistTask stores ch.favKey) and shown at the top as "Favorites" plus one row
' per genre/network the channel belongs to.

function MaxFavorites() as Integer
    return 200
end function

sub loadFavorites()
    m.favorites = []
    m.favSet = {}
    sec = CreateObject("roRegistrySection", "FreeCinema")
    if not sec.Exists("favorites") then return
    saved = ParseJson(sec.Read("favorites"))
    if type(saved) <> "roArray" then return
    converted = false
    for each item in saved
        if type(item) = "roString" or type(item) = "String"
            ' Older versions saved full URLs; turn them into fingerprints once.
            key = item
            if Len(item) <> 16 or Instr(1, item, "/") > 0
                key = FavKey(item)
                converted = true
            end if
            if not m.favSet.DoesExist(key)
                m.favorites.Push(key)
                m.favSet[key] = true
            end if
        end if
    end for
    if converted then saveFavorites()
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
            fav = channelFavKey(ch)
            if not m.favSet.DoesExist(fav)
                m.favorites.Push(fav)
                m.favSet[fav] = true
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

function channelFavKey(ch as Object) as String
    if ch.favKey <> invalid then return ch.favKey
    return FavKey(ch.url)
end function

function isFavorite(url as String) as Boolean
    return m.favSet.DoesExist(FavKey(url))
end function

' Adds or removes the channel; returns false if the favorites list is full.
function toggleFavorite(url as String) as Boolean
    key = FavKey(url)
    if m.favSet.DoesExist(key)
        m.favSet.Delete(key)
        kept = []
        for each k in m.favorites
            if k <> key then kept.Push(k)
        end for
        m.favorites = kept
    else
        if m.favorites.Count() >= MaxFavorites() then return false
        m.favorites.Push(key)
        m.favSet[key] = true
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
    for each key in m.favorites
        ch = m.channelByFavKey[key]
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
