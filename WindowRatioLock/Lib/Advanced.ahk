#Requires AutoHotkey v2.0

;==============================================================================
; Advanced settings of a program (own window, opened by "Advanced..." in the main window).
; Hidden on purpose, so the normal settings stay simple:
;   - keep the program always in front of other windows
;   - favorite aspect ratios (the shortcut "switch aspect ratio" cycles through them; the switch of that
;     shortcut is repeated here, and the favorites are grayed out while it is off)
;   - monitor profiles: own aspect ratio / window size per monitor. When a window is moved to another
;     monitor, the profile of that monitor is applied. Off by default: then the normal settings of
;     the program count on all monitors.
; Ratios can be typed (two number fields, like in the main window) or picked from a list.
;==============================================================================

global AdvGui := 0
global AdvState := 0

OpenAdvanced(*)
{
    global AdvGui, AdvState, Engine, Cfg

    prog := SUI_CurrentProgram()

    if !prog
        return

    SUI_Flush()
    CloseAdvanced()

    UI.Init()
    dark := (UI.Mode = "DARK")

    g := Gui("+AlwaysOnTop -DPIScale", Tx("Adv_Title", DisplayProgramName(prog.Name)))
    g.BackColor := UI.Hex(UI.BG)
    g.MarginX := 0
    g.MarginY := 0
    g.SetFont("s10 c" UI.Hex(UI.TEXT), "Segoe UI")
    g.OnEvent("Close", CloseAdvanced)
    g.OnEvent("Escape", CloseAdvanced)
    UI.DarkTitleBar(g.Hwnd, dark)
    ApplyWindowIcon(g.Hwnd)

    st := {Gui: g, Prog: prog, Favs: Map(), RI: Map(), SaveBtn: Map(), ClearBtn: Map(), Mons: []}
    AdvState := st
    AdvGui := g

    ; --- always on top ------------------------------------------------------------------------
    UI.MakeCard(g, 20, 20, 600, 64, "", DrawAdvCard1)
    st.TopTgl := UIToggle(g, 20 + 600 - 76, 20 + 20, prog.AlwaysOnTop, AdvTopmost)

    ; --- favorite aspect ratios ---------------------------------------------------------------
    st.Card2 := UI.MakeCard(g, 20, 100, 600, 310, Tx("Adv_Favs"), DrawAdvCard2)
    st.FavTgl := UIToggle(g, 20 + 600 - 76, 100 + 12, Cfg.Hotkeys["ratiocycle"].On, AdvFavKeyToggled)

    for i, preset in RatioPresets
        st.Favs[preset] := UIToggle(g, 40 + Mod(i - 1, 2) * 290, 154 + ((i - 1) // 2) * 36, AdvFavHas(prog, preset), AdvFav.Bind(preset))

    ; own input: any ratios, separated by commas (21:9, 2.39:1, 1920x800 ...)
    st.FavEdit := g.AddEdit(UI.Pos(40, 100 + 262, 560, 28) " -E0x200 Background" UI.Hex(UI.FIELD) " c" UI.Hex(UI.TEXT), AdvFavText(prog))
    st.FavEdit.OnEvent("Change", AdvFavEdit)

    ; --- monitor profiles ---------------------------------------------------------------------
    st.Card3 := UI.MakeCard(g, 20, 426, 600, 244, Tx("Adv_MonOn"), DrawAdvCard3)
    st.MonTgl := UIToggle(g, 20 + 600 - 76, 426 + 12, prog.MonOn, AdvMonOn)

    Loop Min(MonitorGetCount(), 4)
    {
        idx := A_Index
        key := ""

        try
            key := MonitorGetName(idx)

        if (key = "")
            key := "Monitor" idx

        MonitorGet(idx, &ml, &mt, &mr, &mb)
        st.Mons.Push({Key: key, Idx: idx, Size: (mr - ml) "×" (mb - mt)})

        y := 426 + 56 + (idx - 1) * 44
        prof := prog.Profiles.Has(key) ? prog.Profiles[key] : 0

        ; ratio: two number fields (type any ratio) and a list of standard ratios
        st.RI[key] := RatioInput(g, 196, y, prof ? prof.RW : 0, prof ? prof.RH : 0, AdvMonRatioSet.Bind(key), Tx("Adv_MonSame"))

        st.SaveBtn[key] := UIButton(g, 420, y - 1, 118, 30, Tx("Adv_MonSave") ((prof && prof.Has) ? "  ✔" : "")
            , AdvMonSave.Bind(key, idx), "ghost")
        st.ClearBtn[key] := UIButton(g, 544, y - 1, 66, 30, Tx("UI_PrefDelete"), AdvMonClear.Bind(key), "ghost")
    }

    AdvApplyState()
    AdvApplyFavState()

    g.Show("Center w" UI.S(640) " h" UI.S(690))
}

DrawAdvCard1(cv)
{
    cv.Text(Tx("Adv_Topmost"), 20, 18, 460, 28, UI.TEXT, 14)
}

DrawAdvCard2(cv)
{
    global Cfg

    on := Cfg.Hotkeys["ratiocycle"].On
    tc := on ? UI.TEXT : UI.MUTED

    ; the key of the shortcut that cycles through the favorites (its switch is on the right)
    cv.Text(Tx("Adv_FavKey", HotkeyText(Cfg.Hotkeys["ratiocycle"].Key)), 200, 16, 310, 22, UI.MUTED, 11.5, false, 2)

    for i, preset in RatioPresets
        cv.Text(preset, 20 + Mod(i - 1, 2) * 290 + 56, 54 + ((i - 1) // 2) * 36 - 2, 150, 28, tc, 14)

    cv.Text(Tx("Adv_FavsEdit"), 20, 234, 560, 22, tc, 11.5)
}

DrawAdvCard3(cv)
{
    global AdvState

    if !IsObject(AdvState)
        return

    tc := AdvState.Prog.MonOn ? UI.TEXT : UI.MUTED

    for m in AdvState.Mons
        cv.Text(Tx("Adv_MonName", m.Idx) "  " m.Size, 20, 56 + (m.Idx - 1) * 44 + 4, 170, 28, tc, 12.5)
}

; Enables / grays out the monitor rows according to the switch
AdvApplyState()
{
    global AdvState

    if !IsObject(AdvState)
        return

    on := AdvState.Prog.MonOn ? true : false

    for key, ri in AdvState.RI
        RatioInputEnable(ri, on)

    for key, btn in AdvState.SaveBtn
        btn.SetEnabled(on)

    for key, btn in AdvState.ClearBtn
        btn.SetEnabled(on)

    ; redraw the card (gray texts)
    UI.RedrawCard(AdvState.Card3, 600, 244, Tx("Adv_MonOn"), DrawAdvCard3)
}

; The favorites depend on the switch of the shortcut "switch aspect ratio": grayed out while it is off
AdvApplyFavState()
{
    global AdvState, Cfg

    if !IsObject(AdvState)
        return

    on := Cfg.Hotkeys["ratiocycle"].On ? true : false

    try
        AdvState.FavTgl.Set(on, false, false)

    for preset, tgl in AdvState.Favs
        tgl.SetEnabled(on)

    AdvState.FavEdit.Enabled := on
    UI.RedrawCard(AdvState.Card2, 600, 310, Tx("Adv_Favs"), DrawAdvCard2)
}

; Shows the state of "always in front" again (the shortcut changes it too)
AdvRefresh()
{
    global AdvState

    if !IsObject(AdvState)
        return

    try
        AdvState.TopTgl.Set(AdvState.Prog.AlwaysOnTop, false, false)
}

; The favorites of a program as a list of "W:H" texts
AdvFavList(prog)
{
    list := []

    for r in FavList(prog)
        list.Push(r.W ":" r.H)

    return list
}

; ... as text for the input field: "16:9, 21:9"
AdvFavText(prog)
{
    text := ""

    for item in AdvFavList(prog)
        text .= (text = "" ? "" : ", ") item

    return text
}

AdvFavHas(prog, preset)
{
    for item in AdvFavList(prog)
    {
        if (item = preset)
            return true
    }

    return false
}

AdvTopmost(on)
{
    global AdvState

    prog := AdvState.Prog
    prog.AlwaysOnTop := on ? true : false
    ApplyTopmostAll(prog, prog.AlwaysOnTop)
    QueueSave()
}

; The switch of the shortcut "switch aspect ratio" (the same switch as in the Hotkeys window)
AdvFavKeyToggled(on)
{
    HotkeyToggled("ratiocycle", on)
    HotkeyRefreshRow("ratiocycle")
    AdvApplyFavState()
}

; A switch of a standard ratio: adds / removes it (own entries of the input field stay)
AdvFav(preset, on)
{
    global AdvState

    prog := AdvState.Prog
    list := AdvFavList(prog)
    out := []
    has := false

    for item in list
    {
        if (item = preset)
        {
            has := true

            if on
                out.Push(item)
        }
        else
            out.Push(item)
    }

    if (on && !has)
        out.Push(preset)

    text := ""

    for item in out
        text .= (text = "" ? "" : "|") item

    prog.Favs := text
    QueueSave()

    ; show the new list in the input field
    try
        AdvState.FavEdit.Value := AdvFavText(prog)
}

; The input field was edited: every entry that can be read is a favorite
AdvFavEdit(ctrl, *)
{
    global AdvState

    prog := AdvState.Prog
    text := ""
    seen := Map()

    for token in StrSplit(ctrl.Value, [",", ";"])
    {
        r := ParseRatio(token)

        if (r && !seen.Has(r.W ":" r.H))
        {
            seen[r.W ":" r.H] := true
            text .= (text = "" ? "" : "|") r.W ":" r.H
        }
    }

    prog.Favs := text
    QueueSave()

    ; the switches of the standard ratios follow
    for preset, tgl in AdvState.Favs
        tgl.Set(AdvFavHas(prog, preset), false, false)
}

AdvMonOn(on)
{
    global AdvState

    AdvState.Prog.MonOn := on ? true : false
    QueueSave()
    AdvApplyState()
    RescanAll()
}

; The profile of a monitor (created if needed)
AdvProfile(key)
{
    global AdvState

    prog := AdvState.Prog

    if !prog.Profiles.Has(key)
        prog.Profiles[key] := NewProfile()

    return prog.Profiles[key]
}

; Removes a profile that holds nothing any more
AdvCleanProfile(key)
{
    global AdvState

    prog := AdvState.Prog

    if (prog.Profiles.Has(key) && prog.Profiles[key].RW <= 0 && !prog.Profiles[key].Has)
        prog.Profiles.Delete(key)
}

; A ratio was typed / picked for a monitor (0, 0: like the program)
AdvMonRatioSet(key, w, h)
{
    prof := AdvProfile(key)
    prof.RW := w
    prof.RH := h

    AdvCleanProfile(key)
    QueueSave()

    ; applied when the typing has paused
    SetTimer(RescanAll, -700)
}

; Remembers the size and position of the program's window that is on this monitor
AdvMonSave(key, idx, *)
{
    global AdvState, Engine

    prog := AdvState.Prog
    name := DisplayProgramName(prog.Name)
    found := 0

    for hwnd, p in Engine.Known
    {
        if (p.Name = prog.Name && DllCall("IsWindow", "Ptr", hwnd) && MonitorKeyOf(hwnd) = key)
        {
            found := hwnd
            break
        }
    }

    r := found ? WinRect(found) : 0
    mm := 0

    if found
    {
        try
            mm := WinGetMinMax("ahk_id " found)
    }

    if (!r || mm != 0 || r.W < 100 || r.H < 60)
    {
        ShowStatus(Tx("ST_ProfNoWindow", name, idx))
        return
    }

    prof := AdvProfile(key)
    prof.Has := true
    prof.X := r.X
    prof.Y := r.Y
    prof.W := r.W
    prof.H := r.H
    QueueSave()

    AdvState.SaveBtn[key].SetLabel(Tx("Adv_MonSave") "  ✔")
    ShowStatus(Tx("ST_ProfSaved", name, idx))
}

; Deletes the profile of a monitor (ratio and window size)
AdvMonClear(key, *)
{
    global AdvState

    prog := AdvState.Prog

    if prog.Profiles.Has(key)
        prog.Profiles.Delete(key)

    ri := AdvState.RI[key]
    ri.Busy := true
    ri.EdW.Value := ""
    ri.EdH.Value := ""
    ri.Busy := false
    RatioInputSelect(ri, 0, 0)

    AdvState.SaveBtn[key].SetLabel(Tx("Adv_MonSave"))
    QueueSave()
    RescanAll()
}

CloseAdvanced(*)
{
    global AdvGui, AdvState

    g := AdvGui
    AdvGui := 0
    AdvState := 0

    if IsObject(g)
    {
        try
            g.Destroy()
    }
}
