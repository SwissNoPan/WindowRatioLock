#Requires AutoHotkey v2.0

;==============================================================================
; Config - global settings and the program list
;==============================================================================

global Cfg := {
    File: A_ScriptDir "\Settings.ini",
    Paused: false,
    Theme: "SYSTEM",         ; DARK | LIGHT | SYSTEM (follows the Windows app theme)
    Selecting: false,        ; true while a selection overlay is active
    PosOverride: false,      ; true while the "hold to invert position" hotkey is held
    Hotkeys: Map()           ; id -> {Key, On}  (see HotkeyDefaults)
}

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
        "pause", {Key: "^!p", On: false}         ; pause / resume everything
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
        hk.On := (IniRead(f, "Hotkeys", name "On", 0) = 1)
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

        Programs[name] := p
    }
}

SaveConfig()
{
    global Cfg, Programs

    SetTimer(SaveConfig, 0)

    f := Cfg.File
    oldCount := ToInt(IniRead(f, "Programs", "Count", 0))

    Loop Max(oldCount, Programs.Count) + 1
    {
        try
            IniDelete(f, "Program" A_Index)
    }

    IniWrite(Cfg.Paused ? 1 : 0, f, "General", "Paused")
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
