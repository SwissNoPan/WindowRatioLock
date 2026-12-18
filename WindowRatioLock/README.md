# WindowRatioLock V.2.1

Keeps the aspect ratio of windows – or of just their **content area** (e.g. the video image in VLC) – constant.
Written in AutoHotkey v2 (needs AutoHotkey v2.0+ from autohotkey.com, Windows 10/11). 22 languages.
A German version of this file is in `README_de.md`.

## Start
After launching, WindowRatioLock will appear in the Windows system tray.

Double-click the tray icon to open the Settings window.
Right-click the tray icon to open the context menu and optionally enable Start with Windows.
Add the applications you want to manage and configure the desired aspect ratio and resize mode for each one.

Defaults on a fresh install: language **English**, design **System** (follows the Windows app theme).

## What's new in V.2.1
- **Hotkeys** (all **off by default** - switch on what you need in the Hotkeys window): *Add program*, *Remove program*,
  *Pause/resume program*, *Switch window/content*, *Switch centered/top left*, **hold-to-invert position** (hold the key
  while resizing; releasing it returns to the selected mode), *Set content area* and *Pause/resume all*.
  The shortcuts that need to know *which* program you mean work like the **+ Add** button: press the shortcut, then
  click the window. The message now says exactly which action is waiting ("Remove program - click its window"), and
  the result message names what changed ("Notepad: position = Centered"). *Apply ratio* was removed.
- **Improved manual crop**: opens with the area currently in use; all corners and edges can be dragged, dragging inside
  moves; a clearer panel with exact pixel fields (Left / Top / Width / Height), the resulting ratio, a **Whole window**
  button, and wide **Accept** / **Cancel** buttons.
- **Fix - program changes its own size or layout**: e.g. VLC resizing after the "continue where you left off?" dialog
  is dismissed. WindowRatioLock now watches the windows of configured programs and re-applies the ratio shortly after
  such changes (with protection against endless tug-of-war with programs that keep undoing the change).
- **Fix - Centered mode**: a program enforcing its minimum size no longer makes the window jump sideways.

## Features
- **Aspect ratio per program**: presets (16:9, 16:10, 4:3, 21:9, 1:1, 9:16) or any value, a live proportion preview,
  and a swap button (↔) for landscape/portrait.
- **Position**: the edge you do not drag stays in place – or *Centered* (the window center stays).
- **Area**: *Window* (whole window) or *Content* (only the display area).
- **Automatic content detection** with a confidence indicator (green / yellow / red). The **last detection is saved**
  and reused on every later start – a new search only happens when you press **Re-detect**.
- **Manual crop** (like a screenshot tool): the mouse is confined to the target window, the selection is shown
  undimmed, arrow keys fine-tune it (Ctrl = resize, Shift = ×10), Enter accepts, Esc / right click cancels. The **last
  manual crop is saved** as well; switch between *Automatic* and *Manual* at any time without losing either.
- **Live while dragging** (default on): the ratio is kept during the drag. Esc restores the original size. If a
  program does not support it, the window is corrected after you release the mouse.
- **Per-program behavior**: ignore maximized · apply on start · live while dragging · tolerance.
- **Hotkeys window**: every shortcut can be switched on/off and rebound; the choice is saved.
- **Global**: Ratio-Lock active (pause), start with Windows, design (Dark / Light / System), language.
- Minimized and fullscreen windows are never touched; resizing stays inside the monitor work area.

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
Lib\App.ahk              Tray, pause, autostart, window picking, icons
Lib\Settings.ahk         Settings window
Languages.ini            Translations of all 22 languages (editable, optional)
monitor.ico / monitor_pause.ico
```

## Upgrading from older versions
- `Settings.ini` stays compatible. Values that used to be global (ignore maximized, apply on start, tolerance) are
  taken over once as the start value of every program.
- Old offset values are no longer used – use the manual crop instead.
- Switch autostart off and on once if you used it before.

## Notes
- Manual margins are fixed pixel values. If a program shows/hides bars (e.g. VLC controls in fullscreen), set the
  crop for the normal windowed mode.
- When restoring from maximized, the ratio is enforced the next time you drag the window.
