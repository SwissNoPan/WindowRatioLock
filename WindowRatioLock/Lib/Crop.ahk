#Requires AutoHotkey v2.0

;==============================================================================
; Crop - manual selection of the content area (works like a screenshot tool)
;
; The tool opens with the area that is currently used (saved manual crop, saved or
; detected automatic area). The screen is dimmed, the target window's client area is
; outlined and the selection is shown undimmed with 8 handles:
;   - drag a corner or an edge   -> resize
;   - drag inside the selection  -> move
;   - drag anywhere else         -> draw a new rectangle
;   - arrow keys                 -> fine-tune (Ctrl = resize, Shift = 10 px)
;   - panel at the top           -> type exact pixel values; shows what is selected;
;                                   always stays on top; drag a free area to move it
; Enter / "Accept" saves, Esc / "Cancel" aborts. While dragging, the mouse is confined
; to the target window.
;
; What is saved are the margins between the rectangle and the client area
; (left/top/right/bottom in pixels). They stay the same at any window size, just like
; menu, title and control bars do.
;==============================================================================

; Thin rectangular frame (a window with a cut-out center), optionally with 8 handles
class RectFrame
{
    __New(color, thick := 2, handles := false)
    {
        this.T := thick
        this.Handles := handles
        this.M := handles ? UI.S(6) : 0          ; extra margin so the handles fit in the window
        this.G := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 -DPIScale")
        this.G.BackColor := color
        this.Visible := false
    }

    Show(x, y, w, h)
    {
        t := this.T
        m := this.M
        w := Max(w, t * 2 + 2)
        h := Max(h, t * 2 + 2)

        outer := DllCall("CreateRectRgn", "Int", m, "Int", m, "Int", m + w, "Int", m + h, "Ptr")
        inner := DllCall("CreateRectRgn", "Int", m + t, "Int", m + t, "Int", m + w - t, "Int", m + h - t, "Ptr")
        DllCall("CombineRgn", "Ptr", outer, "Ptr", outer, "Ptr", inner, "Int", 4)   ; RGN_DIFF
        DllCall("DeleteObject", "Ptr", inner)

        if this.Handles
        {
            hs := UI.S(5)
            midX := (w >= UI.S(50))
            midY := (h >= UI.S(50))

            for px in [0, 1, 2]
            {
                for py in [0, 1, 2]
                {
                    if (px = 1 && py = 1)
                        continue

                    if (px = 1 && !midX)
                        continue

                    if (py = 1 && !midY)
                        continue

                    cx := m + px * w // 2
                    cy := m + py * h // 2
                    hr := DllCall("CreateRectRgn", "Int", cx - hs, "Int", cy - hs, "Int", cx + hs, "Int", cy + hs, "Ptr")
                    DllCall("CombineRgn", "Ptr", outer, "Ptr", outer, "Ptr", hr, "Int", 2)   ; RGN_OR
                    DllCall("DeleteObject", "Ptr", hr)
                }
            }
        }

        if this.Visible
            this.G.Move(x - m, y - m, w + 2 * m, h + 2 * m)
        else
        {
            this.G.Show("NoActivate x" (x - m) " y" (y - m) " w" (w + 2 * m) " h" (h + 2 * m))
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

; Cursor over the selection overlay: sizing arrows on handles, move cursor inside, crosshair outside
CropSetCursor(wParam, lParam, msg, hwnd)
{
    s := CropSession.Current

    if !IsObject(s)
        return

    ; Panel: the free areas (not buttons / fields) can be dragged -> move cursor
    if (s.Panel && hwnd = s.Panel.Hwnd)
    {
        if (wParam = s.Panel.Hwnd)
        {
            DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", 32646, "Ptr"))     ; IDC_SIZEALL
            return 1
        }

        return
    }

    if (hwnd != s.DimH && hwnd != s.CatchH && hwnd != s.FrameH)
        return

    CursorPos(&x, &y)
    mode := s.HitMode(x, y)
    id := 32515                                  ; IDC_CROSS

    if (mode = 0)
        id := 32646                              ; IDC_SIZEALL
    else if (mode > 0)
    {
        if (mode = 1 || mode = 4)
            id := 32644                          ; IDC_SIZEWE
        else if (mode = 2 || mode = 8)
            id := 32645                          ; IDC_SIZENS
        else if (mode = 3 || mode = 12)
            id := 32642                          ; IDC_SIZENWSE
        else
            id := 32643                          ; IDC_SIZENESW
    }

    DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", id, "Ptr"))
    return 1
}

; Hotkey handler used while the selection is active (keeps keys away from the target app)
CropKey(name, *)
{
    CropSession.Keys.Push(name)
}

; Arrow keys and Space only act on the selection while the panel is NOT focused
; (inside the panel's input fields they must keep their normal meaning)
CropHotIfB(*)
{
    return !CropSession.PanelActive()
}

; Static parts of the panel: title, help text, field labels and field backgrounds
DrawCropPanel(cv)
{
    cv.Text(Tx("CropManual"), 20, 10, 400, 26, UI.TEXT, 15, true)
    cv.Text(Tx("CropHelp"), 20, 40, 872, 34, UI.MUTED, 11.5, false, 0, true)

    labels := [Tx("CropLeft"), Tx("CropTop"), Tx("CropWidth"), Tx("CropHeight")]

    for i, text in labels
    {
        x := 20 + (i - 1) * 114
        cv.Text(text, x + 4, 78, 100, 16, UI.MUTED, 11)
        cv.RRect(x, 96, 104, 36, 10, UI.FIELD)
    }
}

class CropSession
{
    static Current := 0
    static Keys := []

    __New(hwnd, prog)
    {
        UI.Init()

        this.Hwnd := hwnd
        this.Prog := prog
        this.Cli := ClientRect(hwnd)
        this.Rect := 0                 ; selection {x1, y1, x2, y2} in screen coordinates
        this.LastHole := ""
        this.Pending := ""             ; "accept" / "cancel" set by buttons or keys
        this.Panel := 0
        this.Edits := []
        this.LastRaise := 0
        this.FieldTimer := ObjBindMethod(this, "ApplyFields")

        this.VX := SysGet(76)
        this.VY := SysGet(77)
        this.VW := SysGet(78)
        this.VH := SysGet(79)
    }

    static PanelActive()
    {
        s := CropSession.Current

        if (!IsObject(s) || !s.Panel)
            return false

        ; arrow keys / Space keep their normal meaning only while an input field has the focus
        focus := DllCall("GetFocus", "Ptr")

        if !focus
            return false

        for ed in s.Edits
        {
            if (ed.Hwnd = focus)
                return true
        }

        return false
    }

    SetPending(value, *)
    {
        this.Pending := value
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
        this.DimH := this.Dim.Hwnd

        ; outline of the allowed area (the target's client area)
        this.Outline := RectFrame(UI.Hex(UI.MUTED), 2)
        this.Outline.Show(cli.X, cli.Y, cli.W, cli.H)

        ; nearly invisible layer over the selection: it catches mouse clicks, so a click
        ; inside the "hole" never reaches the target application
        this.Catcher := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +E0x80000 -DPIScale")
        this.Catcher.BackColor := "000000"
        this.Catcher.Show("NoActivate x" cli.X " y" cli.Y " w1 h1")
        DllCall("SetLayeredWindowAttributes", "Ptr", this.Catcher.Hwnd, "UInt", 0, "UChar", 1, "UInt", 2)
        this.CatchH := this.Catcher.Hwnd

        this.Frame := RectFrame(UI.Hex(UI.ACCENT), 2, true)
        this.FrameH := this.Frame.G.Hwnd

        this.BuildPanel()
    }

    ; Floating panel: title, help text, exact pixel fields, ratio of the selection,
    ; "Whole window", Accept and Cancel
    BuildPanel()
    {
        mon := MonitorInfo(this.Hwnd)

        g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale")
        g.BackColor := UI.Hex(UI.BG)
        g.MarginX := 0
        g.MarginY := 0
        g.SetFont("s10 c" UI.Hex(UI.TEXT), "Segoe UI")
        this.Panel := g

        this.Card := UI.MakeCard(g, 0, 0, 912, 148, "", DrawCropPanel)

        editOpt := " Number Limit5 Center -E0x200 Background" UI.Hex(UI.FIELD) " c" UI.Hex(UI.TEXT)
        this.Edits := []

        Loop 4
        {
            x := 20 + (A_Index - 1) * 114
            ed := g.AddEdit(UI.Pos(x + 10, 102, 84, 24) editOpt, "")
            ed.SetFont("s11 bold", "Segoe UI")
            ed.OnEvent("Change", ObjBindMethod(this, "OnField"))
            this.Edits.Push(ed)
        }

        this.RatioInfo := UILabel(g, 480, 100, 140, 28)
        this.BtnAll := UIButton(g, 712, 10, 180, 30, Tx("CropSelectAll"), ObjBindMethod(this, "SelectAll"), "ghost")
        this.BtnAccept := UIButton(g, 636, 96, 124, 36, Tx("CropAccept"), ObjBindMethod(this, "SetPending", "accept"), "accent")
        this.BtnCancel := UIButton(g, 768, 96, 124, 36, Tx("CropCancelBtn"), ObjBindMethod(this, "SetPending", "cancel"), "ghost")

        g.Show("NoActivate x-32000 y-32000 w" UI.S(912) " h" UI.S(148))
        g.GetPos(, , &pw, &ph)
        g.Move(mon.L + (mon.R - mon.L - pw) // 2, mon.T + UI.S(20))
        ApplyRounded(g.Hwnd, pw, ph, UI.S(14))
    }

    ; Keeps the panel above all other overlay windows
    RaisePanel()
    {
        ; HWND_TOPMOST = -1; SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE
        DllCall("SetWindowPos", "Ptr", this.Panel.Hwnd, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
    }

    ; Makes sure the panel is the topmost window. Something else may have moved above it
    ; (one of our own overlays after a click, the taskbar, another always-on-top window);
    ; the dimming layer over the panel would gray it out and swallow the mouse clicks.
    ; Cheap enough to be called from every wait loop (throttled).
    KeepPanelOnTop(force := false)
    {
        if (!force && A_TickCount - this.LastRaise < 120)
            return

        this.LastRaise := A_TickCount

        try
        {
            pan := this.Panel.Hwnd

            ; GW_HWNDPREV = 3: is any window above the panel?
            if DllCall("GetWindow", "Ptr", pan, "UInt", 3, "Ptr")
                this.RaisePanel()
        }
    }

    ; The panel can be moved by dragging any free area of it (not the buttons / input fields)
    DragPanel()
    {
        g := this.Panel
        g.GetPos(&px, &py, &pw, &ph)
        CursorPos(&sx, &sy)
        keep := UI.S(80)

        while GetKeyState("LButton", "P")
        {
            CursorPos(&cx, &cy)

            ; always leave a part of the panel on the screen
            nx := Clamp(px + cx - sx, this.VX - pw + keep, this.VX + this.VW - keep)
            ny := Clamp(py + cy - sy, this.VY, this.VY + this.VH - UI.S(40))

            g.Move(nx, ny)
            this.KeepPanelOnTop()
            Sleep(8)
        }

        this.RaisePanel()
    }

    ; Is the control under the mouse one of the panel's input fields?
    OverEdit()
    {
        MouseGetPos(, , , &ctrl, 2)

        for ed in this.Edits
        {
            if (ed.Hwnd = ctrl)
                return true
        }

        return false
    }

    ; Selects the complete window content (the whole client area)
    SelectAll(*)
    {
        cli := this.Cli
        this.Rect := {x1: cli.X, y1: cli.Y, x2: cli.X + cli.W, y2: cli.Y + cli.H}
        this.UpdateView()
    }

    ;--------------------------------------------------------------------------
    ; Keyboard capture while active (Enter/Space/Esc/arrows must not reach the target app)
    ;--------------------------------------------------------------------------
    HookKeys(on)
    {
        CropSession.Keys := []

        HotIf()

        for name in ["Escape", "Enter", "NumpadEnter"]
        {
            try
                Hotkey("*" name, CropKey.Bind(name), on ? "On" : "Off")
        }

        HotIf(CropHotIfB)

        for name in ["Space", "Left", "Right", "Up", "Down"]
        {
            try
                Hotkey("*" name, CropKey.Bind(name), on ? "On" : "Off")
        }

        HotIf()
    }

    ;--------------------------------------------------------------------------
    ; Display: frame with handles, undimmed hole, input fields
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

        this.UpdateFields()
    }

    ; Shows the selection in the panel (the field being edited is left alone)
    UpdateFields()
    {
        r := this.Rect
        cli := this.Cli
        vals := [r.x1 - cli.X, r.y1 - cli.Y, r.x2 - r.x1, r.y2 - r.y1]
        focus := DllCall("GetFocus", "Ptr")

        for i, ed in this.Edits
        {
            if (ed.Hwnd != focus && ed.Value != vals[i])
                ed.Value := vals[i]
        }

        this.RatioInfo.Set("≈ " Format("{:.2f}", (r.x2 - r.x1) / (r.y2 - r.y1)) " : 1")
    }

    ; An input field changed -> apply the typed values shortly afterwards
    OnField(*)
    {
        SetTimer(this.FieldTimer, -250)
    }

    ; Applies the typed pixel values (relative to the client area) to the selection
    ApplyFields(*)
    {
        SetTimer(this.FieldTimer, 0)

        cli := this.Cli
        v := []

        for ed in this.Edits
        {
            if !RegExMatch(ed.Value, "^\d{1,5}$")
                return

            v.Push(Integer(ed.Value))
        }

        w := Clamp(v[3], 40, cli.W)
        h := Clamp(v[4], 40, cli.H)
        x := Clamp(v[1], 0, cli.W - w)
        y := Clamp(v[2], 0, cli.H - h)

        r := this.Rect

        if (r.x1 = cli.X + x && r.y1 = cli.Y + y && r.x2 = cli.X + x + w && r.y2 = cli.Y + y + h)
            return

        this.Rect := {x1: cli.X + x, y1: cli.Y + y, x2: cli.X + x + w, y2: cli.Y + y + h}
        this.UpdateView()
    }

    ; Is the mouse over our panel? (rectangle test - does not depend on window stacking)
    OverPanel()
    {
        CursorPos(&x, &y)
        this.Panel.GetPos(&px, &py, &pw, &ph)
        return (x >= px && x < px + pw && y >= py && y < py + ph)
    }

    ; Which panel button is under the screen point? "accept" / "cancel" / "all" / ""
    ; The buttons are hit-tested here instead of relying on click events, so they also work
    ; right after the selection was dragged with the mouse.
    ButtonAt(x, y)
    {
        pt := Buffer(8, 0)
        DllCall("ClientToScreen", "Ptr", this.Panel.Hwnd, "Ptr", pt)
        ox := NumGet(pt, 0, "Int")
        oy := NumGet(pt, 4, "Int")

        for item in [["accept", this.BtnAccept], ["cancel", this.BtnCancel], ["all", this.BtnAll]]
        {
            item[2].Ctrl.GetPos(&bx, &by, &bw, &bh)

            if (x >= ox + bx && x < ox + bx + bw && y >= oy + by && y < oy + by + bh)
                return item[1]
        }

        return ""
    }

    ;--------------------------------------------------------------------------
    ; What would a mouse press at (x, y) do?
    ;   -1 = draw a new rectangle, 0 = move, 1..15 = resize (bits: 1 left, 2 top, 4 right, 8 bottom)
    ;--------------------------------------------------------------------------
    HitMode(x, y)
    {
        r := this.Rect

        if !IsObject(r)
            return -1

        tol := UI.S(9)
        inX := (x >= r.x1 - tol && x <= r.x2 + tol)
        inY := (y >= r.y1 - tol && y <= r.y2 + tol)
        mask := 0

        if inY
        {
            dl := Abs(x - r.x1)
            dr := Abs(x - r.x2)

            if (dl <= tol && dl <= dr)
                mask |= 1
            else if (dr <= tol)
                mask |= 4
        }

        if inX
        {
            dt := Abs(y - r.y1)
            db := Abs(y - r.y2)

            if (dt <= tol && dt <= db)
                mask |= 2
            else if (db <= tol)
                mask |= 8
        }

        if mask
            return mask

        if (x > r.x1 && x < r.x2 && y > r.y1 && y < r.y2)
            return 0

        return -1
    }

    ;--------------------------------------------------------------------------
    ; Waits for the next user action: "press" (mouse down), "accept" or "cancel"
    ;--------------------------------------------------------------------------
    WaitAction()
    {
        Loop
        {
            this.KeepPanelOnTop()

            if (this.Pending != "")
            {
                p := this.Pending
                this.Pending := ""

                if (p = "accept")
                    this.ApplyFields()

                return p
            }

            if (GetKeyState("RButton", "P") && !this.OverPanel())
                return "cancel"

            if GetKeyState("LButton", "P")
            {
                if this.OverPanel()
                {
                    CursorPos(&px, &py)
                    b := this.ButtonAt(px, py)

                    ; free area of the panel -> move the panel
                    if (b = "" && !this.OverEdit())
                    {
                        this.DragPanel()
                        continue
                    }

                    ; wait for the release (the panel's input fields handle themselves)
                    while (GetKeyState("LButton", "P") && this.Pending = "")
                    {
                        this.KeepPanelOnTop()
                        Sleep(10)
                    }

                    ; a button counts when the mouse is still over it on release
                    if (b != "")
                    {
                        CursorPos(&rx, &ry)

                        if (this.ButtonAt(rx, ry) = b)
                        {
                            if (b = "all")
                                this.SelectAll()
                            else
                                this.Pending := b
                        }
                    }

                    continue
                }

                return "press"
            }

            while (CropSession.Keys.Length > 0)
            {
                k := CropSession.Keys.RemoveAt(1)

                if (k = "Escape")
                    return "cancel"

                if (k = "Enter" || k = "NumpadEnter" || k = "Space")
                {
                    this.ApplyFields()
                    return "accept"
                }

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
    ; A mouse press on the overlay: resize / move / draw (mouse confined to the window)
    ;--------------------------------------------------------------------------
    HandlePress()
    {
        cli := this.Cli
        CursorPos(&sx, &sy)
        tol := UI.S(10)

        ; a press outside the target window does nothing
        if (sx < cli.X - tol || sx > cli.X + cli.W + tol || sy < cli.Y - tol || sy > cli.Y + cli.H + tol)
        {
            while GetKeyState("LButton", "P")
            {
                this.KeepPanelOnTop()
                Sleep(10)
            }

            return
        }

        mode := this.HitMode(sx, sy)

        confine := Buffer(16, 0)
        NumPut("Int", cli.X, "Int", cli.Y, "Int", cli.X + cli.W, "Int", cli.Y + cli.H, confine)

        ; keep the mouse inside the target window while dragging
        DllCall("ClipCursor", "Ptr", confine)

        try
            this.DragMode(mode, sx, sy)
        finally
            DllCall("ClipCursor", "Ptr", 0)
    }

    DragMode(mode, sx, sy)
    {
        cli := this.Cli
        snap := UI.S(8)
        minSize := 40
        r0 := this.Rect
        start := {x1: r0.x1, y1: r0.y1, x2: r0.x2, y2: r0.y2}
        right := cli.X + cli.W
        bottom := cli.Y + cli.H

        while GetKeyState("LButton", "P")
        {
            while (CropSession.Keys.Length > 0)
            {
                if (CropSession.Keys.RemoveAt(1) = "Escape")
                {
                    this.Pending := "cancel"
                    return
                }
            }

            CursorPos(&cx, &cy)
            dx := cx - sx
            dy := cy - sy
            x1 := start.x1
            y1 := start.y1
            x2 := start.x2
            y2 := start.y2

            if (mode = -1)
            {
                x1 := Clamp(Min(sx, cx), cli.X, right)
                x2 := Clamp(Max(sx, cx), cli.X, right)
                y1 := Clamp(Min(sy, cy), cli.Y, bottom)
                y2 := Clamp(Max(sy, cy), cli.Y, bottom)
            }
            else if (mode = 0)
            {
                w := start.x2 - start.x1
                h := start.y2 - start.y1
                x1 := Clamp(start.x1 + dx, cli.X, right - w)
                y1 := Clamp(start.y1 + dy, cli.Y, bottom - h)

                ; snap the whole rectangle to the window edges
                if (Abs(x1 - cli.X) <= snap)
                    x1 := cli.X
                else if (Abs(x1 + w - right) <= snap)
                    x1 := right - w

                if (Abs(y1 - cli.Y) <= snap)
                    y1 := cli.Y
                else if (Abs(y1 + h - bottom) <= snap)
                    y1 := bottom - h

                x2 := x1 + w
                y2 := y1 + h
            }
            else
            {
                if (mode & 1)
                    x1 := Clamp(start.x1 + dx, cli.X, start.x2 - minSize)

                if (mode & 4)
                    x2 := Clamp(start.x2 + dx, start.x1 + minSize, right)

                if (mode & 2)
                    y1 := Clamp(start.y1 + dy, cli.Y, start.y2 - minSize)

                if (mode & 8)
                    y2 := Clamp(start.y2 + dy, start.y1 + minSize, bottom)

                ; snap the moved edges to the window edges
                if ((mode & 1) && Abs(x1 - cli.X) <= snap)
                    x1 := cli.X

                if ((mode & 4) && Abs(x2 - right) <= snap)
                    x2 := right

                if ((mode & 2) && Abs(y1 - cli.Y) <= snap)
                    y1 := cli.Y

                if ((mode & 8) && Abs(y2 - bottom) <= snap)
                    y2 := bottom
            }

            if (mode = -1)
            {
                ; snap a freshly drawn rectangle to the window edges
                if (Abs(x1 - cli.X) <= snap)
                    x1 := cli.X

                if (Abs(y1 - cli.Y) <= snap)
                    y1 := cli.Y

                if (Abs(x2 - right) <= snap)
                    x2 := right

                if (Abs(y2 - bottom) <= snap)
                    y2 := bottom
            }

            this.Rect := {x1: x1, y1: y1, x2: x2, y2: y2}
            this.UpdateView()
            this.KeepPanelOnTop()
            Sleep(8)
        }

        ; a freshly drawn rectangle that is too small is dropped (keep the previous selection)
        r := this.Rect

        if (mode = -1 && (r.x2 - r.x1 < minSize || r.y2 - r.y1 < minSize))
        {
            this.Rect := start
            this.UpdateView()
        }
    }

    ;--------------------------------------------------------------------------
    ; Runs the whole selection. Returns {L, T, R, B} (screen coordinates) or 0 if cancelled.
    ;--------------------------------------------------------------------------
    Run()
    {
        if !this.Cli
            return 0

        CropSession.Current := this
        result := 0

        try
        {
            this.Build()
            this.HookKeys(true)
            OnMessage(0x20, CropSetCursor)

            ; start with the area that is currently in use, so the user sees what is selected
            ia := Viewport.InitialArea(this.Hwnd, this.Prog, this.Cli)
            cli := this.Cli
            x1 := Clamp(ia.X, cli.X, cli.X + cli.W - 40)
            y1 := Clamp(ia.Y, cli.Y, cli.Y + cli.H - 40)
            x2 := Clamp(ia.X + ia.W, x1 + 40, cli.X + cli.W)
            y2 := Clamp(ia.Y + ia.H, y1 + 40, cli.Y + cli.H)
            this.Rect := {x1: x1, y1: y1, x2: x2, y2: y2}
            this.UpdateView()
            this.RaisePanel()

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

                this.HandlePress()
                this.KeepPanelOnTop(true)
            }
        }
        finally
        {
            DllCall("ClipCursor", "Ptr", 0)
            OnMessage(0x20, CropSetCursor, 0)
            this.HookKeys(false)
            CropSession.Current := 0
            this.Free()
        }

        KeyWait("RButton", "T1")
        return result
    }

    Free()
    {
        SetTimer(this.FieldTimer, 0)

        for name in ["Panel", "Catcher", "Dim"]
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

        sel := CropSession(hwnd, prog).Run()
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
