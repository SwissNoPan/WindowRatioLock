#Requires AutoHotkey v2.0

;==============================================================================
; Lang - translations
; Lookup order: Languages.ini (current language) -> built-in texts
; (DE for language DE, otherwise EN). Older Languages.ini files stay compatible.
;==============================================================================

class Lang
{
    static Code := "EN"
    static Loaded := false
    static Cache := Map()
    static Defaults := 0
    static Codes := ["DE", "EN", "FR", "ES", "IT", "NL", "PL", "PT-BR", "TR", "RU", "JA"
        , "KO", "ZH-CN", "CS", "SV", "UK", "HU", "RO", "EL", "DA", "FI", "NO"]

    static DisplayName(code)
    {
        static names := Map(
            "DE", "Deutsch", "EN", "English", "FR", "Français", "ES", "Español",
            "IT", "Italiano", "NL", "Nederlands", "PL", "Polski", "PT-BR", "Português (BR)",
            "TR", "Türkçe", "RU", "Русский", "JA", "日本語", "KO", "한국어",
            "ZH-CN", "简体中文", "CS", "Čeština", "SV", "Svenska", "UK", "Українська",
            "HU", "Magyar", "RO", "Română", "EL", "Ελληνικά", "DA", "Dansk",
            "FI", "Suomi", "NO", "Norsk"
        )
        return names.Has(code) ? names[code] : code
    }

    static IsValid(code)
    {
        for c in Lang.Codes
        {
            if (c = code)
                return true
        }
        return false
    }

    static SetCode(code)
    {
        if Lang.IsValid(code)
            Lang.Code := StrUpper(code)
    }

    static Load()
    {
        Lang.Loaded := true
        Lang.Cache.CaseSense := "Off"

        file := A_ScriptDir "\Languages.ini"

        if !FileExist(file)
            return

        text := ""

        try
            text := FileRead(file, "UTF-8")

        section := ""

        for line in StrSplit(text, "`n", "`r")
        {
            line := Trim(line, " `t" Chr(0xFEFF))

            if (line = "" || SubStr(line, 1, 1) = ";")
                continue

            if RegExMatch(line, "^\[(.+)\]$", &m)
            {
                section := StrUpper(m[1])
                continue
            }

            pos := InStr(line, "=")

            if (section = "" || pos < 2)
                continue

            key := Trim(SubStr(line, 1, pos - 1))
            value := StrReplace(SubStr(line, pos + 1), "\n", "`n")
            Lang.Cache[section "|" key] := value
        }
    }

    static Get(key)
    {
        if !Lang.Loaded
            Lang.Load()

        ck := Lang.Code "|" key

        if Lang.Cache.Has(ck)
            return Lang.Cache[ck]

        if !IsObject(Lang.Defaults)
            Lang.Defaults := LangDefaults()

        if Lang.Defaults.Has(key)
            return (Lang.Code = "DE") ? Lang.Defaults[key][1] : Lang.Defaults[key][2]

        return key
    }
}

; Translates a key; optional arguments replace {1}, {2}, ...
Tx(key, args*)
{
    text := Lang.Get(key)
    return args.Length ? Format(text, args*) : text
}

LangDefaults()
{
    return Map(
        "AppName", ["WindowRatioLock", "WindowRatioLock"],
        "AdminRightsRequired", ["WindowRatioLock benötigt Administratorrechte, um auch Fenster erhöhter Programme anpassen zu können.", "WindowRatioLock needs administrator rights to resize windows of elevated programs."],

        "TrayOpenSettings", ["Einstellungen öffnen", "Open settings"],
        "TrayAddProgram", ["Programm hinzufügen", "Add program"],
        "TrayCropActive", ["Inhaltsbereich festlegen…", "Set content area…"],
        "TrayPause", ["Ratio-Lock pausieren", "Pause Ratio-Lock"],
        "TrayResume", ["Ratio-Lock fortsetzen", "Resume Ratio-Lock"],
        "TrayEnableStartup", ["Mit Windows starten", "Start with Windows"],
        "TrayDisableStartup", ["Autostart deaktivieren", "Disable autostart"],
        "TrayExit", ["Beenden", "Exit"],

        "SettingsWindowTitle", ["WindowRatioLock – Einstellungen", "WindowRatioLock – Settings"],
        "Programs", ["Programme", "Programs"],
        "AspectRatio", ["Seitenverhältnis", "Aspect ratio"],
        "Position", ["Position", "Position"],
        "TopLeft", ["Oben links", "Top left"],
        "Center", ["Zentriert", "Centered"],
        "Area", ["Bereich", "Area"],
        "Window", ["Fenster", "Window"],
        "Content", ["Inhalt", "Content"],

        "ProgramSaved", ["{1} gespeichert", "{1} saved"],
        "ProgramRemoved", ["{1} entfernt", "{1} removed"],
        "ProgramAdded", ["{1} hinzugefügt", "{1} added"],
        "ProgramPaused", ["{1} pausiert", "{1} paused"],
        "ProgramResumed", ["{1} fortgesetzt", "{1} resumed"],
        "AreaNowWindow", ["{1}: Bereich = Fenster", "{1}: area = Window"],
        "AreaNowContent", ["{1}: Bereich = Inhalt", "{1}: area = Content"],
        "PosNowCenter", ["{1}: Position = Zentriert", "{1}: position = Centered"],
        "PosNowTopLeft", ["{1}: Position = Oben links", "{1}: position = Top left"],
        "PosHoldActive", ["Gehalten: Position beim Ändern der Größe umgekehrt", "Holding: position inverted while you resize"],
        "ProgramAlreadyAdded", ["{1} ist bereits in der Liste", "{1} is already in the list"],
        "ProgramNotDetected", ["Programm konnte nicht erkannt werden", "Program could not be detected"],
        "NotConfigured", ["{1} ist nicht in der Liste – bitte zuerst hinzufügen", "{1} is not in the list – please add it first"],
        "NoWindowSelected", ["Kein Fenster ausgewählt", "No window selected"],
        "SelectWindowTitle", ["Fenster auswählen", "Select window"],
        "SelectWindowCountdown", ["Klicke auf das gewünschte Fenster ({1} s)", "Click the desired window ({1} s)"],
        "PickAdd", ["Programm hinzufügen – Fenster anklicken ({1} s)", "Add program – click its window ({1} s)"],
        "PickRemove", ["Programm entfernen – Fenster anklicken ({1} s)", "Remove program – click its window ({1} s)"],
        "PickProgPause", ["Programm pausieren/fortsetzen – Fenster anklicken ({1} s)", "Pause / resume program – click its window ({1} s)"],
        "PickArea", ["Fenster/Inhalt wechseln – Fenster anklicken ({1} s)", "Switch window / content – click its window ({1} s)"],
        "PickPosition", ["Zentriert/Oben links wechseln – Fenster anklicken ({1} s)", "Switch centered / top left – click its window ({1} s)"],
        "PickCrop", ["Inhaltsbereich festlegen – Fenster anklicken ({1} s)", "Set content area – click its window ({1} s)"],
        "AutostartEnabled", ["Autostart aktiviert", "Autostart enabled"],
        "AutostartDisabled", ["Autostart deaktiviert", "Autostart disabled"],
        "AutostartFailed", ["Autostart konnte nicht eingerichtet werden", "Autostart could not be set up"],
        "Paused", ["Ratio-Lock pausiert", "Ratio-Lock paused"],
        "Resumed", ["Ratio-Lock aktiv", "Ratio-Lock active"],

        "UI_Add", ["Hinzufügen", "Add"],
        "UI_Remove", ["Entfernen", "Remove"],
        "UI_Active", ["Aktiv", "Active"],
        "UI_Behavior", ["Verhalten", "Behavior"],
        "UI_LockActive", ["Ratio-Lock aktiv", "Ratio-Lock active"],
        "UI_Autostart", ["Mit Windows starten", "Start with Windows"],
        "UI_IgnoreMax", ["Maximierte ignorieren", "Ignore maximized"],
        "UI_ApplyOnStart", ["Beim Start anpassen", "Apply on launch"],
        "UI_LiveResize", ["Live beim Ziehen", "Live while dragging"],
        "UI_ThemeDark", ["Dunkel", "Dark"],
        "UI_ThemeLight", ["Hell", "Light"],
        "UI_ThemeSystem", ["System", "System"],
        "UI_Tolerance", ["Toleranz", "Tolerance"],
        "UI_PositionHint", ["Die nicht gezogene Kante bleibt stehen.", "The edge you don't drag stays put."],
        "UI_AreaHint", ["Fenster: alles. Inhalt: nur der Bildbereich.", "Window: everything. Content: image area only."],
        "UI_NoProgram", ["Kein Programm ausgewählt", "No program selected"],
        "UI_NoProgramHint", ["Füge ein Programm hinzu, um sein Seitenverhältnis zu sperren.", "Add a program to lock its aspect ratio."],

        "CropTitle", ["Inhaltsbereich", "Content area"],
        "CropManual", ["Manuell festlegen", "Set manually"],
        "CropPreview", ["Vorschau", "Preview"],
        "CropAuto", ["Neu erkennen", "Re-detect"],
        "CropAutoHint", ["Falsch erkannt? Drücke einfach nochmal „Neu erkennen“ – oder lege den Bereich manuell fest.", "Detected wrongly? Just press “Re-detect” again – or set the area manually."],
        "CropHelp", ["Ziehen = neuer Bereich  ·  Kanten oder Ecken ziehen = Größe ändern  ·  Innen ziehen = verschieben  ·  Pfeiltasten = fein (Strg = Größe, Umschalt = ×10)  ·  Enter = übernehmen  ·  Esc = abbrechen", "Drag to draw a new area  ·  drag edges or corners to resize  ·  drag inside to move  ·  arrow keys fine-tune (Ctrl = size, Shift = ×10)  ·  Enter = accept  ·  Esc = cancel"],
        "CropLeft", ["Links", "Left"],
        "CropTop", ["Oben", "Top"],
        "CropWidth", ["Breite", "Width"],
        "CropHeight", ["Höhe", "Height"],
        "CropAccept", ["Übernehmen", "Accept"],
        "CropCancelBtn", ["Abbrechen", "Cancel"],
        "CropSelectAll", ["Ganzes Fenster", "Whole window"],
        "CropSaved", ["Inhaltsbereich gespeichert: {1} × {2} px", "Content area saved: {1} × {2} px"],
        "CropCancelled", ["Auswahl abgebrochen", "Selection cancelled"],
        "CropOutside", ["Die Auswahl liegt außerhalb des Fensters", "The selection is outside the window"],
        "CropNotRunning", ["{1} läuft nicht – bitte zuerst starten", "{1} is not running – please start it first"],
        "CropReset", ["Automatische Erkennung ist wieder aktiv", "Automatic detection is active again"],
        "CropStatusWindow", ["Modus „Fenster“: das ganze Fenster wird angepasst.", "Mode “Window”: the whole window is adjusted."],
        "CropStatusIdle", ["Automatische Erkennung – starte das Programm, um den Bereich zu prüfen.", "Automatic detection – start the program to check the area."],
        "CropStatusAuto", ["Automatisch erkannt: {1} · {2} px · Sicherheit {3} %", "Detected automatically: {1} · {2} px · confidence {3} %"],
        "CropStatusFallback", ["Kein Inhaltsbereich erkannt (ganzer Clientbereich, {1} px). Bitte manuell festlegen.", "No content area detected (whole client area, {1} px). Please set it manually."],
        "UI_Hotkeys", ["Tastenkürzel", "Hotkeys"],
        "HK_Title", ["Tastenkürzel", "Hotkeys"],
        "HK_Crop", ["Inhaltsbereich festlegen", "Set content area"],
        "HK_Add", ["Programm hinzufügen", "Add program"],
        "HK_Remove", ["Programm entfernen", "Remove program"],
        "HK_ProgPause", ["Programm pausieren/fortsetzen", "Pause / resume program"],
        "HK_Area", ["Fenster/Inhalt wechseln", "Switch window / content"],
        "HK_Position", ["Zentriert/Oben links wechseln", "Switch centered / top left"],
        "HK_PosHold", ["Halten: Position umkehren", "Hold: invert position"],
        "HK_Pause", ["Alle pausieren/fortsetzen", "Pause / resume all"],
        "HK_Press", ["Tasten drücken…", "Press keys…"],
        "HK_Reset", ["Standard", "Default"],
        "HK_Invalid", ["Dieses Tastenkürzel ist ungültig", "This shortcut is invalid"],
        "HK_Duplicate", ["Dieses Tastenkürzel ist bereits belegt", "This shortcut is already in use"],
        "HK_NeedMod", ["Zusatztaste nötig (Strg, Alt, Shift, Win)", "A modifier key is required (Ctrl, Alt, Shift, Win)"],
        "HK_Hint", ["Auf ein Kürzel klicken, dann die neue Tastenkombination drücken. Esc bricht ab.", "Click a shortcut, then press the new key combination. Esc cancels."],
        "CropModeAuto", ["Automatisch", "Automatic"],
        "CropModeManual", ["Manuell", "Manual"],
        "CropStatusSaved", ["Automatisch erkannt (gespeichert): {1} · {2} px · Sicherheit {3} %", "Detected automatically (saved): {1} · {2} px · confidence {3} %"],
        "CropStatusManual", ["Manuell festgelegt · Ränder L {1}  O {2}  R {3}  U {4} px", "Set manually · margins L {1}  T {2}  R {3}  B {4} px"]
    )
}
