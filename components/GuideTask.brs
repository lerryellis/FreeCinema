sub init()
    m.top.functionName = "run"
end sub

sub run()
    guide = {}
    xfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    xfer.SetMessagePort(port)
    xfer.SetUrl(m.top.url)
    xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    xfer.InitClientCertificates()
    xfer.EnableEncodings(true)
    if xfer.AsyncGetToString()
        msg = wait(45000, port)
        if type(msg) = "roUrlEvent" and msg.GetResponseCode() = 200
            data = ParseJson(msg.GetString())
            if type(data) = "roAssociativeArray" and type(data.ch) = "roAssociativeArray" then guide = data.ch
        else
            xfer.AsyncCancel()
        end if
    end if
    m.top.guide = guide
    m.top.done = true
end sub
