#Requires AutoHotkey v2.0

;==============================================================================
; Settings - settings window (autosave, no "Save" button)
;
; Sidebar: program list, global switches, hotkeys, theme, language
; Right:   settings of the selected program (aspect ratio, position, area /
;          content detection, behavior)
;==============================================================================

global SUI := 0
global SettingsGui := 0


OpenSettings(*)
{
    global SettingsGui, SUI, Cfg

    if IsObject(SettingsGui)
    {
        try
        {
            SettingsGui.Show()
            WinActivate("ahk_id " SettingsGui.Hwnd)
            return
        }
        catch
            SettingsGui := 0
    }

    UI.Init()

    dark := (UI.Mode = "DARK")

    g := Gui("+AlwaysOnTop -DPIScale", Tx("SettingsWindowTitle"))
    g.BackColor := UI.Hex(UI.BG)
    g.MarginX := 0
    g.MarginY := 0
    g.SetFont("s10 c" UI.Hex(UI.TEXT), "Segoe UI")
    g.OnEvent("Close", CloseSettings)
    g.OnEvent("Escape", CloseSettings)
    SettingsGui := g
    UI.DarkTitleBar(g.Hwnd, dark)
    ApplyWindowIcon(g.Hwnd)

    st := {Gui: g, Current: "", Loading: false, Names: []}
    SUI := st

    ;--------------------------------------------------------------------------
    ; Sidebar
    ;--------------------------------------------------------------------------

    UI.MakeCard(g, 20, 20, 250, 662, Tx("Programs"), DrawSidebarCard)

    st.List := UIList(g, 30, 62, 230, 232, SUI_OnSelect)
    st.AddBtn := UIButton(g, 30, 302, 138, 38, "+  " Tx("UI_Add"), (*) => PickWindow(AddProgramFromClick, "PickAdd"), "accent")
    st.RemoveBtn := UIButton(g, 176, 302, 84, 38, Tx("UI_Remove"), SUI_Remove, "danger")

    ; global switches
    st.PauseTgl := UIToggle(g, 216, 360, !Cfg.Paused, SUI_OnPause)
    st.AutoTgl := UIToggle(g, 216, 392, IsAutostartOn(), SUI_OnAutostart)

    st.AltFuncTgl := UIToggle(g, 216, 424, IsAltOn(), SUI_OnAltFunctions)

    st.AltBtn := UIButton(g, 30, 462, 230, 30, Tx("UI_AltFunctions") "…", OpenAltWindow, "ghost")
    st.HotkeyBtn := UIButton(g, 30, 498, 230, 30, Tx("UI_Hotkeys") "…", OpenHotkeys, "ghost")

    ; theme: dark / light / system
    themeIdx := (Cfg.Theme = "LIGHT") ? 2 : (Cfg.Theme = "DARK") ? 1 : 3
    st.GlobBtn := UIButton(g, 30, 534, 230, 30, Tx("UI_GlobalRatio") "…", OpenGlobalWindow, "ghost")
    st.ThemeSeg := UISegmented(g, 30, 574, 230, 32
        , [Tx("UI_ThemeDark"), Tx("UI_ThemeLight"), Tx("UI_ThemeSystem")], themeIdx, SUI_OnTheme)

    ; export / import of all settings
    st.ExportBtn := UIButton(g, 30, 612, 112, 30, Tx("UI_Export"), ExportSettings, "ghost")
    st.ImportBtn := UIButton(g, 148, 612, 112, 30, Tx("UI_Import"), ImportSettings, "ghost")

    ; language
    names := []
    sel := 1

    for i, code in Lang.Codes
    {
        names.Push(code "  " Lang.DisplayName(code))

        if (code = Lang.Code)
            sel := i
    }

    ddl := g.AddDropDownList(UI.Pos(30, 650, 190) " Choose" sel, names)
    ddl.OnEvent("Change", SUI_OnLanguage)

    if dark
        UI.DarkTheme(ddl.Hwnd, "DarkMode_CFD")

    ;--------------------------------------------------------------------------
    ; Header
    ;--------------------------------------------------------------------------

    st.Title := g.AddText(UI.Pos(290, 18, 360, 34) " +0x4000 c" UI.Hex(UI.TEXT), "")
    st.Title.SetFont("s17 bold", "Segoe UI")

    st.Sub := g.AddText(UI.Pos(290, 54, 360, 20) " +0x4000 c" UI.Hex(UI.MUTED), "")
    st.Sub.SetFont("s9", "Segoe UI")

    g.AddText(UI.Pos(660, 30, 90, 22) " Right c" UI.Hex(UI.MUTED), Tx("UI_Active"))

    ; advanced settings of the program (own window)
    st.AdvBtn := UIButton(g, 676, 52, 124, 26, Tx("UI_Advanced"), OpenAdvanced, "ghost", UI.BG)
    st.ActiveTgl := UIToggle(g, 756, 28, true, (*) => SUI_Changed(), UI.BG)

    ;--------------------------------------------------------------------------
    ; Card: aspect ratio
    ;--------------------------------------------------------------------------

    UI.MakeCard(g, 290, 84, 510, 146, Tx("AspectRatio"), DrawRatioCard)

    st.Presets := UISegmented(g, 310, 122, 470, 34
        , ["16:9", "16:10", "4:3", "21:9", "1:1", "9:16"], 0, SUI_OnPreset)

    editOpt := " Number Limit3 Center -E0x200 Background" UI.Hex(UI.FIELD) " c" UI.Hex(UI.TEXT)

    st.EditW := g.AddEdit(UI.Pos(320, 174, 64, 24) editOpt, "16")
    st.EditW.SetFont("s11 bold", "Segoe UI")
    st.EditW.OnEvent("Change", SUI_Changed)

    st.EditH := g.AddEdit(UI.Pos(424, 174, 64, 24) editOpt, "9")
    st.EditH.SetFont("s11 bold", "Segoe UI")
    st.EditH.OnEvent("Change", SUI_Changed)

    ; swap width/height, visual preview of the proportions and the decimal value
    st.SwapBtn := UIButton(g, 512, 166, 40, 40, "↔", SUI_Swap, "ghost")
    st.Preview := UIPreview(g, 568, 162, 84, 50)
    st.RatioInfo := UILabel(g, 664, 176, 116, 22)

    ;--------------------------------------------------------------------------
    ; Cards: position and area
    ;--------------------------------------------------------------------------

    UI.MakeCard(g, 290, 242, 250, 118, Tx("Position"), DrawPositionCard)
    st.PosSeg := UISegmented(g, 306, 284, 218, 36
        , [Tx("TopLeft"), Tx("Center")], 1, (*) => SUI_Changed())

    UI.MakeCard(g, 550, 242, 250, 118, Tx("Area"), DrawAreaCard)
    st.AreaSeg := UISegmented(g, 566, 284, 218, 36
        , [Tx("Window"), Tx("Content")], 1, (*) => SUI_OnArea())

    ;--------------------------------------------------------------------------
    ; Card: content area (saved automatic detection / saved manual crop)
    ;--------------------------------------------------------------------------

    UI.MakeCard(g, 290, 372, 510, 146, Tx("CropTitle"), DrawCropCard)
    st.CropModeSeg := UISegmented(g, 580, 380, 200, 28
        , [Tx("CropModeAuto"), Tx("CropModeManual")], 1, SUI_OnCropMode)
    st.CropLabel := UILabel(g, 310, 410, 470, 34)
    st.CropBtn := UIButton(g, 310, 450, 176, 32, Tx("CropManual"), SUI_CropManual, "accent")
    st.CropPrev := UIButton(g, 494, 450, 112, 32, Tx("CropPreview"), SUI_CropPreview, "ghost")
    st.CropAuto := UIButton(g, 614, 450, 166, 32, Tx("CropAuto"), SUI_CropAuto, "ghost")

    ;--------------------------------------------------------------------------
    ; Card: behavior (applies to the selected program)
    ;--------------------------------------------------------------------------

    UI.MakeCard(g, 290, 530, 510, 152, Tx("UI_Behavior"), DrawBehaviorCard)
    st.IgnoreTgl := UIToggle(g, 480, 568, true, (*) => SUI_Changed())
    st.StartTgl := UIToggle(g, 736, 568, true, (*) => SUI_Changed())
    st.LiveTgl := UIToggle(g, 480, 596, true, (*) => SUI_Changed())
    st.TolSlider := UISlider(g, 630, 594, 150, 1, 10, 2, (v) => SUI_Changed()
        , (v) => Format("{:.2f}", v / 100), UI.CARD, 40)

    st.AutoCorrTgl := UIToggle(g, 736, 624, true, (*) => SUI_Changed())

    ; preferred size and position of the program's window: remember now / restore / delete
    st.PrefNowBtn := UIButton(g, 496, 650, 96, 26, Tx("UI_RefNow"), SUI_PrefNow, "ghost")
    st.PrefApplyBtn := UIButton(g, 598, 650, 112, 26, Tx("UI_RefApply"), SUI_PrefApply, "ghost")
    st.PrefDelBtn := UIButton(g, 716, 650, 70, 26, Tx("UI_PrefDelete"), SUI_PrefDelete, "ghost")

    g.Show("Center w" UI.S(820) " h" UI.S(702))
    SUI_Refresh()
}


;--- Card drawing functions ---------------------------------------------------

DrawSidebarCard(cv)
{
    cv.Text("V.3.0", 150, 12, 80, 24, UI.MUTED, 11, false, 2)
    cv.RRect(20, 330, 210, 1, 0.5, UI.BORDER)
    cv.Text(Tx("UI_LockActive"), 20, 338, 170, 28, UI.TEXT, 13.5)
    cv.Text(Tx("UI_Autostart"), 20, 370, 170, 28, UI.TEXT, 13.5)
    cv.Text(Tx("UI_AltFunctions"), 20, 402, 170, 28, UI.TEXT, 13.5)
}

DrawRatioCard(cv)
{
    cv.RRect(20, 82, 84, 40, 10, UI.FIELD)
    cv.RRect(124, 82, 84, 40, 10, UI.FIELD)
    cv.Text(":", 104, 82, 20, 40, UI.MUTED, 22, true, 1)
}

DrawPositionCard(cv)
{
    cv.Text(Tx("UI_PositionHint"), 18, 84, 214, 30, UI.MUTED, 11.5, false, 0, true)
}

DrawAreaCard(cv)
{
    cv.Text(Tx("UI_AreaHint"), 18, 84, 214, 30, UI.MUTED, 11.5, false, 0, true)
}

DrawCropCard(cv)
{
    cv.Text(Tx("CropAutoHint"), 20, 112, 470, 30, UI.MUTED, 11.5, false, 0, true)
}

DrawBehaviorCard(cv)
{
    cv.Text(Tx("UI_IgnoreMax"), 20, 36, 170, 28, UI.TEXT, 13.5)
    cv.Text(Tx("UI_ApplyOnStart"), 270, 36, 170, 28, UI.TEXT, 13.5)
    cv.Text(Tx("UI_LiveResize"), 20, 64, 170, 28, UI.TEXT, 13.5)
    cv.Text(Tx("UI_Tolerance"), 270, 64, 70, 28, UI.TEXT, 13.5)
    cv.Text(Tx("UI_AutoCorrect"), 20, 92, 415, 28, UI.TEXT, 12.5)
    cv.Text(Tx("UI_PrefTitle"), 20, 120, 180, 28, UI.TEXT, 12.5)
}


;==============================================================================
; Program list
;==============================================================================

; Rebuilds the list and selects selectName (otherwise the entry fallbackIdx)
SUI_Refresh(selectName := "", fallbackIdx := 1)
{
    global Programs, SUI

    st := SUI

    if !IsObject(st)
        return

    items := []
    names := []

    for name, prog in Programs
    {
        items.Push({Name: name, Text: DisplayProgramName(name), Path: GetProgramIcon(prog), Active: prog.Enabled})
        names.Push(name)
    }

    st.Names := names
    sel := 0

    if (names.Length > 0)
    {
        sel := Max(1, Min(fallbackIdx, names.Length))

        for i, n in names
        {
            if (n = selectName)
            {
                sel := i
                break
            }
        }
    }

    st.List.SetItems(items, sel)
    SUI_Load(sel ? names[sel] : "")
}

; Called from outside after a program was added
SettingsProgramAdded(name)
{
    global SUI

    if IsObject(SUI)
        SUI_Refresh(name)
}

; Called from outside after programs were removed or paused (rebuilds the list)
SettingsReloadList()
{
    global SUI

    if !IsObject(SUI)
        return

    ; The program was changed from outside (hotkey): the window still shows the OLD values,
    ; so a pending commit must be dropped - committing it would write them back and undo the change.
    SetTimer(SUI_Commit, 0)
    SUI_Refresh(SUI.Current)
}

; Writes pending edits of the window to the program (call BEFORE a program is changed from outside)
SettingsFlush()
{
    global SUI

    if IsObject(SUI)
        SUI_Flush()
}

; Called from outside after values of a program changed
SettingsRefresh()
{
    global SUI

    if IsObject(SUI)
        SUI_Load(SUI.Current)
}

SUI_OnSelect(idx)
{
    global SUI

    st := SUI

    if (!IsObject(st) || idx < 1 || idx > st.Names.Length)
        return

    SUI_Flush()
    SUI_Load(st.Names[idx])
}

; Shows the settings of program name
SUI_Load(name)
{
    global Programs, SUI

    st := SUI

    if !IsObject(st)
        return

    st.Loading := true

    try
    {
        if (name = "" || !Programs.Has(name))
        {
            st.Current := ""
            SUI_SetPanelEnabled(false)
            st.Title.Text := Tx("UI_NoProgram")
            st.Sub.Text := Tx("UI_NoProgramHint")
            st.EditW.Value := ""
            st.EditH.Value := ""
            st.Presets.Set(0)
            st.Preview.Update(0, 0)
            st.RatioInfo.Set("")
            SUI_UpdateCropCard()
            SUI_UpdatePref()
            return
        }

        prog := Programs[name]

        st.Current := name
        SUI_SetPanelEnabled(true)

        st.Title.Text := DisplayProgramName(name)
        st.Sub.Text := name
        st.EditW.Value := prog.RatioW
        st.EditH.Value := prog.RatioH
        st.PosSeg.Set(prog.Position = "CENTER" ? 2 : 1)
        st.AreaSeg.Set(prog.Area = "CLIENT" ? 2 : 1)
        st.ActiveTgl.Set(prog.Enabled, false, false)
        st.IgnoreTgl.Set(prog.IgnoreMax, false, false)
        st.StartTgl.Set(prog.ApplyOnStart, false, false)
        st.LiveTgl.Set(prog.LiveResize, false, false)
        st.AutoCorrTgl.Set(prog.AutoCorrect, false, false)
        st.TolSlider.Set(prog.Tolerance)
        st.CropModeSeg.Set((prog.CropMode = "MANUAL" && prog.ManualSet) ? 2 : 1)

        SUI_ShowRatio(prog.RatioW, prog.RatioH)
        SUI_UpdateCropCard()
        SUI_UpdatePref()
    }
    finally
    {
        st.Loading := false
    }
}

SUI_SetPanelEnabled(on)
{
    global SUI

    st := SUI

    st.EditW.Enabled := on
    st.EditH.Enabled := on
    st.Presets.SetEnabled(on)
    st.SwapBtn.SetEnabled(on)
    st.PosSeg.SetEnabled(on)
    st.AreaSeg.SetEnabled(on)
    st.ActiveTgl.SetEnabled(on)
    st.IgnoreTgl.SetEnabled(on)
    st.StartTgl.SetEnabled(on)
    st.LiveTgl.SetEnabled(on)
    st.AutoCorrTgl.SetEnabled(on)
    st.PrefNowBtn.SetEnabled(on)
    st.AdvBtn.SetEnabled(on)
    st.TolSlider.SetEnabled(on)
    st.RemoveBtn.SetEnabled(on)
}

; Updates preset selection, proportion preview and the decimal value
SUI_ShowRatio(w, h)
{
    global SUI

    presets := [[16, 9], [16, 10], [4, 3], [21, 9], [1, 1], [9, 16]]
    found := 0

    for i, p in presets
    {
        if (w * p[2] = h * p[1])
        {
            found := i
            break
        }
    }

    SUI.Presets.Set(found)
    SUI.Preview.Update(w, h)
    SUI.RatioInfo.Set("≈ " Format("{:.2f}", w / h) " : 1")
}

SUI_OnPreset(idx)
{
    global SUI

    presets := [[16, 9], [16, 10], [4, 3], [21, 9], [1, 1], [9, 16]]

    SUI.EditW.Value := presets[idx][1]
    SUI.EditH.Value := presets[idx][2]
    SUI_Changed()
}

; Swap width and height
SUI_Swap(*)
{
    global SUI

    st := SUI

    if (!IsObject(st) || st.Current = "")
        return

    w := st.EditW.Value
    st.EditW.Value := st.EditH.Value
    st.EditH.Value := w
    SUI_Changed()
}


;==============================================================================
; Applying changes (autosave)
;==============================================================================

SUI_Changed(*)
{
    global SUI

    st := SUI

    if (!IsObject(st) || st.Loading || st.Current = "")
        return

    w := st.EditW.Value
    h := st.EditH.Value

    if (RegExMatch(w, "^\d{1,3}$") && RegExMatch(h, "^\d{1,3}$") && Integer(w) > 0 && Integer(h) > 0)
        SUI_ShowRatio(Integer(w), Integer(h))

    SetTimer(SUI_Commit, -450)
}

SUI_Flush()
{
    SetTimer(SUI_Commit, 0)
    SUI_Commit()
}

SUI_Commit()
{
    global Programs, SUI

    st := SUI

    if (!IsObject(st) || st.Current = "" || !Programs.Has(st.Current))
        return

    SetTimer(SUI_Commit, 0)

    wTxt := st.EditW.Value
    hTxt := st.EditH.Value

    if (!RegExMatch(wTxt, "^\d{1,3}$") || !RegExMatch(hTxt, "^\d{1,3}$"))
        return

    w := Integer(wTxt)
    h := Integer(hTxt)

    if (w < 1 || h < 1)
        return

    prog := Programs[st.Current]

    pos := (st.PosSeg.Value = 2) ? "CENTER" : "TOPLEFT"
    area := (st.AreaSeg.Value = 2) ? "CLIENT" : "WINDOW"
    enabled := st.ActiveTgl.Value ? true : false
    ignoreMax := st.IgnoreTgl.Value ? true : false
    applyStart := st.StartTgl.Value ? true : false
    live := st.LiveTgl.Value ? true : false
    autoCorr := st.AutoCorrTgl.Value ? true : false
    tol := st.TolSlider.Value

    ; nothing changed -> do nothing (makes late change events harmless)
    if (w = prog.RatioW && h = prog.RatioH && pos = prog.Position && area = prog.Area
        && enabled = prog.Enabled && ignoreMax = prog.IgnoreMax && applyStart = prog.ApplyOnStart
        && live = prog.LiveResize && tol = prog.Tolerance && autoCorr = prog.AutoCorrect)
        return

    prog.RatioW := w
    prog.RatioH := h
    prog.Position := pos
    prog.Area := area
    prog.Enabled := enabled
    prog.IgnoreMax := ignoreMax
    prog.ApplyOnStart := applyStart
    prog.LiveResize := live
    prog.Tolerance := tol
    prog.AutoCorrect := autoCorr

    QueueSave()
    RescanAll()
    SUI_UpdateCropCard()

    ; update the active dots in the list
    for it in st.List.Items
    {
        if Programs.Has(it.Name)
            it.Active := Programs[it.Name].Enabled
    }

    st.List.Draw()

    ShowStatus(Tx("ProgramSaved", DisplayProgramName(st.Current)))
}

SUI_Remove(*)
{
    global Programs, SUI

    st := SUI

    if (!IsObject(st) || st.Current = "" || !Programs.Has(st.Current))
        return

    name := st.Current
    idx := st.List.Selected

    SetTimer(SUI_Commit, 0)
    st.Current := ""

    Programs.Delete(name)
    QueueSave()
    RescanAll()

    ShowStatus(Tx("ProgramRemoved", DisplayProgramName(name)))
    SUI_Refresh("", idx ? idx : 1)
}


;==============================================================================
; Content area (saved automatic detection / saved manual crop)
;==============================================================================

SUI_OnArea()
{
    SUI_Flush()
    SUI_UpdateCropCard()
}

; Switch between the saved automatic area and the saved manual crop
SUI_OnCropMode(idx)
{
    global SUI, Programs

    st := SUI

    if (!IsObject(st) || st.Current = "" || !Programs.Has(st.Current))
        return

    SUI_Flush()
    prog := Programs[st.Current]

    if (idx = 2 && !prog.ManualSet)
    {
        ; no manual crop saved yet -> let the user draw one now
        if !StartManualCrop(prog)
            st.CropModeSeg.Set(1)

        return
    }

    prog.CropMode := (idx = 2) ? "MANUAL" : "AUTO"
    QueueSave()
    RescanAll()
    SUI_UpdateCropCard()
}

SUI_UpdateCropCard()
{
    global SUI, Programs

    st := SUI

    if !IsObject(st)
        return

    name := st.Current
    valid := (name != "" && Programs.Has(name))
    on := (valid && st.AreaSeg.Value = 2)

    st.CropModeSeg.SetEnabled(on)
    st.CropBtn.SetEnabled(on)
    st.CropPrev.SetEnabled(on)
    st.CropAuto.SetEnabled(on)

    if !valid
    {
        st.CropLabel.Set("")
        return
    }

    prog := Programs[name]

    if !on
    {
        st.CropLabel.Set(Tx("CropStatusWindow"))
        return
    }

    if (prog.CropMode = "MANUAL" && prog.ManualSet)
    {
        st.CropLabel.Set(Tx("CropStatusManual", prog.CropL, prog.CropT, prog.CropR, prog.CropB), UI.TEXT)
        return
    }

    hwnd := FindMainWindow(name)

    if !hwnd
    {
        st.CropLabel.Set(Tx("CropStatusIdle"))
        return
    }

    vp := Viewport.Get(hwnd, prog)

    if !vp
    {
        st.CropLabel.Set(Tx("CropStatusIdle"))
        return
    }

    dims := vp.W " × " vp.H

    if (vp.Source = "AUTO")
    {
        color := (vp.Confidence >= 70) ? UI.OK : (vp.Confidence >= 45) ? UI.WARN : UI.DANGER
        st.CropLabel.Set(Tx(vp.Saved ? "CropStatusSaved" : "CropStatusAuto", vp.Class, dims, vp.Confidence), color)
    }
    else
        st.CropLabel.Set(Tx("CropStatusFallback", dims), UI.WARN)
}

; Draw a new manual crop (replaces the saved one)
SUI_CropManual(*)
{
    global SUI, Programs

    st := SUI

    if (!IsObject(st) || st.Current = "")
        return

    if (st.AreaSeg.Value != 2)
        st.AreaSeg.Set(2)

    SUI_Flush()

    if Programs.Has(st.Current)
        StartManualCrop(Programs[st.Current])
}

SUI_CropPreview(*)
{
    global SUI, Programs

    st := SUI

    if (!IsObject(st) || st.Current = "" || !Programs.Has(st.Current))
        return

    prog := Programs[st.Current]
    hwnd := FindMainWindow(prog.Name)

    if !hwnd
    {
        ShowStatus(Tx("CropNotRunning", DisplayProgramName(prog.Name)))
        return
    }

    vp := Viewport.Get(hwnd, prog)

    if vp
        FlashRect(vp.X, vp.Y, vp.W, vp.H, 1600)
}

; Forgets the saved automatic detection and searches again. The saved manual crop is kept.
; Can be pressed as often as needed when the detection was wrong.
SUI_CropAuto(*)
{
    global SUI, Programs

    st := SUI

    if (!IsObject(st) || st.Current = "" || !Programs.Has(st.Current))
        return

    prog := Programs[st.Current]
    prog.CropMode := "AUTO"

    Viewport.Reset(prog)
    st.CropModeSeg.Set(1)
    QueueSave()
    RescanAll()

    ShowStatus(Tx("CropReset"))
    SUI_UpdateCropCard()
}


;==============================================================================
; Global switches, theme, language
;==============================================================================

SUI_OnPause(active)
{
    global Cfg

    if (active = Cfg.Paused)
        TogglePause()
}

SUI_OnAltFunctions(on)
{
    SetAltFunctions(on)
}

;--- Ratio from content / reference size ---------------------------------------------

; The selected Program (0 if none)
SUI_CurrentProgram()
{
    global SUI, Programs

    if (!IsObject(SUI) || SUI.Current = "" || !Programs.Has(SUI.Current))
        return 0

    return Programs[SUI.Current]
}

; Restore / delete only make sense while a preferred size and position is stored
SUI_UpdatePref()
{
    global SUI

    if !IsObject(SUI)
        return

    prog := SUI_CurrentProgram()
    has := (prog && prog.PrefOn) ? true : false

    SUI.PrefApplyBtn.SetEnabled(has)
    SUI.PrefDelBtn.SetEnabled(has)
}

SUI_PrefNow(*)
{
    prog := SUI_CurrentProgram()

    if !prog
        return

    hwnd := FindProgramWindow(prog)

    if !hwnd
    {
        ShowStatus(Tx("ST_PrefNoWindow", DisplayProgramName(prog.Name)))
        return
    }

    PrefSave(prog, hwnd)
}

SUI_PrefApply(*)
{
    prog := SUI_CurrentProgram()

    if !prog
        return

    SUI_Flush()
    hwnd := FindProgramWindow(prog)

    if !hwnd
    {
        ShowStatus(Tx("ST_PrefNoWindow", DisplayProgramName(prog.Name)))
        return
    }

    PrefRestore(prog, hwnd)
}

SUI_PrefDelete(*)
{
    prog := SUI_CurrentProgram()

    if prog
        PrefDelete(prog)
}

SUI_OnAutostart(on)
{
    global SUI

    ok := on ? EnableStartup() : DisableStartup()

    if (!ok && IsObject(SUI))
        SUI.AutoTgl.Set(!on)
}

SUI_OnTheme(idx)
{
    global Cfg, ToastGui

    SUI_Flush()
    Cfg.Theme := ["DARK", "LIGHT", "SYSTEM"][idx]
    QueueSave()
    UI.SetTheme(Cfg.Theme)

    ; recreate the toast with the new colors
    if IsObject(ToastGui)
    {
        try
            ToastGui.Destroy()

        ToastGui := 0
    }

    CloseHotkeys()
    SetTimer(SUI_Reopen, -10)
}

SUI_OnLanguage(ctrl, *)
{
    SUI_Flush()
    Lang.SetCode(Lang.Codes[ctrl.Value])
    QueueSave()
    BuildTray()

    CloseHotkeys()

    ; rebuild the window after the event (do not destroy it inside its own event)
    SetTimer(SUI_Reopen, -10)
}

; Rebuilds the window and keeps its position and the selection
SUI_Reopen()
{
    global SettingsGui, SUI

    px := 0
    py := 0
    keep := false
    current := ""

    if IsObject(SUI)
        current := SUI.Current

    if IsObject(SettingsGui)
    {
        try
        {
            SettingsGui.GetPos(&px, &py)
            keep := true
        }
    }

    CloseSettings()
    OpenSettings()

    if IsObject(SUI)
        SUI_Refresh(current)

    if (keep && IsObject(SettingsGui))
    {
        try
            SettingsGui.Move(px, py)
    }
}

CloseSettings(*)
{
    global SettingsGui, SUI

    SUI_Flush()

    g := SettingsGui
    st := SUI

    SettingsGui := 0
    SUI := 0

    if IsObject(st)
        st.List.Free()

    if IsObject(g)
    {
        try
            g.Destroy()
    }
}
