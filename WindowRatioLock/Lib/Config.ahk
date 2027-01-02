#Requires AutoHotkey v2.0

;==============================================================================
; Config - global settings and the program list
;==============================================================================

global Cfg := {
    File: A_ScriptDir "\Settings.ini",
    Paused: false,
    AltFunctions: false,     ; master switch of all Alt functions (move / wheel resize / snap), off by default
    AltWheelStep: 5,         ; size change in % per notch of the mouse wheel (Alt + wheel)
    AltDragRaise: true,      ; Alt + drag brings the window to the front (false: moves it without raising it)
    MouseCapMove: true,      ; a window with a captured mouse may still be moved (the mouse is free while moving)
    AltWheelEdge: "OTHER",   ; Alt + wheel at the screen edge: "STOP" (cannot grow), "OTHER" (grows to the other side),
                             ; "BEYOND" (grows beyond the edge of the screen)
    GlobalOn: false,         ; global aspect ratio lock for every other window (off by default)
    GlobalRatioW: 16,
    GlobalRatioH: 9,
    GlobalPos: "CENTER",     ; "TOPLEFT" or "CENTER": which point stays fixed
    GlobalExclude: Map(),    ; process names that are exceptions of the global aspect ratio lock
    AltTransStep: 5,         ; transparency change in % per notch (Ctrl + Alt + wheel)
    AutostartTarget: "",     ; file the autostart task points to (to notice that the program was moved)
    NoSave: false,           ; set while settings are imported: the old values must not be written back
    AltWheelAnchor: "CENTER", ; "CENTER" or "TOPLEFT": which point stays fixed when resizing with the wheel
    AltWheelGlobalPos: true,  ; true: this global position also applies to programs with their own position
                              ; setting; false: such programs use their own
    AltSnapKeepRatio: true,   ; true: programs with an aspect ratio keep it when snapped to the screen edges;
                              ; false: they fill the area exactly until they are moved / resized again
    AltExclude: Map(),       ; process names for which the Alt functions (move / resize / snap) are off
    Theme: "SYSTEM",         ; DARK | LIGHT | SYSTEM (follows the Windows app theme)
    Selecting: false,        ; true while a selection overlay is active
    PosOverride: false,      ; true while the "hold to invert position" hotkey is held
    Hotkeys: Map()           ; id -> {Key, On}  (see HotkeyDefaults)
}

Cfg.AltExclude.CaseSense := "Off"
Cfg.GlobalExclude.CaseSense := "Off"

; Stand-in "program" for the global aspect ratio lock: all windows of programs that are not in the list (and not
; exceptions) are handled like a program with these settings (whole window, no automatic corrections)
global GlobalProg := 0

GlobalProgSync()
{
    global Cfg, GlobalProg

    if !IsObject(GlobalProg)
        GlobalProg := Program("*global*")

    GlobalProg.RatioW := Cfg.GlobalRatioW
    GlobalProg.RatioH := Cfg.GlobalRatioH
    GlobalProg.Position := Cfg.GlobalPos
    GlobalProg.Area := "WINDOW"
    GlobalProg.Enabled := true
    GlobalProg.IgnoreMax := true
    GlobalProg.ApplyOnStart := false
    GlobalProg.LiveResize := true
    GlobalProg.AutoCorrect := false
    GlobalProg.Tolerance := 2
}

; Stand-in "program" for windows that are only watched because they were docked with the Alt + arrow keys
; (so they get their size from before docking back when they are taken away). It has no aspect ratio.
global PlainProg := 0

PlainProgGet()
{
    global PlainProg

    if !IsObject(PlainProg)
    {
        PlainProg := Program("*plain*")
        PlainProg.NoRatio := true
        PlainProg.Enabled := true
        PlainProg.IgnoreMax := true
        PlainProg.LiveResize := true
        PlainProg.AutoCorrect := false
        PlainProg.ApplyOnStart := false
    }

    return PlainProg
}

; Aspect ratios that can be chosen as favorites / for monitor profiles
global RatioPresets := ["16:9", "16:10", "4:3", "3:2", "21:9", "32:9", "1:1", "5:4", "9:16", "3:4"]

global Programs := Map()
Programs.CaseSense := "Off"


; All behavior settings apply per program
class Program
{
    __New(name, path := "")
    {
        this.Name := name
        this.Path := path
        this.RatioW := 16
        this.RatioH := 9
        this.Position := "TOPLEFT"      ; TOPLEFT | CENTER
        this.Area := "WINDOW"           ; WINDOW | CLIENT
        this.Enabled := true
        this.CropMode := "AUTO"         ; AUTO | MANUAL (which saved content area is used)
        this.PreferredClass := ""       ; learned class of the content window

        ; Last manual crop: margins in pixels, relative to the client area
        this.ManualSet := false
        this.CropL := 0
        this.CropT := 0
        this.CropR := 0
        this.CropB := 0

        ; Last automatically detected content area (reused until "Re-detect" is pressed)
        this.AutoSaved := false
        this.AutoL := 0
        this.AutoT := 0
        this.AutoR := 0
        this.AutoB := 0
        this.AutoClass := ""
        this.AutoConf := 0

        this.IgnoreMax := true          ; do not touch maximized windows
        this.ApplyOnStart := true       ; adjust when the window appears / on startup
        this.LiveResize := true         ; keep the ratio while dragging
        this.Tolerance := 2             ; allowed deviation in 0.01 steps (1-10)
        this.AutoCorrect := true        ; re-apply the ratio when the program changes its own size / layout
        this.NoRatio := false           ; true: stand-in that only watches docked windows (no aspect ratio at all)

        ; Preferred size and position (outer window rectangle): restored by a shortcut and applied
        ; when the program opens a window. The aspect ratio always has priority over it.
        this.PrefOn := false

        ; Advanced settings (hidden in the "Advanced" window)
        this.AlwaysOnTop := false       ; keep the program's windows in front of all others
        this.Favs := ""                 ; favorite ratios for the shortcut that switches between them: "16:9|21:9"
        this.MonOn := false             ; own ratio / window size per monitor (profiles)
        this.Profiles := Map()          ; monitor name -> {RW, RH (0 = like the program), Has, X, Y, W, H}
        this.PrefX := 0
        this.PrefY := 0
        this.PrefW := 0
        this.PrefH := 0
    }
}


ToInt(value, def := 0)
{
    try
        return Integer(value)
    catch
        return def
}

Clamp(value, lo, hi) => Min(hi, Max(lo, value))


; Default shortcuts (AutoHotkey syntax: ^ = Ctrl, ! = Alt, + = Shift, # = Win).
; All shortcuts are OFF by default - switch on the ones you need in the Hotkeys window.
HotkeyDefaults()
{
    return Map(
        "add", {Key: "^!a", On: false},          ; add a program (click its window)
        "remove", {Key: "^!r", On: false},       ; remove a program (click its window)
        "progpause", {Key: "^!s", On: false},    ; pause / resume one program (click its window)
        "area", {Key: "^!w", On: false},         ; switch Window <-> Content (click its window)
        "position", {Key: "^!d", On: false},     ; switch Centered <-> Top left (click its window)
        "poshold", {Key: "^!y", On: false},      ; HOLD while resizing: use the other position mode
        "crop", {Key: "^!c", On: false},         ; set the content area of the active window
        "pause", {Key: "^!p", On: false},        ; pause / resume everything
        "prefset", {Key: "^!m", On: false},      ; remember the current size and position as the preferred one (click its window)
        "prefrestore", {Key: "^!u", On: false},  ; bring a window to its preferred size and position (click its window)
        "ratiocycle", {Key: "^!f", On: false},   ; switch the active program to the next favorite aspect ratio
        "topmost", {Key: "^!t", On: false},      ; keep a program always in front on/off (click its window)
        "altmax", {Key: "^!Up", On: false},      ; maximize / restore the active window (any window)
        "mousecap", {Key: "^!l", On: false},     ; capture the mouse in the active program (window or content) / release it
        "altexclude", {Key: "^!e", On: false},   ; exclude / include a program for the Alt functions (click its window)
        "globalexclude", {Key: "^!g", On: false}, ; exception of the global aspect ratio lock on/off (click its window)
        ; The Alt functions below are on by default, but only work while the master switch
        ; "Alt functions" (Cfg.AltFunctions, off by default) is on.
        "altdrag", {Key: "!LButton", On: true},  ; hold + drag anywhere in a window: move it
        "altdragalt", {Key: "!+LButton", On: true}, ; the same, with the opposite "bring to front" behavior
        "altwheel", {Key: "!WheelUp", On: true}, ; hold + mouse wheel: resize the window under the mouse
        "alttrans", {Key: "^!WheelUp", On: true}, ; Ctrl + Alt + mouse wheel: change the transparency of the window under the mouse
        "snapup", {Key: "!Up", On: true},        ; snap the active window: upper half
        "snapdown", {Key: "!Down", On: true},    ; lower half
        "snapleft", {Key: "!Left", On: true},    ; left half
        "snapright", {Key: "!Right", On: true},  ; right half
        ; Corners (quarters): two arrow keys together. They have no key of their own (it follows the
        ; arrows above), only an on/off switch.
        "snaptl", {Key: "", On: true},           ; upper left  (up + left)
        "snaptr", {Key: "", On: true},           ; upper right (up + right)
        "snapbl", {Key: "", On: true},           ; lower left  (down + left)
        "snapbr", {Key: "", On: true}            ; lower right (down + right)
    )
}


LoadConfig()
{
    global Cfg, Programs

    f := Cfg.File

    ; Unicode-safe INI file (UTF-16 with BOM) so that paths with special characters survive
    if !FileExist(f)
        FileAppend("", f, "UTF-16")

    Cfg.Paused := (IniRead(f, "General", "Paused", 0) = 1)

    theme := StrUpper(IniRead(f, "General", "Theme", "SYSTEM"))
    Cfg.Theme := (theme = "LIGHT" || theme = "DARK") ? theme : "SYSTEM"

    Lang.SetCode(IniRead(f, "General", "Language", "EN"))

    ; Hotkeys
    Cfg.Hotkeys := HotkeyDefaults()

    for id, hk in Cfg.Hotkeys
    {
        name := StrUpper(SubStr(id, 1, 1)) SubStr(id, 2)
        key := IniRead(f, "Hotkeys", name "Key", hk.Key)
        hk.Key := (key = "") ? hk.Key : key
        hk.On := (IniRead(f, "Hotkeys", name "On", hk.On ? 1 : 0) = 1)
    }

    ; V.3.0: all Alt functions share one master switch. Older files had only "Alt + drag" (as a
    ; general setting or as the hotkey "altdrag"): that becomes the master switch, and every Alt
    ; function is switched on.
    altMaster := IniRead(f, "General", "AltFunctions", "")

    if (altMaster = "")
    {
        Cfg.AltFunctions := (IniRead(f, "Hotkeys", "AltdragOn", 0) = 1 || IniRead(f, "General", "AltDrag", 0) = 1)

        for altId in ["altdrag", "altwheel", "snapup", "snapdown", "snapleft", "snapright", "snaptl", "snaptr", "snapbl", "snapbr"]
            Cfg.Hotkeys[altId].On := true
    }
    else
        Cfg.AltFunctions := (altMaster = 1)

    edge := StrUpper(IniRead(f, "General", "AltWheelEdge", "OTHER"))
    Cfg.AltWheelEdge := (edge = "STOP" || edge = "BEYOND") ? edge : "OTHER"
    Cfg.GlobalOn := (IniRead(f, "General", "GlobalOn", 0) = 1)
    Cfg.GlobalRatioW := Clamp(ToInt(IniRead(f, "General", "GlobalRatioW", 16), 16), 1, 999)
    Cfg.GlobalRatioH := Clamp(ToInt(IniRead(f, "General", "GlobalRatioH", 9), 9), 1, 999)
    Cfg.GlobalPos := (StrUpper(IniRead(f, "General", "GlobalPos", "CENTER")) = "TOPLEFT") ? "TOPLEFT" : "CENTER"

    Cfg.GlobalExclude.Clear()

    Loop ToInt(IniRead(f, "GlobalExclude", "Count", 0))
    {
        gxName := IniRead(f, "GlobalExclude", "Item" A_Index, "")

        if (gxName != "")
            Cfg.GlobalExclude[gxName] := IniRead(f, "GlobalExclude", "Path" A_Index, "")
    }

    GlobalProgSync()

    Cfg.MouseCapMove := (IniRead(f, "General", "MouseCapMove", 1) = 1)
    Cfg.AltDragRaise := (IniRead(f, "General", "AltDragRaise", 1) = 1)
    Cfg.AltTransStep := Clamp(ToInt(IniRead(f, "General", "AltTransStep", 5), 5), 1, 20)
    Cfg.AutostartTarget := IniRead(f, "General", "AutostartTarget", "")
    Cfg.AltWheelGlobalPos := (IniRead(f, "General", "AltWheelGlobalPos", 1) = 1)
    Cfg.AltSnapKeepRatio := (IniRead(f, "General", "AltSnapKeepRatio", 1) = 1)

    altAnchor := StrUpper(IniRead(f, "General", "AltWheelAnchor", "CENTER"))
    Cfg.AltWheelAnchor := (altAnchor = "TOPLEFT") ? "TOPLEFT" : "CENTER"

    Cfg.AltWheelStep := Clamp(ToInt(IniRead(f, "General", "AltWheelStep", 5), 5), 2, 20)

    ; programs excluded from the Alt functions
    Cfg.AltExclude.Clear()

    Loop ToInt(IniRead(f, "AltExclude", "Count", 0))
    {
        exName := IniRead(f, "AltExclude", "Item" A_Index, "")

        if (exName != "")
            Cfg.AltExclude[exName] := IniRead(f, "AltExclude", "Path" A_Index, "")
    }

    ; Older versions stored these values globally -> use them as the start value per program
    legacyIgnore := (IniRead(f, "General", "IgnoreMaximized", 1) = 1) ? 1 : 0
    legacyStart := (IniRead(f, "General", "ApplyOnStart", 1) = 1) ? 1 : 0
    legacyTol := Clamp(ToInt(IniRead(f, "General", "Tolerance", 2), 2), 1, 10)

    Programs.Clear()
    count := ToInt(IniRead(f, "Programs", "Count", 0))

    Loop count
    {
        sec := "Program" A_Index
        name := IniRead(f, sec, "Name", "")

        if (name = "")
            continue

        p := Program(name, IniRead(f, sec, "Path", ""))
        p.RatioW := Max(1, ToInt(IniRead(f, sec, "RatioW", 16), 16))
        p.RatioH := Max(1, ToInt(IniRead(f, sec, "RatioH", 9), 9))
        p.Position := (IniRead(f, sec, "Position", "TOPLEFT") = "CENTER") ? "CENTER" : "TOPLEFT"
        p.Area := (IniRead(f, sec, "Area", "WINDOW") = "CLIENT") ? "CLIENT" : "WINDOW"
        p.Enabled := (IniRead(f, sec, "Enabled", 1) = 1)
        p.CropMode := (IniRead(f, sec, "CropMode", "AUTO") = "MANUAL") ? "MANUAL" : "AUTO"
        p.PreferredClass := IniRead(f, sec, "PreferredClass", "")

        p.CropL := Max(0, ToInt(IniRead(f, sec, "CropL", 0)))
        p.CropT := Max(0, ToInt(IniRead(f, sec, "CropT", 0)))
        p.CropR := Max(0, ToInt(IniRead(f, sec, "CropR", 0)))
        p.CropB := Max(0, ToInt(IniRead(f, sec, "CropB", 0)))
        ; Files from earlier versions have margins but no ManualSet flag
        p.ManualSet := (IniRead(f, sec, "ManualSet", (p.CropL + p.CropT + p.CropR + p.CropB > 0) ? 1 : 0) = 1)

        p.AutoSaved := (IniRead(f, sec, "AutoSaved", 0) = 1)
        p.AutoL := Max(0, ToInt(IniRead(f, sec, "AutoL", 0)))
        p.AutoT := Max(0, ToInt(IniRead(f, sec, "AutoT", 0)))
        p.AutoR := Max(0, ToInt(IniRead(f, sec, "AutoR", 0)))
        p.AutoB := Max(0, ToInt(IniRead(f, sec, "AutoB", 0)))
        p.AutoClass := IniRead(f, sec, "AutoClass", "")
        p.AutoConf := Clamp(ToInt(IniRead(f, sec, "AutoConf", 0)), 0, 100)

        p.IgnoreMax := (IniRead(f, sec, "IgnoreMax", legacyIgnore) = 1)
        p.ApplyOnStart := (IniRead(f, sec, "ApplyOnStart", legacyStart) = 1)
        p.LiveResize := (IniRead(f, sec, "LiveResize", 1) = 1)
        p.Tolerance := Clamp(ToInt(IniRead(f, sec, "Tolerance", legacyTol), legacyTol), 1, 10)
        p.AutoCorrect := (IniRead(f, sec, "AutoCorrect", 1) = 1)
        p.PrefW := ToInt(IniRead(f, sec, "PrefW", 0), 0)
        p.PrefH := ToInt(IniRead(f, sec, "PrefH", 0), 0)
        p.PrefX := ToInt(IniRead(f, sec, "PrefX", 0), 0)
        p.PrefY := ToInt(IniRead(f, sec, "PrefY", 0), 0)
        p.PrefOn := (IniRead(f, sec, "PrefOn", 0) = 1 && p.PrefW >= 100 && p.PrefH >= 60)

        p.AlwaysOnTop := (IniRead(f, sec, "AlwaysOnTop", 0) = 1)
        p.Favs := IniRead(f, sec, "Favs", "")
        p.MonOn := (IniRead(f, sec, "MonOn", 0) = 1)

        Loop ToInt(IniRead(f, sec, "MonCount", 0))
        {
            parts := StrSplit(IniRead(f, sec, "Mon" A_Index, ""), "|")

            if (parts.Length >= 8 && parts[1] != "")
                p.Profiles[parts[1]] := {RW: ToInt(parts[2]), RH: ToInt(parts[3]), Has: (parts[4] = "1")
                    , X: ToInt(parts[5]), Y: ToInt(parts[6]), W: ToInt(parts[7]), H: ToInt(parts[8])}
        }

        Programs[name] := p
    }
}

SaveConfig()
{
    global Cfg, Programs

    SetTimer(SaveConfig, 0)

    ; settings are being imported: the file must not be overwritten with the old values
    if Cfg.NoSave
        return

    f := Cfg.File
    oldCount := ToInt(IniRead(f, "Programs", "Count", 0))

    Loop Max(oldCount, Programs.Count) + 1
    {
        try
            IniDelete(f, "Program" A_Index)
    }

    IniWrite(Cfg.Paused ? 1 : 0, f, "General", "Paused")
    IniWrite(Cfg.AltFunctions ? 1 : 0, f, "General", "AltFunctions")
    IniWrite(Cfg.AltWheelStep, f, "General", "AltWheelStep")
    IniWrite(Cfg.AltDragRaise ? 1 : 0, f, "General", "AltDragRaise")
    IniWrite(Cfg.MouseCapMove ? 1 : 0, f, "General", "MouseCapMove")
    IniWrite(Cfg.AltWheelEdge, f, "General", "AltWheelEdge")
    IniWrite(Cfg.GlobalOn ? 1 : 0, f, "General", "GlobalOn")
    IniWrite(Cfg.GlobalRatioW, f, "General", "GlobalRatioW")
    IniWrite(Cfg.GlobalRatioH, f, "General", "GlobalRatioH")
    IniWrite(Cfg.GlobalPos, f, "General", "GlobalPos")

    try
        IniDelete(f, "GlobalExclude")

    gxCount := 0

    for gxName, gxPath in Cfg.GlobalExclude
    {
        gxCount++
        IniWrite(gxName, f, "GlobalExclude", "Item" gxCount)
        IniWrite(Type(gxPath) = "String" ? gxPath : "", f, "GlobalExclude", "Path" gxCount)
    }

    IniWrite(gxCount, f, "GlobalExclude", "Count")
    IniWrite(Cfg.AltTransStep, f, "General", "AltTransStep")
    IniWrite(Cfg.AutostartTarget, f, "General", "AutostartTarget")
    IniWrite(Cfg.AltWheelAnchor, f, "General", "AltWheelAnchor")
    IniWrite(Cfg.AltWheelGlobalPos ? 1 : 0, f, "General", "AltWheelGlobalPos")
    IniWrite(Cfg.AltSnapKeepRatio ? 1 : 0, f, "General", "AltSnapKeepRatio")

    try
        IniDelete(f, "AltExclude")

    exCount := 0

    for exName, exPath in Cfg.AltExclude
    {
        exCount++
        IniWrite(exName, f, "AltExclude", "Item" exCount)
        IniWrite(Type(exPath) = "String" ? exPath : "", f, "AltExclude", "Path" exCount)
    }

    IniWrite(exCount, f, "AltExclude", "Count")
    IniWrite(Cfg.Theme, f, "General", "Theme")
    IniWrite(Lang.Code, f, "General", "Language")

    for id, hk in Cfg.Hotkeys
    {
        name := StrUpper(SubStr(id, 1, 1)) SubStr(id, 2)
        IniWrite(hk.Key, f, "Hotkeys", name "Key")
        IniWrite(hk.On ? 1 : 0, f, "Hotkeys", name "On")
    }

    index := 1

    for name, p in Programs
    {
        sec := "Program" index

        IniWrite(name, f, sec, "Name")
        IniWrite(p.Path, f, sec, "Path")
        IniWrite(p.RatioW, f, sec, "RatioW")
        IniWrite(p.RatioH, f, sec, "RatioH")
        IniWrite(p.Position, f, sec, "Position")
        IniWrite(p.Area, f, sec, "Area")
        IniWrite(p.Enabled ? 1 : 0, f, sec, "Enabled")
        IniWrite(p.CropMode, f, sec, "CropMode")
        IniWrite(p.PreferredClass, f, sec, "PreferredClass")

        IniWrite(p.ManualSet ? 1 : 0, f, sec, "ManualSet")
        IniWrite(p.CropL, f, sec, "CropL")
        IniWrite(p.CropT, f, sec, "CropT")
        IniWrite(p.CropR, f, sec, "CropR")
        IniWrite(p.CropB, f, sec, "CropB")

        IniWrite(p.AutoSaved ? 1 : 0, f, sec, "AutoSaved")
        IniWrite(p.AutoL, f, sec, "AutoL")
        IniWrite(p.AutoT, f, sec, "AutoT")
        IniWrite(p.AutoR, f, sec, "AutoR")
        IniWrite(p.AutoB, f, sec, "AutoB")
        IniWrite(p.AutoClass, f, sec, "AutoClass")
        IniWrite(p.AutoConf, f, sec, "AutoConf")

        IniWrite(p.IgnoreMax ? 1 : 0, f, sec, "IgnoreMax")
        IniWrite(p.ApplyOnStart ? 1 : 0, f, sec, "ApplyOnStart")
        IniWrite(p.LiveResize ? 1 : 0, f, sec, "LiveResize")
        IniWrite(p.Tolerance, f, sec, "Tolerance")
        IniWrite(p.AutoCorrect ? 1 : 0, f, sec, "AutoCorrect")
        IniWrite(p.PrefOn ? 1 : 0, f, sec, "PrefOn")
        IniWrite(p.PrefX, f, sec, "PrefX")
        IniWrite(p.PrefY, f, sec, "PrefY")
        IniWrite(p.PrefW, f, sec, "PrefW")
        IniWrite(p.PrefH, f, sec, "PrefH")
        IniWrite(p.AlwaysOnTop ? 1 : 0, f, sec, "AlwaysOnTop")
        IniWrite(p.Favs, f, sec, "Favs")
        IniWrite(p.MonOn ? 1 : 0, f, sec, "MonOn")

        monCount := 0

        for monKey, pr in p.Profiles
        {
            monCount++
            IniWrite(monKey "|" pr.RW "|" pr.RH "|" (pr.Has ? 1 : 0) "|" pr.X "|" pr.Y "|" pr.W "|" pr.H, f, sec, "Mon" monCount)
        }

        IniWrite(monCount, f, sec, "MonCount")

        index++
    }

    IniWrite(Programs.Count, f, "Programs", "Count")
}

; Save with a short delay (merges many quick changes into one write)
QueueSave()
{
    SetTimer(SaveConfig, -500)
}

FlushConfig()
{
    SetTimer(SaveConfig, 0)
    SaveConfig()
}
