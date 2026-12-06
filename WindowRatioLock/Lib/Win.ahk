#Requires AutoHotkey v2.0

;==============================================================================
; Win - window and monitor helpers (all coordinates = physical screen pixels)
;==============================================================================

; Window rectangle including the invisible resize borders
WinRect(hwnd)
{
    rc := Buffer(16, 0)

    if !DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rc)
        return 0

    l := NumGet(rc, 0, "Int")
    t := NumGet(rc, 4, "Int")
    r := NumGet(rc, 8, "Int")
    b := NumGet(rc, 12, "Int")

    return {X: l, Y: t, W: r - l, H: b - t}
}

; Visible rectangle (without the invisible shadow border on Windows 10/11)
FrameRect(hwnd)
{
    rc := Buffer(16, 0)

    ; DWMWA_EXTENDED_FRAME_BOUNDS = 9
    hr := DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 9
        , "Ptr", rc, "UInt", 16, "UInt")

    if (hr != 0)
        return WinRect(hwnd)

    l := NumGet(rc, 0, "Int")
    t := NumGet(rc, 4, "Int")
    r := NumGet(rc, 8, "Int")
    b := NumGet(rc, 12, "Int")

    if (r - l <= 0 || b - t <= 0)
        return WinRect(hwnd)

    return {X: l, Y: t, W: r - l, H: b - t}
}

; Client area in screen coordinates
ClientRect(hwnd)
{
    rc := Buffer(16, 0)

    if !DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rc)
        return 0

    pt := Buffer(8, 0)

    if !DllCall("ClientToScreen", "Ptr", hwnd, "Ptr", pt)
        return 0

    w := NumGet(rc, 8, "Int")
    h := NumGet(rc, 12, "Int")

    if (w <= 0 || h <= 0)
        return 0

    return {X: NumGet(pt, 0, "Int"), Y: NumGet(pt, 4, "Int"), W: w, H: h}
}

; Work area and full area of the monitor the window is on
MonitorInfo(hwnd)
{
    hmon := DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
    mi := Buffer(40, 0)
    NumPut("UInt", 40, mi, 0)

    DllCall("GetMonitorInfoW", "Ptr", hmon, "Ptr", mi)

    return {
        ML: NumGet(mi, 4, "Int"),  MT: NumGet(mi, 8, "Int"),
        MR: NumGet(mi, 12, "Int"), MB: NumGet(mi, 16, "Int"),
        L: NumGet(mi, 20, "Int"),  T: NumGet(mi, 24, "Int"),
        R: NumGet(mi, 28, "Int"),  B: NumGet(mi, 32, "Int")
    }
}

CursorPos(&x, &y)
{
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    x := NumGet(pt, 0, "Int")
    y := NumGet(pt, 4, "Int")
}

; Real application window (visible, not cloaked, not a tool/owned window, has a title)
IsMainWindow(hwnd)
{
    if (!hwnd || !DllCall("IsWindow", "Ptr", hwnd) || !DllCall("IsWindowVisible", "Ptr", hwnd))
        return false

    cloaked := 0
    DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14, "UInt*", &cloaked, "UInt", 4)

    if cloaked
        return false

    try
    {
        if (WinGetExStyle("ahk_id " hwnd) & 0x80)      ; WS_EX_TOOLWINDOW
            return false

        if DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr")   ; GW_OWNER
            return false

        return (WinGetTitle("ahk_id " hwnd) != "")
    }
    catch
        return false
}

IsFullscreen(hwnd)
{
    try
        style := WinGetStyle("ahk_id " hwnd)
    catch
        return false

    if ((style & 0xC00000) = 0xC00000)     ; has a title bar -> not fullscreen
        return false

    r := WinRect(hwnd)

    if !r
        return false

    m := MonitorInfo(hwnd)

    return (r.X <= m.ML && r.Y <= m.MT && r.X + r.W >= m.MR && r.Y + r.H >= m.MB)
}

; May this window be resized automatically right now?
; prog decides whether maximized windows are ignored (configurable per program).
WindowEligible(hwnd, prog := 0)
{
    if !DllCall("IsWindow", "Ptr", hwnd)
        return false

    try
        mm := WinGetMinMax("ahk_id " hwnd)
    catch
        return false

    if (mm = -1)
        return false

    if (mm = 1 && (!IsObject(prog) || prog.IgnoreMax))
        return false

    return !IsFullscreen(hwnd)
}

; Largest main window of a program
FindMainWindow(name)
{
    best := 0
    bestArea := -1

    for hwnd in WinGetList("ahk_exe " name)
    {
        if !IsMainWindow(hwnd)
            continue

        r := WinRect(hwnd)

        if (r && r.W * r.H > bestArea)
        {
            best := hwnd
            bestArea := r.W * r.H
        }
    }

    return best
}

DisplayProgramName(name)
{
    SplitPath(name, , , , &base)

    if (base = "")
        return name

    return StrUpper(SubStr(base, 1, 1)) SubStr(base, 2)
}

GetProgramIcon(prog)
{
    if (prog.Path != "" && FileExist(prog.Path))
        return prog.Path

    return ""
}
