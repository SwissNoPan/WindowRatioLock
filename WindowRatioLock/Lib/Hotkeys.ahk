#Requires AutoHotkey v2.0

;==============================================================================
; Hotkeys - configurable global shortcuts
;
; Every shortcut can be switched on/off and rebound. The settings are stored in
; Settings.ini ([Hotkeys]) and registered dynamically at startup and on every change.
;
; Left card of the window: shortcuts for the configured programs.
; Right card: the system-wide Alt functions (Alt + drag / wheel / arrow keys, see AltDrag.ahk).
; They only work while the master switch "Alt functions" is on (the area is grayed out otherwise)
; and only react when a suitable window is under the mouse / active (see HotkeyContext),
; otherwise the keys are passed on unchanged.
;==============================================================================

global HotRegistered := Map()      ; id -> {Key, Ctx, Key2} that is currently registered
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
        case "prefset":
            return HotPrefSet
        case "prefrestore":
            return HotPrefRestore
        case "mousecap":
            return HotMouseCapture
        case "ratiocycle":
            return HotRatioCycle
        case "topmost":
            return HotTopmost
        case "altmax":
            return AltMaxToggle
        case "alttrans":
            return AltTransUp                 ; the wheel-down key is registered with it (see RegisterHotkeys)
        case "altdrag":
            return AltDragRun
        case "altdragalt":
            return AltDragRunInvert
        case "snaptl":
            return AltSnapTL
        case "snaptr":
            return AltSnapTR
        case "snapbl":
            return AltSnapBL
        case "snapbr":
            return AltSnapBR
        case "globalexclude":
            return HotGlobalExclude
        case "altwheel":
            return AltWheelUp                 ; the wheel-down key is registered with it (see RegisterHotkeys)
        case "snapup":
            return AltSnapUp
        case "snapdown":
            return AltSnapDown
        case "snapleft":
            return AltSnapLeft
        case "snapright":
            return AltSnapRight
        case "altexclude":
            return HotAltExclude
    }

    return 0
}

; Condition function of a shortcut (HotIf): the shortcut only fires when it returns true,
; otherwise the key is passed on to the program. 0 = always active.
HotkeyContext(id)
{
    switch id
    {
        case "altdrag", "altdragalt", "alttrans":
            return AltDragHotIf
        case "altwheel":
            return AltWheelHotIf
        case "snapup", "snapdown", "snapleft", "snapright", "snaptl", "snaptr", "snapbl", "snapbr", "altmax":
            return AltSnapHotIf
    }

    return 0
}

; These shortcuts are "modifier + mouse action": only the modifier keys can be changed
IsMouseHotkey(id)
{
    return (id = "altdrag" || id = "altdragalt" || id = "altwheel" || id = "alttrans")
}

; Order, label key and (optional) label suffix of the shortcuts in the Hotkeys window
HotkeyRowsLeft()
{
    return [
        ["add", "HK_Add"],
        ["remove", "HK_Remove"],
        ["progpause", "HK_ProgPause"],
        ["area", "HK_Area"],
        ["position", "HK_Position"],
        ["poshold", "HK_PosHold"],
        ["crop", "HK_Crop"],
        ["pause", "HK_Pause"],
        ["prefset", "HK_PrefSet"],
        ["prefrestore", "HK_PrefRestore"],
        ["mousecap", "HK_MouseCap"],
        ["@mousecapmove", "HK_MouseCapMove"],
        ["ratiocycle", "HK_RatioCycle"],
        ["topmost", "HK_Topmost"],
        ["globalexclude", "HK_GlobalExclude"]
    ]
}

; Ids of the shortcuts that belong to the Alt functions (switched off with the master switch)
AltRowIds()
{
    return ["altdrag", "altdragalt", "altwheel", "alttrans", "snapup", "snapdown", "snapleft", "snapright"
        , "snaptl", "snaptr", "snapbl", "snapbr", "altmax", "altexclude"]
}

IsAltId(id)
{
    for a in AltRowIds()
    {
        if (a = id)
            return true
    }

    return false
}

AltCornerIds()
{
    return ["snaptl", "snaptr", "snapbl", "snapbr"]
}

HotkeyRowLabel(item)
{
    return Tx(item[2]) (item.Length >= 3 ? " " item[3] : "")
}

; "!WheelUp" -> "!WheelDown"
HotkeyWheelDown(key)
{
    base := HotkeyBaseKey(key)

    return SubStr(key, 1, StrLen(key) - StrLen(base)) "WheelDown"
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

        ; the Alt functions only work while their master switch is on
        if (IsAltId(id) && !Cfg.AltFunctions)
            continue

        ; "Alt + Shift + drag" belongs to "Alt + drag": off together with it
        if (id = "altdragalt" && !Cfg.Hotkeys["altdrag"].On)
            continue

        fn := HotkeyHandler(id)

        if !fn
            continue

        ctx := HotkeyContext(id)
        rec := {Key: hk.Key, Ctx: ctx, Key2: ""}

        try
        {
            if ctx
                HotIf(ctx)

            Hotkey(hk.Key, fn, "On")

            ; the mouse wheel has two keys: up and down
            if (id = "altwheel" || id = "alttrans")
            {
                rec.Key2 := HotkeyWheelDown(hk.Key)
                Hotkey(rec.Key2, (id = "altwheel") ? AltWheelDown : AltTransDown, "On")
            }

            HotRegistered[id] := rec
        }
        catch
            ShowStatus(Tx("HK_Invalid"))

        HotIf()
    }
}

UnregisterHotkeys()
{
    global HotRegistered

    for id, rec in HotRegistered.Clone()
    {
        try
        {
            if rec.Ctx
                HotIf(rec.Ctx)

            Hotkey(rec.Key, "Off")

            if (rec.Key2 != "")
                Hotkey(rec.Key2, "Off")
        }

        HotIf()
    }

    HotRegistered.Clear()
}

; Modifier prefix of a key string: "^!z" -> "^!"
HotkeyMods(key)
{
    mods := ""
    i := 1

    while (i <= StrLen(key) && InStr("^!+#", SubStr(key, i, 1)))
    {
        mods .= SubStr(key, i, 1)
        i++
    }

    return mods
}

IsCornerId(id)
{
    return (id = "snaptl" || id = "snaptr" || id = "snapbl" || id = "snapbr")
}

; Text of the key button of a row. A corner without an own key shows the keys of its two arrows.
HotkeyLabel(id)
{
    global Cfg

    hk := Cfg.Hotkeys[id]

    if (hk.Key = "" && IsCornerId(id))
        return AltCornerText(id)

    return HotkeyText(hk.Key)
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

    parts.Push(HotkeyBaseText(HotkeyBaseKey(key)))

    text := ""

    for p in parts
        text .= (text = "" ? "" : " + ") p

    return text
}

; Display name of a key without modifiers: "Up" -> "↑", "z" -> "Z"
HotkeyBaseText(base)
{
    if (base = "LButton")
        base := Tx("HK_WordDrag")
    else if (base = "WheelUp" || base = "WheelDown")
        base := Tx("HK_WordWheel")
    else if (base = "Up")
        base := "↑"
    else if (base = "Down")
        base := "↓"
    else if (base = "Left")
        base := "←"
    else if (base = "Right")
        base := "→"
    else if (StrLen(base) = 1)
        base := StrUpper(base)

    return base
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

; The modifier keys that are held right now ("^!+#")
CurrentModifiers()
{
    mods := ""

    if GetKeyState("Ctrl", "P")
        mods .= "^"

    if GetKeyState("Alt", "P")
        mods .= "!"

    if GetKeyState("Shift", "P")
        mods .= "+"

    if (GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
        mods .= "#"

    return mods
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

; For the "modifier + mouse" shortcuts: the user holds the modifier keys and presses Enter.
; onDone(mods): the modifiers ("^!+#"), "-" if none was held, "" if cancelled / timed out
StartModifierCapture(onDone)
{
    global HotCapture, HotTimer

    StopHotkeyCapture()
    UnregisterHotkeys()

    ih := InputHook("")
    ih.KeyOpt("{Enter}{Escape}", "NS")
    ih.OnKeyDown := ModifierCaptureKey.Bind(onDone)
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

ModifierCaptureKey(onDone, ih, vk, sc)
{
    mods := CurrentModifiers()

    StopHotkeyCapture()

    if (vk = 0x1B)
    {
        SetTimer(() => onDone(""), -1)
        return
    }

    result := (mods = "") ? "-" : mods
    SetTimer(() => onDone(result), -1)
}

HotkeyCaptureKey(onDone, ih, vk, sc)
{
    ; ignore pure modifier keys (Shift, Ctrl, Alt, Win)
    if (vk = 0x10 || vk = 0x11 || vk = 0x12 || vk = 0x5B || vk = 0x5C || (vk >= 0xA0 && vk <= 0xA5))
        return

    name := GetKeyName(Format("vk{:X}sc{:X}", vk, sc))

    mods := CurrentModifiers()

    StopHotkeyCapture()

    if (name = "Escape" || name = "")
    {
        SetTimer(() => onDone(""), -1)
        return
    }

    key := mods name

    ; leave the hook callback before doing real work
    SetTimer(() => onDone(key), -1)
}


;==============================================================================
; Hotkey window: shortcuts of the programs (left) and ALL shortcuts of the Alt functions (right)
; The right card has no on/off switches (they are in the window "Alt functions"); entries of functions
; that are switched off are dimmed and marked.
;==============================================================================

HkLayout()
{
    return {Top: 20, H: 650, Hint: 44, OpenBtn: 88, Rows0: 130, Pitch: 36}
}

; Order, label key and (optional) label suffix of the Alt shortcuts in the Hotkeys window
AltShortcutRows()
{
    return [
        ["altdrag", "HK_AltDrag"],
        ["altdragalt", "HK_AltDragAlt"],
        ["altwheel", "HK_AltWheel"],
        ["alttrans", "HK_AltTrans"],
        ["snapup", "HK_Snap", "↑"],
        ["snapdown", "HK_Snap", "↓"],
        ["snapleft", "HK_Snap", "←"],
        ["snapright", "HK_Snap", "→"],
        ["snaptl", "HK_SnapCorner", "↖"],
        ["snaptr", "HK_SnapCorner", "↗"],
        ["snapbl", "HK_SnapCorner", "↙"],
        ["snapbr", "HK_SnapCorner", "↘"],
        ["altmax", "HK_AltMax"],
        ["altexclude", "HK_AltExclude"]
    ]
}

; Is this Alt shortcut active right now (master switch and its own switch)?
AltShortcutOn(id)
{
    global Cfg

    if (id = "altdragalt" && !Cfg.Hotkeys["altdrag"].On)
        return false

    return (Cfg.AltFunctions && Cfg.Hotkeys[id].On) ? true : false
}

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

    L := HkLayout()
    HKS := {Rows: Map(), Gui: g}

    ; left card: shortcuts of the programs (with on/off switches)
    HKS.CardL := UI.MakeCard(g, 20, L.Top, 540, L.H, Tx("HK_CardProg"), DrawHotkeyCardLeft)
    AddHotkeyRows(g, HotkeyRowsLeft(), 20)
    HkApplyLeftState()

    ; right card: the keys of the Alt functions
    HKS.CardR := UI.MakeCard(g, 580, L.Top, 540, L.H, Tx("HK_CardAlt"), DrawHotkeyCardRight)
    HKS.OpenBtn := UIButton(g, 580 + 20, L.Top + L.OpenBtn, 260, 30, Tx("UI_AltFunctions") "…", OpenAltWindow, "ghost")

    for i, item in AltShortcutRows()
    {
        id := item[1]
        y := L.Top + L.Rows0 + (i - 1) * L.Pitch

        row := {Id: id}
        row.KeyBtn := UIButton(g, 580 + 252, y, 132, 30, HotkeyLabel(id), HotkeyRebind.Bind(id), "ghost")
        row.ResetBtn := UIButton(g, 580 + 446, y, 78, 30, Tx("HK_Reset"), HotkeyReset.Bind(id), "ghost")
        HKS.Rows[id] := row
    }

    ; the left rows are in the same map (different ids)
    g.Show("Center w" UI.S(1140) " h" UI.S(L.Top + L.H + 20))
}

; Vertical positions (card-local) of the rows of the left card; rows that start with "@" are small
; switches below a shortcut (indented)
LeftRowYs()
{
    ys := []
    y := 58

    for item in HotkeyRowsLeft()
    {
        ys.Push(y)
        y += (SubStr(item[1], 1, 1) = "@") ? 30 : 36
    }

    ys.Push(y)

    return ys
}

; One row per shortcut (left card): key button, on/off switch, reset button
AddHotkeyRows(g, items, cardX)
{
    global Cfg, HKS

    L := HkLayout()
    ys := LeftRowYs()

    for i, item in items
    {
        id := item[1]
        y := L.Top + ys[i]

        if (SubStr(id, 1, 1) = "@")
        {
            ; switch below "capture the mouse": may the window be moved while the mouse is captured?
            HKS.CapMoveTgl := UIToggle(g, cardX + 392, y + 1, Cfg.MouseCapMove, HotkeyMouseCapMoveToggled)
            continue
        }

        hk := Cfg.Hotkeys[id]

        row := {Id: id}
        row.KeyBtn := UIButton(g, cardX + 252, y, 132, 30, HotkeyLabel(id), HotkeyRebind.Bind(id), "ghost")
        row.Tgl := UIToggle(g, cardX + 392, y + 3, hk.On, HotkeyToggled.Bind(id))
        row.ResetBtn := UIButton(g, cardX + 446, y, 78, 30, Tx("HK_Reset"), HotkeyReset.Bind(id), "ghost")
        HKS.Rows[id] := row
    }
}

DrawHotkeyCardLeft(cv)
{
    global Cfg

    items := HotkeyRowsLeft()
    ys := LeftRowYs()

    for i, item in items
    {
        if (SubStr(item[1], 1, 1) = "@")
            cv.Text(Tx(item[2]), 40, ys[i], 340, 28, Cfg.Hotkeys["mousecap"].On ? UI.TEXT : UI.MUTED, 11.5, false, 0, true)
        else
            cv.Text(HotkeyRowLabel(item), 20, ys[i], 225, 30, UI.TEXT, 13)
    }

    cv.Text(Tx("HK_Hint"), 20, ys[items.Length + 1] + 4, 500, 36, UI.MUTED, 11.5, false, 0, true)
}

; The switch below "capture the mouse" depends on that shortcut
HkApplyLeftState()
{
    global HKS, Cfg

    if !IsObject(HKS)
        return

    HKS.CapMoveTgl.SetEnabled(Cfg.Hotkeys["mousecap"].On)
    UI.RedrawCard(HKS.CardL, 540, HkLayout().H, Tx("HK_CardProg"), DrawHotkeyCardLeft)
}

HotkeyMouseCapMoveToggled(value)
{
    global Cfg

    Cfg.MouseCapMove := value ? true : false
    QueueSave()
}

; Right card: labels dimmed (and marked "off") for functions that are switched off
DrawHotkeyCardRight(cv)
{
    L := HkLayout()

    cv.Text(Tx("HK_AltHint"), 20, L.Hint, 500, 40, UI.MUTED, 11.5, false, 0, true)

    for i, item in AltShortcutRows()
    {
        y := L.Rows0 + (i - 1) * L.Pitch
        on := AltShortcutOn(item[1])

        cv.Text(HotkeyRowLabel(item), 20, y, 225, 30, on ? UI.TEXT : UI.MUTED, 13)

        if !on
            cv.Text(Tx("HK_StateOff"), 392, y, 50, 30, UI.MUTED, 11.5)
    }
}

; Text of the keys of a corner. It follows the keys of its two arrows: "Alt + ↑ + ←"
AltCornerText(id)
{
    global Cfg

    pairs := Map("snaptl", ["snapup", "snapleft"], "snaptr", ["snapup", "snapright"]
        , "snapbl", ["snapdown", "snapleft"], "snapbr", ["snapdown", "snapright"])
    p := pairs[id]

    return HotkeyText(Cfg.Hotkeys[p[1]].Key) " + " HotkeyBaseText(HotkeyBaseKey(Cfg.Hotkeys[p[2]].Key))
}

; Redraws the right card of the Hotkeys window (state of the Alt functions, texts of corner keys)
HkRedrawRight()
{
    global HKS

    if !IsObject(HKS)
        return

    L := HkLayout()
    UI.RedrawCard(HKS.CardR, 540, L.H, Tx("HK_CardAlt"), DrawHotkeyCardRight)
}

; The state of the Alt functions changed: both windows show it
HotkeyApplyAltState()
{
    AltWinApplyState()
    HkRedrawRight()
}

; All the rows (in the Hotkeys window and in the Alt window) that belong to a shortcut
HotkeyRowObjects(id)
{
    global HKS, AWS

    list := []

    if (IsObject(HKS) && HKS.Rows.Has(id))
        list.Push(HKS.Rows[id])

    if (IsObject(AWS) && AWS.Rows.Has(id))
        list.Push(AWS.Rows[id])

    return list
}

; Shows the stored shortcut of a row again
HotkeyRefreshRow(id)
{
    global Cfg

    for row in HotkeyRowObjects(id)
    {
        row.KeyBtn.SetLabel(HotkeyLabel(id))

        if row.HasOwnProp("Tgl")
            row.Tgl.Set(Cfg.Hotkeys[id].On, false, false)
    }

    ; the corners show the keys of their arrows
    if (SubStr(id, 1, 4) = "snap")
    {
        AltWinRedraw()
        HkRedrawRight()
    }
}

HotkeyRebind(id, *)
{
    rows := HotkeyRowObjects(id)

    if (rows.Length = 0)
        return

    if IsMouseHotkey(id)
    {
        for row in rows
            row.KeyBtn.SetLabel(Tx("HK_PressMod"))

        StartModifierCapture(ModifierCaptured.Bind(id))
        return
    }

    for row in rows
        row.KeyBtn.SetLabel(Tx("HK_Press"))

    StartHotkeyCapture(HotkeyCaptured.Bind(id))
}

; Modifier keys recorded for a "modifier + mouse" shortcut
ModifierCaptured(id, mods)
{
    if (mods = "" || mods = "-")
    {
        if (mods = "-")
            ShowStatus(Tx("HK_NeedMod"))

        HotkeyCaptured(id, "")
        return
    }

    HotkeyCaptured(id, mods ((id = "altdrag" || id = "altdragalt") ? "LButton" : "WheelUp"))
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

    ; the settings of a function gray out together with its switch
    if IsAltId(id)
        HotkeyApplyAltState()

    ; settings that belong to the shortcut (other windows show them too)
    if (id = "mousecap")
        HkApplyLeftState()

    if (id = "ratiocycle")
        AdvApplyFavState()
}

; The "Default" button of a shortcut also puts the settings back that belong to it
HotkeyResetExtras(id)
{
    global Cfg, HKS

    switch id
    {
        case "altdrag":
            Cfg.AltDragRaise := true
        case "altwheel":
            Cfg.AltWheelStep := 5
            Cfg.AltWheelEdge := "OTHER"
            Cfg.AltWheelAnchor := "CENTER"
            Cfg.AltWheelGlobalPos := true
        case "alttrans":
            Cfg.AltTransStep := 5
        case "snapup", "snapdown", "snapleft", "snapright", "snaptl", "snaptr", "snapbl", "snapbr":
            Cfg.AltSnapKeepRatio := true
        case "mousecap":
            Cfg.MouseCapMove := true
        default:
            return
    }

    QueueSave()
    AltWinSyncControls()

    if IsObject(HKS)
    {
        try
            HKS.CapMoveTgl.Set(Cfg.MouseCapMove, false, false)
    }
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
    HotkeyResetExtras(id)
    RegisterHotkeys()
    HotkeyRefreshRow(id)

    if IsAltId(id)
        HotkeyApplyAltState()

    if (id = "mousecap")
        HkApplyLeftState()

    if (id = "ratiocycle")
        AdvApplyFavState()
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
