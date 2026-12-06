#Requires AutoHotkey v2.0

;==============================================================================
; Crop - manual selection of the content area (works like a screenshot tool)
;
; The screen is dimmed, the target window's client area is outlined and the mouse
; is confined to it. The user drags a rectangle around the content (e.g. the video
; image in VLC); the selection is shown undimmed. Afterwards it can be fine-tuned
; with the keyboard and accepted with Enter.
;
; What is saved are the margins between the rectangle and the client area
; (left/top/right/bottom in pixels). They stay the same at any window size, just like
; menu, title and control bars do.
;==============================================================================

; Thin rectangular frame (a window with a cut-out center)
class RectFrame
{
    __New(color, thick := 2)
    {
        this.T := thick
        this.G := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 -DPIScale")
        this.G.BackColor := color
        this.Visible := false
    }

    Show(x, y, w, h)
    {
        t := this.T
        w := Max(w, t * 2 + 2)
        h := Max(h, t * 2 + 2)

        outer := DllCall("CreateRectRgn", "Int", 0, "Int", 0, "Int", w, "Int", h, "Ptr")
        inner := DllCall("CreateRectRgn", "Int", t, "Int", t, "Int", w - t, "Int", h - t, "Ptr")
        DllCall("CombineRgn", "Ptr", outer, "Ptr", outer, "Ptr", inner, "Int", 4)   ; RGN_DIFF
        DllCall("DeleteObject", "Ptr", inner)

        if this.Visible
            this.G.Move(x, y, w, h)
        else
        {
            this.G.Show("NoActivate x" x " y" y " w" w " h" h)
            this.Visible := true
        }

        DllCall("SetWindowRgn", "Ptr", this.G.Hwnd, "Ptr", outer, "Int", true)
    }

    Hide()
    {
        if this.Visible
        {
            this.G.Hide()
            this.Visible := false
        }
    }

    Destroy()
    {
        try
            this.G.Destroy()
    }
}

; Briefly highlights an area in green
FlashRect(x, y, w, h, ms := 1300)
{
    UI.Init()

    f := RectFrame(UI.Hex(UI.OK), 4)
    f.Show(x, y, w, h)
    SetTimer(() => f.Destroy(), -ms)
}

; Crosshair cursor over the selection overlay windows
CropSetCursor(wParam, lParam, msg, hwnd)
{
    if (hwnd = CropSession.DimHwnd || hwnd = CropSession.CatchHwnd)
    {
        DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", 32515, "Ptr"))   ; IDC_CROSS
        return 1
    }
}

; Hotkey handler used while the selection is active (keeps keys away from the target app)
CropKey(name, *)
{
    CropSession.Keys.Push(name)
}


class CropSession
{
    static DimHwnd := 0
    static CatchHwnd := 0
    static Keys := []

    ; hwnd: target window
    __New(hwnd)
    {
        UI.Init()

        this.Hwnd := hwnd
        this.Cli := ClientRect(hwnd)
        this.Rect := 0                 ; current selection {x1, y1, x2, y2} in screen coordinates
        this.LastHole := ""
        this.Active := false

        this.VX := SysGet(76)
        this.VY := SysGet(77)
        this.VW := SysGet(78)
        this.VH := SysGet(79)
    }

    ;--------------------------------------------------------------------------
    ; Builds all overlay windows
    ;--------------------------------------------------------------------------
    Build()
    {
        cli := this.Cli

        ; dimming layer over all monitors (gets a hole where the selection is)
        this.Dim := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +E0x80000 -DPIScale")
        this.Dim.BackColor := "000000"
        this.Dim.Show("NoActivate x" this.VX " y" this.VY " w" this.VW " h" this.VH)
        DllCall("SetLayeredWindowAttributes", "Ptr", this.Dim.Hwnd, "UInt", 0, "UChar", 110, "UInt", 2)
        CropSession.DimHwnd := this.Dim.Hwnd

        ; outline of the allowed area (the target's client area)
        this.Outline := RectFrame(UI.Hex(UI.MUTED), 2)
        this.Outline.Show(cli.X, cli.Y, cli.W, cli.H)

        ; nearly invisible layer over the selection: it catches mouse clicks, so a click
        ; inside the "hole" never reaches the target application
        this.Catcher := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +E0x80000 -DPIScale")
        this.Catcher.BackColor := "000000"
        this.Catcher.Show("NoActivate x" cli.X " y" cli.Y " w1 h1")
        DllCall("SetLayeredWindowAttributes", "Ptr", this.Catcher.Hwnd, "UInt", 0, "UChar", 1, "UInt", 2)
        CropSession.CatchHwnd := this.Catcher.Hwnd

        this.Frame := RectFrame(UI.Hex(UI.ACCENT), 2)

        ; instructions at the top of the target's monitor
        mon := MonitorInfo(this.Hwnd)
        this.Help := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 -DPIScale")
        this.Help.BackColor := UI.Hex(UI.CARD)
        this.Help.MarginX := UI.S(24)
        this.Help.MarginY := UI.S(12)
        this.Help.SetFont("s12 c" UI.Hex(UI.TEXT), "Segoe UI")
        this.HelpText := this.Help.AddText("Center r2 w" UI.S(820), "")
        this.SetHelp("CropHelp")
        this.Help.Show("NoActivate AutoSize x-32000 y-32000")
        this.Help.GetPos(, , &hw, &hh)
        this.Help.Move(mon.L + (mon.R - mon.L - hw) // 2, mon.T + UI.S(30))
        ApplyRounded(this.Help.Hwnd, hw, hh, UI.S(14))

        ; size label next to the selection
        this.Info := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 -DPIScale")
        this.Info.BackColor := UI.Hex(UI.ACCENT)
        this.Info.MarginX := UI.S(8)
        this.Info.MarginY := UI.S(4)
        this.Info.SetFont("s10 bold cFFFFFF", "Segoe UI")
        this.InfoText := this.Info.AddText("Center w" UI.S(150), "")
        this.InfoShown := false
    }

    SetHelp(key)
    {
        this.HelpText.Text := Tx(key)
    }

    ;--------------------------------------------------------------------------
    ; Keyboard capture while active (Enter/Space/Esc/arrows must not reach the target app)
    ;--------------------------------------------------------------------------
    HookKeys(on)
    {
        CropSession.Keys := []

        for name in ["Escape", "Enter", "NumpadEnter", "Space", "Left", "Right", "Up", "Down"]
        {
            try
                Hotkey("*" name, CropKey.Bind(name), on ? "On" : "Off")
        }
    }

    ;--------------------------------------------------------------------------
    ; Display: frame, undimmed hole, size label
    ;--------------------------------------------------------------------------
    UpdateView()
    {
        r := this.Rect

        if !IsObject(r)
            return

        x := r.x1
        y := r.y1
        w := r.x2 - r.x1
        h := r.y2 - r.y1

        this.Frame.Show(x, y, w, h)
        this.Catcher.Move(x, y, Max(1, w), Max(1, h))

        key := x "|" y "|" w "|" h

        if (key != this.LastHole)
        {
            this.LastHole := key

            full := DllCall("CreateRectRgn", "Int", 0, "Int", 0, "Int", this.VW, "Int", this.VH, "Ptr")
            hole := DllCall("CreateRectRgn", "Int", x - this.VX, "Int", y - this.VY
                , "Int", x - this.VX + w, "Int", y - this.VY + h, "Ptr")
            DllCall("CombineRgn", "Ptr", full, "Ptr", full, "Ptr", hole, "Int", 4)     ; RGN_DIFF
            DllCall("DeleteObject", "Ptr", hole)
            DllCall("SetWindowRgn", "Ptr", this.Dim.Hwnd, "Ptr", full, "Int", true)
        }

        this.InfoText.Text := w " × " h

        if !this.InfoShown
        {
            this.Info.Show("NoActivate AutoSize x" x " y" y)
            this.InfoShown := true
        }

        this.Info.Move(x, Max(this.VY, y - UI.S(34)))
    }

    ; Removes the selection (back to the fully dimmed state)
    ClearSelection()
    {
        this.Rect := 0
        this.LastHole := ""
        this.Frame.Hide()
        this.Catcher.Move(this.Cli.X, this.Cli.Y, 1, 1)

        full := DllCall("CreateRectRgn", "Int", 0, "Int", 0, "Int", this.VW, "Int", this.VH, "Ptr")
        DllCall("SetWindowRgn", "Ptr", this.Dim.Hwnd, "Ptr", full, "Int", true)

        if this.InfoShown
        {
            this.Info.Hide()
            this.InfoShown := false
        }
    }

    ;--------------------------------------------------------------------------
    ; Waits for the next user action: "press" (mouse down), "accept", "cancel"
    ;--------------------------------------------------------------------------
    WaitAction()
    {
        Loop
        {
            if (GetKeyState("RButton", "P"))
                return "cancel"

            if GetKeyState("LButton", "P")
                return "press"

            while (CropSession.Keys.Length > 0)
            {
                k := CropSession.Keys.RemoveAt(1)

                if (k = "Escape")
                    return "cancel"

                if (IsObject(this.Rect) && (k = "Enter" || k = "NumpadEnter" || k = "Space"))
                    return "accept"

                if (IsObject(this.Rect) && (k = "Left" || k = "Right" || k = "Up" || k = "Down"))
                    this.Nudge(k)
            }

            Sleep(10)
        }
    }

    ; Arrow keys: move the selection; with Ctrl change its size; Shift = 10 pixels
    Nudge(key)
    {
        r := this.Rect
        cli := this.Cli
        step := GetKeyState("Shift", "P") ? 10 : 1
        dx := (key = "Left") ? -step : (key = "Right") ? step : 0
        dy := (key = "Up") ? -step : (key = "Down") ? step : 0

        if GetKeyState("Ctrl", "P")
        {
            r.x2 := Clamp(r.x2 + dx, r.x1 + 40, cli.X + cli.W)
            r.y2 := Clamp(r.y2 + dy, r.y1 + 40, cli.Y + cli.H)
        }
        else
        {
            w := r.x2 - r.x1
            h := r.y2 - r.y1
            nx := Clamp(r.x1 + dx, cli.X, cli.X + cli.W - w)
            ny := Clamp(r.y1 + dy, cli.Y, cli.Y + cli.H - h)
            r.x1 := nx
            r.y1 := ny
            r.x2 := nx + w
            r.y2 := ny + h
        }

        this.UpdateView()
    }

    ;--------------------------------------------------------------------------
    ; Drag a rectangle. Returns false if cancelled with Esc.
    ;--------------------------------------------------------------------------
    Drag()
    {
        cli := this.Cli
        snap := UI.S(8)

        CursorPos(&sx, &sy)
        this.Rect := {x1: sx, y1: sy, x2: sx, y2: sy}

        while GetKeyState("LButton", "P")
        {
            while (CropSession.Keys.Length > 0)
            {
                if (CropSession.Keys.RemoveAt(1) = "Escape")
                    return false
            }

            CursorPos(&cx, &cy)

            x1 := Min(sx, cx)
            x2 := Max(sx, cx)
            y1 := Min(sy, cy)
            y2 := Max(sy, cy)

            ; snap to the edges of the client area
            if (Abs(x1 - cli.X) <= snap)
                x1 := cli.X

            if (Abs(y1 - cli.Y) <= snap)
                y1 := cli.Y

            if (Abs(x2 - (cli.X + cli.W)) <= snap)
                x2 := cli.X + cli.W

            if (Abs(y2 - (cli.Y + cli.H)) <= snap)
                y2 := cli.Y + cli.H

            this.Rect := {x1: x1, y1: y1, x2: x2, y2: y2}
            this.UpdateView()
            Sleep(8)
        }

        return true
    }

    ;--------------------------------------------------------------------------
    ; Runs the whole selection. Returns {L, T, R, B} (screen coordinates) or 0 if cancelled.
    ;--------------------------------------------------------------------------
    Run()
    {
        if !this.Cli
            return 0

        confine := Buffer(16, 0)
        NumPut("Int", this.Cli.X, "Int", this.Cli.Y
            , "Int", this.Cli.X + this.Cli.W, "Int", this.Cli.Y + this.Cli.H, confine)

        result := 0

        try
        {
            this.Build()
            this.HookKeys(true)
            OnMessage(0x20, CropSetCursor)

            ; keep the mouse inside the target window's client area
            DllCall("ClipCursor", "Ptr", confine)

            Loop
            {
                action := this.WaitAction()

                if (action = "cancel")
                    break

                if (action = "accept")
                {
                    r := this.Rect
                    result := {L: r.x1, T: r.y1, R: r.x2, B: r.y2}
                    break
                }

                ; "press": start a new rectangle
                if !this.Drag()
                    break

                r := this.Rect

                if (r.x2 - r.x1 < 40 || r.y2 - r.y1 < 40)
                {
                    this.ClearSelection()
                    this.SetHelp("CropHelp")
                    continue
                }

                this.SetHelp("CropHelpConfirm")
            }
        }
        finally
        {
            DllCall("ClipCursor", "Ptr", 0)
            OnMessage(0x20, CropSetCursor, 0)
            this.HookKeys(false)
            CropSession.DimHwnd := 0
            CropSession.CatchHwnd := 0
            this.Free()
        }

        KeyWait("RButton", "T1")
        return result
    }

    Free()
    {
        for name in ["Info", "Help", "Catcher", "Dim"]
        {
            if this.HasOwnProp(name)
            {
                try
                    this.%name%.Destroy()
            }
        }

        for name in ["Frame", "Outline"]
        {
            if this.HasOwnProp(name)
                this.%name%.Destroy()
        }
    }
}


; Starts the manual selection for a program (hwnd optional)
StartManualCrop(prog, hwnd := 0)
{
    global Cfg, SettingsGui

    if !hwnd
        hwnd := FindMainWindow(prog.Name)

    if !hwnd
    {
        ShowStatus(Tx("CropNotRunning", DisplayProgramName(prog.Name)))
        return false
    }

    Cfg.Selecting := true
    hidSettings := false
    sel := 0

    if IsObject(SettingsGui)
    {
        try
        {
            SettingsGui.Hide()
            hidSettings := true
        }
    }

    try
    {
        try
        {
            if (WinGetMinMax("ahk_id " hwnd) = -1)
                WinRestore("ahk_id " hwnd)

            WinActivate("ahk_id " hwnd)
            WinWaitActive("ahk_id " hwnd, , 1)
        }

        if !DllCall("IsWindow", "Ptr", hwnd)
            return false

        KeyWait("LButton", "T2")
        Sleep(250)

        sel := CropSession(hwnd).Run()
    }
    finally
    {
        Cfg.Selecting := false

        if hidSettings
        {
            try
                SettingsGui.Show()
        }
    }

    if !IsObject(sel)
    {
        ShowStatus(Tx("CropCancelled"))
        return false
    }

    cli := ClientRect(hwnd)

    if !cli
        return false

    ; limit the selection to the client area
    l := Max(sel.L, cli.X)
    t := Max(sel.T, cli.Y)
    r := Min(sel.R, cli.X + cli.W)
    b := Min(sel.B, cli.Y + cli.H)

    if (r - l < 40 || b - t < 40)
    {
        ShowStatus(Tx("CropOutside"))
        return false
    }

    ; Save the manual crop. The saved automatic detection is kept untouched, so the user
    ; can switch between "Auto" and "Manual" at any time without losing either one.
    prog.Area := "CLIENT"
    prog.CropMode := "MANUAL"
    prog.ManualSet := true
    prog.CropL := l - cli.X
    prog.CropT := t - cli.Y
    prog.CropR := (cli.X + cli.W) - r
    prog.CropB := (cli.Y + cli.H) - b

    Viewport.ResetCache()
    QueueSave()

    ShowStatus(Tx("CropSaved", r - l, b - t))
    FlashRect(l, t, r - l, b - t)

    ; apply the aspect ratio with the new area right away
    Engine.Checked.Clear()
    SetTimer(ScanWindows.Bind(true), -300)

    SettingsRefresh()
    return true
}
