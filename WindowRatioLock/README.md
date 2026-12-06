# WindowRatioLock V.2.0
Keeps the aspect ratio of windows – or of just their **content area** (e.g. the video image in VLC) – constant.
Written in AutoHotkey v2.


## Installation
1. Download the latest **WindowRatioLock** ZIP archive from the **Releases** section.
2. Extract the ZIP archive and move the extracted folder to a permanent location (for example, `C:\Program Files\WindowRatioLock` or any folder of your choice).
3. Double-click **WindowRatioLock.exe** to start the application.


## First Start
After launching, WindowRatioLock will appear in the Windows system tray.
* **Double-click** the tray icon to open the **Settings** window.
* **Right-click** the tray icon to open the context menu and optionally enable **Start with Windows**.
* Add the applications you want to manage and configure the desired aspect ratio and resize mode for each one.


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


## Default hotkeys (changeable in the Hotkeys window)
| Ctrl+Alt+C | Set the content area of the active window manually |
| Ctrl+Alt+L | Apply the aspect ratio to the active window now |
| Ctrl+Alt+P | Pause / resume |


## Notes
- Keep the entire WindowRatioLock folder together. Do not move or delete individual files, as the application requires the included resources to function correctly.


