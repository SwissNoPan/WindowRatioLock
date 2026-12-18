#Requires AutoHotkey v2.0

;==============================================================================
; App - tray, pause, autostart, window picking, program management
;==============================================================================

global IconFile := A_ScriptDir "\monitor.ico"
global PauseIconFile := A_ScriptDir "\monitor_pause.ico"
global AutostartState := ""
global SelectionState := 0
global IconHandles := Map()        ; "file|small/big" -> HICON (shared by all our windows)


;--- Tray ---------------------------------------------------------------------

; Icon that matches the current state (active / paused), "" if the file is missing
CurrentIconFile()
{
    global Cfg, IconFile, PauseIconFile

    if (Cfg.Paused && FileExist(PauseIconFile))
        return PauseIconFile

    return FileExist(IconFile) ? IconFile : ""
}

UpdateTrayIcon()
{
    global Cfg, SettingsGui, HotkeysGui

    file := CurrentIconFile()

    if (file != "")
    {
        try
            TraySetIcon(file, 1, true)
    }

    ; Setting the tooltip also forces Windows to refresh the tray entry
    tip := "WindowRatioLock"

    if Cfg.Paused
        tip .= " – " Tx("Paused")

    A_IconTip := tip

    ; Our own windows (title bar + taskbar button) only take the icon when they are created,
    ; so it has to be pushed to windows that are already open.
    for g in [SettingsGui, HotkeysGui]
    {
        if IsObject(g)
        {
            try
                ApplyWindowIcon(g.Hwnd)
        }
    }
}

; Loads (and caches) an icon handle of the given size
GetIconHandle(file, big)
{
    global IconHandles

    key := file "|" (big ? "big" : "small")

    if IconHandles.Has(key)
        return IconHandles[key]

    ; IMAGE_ICON = 1, LR_LOADFROMFILE = 0x10; SM_CXSMICON/SM_CYSMICON = 49/50, SM_CXICON/SM_CYICON = 11/12
    cx := DllCall("GetSystemMetrics", "Int", big ? 11 : 49)
    cy := DllCall("GetSystemMetrics", "Int", big ? 12 : 50)
    h := DllCall("LoadImage", "Ptr", 0, "Str", file, "UInt", 1, "Int", cx, "Int", cy, "UInt", 0x10, "Ptr")

    IconHandles[key] := h
    return h
}

; Sets the icon that matches the current state on one of our windows
ApplyWindowIcon(hwnd)
{
    file := CurrentIconFile()

    if (file = "" || !hwnd)
        return

    small := GetIconHandle(file, false)
    big := GetIconHandle(file, true)

    if small
        DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x80, "Ptr", 0, "Ptr", small)     ; WM_SETICON, ICON_SMALL

    if big
        DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x80, "Ptr", 1, "Ptr", big)       ; ICON_BIG
}

FreeWindowIcons()
{
    global IconHandles

    for key, h in IconHandles
    {
        if h
            DllCall("DestroyIcon", "Ptr", h)
    }

    IconHandles.Clear()
}

BuildTray()
{
    global Cfg

    A_TrayMenu.Delete()
    A_TrayMenu.Add(Tx("TrayOpenSettings"), OpenSettings)
    A_TrayMenu.Default := Tx("TrayOpenSettings")
    A_TrayMenu.Add(Tx("TrayAddProgram"), (*) => PickWindow(AddProgramFromClick, "PickAdd"))
    A_TrayMenu.Add(Tx("TrayCropActive"), (*) => PickWindow(CropForWindow, "PickCrop"))
    A_TrayMenu.Add(Tx("UI_Hotkeys") "…", OpenHotkeys)
    A_TrayMenu.Add()
    A_TrayMenu.Add(Cfg.Paused ? Tx("TrayResume") : Tx("TrayPause"), TogglePause)
    A_TrayMenu.Add(IsAutostartOn() ? Tx("TrayDisableStartup") : Tx("TrayEnableStartup"), ToggleAutostart)
    A_TrayMenu.Add()
    A_TrayMenu.Add(Tx("TrayExit"), (*) => ExitApp())
}

TogglePause(*)
{
    global Cfg, Engine, SUI

    Cfg.Paused := !Cfg.Paused
    Engine.Checked.Clear()
    QueueSave()

    BuildTray()
    UpdateTrayIcon()
    SetTimer(UpdateTrayIcon, -200)      ; once more after the menu was rebuilt

    if !Cfg.Paused
        SetTimer(ScanWindows.Bind(true), -100)

    ShowStatus(Cfg.Paused ? Tx("Paused") : Tx("Resumed"))

    if IsObject(SUI)
    {
        try
            SUI.PauseTgl.Set(!Cfg.Paused)
    }
}


;--- Autostart (scheduled task with highest privileges) -------------------------

IsAutostartOn()
{
    global AutostartState

    if (AutostartState = "")
        AutostartState := (RunWait(A_ComSpec ' /c schtasks /Query /TN "WindowRatioLock"', , "Hide") = 0)

    return AutostartState
}

EnableStartup()
{
    global AutostartState

    if A_IsCompiled
        tr := '\"' A_ScriptFullPath '\"'
    else
        tr := '\"' A_AhkPath '\" \"' A_ScriptFullPath '\"'

    cmd := 'schtasks /Create /TN "WindowRatioLock" /TR "' tr '" /SC ONLOGON /RL HIGHEST /F'

    if (RunWait(A_ComSpec " /c " cmd, , "Hide") != 0)
    {
        ShowStatus(Tx("AutostartFailed"))
        return false
    }

    AutostartState := true
    BuildTray()
    ShowStatus(Tx("AutostartEnabled"))
    return true
}

DisableStartup()
{
    global AutostartState

    RunWait(A_ComSpec ' /c schtasks /Delete /TN "WindowRatioLock" /F', , "Hide")

    AutostartState := false
    BuildTray()
    ShowStatus(Tx("AutostartDisabled"))
    return true
}

ToggleAutostart(*)
{
    global SUI

    ok := IsAutostartOn() ? DisableStartup() : EnableStartup()

    if (ok && IsObject(SUI))
    {
        try
            SUI.AutoTgl.Set(IsAutostartOn())
    }
}


;--- Picking a window with a mouse click -------------------------------------------

CancelPick()
{
    global SelectionState, SettingsGui

    st := SelectionState

    if !IsObject(st)
        return

    SelectionState := 0

    try
        SetTimer(st.Timer, 0)

    try
        Hotkey("~LButton", st.Click, "Off")

    try
        st.Gui.Destroy()

    ; bring the settings window back if it was hidden for the selection
    if st.HidSettings
    {
        try
            SettingsGui.Show()
    }
}

; Lets the user click a window and then calls callback(hwnd).
; textKey: language key of the message that tells WHICH action is waiting for the click.
PickWindow(callback, textKey := "SelectWindowCountdown")
{
    global SelectionState, Cfg, SettingsGui

    ; not while the crop tool is open
    if Cfg.Selecting
        return

    CancelPick()
    UI.Init()

    ; hide the settings window while picking, so it cannot cover the window to click
    hid := false

    if IsObject(SettingsGui)
    {
        try
        {
            if DllCall("IsWindowVisible", "Ptr", SettingsGui.Hwnd)
            {
                SettingsGui.Hide()
                hid := true
            }
        }
    }

    g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 -DPIScale", Tx("SelectWindowTitle"))
    g.BackColor := UI.Hex(UI.CARD)
    g.MarginX := UI.S(30)
    g.MarginY := UI.S(22)
    g.SetFont("s13 bold c" UI.Hex(UI.TEXT), "Segoe UI")
    txt := g.AddText("Center r2 w" UI.S(520), Tx(textKey, 10))

    g.Show("NoActivate AutoSize x-32000 y-32000")
    g.GetPos(, , &w, &h)
    MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
    g.Move(l + (r - l - w) // 2, t + (b - t - h) // 2)
    ApplyRounded(g.Hwnd, w, h, UI.S(16))

    state := {Gui: g, Text: txt, Attempts: 0, Callback: callback, Timer: 0, Click: 0, Key: textKey, HidSettings: hid}
    state.Timer := PickTick.Bind(state)
    state.Click := PickClick.Bind(state)
    SelectionState := state

    Hotkey("~LButton", state.Click, "On")
    SetTimer(state.Timer, 1000)
}

PickTick(state)
{
    state.Attempts++

    if (state.Attempts >= 10)
    {
        CancelPick()
        ShowStatus(Tx("NoWindowSelected"))
        return
    }

    state.Text.Text := Tx(state.Key, 10 - state.Attempts)
}

PickClick(state, *)
{
    MouseGetPos(, , &hwnd)

    if (!hwnd || hwnd = state.Gui.Hwnd || !IsMainWindow(hwnd))
        return

    cls := ""

    try
        cls := WinGetClass("ahk_id " hwnd)

    if (cls = "Progman" || cls = "WorkerW")
        return

    try
    {
        if (WinGetPID("ahk_id " hwnd) = ProcessExist())     ; ignore our own windows
            return
    }

    callback := state.Callback
    CancelPick()
    SetTimer(() => callback(hwnd), -10)
}


;--- Adding programs -----------------------------------------------------------------

; Adds the program of a window (or returns the existing entry). 0 on failure.
AddProgramFromWindow(hwnd, quiet := false)
{
    global Programs

    try
    {
        name := WinGetProcessName("ahk_id " hwnd)
        path := ""

        try
            path := WinGetProcessPath("ahk_id " hwnd)
    }
    catch
    {
        ShowStatus(Tx("ProgramNotDetected"))
        return 0
    }

    if Programs.Has(name)
    {
        if !quiet
            ShowStatus(Tx("ProgramAlreadyAdded", DisplayProgramName(name)))

        return Programs[name]
    }

    prog := Program(name, path)
    Programs[name] := prog
    QueueSave()

    SettingsProgramAdded(name)

    if !quiet
        ShowStatus(Tx("ProgramAdded", DisplayProgramName(name)))

    RescanAll()
    return prog
}

AddProgramFromClick(hwnd)
{
    AddProgramFromWindow(hwnd)
}

; Crop tool for a clicked / active window (adds the program if necessary)
CropForWindow(hwnd)
{
    prog := AddProgramFromWindow(hwnd, true)

    if prog
        StartManualCrop(prog, hwnd)
}

; True for windows that belong to this script (settings, hotkeys, overlays ...)
IsOwnWindow(hwnd)
{
    try
        return (WinGetPID("ahk_id " hwnd) = ProcessExist())
    catch
        return false
}

; The window "the user means" for actions on the active window: the active window, or - if one
; of our own windows has the focus - the last foreign window that was active before.
ActiveForeignWindow()
{
    global Engine

    hwnd := WinExist("A")

    if (hwnd && IsMainWindow(hwnd) && !IsOwnWindow(hwnd))
        return hwnd

    h := Engine.LastForeground

    if (h && DllCall("IsWindow", "Ptr", h) && IsMainWindow(h) && !IsOwnWindow(h))
        return h

    return 0
}

CropActiveWindow(*)
{
    global Cfg

    if Cfg.Selecting
        return

    hwnd := ActiveForeignWindow()

    if !hwnd
    {
        ShowStatus(Tx("NoWindowSelected"))
        return
    }

    CropForWindow(hwnd)
}

; Returns the configured Program of a window (shows a message and returns 0 if it is not in the list)
ConfiguredProgramOf(hwnd)
{
    global Programs

    ; take over edits that are still pending in the settings window first, so they cannot
    ; overwrite the change the caller is about to make
    SettingsFlush()

    name := ""

    try
        name := WinGetProcessName("ahk_id " hwnd)

    if (name = "")
    {
        ShowStatus(Tx("ProgramNotDetected"))
        return 0
    }

    if !Programs.Has(name)
    {
        ShowStatus(Tx("NotConfigured", DisplayProgramName(name)))
        return 0
    }

    return Programs[name]
}

;--- Actions that need to know WHICH program is meant -------------------------------
; Their hotkeys work like the "+ Add" button: after the shortcut the user clicks the window
; of the program.

HotAddProgram(*)
{
    PickWindow(AddProgramFromClick, "PickAdd")
}

HotRemoveProgram(*)
{
    PickWindow(RemoveProgramFromWindow, "PickRemove")
}

HotToggleProgram(*)
{
    PickWindow(ToggleProgramFromWindow, "PickProgPause")
}

HotSwitchArea(*)
{
    PickWindow(SwitchAreaFromWindow, "PickArea")
}

HotSwitchPosition(*)
{
    PickWindow(SwitchPositionFromWindow, "PickPosition")
}

; HOLD hotkey: while the key is held, the position mode is inverted (Centered <-> Top left)
; for window resizing. Releasing the key returns to the selected mode.
HotPosHold(*)
{
    global Cfg

    if Cfg.PosOverride
        return                           ; key auto-repeat

    if (HotkeyBaseKey(Cfg.Hotkeys["poshold"].Key) = "")
        return

    Cfg.PosOverride := true
    SetTimer(PosHoldPoll, 20)
    ShowStatus(Tx("PosHoldActive"))
}

PosHoldPoll()
{
    global Cfg

    key := HotkeyBaseKey(Cfg.Hotkeys["poshold"].Key)

    if (key = "" || !GetKeyState(key, "P"))
    {
        Cfg.PosOverride := false
        SetTimer(PosHoldPoll, 0)
    }
}

RemoveProgramFromWindow(hwnd)
{
    global Programs

    prog := ConfiguredProgramOf(hwnd)

    if !prog
        return

    name := prog.Name
    Programs.Delete(name)
    QueueSave()
    RescanAll()

    ShowStatus(Tx("ProgramRemoved", DisplayProgramName(name)))
    SettingsReloadList()
}

; Pause / resume a single program (the "Active" switch of that program)
ToggleProgramFromWindow(hwnd)
{
    prog := ConfiguredProgramOf(hwnd)

    if !prog
        return

    prog.Enabled := !prog.Enabled
    QueueSave()
    RescanAll()

    ShowStatus(Tx(prog.Enabled ? "ProgramResumed" : "ProgramPaused", DisplayProgramName(prog.Name)))
    SettingsReloadList()
}

; Switch a program between "Centered" and "Top left" position mode
SwitchPositionFromWindow(hwnd)
{
    prog := ConfiguredProgramOf(hwnd)

    if !prog
        return

    prog.Position := (prog.Position = "CENTER") ? "TOPLEFT" : "CENTER"
    QueueSave()

    ShowStatus(Tx(prog.Position = "CENTER" ? "PosNowCenter" : "PosNowTopLeft", DisplayProgramName(prog.Name)))
    SettingsReloadList()
}

; Switch a program between "Window" and "Content" mode
SwitchAreaFromWindow(hwnd)
{
    prog := ConfiguredProgramOf(hwnd)

    if !prog
        return

    prog.Area := (prog.Area = "CLIENT") ? "WINDOW" : "CLIENT"
    QueueSave()
    RescanAll()

    ShowStatus(Tx(prog.Area = "CLIENT" ? "AreaNowContent" : "AreaNowWindow", DisplayProgramName(prog.Name)))
    SettingsReloadList()
}


;--- Exit ---------------------------------------------------------------------------------

Cleanup(*)
{
    global ToastGui

    FlushConfig()
    StopLive()
    RemoveHooks()
    CancelPick()
    StopHotkeyCapture()

    ; never leave the mouse confined if the crop tool was active
    DllCall("ClipCursor", "Ptr", 0)

    if IsObject(ToastGui)
    {
        try
            ToastGui.Destroy()
    }

    CloseHotkeys()
    CloseSettings()
    FreeWindowIcons()
    UI.Shutdown()
}
