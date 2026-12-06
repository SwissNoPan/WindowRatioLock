#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off

;==============================================================================
; WindowRatioLock V.2.0
; Keeps the aspect ratio of windows (or of their content area) constant.
;
; Default shortcuts (all can be switched off or rebound in the Hotkeys window):
;   Ctrl+Alt+C   set the content area of the active window manually
;   Ctrl+Alt+L   apply the aspect ratio to the active window now
;   Ctrl+Alt+P   pause / resume Ratio-Lock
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
#Include Lib\Settings.ahk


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
OnExit(Cleanup)

SetTimer(ScanWindows, -1000)
