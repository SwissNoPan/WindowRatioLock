#Requires AutoHotkey v2.0

;==============================================================================
; Alt functions - global window handling (like the program "AltDrag")
;
;   Move     hold Alt + drag with the left mouse button ANYWHERE in a window.
;            The click never reaches the window, so its content is not affected.
;   Resize   hold Alt + mouse wheel over a window (up = larger, down = smaller).
;   Snap     Alt + arrow keys dock the ACTIVE window to a half of the screen;
;            two arrows together (e.g. Left + Up) dock it into a corner (quarter).
;   Transparency   Ctrl + Alt + mouse wheel changes the transparency of the window under the mouse
;            (a small display shows the percentage).
;   Maximize shortcut (off by default) maximizes / restores the active window.
;
; One master switch "Alt functions" (settings window, tray menu and the Hotkeys window - it is
; the same switch everywhere) turns all of them on or off. The single shortcuts are configured in
; the Hotkeys window (on/off, other keys). They act on
; every window, not only on the configured programs. Windows of configured programs keep
; their aspect ratio while resizing / snapping (snapped windows fit into the free area).
;
; Not touched (the keys then work as usual): the desktop, the taskbar and other shell
; windows, menus, fullscreen windows, our own windows and every program in the exception
; list (Hotkeys window -> Exceptions).
;==============================================================================

global AltDragState := {Active: false}
global AltSnapState := {Running: false, Pending: 0}
global AltTransState := {Delta: 0, Armed: false, Hwnd: 0, Pct: Map(), Added: Map()}
global AltOsd := 0
global AltOsdText := 0
global AltWheelState := {Delta: 0, Armed: false, Hwnd: 0}
global AltExGui := 0
global AltExState := 0

; Windows that must never be moved (shell, menus, tooltips ...)
global AltDragSkipClasses := Map(
    "Progman", 1, "WorkerW", 1, "#32769", 1,
    "Shell_TrayWnd", 1, "Shell_SecondaryTrayWnd", 1,
    "NotifyIconOverflowWindow", 1, "TopLevelWindowForOverflowXamlIsland", 1,
    "#32768", 1, "tooltips_class32", 1,
    "Windows.UI.Core.CoreWindow", 1, "XamlExplorerHostIslandWindow", 1,
    "MultitaskingViewFrame", 1, "ForegroundStaging", 1,
    "TaskListThumbnailWnd", 1, "TaskListOverlayWnd", 1
)


;==============================================================================
; Which windows may be handled
;==============================================================================

; Is the program of this window in the exception list?
AltExcluded(hwnd)
{
    global Cfg

    name := ""

    try
        name := WinGetProcessName("ahk_id " hwnd)

    return (name != "" && Cfg.AltExclude.Has(name))
}

; Checks a top-level window. needResize: it must have a sizing border; allowMax: a maximized
; window is fine (it is restored first).
AltWindowOk(root, needResize := false, allowMax := false, useAltEx := true)
{
    global AltDragSkipClasses

    if !root
        return false

    try
    {
        cls := WinGetClass("ahk_id " root)
        pid := WinGetPID("ahk_id " root)
        style := WinGetStyle("ahk_id " root)
        mm := WinGetMinMax("ahk_id " root)
    }
    catch
        return false

    if (pid = ProcessExist())                   ; our own windows (settings, toasts, crop overlays)
        return false

    if AltDragSkipClasses.Has(cls)
        return false

    if (!(style & 0x10000000) || (style & 0x08000000))     ; not visible / disabled (blocked by a dialog)
        return false

    if (mm = -1 || (mm = 1 && !allowMax))       ; minimized / maximized
        return false

    if (needResize && !(style & 0x40000))       ; WS_THICKFRAME: fixed-size windows cannot be resized
        return false

    if IsFullscreen(root)
        return false

    if (useAltEx && AltExcluded(root))
        return false

    return true
}

; The top-level window under the mouse if it may be handled, otherwise 0
AltDragTarget(needResize := false)
{
    MouseGetPos(, , &under)

    if !under
        return 0

    root := DllCall("GetAncestor", "Ptr", under, "UInt", 2, "Ptr")      ; GA_ROOT

    return AltWindowOk(root, needResize) ? root : 0
}

; The active window if it may be snapped, otherwise 0
AltSnapTarget()
{
    hwnd := WinExist("A")

    return AltWindowOk(hwnd, true, true) ? hwnd : 0
}

; Conditions of the shortcuts. When they are false the keys / mouse buttons are passed on
; unchanged to the program under the mouse.
AltDragHotIf(*)
{
    global Cfg, AltDragState

    if (Cfg.Selecting || AltDragState.Active)
        return false

    return AltDragTarget() != 0
}

AltWheelHotIf(*)
{
    global Cfg, AltDragState

    if (Cfg.Selecting || AltDragState.Active)
        return false

    return AltDragTarget(true) != 0
}

AltSnapHotIf(*)
{
    global Cfg

    if Cfg.Selecting
        return false

    return AltSnapTarget() != 0
}


;==============================================================================
; Move: Alt + drag
;==============================================================================

AltDragRun(*)
{
    AltDragStart(false)
}

; The same with the opposite "bring to front" behavior (the shortcut has an extra key, e.g. Shift)
AltDragRunInvert(*)
{
    AltDragStart(true)
}

; The modifier keys that the "inverted" shortcut has in addition to the normal Alt + drag
AltDragExtraMods()
{
    global Cfg

    a := HotkeyMods(Cfg.Hotkeys["altdragalt"].Key)
    b := HotkeyMods(Cfg.Hotkeys["altdrag"].Key)
    extra := ""

    Loop Parse a
    {
        if !InStr(b, A_LoopField)
            extra .= A_LoopField
    }

    return extra
}

; Are all of these modifiers held down right now? (^ Ctrl, ! Alt, + Shift, # Win)
ModsHeld(mods)
{
    if (mods = "")
        return false

    Loop Parse mods
    {
        held := (A_LoopField = "^") ? GetKeyState("Ctrl", "P")
            : (A_LoopField = "!") ? GetKeyState("Alt", "P")
            : (A_LoopField = "+") ? GetKeyState("Shift", "P")
            : (GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))

        if !held
            return false
    }

    return true
}

AltDragStart(invert)
{
    global AltDragState, Engine, Cfg

    if AltDragState.Active
        return

    root := AltDragTarget()

    if !root
        return

    AltDragState.Active := true

    try
    {
        ; A key press while Alt is held stops Windows from opening the window's menu bar
        ; when Alt is released after the drag
        Send("{Blind}{vkE8}")

        ; bring the window to the front (switch "bring to front" in the Hotkeys window); without it
        ; a window that lies partly behind another one can be moved without being raised
        raise := Cfg.AltDragRaise ? true : false

        if invert
            raise := !raise

        raised := false

        if raise
        {
            raised := true

            try
            {
                if !WinActive("ahk_id " root)
                    WinActivate("ahk_id " root)
            }
        }

        ; pressing the extra key of the "inverted" shortcut during the drag brings a window that was
        ; moved without raising it to the front
        extraMods := invert ? "" : AltDragExtraMods()

        ; a window docked with Alt + arrow keys (without keeping its ratio) is taken away: it gets back
        ; the size it had before and the ratio of its program
        if Engine.Snap.Has(root)
        {
            if SnapMatchesRect(root, WinRect(root))
                UnsnapWindow(root, ProgramOfWindow(root), true)
            else
                Engine.Snap.Delete(root)
        }

        rc := Buffer(16, 0)
        DllCall("GetWindowRect", "Ptr", root, "Ptr", rc)
        wx := NumGet(rc, 0, "Int")
        wy := NumGet(rc, 4, "Int")

        CursorPos(&sx, &sy)
        lastX := wx
        lastY := wy

        ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_ASYNCWINDOWPOS
        flags := 0x0001 | 0x0004 | 0x0010 | 0x0200 | 0x4000

        while GetKeyState("LButton", "P")
        {
            if !DllCall("IsWindow", "Ptr", root)
                break

            if (!raised && extraMods != "" && ModsHeld(extraMods))
            {
                raised := true

                try
                    WinActivate("ahk_id " root)
            }

            CursorPos(&cx, &cy)
            nx := wx + cx - sx
            ny := wy + cy - sy

            if (nx != lastX || ny != lastY)
            {
                DllCall("SetWindowPos", "Ptr", root, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", flags)
                lastX := nx
                lastY := ny
            }

            Sleep(8)
        }
    }
    finally
    {
        AltDragState.Active := false
    }
}


;==============================================================================
; Resize: Alt + mouse wheel
;==============================================================================

AltWheelUp(*)
{
    AltWheelNotch(1)
}

AltWheelDown(*)
{
    AltWheelNotch(-1)
}

; Notches are collected and applied together, so that fast scrolling is not lost
; while a (slow) window is still being resized.
AltWheelNotch(dir)
{
    global AltWheelState

    root := AltDragTarget(true)

    if !root
        return

    if (AltWheelState.Hwnd != root)
    {
        AltWheelState.Delta := 0
        AltWheelState.Hwnd := root
    }

    AltWheelState.Delta += dir

    if !AltWheelState.Armed
    {
        AltWheelState.Armed := true
        SetTimer(AltWheelApply, -10)
    }
}

AltWheelApply()
{
    global AltWheelState, Cfg

    AltWheelState.Armed := false
    delta := AltWheelState.Delta
    AltWheelState.Delta := 0
    hwnd := AltWheelState.Hwnd

    if (delta = 0 || !hwnd || !DllCall("IsWindow", "Ptr", hwnd))
        return

    try
        Send("{Blind}{vkE8}")                 ; no menu bar when Alt is released

    AltResizeWindow(hwnd, (1 + Cfg.AltWheelStep / 100) ** delta)
}

; Scales the window by factor (around its center or from its top left corner)
AltResizeWindow(hwnd, factor)
{
    global Engine, Cfg

    ; resizing a docked window by hand: the dock ends
    if Engine.Snap.Has(hwnd)
        Engine.Snap.Delete(hwnd)

    fr := FrameRect(hwnd)
    wr := WinRect(hwnd)

    if (!fr || !wr || IsHung(hwnd))
        return

    ; invisible border (shadow) around the visible frame
    dl := fr.X - wr.X
    dt := fr.Y - wr.Y
    dw := wr.W - fr.W
    dh := wr.H - fr.H

    mon := MonitorInfo(hwnd)
    mw := mon.R - mon.L
    mh := mon.B - mon.T

    ; Which point stays fixed: the global position of the Alt functions. A configured program (ratio
    ; lock active) uses its own position setting instead, unless the switch "global position also applies
    ; to programs" is on.
    prog := ProgramOfWindow(hwnd)
    active := (prog && RatioActive(hwnd, prog)) ? true : false
    pos := (active && !Cfg.AltWheelGlobalPos) ? EffectivePosition(prog) : Cfg.AltWheelAnchor

    ; What happens at the edge of the screen: STOP (the window cannot grow any more), OTHER (it grows
    ; to the other side) or BEYOND (it grows over the edge of the screen)
    edge := Cfg.AltWheelEdge
    f := factor

    if (edge = "STOP" && f > 1)
    {
        cx := fr.X + fr.W / 2
        cy := fr.Y + fr.H / 2

        if (pos = "TOPLEFT")
        {
            limW := (mon.R - fr.X) / fr.W
            limH := (mon.B - fr.Y) / fr.H
        }
        else
        {
            limW := 2 * Min(cx - mon.L, mon.R - cx) / fr.W
            limH := 2 * Min(cy - mon.T, mon.B - cy) / fr.H
        }

        f := Min(f, limW, limH)

        if (f <= 1.002)
            return                          ; at the edge already
    }

    maxW := (edge = "BEYOND") ? mw * 3 : mw
    maxH := (edge = "BEYOND") ? mh * 3 : mh

    nfw := Clamp(Round(fr.W * f), 160, maxW)
    nfh := Clamp(Round(fr.H * f), 120, maxH)

    ; keep the proportions when a limit was reached
    fx := nfw / fr.W
    fy := nfh / fr.H
    f2 := (f >= 1) ? Min(fx, fy) : Max(fx, fy)
    nfw := Round(fr.W * f2)
    nfh := Round(fr.H * f2)

    if (pos = "TOPLEFT")
    {
        nfx := fr.X
        nfy := fr.Y
    }
    else
    {
        nfx := Round(fr.X + fr.W / 2 - nfw / 2)
        nfy := Round(fr.Y + fr.H / 2 - nfh / 2)
    }

    ; STOP / OTHER: the window stays inside the work area (a growing window is pushed to the other side)
    if (edge != "BEYOND")
    {
        nfx := Clamp(nfx, mon.L, Max(mon.L, mon.R - nfw))
        nfy := Clamp(nfy, mon.T, Max(mon.T, mon.B - nfh))
    }

    ox := nfx - dl
    oy := nfy - dt
    ow := nfw + dw
    oh := nfh + dh

    if active
    {
        ; keeps the ratio of the content: the nearest ratio-correct size around the fixed point
        ApplyRatio(hwnd, prog, {Pos: pos, Driver: "W", AnchorRight: false, AnchorBottom: false
            , Ref: {W: ow, H: oh}, Force: true})
    }
    else
    {
        ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", ox, "Int", oy, "Int", ow, "Int", oh, "UInt", 0x0214)
    }

    ; the size chosen by the user is the new reference size for the automatic correction
    if Engine.Backoff.Has(hwnd)
        Engine.Backoff.Delete(hwnd)

    SetRef(hwnd)
}


;==============================================================================
; Snap: Alt + arrow keys
;==============================================================================

AltSnapUp(*)
{
    AltSnap("U")
}

AltSnapDown(*)
{
    AltSnap("D")
}

AltSnapLeft(*)
{
    AltSnap("L")
}

AltSnapRight(*)
{
    AltSnap("R")
}

; Corners with a key of their own (assigned in the Hotkeys window)
AltSnapTL(*)
{
    AltSnapCornerKey(-1, -1)
}

AltSnapTR(*)
{
    AltSnapCornerKey(1, -1)
}

AltSnapBL(*)
{
    AltSnapCornerKey(-1, 1)
}

AltSnapBR(*)
{
    AltSnapCornerKey(1, 1)
}

AltSnapCornerKey(h, v)
{
    hwnd := AltSnapTarget()

    if !hwnd
        return

    try
        Send("{Blind}{vkE8}")                 ; no menu bar when Alt is released

    AltSnapPlace(hwnd, h, v)
}

; Is the key of a snap shortcut (id) held right now?
AltSnapHeld(id)
{
    global Cfg

    hk := Cfg.Hotkeys[id]

    if !hk.On
        return false

    key := HotkeyBaseKey(hk.Key)

    return (key != "" && GetKeyState(key, "P"))
}

; Shortcut id of a direction: "U" "D" "L" "R"
AltSnapId(dir)
{
    return (dir = "U") ? "snapup" : (dir = "D") ? "snapdown" : (dir = "L") ? "snapleft" : "snapright"
}

; Id of the corner made of a vertical (U / D) and a horizontal (L / R) direction
AltSnapCorner(v, h)
{
    return (v = "U" ? "snapt" : "snapb") (h = "L" ? "l" : "r")
}

; The two directions that can be combined with dir to a corner
AltSnapPerpendicular(dir)
{
    return (dir = "U" || dir = "D") ? ["L", "R"] : ["U", "D"]
}

; Is the corner of dir + other switched on?
AltSnapCornerOn(dir, other)
{
    global Cfg

    v := (dir = "U" || dir = "D") ? dir : other
    h := (dir = "L" || dir = "R") ? dir : other

    return Cfg.Hotkeys[AltSnapCorner(v, h)].On ? true : false
}

; The direction (perpendicular to dir) whose key is held at the same time, "" if none
AltSnapOther(dir)
{
    for d in AltSnapPerpendicular(dir)
    {
        if AltSnapHeld(AltSnapId(d))
            return d
    }

    return ""
}

; Could a second arrow key turn dir into a corner at all?
AltSnapCornerPossible(dir)
{
    global Cfg

    for d in AltSnapPerpendicular(dir)
    {
        if (Cfg.Hotkeys[AltSnapId(d)].On && AltSnapCornerOn(dir, d))
            return true
    }

    return false
}

AltSnap(dir)
{
    hwnd := AltSnapTarget()

    if !hwnd
        return

    other := AltSnapOther(dir)

    ; The two arrow keys are rarely pressed at exactly the same moment: give the second one a
    ; short moment, so the window does not first jump into a half
    if (other = "" && AltSnapCornerPossible(dir))
    {
        t0 := A_TickCount

        while (other = "" && A_TickCount - t0 < 90)
        {
            Sleep(10)
            other := AltSnapOther(dir)
        }
    }

    h := 0
    v := 0

    if (other != "" && AltSnapCornerOn(dir, other))
    {
        ; corner
        vertical := (dir = "U" || dir = "D") ? dir : other
        horizontal := (dir = "L" || dir = "R") ? dir : other
        v := (vertical = "U") ? -1 : 1
        h := (horizontal = "L") ? -1 : 1
    }
    else
    {
        ; half
        switch dir
        {
            case "U":
                v := -1
            case "D":
                v := 1
            case "L":
                h := -1
            case "R":
                h := 1
        }
    }

    try
        Send("{Blind}{vkE8}")                 ; no menu bar when Alt is released

    AltSnapPlace(hwnd, h, v)
}

; h: -1 left half, 1 right half, 0 full width.  v: -1 upper half, 1 lower half, 0 full height.
; (h and v both set = corner)
; The two arrow keys of a corner start two shortcut threads. Only one placement may run at a time:
; a second request is remembered and executed afterwards (otherwise the size "before docking" of
; the second one would be the already docked size).
AltSnapPlace(hwnd, h, v)
{
    global AltSnapState

    if AltSnapState.Running
    {
        AltSnapState.Pending := {Hwnd: hwnd, H: h, V: v}
        return
    }

    AltSnapState.Running := true

    try
    {
        AltSnapPlaceNow(hwnd, h, v)

        while IsObject(AltSnapState.Pending)
        {
            p := AltSnapState.Pending
            AltSnapState.Pending := 0
            AltSnapPlaceNow(p.Hwnd, p.H, p.V)
        }
    }
    finally
    {
        AltSnapState.Running := false

        ; A second request can be queued in the gap between the last while-iteration
        ; and this finally: process it instead of discarding it, otherwise the corner
        ; adjustment would be lost. The re-entry sees Running = false and runs directly.
        if IsObject(AltSnapState.Pending)
        {
            p := AltSnapState.Pending
            AltSnapState.Pending := 0
            AltSnapPlace(p.Hwnd, p.H, p.V)
        }
    }
}

AltSnapPlaceNow(hwnd, h, v)
{
    global Engine, Cfg

    if IsHung(hwnd)
        return

    ; a maximized window is restored first (like Win + arrow keys)
    try
    {
        if (WinGetMinMax("ahk_id " hwnd) = 1)
        {
            WinRestore("ahk_id " hwnd)
            Sleep(40)
        }
    }

    wr := WinRect(hwnd)
    area := SnapAreaOf(hwnd, h, v)

    if (!wr || !area)
        return

    ; the visible frame fills the area; the invisible border (shadow) lies outside of it
    ox := area.X
    oy := area.Y
    ow := area.W
    oh := area.H

    prog := ProgramOfWindow(hwnd)
    active := (prog && RatioActive(hwnd, prog)) ? true : false

    ; a remembered dock that does not match the window any more (it was changed meanwhile) is forgotten
    if (Engine.Snap.Has(hwnd) && !SnapMatchesRect(hwnd, wr))
        Engine.Snap.Delete(hwnd)

    ; the size before docking (a window that is already docked keeps the original one)
    pre := Engine.Snap.Has(hwnd) ? {W: Engine.Snap[hwnd].PreW, H: Engine.Snap[hwnd].PreH} : {W: wr.W, H: wr.H}

    if (!active || !Cfg.AltSnapKeepRatio)
    {
        ; (A window without aspect ratio is docked the same way and remembered, so it gets its old size back.)
        ; The window fills the area exactly and ignores its ratio. The ratio lock waits until the window
        ; is moved or resized again; then the ratio is corrected and the window gets back (close to) the
        ; size it had before docking.
        if Engine.Snap.Has(hwnd)
            Engine.Snap.Delete(hwnd)

        ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", ox, "Int", oy, "Int", ow, "Int", oh, "UInt", 0x0214)

        ; what the window really became (a program may refuse a size or settle a moment later)
        r := WinRect(hwnd)

        Loop 6
        {
            Sleep(30)
            n := WinRect(hwnd)

            if !n
                break

            same := (r && n.X = r.X && n.Y = r.Y && n.W = r.W && n.H = r.H)
            r := n

            if same
                break
        }

        if r
        {
            Engine.Snap[hwnd] := {X: r.X, Y: r.Y, W: r.W, H: r.H, PreW: pre.W, PreH: pre.H, T: A_TickCount}
            Engine.Ref[hwnd] := {W: pre.W, H: pre.H}
        }
    }
    else
    {
        if Engine.Snap.Has(hwnd)
            Engine.Snap.Delete(hwnd)

        ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", ox, "Int", oy, "Int", ow, "Int", oh, "UInt", 0x0214)

        ; configured program: keep the ratio; the window fills as much of the area as possible and sits
        ; at the side / corner it was docked to
        if active
        {
            ApplyRatio(hwnd, prog, {Pos: "TOPLEFT", Driver: "W", AnchorRight: false, AnchorBottom: false
                , Fit: {X: ox, Y: oy, W: ow, H: oh, AX: h, AY: v}, Force: true})
        }

        SetRef(hwnd)
    }

    if Engine.Backoff.Has(hwnd)
        Engine.Backoff.Delete(hwnd)
}


;==============================================================================
; Transparency: Ctrl + Alt + mouse wheel
;==============================================================================

AltTransUp(*)
{
    AltTransNotch(1)
}

AltTransDown(*)
{
    AltTransNotch(-1)
}

AltTransNotch(dir)
{
    global AltTransState

    root := AltDragTarget()

    if !root
        return

    if (AltTransState.Hwnd != root)
    {
        AltTransState.Delta := 0
        AltTransState.Hwnd := root
    }

    AltTransState.Delta += dir

    if !AltTransState.Armed
    {
        AltTransState.Armed := true
        SetTimer(AltTransApply, -10)
    }
}

AltTransApply()
{
    global AltTransState, Cfg

    AltTransState.Armed := false
    delta := AltTransState.Delta
    AltTransState.Delta := 0
    hwnd := AltTransState.Hwnd

    if (delta = 0 || !hwnd || !DllCall("IsWindow", "Ptr", hwnd))
        return

    try
        Send("{Blind}{vkE8}")                 ; no menu bar when Alt is released

    pct := Clamp(AltTransGet(hwnd) + delta * Cfg.AltTransStep, 5, 100)
    AltTransSet(hwnd, pct)
    ShowOsd(Format("{:02}%", pct), hwnd)
}

; Current opacity of a window in percent
AltTransGet(hwnd)
{
    global AltTransState

    if AltTransState.Pct.Has(hwnd)
        return AltTransState.Pct[hwnd]

    try
        ex := WinGetExStyle("ahk_id " hwnd)
    catch
        return 100

    if (ex & 0x80000)
    {
        alpha := 255
        flags := 0

        if (DllCall("GetLayeredWindowAttributes", "Ptr", hwnd, "Ptr", 0, "UChar*", &alpha, "UInt*", &flags) && (flags & 2))
            return Round(alpha * 100 / 255)
    }

    return 100
}

; Sets the opacity (5 - 100 %). 100 % takes the layered style away again if we added it.
AltTransSet(hwnd, pct)
{
    global AltTransState

    try
        ex := WinGetExStyle("ahk_id " hwnd)
    catch
        return

    if (pct >= 100)
    {
        DllCall("SetLayeredWindowAttributes", "Ptr", hwnd, "UInt", 0, "UChar", 255, "UInt", 2)

        if AltTransState.Added.Has(hwnd)
        {
            try
                WinSetExStyle("-0x80000", "ahk_id " hwnd)

            AltTransState.Added.Delete(hwnd)
        }

        if AltTransState.Pct.Has(hwnd)
            AltTransState.Pct.Delete(hwnd)

        return
    }

    if !(ex & 0x80000)
    {
        try
            WinSetExStyle("+0x80000", "ahk_id " hwnd)

        AltTransState.Added[hwnd] := true
    }

    DllCall("SetLayeredWindowAttributes", "Ptr", hwnd, "UInt", 0, "UChar", Round(pct * 255 / 100), "UInt", 2)
    AltTransState.Pct[hwnd] := pct
}

; At exit: windows that were made transparent get their normal opacity back
AltTransRestoreAll()
{
    global AltTransState

    for hwnd, pct in AltTransState.Pct.Clone()
    {
        if DllCall("IsWindow", "Ptr", hwnd)
            AltTransSet(hwnd, 100)
    }
}

; Small display with a text (percentage) in the middle of the window, for a moment
ShowOsd(text, hwnd := 0)
{
    global AltOsd, AltOsdText

    w := UI.S(170)
    h := UI.S(68)

    if !IsObject(AltOsd)
    {
        UI.Init()

        ; no activation, clicks go through (WS_EX_NOACTIVATE | WS_EX_LAYERED | WS_EX_TRANSPARENT)
        g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08080020 -DPIScale")
        g.BackColor := UI.Hex(UI.CARD)
        g.MarginX := 0
        g.MarginY := 0
        AltOsdText := g.AddText("Center +0x200 x0 y0 w" w " h" h " c" UI.Hex(UI.TEXT), "")
        AltOsdText.SetFont("s24 bold", "Segoe UI")
        AltOsd := g
    }

    AltOsdText.Value := text

    ; centered on the window (or on the mouse)
    fr := hwnd ? FrameRect(hwnd) : 0

    if fr
    {
        x := fr.X + fr.W // 2 - w // 2
        y := fr.Y + fr.H // 2 - h // 2
    }
    else
    {
        CursorPos(&mx, &my)
        x := mx - w // 2
        y := my - h // 2
    }

    wa := WorkAreaAtPoint(x + w // 2, y + h // 2)
    x := Clamp(x, wa.L, Max(wa.L, wa.R - w))
    y := Clamp(y, wa.T, Max(wa.T, wa.B - h))

    AltOsd.Show("NA x" x " y" y " w" w " h" h)

    try
    {
        WinSetTransparent(235, "ahk_id " AltOsd.Hwnd)
        WinSetRegion("0-0 w" w " h" h " R" UI.S(18) "-" UI.S(18), "ahk_id " AltOsd.Hwnd)
    }

    SetTimer(HideOsd, -900)
}

HideOsd()
{
    global AltOsd

    if IsObject(AltOsd)
    {
        try
            AltOsd.Hide()
    }
}


;==============================================================================
; Maximize / restore the active window (shortcut, off by default)
;==============================================================================

AltMaxToggle(*)
{
    hwnd := AltSnapTarget()

    if !hwnd
        return

    try
    {
        if (WinGetMinMax("ahk_id " hwnd) = 1)
            WinRestore("ahk_id " hwnd)
        else
            WinMaximize("ahk_id " hwnd)
    }
}


;==============================================================================
; Master switch "Alt functions" (settings window, tray menu, Hotkeys window: one switch)
;==============================================================================

IsAltOn()
{
    global Cfg

    return Cfg.AltFunctions ? true : false
}

SetAltFunctions(on)
{
    global Cfg

    on := on ? true : false

    if (on = IsAltOn())
        return

    Cfg.AltFunctions := on
    QueueSave()
    RegisterHotkeys()
    AltFunctionsSync()
}

ToggleAltFunctions(*)
{
    SetAltFunctions(!IsAltOn())
}

; Shows the state of the master switch everywhere (tray menu, settings window, Hotkeys window,
; where the Alt area is grayed out while the switch is off)
AltFunctionsSync()
{
    global SUI

    BuildTray()

    if IsObject(SUI)
    {
        try
            SUI.AltFuncTgl.Set(IsAltOn())
    }

    HotkeyApplyAltState()
}


;==============================================================================
; Exceptions: programs for which the Alt functions are off
;==============================================================================

; Hotkey: click a window -> switch the exception of its program on/off
HotAltExclude(*)
{
    PickWindow(AltExcludeToggleFromWindow, "PickAltExclude")
}

AltExcludeToggleFromWindow(hwnd)
{
    global Cfg

    if IsOwnWindow(hwnd)
    {
        ShowStatus(Tx("NoWindowSelected"))
        return
    }

    name := ""

    try
        name := WinGetProcessName("ahk_id " hwnd)

    if (name = "")
    {
        ShowStatus(Tx("ProgramNotDetected"))
        return
    }

    if Cfg.AltExclude.Has(name)
    {
        Cfg.AltExclude.Delete(name)
        ShowStatus(Tx("ST_AltOn", DisplayProgramName(name)))
    }
    else
    {
        ; the value is the path of the program (for its icon in the list)
        path := ""

        try
            path := WinGetProcessPath("ahk_id " hwnd)

        Cfg.AltExclude[name] := path
        ShowStatus(Tx("ST_AltOff", DisplayProgramName(name)))
    }

    QueueSave()
    AltExRefresh()
}

; Hotkey: click a window -> exception of the global aspect ratio lock for its program on/off
HotGlobalExclude(*)
{
    PickWindow(GlobalExcludeToggleFromWindow, "PickGlobalExclude")
}

GlobalExcludeToggleFromWindow(hwnd)
{
    global Cfg

    if IsOwnWindow(hwnd)
    {
        ShowStatus(Tx("NoWindowSelected"))
        return
    }

    name := ""

    try
        name := WinGetProcessName("ahk_id " hwnd)

    if (name = "")
    {
        ShowStatus(Tx("ProgramNotDetected"))
        return
    }

    if Cfg.GlobalExclude.Has(name)
    {
        Cfg.GlobalExclude.Delete(name)
        ShowStatus(Tx("ST_GlobalOn", DisplayProgramName(name)))
    }
    else
    {
        path := ""

        try
            path := WinGetProcessPath("ahk_id " hwnd)

        Cfg.GlobalExclude[name] := path
        ShowStatus(Tx("ST_GlobalOff", DisplayProgramName(name)))
    }

    QueueSave()
    RescanAll()
    GlobalExRefresh()
}

OpenAltExceptions(*)
{
    global AltExGui, AltExState

    if IsObject(AltExGui)
    {
        try
        {
            AltExGui.Show()
            return
        }
        catch
            AltExGui := 0
    }

    UI.Init()

    g := Gui("+AlwaysOnTop -DPIScale", Tx("AltEx_Title"))
    g.BackColor := UI.Hex(UI.BG)
    g.MarginX := 0
    g.MarginY := 0
    g.SetFont("s10 c" UI.Hex(UI.TEXT), "Segoe UI")
    g.OnEvent("Close", CloseAltExceptions)
    g.OnEvent("Escape", CloseAltExceptions)
    AltExGui := g
    UI.DarkTitleBar(g.Hwnd, UI.Mode = "DARK")
    ApplyWindowIcon(g.Hwnd)

    UI.MakeCard(g, 20, 20, 420, 450, Tx("AltEx_Title"), DrawAltExCard)

    st := {}
    st.List := UIList(g, 30, 62, 400, 288, (*) => 0)
    st.AddBtn := UIButton(g, 30, 410, 196, 36, "+  " Tx("UI_Add"), (*) => PickWindow(AltExcludeToggleFromWindow, "PickAltExclude"), "accent")
    st.RemoveBtn := UIButton(g, 234, 410, 196, 36, Tx("UI_Remove"), AltExRemove, "danger")
    AltExState := st

    g.Show("Center w" UI.S(460) " h" UI.S(490))
    AltExRefresh()
}

DrawAltExCard(cv)
{
    cv.Text(Tx("AltEx_Hint"), 20, 338, 380, 48, UI.MUTED, 11.5, false, 0, true)
}

; Path of the program file: from a configured program or a running window of that program
AltExFindPath(name)
{
    global Programs

    if (Programs.Has(name) && Programs[name].Path != "" && FileExist(Programs[name].Path))
        return Programs[name].Path

    for hwnd in WinGetList()
    {
        try
        {
            if (WinGetProcessName("ahk_id " hwnd) = name)
            {
                path := WinGetProcessPath("ahk_id " hwnd)

                if (path != "")
                    return path
            }
        }
    }

    return ""
}

; Shows the exception list again
AltExRefresh()
{
    global AltExState, Cfg

    if !IsObject(AltExState)
        return

    items := []
    changed := false

    for name, path in Cfg.AltExclude.Clone()
    {
        ; where the program is: stored path, else the path of a configured program, else of a running one
        if (Type(path) != "String" || path = "" || !FileExist(path))
        {
            found := AltExFindPath(name)

            if (found != "" && found != path)
            {
                Cfg.AltExclude[name] := found
                path := found
                changed := true
            }
        }

        items.Push({Name: name, Text: DisplayProgramName(name), Path: (Type(path) = "String" && FileExist(path)) ? path : "", Active: true})
    }

    if changed
        QueueSave()

    AltExState.List.SetItems(items, 0)
}

AltExRemove(*)
{
    global AltExState, Cfg

    if !IsObject(AltExState)
        return

    idx := AltExState.List.Selected

    if (idx < 1 || idx > AltExState.List.Items.Length)
        return

    Cfg.AltExclude.Delete(AltExState.List.Items[idx].Name)
    QueueSave()
    AltExRefresh()
}

CloseAltExceptions(*)
{
    global AltExGui, AltExState

    g := AltExGui
    st := AltExState
    AltExGui := 0
    AltExState := 0

    if IsObject(st)
        st.List.Free()

    if IsObject(g)
    {
        try
            g.Destroy()
    }
}
