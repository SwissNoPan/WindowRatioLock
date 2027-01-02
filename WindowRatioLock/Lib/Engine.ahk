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
    DragT: Map(),        ; hwnd -> tick when the drag started (to find drag entries that were left over)
    DragPos: Map(),      ; hwnd -> position mode (CENTER/TOPLEFT) that was in effect when the drag started
    Known: Map(),        ; hwnd -> Program, for all open windows of configured programs
    Pending: Map(),      ; hwnd -> true, windows whose layout changed and must be re-checked
    ReapplyLog: Map(),   ; hwnd -> tick counts of recent automatic re-applications (flap protection)
    Backoff: Map(),      ; hwnd -> tick until which automatic corrections are paused (program keeps undoing them)
    Ref: Map(),          ; hwnd -> {W, H}: reference size of the window (what the user / the start gave it)
    MonOf: Map(),        ; hwnd -> name of the monitor the window was on last (monitor profiles)
    Snap: Map(),         ; hwnd -> docked window (Alt + arrows without keeping the ratio): {X, Y, W, H, PreW, PreH}
    StartScanDone: false, ; the first scan after start has happened (existing windows keep their place)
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


; Remember the current outer size as the reference for later automatic corrections: when a program
; changes its own size (e.g. a VM resizing the window with every change of the guest resolution),
; the corrected window stays close to this size instead of following the program's new size.
SetRef(hwnd)
{
    global Engine

    r := WinRect(hwnd)

    if (r && r.W > 0 && r.H > 0)
        Engine.Ref[hwnd] := {W: r.W, H: r.H}
}

; A hung program must never be asked anything (every SendMessage to it blocks until the timeout)
IsHung(hwnd)
{
    return DllCall("IsHungAppWindow", "Ptr", hwnd) != 0
}


; The configured Program of a window (0 if the window does not belong to one)
ProgramOfWindow(hwnd)
{
    global Programs, Engine

    if Engine.Known.Has(hwnd)
        return Engine.Known[hwnd]

    name := ""

    try
        name := WinGetProcessName("ahk_id " hwnd)

    if (name = "")
        return 0

    return ProgramForProcess(hwnd, name)
}

; The "program" that governs a window: its entry in the program list, or (global aspect ratio lock
; on, window qualifies) the global stand-in. 0 if none.
ProgramForProcess(hwnd, name)
{
    global Programs, GlobalProg

    if Programs.Has(name)
        return Programs[name]

    return GlobalWindowOk(hwnd, name) ? GlobalProg : 0
}

; Does the global aspect ratio lock apply to this window?
GlobalWindowOk(hwnd, name)
{
    global Cfg, Programs

    if (!Cfg.GlobalOn || Programs.Has(name) || Cfg.GlobalExclude.Has(name))
        return false

    ; resizable normal window; the exceptions of the Alt functions do not count here
    return AltWindowOk(hwnd, true, false, false)
}

; Is the ratio lock currently in charge of this window?
RatioActive(hwnd, prog)
{
    global Cfg

    return (prog && !prog.NoRatio && prog.Enabled && !Cfg.Paused && WindowEligible(hwnd, prog)) ? true : false
}

; First open window of a configured program (0 if none)
FindProgramWindow(prog)
{
    global Engine

    for hwnd, p in Engine.Known
    {
        if (p.Name = prog.Name && DllCall("IsWindow", "Ptr", hwnd) && DllCall("IsWindowVisible", "Ptr", hwnd))
            return hwnd
    }

    return 0
}

;--- Docked windows (Alt + arrow keys while "keep aspect ratio" is off) ----------------------
; Such a window fills its area exactly, the ratio lock leaves it alone. As soon as it is moved,
; resized or changed by something else, it is no longer docked: the ratio lock corrects it
; again and it gets back close to the size it had before docking (Engine.Ref).

IsSnapped(hwnd)
{
    global Engine

    if !Engine.Snap.Has(hwnd)
        return false

    ; while the user really drags the window, the end of the drag decides (the window has moved away
    ; from the docked place by definition, that must not end the docked state). A drag entry that is
    ; left over (button not pressed any more) does not count.
    if (Engine.Drag.Has(hwnd) && GetKeyState("LButton", "P"))
        return true

    s := Engine.Snap[hwnd]
    r := WinRect(hwnd)

    if (r && Abs(r.X - s.X) <= 3 && Abs(r.Y - s.Y) <= 3 && Abs(r.W - s.W) <= 3 && Abs(r.H - s.H) <= 3)
        return true

    ; A program may still settle its window right after docking (layout, own size corrections): in
    ; that moment the final rectangle counts as the docked one - but never after the user has touched
    ; the window (dragged it): then it is undocked.
    if (r && s.HasOwnProp("T") && !s.HasOwnProp("Touched") && A_TickCount - s.T < 600)
    {
        s.X := r.X
        s.Y := r.Y
        s.W := r.W
        s.H := r.H
        return true
    }

    ; no longer at the docked place
    Engine.Snap.Delete(hwnd)
    Engine.Ref[hwnd] := {W: s.PreW, H: s.PreH}

    return false
}

; After a window was taken out of the docked state: the ratio lock starts clean and the ratio is
; checked again a few times (programs often lay out their window again after it was resized)
UnsnapCleanUp(hwnd, prog, pre)
{
    global Engine

    if Engine.Backoff.Has(hwnd)
        Engine.Backoff.Delete(hwnd)

    if Engine.ReapplyLog.Has(hwnd)
        Engine.ReapplyLog.Delete(hwnd)

    if prog
        SetTimer(UnsnapVerify.Bind(hwnd, prog, pre, 1), -400)
}

UnsnapVerify(hwnd, prog, pre, n)
{
    global Engine, Cfg

    if (!DllCall("IsWindow", "Ptr", hwnd) || Engine.Snap.Has(hwnd) || Cfg.Paused)
        return

    ; the user is dragging it again: later
    if (Engine.Drag.Has(hwnd) && GetKeyState("LButton", "P"))
    {
        SetTimer(UnsnapVerify.Bind(hwnd, prog, pre, n), -400)
        return
    }

    if RatioActive(hwnd, prog)
        ApplyRatio(hwnd, prog, {Pos: "TOPLEFT", Driver: "W", AnchorRight: false, AnchorBottom: false, Ref: pre})

    if (n < 3)
        SetTimer(UnsnapVerify.Bind(hwnd, prog, pre, n + 1), -450)
}

; Was the window at its docked place at the given moment (rectangle r, e.g. when a drag started)?
SnapMatchesRect(hwnd, r)
{
    global Engine

    if (!Engine.Snap.Has(hwnd) || !IsObject(r))
        return false

    s := Engine.Snap[hwnd]

    return (Abs(r.X - s.X) <= 6 && Abs(r.Y - s.Y) <= 6 && Abs(r.W - s.W) <= 6 && Abs(r.H - s.H) <= 6)
}

; The user takes a docked window away (moves it): back to the size from before, with the ratio
; of the program. cursor: the mouse keeps its relative place in the window (Alt + drag).
UnsnapWindow(hwnd, prog, cursor := false)
{
    global Engine

    if !Engine.Snap.Has(hwnd)
        return

    snap := Engine.Snap[hwnd]
    Engine.Snap.Delete(hwnd)

    r := WinRect(hwnd)

    if (!r || IsHung(hwnd))
        return

    ref := {W: snap.PreW, H: snap.PreH}
    Engine.Ref[hwnd] := ref

    ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", r.X, "Int", r.Y, "Int", ref.W, "Int", ref.H, "UInt", 0x0214)

    if (prog && RatioActive(hwnd, prog))
        ApplyRatio(hwnd, prog, {Pos: "TOPLEFT", Driver: "W", AnchorRight: false, AnchorBottom: false, Ref: ref, Force: true})

    ; the ratio lock starts clean (no pause from earlier corrections) and checks the window again a
    ; few times: some programs lay out their window again a moment after it was resized
    UnsnapCleanUp(hwnd, prog, ref)

    if !cursor
        return

    CursorPos(&cx, &cy)
    n := WinRect(hwnd)

    if (n && r.W > 0 && r.H > 0 && cx >= r.X && cx <= r.X + r.W && cy >= r.Y && cy <= r.Y + r.H)
    {
        wa := WorkAreaAtPoint(cx, cy)
        nx := Clamp(Round(cx - (cx - r.X) * n.W / r.W), wa.L - 12, Max(wa.L, wa.R - n.W + 12))
        ny := Clamp(Round(cy - (cy - r.Y) * n.H / r.H), wa.T, Max(wa.T, wa.B - n.H))

        ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", 0x0215)
    }
}


;--- Docking by Windows (drag to a screen edge / corner, Win + arrow keys) -------------------

; The outer rectangle (with the invisible border) that makes the visible frame of the window fill a
; half / quarter of its monitor's work area. h: -1 left half, 1 right half, 0 full width;
; v: -1 upper half, 1 lower half, 0 full height. 0 if the window cannot be measured.
SnapAreaOf(hwnd, h, v)
{
    mon := MonitorInfo(hwnd)
    fr := FrameRect(hwnd)
    wr := WinRect(hwnd)

    if (!mon || !fr || !wr)
        return 0

    midX := mon.L + (mon.R - mon.L) // 2
    midY := mon.T + (mon.B - mon.T) // 2

    x1 := (h = 1) ? midX : mon.L
    x2 := (h = -1) ? midX : mon.R
    y1 := (v = 1) ? midY : mon.T
    y2 := (v = -1) ? midY : mon.B

    return {X: x1 - (fr.X - wr.X), Y: y1 - (fr.Y - wr.Y), W: (x2 - x1) + (wr.W - fr.W), H: (y2 - y1) + (wr.H - fr.H)}
}

; Is the visible frame of the window exactly a half / quarter of the screen? Returns {H, V} or 0.
SnapCellOf(hwnd)
{
    mon := MonitorInfo(hwnd)
    fr := FrameRect(hwnd)

    if (!mon || !fr)
        return 0

    midX := mon.L + (mon.R - mon.L) // 2
    midY := mon.T + (mon.B - mon.T) // 2
    tol := 14

    for h in [-1, 0, 1]
    {
        for v in [-1, 0, 1]
        {
            if (h = 0 && v = 0)
                continue

            x1 := (h = 1) ? midX : mon.L
            x2 := (h = -1) ? midX : mon.R
            y1 := (v = 1) ? midY : mon.T
            y2 := (v = -1) ? midY : mon.B

            if (Abs(fr.X - x1) <= tol && Abs(fr.Y - y1) <= tol
                && Abs(fr.X + fr.W - x2) <= tol && Abs(fr.Y + fr.H - y2) <= tol)
                return {H: h, V: v}
        }
    }

    return 0
}

; A window of a configured program was docked by Windows. Same rule as for docking with Alt + arrow
; keys (switch "Programs keep their aspect ratio when snapped"): either the window keeps its ratio and
; sits at the side / corner as large as the ratio allows, or it fills the area exactly and the ratio
; lock waits until it is moved / resized again (pre: the size before docking).
SnapByWindows(hwnd, prog, cell, pre)
{
    global Engine, Cfg

    ; a window without aspect ratio (only watched): the dock just goes on with the size from before
    if prog.NoRatio
    {
        r := WinRect(hwnd)

        if !r
            return false

        Engine.Snap[hwnd] := {X: r.X, Y: r.Y, W: r.W, H: r.H, PreW: pre.W, PreH: pre.H, T: A_TickCount}

        return true
    }

    if !RatioActive(hwnd, prog)
        return false

    if Cfg.AltSnapKeepRatio
    {
        area := SnapAreaOf(hwnd, cell.H, cell.V)

        if !area
            return false

        ApplyRatio(hwnd, prog, {Pos: "TOPLEFT", Driver: "W", AnchorRight: false, AnchorBottom: false
            , Fit: {X: area.X, Y: area.Y, W: area.W, H: area.H, AX: cell.H, AY: cell.V}, Force: true})
        SetRef(hwnd)
    }
    else
    {
        r := WinRect(hwnd)

        if !r
            return false

        Engine.Snap[hwnd] := {X: r.X, Y: r.Y, W: r.W, H: r.H, PreW: pre.W, PreH: pre.H, T: A_TickCount}
        Engine.Ref[hwnd] := {W: pre.W, H: pre.H}
    }

    return true
}

; Where does the mouse sit at the edge of the screen, in a place where Windows would dock a window?
; Returns {H, V, Max} (H: -1 left / 1 right, V: -1 top / 1 bottom, Max: maximize) or 0.
; Left / right edge = half, corner = quarter, top edge = maximize (the bottom edge does nothing).
EdgeSnapZone(px, py)
{
    zone := 80

    Loop MonitorGetCount()
    {
        MonitorGet(A_Index, &ml, &mt, &mr, &mb)

        if !(px >= ml && px < mr && py >= mt && py < mb)
            continue

        eL := (px <= ml + 1)
        eR := (px >= mr - 2)
        eT := (py <= mt + 1)
        eB := (py >= mb - 2)
        zL := (px <= ml + zone)
        zR := (px >= mr - zone - 1)
        zT := (py <= mt + zone)
        zB := (py >= mb - zone - 1)

        h := 0
        v := 0

        if (eL || eR)
        {
            h := eL ? -1 : 1
            v := zT ? -1 : zB ? 1 : 0
        }
        else if (eT || eB)
        {
            if (zL || zR)
            {
                h := zL ? -1 : 1
                v := eT ? -1 : 1
            }
            else if eT
                return {H: 0, V: 0, Max: true}
        }

        return (h != 0 || v != 0) ? {H: h, V: v, Max: false} : 0
    }

    return 0
}

; A docked window is dragged away by its title bar: the target program's move loop is ended, the
; window gets back its size from before at once (no waiting) and follows the mouse live. The mouse
; keeps holding the window like Windows does it: horizontally at the same relative place, vertically
; at the same distance from the top. Since the move loop of the program is gone, docking at the screen
; edge on release is done here (same rules as Windows). The ratio of the program is checked on release.
LiveMoveUnsnap(hwnd, prog)
{
    global Engine

    own := {Hwnd: hwnd, Ack: false}
    Engine.Own := own

    SendMsgTimeout(hwnd, 0x1F)     ; WM_CANCELMODE

    t0 := A_TickCount

    while (!own.Ack && A_TickCount - t0 < 300)
        Sleep(5)

    if !own.Ack
    {
        ; does not work for this program -> normal dragging, the size is corrected after release
        Engine.Own := 0
        return
    }

    Engine.Own := 0

    if !Engine.Snap.Has(hwnd)
    {
        if Engine.Drag.Has(hwnd)
            Engine.Drag.Delete(hwnd)

        return
    }

    snap := Engine.Snap[hwnd]
    pre := {W: snap.PreW, H: snap.PreH}
    Engine.Snap.Delete(hwnd)
    Engine.Ref[hwnd] := pre

    endX := -1
    endY := -1

    try
    {
        r0 := WinRect(hwnd)
        CursorPos(&sx, &sy)

        if (r0 && r0.W > 0)
        {
            ; where the mouse holds the window
            offX := Clamp(Round((sx - r0.X) * pre.W / r0.W), 0, pre.W)
            offY := Clamp(sy - r0.Y, 0, Max(0, pre.H - 8))

            ; the old size, with the window right under the mouse (one step, no ratio calculation)
            ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
            DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", sx - offX, "Int", sy - offY
                , "Int", pre.W, "Int", pre.H, "UInt", 0x0214)

            ; the program may have refused the size: the real size counts for the grip
            n := WinRect(hwnd)

            if (n && n.W > 0)
                offX := Clamp(offX, 0, n.W)

            lastX := sx - offX
            lastY := sy - offY
            expW := n ? n.W : pre.W
            expH := n ? n.H : pre.H
            lastCheck := A_TickCount

            ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_ASYNCWINDOWPOS
            flags := 0x0001 | 0x0004 | 0x0010 | 0x0200 | 0x4000

            while GetKeyState("LButton", "P")
            {
                if !DllCall("IsWindow", "Ptr", hwnd)
                    break

                CursorPos(&cx, &cy)
                endX := cx
                endY := cy
                nx := cx - offX
                ny := cy - offY

                ; something (the program, Windows) put the window back to another size, e.g. the docked one:
                ; the old size is set again
                if (A_TickCount - lastCheck > 120)
                {
                    lastCheck := A_TickCount
                    cur := WinRect(hwnd)

                    if (cur && (Abs(cur.W - expW) > 4 || Abs(cur.H - expH) > 4))
                    {
                        ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
                        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", nx, "Int", ny
                            , "Int", expW, "Int", expH, "UInt", 0x0214)
                        lastX := nx
                        lastY := ny
                    }
                }

                if (nx != lastX || ny != lastY)
                {
                    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", nx, "Int", ny, "Int", 0, "Int", 0, "UInt", flags)
                    lastX := nx
                    lastY := ny
                }

                Sleep(8)
            }
        }
    }
    finally
    {
        if Engine.Drag.Has(hwnd)
            Engine.Drag.Delete(hwnd)

        if Engine.DragPos.Has(hwnd)
            Engine.DragPos.Delete(hwnd)
    }

    if !DllCall("IsWindow", "Ptr", hwnd)
        return

    ; released at a screen edge / corner: dock the window again (as Windows does it)
    zone := (endX >= 0) ? EdgeSnapZone(endX, endY) : 0

    if IsObject(zone)
    {
        if zone.Max
        {
            try
                WinMaximize("ahk_id " hwnd)
        }
        else
            AltSnapPlace(hwnd, zone.H, zone.V)

        return
    }

    ; normal release: the ratio of the program counts (it may have been changed since the size was remembered)
    if RatioActive(hwnd, prog)
        ApplyRatio(hwnd, prog, {Pos: "TOPLEFT", Driver: "W", AnchorRight: false, AnchorBottom: false, Ref: pre})

    UnsnapCleanUp(hwnd, prog, pre)
}


;--- Preferred size and position -------------------------------------------------------------

; Work area of the monitor that contains the point (primary monitor if there is none)
WorkAreaAtPoint(px, py)
{
    Loop MonitorGetCount()
    {
        MonitorGet(A_Index, &ml, &mt, &mr, &mb)

        if (px >= ml && px < mr && py >= mt && py < mb)
        {
            MonitorGetWorkArea(A_Index, &wl, &wt, &wr, &wb)
            return {L: wl, T: wt, R: wr, B: wb}
        }
    }

    MonitorGetWorkArea(MonitorGetPrimary(), &wl, &wt, &wr, &wb)

    return {L: wl, T: wt, R: wr, B: wb}
}

; Remembers the current size and position of the window as the preferred ones
SavePreferred(hwnd, prog)
{
    r := WinRect(hwnd)

    try
        mm := WinGetMinMax("ahk_id " hwnd)
    catch
        return false

    if (!r || mm != 0 || r.W < 100 || r.H < 60)
        return false

    prog.PrefOn := true
    prog.PrefX := r.X
    prog.PrefY := r.Y
    prog.PrefW := r.W
    prog.PrefH := r.H
    QueueSave()

    return true
}

DeletePreferred(prog)
{
    prog.PrefOn := false
    QueueSave()
}

; Puts the window at its preferred size and position. The aspect ratio of the program always has
; priority: with an active ratio lock the size becomes the nearest ratio-correct one.
ApplyPreferred(hwnd, prog)
{
    global Engine

    if (!prog.PrefOn || IsHung(hwnd))
        return false

    try
    {
        if (WinGetMinMax("ahk_id " hwnd) != 0)
        {
            WinRestore("ahk_id " hwnd)
            Sleep(40)
        }
    }

    w := prog.PrefW
    h := prog.PrefH

    ; keep the window on a monitor that exists now
    wa := WorkAreaAtPoint(prog.PrefX + w // 2, prog.PrefY + h // 2)
    w := Min(w, wa.R - wa.L + 24)
    h := Min(h, wa.B - wa.T + 12)
    x := Clamp(prog.PrefX, wa.L - 12, Max(wa.L, wa.R - w + 12))
    y := Clamp(prog.PrefY, wa.T, Max(wa.T, wa.B - h + 12))

    if Engine.Snap.Has(hwnd)
        Engine.Snap.Delete(hwnd)

    ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", x, "Int", y, "Int", w, "Int", h, "UInt", 0x0214)

    if RatioActive(hwnd, prog)
        ApplyRatio(hwnd, prog, {Pos: "TOPLEFT", Driver: "W", AnchorRight: false, AnchorBottom: false
            , Ref: {W: w, H: h}, Force: true})

    if Engine.Backoff.Has(hwnd)
        Engine.Backoff.Delete(hwnd)

    SetRef(hwnd)

    return true
}


;--- Monitor profiles ---------------------------------------------------------------------

; Index of the monitor that contains the center of the window
MonitorIndexOf(hwnd)
{
    r := WinRect(hwnd)

    if !r
        return MonitorGetPrimary()

    cx := r.X + r.W // 2
    cy := r.Y + r.H // 2

    Loop MonitorGetCount()
    {
        MonitorGet(A_Index, &ml, &mt, &mr, &mb)

        if (cx >= ml && cx < mr && cy >= mt && cy < mb)
            return A_Index
    }

    return MonitorGetPrimary()
}

; Name of that monitor (the key of its profile)
MonitorKeyOf(hwnd)
{
    idx := MonitorIndexOf(hwnd)
    name := ""

    try
        name := MonitorGetName(idx)

    return (name != "") ? name : "Monitor" idx
}

; The aspect ratio that counts for this window: the profile of its monitor (if the program uses
; monitor profiles and the profile has its own ratio), otherwise the ratio of the program
EffRatio(hwnd, prog)
{
    if prog.MonOn
    {
        key := MonitorKeyOf(hwnd)

        if (prog.Profiles.Has(key) && prog.Profiles[key].RW > 0 && prog.Profiles[key].RH > 0)
            return {W: prog.Profiles[key].RW, H: prog.Profiles[key].RH}
    }

    return {W: prog.RatioW, H: prog.RatioH}
}

; The window of a program with monitor profiles was moved to another monitor: its profile applies now
; (own ratio, and the saved window size / position if there is one). Returns true if something was done.
MonitorProfileCheck(hwnd, prog)
{
    global Engine

    if !prog.MonOn
        return false

    key := MonitorKeyOf(hwnd)
    last := Engine.MonOf.Has(hwnd) ? Engine.MonOf[hwnd] : ""
    Engine.MonOf[hwnd] := key

    if (last = "" || last = key || !RatioActive(hwnd, prog) || IsHung(hwnd))
        return false

    prof := prog.Profiles.Has(key) ? prog.Profiles[key] : 0

    if (prof && prof.Has && prof.W >= 100 && prof.H >= 60)
    {
        wa := WorkAreaAtPoint(prof.X + prof.W // 2, prof.Y + prof.H // 2)
        x := Clamp(prof.X, wa.L - 12, Max(wa.L, wa.R - prof.W + 12))
        y := Clamp(prof.Y, wa.T, Max(wa.T, wa.B - prof.H + 12))

        ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", x, "Int", y, "Int", prof.W, "Int", prof.H, "UInt", 0x0214)
        ApplyRatio(hwnd, prog, {Pos: "TOPLEFT", Driver: "W", AnchorRight: false, AnchorBottom: false
            , Ref: {W: prof.W, H: prof.H}, Force: true})
    }
    else
    {
        wr := WinRect(hwnd)

        if wr
            ApplyRatio(hwnd, prog, {Pos: "CENTER", Driver: "W", AnchorRight: false, AnchorBottom: false
                , Ref: {W: wr.W, H: wr.H}, Force: true})
    }

    if Engine.Backoff.Has(hwnd)
        Engine.Backoff.Delete(hwnd)

    SetRef(hwnd)

    return true
}

; Keeps a window in front of all others (or not any more)
ApplyTopmost(hwnd, on)
{
    ; HWND_TOPMOST (-1) / HWND_NOTOPMOST (-2); SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", on ? -1 : -2, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
}

; ... for all open windows of a program
ApplyTopmostAll(prog, on)
{
    global Engine

    for hwnd, p in Engine.Known
    {
        if (p.Name = prog.Name && DllCall("IsWindow", "Ptr", hwnd))
            ApplyTopmost(hwnd, on)
    }
}


RatioOk(w, h, prog, rw := 0, rh := 0)
{
    if (h <= 0)
        return true

    if (rw <= 0 || rh <= 0)
    {
        rw := prog.RatioW
        rh := prog.RatioH
    }

    ; at most 1 pixel deviation in height ...
    if (Abs(w * rh - h * rw) <= rw)
        return true

    ; ... or deviation within the configured tolerance
    return (Abs(w / h - rw / rh) <= prog.Tolerance / 100)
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

    if IsHung(hwnd)
        return false

    ; docked by Alt + arrow keys without keeping the ratio: left alone until it is moved again
    if IsSnapped(hwnd)
        return false

    Engine.Busy := true
    changed := false

    try
    {
        driver := IsObject(start) ? start.Driver : "W"
        posMode := (IsObject(start) && start.HasOwnProp("Pos")) ? start.Pos : EffectivePosition(prog)
        er := EffRatio(hwnd, prog)
        rw := er.W
        rh := er.H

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

            ratioGood := RatioOk(vp.W, vp.H, prog, rw, rh)
            useRef := (IsObject(start) && start.HasOwnProp("Ref") && IsObject(start.Ref))
            useFit := (IsObject(start) && start.HasOwnProp("Fit") && IsObject(start.Fit))
            force := (IsObject(start) && start.HasOwnProp("Force") && start.Force)

            ; With a reference size (automatic correction) a correct ratio is not enough: the
            ; program may also have made the window much smaller or larger (see below)
            if (ratioGood && !useRef && !force)
                break

            ; constant share between window and content
            chromeW := win.W - vp.W
            chromeH := win.H - vp.H

            nw := 0
            nh := 0

            ; Automatic correction after the program changed its own size: take the point of the
            ; ratio line that is nearest to the reference size (average of "keep width" and
            ; "keep height"), so the window stays close to its original size and does not shrink
            ; or grow with every change the program makes.
            if useRef
            {
                refW := (start.Ref.W - chromeW + (start.Ref.H - chromeH) * rw / rh) / 2

                if (refW >= 60)
                {
                    nw := Round(refW)
                    nh := Round(nw * rh / rw)
                }
            }

            ; Window placed into a given rectangle (snapping): the largest size with the ratio that fits
            if useFit
            {
                fitW := Min(start.Fit.W - chromeW, (start.Fit.H - chromeH) * rw / rh)

                if (fitW >= 60)
                {
                    nw := Round(fitW)
                    nh := Round(nw * rh / rw)
                }
            }

            if (nw = 0)
            {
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

            ; Ratio already correct and the window is within 8 % of the size we would choose:
            ; nothing to do. Only a clearly different size (the program shrank / enlarged the
            ; window) is brought back near the reference.
            if (ratioGood && !force && Abs(newW - win.W) <= win.W * 0.08 && Abs(newH - win.H) <= win.H * 0.08)
                break

            ; Position: keep the center or the edge that was not dragged
            x := win.X
            y := win.Y

            if useFit
            {
                ; the window sits at the side / corner of the area it is docked to (AX / AY: -1 left /
                ; top, 1 right / bottom, 0 centered)
                ax := start.Fit.HasOwnProp("AX") ? start.Fit.AX : 0
                ay := start.Fit.HasOwnProp("AY") ? start.Fit.AY : 0
                x := start.Fit.X + ((ax < 0) ? 0 : (ax > 0) ? (start.Fit.W - newW) : Round((start.Fit.W - newW) / 2))
                y := start.Fit.Y + ((ay < 0) ? 0 : (ay > 0) ? (start.Fit.H - newH) : Round((start.Fit.H - newH) / 2))
            }
            else if (posMode = "CENTER")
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

    if !e
        return

    ; the window was dropped on another monitor: the profile of that monitor applies
    if (!Engine.Snap.Has(hwnd) && MonitorProfileCheck(hwnd, prog))
        return

    snapped := Engine.Snap.Has(hwnd)
    sizeChanged := !(e.W = s.W && e.H = s.H)

    ; the size before the drag (a window that was docked before keeps the size from before docking)
    pre := snapped ? {W: Engine.Snap[hwnd].PreW, H: Engine.Snap[hwnd].PreH} : {W: s.W, H: s.H}

    ; Docked by Windows (dragged to a screen edge or corner)? This is checked first: a docked window
    ; that is moved to another edge often keeps its size (left half -> right half), which looks like
    ; a plain move but is a new docking.
    if (snapped || sizeChanged)
    {
        cell := SnapCellOf(hwnd)

        if cell
        {
            if snapped
                Engine.Snap.Delete(hwnd)

            if SnapByWindows(hwnd, prog, cell, pre)
            {
                if Engine.Backoff.Has(hwnd)
                    Engine.Backoff.Delete(hwnd)

                return
            }
        }
    }

    if !sizeChanged
    {
        ; only moved (not to an edge): a docked window goes back to the size it had before docking
        if Engine.Snap.Has(hwnd)
            UnsnapWindow(hwnd, prog)

        return
    }

    ; the user chose a new size: a former dock ends
    if Engine.Snap.Has(hwnd)
        Engine.Snap.Delete(hwnd)

    ; a watched window without aspect ratio has nothing more to do
    if prog.NoRatio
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

    ; the user chose this size: it is the new reference for automatic corrections
    if Engine.Backoff.Has(hwnd)
        Engine.Backoff.Delete(hwnd)

    SetRef(hwnd)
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

        prog := ProgramForProcess(hwnd, name)

        if !prog
            continue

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

        Engine.MonOf[hwnd] := MonitorKeyOf(hwnd)

        if prog.AlwaysOnTop
            ApplyTopmost(hwnd, true)

        ; A window that opens after the start gets the preferred size and position (the windows that
        ; are already open when the program starts keep their place). It applies the ratio itself.
        if (!force && Engine.StartScanDone && prog.PrefOn)
            ApplyPreferred(hwnd, prog)
        else if (force || prog.ApplyOnStart)
            ApplyRatio(hwnd, prog)

        SetRef(hwnd)
        Engine.Checked[hwnd] := true
    }

    Engine.Known := known
    Engine.StartScanDone := true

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

    for h in Engine.Ref
    {
        if !seen.Has(h)
            dead.Push(h)
    }

    for h in Engine.Snap
    {
        if !seen.Has(h)
            dead.Push(h)
    }

    for h in Engine.MonOf
    {
        if !seen.Has(h)
            dead.Push(h)
    }

    for h in dead
    {
        if Engine.Ref.Has(h)
            Engine.Ref.Delete(h)

        if Engine.Snap.Has(h)
            Engine.Snap.Delete(h)

        if Engine.MonOf.Has(h)
            Engine.MonOf.Delete(h)

        if Engine.Backoff.Has(h)
            Engine.Backoff.Delete(h)
    }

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

    ; not responding: leave the normal Windows dragging alone, we would only wait for timeouts
    if IsHung(hwnd)
        return

    CursorPos(&sx, &sy)
    hit := HitTestAt(hwnd, sx, sy)

    ; a docked window dragged away by its title bar: back to its size at once, live
    ; (judged by the rectangle at the start of the drag: the window has already moved a little by now)
    if (hit = 2 && SnapMatchesRect(hwnd, s))
    {
        LiveMoveUnsnap(hwnd, prog)
        return
    }

    ; a watched window without aspect ratio: no live resizing
    if prog.NoRatio
        return

    ; only resizing at an edge/corner (10 left ... 17 bottom right); moving is left untouched
    if (hit < 10 || hit > 17)
        return

    hasLeft := (hit = 10 || hit = 13 || hit = 16)
    hasRight := (hit = 11 || hit = 14 || hit = 17)
    hasTop := (hit = 12 || hit = 13 || hit = 14)
    hasBottom := (hit = 15 || hit = 16 || hit = 17)
    horiz := (hasLeft || hasRight)
    vert := (hasTop || hasBottom)

    ; resizing a docked window by hand: the dock ends, the ratio lock takes over
    if Engine.Snap.Has(hwnd)
        Engine.Snap.Delete(hwnd)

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
    er := EffRatio(hwnd, prog)
    limits := ContentWidthLimits(TrackLimits(hwnd), chromeW, chromeH, er.W, er.H)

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

    rw := er.W
    rh := er.H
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
    lastSend := 0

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
            ; Do not stack requests: while the program has not yet applied the previous size (a slow
            ; window, e.g. a VM window with a heavy layout) newer sizes wait. Otherwise the requests
            ; pile up in its queue and the window lags far behind the mouse (and keeps moving after
            ; the mouse was released). After 80 ms the next size is sent anyway.
            cur := WinRect(hwnd)

            if (cur && (cur.W != lastW || cur.H != lastH) && A_TickCount - lastSend < 80)
            {
                Sleep(8)
                continue
            }

            lastSend := A_TickCount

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

    if Engine.Backoff.Has(hwnd)
        Engine.Backoff.Delete(hwnd)

    SetRef(hwnd)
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

        if (!prog.Enabled || !prog.AutoCorrect || !Programs.Has(prog.Name) || Programs[prog.Name] != prog)
            continue

        ; the user is dragging this window right now: the end of the drag handles it. An entry that is
        ; left over (no mouse button pressed, drag started long ago) must not block the window forever.
        if Engine.Drag.Has(hwnd)
        {
            if (!GetKeyState("LButton", "P") && Engine.DragT.Has(hwnd) && A_TickCount - Engine.DragT[hwnd] > 1500)
                Engine.Drag.Delete(hwnd)
            else
                continue
        }

        ; docked by Alt + arrow keys without keeping the ratio
        if IsSnapped(hwnd)
            continue

        ; moved to another monitor: the profile of that monitor applies
        if MonitorProfileCheck(hwnd, prog)
            continue

        ; docked by Windows (Win + arrow keys): the size just changed to a half / quarter of the screen
        if (Engine.Ref.Has(hwnd) && RatioActive(hwnd, prog))
        {
            cell := SnapCellOf(hwnd)
            wr := WinRect(hwnd)
            ref := Engine.Ref[hwnd]

            if (cell && wr && (Abs(wr.W - ref.W) > ref.W * 0.06 || Abs(wr.H - ref.H) > ref.H * 0.06))
            {
                if SnapByWindows(hwnd, prog, cell, ref)
                    continue
            }
        }

        if !WindowEligible(hwnd, prog)
            continue

        ; a program that does not respond is left alone
        if IsHung(hwnd)
            continue

        now := A_TickCount

        ; paused for this window (see below)
        if Engine.Backoff.Has(hwnd)
        {
            if (now < Engine.Backoff[hwnd])
                continue

            Engine.Backoff.Delete(hwnd)
        }

        ; Flap protection: a program that keeps undoing our change must not start an endless
        ; tug-of-war. After 5 automatic corrections within 6 seconds we leave this window alone
        ; for 30 seconds (then it is checked once more, so it does not stay wrong).
        log := Engine.ReapplyLog.Has(hwnd) ? Engine.ReapplyLog[hwnd] : []

        while (log.Length > 0 && now - log[1] > 6000)
            log.RemoveAt(1)

        Engine.ReapplyLog[hwnd] := log

        if (log.Length >= 5)
        {
            Engine.Backoff[hwnd] := now + 30000
            SetTimer(QueueReapply.Bind(hwnd), -30500)
            continue
        }

        ; stay near the size the window had before the program changed it
        start := {Pos: EffectivePosition(prog), Driver: "W", AnchorRight: false, AnchorBottom: false}

        if Engine.Ref.Has(hwnd)
            start.Ref := Engine.Ref[hwnd]

        if ApplyRatio(hwnd, prog, start)
            log.Push(now)
    }
}

; Configuration changed -> handle all windows again
RescanAll()
{
    global Engine

    Engine.Checked.Clear()
    Engine.Backoff.Clear()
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
        ; Location changes arrive in huge numbers while a window is resized (every child window
        ; reports each step). Exit cheaply when nothing is interested in them: no configured window
        ; open, our own correction / live drag running (we caused them).
        if (event = 0x800B && (Engine.Known.Count = 0 || Engine.Busy || IsObject(Engine.Own)))
            return

        root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")

        ; new top-level window -> scan with a delay
        if (event = 0x8002 && root = hwnd)
            SetTimer(ScanWindows, -400)

        ; a window of a configured program changed by itself -> re-check it after things settle
        ; (not while the user is dragging it: the end of the drag handles that)
        if (root && Engine.Known.Has(root) && Engine.Known[root].AutoCorrect && !Engine.Drag.Has(root))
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

    prog := ProgramForProcess(hwnd, name)

    if !prog
    {
        ; A window that was docked with the Alt + arrow keys is watched too (no aspect ratio): taken away
        ; again it gets its size from before docking back
        if !Engine.Snap.Has(hwnd)
            return

        if (event = 0x000A && !SnapMatchesRect(hwnd, WinRect(hwnd)))
        {
            Engine.Snap.Delete(hwnd)
            return
        }

        prog := PlainProgGet()
    }

    if (event = 0x000A)                 ; EVENT_SYSTEM_MOVESIZESTART
    {
        r := WinRect(hwnd)

        if r
        {
            Engine.Drag[hwnd] := r
            Engine.DragT[hwnd] := A_TickCount
            Engine.DragPos[hwnd] := EffectivePosition(prog)

            if Engine.Snap.Has(hwnd)
                Engine.Snap[hwnd].Touched := true

            ; a window with a captured mouse: the mouse is free while the window is moved (or the move is stopped)
            if MouseCapIs(hwnd)
                MouseCapDragStart(hwnd, r)

            if (prog.LiveResize && prog.Enabled && !Cfg.Paused)
                SetTimer(LiveDragStart.Bind(hwnd, prog, r), -1)
        }

        return
    }

    if (event = 0x000B)                 ; EVENT_SYSTEM_MOVESIZEEND
    {
        if MouseCapIs(hwnd)
            SetTimer(MouseCapDragEnd, -80)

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
