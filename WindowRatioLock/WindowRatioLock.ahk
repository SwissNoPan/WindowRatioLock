#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off

;==============================================================================
; WindowRatioLock V.3.0
; Keeps the aspect ratio of windows (or of their content area) constant.
;
; Default shortcuts (all can be switched off or rebound in the Hotkeys window):
;   Ctrl+Alt+A   add a program          (then click its window)
;   Ctrl+Alt+R   remove a program       (then click its window)
;   Ctrl+Alt+S   pause/resume a program (then click its window)
;   Ctrl+Alt+W   switch Window/Content  (then click its window)
;   Ctrl+Alt+D   switch Centered/Top left (then click its window)
;   Ctrl+Alt+Y   HOLD while resizing: use the other position mode
;   Ctrl+Alt+C   set the content area of the active window manually
;   Ctrl+Alt+P   pause / resume everything
;   Ctrl+Alt+M   remember the preferred size and position of a window (then click its window)
;   Ctrl+Alt+U   apply the preferred size and position of a window    (then click its window)
;   Ctrl+Alt+E   exclude / include a program for the Alt functions   (then click its window)
;   Ctrl+Alt+F   switch the active program to the next favorite aspect ratio
;   Ctrl+Alt+T   keep a program always in front on/off                 (then click its window)
;   Ctrl+Alt+Up  maximize / restore the active window
;   Ctrl+Alt+G   exception of the global aspect ratio on/off          (then click its window)
;   Ctrl+Alt+Wheel  change the transparency of the window under the mouse
; All of them are OFF until switched on in the Hotkeys window.
;
; Global window functions (like AltDrag), all OFF by default, configured in the Hotkeys window:
;   Alt + drag         move any window by dragging anywhere in it
;   Alt + mouse wheel  resize the window under the mouse (up = larger, down = smaller)
;   Alt + arrow keys   snap the active window to a half or a corner of the screen
; One master switch "Alt functions" turns them on/off. Programs can be excluded from these functions
; (Hotkeys window -> Exceptions).
;==============================================================================

#Include Lib\Lang.ahk
#Include Lib\Config.ahk
#Include Lib\Win.ahk
#Include Lib\UI.ahk
#Include Lib\Viewport.ahk
#Include Lib\Engine.ahk
#Include Lib\Crop.ahk
#Include Lib\App.ahk
#Include Lib\Hotkeys.ahk
#Include Lib\AltDrag.ahk
#Include Lib\AltSettings.ahk
#Include Lib\GlobalRatio.ahk
#Include Lib\Settings.ahk
#Include Lib\Advanced.ahk


; Per-monitor DPI awareness (v2): correct pixel values on scaled displays
try
    DllCall("SetThreadDpiAwarenessContext", "ptr", -4)


; Administrator rights (needed to resize windows of elevated programs)
if !A_IsAdmin
{
    Loop
    {
        try
        {
            if A_IsCompiled
                Run('*RunAs "' A_ScriptFullPath '"')
            else
                Run('*RunAs "' A_AhkPath '" "' A_ScriptFullPath '"')

            ExitApp()
        }
        catch
        {
            if (MsgBox(Tx("AdminRightsRequired"), Tx("AppName"), "RetryCancel Icon!") != "Retry")
                ExitApp()
        }
    }
}


Persistent()
A_IconTip := "WindowRatioLock"

LoadConfig()
UI.SetTheme(Cfg.Theme)
BuildTray()
UpdateTrayIcon()
RegisterHotkeys()
InstallHooks()
SetTimer(AutostartSelfHeal, -3000)
OnExit(Cleanup)

SetTimer(ScanWindows, -1000)
