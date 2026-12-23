#Requires AutoHotkey v2.0

;==============================================================================
; Advanced settings of a program (own window, opened by "Advanced..." in the main window).
; Hidden on purpose, so the normal settings stay simple:
;   - keep the program always in front of other windows
;   - favorite aspect ratios (the shortcut "switch aspect ratio" cycles through them)
;   - monitor profiles: own aspect ratio / window size per monitor. When a window is moved to another
;     monitor, the profile of that monitor is applied. Off by default: then the normal settings of
;     the program count on all monitors.
;==============================================================================

global AdvGui := 0
global AdvState := 0

OpenAdvanced(*)
{
    global AdvGui, AdvState, Engine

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

    st := {Gui: g, Prog: prog, Favs: Map(), Ddl: Map(), SaveBtn: Map(), ClearBtn: Map(), Mons: []}
    AdvState := st
    AdvGui := g

    ; --- always on top ------------------------------------------------------------------------
    UI.MakeCard(g, 20, 20, 560, 64, "", DrawAdvCard1)
    st.TopTgl := UIToggle(g, 20 + 560 - 76, 20 + 20, prog.AlwaysOnTop, AdvTopmost)

    ; --- favorite aspect ratios ---------------------------------------------------------------
    UI.MakeCard(g, 20, 100, 560, 246, Tx("Adv_Favs"), DrawAdvCard2)

    for i, preset in RatioPresets
        st.Favs[preset] := UIToggle(g, 40 + Mod(i - 1, 2) * 270, 154 + ((i - 1) // 2) * 36, AdvFavHas(prog, preset), AdvFav.Bind(preset))

    ; --- monitor profiles ---------------------------------------------------------------------
    st.Card3 := UI.MakeCard(g, 20, 362, 560, 244, Tx("Adv_MonOn"), DrawAdvCard3)
    st.MonTgl := UIToggle(g, 20 + 560 - 76, 362 + 12, prog.MonOn, AdvMonOn)

    items := [Tx("Adv_MonSame")]

    for preset in RatioPresets
        items.Push(preset)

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

        y := 362 + 56 + (idx - 1) * 44
        prof := prog.Profiles.Has(key) ? prog.Profiles[key] : 0

        sel := 1

        if (prof && prof.RW > 0)
        {
            for i, preset in RatioPresets
            {
                if (preset = prof.RW ":" prof.RH)
                    sel := i + 1
            }
        }

        ddl := g.AddDropDownList(UI.Pos(20 + 200, y, 130) " Choose" sel, items)
        ddl.OnEvent("Change", AdvMonRatio.Bind(key))

        if dark
            UI.DarkTheme(ddl.Hwnd, "DarkMode_CFD")

        st.Ddl[key] := ddl
        st.SaveBtn[key] := UIButton(g, 20 + 340, y - 1, 118, 30, Tx("Adv_MonSave") ((prof && prof.Has) ? "  ✔" : "")
            , AdvMonSave.Bind(key, idx), "ghost")
        st.ClearBtn[key] := UIButton(g, 20 + 464, y - 1, 76, 30, Tx("UI_PrefDelete"), AdvMonClear.Bind(key), "ghost")
    }

    AdvApplyState()

    g.Show("Center w" UI.S(600) " h" UI.S(626))
}

DrawAdvCard1(cv)
{
    cv.Text(Tx("Adv_Topmost"), 20, 18, 420, 28, UI.TEXT, 14)
}

DrawAdvCard2(cv)
{
    for i, preset in RatioPresets
        cv.Text(preset, 20 + Mod(i - 1, 2) * 270 + 56, 54 + ((i - 1) // 2) * 36 - 2, 150, 28, UI.TEXT, 14)
}

DrawAdvCard3(cv)
{
    global AdvState

    if !IsObject(AdvState)
        return

    tc := AdvState.Prog.MonOn ? UI.TEXT : UI.MUTED

    for m in AdvState.Mons
        cv.Text(Tx("Adv_MonName", m.Idx) "  " m.Size, 20, 56 + (m.Idx - 1) * 44 + 4, 175, 28, tc, 12.5)
}

; Enables / grays out the monitor rows according to the switch
AdvApplyState()
{
    global AdvState

    if !IsObject(AdvState)
        return

    on := AdvState.Prog.MonOn ? true : false

    for key, ddl in AdvState.Ddl
        ddl.Enabled := on

    for key, btn in AdvState.SaveBtn
        btn.SetEnabled(on)

    for key, btn in AdvState.ClearBtn
        btn.SetEnabled(on)

    ; redraw the card (gray texts)
    UI.RedrawCard(AdvState.Card3, 560, 244, Tx("Adv_MonOn"), DrawAdvCard3)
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

AdvFavHas(prog, preset)
{
    for item in StrSplit(prog.Favs, "|")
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

AdvFav(preset, on)
{
    global AdvState

    prog := AdvState.Prog
    list := ""

    for p in RatioPresets
    {
        if ((p = preset) ? on : AdvFavHas(prog, p))
            list .= (list = "" ? "" : "|") p
    }

    prog.Favs := list
    QueueSave()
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

AdvMonRatio(key, ctrl, *)
{
    prof := AdvProfile(key)
    idx := ctrl.Value

    if (idx <= 1)
    {
        prof.RW := 0
        prof.RH := 0
    }
    else
    {
        p := StrSplit(RatioPresets[idx - 1], ":")
        prof.RW := ToInt(p[1])
        prof.RH := ToInt(p[2])
    }

    AdvCleanProfile(key)
    QueueSave()
    RescanAll()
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

    AdvState.Ddl[key].Choose(1)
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
