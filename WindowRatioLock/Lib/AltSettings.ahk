#Requires AutoHotkey v2.0

;==============================================================================
; Window "Alt functions" (button in the main window, above the shortcut button)
;
; All settings of the system-wide Alt functions: the master switch, move (Alt + drag), resize
; (Alt + wheel), transparency (Ctrl + Alt + wheel), snapping to the screen edges / corners, the
; maximize shortcut and the exceptions. The keys of all of them are also listed in the Hotkeys window
; (without switches, grayed out while a function is off).
;==============================================================================

global AltWinGui := 0
global AWS := 0

; Positions (card-local) of the elements of the two cards
AltL()
{
    return {Top: 20, H: 550
        , Master: 46, SecMove: 96, Drag: 116, Raise: 152, DragAlt: 180, Div1: 228, SecResize: 238
        , Wheel: 260, Step: 296, Edge: 328, Anchor: 360, GlobalPos: 392, Div2: 438, SecTrans: 448
        , Trans: 470, TransStep: 506
        , SecSnap: 46, Cols: 70, Snap0: 90, KeepRatio: 246, Max: 290, Exclude: 328, ExBtn: 370}
}

; Which parts of the Alt area are active: the master switch and the single functions. Everything that
; belongs to an inactive part is grayed out.
AltAreaState()
{
    global Cfg

    master := Cfg.AltFunctions ? true : false
    snap := false

    if master
    {
        for id in ["snapup", "snapdown", "snapleft", "snapright", "snaptl", "snaptr", "snapbl", "snapbr"]
        {
            if Cfg.Hotkeys[id].On
                snap := true
        }
    }

    return {Master: master, Drag: (master && Cfg.Hotkeys["altdrag"].On) ? true : false
        , Wheel: (master && Cfg.Hotkeys["altwheel"].On) ? true : false
        , Trans: (master && Cfg.Hotkeys["alttrans"].On) ? true : false, Snap: snap}
}

OpenAltWindow(*)
{
    global AltWinGui, AWS, Cfg

    if IsObject(AltWinGui)
    {
        try
        {
            AltWinGui.Show()
            return
        }
        catch
            AltWinGui := 0
    }

    UI.Init()

    g := Gui("+AlwaysOnTop -DPIScale", Tx("HK_CardWin"))
    g.BackColor := UI.Hex(UI.BG)
    g.MarginX := 0
    g.MarginY := 0
    g.SetFont("s10 c" UI.Hex(UI.TEXT), "Segoe UI")
    g.OnEvent("Close", CloseAltWindow)
    g.OnEvent("Escape", CloseAltWindow)
    AltWinGui := g
    UI.DarkTitleBar(g.Hwnd, UI.Mode = "DARK")
    ApplyWindowIcon(g.Hwnd)

    L := AltL()
    AWS := {Rows: Map(), Gui: g}

    ;--- left card: move / resize / transparency ----------------------------------------------------
    AWS.CardA := UI.MakeCard(g, 20, L.Top, 540, L.H, Tx("HK_CardMove"), DrawAltCardA)

    ; master switch: the same switch as in the main window
    AWS.Master := UIToggle(g, 20 + 456, L.Top + L.Master + 8, Cfg.AltFunctions, HotkeyMasterToggled)

    AltAddRow(g, "altdrag", L.Drag, 20)
    AWS.Raise := UIToggle(g, 20 + 392, L.Top + L.Raise + 2, Cfg.AltDragRaise, HotkeyRaiseToggled)
    AltAddRow(g, "altdragalt", L.DragAlt, 20)

    AltAddRow(g, "altwheel", L.Wheel, 20)
    AWS.Slider := UISlider(g, 20 + 252, L.Top + L.Step, 272, 2, 20, Cfg.AltWheelStep, HotkeyWheelStep
        , (v) => Round(v) " %", UI.CARD, 54)
    AWS.Edge := UISegmented(g, 20 + 252, L.Top + L.Edge, 272, 30, [Tx("HK_EdgeStop"), Tx("HK_EdgeOther"), Tx("HK_EdgeBeyond")]
        , (Cfg.AltWheelEdge = "STOP") ? 1 : (Cfg.AltWheelEdge = "BEYOND") ? 3 : 2, HotkeyWheelEdge)
    AWS.Anchor := UISegmented(g, 20 + 252, L.Top + L.Anchor, 272, 30, [Tx("TopLeft"), Tx("Center")]
        , (Cfg.AltWheelAnchor = "TOPLEFT") ? 1 : 2, HotkeyWheelAnchor)
    AWS.GlobalPos := UIToggle(g, 20 + 392, L.Top + L.GlobalPos + 4, Cfg.AltWheelGlobalPos, HotkeyGlobalPosToggled)

    AltAddRow(g, "alttrans", L.Trans, 20)
    AWS.TransSlider := UISlider(g, 20 + 252, L.Top + L.TransStep, 272, 1, 20, Cfg.AltTransStep, HotkeyTransStep
        , (v) => Round(v) " %", UI.CARD, 54)

    ;--- right card: snapping / maximize / exceptions -------------------------------------------------
    AWS.CardB := UI.MakeCard(g, 580, L.Top, 540, L.H, Tx("HK_CardSnap"), DrawAltCardB)

    for i, id in ["snapup", "snapdown", "snapleft", "snapright"]
        AltAddCompactRow(g, id, L.Snap0 + (i - 1) * 38, 580, 20)

    for i, id in AltCornerIds()
        AltAddCompactRow(g, id, L.Snap0 + (i - 1) * 38, 580, 276)

    AWS.KeepRatio := UIToggle(g, 580 + 392, L.Top + L.KeepRatio + 4, Cfg.AltSnapKeepRatio, HotkeyKeepRatioToggled)

    AltAddRow(g, "altmax", L.Max, 580)
    AltAddRow(g, "altexclude", L.Exclude, 580)
    AWS.ExBtn := UIButton(g, 580 + 20, L.Top + L.ExBtn, 500, 32, Tx("HK_Exceptions"), OpenAltExceptions, "ghost")

    AltWinApplyState()

    g.Show("Center w" UI.S(1140) " h" UI.S(L.Top + L.H + 20))
}

; A row with a label on the left: key button, on/off switch, reset button
AltAddRow(g, id, localY, cardX)
{
    global Cfg, AWS

    L := AltL()
    y := L.Top + localY
    hk := Cfg.Hotkeys[id]

    row := {Id: id}
    row.KeyBtn := UIButton(g, cardX + 252, y, 132, 32, HotkeyLabel(id), HotkeyRebind.Bind(id), "ghost")
    row.Tgl := UIToggle(g, cardX + 392, y + 4, hk.On, HotkeyToggled.Bind(id))
    row.ResetBtn := UIButton(g, cardX + 446, y, 78, 32, Tx("HK_Reset"), HotkeyReset.Bind(id), "ghost")
    AWS.Rows[id] := row
}

; Compact row (no label: the key shows the arrow): halves and corners
AltAddCompactRow(g, id, localY, cardX, x0)
{
    global Cfg, AWS

    L := AltL()
    y := L.Top + localY
    hk := Cfg.Hotkeys[id]

    row := {Id: id}
    row.KeyBtn := UIButton(g, cardX + x0, y, 126, 32, HotkeyLabel(id), HotkeyRebind.Bind(id), "ghost")
    row.Tgl := UIToggle(g, cardX + x0 + 134, y + 4, hk.On, HotkeyToggled.Bind(id))
    row.ResetBtn := UIButton(g, cardX + x0 + 186, y, 44, 32, "↺", HotkeyReset.Bind(id), "ghost")
    AWS.Rows[id] := row
}

; Left card: the texts of switched-off parts are gray
DrawAltCardA(cv)
{
    L := AltL()
    st := AltAreaState()

    tc := st.Master ? UI.TEXT : UI.MUTED          ; whole Alt area
    dc := st.Drag ? UI.TEXT : UI.MUTED            ; setting of the move
    wc := st.Wheel ? UI.TEXT : UI.MUTED           ; settings of the wheel resize
    rc := st.Trans ? UI.TEXT : UI.MUTED           ; setting of the transparency

    ; master switch banner (the same switch as in the main window)
    cv.RRect(16, L.Master, 508, 40, 10, UI.FIELD)
    cv.Text(Tx("UI_AltFunctions"), 32, L.Master + 9, 400, 22, UI.TEXT, 15, true)

    ; --- move ---
    cv.Text(Tx("HK_SecMove"), 20, L.SecMove, 500, 20, UI.MUTED, 12, true)
    cv.Text(Tx("HK_AltDrag"), 20, L.Drag, 225, 32, tc, 13)
    cv.Text(Tx("HK_AltRaise"), 40, L.Raise, 340, 28, dc, 11.5, false, 0, true)
    cv.Text(Tx("HK_AltDragAlt"), 20, L.DragAlt, 225, 32, dc, 12.5, false, 0, true)

    ; --- resize (separated from the move) ---
    cv.RRect(20, L.Div1, 500, 1, 0.5, UI.BORDER)
    cv.Text(Tx("HK_SecResize"), 20, L.SecResize, 500, 20, UI.MUTED, 12, true)
    cv.Text(Tx("HK_AltWheel"), 20, L.Wheel, 225, 32, tc, 13)
    cv.Text(Tx("HK_WheelStep"), 40, L.Step, 205, 30, wc, 12.5)
    cv.Text(Tx("HK_WheelEdge"), 40, L.Edge, 205, 30, wc, 12.5)
    cv.Text(Tx("HK_WheelAnchor"), 40, L.Anchor, 205, 30, wc, 12.5)
    cv.Text(Tx("HK_WheelGlobalPos"), 40, L.GlobalPos, 340, 32, wc, 11.5, false, 0, true)

    cv.RRect(20, L.Div2, 500, 1, 0.5, UI.BORDER)
    cv.Text(Tx("HK_SecTrans"), 20, L.SecTrans, 500, 20, UI.MUTED, 12, true)
    cv.Text(Tx("HK_AltTrans"), 20, L.Trans, 225, 32, tc, 13)
    cv.Text(Tx("HK_TransStep"), 40, L.TransStep, 205, 30, rc, 12.5)
}

; Right card
DrawAltCardB(cv)
{
    L := AltL()
    st := AltAreaState()

    tc := st.Master ? UI.TEXT : UI.MUTED
    sc := st.Snap ? UI.TEXT : UI.MUTED

    cv.Text(Tx("HK_SecSnap"), 20, L.SecSnap, 500, 20, UI.MUTED, 12, true)
    cv.Text(Tx("HK_SnapHalves"), 20, L.Cols, 240, 18, UI.MUTED, 11.5)
    cv.Text(Tx("HK_SnapCorners"), 276, L.Cols, 244, 18, UI.MUTED, 11.5)

    cv.Text(Tx("HK_SnapKeepRatio"), 20, L.KeepRatio, 360, 32, sc, 11.5, false, 0, true)

    cv.Text(Tx("HK_AltMax"), 20, L.Max, 225, 32, tc, 13)
    cv.Text(Tx("HK_AltExclude"), 20, L.Exclude, 225, 32, tc, 13)
}

AltWinRedraw()
{
    global AWS

    if !IsObject(AWS)
        return

    L := AltL()
    UI.RedrawCard(AWS.CardA, 540, L.H, Tx("HK_CardMove"), DrawAltCardA)
    UI.RedrawCard(AWS.CardB, 540, L.H, Tx("HK_CardSnap"), DrawAltCardB)
}

; Enables / grays out the parts of the window according to the switches
AltWinApplyState()
{
    global AWS

    if !IsObject(AWS)
        return

    st := AltAreaState()

    AWS.Master.Set(st.Master, false, false)

    ; the whole area depends on the master switch ("Alt + Shift + drag" also on "Alt + drag")
    for id, row in AWS.Rows
    {
        en := (id = "altdragalt") ? st.Drag : st.Master

        row.KeyBtn.SetEnabled(en)
        row.Tgl.SetEnabled(en)
        row.ResetBtn.SetEnabled(en)
    }

    AWS.ExBtn.SetEnabled(st.Master)

    ; the settings of a function also depend on its own switch
    AWS.Raise.SetEnabled(st.Drag)
    AWS.Slider.SetEnabled(st.Wheel)
    AWS.Edge.SetEnabled(st.Wheel)
    AWS.Anchor.SetEnabled(st.Wheel)
    AWS.GlobalPos.SetEnabled(st.Wheel)
    AWS.TransSlider.SetEnabled(st.Trans)
    AWS.KeepRatio.SetEnabled(st.Snap)

    AltWinRedraw()
}

; Shows the stored values in the controls again (after a "Default" button put settings back)
AltWinSyncControls()
{
    global AWS, Cfg

    if !IsObject(AWS)
        return

    AWS.Raise.Set(Cfg.AltDragRaise, false, false)
    AWS.Slider.Set(Cfg.AltWheelStep)
    AWS.Edge.Set((Cfg.AltWheelEdge = "STOP") ? 1 : (Cfg.AltWheelEdge = "BEYOND") ? 3 : 2, false)
    AWS.Anchor.Set((Cfg.AltWheelAnchor = "TOPLEFT") ? 1 : 2, false)
    AWS.GlobalPos.Set(Cfg.AltWheelGlobalPos, false, false)
    AWS.TransSlider.Set(Cfg.AltTransStep)
    AWS.KeepRatio.Set(Cfg.AltSnapKeepRatio, false, false)
}

HotkeyMasterToggled(value)
{
    SetAltFunctions(value)
}

HotkeyRaiseToggled(value)
{
    global Cfg

    Cfg.AltDragRaise := value ? true : false
    QueueSave()
}

HotkeyGlobalPosToggled(value)
{
    global Cfg

    Cfg.AltWheelGlobalPos := value ? true : false
    QueueSave()
}

HotkeyKeepRatioToggled(value)
{
    global Cfg

    Cfg.AltSnapKeepRatio := value ? true : false
    QueueSave()
}

HotkeyWheelStep(v)
{
    global Cfg

    Cfg.AltWheelStep := Round(v)
    QueueSave()
}

HotkeyTransStep(v)
{
    global Cfg

    Cfg.AltTransStep := Round(v)
    QueueSave()
}

HotkeyWheelAnchor(idx)
{
    global Cfg

    Cfg.AltWheelAnchor := (idx = 1) ? "TOPLEFT" : "CENTER"
    QueueSave()
}

HotkeyWheelEdge(idx)
{
    global Cfg

    Cfg.AltWheelEdge := (idx = 1) ? "STOP" : (idx = 3) ? "BEYOND" : "OTHER"
    QueueSave()
}

CloseAltWindow(*)
{
    global AltWinGui, AWS

    StopHotkeyCapture()
    RegisterHotkeys()

    g := AltWinGui
    AltWinGui := 0
    AWS := 0

    if IsObject(g)
    {
        try
            g.Destroy()
    }
}
