# WindowRatioLock V.3.0

Keeps the aspect ratio of windows – or of just their **content area** (e.g. the video image in VLC) – constant.
Written in AutoHotkey v2. Windows 10/11. 22 languages.

## Download:

The latest precompiled executable is available from the **Releases** page.

If you want to inspect, modify, or contribute to the project, the complete source code is available in this repository.

## Installation:

1. Download the latest **WindowRatioLock** ZIP archive from the **Releases** section.
2. Extract the ZIP archive and move the extracted folder to a permanent location (for example, `C:\Program Files\WindowRatioLock` or any folder of your choice).
3. Double-click **WindowRatioLock.exe** to start the application.

## First Start:

After launching, WindowRatioLock will appear in the Windows system tray.

* **Double-click** the tray icon to open the **Settings** window.
* **Right-click** the tray icon to open the context menu and optionally enable **Start with Windows**.
* Add the applications you want to manage and configure the desired aspect ratio and resize mode for each one.
* The system-wide **Alt functions** and **Hotkeys** are off by default — enable them in the GUI.

> [!TIP]
> Keep the entire WindowRatioLock folder together. Do not move or delete individual files, as the application requires the included resources to function correctly.



## Features:
- **Custom Aspect Ratios** - Define a custom aspect ratio for any application.
- **Live Window Adjustment** - Automatically maintains the selected aspect ratio in real time while resizing a window.
- **Global Aspect Ratio** - Applies one aspect ratio to all programs that are not in the list; exceptions configurable per program.
- **Per-Application Configuration** - Configure aspect ratios, favorite ratios, always-on-top, monitor profiles, and preferred size and position for individual applications.
- **Two resize modes:**
  - **Window Mode** – Maintains the aspect ratio of the entire window, including its borders and title bar.
  - **Content Mode** – Maintains the aspect ratio of the application's content area, excluding window borders and title bar.
- **Two anchor positions:**
  - **Top-Left** – Follows the standard Windows resizing behavior and keeps the top-left corner fixed while resizing.
  - **Center** – Resizes symmetrically around the center of the window.
- **Transparency** - Change the transparency of any window with *Ctrl + Alt + mouse wheel* (5–100 %).
- **Capture the Mouse** - Confine the mouse to the active window.
- **Configurable Hotkeys** - Use keyboard shortcuts to quickly control WindowRatioLock.
- **Export / Import** - Save and restore all settings.
- **System-wide Alt Functions** - Move, resize and snap any window with Alt shortcuts. Each function can be switched off and rebound individually, and programs can be excluded.
- **Multi-language interface** - Available in multiple languages (AI-translated).
- **Intuitive GUI** - Manage your application profiles, aspect ratios, resize modes, and other settings through an easy-to-use graphical interface.
- **System tray integration** - Access WindowRatioLock conveniently from the Windows system tray.
- **Automatic startup** - Optionally launch WindowRatioLock automatically when Windows starts.
- **Lightweight** - Designed to run quietly in the background without getting in your way.


## Default hotkeys (all OFF until enabled; changeable in the Hotkeys window)
| Shortcut | Function |
|---|---|
| Ctrl+Alt+A | Add a program - then click its window |
| Ctrl+Alt+R | Remove a program - then click its window |
| Ctrl+Alt+S | Pause / resume a program - then click its window |
| Ctrl+Alt+W | Switch a program between *Window* and *Content* - then click its window |
| Ctrl+Alt+D | Switch a program between *Centered* and *Top left* - then click its window |
| Ctrl+Alt+Y | **Hold** while resizing: use the other position mode; release to go back |
| Ctrl+Alt+C | Set the content area of the active window manually |
| Ctrl+Alt+P | Pause / resume everything |
| Ctrl+Alt+M | Remember the preferred size and position of a window - then click its window |
| Ctrl+Alt+U | Apply the preferred size and position of a window - then click its window |
| Ctrl+Alt+F | Switch the active program to the next favorite aspect ratio |
| Ctrl+Alt+T | Keep a program always in front on/off - then click its window |
| Ctrl+Alt+G | Exception of the global aspect ratio on/off - then click its window |
| Alt + Shift + drag | Move a window with the opposite "bring to front" behavior |
| Alt + Ctrl + wheel | Change the transparency of the window under the mouse |
| Ctrl+Alt+Up | Maximize / restore the active window (all windows) |
| Ctrl+Alt+L | Capture / release the mouse in the active program (window or content, depending on the area) |
| Ctrl+Alt+E | Exclude / include a program for the Alt functions - then click its window |
| Alt + drag | Move a window (hold Alt, drag anywhere in it) |
| Alt + wheel | Resize the window under the mouse |
| Alt + arrow keys | Snap the active window: halves; two arrows together = corner (own entries per corner) |

## Files
```
WindowRatioLock.ahk      Main script
Lib\Lang.ahk             Languages (DE/EN built in)
Lib\Config.ahk           Loading/saving Settings.ini (Unicode safe)
Lib\Win.ahk              Window / monitor helpers
Lib\UI.ahk               GUI toolkit (GDI+): switches, sliders, list, themes, toasts
Lib\Viewport.ahk         Content detection (saved automatic result)
Lib\Engine.ahk           Applying the ratio, live dragging, hooks, window scan
Lib\Crop.ahk             Manual crop tool
Lib\Hotkeys.ahk          Configurable hotkeys and the Hotkeys window
Lib\Advanced.ahk         Advanced settings of a program (always on top, favorites, monitor profiles)
Lib\AltSettings.ahk      Window "Alt functions"
Lib\GlobalRatio.ahk      Window "Global aspect ratio" and the ratio parser
Lib\AltDrag.ahk          Alt functions: move, wheel resize, snap, exceptions
Lib\App.ahk              Tray, pause, autostart, window picking, icons
Lib\Settings.ahk         Settings window
Languages.ini            Translations of all 22 languages (editable, optional)
monitor.ico / monitor_pause.ico
```
