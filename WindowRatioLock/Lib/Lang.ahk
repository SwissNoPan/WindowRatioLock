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
        "UI_AutoCorrect", ["Programmseitige Seitenverhältnisänderungen korrigieren", "Correct aspect ratio changes made by the program"],
        "UI_AltFunctions", ["Alt-Funktionen", "Alt functions"],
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
        "HK_AltDrag", ["Verschieben: im Fenster ziehen", "Move: drag inside a window"],
        "HK_AltWheel", ["Größe ändern: Mausrad", "Resize: mouse wheel"],
        "HK_Snap", ["Am Bildschirmrand andocken", "Snap to screen edge"],
        "HK_AltExclude", ["Programm von Alt-Funktionen ausnehmen", "Exclude program from Alt functions"],
        "HK_CardWin", ["Systemweite Alt-Funktionen", "System-wide Alt functions"],
        "HK_PressMod", ["Zusatztasten halten, Enter", "Hold modifiers, press Enter"],
        "HK_WheelStep", ["Größenänderung pro Rastung", "Size change per notch"],
        "HK_Exceptions", ["Ausnahmen…", "Exceptions…"],
        "HK_WordDrag", ["Ziehen", "Drag"],
        "HK_WordWheel", ["Mausrad", "Wheel"],
        "AltEx_Title", ["Ausnahmen der Alt-Funktionen", "Alt function exceptions"],
        "AltEx_Hint", ["Für diese Programme sind Verschieben, Größe ändern und Andocken aus; Alt+Klick usw. erreicht dann das Programm.", "Moving, resizing and snapping are off for these programs, so Alt+click etc. reach the program."],
        "PickAltExclude", ["Alt-Ausnahme ein/aus – Fenster anklicken ({1} s)", "Alt exception on/off – click its window ({1} s)"],
        "ST_AltOff", ["{1}: von Alt-Funktionen ausgenommen", "{1}: excluded from Alt functions"],
        "ST_AltOn", ["{1}: Alt-Funktionen wieder aktiv", "{1}: Alt functions active again"],
        "UI_RefNow", ["Jetzt merken", "Remember now"],
        "UI_RefApply", ["Wiederherstellen", "Restore"],
        "HK_CardProg", ["Programme und Seitenverhältnis", "Programs and aspect ratio"],
        "HK_SecMove", ["Verschieben", "Move"],
        "HK_SecSnap", ["Am Bildschirmrand andocken (aktives Fenster)", "Snap to screen edges (active window)"],
        "HK_SnapHalves", ["Hälften", "Halves"],
        "HK_SnapCorners", ["Ecken (zwei Pfeiltasten)", "Corners (two arrow keys)"],
        "HK_WheelAnchor", ["Standard-Position beim Ändern", "Default position when resizing"],
        "UI_PrefTitle", ["Bevorzugte Größe und Position", "Preferred size and position"],
        "UI_PrefDelete", ["Löschen", "Delete"],
        "ST_PrefSet", ["{1}: bevorzugt {2} × {3} bei {4}, {5}", "{1}: preferred {2} × {3} at {4}, {5}"],
        "ST_PrefRestored", ["{1}: bevorzugte Größe und Position wiederhergestellt", "{1}: preferred size and position restored"],
        "ST_PrefDeleted", ["{1}: bevorzugte Größe und Position gelöscht", "{1}: preferred size and position deleted"],
        "ST_NoPref", ["{1}: noch keine bevorzugte Größe und Position gespeichert", "{1}: no preferred size and position saved yet"],
        "ST_PrefNoWindow", ["{1}: kein geöffnetes Fenster gefunden", "{1}: no open window found"],
        "PickPrefSet", ["Bevorzugte Größe/Position merken – Fenster anklicken ({1} s)", "Remember preferred size/position – click its window ({1} s)"],
        "PickPrefRestore", ["Bevorzugte Größe/Position anwenden – Fenster anklicken ({1} s)", "Apply preferred size/position – click its window ({1} s)"],
        "HK_PrefSet", ["Bevorzugte Größe/Position merken", "Remember preferred size/position"],
        "HK_PrefRestore", ["Bevorzugte Größe/Position anwenden", "Apply preferred size/position"],
        "HK_WheelGlobalPos", ["Globale Position auch für Programme mit eigener Einstellung", "Global position also applies to programs with their own setting"],
        "HK_SnapKeepRatio", ["Programme behalten beim Andocken ihr Seitenverhältnis", "Programs keep their aspect ratio when snapped"],
        "HK_MouseCap", ["Maus im Programm fangen / loslassen", "Capture / release the mouse in the program"],
        "ST_MouseCapWindow", ["{1}: Maus im Fenster gefangen (dasselbe Tastenkürzel löst sie)", "{1}: mouse captured in the window (same hotkey releases it)"],
        "ST_MouseCapContent", ["{1}: Maus im Inhalt gefangen (dasselbe Tastenkürzel löst sie)", "{1}: mouse captured in the content (same hotkey releases it)"],
        "ST_MouseReleased", ["Maus losgelassen", "Mouse released"],
        "HK_CardMove", ["Verschieben, Größe und Transparenz", "Move, resize and transparency"],
        "HK_CardSnap", ["Andocken und mehr", "Snapping and more"],
        "HK_AltRaise", ["Beim Verschieben in den Vordergrund holen", "Bring the window to the front when moving"],
        "HK_AltTrans", ["Transparenz ändern: Mausrad", "Transparency: mouse wheel"],
        "HK_TransStep", ["Änderung pro Rastung", "Change per notch"],
        "HK_SecTrans", ["Transparenz des Fensters", "Window transparency"],
        "HK_AltMax", ["Fenster maximieren / wiederherstellen", "Maximize / restore window"],
        "HK_RatioCycle", ["Seitenverhältnis wechseln (Favoriten)", "Switch aspect ratio (favorites)"],
        "HK_Topmost", ["Immer im Vordergrund ein/aus – Fenster anklicken", "Always on top on/off – click its window"],
        "PickTopmost", ["Immer im Vordergrund ein/aus – Fenster anklicken ({1} s)", "Always on top on/off – click its window ({1} s)"],
        "ST_TopmostOn", ["{1}: immer im Vordergrund", "{1}: always on top"],
        "ST_TopmostOff", ["{1}: nicht mehr immer im Vordergrund", "{1}: no longer always on top"],
        "ST_RatioSet", ["{1}: Seitenverhältnis {2}:{3}", "{1}: aspect ratio {2}:{3}"],
        "ST_NoFavs", ["{1}: keine Favoriten-Seitenverhältnisse gewählt (Erweitert…)", "{1}: no favorite aspect ratios chosen (Advanced…)"],
        "UI_Advanced", ["Erweitert…", "Advanced…"],
        "Adv_Title", ["Erweiterte Einstellungen – {1}", "Advanced settings – {1}"],
        "Adv_Topmost", ["Programm immer im Vordergrund halten", "Keep the program always in front"],
        "Adv_Favs", ["Favorisierte Seitenverhältnisse", "Favorite aspect ratios"],
        "Adv_MonOn", ["Je Monitor ein eigenes Profil verwenden", "Use a separate profile per monitor"],
        "Adv_MonSame", ["wie Programm", "like program"],
        "Adv_MonSave", ["Fenster merken", "Remember window"],
        "Adv_MonName", ["Monitor {1}", "Monitor {1}"],
        "ST_ProfSaved", ["{1}: Profil für Monitor {2} gespeichert", "{1}: profile for monitor {2} saved"],
        "ST_ProfNoWindow", ["{1}: kein Fenster auf Monitor {2} gefunden", "{1}: no window found on monitor {2}"],
        "UI_Export", ["Export", "Export"],
        "UI_Import", ["Import", "Import"],
        "ST_Exported", ["Einstellungen exportiert", "Settings exported"],
        "ST_FileFailed", ["Datei konnte nicht kopiert werden", "The file could not be copied"],
        "Q_Import", ["Einstellungen aus dieser Datei importieren? Die aktuellen Einstellungen werden ersetzt, und WindowRatioLock startet neu.", "Import the settings from this file? The current settings will be replaced and WindowRatioLock restarts."],
        "ST_ImportInvalid", ["Das ist keine gültige Einstellungsdatei", "This is not a valid settings file"],
        "ST_AutostartUpdated", ["Autostart wurde an den neuen Programmpfad angepasst", "Autostart was updated to the new program location"],
        "HK_EdgeStop", ["Stopp", "Stop"],
        "HK_EdgeOther", ["Andere Seite", "Other side"],
        "HK_EdgeBeyond", ["Über Rand", "Beyond edge"],
        "HK_WheelEdge", ["Am Bildschirmrand", "At the screen edge"],
        "HK_AltDragAlt", ["Verschieben mit umgekehrtem Vordergrund-Verhalten", "Move with the opposite bring-to-front behavior"],
        "HK_SnapCorner", ["Andocken: Ecke", "Snap: corner"],
        "HK_AltHint", ["Alle Tasten der Alt-Funktionen. Abgeblendete Einträge sind ausgeschaltet – einschalten im Fenster „Alt-Funktionen“.", "All keys of the Alt functions. Dimmed entries are switched off – switch them on in the “Alt functions” window."],
        "HK_StateOff", ["aus", "off"],
        "HK_CardAlt", ["Alt-Funktionen", "Alt functions"],
        "HK_GlobalExclude", ["Globales Verhältnis: Ausnahme ein/aus", "Global ratio: exception on/off"],
        "PickGlobalExclude", ["Globales Verhältnis: Ausnahme ein/aus – Fenster anklicken ({1} s)", "Global ratio: exception on/off – click its window ({1} s)"],
        "ST_GlobalOn", ["{1}: globales Seitenverhältnis gilt wieder", "{1}: global aspect ratio applies again"],
        "ST_GlobalOff", ["{1}: vom globalen Seitenverhältnis ausgenommen", "{1}: excluded from the global aspect ratio"],
        "UI_GlobalRatio", ["Globales Seitenverhältnis", "Global aspect ratio"],
        "Glob_On", ["Für alle anderen Fenster erzwingen", "Enforce for all other windows"],
        "Glob_Hint", ["Programme aus der Programmliste behalten ihre eigenen Einstellungen. Ausnahmen stehen unten.", "Programs in the program list keep their own settings. Exceptions are listed below."],
        "Glob_Ex", ["Ausnahmen", "Exceptions"],
        "Glob_ExHint", ["Für diese Programme gilt das globale Seitenverhältnis nicht.", "The global aspect ratio does not apply to these programs."],
        "Adv_FavsEdit", ["Eigene Eingabe, durch Komma getrennt (z. B. 21:9, 2.39:1, 1920x800)", "Own input, separated by commas (e.g. 21:9, 2.39:1, 1920x800)"],
        "HK_SecResize", ["Größe ändern", "Resize"],
        "HK_MouseCapMove", ["Fenster darf bei gefangener Maus verschoben werden", "Window may be moved while the mouse is captured"],
        "Adv_FavKey", ["Tastenkürzel: {1}", "Shortcut: {1}"],
        "CropModeAuto", ["Automatisch", "Automatic"],
        "CropModeManual", ["Manuell", "Manual"],
        "CropStatusSaved", ["Automatisch erkannt (gespeichert): {1} · {2} px · Sicherheit {3} %", "Detected automatically (saved): {1} · {2} px · confidence {3} %"],
        "CropStatusManual", ["Manuell festgelegt · Ränder L {1}  O {2}  R {3}  U {4} px", "Set manually · margins L {1}  T {2}  R {3}  B {4} px"]
    )
}
