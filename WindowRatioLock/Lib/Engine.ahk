#Requires AutoHotkey v2.0

;==============================================================================
; Engine - applying the aspect ratio
;
; Principle: content size (viewport) + constant "chrome" (frame, toolbars)
; = window size. The window is set so that the content has the target
; ratio; afterwards it is re-measured and corrected up to 4 times
; (minimum sizes, sluggish layouts).
;==============================================================================

global Engine := {
    Busy: false,
    Drag: Map(),         ; hwnd -> window rectangle when the drag started
    Checked: Map(),      ; hwnd -> true (window was handled on startup/appearance)
    Own: 0,              ; state of the live adjustment (own drag loop)
    DragPos: Map(),      ; hwnd -> position mode (CENTER/TOPLEFT) that was in effect when the drag started
    Known: Map(),        ; hwnd -> Program, for all open windows of configured programs
    Pending: Map(),      ; hwnd -> true, windows whose layout changed and must be re-checked
    ReapplyLog: Map(),   ; hwnd -> tick counts of recent automatic re-applications (flap protection)
    LastForeground: 0    ; last foreground window that is not one of ours
}

global Hooks := {Move: 0, Show: 0, Fore: 0, Callback: 0}


; Position mode that applies right now: the program's setting, or - while the "hold to invert"
; hotkey is held - the opposite one.
EffectivePosition(prog)
{
    global Cfg

    if Cfg.PosOverride
        return (prog.Position = "CENTER") ? "TOPLEFT" : "CENTER"

    return prog.Position
}


RatioOk(w, h, prog)
{
    if (h <= 0)
        return true

    ; at most 1 pixel deviation in height ...
    if (Abs(w * prog.RatioH - h * prog.RatioW) <= prog.RatioW)
        return true

    ; ... or deviation within the configured tolerance
    return (Abs(w / h - prog.RatioW / prog.RatioH) <= prog.Tolerance / 100)
}

; Minimum / maximum window size the target program allows (WM_GETMINMAXINFO).
; Knowing them up front means we never ask for a size the window will refuse -
; a refused size used to push a centered window sideways ("jumping").
; A value of 0 means "no limit known".
TrackLimits(hwnd)
{
    mmi := Buffer(40, 0)
    NumPut("Int", 32767, "Int", 32767, mmi, 32)        ; ptMaxTrackSize: start with "huge"
    result := 0

    ok := DllCall("SendMessageTimeoutW", "Ptr", hwnd, "UInt", 0x24, "Ptr", 0, "Ptr", mmi.Ptr
        , "UInt", 2, "UInt", 150, "Ptr*", &result, "Ptr")

    if !ok
        return {MinW: 0, MinH: 0, MaxW: 0, MaxH: 0}

    maxW := NumGet(mmi, 32, "Int")
    maxH := NumGet(mmi, 36, "Int")

    return {
        MinW: Max(0, NumGet(mmi, 24, "Int")),
        MinH: Max(0, NumGet(mmi, 28, "Int")),
        MaxW: (maxW > 0 && maxW < 30000) ? maxW : 0,
        MaxH: (maxH > 0 && maxH < 30000) ? maxH : 0
    }
}

; Smallest / largest allowed content width for a ratio, given the window limits and the chrome
; Returns {Lo, Hi}
ContentWidthLimits(lim, chromeW, chromeH, rw, rh)
{
    lo := Max(1, lim.MinW - chromeW, (lim.MinH - chromeH) * rw / rh)
    hi := 1000000

    if (lim.MaxW > 0)
        hi := Min(hi, lim.MaxW - chromeW)

    if (lim.MaxH > 0)
        hi := Min(hi, (lim.MaxH - chromeH) * rw / rh)

    return {Lo: lo, Hi: Max(lo, hi)}
}

; start (optional): {Driver: "W"|"H", AnchorRight, AnchorBottom}
ApplyRatio(hwnd, prog, start := 0, allowVerify := true)
{
    global Engine, Cfg

    if (Engine.Busy || Cfg.Paused || Cfg.Selecting || !prog.Enabled)
        return false

    if !WindowEligible(hwnd, prog)
        return false

    Engine.Busy := true
    changed := false

    try
    {
        driver := IsObject(start) ? start.Driver : "W"
        posMode := (IsObject(start) && start.HasOwnProp("Pos")) ? start.Pos : EffectivePosition(prog)
        rw := prog.RatioW
        rh := prog.RatioH

        ; Centered mode: remember the center ONCE. Re-measuring it after every attempt let the
        ; window drift when the program enforced a minimum size.
        win0 := WinRect(hwnd)
        cx0 := win0 ? win0.X + win0.W / 2 : 0
        cy0 := win0 ? win0.Y + win0.H / 2 : 0
        lim := TrackLimits(hwnd)

        Loop 4
        {
            vp := Viewport.Get(hwnd, prog)
            win := WinRect(hwnd)

            if (!vp || !win || vp.W < 20 || vp.H < 20)
                break

            if RatioOk(vp.W, vp.H, prog)
                break

            ; constant share between window and content
            chromeW := win.W - vp.W
            chromeH := win.H - vp.H

            if (driver = "W")
            {
                nw := vp.W
                nh := Round(nw * rh / rw)
            }
            else
            {
                nh := vp.H
                nw := Round(nh * rw / rh)
            }

            ; not larger than the monitor work area
            mon := MonitorInfo(hwnd)
            availW := (mon.R - mon.L) - chromeW
            availH := (mon.B - mon.T) - chromeH

            if (nw > availW)
            {
                nw := availW
                nh := Round(nw * rh / rw)
            }

            if (nh > availH)
            {
                nh := availH
                nw := Round(nh * rw / rh)
            }

            ; respect the minimum / maximum size of the program (keeps the requested size reachable)
            cl := ContentWidthLimits(lim, chromeW, chromeH, rw, rh)

            if (nw < cl.Lo || nw > cl.Hi)
            {
                nw := Round(Clamp(nw, cl.Lo, cl.Hi))
                nh := Round(nw * rh / rw)
            }

            newW := nw + chromeW
            newH := nh + chromeH

            ; Position: keep the center or the edge that was not dragged
            x := win.X
            y := win.Y

            if (posMode = "CENTER")
            {
                x := Round(cx0 - newW / 2)
                y := Round(cy0 - newH / 2)
            }
            else if IsObject(start)
            {
                if start.AnchorRight
                    x := win.X + win.W - newW

                if start.AnchorBottom
                    y := win.Y + win.H - newH
            }

            ; keep inside the work area; ~10 px tolerance for the invisible window shadow (Win10/11)
            x := Max(mon.L - 10, Min(x, mon.R - newW + 10))
            y := Max(mon.T, Min(y, mon.B - newH + 10))

            if (newW = win.W && newH = win.H && x = win.X && y = win.Y)
                break

            DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0
                , "Int", x, "Int", y, "Int", newW, "Int", newH
                , "UInt", 0x0014)       ; SWP_NOZORDER | SWP_NOACTIVATE

            changed := true
            Sleep(45)

            ; Did the window still end up with a different size than requested?
            real := WinRect(hwnd)

            if real
            {
                if (real.W != newW)
                    driver := "W"
                else if (real.H != newH)
                    driver := "H"

                ; Centered mode: re-center around the remembered center using the ACTUAL size
                if (posMode = "CENTER" && (real.W != newW || real.H != newH))
                {
                    rx := Max(mon.L - 10, Min(Round(cx0 - real.W / 2), mon.R - real.W + 10))
                    ry := Max(mon.T, Min(Round(cy0 - real.H / 2), mon.B - real.H + 10))

                    if (rx != real.X || ry != real.Y)
                    {
                        ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE
                        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0
                            , "Int", rx, "Int", ry, "Int", 0, "Int", 0, "UInt", 0x0015)
                    }
                }
            }
        }
    }
    finally
    {
        Engine.Busy := false
    }

    if (changed && allowVerify)
        SetTimer(VerifyRatio.Bind(hwnd, prog), -400)

    return changed
}

VerifyRatio(hwnd, prog)
{
    if DllCall("IsWindow", "Ptr", hwnd)
        ApplyRatio(hwnd, prog, 0, false)
}

; End of dragging: determine which side the user changed
HandleMoveSizeEnd(hwnd, prog)
{
    global Engine

    if !Engine.Drag.Has(hwnd)
        return

    s := Engine.Drag[hwnd]
    Engine.Drag.Delete(hwnd)

    pos := Engine.DragPos.Has(hwnd) ? Engine.DragPos[hwnd] : EffectivePosition(prog)

    if Engine.DragPos.Has(hwnd)
        Engine.DragPos.Delete(hwnd)

    if (!DllCall("IsWindow", "Ptr", hwnd) || !IsObject(s))
        return

    e := WinRect(hwnd)

    if (!e || (e.W = s.W && e.H = s.H))
        return

    dW := Abs(e.W - s.W)
    dH := Abs(e.H - s.H)

    start := {
        Pos: pos,
        Driver: (dW >= dH) ? "W" : "H",
        AnchorRight: (Abs((e.X + e.W) - (s.X + s.W)) <= 2 && Abs(e.X - s.X) > 2),
        AnchorBottom: (Abs((e.Y + e.H) - (s.Y + s.H)) <= 2 && Abs(e.Y - s.Y) > 2)
    }

    ApplyRatio(hwnd, prog, start)
}

; On startup / when new windows appear: adjust configured windows once
ScanWindows(force := false)
{
    global Programs, Engine, Cfg

    ; An adjustment is running (Sleep allows timers), try again later
    if Engine.Busy
    {
        SetTimer(ScanWindows.Bind(force), -300)
        return
    }

    if (Cfg.Paused || Cfg.Selecting)
        return

    seen := Map()
    known := Map()

    for hwnd in WinGetList()
    {
        if !IsMainWindow(hwnd)
            continue

        seen[hwnd] := true

        try
            name := WinGetProcessName("ahk_id " hwnd)
        catch
            continue

        if !Programs.Has(name)
            continue

        prog := Programs[name]
        known[hwnd] := prog           ; watched for layout / size changes (see ReapplyTick)

        if Engine.Checked.Has(hwnd)
            continue

        if !prog.Enabled
        {
            Engine.Checked[hwnd] := true
            continue
        }

        if !WindowEligible(hwnd, prog)
            continue      ; try again later (e.g. when no longer maximized)

        if (force || prog.ApplyOnStart)
            ApplyRatio(hwnd, prog)

        Engine.Checked[hwnd] := true
    }

    Engine.Known := known

    ; Remove entries of closed windows
    dead := []

    for h in Engine.Checked
    {
        if !seen.Has(h)
            dead.Push(h)
    }

    for h in dead
        Engine.Checked.Delete(h)

    dead := []

    for h in Engine.Drag
    {
        if !DllCall("IsWindow", "Ptr", h)
            dead.Push(h)
    }

    for h in dead
        Engine.Drag.Delete(h)

    Viewport.Prune()
}

;==============================================================================
; Live adjustment while dragging
;
; The target program's sizing loop resets the window size on every mouse move
; from the mouse position. Correcting that size at the same time would make
; two writers fight each other (jumping/flicker). So there is only ONE writer:
; When a resize starts at an edge or corner, the target program's loop
; is ended via WM_CANCELMODE; afterwards this function computes the
; window size from the mouse position alone (with a fixed aspect ratio) and sets it
; once per iteration. For corners the larger of both sides counts (continuous, no
; jumping). Esc cancels and restores the original size. If a
; program does not react to WM_CANCELMODE, normal dragging with correction after
; release remains. Can be disabled per program.
;==============================================================================

SendMsgTimeout(hwnd, msg, wParam := 0, lParam := 0)
{
    result := 0

    ok := DllCall("SendMessageTimeoutW", "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam
        , "UInt", 2, "UInt", 150, "Ptr*", &result, "Ptr")     ; SMTO_ABORTIFHUNG, 150 ms

    return ok ? result : -1
}

; Returns the WM_NCHITTEST value at a screen point (10-17 = edges/corners)
HitTestAt(hwnd, x, y)
{
    return SendMsgTimeout(hwnd, 0x84, 0, (x & 0xFFFF) | ((y & 0xFFFF) << 16))
}

StopLive()
{
    global Engine

    Engine.Own := 0
}

LiveDragStart(hwnd, prog, s)
{
    global Engine, Cfg

    if (Engine.Own || Engine.Busy || Cfg.Paused || !prog.Enabled || !WindowEligible(hwnd, prog))
        return

    CursorPos(&sx, &sy)
    hit := HitTestAt(hwnd, sx, sy)

    ; only resizing at an edge/corner (10 left ... 17 bottom right); moving is left untouched
    if (hit < 10 || hit > 17)
        return

    hasLeft := (hit = 10 || hit = 13 || hit = 16)
    hasRight := (hit = 11 || hit = 14 || hit = 17)
    hasTop := (hit = 12 || hit = 13 || hit = 14)
    hasBottom := (hit = 15 || hit = 16 || hit = 17)
    horiz := (hasLeft || hasRight)
    vert := (hasTop || hasBottom)

    vp := Viewport.Get(hwnd, prog)

    if (!vp || vp.W < 20 || vp.H < 20)
        return

    ; constant share between window and content (frame, bars)
    chromeW := s.W - vp.W
    chromeH := s.H - vp.H

    mon := MonitorInfo(hwnd)
    availW := (mon.R - mon.L) - chromeW
    availH := (mon.B - mon.T) - chromeH

    ; Never request a size the program would refuse (it would push the window sideways)
    limits := ContentWidthLimits(TrackLimits(hwnd), chromeW, chromeH, prog.RatioW, prog.RatioH)

    own := {Hwnd: hwnd, Ack: false}
    Engine.Own := own

    ; end the target program's sizing loop and wait for the confirmation (MOVESIZEEND)
    SendMsgTimeout(hwnd, 0x1F)     ; WM_CANCELMODE

    t0 := A_TickCount

    while (!own.Ack && A_TickCount - t0 < 300)
        Sleep(5)

    if !own.Ack
    {
        ; does not work for this program -> normal dragging with correction after release
        Engine.Own := 0
        return
    }

    rw := prog.RatioW
    rh := prog.RatioH
    posMode := Engine.DragPos.Has(hwnd) ? Engine.DragPos[hwnd] : EffectivePosition(prog)
    center := (posMode = "CENTER")
    k := center ? 2 : 1
    scx := s.X + s.W / 2
    scy := s.Y + s.H / 2
    lastX := s.X
    lastY := s.Y
    lastW := s.W
    lastH := s.H
    cancelled := false
    t1 := A_TickCount

    while GetKeyState("LButton", "P")
    {
        if (GetKeyState("Escape", "P") || A_TickCount - t1 > 120000 || !DllCall("IsWindow", "Ptr", hwnd))
        {
            cancelled := true
            break
        }

        CursorPos(&cx, &cy)
        dx := cx - sx
        dy := cy - sy

        ; desired outer size from the mouse position (centered: both sides, the edge follows the mouse)
        rawW := s.W
        rawH := s.H

        if hasRight
            rawW := s.W + dx * k
        else if hasLeft
            rawW := s.W - dx * k

        if hasBottom
            rawH := s.H + dy * k
        else if hasTop
            rawH := s.H - dy * k

        cw := rawW - chromeW
        ch := rawH - chromeH

        if (horiz && !vert)
            nw := cw
        else if (vert && !horiz)
            nw := ch * rw / rh
        else
            nw := Max(cw, ch * rw / rh)        ; corner: continuous, never jumps between width and height

        nw := Max(nw, 120)
        nh := nw * rh / rw

        if (nw > availW)
        {
            nw := availW
            nh := nw * rh / rw
        }

        if (nh > availH)
        {
            nh := availH
            nw := nh * rw / rh
        }

        nwI := Round(Clamp(nw, limits.Lo, limits.Hi))
        newW := nwI + chromeW
        newH := Round(nwI * rh / rw) + chromeH

        if center
        {
            x := Round(scx - newW / 2)
            y := Round(scy - newH / 2)
        }
        else
        {
            x := hasLeft ? (s.X + s.W - newW) : s.X
            y := hasTop ? (s.Y + s.H - newH) : s.Y
        }

        if (x != lastX || y != lastY || newW != lastW || newH != lastH)
        {
            ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS: never blocks the target program
            DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0
                , "Int", x, "Int", y, "Int", newW, "Int", newH, "UInt", 0x4014)

            lastX := x
            lastY := y
            lastW := newW
            lastH := newH
        }

        Sleep(8)
    }

    Engine.Own := 0

    if Engine.Drag.Has(hwnd)
        Engine.Drag.Delete(hwnd)

    if !DllCall("IsWindow", "Ptr", hwnd)
        return

    if cancelled
    {
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0
            , "Int", s.X, "Int", s.Y, "Int", s.W, "Int", s.H, "UInt", 0x0014)
        return
    }

    ; fine correction (minimum sizes, rounding, sluggish layouts)
    start := {
        Pos: posMode,
        Driver: (vert && !horiz) ? "H" : "W",
        AnchorRight: hasLeft,
        AnchorBottom: hasTop
    }

    ApplyRatio(hwnd, prog, start)
}

; A window of a configured program changed its layout or size (the program did it itself,
; e.g. VLC resizing after a dialog was dismissed). Re-check it shortly after the changes stop.
QueueReapply(root)
{
    global Engine

    Engine.Pending[root] := true
    SetTimer(ReapplyTick, -350)
}

ReapplyTick()
{
    global Engine, Cfg, Programs

    if (Cfg.Paused || Cfg.Selecting)
    {
        Engine.Pending.Clear()
        return
    }

    ; busy with an adjustment or a live drag -> try again a bit later
    if (Engine.Busy || IsObject(Engine.Own))
    {
        SetTimer(ReapplyTick, -350)
        return
    }

    pending := Engine.Pending.Clone()
    Engine.Pending.Clear()

    for hwnd in pending
    {
        if (!DllCall("IsWindow", "Ptr", hwnd) || !Engine.Known.Has(hwnd))
            continue

        prog := Engine.Known[hwnd]

        if (!prog.Enabled || !Programs.Has(prog.Name) || Programs[prog.Name] != prog)
            continue

        ; the user is dragging this window right now: the end of the drag handles it
        if Engine.Drag.Has(hwnd)
            continue

        if !WindowEligible(hwnd, prog)
            continue

        ; Flap protection: a program that keeps undoing our change must not start an endless
        ; tug-of-war. After 6 automatic corrections within 6 seconds we pause for this window.
        now := A_TickCount
        log := Engine.ReapplyLog.Has(hwnd) ? Engine.ReapplyLog[hwnd] : []

        while (log.Length > 0 && now - log[1] > 6000)
            log.RemoveAt(1)

        Engine.ReapplyLog[hwnd] := log

        if (log.Length >= 6)
            continue

        if ApplyRatio(hwnd, prog)
            log.Push(now)
    }
}

; Configuration changed -> handle all windows again
RescanAll()
{
    global Engine

    Engine.Checked.Clear()
    Viewport.ResetCache()
    SetTimer(ScanWindows.Bind(true), -50)
}


;==============================================================================
; WinEvent hooks
;==============================================================================

WinEventProc(hook, event, hwnd, idObject, idChild, thread, time)
{
    global Cfg, Programs, Engine

    if (idObject != 0 || idChild != 0 || !hwnd)
        return

    ; Foreground window changed (our own windows are not reported): remember it, so that
    ; "active window" actions still work while our settings window has the focus
    ; Only real application windows count: the taskbar / tray popups that get the focus when the
    ; user opens our settings must not replace the window the user actually meant.
    if (event = 0x0003)
    {
        if IsMainWindow(hwnd)
            Engine.LastForeground := hwnd

        return
    }

    ; Window shown (0x8002) / hidden (0x8003) / moved or resized (0x800B)
    if (event = 0x8002 || event = 0x8003 || event = 0x800B)
    {
        root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")

        ; new top-level window -> scan with a delay
        if (event = 0x8002 && root = hwnd)
            SetTimer(ScanWindows, -400)

        ; a window of a configured program changed by itself -> re-check it after things settle
        if (root && Engine.Known.Has(root))
            QueueReapply(root)

        return
    }

    if Cfg.Selecting
        return

    if !IsMainWindow(hwnd)
        return

    try
        name := WinGetProcessName("ahk_id " hwnd)
    catch
        return

    if !Programs.Has(name)
        return

    prog := Programs[name]

    if (event = 0x000A)                 ; EVENT_SYSTEM_MOVESIZESTART
    {
        r := WinRect(hwnd)

        if r
        {
            Engine.Drag[hwnd] := r
            Engine.DragPos[hwnd] := EffectivePosition(prog)

            if (prog.LiveResize && prog.Enabled && !Cfg.Paused)
                SetTimer(LiveDragStart.Bind(hwnd, prog, r), -1)
        }

        return
    }

    if (event = 0x000B)                 ; EVENT_SYSTEM_MOVESIZEEND
    {
        ; If we ended the target program's sizing loop, this is only the confirmation
        own := Engine.Own

        if (IsObject(own) && own.Hwnd = hwnd)
        {
            own.Ack := true
            return
        }

        if (Cfg.Paused || !prog.Enabled)
        {
            if Engine.Drag.Has(hwnd)
                Engine.Drag.Delete(hwnd)

            return
        }

        SetTimer(HandleMoveSizeEnd.Bind(hwnd, prog), -15)
    }
}

InstallHooks()
{
    global Hooks

    Hooks.Callback := CallbackCreate(WinEventProc, "F")

    ; WINEVENT_SKIPOWNPROCESS (2): our own overlays do not trigger events
    Hooks.Move := DllCall("SetWinEventHook", "UInt", 0x000A, "UInt", 0x000B
        , "Ptr", 0, "Ptr", Hooks.Callback, "UInt", 0, "UInt", 0, "UInt", 2, "Ptr")

    ; object events 0x8002 (show) .. 0x800B (location change); the callback filters them
    Hooks.Show := DllCall("SetWinEventHook", "UInt", 0x8002, "UInt", 0x800B
        , "Ptr", 0, "Ptr", Hooks.Callback, "UInt", 0, "UInt", 0, "UInt", 2, "Ptr")

    ; foreground changes
    Hooks.Fore := DllCall("SetWinEventHook", "UInt", 0x0003, "UInt", 0x0003
        , "Ptr", 0, "Ptr", Hooks.Callback, "UInt", 0, "UInt", 0, "UInt", 2, "Ptr")
}

RemoveHooks()
{
    global Hooks

    if Hooks.Move
        DllCall("UnhookWinEvent", "Ptr", Hooks.Move)

    if Hooks.Show
        DllCall("UnhookWinEvent", "Ptr", Hooks.Show)

    if Hooks.Fore
        DllCall("UnhookWinEvent", "Ptr", Hooks.Fore)

    if Hooks.Callback
        CallbackFree(Hooks.Callback)

    Hooks.Move := 0
    Hooks.Show := 0
    Hooks.Fore := 0
    Hooks.Callback := 0
}
