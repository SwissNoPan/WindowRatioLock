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
        case "altdrag", "alttrans":
            return AltDragHotIf
        case "altwheel":
            return AltWheelHotIf
        case "snapup", "snapdown", "snapleft", "snapright", "altmax":
            return AltSnapHotIf
    }

    return 0
}

; These shortcuts are "modifier + mouse action": only the modifier keys can be changed
IsMouseHotkey(id)
{
    return (id = "altdrag" || id = "altwheel" || id = "alttrans")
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
        ["ratiocycle", "HK_RatioCycle"],
        ["topmost", "HK_Topmost"]
    ]
}

; Ids of the shortcuts that belong to the Alt functions (switched off with the master switch)
AltRowIds()
{
    return ["altdrag", "altwheel", "alttrans", "snapup", "snapdown", "snapleft", "snapright", "altmax", "altexclude"]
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
; Hotkey window: two pages (tabs): shortcuts for the programs / system-wide Alt functions
;==============================================================================

; Positions (card-local) of the elements of the Alt pages
HkLayout()
{
    return {Top: 66, H1: 610, H2: 430
        , Master: 46, SecMove: 96, Drag: 116, Raise: 152, Wheel: 186, Step: 222, Anchor: 254, GlobalPos: 286
        , SecTrans: 330, Trans: 350, TransStep: 386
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

; Remembers a control of the current page (to show / hide it when the tab is switched)
HkReg(obj)
{
    global HKS

    HKS.Pages[HKS.Col].Push(obj)

    return obj
}

; A card (picture) of the current page
HkCard(g, x, y, w, h, title, drawFn)
{
    pic := UI.MakeCard(g, x, y, w, h, title, drawFn)
    HkReg({Ctrl: pic})

    return pic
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
    HKS := {Rows: Map(), Corners: Map(), Pages: [[], []], Col: 1, Gui: g}

    tabs := UISegmented(g, 20, 16, 400, 34, [Tx("HK_CardProg"), Tx("UI_AltFunctions")], 1, HotkeyShowPage)
    HKS.Tabs := tabs

    ;--- page 1: shortcuts of the programs ------------------------------------------------------
    HKS.Col := 1
    HkCard(g, 20, L.Top, 540, L.H1, Tx("HK_CardProg"), DrawHotkeyCardLeft)
    AddHotkeyRows(g, HotkeyRowsLeft(), 20)

    ;--- page 2, left card: move / resize / transparency -----------------------------------------
    HKS.Col := 2
    HKS.CardA := HkCard(g, 20, L.Top, 540, L.H2, Tx("HK_CardMove"), DrawAltCardA)

    ; master switch: the same switch as in the main window
    HKS.Master := HkReg(UIToggle(g, 20 + 456, L.Top + L.Master + 8, Cfg.AltFunctions, HotkeyMasterToggled))

    AddAltRow(g, "altdrag", L.Drag, 20)
    HKS.Raise := HkReg(UIToggle(g, 20 + 392, L.Top + L.Raise + 2, Cfg.AltDragRaise, HotkeyRaiseToggled))

    AddAltRow(g, "altwheel", L.Wheel, 20)
    HKS.Slider := HkReg(UISlider(g, 20 + 252, L.Top + L.Step, 272, 2, 20, Cfg.AltWheelStep, HotkeyWheelStep
        , (v) => Round(v) " %", UI.CARD, 54))
    HKS.Anchor := HkReg(UISegmented(g, 20 + 252, L.Top + L.Anchor, 272, 30, [Tx("TopLeft"), Tx("Center")]
        , (Cfg.AltWheelAnchor = "TOPLEFT") ? 1 : 2, HotkeyWheelAnchor))
    HKS.GlobalPos := HkReg(UIToggle(g, 20 + 392, L.Top + L.GlobalPos + 4, Cfg.AltWheelGlobalPos, HotkeyGlobalPosToggled))

    AddAltRow(g, "alttrans", L.Trans, 20)
    HKS.TransSlider := HkReg(UISlider(g, 20 + 252, L.Top + L.TransStep, 272, 1, 20, Cfg.AltTransStep, HotkeyTransStep
        , (v) => Round(v) " %", UI.CARD, 54))

    ;--- page 2, right card: snapping / maximize / exceptions ------------------------------------
    HKS.CardB := HkCard(g, 580, L.Top, 540, L.H2, Tx("HK_CardSnap"), DrawAltCardB)

    for i, id in ["snapup", "snapdown", "snapleft", "snapright"]
        AddSnapRow(g, id, L.Snap0 + (i - 1) * 38, 580)

    for i, id in AltCornerIds()
        HKS.Corners[id] := HkReg(UIToggle(g, 580 + 436, L.Top + L.Snap0 + (i - 1) * 38 + 4, Cfg.Hotkeys[id].On
            , HotkeyCornerToggled.Bind(id)))

    HKS.KeepRatio := HkReg(UIToggle(g, 580 + 392, L.Top + L.KeepRatio + 4, Cfg.AltSnapKeepRatio, HotkeyKeepRatioToggled))

    AddAltRow(g, "altmax", L.Max, 580)
    AddAltRow(g, "altexclude", L.Exclude, 580)
    HKS.ExBtn := HkReg(UIButton(g, 580 + 20, L.Top + L.ExBtn, 500, 32, Tx("HK_Exceptions"), OpenAltExceptions, "ghost"))

    ; gray out the parts that are switched off
    HotkeyApplyAltState()

    HotkeyShowPage(1, true)
}

; Shows page 1 (programs) or 2 (Alt functions) and fits the window to it
HotkeyShowPage(idx, first := false)
{
    global HKS

    if !IsObject(HKS)
        return

    L := HkLayout()
    HKS.Col := idx

    for i, page in HKS.Pages
    {
        for obj in page
        {
            try
                obj.Ctrl.Visible := (i = idx)
        }
    }

    w := (idx = 1) ? 580 : 1140
    h := L.Top + ((idx = 1) ? L.H1 : L.H2) + 20

    if first
        HKS.Gui.Show("Center w" UI.S(w) " h" UI.S(h))
    else
        HKS.Gui.Show("w" UI.S(w) " h" UI.S(h))
}

; One row per shortcut (page 1): key button, on/off switch, reset button
AddHotkeyRows(g, items, cardX)
{
    global Cfg, HKS

    L := HkLayout()

    for i, item in items
    {
        id := item[1]
        y := L.Top + 58 + (i - 1) * 38
        hk := Cfg.Hotkeys[id]

        row := {Id: id}
        row.KeyBtn := HkReg(UIButton(g, cardX + 252, y, 132, 32, HotkeyText(hk.Key), HotkeyRebind.Bind(id), "ghost"))
        row.Tgl := HkReg(UIToggle(g, cardX + 392, y + 4, hk.On, HotkeyToggled.Bind(id)))
        row.ResetBtn := HkReg(UIButton(g, cardX + 446, y, 78, 32, Tx("HK_Reset"), HotkeyReset.Bind(id), "ghost"))
        HKS.Rows[id] := row
    }
}

; A row of a card of page 2 with a label on the left
AddAltRow(g, id, localY, cardX)
{
    global Cfg, HKS

    L := HkLayout()
    y := L.Top + localY
    hk := Cfg.Hotkeys[id]

    row := {Id: id}
    row.KeyBtn := HkReg(UIButton(g, cardX + 252, y, 132, 32, HotkeyText(hk.Key), HotkeyRebind.Bind(id), "ghost"))
    row.Tgl := HkReg(UIToggle(g, cardX + 392, y + 4, hk.On, HotkeyToggled.Bind(id)))
    row.ResetBtn := HkReg(UIButton(g, cardX + 446, y, 78, 32, Tx("HK_Reset"), HotkeyReset.Bind(id), "ghost"))
    HKS.Rows[id] := row
}

; Compact row of the snap halves (no label: the key shows the arrow)
AddSnapRow(g, id, localY, cardX)
{
    global Cfg, HKS

    L := HkLayout()
    y := L.Top + localY
    hk := Cfg.Hotkeys[id]

    row := {Id: id}
    row.KeyBtn := HkReg(UIButton(g, cardX + 20, y, 126, 32, HotkeyText(hk.Key), HotkeyRebind.Bind(id), "ghost"))
    row.Tgl := HkReg(UIToggle(g, cardX + 154, y + 4, hk.On, HotkeyToggled.Bind(id)))
    row.ResetBtn := HkReg(UIButton(g, cardX + 206, y, 44, 32, "↺", HotkeyReset.Bind(id), "ghost"))
    HKS.Rows[id] := row
}

DrawHotkeyCardLeft(cv)
{
    items := HotkeyRowsLeft()

    for i, item in items
        cv.Text(HotkeyRowLabel(item), 20, 58 + (i - 1) * 38, 225, 32, UI.TEXT, 13)

    cv.Text(Tx("HK_Hint"), 20, 58 + items.Length * 38 + 4, 500, 36, UI.MUTED, 11.5, false, 0, true)
}

; Left card of page 2: the texts of switched-off parts are gray
DrawAltCardA(cv)
{
    L := HkLayout()
    st := AltAreaState()

    tc := st.Master ? UI.TEXT : UI.MUTED          ; whole Alt area
    dc := st.Drag ? UI.TEXT : UI.MUTED            ; setting of the move
    wc := st.Wheel ? UI.TEXT : UI.MUTED           ; settings of the wheel resize
    rc := st.Trans ? UI.TEXT : UI.MUTED           ; setting of the transparency

    ; master switch banner (the same switch as in the main window)
    cv.RRect(16, L.Master, 508, 40, 10, UI.FIELD)
    cv.Text(Tx("UI_AltFunctions"), 32, L.Master + 9, 400, 22, UI.TEXT, 15, true)

    cv.Text(Tx("HK_SecMove"), 20, L.SecMove, 500, 20, UI.MUTED, 12, true)
    cv.Text(Tx("HK_AltDrag"), 20, L.Drag, 225, 32, tc, 13)
    cv.Text(Tx("HK_AltRaise"), 40, L.Raise, 340, 28, dc, 11.5, false, 0, true)
    cv.Text(Tx("HK_AltWheel"), 20, L.Wheel, 225, 32, tc, 13)
    cv.Text(Tx("HK_WheelStep"), 40, L.Step, 205, 30, wc, 12.5)
    cv.Text(Tx("HK_WheelAnchor"), 40, L.Anchor, 205, 30, wc, 12.5)
    cv.Text(Tx("HK_WheelGlobalPos"), 40, L.GlobalPos, 340, 32, wc, 11.5, false, 0, true)

    cv.Text(Tx("HK_SecTrans"), 20, L.SecTrans, 500, 20, UI.MUTED, 12, true)
    cv.Text(Tx("HK_AltTrans"), 20, L.Trans, 225, 32, tc, 13)
    cv.Text(Tx("HK_TransStep"), 40, L.TransStep, 205, 30, rc, 12.5)
}

; Right card of page 2
DrawAltCardB(cv)
{
    L := HkLayout()
    st := AltAreaState()

    tc := st.Master ? UI.TEXT : UI.MUTED
    sc := st.Snap ? UI.TEXT : UI.MUTED

    cv.Text(Tx("HK_SecSnap"), 20, L.SecSnap, 500, 20, UI.MUTED, 12, true)
    cv.Text(Tx("HK_SnapHalves"), 20, L.Cols, 240, 18, UI.MUTED, 11.5)
    cv.Text(Tx("HK_SnapCorners"), 276, L.Cols, 244, 18, UI.MUTED, 11.5)

    for i, id in AltCornerIds()
        cv.Text(AltCornerText(id), 276, L.Snap0 + (i - 1) * 38, 150, 32, tc, 13)

    cv.Text(Tx("HK_SnapKeepRatio"), 20, L.KeepRatio, 360, 32, sc, 11.5, false, 0, true)

    cv.Text(Tx("HK_AltMax"), 20, L.Max, 225, 32, tc, 13)
    cv.Text(Tx("HK_AltExclude"), 20, L.Exclude, 225, 32, tc, 13)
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

HotkeyRedrawRight()
{
    global HKS

    if !IsObject(HKS)
        return

    L := HkLayout()
    UI.RedrawCard(HKS.CardA, 540, L.H2, Tx("HK_CardMove"), DrawAltCardA)
    UI.RedrawCard(HKS.CardB, 540, L.H2, Tx("HK_CardSnap"), DrawAltCardB)
}

; Enables / grays out the Alt area according to the switches, and shows the state of the master
; switch (it is the same switch as in the main window)
HotkeyApplyAltState()
{
    global HKS

    if !IsObject(HKS)
        return

    st := AltAreaState()

    HKS.Master.Set(st.Master, false, false)

    ; the whole area depends on the master switch
    for id in AltRowIds()
    {
        if !HKS.Rows.Has(id)
            continue

        row := HKS.Rows[id]
        row.KeyBtn.SetEnabled(st.Master)
        row.Tgl.SetEnabled(st.Master)
        row.ResetBtn.SetEnabled(st.Master)
    }

    for id, tgl in HKS.Corners
        tgl.SetEnabled(st.Master)

    HKS.ExBtn.SetEnabled(st.Master)

    ; the settings of a function also depend on its own switch
    HKS.Raise.SetEnabled(st.Drag)
    HKS.Slider.SetEnabled(st.Wheel)
    HKS.Anchor.SetEnabled(st.Wheel)
    HKS.GlobalPos.SetEnabled(st.Wheel)
    HKS.TransSlider.SetEnabled(st.Trans)
    HKS.KeepRatio.SetEnabled(st.Snap)

    HotkeyRedrawRight()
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

HotkeyCornerToggled(id, value)
{
    global Cfg

    Cfg.Hotkeys[id].On := value ? true : false
    QueueSave()
    HotkeyApplyAltState()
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

; Shows the stored shortcut of a row again
HotkeyRefreshRow(id)
{
    global HKS, Cfg

    if !IsObject(HKS)
        return

    if !HKS.Rows.Has(id)
        return

    row := HKS.Rows[id]
    row.KeyBtn.SetLabel(HotkeyText(Cfg.Hotkeys[id].Key))
    row.Tgl.Set(Cfg.Hotkeys[id].On, false, false)

    ; the corners show the keys of their arrows
    if (SubStr(id, 1, 4) = "snap")
        HotkeyRedrawRight()
}

HotkeyRebind(id, *)
{
    global HKS

    if !IsObject(HKS)
        return

    if IsMouseHotkey(id)
    {
        HKS.Rows[id].KeyBtn.SetLabel(Tx("HK_PressMod"))
        StartModifierCapture(ModifierCaptured.Bind(id))
        return
    }

    HKS.Rows[id].KeyBtn.SetLabel(Tx("HK_Press"))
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

    HotkeyCaptured(id, mods (id = "altdrag" ? "LButton" : "WheelUp"))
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

    ; the wheel / snap settings gray out together with their switches
    if IsAltId(id)
        HotkeyApplyAltState()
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

    if IsAltId(id)
        HotkeyApplyAltState()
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
