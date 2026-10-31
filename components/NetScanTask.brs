' Roku cannot open SMB shares or play from them, so the scan finds two things:
'   - WebDAV servers the player can stream from (the Ellis TV bridge on 8090, a NAS's own WebDAV)
'   - SMB computers (port 445), so the user knows where to run the bridge.

function ScanDavPorts() as Object
    return [
        { port: 8090, name: "Ellis TV bridge" }
        { port: 5005, name: "NAS WebDAV" }
    ]
end function

sub init()
    m.top.functionName = "run"
end sub

sub run()
    found = []
    prefix = localPrefix()
    if prefix = ""
        m.top.progress = "Not connected to a network."
        m.top.found = found
        m.top.done = true
        return
    end if

    own = m.ownIp
    hosts = []
    for i = 1 to 254
        ip = prefix + StrI(i).Trim()
        if ip <> own then hosts.Push(ip)
    end for

    for each p in ScanDavPorts()
        m.top.progress = "Looking for " + p.name + " servers..."
        found.Append(probeDav(hosts, p.port, p.name))
    end for

    m.top.progress = "Looking for shared drives (SMB)..."
    davIps = {}
    for each f in found
        davIps[f.ip] = true
    end for
    for each ip in probeSmb(hosts)
        label = "Shared drive (SMB) at " + ip
        if davIps.DoesExist(ip)
            label = label + "  - bridge running"
        else
            label = label + "  - needs the bridge"
        end if
        found.Push({ kind: "smb", ip: ip, port: 445, url: "", login: false, label: label })
    end for

    m.top.found = found
    m.top.done = true
end sub

' "192.168.100." for the Roku's first IPv4 address, or "" when offline.
function localPrefix() as String
    addrs = CreateObject("roDeviceInfo").GetIPAddrs()
    for each name in addrs
        ip = addrs[name]
        parts = ip.Split(".")
        if parts.Count() = 4
            m.ownIp = ip
            return parts[0] + "." + parts[1] + "." + parts[2] + "."
        end if
    end for
    return ""
end function

' WebDAV answers PROPFIND with 207 (open) or 401 (login required); other web servers do not.
function probeDav(hosts as Object, port as Integer, name as String) as Object
    results = []
    batch = 40
    i = 0
    while i < hosts.Count()
        msgPort = CreateObject("roMessagePort")
        pending = {}
        for j = i to i + batch - 1
            if j >= hosts.Count() then exit for
            url = "http://" + hosts[j] + ":" + StrI(port).Trim() + "/"
            xfer = CreateObject("roUrlTransfer")
            xfer.SetMessagePort(msgPort)
            xfer.SetUrl(url)
            xfer.SetRequest("PROPFIND")
            xfer.AddHeader("Depth", "0")
            xfer.SetConnectionTimeout(2)
            if xfer.AsyncPostFromString("")
                pending[StrI(xfer.GetIdentity()).Trim()] = { xfer: xfer, ip: hosts[j], url: url }
            end if
        end for

        deadline = CreateObject("roTimespan")
        while pending.Count() > 0 and deadline.TotalMilliseconds() < 2500
            msg = wait(100, msgPort)
            if type(msg) = "roUrlEvent"
                id = StrI(msg.GetSourceIdentity()).Trim()
                probe = pending[id]
                if probe <> invalid
                    code = msg.GetResponseCode()
                    if code = 207 or code = 401
                        label = name + " at " + probe.ip + ":" + StrI(port).Trim()
                        if code = 401 then label = label + "  (login)"
                        results.Push({ kind: "dav", ip: probe.ip, port: port, url: probe.url, login: (code = 401), label: label })
                    end if
                    pending.Delete(id)
                end if
            end if
        end while
        for each id in pending
            pending[id].xfer.AsyncCancel()
        end for
        i = i + batch
    end while
    return results
end function

' TCP connect to 445; a socket that becomes connected means an SMB server is listening.
function probeSmb(hosts as Object) as Object
    results = []
    batch = 50
    i = 0
    while i < hosts.Count()
        msgPort = CreateObject("roMessagePort")
        sockets = {}
        for j = i to i + batch - 1
            if j >= hosts.Count() then exit for
            addr = CreateObject("roSocketAddress")
            addr.SetAddress(hosts[j] + ":445")
            sock = CreateObject("roStreamSocket")
            sock.SetMessagePort(msgPort)
            sock.SetSendToAddress(addr)
            sock.NotifyWritable(true)
            sock.Connect()
            sockets[StrI(sock.GetID()).Trim()] = { sock: sock, ip: hosts[j] }
        end for

        deadline = CreateObject("roTimespan")
        while sockets.Count() > 0 and deadline.TotalMilliseconds() < 1500
            msg = wait(100, msgPort)
            if type(msg) = "roSocketEvent"
                id = StrI(msg.GetSocketID()).Trim()
                entry = sockets[id]
                if entry <> invalid
                    if entry.sock.IsConnected() then results.Push(entry.ip)
                    entry.sock.Close()
                    sockets.Delete(id)
                end if
            end if
        end while
        for each id in sockets
            sockets[id].sock.Close()
        end for
        i = i + batch
    end while
    return results
end function
