#Requires AutoHotkey v2.0

;==============================================================================
; Hotkeys - configurable global shortcuts
;
; Every shortcut can be switched on/off and rebound. The settings are stored in
; Settings.ini ([Hotkeys]) and registered dynamically at startup and on every change.
;==============================================================================

global HotRegistered := Map()      ; id -> key string that is currently registered
global HotCapture := 0             ; active InputHook while a new shortcut is recorded
global HotTimer := 0               ; timeout timer of the recording
global HotkeysGui := 0
global HKS := 0                    ; state of the hotkey window


; Function that runs for a shortcut id
HotkeyHandler(id)
{
    switch id
    {
        case "add":
            return HotAddProgram
        case "remove":
            return HotRemoveProgram
        case "progpause":
            return HotToggleProgram
        case "area":
            return HotSwitchArea
        case "position":
            return HotSwitchPosition
        case "poshold":
            return HotPosHold
        case "crop":
            return CropActiveWindow
        case "pause":
            return TogglePause
    }

    return 0
}

; Order and label keys of the shortcuts in the Hotkeys window
HotkeyRows()
{
    return [
        ["add", "HK_Add"],
        ["remove", "HK_Remove"],
        ["progpause", "HK_ProgPause"],
        ["area", "HK_Area"],
        ["position", "HK_Position"],
        ["poshold", "HK_PosHold"],
        ["crop", "HK_Crop"],
        ["pause", "HK_Pause"]
    ]
}

; Registers all enabled shortcuts (and removes the previous registrations)
RegisterHotkeys()
{
    global Cfg, HotRegistered

    UnregisterHotkeys()

    for id, hk in Cfg.Hotkeys
    {
        if (!hk.On || hk.Key = "")
            continue

        fn := HotkeyHandler(id)

        if !fn
            continue

        try
        {
            Hotkey(hk.Key, fn, "On")
            HotRegistered[id] := hk.Key
        }
        catch
            ShowStatus(Tx("HK_Invalid"))
    }
}

UnregisterHotkeys()
{
    global HotRegistered

    for id, key in HotRegistered.Clone()
    {
        try
            Hotkey(key, "Off")
    }

    HotRegistered.Clear()
}

; Key without its modifier prefix: "^!z" -> "z"
HotkeyBaseKey(key)
{
    i := 1

    while (i <= StrLen(key) && InStr("^!+#<>*~$", SubStr(key, i, 1)))
        i++

    return SubStr(key, i)
}

; "^!c" -> "Ctrl + Alt + C"
HotkeyText(key)
{
    names := Map("^", "Ctrl", "!", "Alt", "+", "Shift", "#", "Win")
    parts := []
    i := 1

    while (i <= StrLen(key) && InStr("^!+#", SubStr(key, i, 1)))
    {
        parts.Push(names[SubStr(key, i, 1)])
        i++
    }

    base := SubStr(key, i)
    parts.Push(StrLen(base) = 1 ? StrUpper(base) : base)

    text := ""

    for p in parts
        text .= (text = "" ? "" : " + ") p

    return text
}

; Checks a recorded shortcut; returns "" if fine, otherwise a language key with the problem
HotkeyProblem(id, key)
{
    global Cfg

    ; Without a modifier a shortcut would block normal typing (function keys are fine)
    if (!RegExMatch(key, "^[\^!+#]") && !RegExMatch(key, "i)^F\d{1,2}$"))
        return "HK_NeedMod"

    for otherId, hk in Cfg.Hotkeys
    {
        if (otherId != id && hk.Key = key)
            return "HK_Duplicate"
    }

    return ""
}


;==============================================================================
; Recording a new shortcut
;==============================================================================

StopHotkeyCapture()
{
    global HotCapture, HotTimer

    if HotTimer
    {
        SetTimer(HotTimer, 0)
        HotTimer := 0
    }

    if IsObject(HotCapture)
    {
        try
            HotCapture.Stop()

        HotCapture := 0
    }
}

; onDone(key) is called with the recorded key string, or "" if cancelled / timed out
StartHotkeyCapture(onDone)
{
    global HotCapture, HotTimer

    StopHotkeyCapture()

    ; no shortcut may fire while the user presses the new combination
    UnregisterHotkeys()

    ih := InputHook("")
    ih.KeyOpt("{All}", "NS")                 ; notify about every key and suppress it
    ih.OnKeyDown := HotkeyCaptureKey.Bind(onDone)
    HotCapture := ih
    ih.Start()

    HotTimer := HotkeyCaptureTimeout.Bind(onDone)
    SetTimer(HotTimer, -12000)
}

HotkeyCaptureTimeout(onDone)
{
    global HotCapture

    if IsObject(HotCapture)
    {
        StopHotkeyCapture()
        onDone("")
    }
}

HotkeyCaptureKey(onDone, ih, vk, sc)
{
    ; ignore pure modifier keys (Shift, Ctrl, Alt, Win)
    if (vk = 0x10 || vk = 0x11 || vk = 0x12 || vk = 0x5B || vk = 0x5C || (vk >= 0xA0 && vk <= 0xA5))
        return

    name := GetKeyName(Format("vk{:X}sc{:X}", vk, sc))

    StopHotkeyCapture()

    if (name = "Escape" || name = "")
    {
        SetTimer(() => onDone(""), -1)
        return
    }

    mods := ""

    if GetKeyState("Ctrl", "P")
        mods .= "^"

    if GetKeyState("Alt", "P")
        mods .= "!"

    if GetKeyState("Shift", "P")
        mods .= "+"

    if (GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
        mods .= "#"

    key := mods name

    ; leave the hook callback before doing real work
    SetTimer(() => onDone(key), -1)
}


;==============================================================================
; Hotkey window
;==============================================================================

OpenHotkeys(*)
{
    global HotkeysGui, HKS, Cfg

    if IsObject(HotkeysGui)
    {
        try
        {
            HotkeysGui.Show()
            return
        }
        catch
            HotkeysGui := 0
    }

    UI.Init()

    g := Gui("+AlwaysOnTop -DPIScale", Tx("HK_Title"))
    g.BackColor := UI.Hex(UI.BG)
    g.MarginX := 0
    g.MarginY := 0
    g.SetFont("s10 c" UI.Hex(UI.TEXT), "Segoe UI")
    g.OnEvent("Close", CloseHotkeys)
    g.OnEvent("Escape", CloseHotkeys)
    HotkeysGui := g
    UI.DarkTitleBar(g.Hwnd, UI.Mode = "DARK")
    ApplyWindowIcon(g.Hwnd)

    UI.MakeCard(g, 20, 20, 620, 486, Tx("HK_Title"), DrawHotkeyCard)

    rows := Map()

    for i, item in HotkeyRows()
    {
        id := item[1]
        y := 20 + 58 + (i - 1) * 46
        hk := Cfg.Hotkeys[id]

        row := {Id: id}
        row.KeyBtn := UIButton(g, 320, y, 160, 36, HotkeyText(hk.Key), HotkeyRebind.Bind(id), "ghost")
        row.Tgl := UIToggle(g, 494, y + 6, hk.On, HotkeyToggled.Bind(id))
        row.ResetBtn := UIButton(g, 546, y, 84, 36, Tx("HK_Reset"), HotkeyReset.Bind(id), "ghost")
        rows[id] := row
    }

    HKS := {Rows: rows}

    g.Show("Center w" UI.S(660) " h" UI.S(526))
}

DrawHotkeyCard(cv)
{
    for i, item in HotkeyRows()
        cv.Text(Tx(item[2]), 20, 58 + (i - 1) * 46, 285, 36, UI.TEXT, 13.5)

    cv.Text(Tx("HK_Hint"), 20, 432, 580, 40, UI.MUTED, 11.5, false, 0, true)
}

; Shows the stored shortcut of a row again
HotkeyRefreshRow(id)
{
    global HKS, Cfg

    if !IsObject(HKS)
        return

    row := HKS.Rows[id]
    row.KeyBtn.SetLabel(HotkeyText(Cfg.Hotkeys[id].Key))
    row.Tgl.Set(Cfg.Hotkeys[id].On, false, false)
}

HotkeyRebind(id, *)
{
    global HKS

    if !IsObject(HKS)
        return

    HKS.Rows[id].KeyBtn.SetLabel(Tx("HK_Press"))
    StartHotkeyCapture(HotkeyCaptured.Bind(id))
}

HotkeyCaptured(id, key)
{
    global Cfg

    if (key != "")
    {
        problem := HotkeyProblem(id, key)

        if (problem != "")
            ShowStatus(Tx(problem))
        else
        {
            Cfg.Hotkeys[id].Key := key
            QueueSave()
        }
    }

    RegisterHotkeys()
    HotkeyRefreshRow(id)
}

HotkeyToggled(id, value)
{
    global Cfg

    Cfg.Hotkeys[id].On := value ? true : false
    QueueSave()
    RegisterHotkeys()
}

HotkeyReset(id, *)
{
    global Cfg

    defaults := HotkeyDefaults()
    problem := HotkeyProblem(id, defaults[id].Key)

    if (problem = "HK_Duplicate")
    {
        ShowStatus(Tx(problem))
        return
    }

    Cfg.Hotkeys[id].Key := defaults[id].Key
    Cfg.Hotkeys[id].On := defaults[id].On
    QueueSave()
    RegisterHotkeys()
    HotkeyRefreshRow(id)
}

CloseHotkeys(*)
{
    global HotkeysGui, HKS

    StopHotkeyCapture()
    RegisterHotkeys()

    g := HotkeysGui
    HotkeysGui := 0
    HKS := 0

    if IsObject(g)
    {
        try
            g.Destroy()
    }
}
