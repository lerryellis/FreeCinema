' Program guide helpers shared by the scene and the guide screen. Programs are [start, stop, title, desc]
' with start/stop as epoch seconds; channels are matched to guide.json by a key read from the stream URL.

function NowSeconds() as Integer
    return CreateObject("roDateTime").AsSeconds()
end function

' Guide key for a stream URL ("" when the channel has no listings source).
function GuideKeyFor(url as Dynamic) as String
    if url = invalid then return ""
    match = CreateObject("roRegex", "jmp2\.uk/plu-([0-9a-f]{24})", "i").Match(url)
    if match.Count() > 1 then return LCase(match[1])
    return ""
end function

' Index of the program airing at time t, or -1.
function ProgramIndexAt(programs as Dynamic, t as Integer) as Integer
    if type(programs) <> "roArray" then return -1
    for i = 0 to programs.Count() - 1
        p = programs[i]
        if p[0] <= t and t < p[1] then return i
    end for
    return -1
end function

' "9:05 PM" in the Roku's local time zone.
function FormatClock(t as Integer) as String
    dt = CreateObject("roDateTime")
    dt.FromSeconds(t)
    dt.ToLocalTime()
    h = dt.GetHours()
    suffix = " AM"
    if h >= 12 then suffix = " PM"
    h = h mod 12
    if h = 0 then h = 12
    mins = dt.GetMinutes()
    pad = ""
    if mins < 10 then pad = "0"
    return StrI(h).Trim() + ":" + pad + StrI(mins).Trim() + suffix
end function

function FormatRange(startT as Integer, stopT as Integer) as String
    return FormatClock(startT) + " - " + FormatClock(stopT)
end function

' "18 min left" / "1 h 05 min left"
function FormatLeft(seconds as Integer) as String
    mins = Int((seconds + 59) / 60)
    if mins < 60 then return StrI(mins).Trim() + " min left"
    rest = mins mod 60
    pad = ""
    if rest < 10 then pad = "0"
    return StrI(Int(mins / 60)).Trim() + " h " + pad + StrI(rest).Trim() + " min left"
end function

' "in 18 min" / "in 2 h 10 min" / "now"
function FormatStartsIn(seconds as Integer) as String
    if seconds <= 0 then return "now"
    mins = Int((seconds + 59) / 60)
    if mins < 60 then return "in " + StrI(mins).Trim() + " min"
    return "in " + StrI(Int(mins / 60)).Trim() + " h " + StrI(mins mod 60).Trim() + " min"
end function
