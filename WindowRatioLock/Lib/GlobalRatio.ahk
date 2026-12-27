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

    items := []

    for preset in RatioPresets
        items.Push(preset)

    GWS.Combo := g.AddComboBox(UI.Pos(20 + 200, 20 + 100, 150), items)
    GWS.Combo.Text := Cfg.GlobalRatioW ":" Cfg.GlobalRatioH
    GWS.Combo.OnEvent("Change", GlobalRatioChanged)

    if dark
        UI.DarkTheme(GWS.Combo.Hwnd, "DarkMode_CFD")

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

    GWS.Combo.Enabled := on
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

GlobalRatioChanged(ctrl, *)
{
    global Cfg

    r := ParseRatio(ctrl.Text)

    if !r
        return

    Cfg.GlobalRatioW := r.W
    Cfg.GlobalRatioH := r.H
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
