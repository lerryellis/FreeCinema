' Finds DLNA / UPnP media servers on the home network (minidlna, Plex, Jellyfin, NAS boxes) and lists
' their videos. Discovery is SSDP multicast; browsing is the ContentDirectory "Browse" SOAP call.
' DLNA servers stream over plain HTTP, so the Roku player can play the items directly - no bridge.
' Uses FindDavElements / FindDavText / DavLocalName / ResolveUrl from MyFiles.brs.

function DlnaMaxItems() as Integer
    return 3000
end function

function DlnaMaxContainers() as Integer
    return 200
end function

' Returns rows ({ title, items[] }) for every media server found, prefixed "DLNA <server name>".
function LoadDlnaServers() as Object
    rows = []
    for each location in DiscoverDlnaServers()
        server = ReadDlnaDevice(location)
        if server <> invalid
            state = { files: [], seen: {}, containers: 0 }
            BrowseDlna(server, "0", "", 0, state)
            rows.Append(GroupFileRows(state.files, "DLNA " + server.name))
        end if
    end for
    return rows
end function

' SSDP M-SEARCH for MediaServer devices; returns their description URLs (LOCATION headers).
function DiscoverDlnaServers() as Object
    locations = []
    seen = {}
    port = CreateObject("roMessagePort")
    udp = CreateObject("roDatagramSocket")
    udp.SetMessagePort(port)
    group = CreateObject("roSocketAddress")
    group.SetAddress("239.255.255.250:1900")
    udp.SetSendToAddress(group)
    udp.NotifyReadable(true)

    crlf = chr(13) + chr(10)
    search = "M-SEARCH * HTTP/1.1" + crlf + "HOST: 239.255.255.250:1900" + crlf + "MAN: ""ssdp:discover""" + crlf + "MX: 2" + crlf + "ST: urn:schemas-upnp-org:device:MediaServer:1" + crlf + crlf
    ' UDP can drop packets, so ask twice.
    udp.SendStr(search)
    udp.SendStr(search)

    timer = CreateObject("roTimespan")
    while timer.TotalMilliseconds() < 3000
        msg = wait(200, port)
        if type(msg) = "roSocketEvent" and udp.IsReadable()
            reply = udp.ReceiveStr(4096)
            if reply <> invalid and Instr(1, LCase(reply), "mediaserver") > 0
                for each line in reply.Split(chr(10))
                    line = line.Trim()
                    if LCase(Left(line, 9)) = "location:"
                        location = Mid(line, 10).Trim()
                        if location <> "" and not seen.DoesExist(location)
                            seen[location] = true
                            locations.Push(location)
                        end if
                    end if
                end for
            end if
        end if
    end while
    udp.Close()
    return locations
end function

' Reads the device description: { name, controlUrl, serviceType } or invalid.
function ReadDlnaDevice(location as String) as Dynamic
    text = FetchText(location)
    if text = invalid or text = "" then return invalid
    root = CreateObject("roXMLElement")
    if not root.Parse(text) then return invalid

    name = FindDavText(root, "friendlyName")
    if name = invalid or name.Trim() = "" then name = "Media server"
    base = FindDavText(root, "URLBase")
    if base = invalid or base.Trim() = "" then base = location

    for each service in FindDavElements(root, "service")
        serviceType = FindDavText(service, "serviceType")
        control = FindDavText(service, "controlURL")
        if serviceType <> invalid and control <> invalid and Instr(1, serviceType, "ContentDirectory") > 0
            return { name: name.Trim(), controlUrl: ResolveUrl(base.Trim(), control.Trim()), serviceType: serviceType.Trim() }
        end if
    end for
    return invalid
end function

' Walks containers up to 4 levels deep, collecting video items into state.files.
sub BrowseDlna(server as Object, objectId as String, groupPath as String, depth as Integer, state as Object)
    if depth > 4 or state.containers >= DlnaMaxContainers() or state.files.Count() >= DlnaMaxItems() then return
    state.containers = state.containers + 1

    containers = []
    start = 0
    while true
        page = DlnaBrowsePage(server, objectId, start)
        if page = invalid then exit while
        for each c in page.containers
            if not IsSkippedDlnaFolder(c.title) then containers.Push(c)
        end for
        for each item in page.items
            if not state.seen.DoesExist(item.url) and state.files.Count() < DlnaMaxItems()
                state.seen[item.url] = true
                item.group = groupPath
                state.files.Push(item)
            end if
        end for
        start = start + page.returned
        if page.returned = 0 or start >= page.total then exit while
    end while

    ' Real folder trees first ("Browse Folders"), so duplicates in "All Video" etc. are dropped.
    ordered = []
    for each c in containers
        if Instr(1, LCase(c.title), "folder") > 0 then ordered.Push(c)
    end for
    for each c in containers
        if Instr(1, LCase(c.title), "folder") = 0 then ordered.Push(c)
    end for

    for each c in ordered
        childPath = groupPath
        if not IsWrapperDlnaFolder(c.title)
            if childPath = "" then childPath = c.title else childPath = childPath + " / " + c.title
        end if
        BrowseDlna(server, c.id, childPath, depth + 1, state)
    end for
end sub

' Music and photo trees are skipped; only videos are listed.
function IsSkippedDlnaFolder(title as String) as Boolean
    t = LCase(title)
    for each word in ["music", "audio", "photo", "picture", "image", "podcast", "playlist"]
        if Instr(1, t, word) > 0 then return true
    end for
    return false
end function

' Server-made top-level folders that shouldn't appear in row names.
function IsWrapperDlnaFolder(title as String) as Boolean
    t = LCase(title.Trim())
    for each name in ["browse folders", "folders", "video", "videos", "all video", "all videos", "root"]
        if t = name then return true
    end for
    return false
end function

' One Browse call: { containers: [{ id, title }], items: [channel AAs], returned, total } or invalid.
function DlnaBrowsePage(server as Object, objectId as String, start as Integer) as Dynamic
    body = "<?xml version=""1.0"" encoding=""utf-8""?>"
    body = body + "<s:Envelope xmlns:s=""http://schemas.xmlsoap.org/soap/envelope/"" s:encodingStyle=""http://schemas.xmlsoap.org/soap/encoding/""><s:Body>"
    body = body + "<u:Browse xmlns:u=""" + server.serviceType + """>"
    body = body + "<ObjectID>" + XmlEscape(objectId) + "</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter>"
    body = body + "<StartingIndex>" + StrI(start).Trim() + "</StartingIndex><RequestedCount>200</RequestedCount><SortCriteria></SortCriteria>"
    body = body + "</u:Browse></s:Body></s:Envelope>"

    xfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    xfer.SetMessagePort(port)
    xfer.SetUrl(server.controlUrl)
    xfer.AddHeader("Content-Type", "text/xml; charset=""utf-8""")
    xfer.AddHeader("SOAPAction", """" + server.serviceType + "#Browse""")
    if not xfer.AsyncPostFromString(body) then return invalid
    msg = wait(10000, port)
    if type(msg) <> "roUrlEvent" or msg.GetResponseCode() <> 200
        xfer.AsyncCancel()
        return invalid
    end if

    envelope = CreateObject("roXMLElement")
    if not envelope.Parse(msg.GetString()) then return invalid
    didlText = FindDavText(envelope, "Result")
    returned = FindDavText(envelope, "NumberReturned")
    total = FindDavText(envelope, "TotalMatches")
    page = { containers: [], items: [], returned: 0, total: 0 }
    if returned <> invalid then page.returned = returned.ToInt()
    if total <> invalid then page.total = total.ToInt()
    if didlText = invalid or didlText = "" then return page

    didl = CreateObject("roXMLElement")
    if not didl.Parse(didlText) then return page
    children = didl.GetChildElements()
    if children = invalid then return page
    for each node in children
        kind = DavLocalName(node.GetName())
        title = FindDavText(node, "title")
        if title = invalid then title = ""
        if kind = "container"
            page.containers.Push({ id: node.GetAttributes().id, title: title.Trim() })
        else if kind = "item"
            item = DlnaVideoItem(node, title.Trim())
            if item <> invalid then page.items.Push(item)
        end if
    end for
    return page
end function

' Builds a channel AA from a DIDL <item> when it is a video with an HTTP resource.
function DlnaVideoItem(node as Object, title as String) as Dynamic
    upnpClass = FindDavText(node, "class")
    isVideo = (upnpClass <> invalid and Instr(1, LCase(upnpClass), "videoitem") > 0)
    url = ""
    mime = ""
    for each res in FindDavElements(node, "res")
        info = res.GetAttributes().protocolInfo
        if info = invalid then info = ""
        parts = info.Split(":")
        resMime = ""
        if parts.Count() >= 3 then resMime = LCase(parts[2])
        link = res.GetText().Trim()
        if Left(LCase(link), 4) = "http" and (Left(resMime, 6) = "video/" or (isVideo and url = ""))
            url = link
            mime = resMime
            if Left(resMime, 6) = "video/" then exit for
        end if
    end for
    if url = "" or not (isVideo or Left(mime, 6) = "video/") then return invalid

    logo = FindDavText(node, "albumArtURI")
    if logo = invalid then logo = ""
    if title = "" then title = NameFromUrl(url)
    return { name: title, group: "", logo: logo.Trim(), tvgId: "", url: url, format: DlnaStreamFormat(url, mime), headers: [] }
end function

' Prefer the file extension; fall back to the MIME type (some servers use extension-less URLs).
function DlnaStreamFormat(url as String, mime as String) as String
    path = LCase(url.Split("?")[0])
    if Right(path, 4) = ".mov" then return "mov"
    if Right(path, 4) = ".m4v" then return "mp4"
    if IsVideoPath(url) then return StreamFormatFor(url)
    if Instr(1, mime, "matroska") > 0 then return "mkv"
    if Instr(1, mime, "quicktime") > 0 then return "mov"
    if Instr(1, mime, "mpegurl") > 0 then return "hls"
    return "mp4"
end function

function XmlEscape(text as String) as String
    t = text.Replace("&", "&amp;")
    t = t.Replace("<", "&lt;")
    t = t.Replace(">", "&gt;")
    return t.Replace("""", "&quot;")
end function
