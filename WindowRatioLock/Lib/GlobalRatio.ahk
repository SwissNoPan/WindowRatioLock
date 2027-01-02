#Requires AutoHotkey v2.0

;==============================================================================
; Global aspect ratio lock (window opened by a button in the main window)
;
; One aspect ratio (and one fixed point: top left / center) for ALL other windows - the programs of
; the program list keep their own settings. Programs can be made exceptions (list below, or the
; shortcut "exception of the global aspect ratio lock"). Off by default.
;==============================================================================

global GlobalGui := 0
global GWS := 0

; Reads a ratio that was typed: "21:9", "21/9", "21 9", "2.39:1" or a resolution "1920x1080".
; Returns {W, H} (reduced, 1..999) or 0.
ParseRatio(text)
{
    text := Trim(StrReplace(StrReplace(text, ",", "."), "×", "x"))

    if !RegExMatch(text, "i)^(\d+(?:\.\d+)?)\s*(?::|/|x|\s)\s*(\d+(?:\.\d+)?)$", &m)
        return 0

    a := Number(m[1])
    b := Number(m[2])

    if (a <= 0 || b <= 0)
        return 0

    ; decimals (2.39:1): scale to whole numbers
    if (a != Floor(a) || b != Floor(b))
    {
        a := Round(a * 100)
        b := Round(b * 100)
    }

    a := Round(a)
    b := Round(b)

    if (a < 1 || b < 1)
        return 0

    k := RatioGcd(a, b)
    a := a // k
    b := b // k

    ; too large for the settings window: scale down (keeps the proportion closely)
    if (a > 999 || b > 999)
    {
        f := 999 / Max(a, b)
        a := Max(1, Round(a * f))
        b := Max(1, Round(b * f))
    }

    return {W: a, H: b}
}

RatioGcd(a, b)
{
    while b
    {
        t := Mod(a, b)
        a := b
        b := t
    }

    return a
}

;--- Ratio input: two number fields (like in the main window) and a list of standard ratios -------

; Puts the input at x, y of window g. onChange(w, h) is called when a complete ratio was typed or picked
; (0, 0 = the fields were emptied / "like program" was picked). sameText: first entry of the list that
; means "no own ratio" (optional).
RatioInput(g, x, y, w0, h0, onChange, sameText := "")
{
    ri := {Busy: false, OnChange: onChange, Same: (sameText != "")}
    opt := " Number Limit3 Center -E0x200 Background" UI.Hex(UI.FIELD) " c" UI.Hex(UI.TEXT)

    ri.EdW := g.AddEdit(UI.Pos(x, y, 46, 28) opt, w0 > 0 ? w0 : "")
    ri.Sep := g.AddText(UI.Pos(x + 48, y + 3, 12, 24) " Center BackgroundTrans c" UI.Hex(UI.TEXT), ":")
    ri.EdH := g.AddEdit(UI.Pos(x + 62, y, 46, 28) opt, h0 > 0 ? h0 : "")

    items := []

    if ri.Same
        items.Push(sameText)

    for preset in RatioPresets
        items.Push(preset)

    ri.Ddl := g.AddDropDownList(UI.Pos(x + 116, y, 100), items)

    if (UI.Mode = "DARK")
        UI.DarkTheme(ri.Ddl.Hwnd, "DarkMode_CFD")

    RatioInputSelect(ri, w0, h0)

    ri.EdW.OnEvent("Change", RatioInputEdit.Bind(ri))
    ri.EdH.OnEvent("Change", RatioInputEdit.Bind(ri))
    ri.Ddl.OnEvent("Change", RatioInputPick.Bind(ri))

    return ri
}

; Shows the matching standard ratio in the list (or nothing / "like program")
RatioInputSelect(ri, w, h)
{
    sel := 0

    if (w > 0 && h > 0)
    {
        for i, p in RatioPresets
        {
            if (p = w ":" h)
                sel := i + (ri.Same ? 1 : 0)
        }
    }
    else if ri.Same
        sel := 1

    ri.Busy := true
    ri.Ddl.Choose(sel)
    ri.Busy := false
}

RatioInputEdit(ri, *)
{
    if ri.Busy
        return

    w := ToInt(ri.EdW.Value, 0)
    h := ToInt(ri.EdH.Value, 0)

    RatioInputSelect(ri, w, h)

    if (w > 0 && h > 0)
        (ri.OnChange)(w, h)
    else if (ri.EdW.Value = "" && ri.EdH.Value = "")
        (ri.OnChange)(0, 0)
}

RatioInputPick(ri, *)
{
    if ri.Busy
        return

    idx := ri.Ddl.Value

    if !idx
        return

    if (ri.Same && idx = 1)
    {
        ri.Busy := true
        ri.EdW.Value := ""
        ri.EdH.Value := ""
        ri.Busy := false
        (ri.OnChange)(0, 0)
        return
    }

    p := StrSplit(RatioPresets[idx - (ri.Same ? 1 : 0)], ":")

    ri.Busy := true
    ri.EdW.Value := p[1]
    ri.EdH.Value := p[2]
    ri.Busy := false

    (ri.OnChange)(ToInt(p[1]), ToInt(p[2]))
}

RatioInputEnable(ri, on)
{
    ri.EdW.Enabled := on
    ri.EdH.Enabled := on
    ri.Ddl.Enabled := on
}

OpenGlobalWindow(*)
{
    global GlobalGui, GWS, Cfg

    if IsObject(GlobalGui)
    {
        try
        {
            GlobalGui.Show()
            return
        }
        catch
            GlobalGui := 0
    }

    UI.Init()
    dark := (UI.Mode = "DARK")

    g := Gui("+AlwaysOnTop -DPIScale", Tx("UI_GlobalRatio"))
    g.BackColor := UI.Hex(UI.BG)
    g.MarginX := 0
    g.MarginY := 0
    g.SetFont("s10 c" UI.Hex(UI.TEXT), "Segoe UI")
    g.OnEvent("Close", CloseGlobalWindow)
    g.OnEvent("Escape", CloseGlobalWindow)
    GlobalGui := g
    UI.DarkTitleBar(g.Hwnd, dark)
    ApplyWindowIcon(g.Hwnd)

    GWS := {Gui: g}

    ;--- card 1: switch, ratio, position ---------------------------------------------------------
    GWS.Card1 := UI.MakeCard(g, 20, 20, 560, 214, Tx("UI_GlobalRatio"), DrawGlobalCard1)
    GWS.OnTgl := UIToggle(g, 20 + 560 - 76, 20 + 12, Cfg.GlobalOn, GlobalOnToggled)

    GWS.RI := RatioInput(g, 20 + 200, 20 + 100, Cfg.GlobalRatioW, Cfg.GlobalRatioH, GlobalRatioSet)

    GWS.Pos := UISegmented(g, 20 + 200, 20 + 150, 340, 32, [Tx("TopLeft"), Tx("Center")]
        , (Cfg.GlobalPos = "TOPLEFT") ? 1 : 2, GlobalPosChanged)

    ;--- card 2: exceptions ----------------------------------------------------------------------
    UI.MakeCard(g, 20, 250, 560, 330, Tx("Glob_Ex"), DrawGlobalCard2)
    GWS.List := UIList(g, 30, 250 + 42, 540, 190, (*) => 0)
    GWS.AddBtn := UIButton(g, 30, 250 + 242, 262, 36, "+  " Tx("UI_Add"), (*) => PickWindow(GlobalExcludeToggleFromWindow, "PickGlobalExclude"), "accent")
    GWS.RemoveBtn := UIButton(g, 300, 250 + 242, 270, 36, Tx("UI_Remove"), GlobalExRemove, "danger")

    GlobalApplyState()
    GlobalExRefresh()

    g.Show("Center w" UI.S(600) " h" UI.S(600))
}

DrawGlobalCard1(cv)
{
    global Cfg

    tc := Cfg.GlobalOn ? UI.TEXT : UI.MUTED

    cv.Text(Tx("Glob_On"), 20, 50, 440, 28, UI.TEXT, 13.5)
    cv.Text(Tx("Glob_Hint"), 20, 80, 520, 36, UI.MUTED, 11.5, false, 0, true)
    cv.Text(Tx("AspectRatio"), 20, 100 + 4, 170, 28, tc, 13.5)
    cv.Text(Tx("Position"), 20, 150 + 2, 170, 28, tc, 13.5)
}

DrawGlobalCard2(cv)
{
    cv.Text(Tx("Glob_ExHint"), 20, 280, 520, 34, UI.MUTED, 11.5, false, 0, true)
}

; Enables / grays out the settings according to the switch
GlobalApplyState()
{
    global GWS, Cfg

    if !IsObject(GWS)
        return

    on := Cfg.GlobalOn ? true : false

    RatioInputEnable(GWS.RI, on)
    GWS.Pos.SetEnabled(on)

    UI.RedrawCard(GWS.Card1, 560, 214, Tx("UI_GlobalRatio"), DrawGlobalCard1)
}

GlobalOnToggled(value)
{
    global Cfg

    Cfg.GlobalOn := value ? true : false
    QueueSave()
    GlobalProgSync()
    GlobalApplyState()

    ; windows that are open now start being watched (they are not resized by this)
    SetTimer(ScanWindows, -80)
}

GlobalRatioSet(w, h)
{
    global Cfg

    if (w < 1 || h < 1)
        return

    Cfg.GlobalRatioW := w
    Cfg.GlobalRatioH := h
    GlobalProgSync()
    QueueSave()
}

GlobalPosChanged(idx)
{
    global Cfg

    Cfg.GlobalPos := (idx = 1) ? "TOPLEFT" : "CENTER"
    GlobalProgSync()
    QueueSave()
}

; Shows the exception list again
GlobalExRefresh()
{
    global GWS, Cfg

    if !IsObject(GWS)
        return

    items := []
    changed := false

    for name, path in Cfg.GlobalExclude.Clone()
    {
        if (Type(path) != "String" || path = "" || !FileExist(path))
        {
            found := AltExFindPath(name)

            if (found != "" && found != path)
            {
                Cfg.GlobalExclude[name] := found
                path := found
                changed := true
            }
        }

        items.Push({Name: name, Text: DisplayProgramName(name), Path: (Type(path) = "String" && FileExist(path)) ? path : "", Active: true})
    }

    if changed
        QueueSave()

    GWS.List.SetItems(items, 0)
}

GlobalExRemove(*)
{
    global GWS, Cfg

    if !IsObject(GWS)
        return

    idx := GWS.List.Selected

    if (idx < 1 || idx > GWS.List.Items.Length)
        return

    Cfg.GlobalExclude.Delete(GWS.List.Items[idx].Name)
    QueueSave()
    GlobalExRefresh()
    SetTimer(ScanWindows, -80)
}

CloseGlobalWindow(*)
{
    global GlobalGui, GWS

    g := GlobalGui
    w := GWS
    GlobalGui := 0
    GWS := 0

    if IsObject(w)
    {
        try
            w.List.Free()
    }

    if IsObject(g)
    {
        try
            g.Destroy()
    }
}
