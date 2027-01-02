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
    A_TrayMenu.Add(Tx("UI_AltFunctions"), ToggleAltFunctions)

    if IsAltOn()
        A_TrayMenu.Check(Tx("UI_AltFunctions"))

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

; What the autostart task starts: the compiled program directly (if the file is missing, Windows
; just does not start it - no error message). Not compiled: the script is started by a small
; "if exist" check, so a deleted / moved script does not cause an AutoHotkey error message at logon.
AutostartCommand()
{
    if A_IsCompiled
        return {Cmd: A_ScriptFullPath, Args: ""}

    return {Cmd: A_ComSpec, Args: '/c if exist "' A_ScriptFullPath '" start "" "' A_AhkPath '" "' A_ScriptFullPath '"'}
}

; Identifies the file the task points to (changes when the program is moved)
AutostartTargetId()
{
    return A_IsCompiled ? A_ScriptFullPath : A_AhkPath "|" A_ScriptFullPath
}

XmlEscape(text)
{
    text := StrReplace(text, "&", "&amp;")
    text := StrReplace(text, "<", "&lt;")
    text := StrReplace(text, ">", "&gt;")

    return StrReplace(text, '"', "&quot;")
}

; Creates (or replaces) the scheduled task: at logon of this user, with the highest privileges, also on
; battery, short delay so the desktop is ready. Returns true if it worked.
CreateAutostartTask()
{
    c := AutostartCommand()
    user := EnvGet("USERDOMAIN") "\" A_UserName

    xml := '<?xml version="1.0" encoding="UTF-16"?>`n'
        . '<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">`n'
        . '  <RegistrationInfo><Description>WindowRatioLock</Description></RegistrationInfo>`n'
        . '  <Triggers><LogonTrigger><Enabled>true</Enabled><UserId>' XmlEscape(user) '</UserId><Delay>PT3S</Delay></LogonTrigger></Triggers>`n'
        . '  <Principals><Principal id="Author"><UserId>' XmlEscape(user) '</UserId><LogonType>InteractiveToken</LogonType>'
        . '<RunLevel>HighestAvailable</RunLevel></Principal></Principals>`n'
        . '  <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>'
        . '<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>'
        . '<AllowHardTerminate>true</AllowHardTerminate><StartWhenAvailable>true</StartWhenAvailable>'
        . '<AllowStartOnDemand>true</AllowStartOnDemand><Enabled>true</Enabled><Hidden>false</Hidden>'
        . '<ExecutionTimeLimit>PT0S</ExecutionTimeLimit><Priority>7</Priority></Settings>`n'
        . '  <Actions Context="Author"><Exec><Command>' XmlEscape(c.Cmd) '</Command>'
        . (c.Args != "" ? '<Arguments>' XmlEscape(c.Args) '</Arguments>' : '') . '</Exec></Actions>`n'
        . '</Task>`n'

    tmp := A_Temp "\WindowRatioLock_task.xml"

    try
    {
        try
            FileDelete(tmp)

        f := FileOpen(tmp, "w", "UTF-16")
        f.Write(xml)
        f.Close()

        rc := RunWait(A_ComSpec ' /c schtasks /Create /TN "WindowRatioLock" /XML "' tmp '" /F', , "Hide")

        try
            FileDelete(tmp)

        if (rc = 0)
            return true
    }

    ; fallback: the simple form of the task
    if A_IsCompiled
        tr := '\"' A_ScriptFullPath '\"'
    else
        tr := '\"' A_AhkPath '\" \"' A_ScriptFullPath '\"'

    cmd := 'schtasks /Create /TN "WindowRatioLock" /TR "' tr '" /SC ONLOGON /RL HIGHEST /F'

    return (RunWait(A_ComSpec " /c " cmd, , "Hide") = 0)
}

EnableStartup()
{
    global AutostartState, Cfg

    if !CreateAutostartTask()
    {
        ShowStatus(Tx("AutostartFailed"))
        return false
    }

    AutostartState := true
    Cfg.AutostartTarget := AutostartTargetId()
    QueueSave()
    BuildTray()
    ShowStatus(Tx("AutostartEnabled"))
    return true
}

DisableStartup()
{
    global AutostartState, Cfg

    RunWait(A_ComSpec ' /c schtasks /Delete /TN "WindowRatioLock" /F', , "Hide")

    AutostartState := false
    Cfg.AutostartTarget := ""
    QueueSave()
    BuildTray()
    ShowStatus(Tx("AutostartDisabled"))
    return true
}

; Called shortly after the start: if autostart is on but the task points to another file (the program was
; moved and started from its new place, or the task was made by an older version), the task is renewed
; silently - the next start of Windows then works again.
AutostartSelfHeal()
{
    global Cfg

    if !IsAutostartOn()
        return

    id := AutostartTargetId()

    if (Cfg.AutostartTarget = id)
        return

    old := Cfg.AutostartTarget

    if CreateAutostartTask()
    {
        Cfg.AutostartTarget := id
        QueueSave()

        if (old != "")
            ShowStatus(Tx("ST_AutostartUpdated"))
    }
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


;--- Preferred size and position ---------------------------------------------------------------

HotPrefSet(*)
{
    PickWindow(PrefSetFromWindow, "PickPrefSet")
}

PrefSetFromWindow(hwnd)
{
    prog := ConfiguredProgramOf(hwnd)

    if prog
        PrefSave(prog, hwnd)
}

HotPrefRestore(*)
{
    PickWindow(PrefRestoreFromWindow, "PickPrefRestore")
}

PrefRestoreFromWindow(hwnd)
{
    prog := ConfiguredProgramOf(hwnd)

    if prog
        PrefRestore(prog, hwnd)
}

; Remembers the current size and position of the window as the preferred ones
PrefSave(prog, hwnd)
{
    name := DisplayProgramName(prog.Name)

    if !SavePreferred(hwnd, prog)
    {
        ShowStatus(Tx("ST_PrefNoWindow", name))
        return false
    }

    ShowStatus(Tx("ST_PrefSet", name, prog.PrefW, prog.PrefH, prog.PrefX, prog.PrefY))
    SUI_UpdatePref()

    return true
}

; Puts the window at its preferred size and position (the aspect ratio still has priority)
PrefRestore(prog, hwnd)
{
    name := DisplayProgramName(prog.Name)

    if !prog.PrefOn
    {
        ShowStatus(Tx("ST_NoPref", name))
        return false
    }

    if !ApplyPreferred(hwnd, prog)
    {
        ShowStatus(Tx("ST_PrefNoWindow", name))
        return false
    }

    ShowStatus(Tx("ST_PrefRestored", name))

    return true
}

PrefDelete(prog)
{
    DeletePreferred(prog)
    ShowStatus(Tx("ST_PrefDeleted", DisplayProgramName(prog.Name)))
    SUI_UpdatePref()
}


;--- Export / import of all settings --------------------------------------------------------------

ExportSettings(*)
{
    global Cfg

    FlushConfig()

    dest := FileSelect("S16", A_Desktop "\WindowRatioLock-Settings.ini", Tx("UI_Export"), "INI (*.ini)")

    if (dest = "")
        return

    if !RegExMatch(dest, "i)\.ini$")
        dest .= ".ini"

    try
    {
        FileCopy(Cfg.File, dest, 1)
        ShowStatus(Tx("ST_Exported"))
    }
    catch
        ShowStatus(Tx("ST_FileFailed"))
}

; Replaces all settings with the ones of a file and restarts the program
ImportSettings(*)
{
    global Cfg

    src := FileSelect(3, A_Desktop, Tx("UI_Import"), "INI (*.ini)")

    if (src = "")
        return

    text := ""

    try
        text := FileRead(src)

    if !InStr(text, "[General]")
    {
        ShowStatus(Tx("ST_ImportInvalid"))
        return
    }

    if (MsgBox(Tx("Q_Import"), "WindowRatioLock", "YesNo Icon?") != "Yes")
        return

    ; the running program must not write its old values back while it restarts
    Cfg.NoSave := true
    SetTimer(SaveConfig, 0)

    try
    {
        FileCopy(src, Cfg.File, 1)
    }
    catch
    {
        Cfg.NoSave := false
        ShowStatus(Tx("ST_FileFailed"))
        return
    }

    Reload()
}


;--- Favorite aspect ratios / always on top (shortcuts) ---------------------------------------

; The favorite ratios of a program as a list of {W, H}
FavList(prog)
{
    list := []

    for item in StrSplit(prog.Favs, "|")
    {
        p := StrSplit(item, ":")

        if (p.Length = 2 && ToInt(p[1]) > 0 && ToInt(p[2]) > 0)
            list.Push({W: ToInt(p[1]), H: ToInt(p[2])})
    }

    return list
}

; A profile of a monitor without any content
NewProfile()
{
    return {RW: 0, RH: 0, Has: false, X: 0, Y: 0, W: 0, H: 0}
}

; Shortcut: the active program gets the next favorite aspect ratio
HotRatioCycle(*)
{
    hwnd := ActiveForeignWindow()

    if !hwnd
    {
        ShowStatus(Tx("NoWindowSelected"))
        return
    }

    prog := ConfiguredProgramOf(hwnd)

    if !prog
        return

    name := DisplayProgramName(prog.Name)
    favs := FavList(prog)

    if (favs.Length = 0)
    {
        ShowStatus(Tx("ST_NoFavs", name))
        return
    }

    er := EffRatio(hwnd, prog)
    idx := 0

    for i, f in favs
    {
        if (f.W = er.W && f.H = er.H)
            idx := i
    }

    nxt := favs[Mod(idx, favs.Length) + 1]

    ; with monitor profiles the ratio of the profile of this monitor is switched
    if prog.MonOn
    {
        key := MonitorKeyOf(hwnd)

        if !prog.Profiles.Has(key)
            prog.Profiles[key] := NewProfile()

        prog.Profiles[key].RW := nxt.W
        prog.Profiles[key].RH := nxt.H
    }
    else
    {
        prog.RatioW := nxt.W
        prog.RatioH := nxt.H
    }

    QueueSave()
    RescanAll()
    ShowStatus(Tx("ST_RatioSet", name, nxt.W, nxt.H))
    SettingsReloadList()
}

; Shortcut: click a window -> its program is kept in front of all other windows (or not any more)
HotTopmost(*)
{
    PickWindow(TopmostFromWindow, "PickTopmost")
}

TopmostFromWindow(hwnd)
{
    prog := ConfiguredProgramOf(hwnd)

    if !prog
        return

    prog.AlwaysOnTop := !prog.AlwaysOnTop
    ApplyTopmostAll(prog, prog.AlwaysOnTop)
    QueueSave()

    ShowStatus(Tx(prog.AlwaysOnTop ? "ST_TopmostOn" : "ST_TopmostOff", DisplayProgramName(prog.Name)))
    AdvRefresh()
}


;--- Capture the mouse in a program ------------------------------------------------------------
; Hotkey: the mouse is confined to the window of the active program (area "Window": the whole window;
; area "Content": only the content area). The same hotkey releases it. It is released automatically
; when the window closes / is minimized or another program becomes the active one.

global MouseCap := {Hwnd: 0, Prog: 0, Rect: ""}

HotMouseCapture(*)
{
    global MouseCap

    if MouseCap.Hwnd
    {
        MouseRelease(true)
        return
    }

    hwnd := ActiveForeignWindow()

    if !hwnd
    {
        ShowStatus(Tx("NoWindowSelected"))
        return
    }

    prog := ConfiguredProgramOf(hwnd)

    if !prog
        return

    MouseCap.Hwnd := hwnd
    MouseCap.Prog := prog
    MouseCap.Rect := ""

    if !MouseCapApply()
    {
        MouseRelease(false)
        return
    }

    SetTimer(MouseCapTick, 250)
    ShowStatus(Tx(prog.Area = "CLIENT" ? "ST_MouseCapContent" : "ST_MouseCapWindow", DisplayProgramName(prog.Name)))
}

; Confines the mouse to the area of the program (again, as the window may have moved / changed)
MouseCapApply()
{
    global MouseCap

    vp := Viewport.Get(MouseCap.Hwnd, MouseCap.Prog)

    if (!vp || vp.W < 10 || vp.H < 10)
        return false

    x1 := vp.X
    y1 := vp.Y
    x2 := vp.X + vp.W
    y2 := vp.Y + vp.H

    ; Area "Window": keep the mouse a few pixels inside the frame, so the sizing border cannot be
    ; grabbed (resizing the window by accident, or Windows ending the capture during a sizing loop)
    if (MouseCap.Prog.Area != "CLIENT")
    {
        inset := MouseCapInset(MouseCap.Hwnd)

        if (x2 - x1 > 2 * inset + 40 && y2 - y1 > 2 * inset + 40)
        {
            x1 += inset
            y1 += inset
            x2 -= inset
            y2 -= inset
        }
    }

    rc := Buffer(16, 0)
    NumPut("Int", x1, "Int", y1, "Int", x2, "Int", y2, rc)

    ; always set again: Windows clears the clip area itself in some situations (sizing / move loops)
    MouseCap.Rect := x1 "," y1 "," x2 "," y2

    return DllCall("ClipCursor", "Ptr", rc) ? true : false
}

; Width of the sizing border inside the visible frame (0 for windows that cannot be resized / are maximized)
MouseCapInset(hwnd)
{
    try
    {
        style := WinGetStyle("ahk_id " hwnd)
        mm := WinGetMinMax("ahk_id " hwnd)
    }
    catch
        return 0

    if (mm != 0 || !(style & 0x40000))
        return 0

    dpi := DllCall("GetDpiForWindow", "Ptr", hwnd, "UInt")

    if !dpi
        dpi := A_ScreenDPI

    return Round(8 * dpi / 96)
}

; Is the mouse captured in this window?
MouseCapIs(hwnd)
{
    global MouseCap

    return (MouseCap.Hwnd && MouseCap.Hwnd = hwnd) ? true : false
}

; The window is being moved by hand. Allowed: the mouse is free meanwhile (the move loop needs it).
; Not allowed: the move loop is stopped and the window goes back.
MouseCapDragStart(hwnd, r)
{
    global MouseCap, Cfg

    if Cfg.MouseCapMove
    {
        DllCall("ClipCursor", "Ptr", 0)
        MouseCap.Rect := ""
    }
    else
        MouseCapBlockMove(hwnd, r)      ; sofort cancelln (kein Timer -> kein Nachziehen des Fensters)
}

MouseCapBlockMove(hwnd, r)
{
    SendMsgTimeout(hwnd, 0x1F)          ; WM_CANCELMODE: ends the move loop (synchronous)

    cur := WinRect(hwnd)

    if (cur && r && (cur.X != r.X || cur.Y != r.Y))
    {
        ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", r.X, "Int", r.Y, "Int", 0, "Int", 0, "UInt", 0x0215)
    }

    MouseCapApply()
}

; After the move: the mouse is captured again
MouseCapDragEnd()
{
    global MouseCap

    if MouseCap.Hwnd
        MouseCapApply()
}

MouseCapTick()
{
    global MouseCap, Cfg, Engine

    hwnd := MouseCap.Hwnd

    if !hwnd
    {
        SetTimer(MouseCapTick, 0)
        return
    }

    ; the manual crop tool uses the mouse area itself
    if Cfg.Selecting
        return

    ; the window is being moved: the mouse stays free until it is dropped
    if (Cfg.MouseCapMove && Engine.Drag.Has(hwnd) && GetKeyState("LButton", "P"))
        return

    mm := 0

    try
        mm := WinGetMinMax("ahk_id " hwnd)
    catch
    {
        MouseRelease(true)
        return
    }

    if (!DllCall("IsWindow", "Ptr", hwnd) || mm = -1)
    {
        MouseRelease(true)
        return
    }

    ; another program became the active one (our own windows do not count)
    fg := WinExist("A")

    if (fg && !IsOwnWindow(fg))
    {
        try
        {
            if (WinGetPID("ahk_id " fg) != WinGetPID("ahk_id " hwnd))
            {
                MouseRelease(true)
                return
            }
        }
    }

    if !MouseCapApply()
        MouseRelease(true)
}

MouseRelease(show := true)
{
    global MouseCap

    SetTimer(MouseCapTick, 0)
    DllCall("ClipCursor", "Ptr", 0)

    MouseCap.Hwnd := 0
    MouseCap.Prog := 0
    MouseCap.Rect := ""

    if show
        ShowStatus(Tx("ST_MouseReleased"))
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

    AltTransRestoreAll()
    CloseHotkeys()
    CloseAdvanced()
    CloseAltWindow()
    CloseGlobalWindow()
    CloseSettings()
    FreeWindowIcons()
    UI.Shutdown()
}
