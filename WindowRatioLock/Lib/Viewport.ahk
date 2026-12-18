#Requires AutoHotkey v2.0

;==============================================================================
; Viewport - determines the "content area" of a window
;
;   WINDOW  : visible window frame (DWM frame, without the invisible shadow)
;   MANUAL  : client area minus the margins saved by the manual crop tool
;   AUTO    : best child window (render/video window), otherwise the client area.
;             The last successful detection is SAVED (as margins) and reused on every
;             later run; a new search only happens when the user presses "Re-detect".
;
; Result: {X, Y, W, H, Source, Confidence (0-100), Class, Saved}  (screen coordinates)
;==============================================================================

class Viewport
{
    static Cache := Map()      ; hwnd -> child window chosen in this session (or a fallback)
    static Votes := Map()      ; program -> learned window class

    static Make(r, source, confidence, cls := "", saved := false)
    {
        return {X: r.X, Y: r.Y, W: r.W, H: r.H, Source: source, Confidence: confidence, Class: cls, Saved: saved}
    }

    ; Remove cache entries of closed windows
    static Prune()
    {
        dead := []

        for h in Viewport.Cache
        {
            if !DllCall("IsWindow", "Ptr", h)
                dead.Push(h)
        }

        for h in dead
            Viewport.Cache.Delete(h)
    }

    static ResetCache()
    {
        Viewport.Cache.Clear()
    }

    ; Forget the saved automatic detection (and everything learned) -> next Get() searches again
    static Reset(prog)
    {
        Viewport.Cache.Clear()

        if Viewport.Votes.Has(prog.Name)
            Viewport.Votes.Delete(prog.Name)

        prog.PreferredClass := ""
        prog.AutoSaved := false
        prog.AutoL := 0
        prog.AutoT := 0
        prog.AutoR := 0
        prog.AutoB := 0
        prog.AutoClass := ""
        prog.AutoConf := 0
    }

    static Get(hwnd, prog)
    {
        if (prog.Area != "CLIENT")
        {
            r := FrameRect(hwnd)
            return r ? Viewport.Make(r, "WINDOW", 100) : 0
        }

        cli := ClientRect(hwnd)

        if !cli
            return 0

        if (prog.CropMode = "MANUAL" && prog.ManualSet)
            return Viewport.FromManual(cli, prog)

        return Viewport.Auto(hwnd, prog, cli)
    }

    ; Area shown when the manual crop tool opens: the saved manual crop, else the saved or
    ; freshly detected automatic area, else the whole client area. Returns {X, Y, W, H}.
    static InitialArea(hwnd, prog, cli)
    {
        if prog.ManualSet
        {
            v := Viewport.FromManual(cli, prog)

            if (v.Source = "MANUAL")
                return v
        }

        return Viewport.Auto(hwnd, prog, cli)
    }

    static FromManual(cli, prog)
    {
        w := cli.W - prog.CropL - prog.CropR
        h := cli.H - prog.CropT - prog.CropB

        if (w < 40 || h < 40)
            return Viewport.Make(cli, "CLIENT", 20)

        return Viewport.Make({X: cli.X + prog.CropL, Y: cli.Y + prog.CropT, W: w, H: h}, "MANUAL", 100)
    }

    ; Rectangle of the saved automatic detection (0 if it does not fit the current window)
    static FromSavedAuto(cli, prog)
    {
        r := {
            X: cli.X + prog.AutoL,
            Y: cli.Y + prog.AutoT,
            W: cli.W - prog.AutoL - prog.AutoR,
            H: cli.H - prog.AutoT - prog.AutoB
        }

        return Viewport.Plausible(r, cli) ? r : 0
    }

    static Plausible(r, cli)
    {
        if (r.W < 60 || r.H < 60)
            return false

        if (r.X < cli.X - 4 || r.Y < cli.Y - 4)
            return false

        if (r.X + r.W > cli.X + cli.W + 4 || r.Y + r.H > cli.Y + cli.H + 4)
            return false

        return (r.W * r.H >= cli.W * cli.H * 0.2)
    }

    static IsChromeClass(cls)
    {
        static list := "|button|static|scrollbar|toolbarwindow32|rebarwindow32|msctls_statusbar32|sysheader32|combobox|edit|listbox|richedit|richedit20w|msctls_trackbar32|msctls_progress32|systabcontrol32|"

        return (cls != "" && InStr(list, "|" StrLower(cls) "|") > 0)
    }

    static ClassBonus(cls)
    {
        switch cls
        {
            case "chrome_renderwidgethosthwnd":
                return 700
            case "intermediate d3d window":
                return 450
            case "unitycontainerwndclass":
                return 500
            case "sdl_app", "glfw30", "mpv":
                return 450
        }

        for kw in ["video", "render", "opengl", "d3d", "swapchain", "canvas", "gameview", "viewport"]
        {
            if InStr(cls, kw)
                return 300
        }

        if InStr(cls, "chrome_widgetwin")
            return 60

        return 0
    }

    ; Collects visible child windows (list) and control-like windows (chrome)
    static Collect(parent, list, chrome, depth := 1)
    {
        child := DllCall("GetWindow", "Ptr", parent, "UInt", 5, "Ptr")     ; GW_CHILD

        while child
        {
            if (list.Length + chrome.Length > 400)
                return

            if DllCall("IsWindowVisible", "Ptr", child)
            {
                r := WinRect(child)
                cls := ""

                try
                    cls := WinGetClass("ahk_id " child)

                if (r && r.W > 0 && r.H > 0)
                {
                    if Viewport.IsChromeClass(cls)
                        chrome.Push(r)
                    else if (r.W >= 60 && r.H >= 60)
                        list.Push({Hwnd: child, Class: cls, Rect: r, Depth: depth, WideChrome: 0, Full: false})
                }

                if (depth < 10)
                    Viewport.Collect(child, list, chrome, depth + 1)
            }

            child := DllCall("GetWindow", "Ptr", child, "UInt", 2, "Ptr")   ; GW_HWNDNEXT
        }
    }

    ; Scores a candidate relative to the client area
    static Score(c, cli, prog)
    {
        r := c.Rect
        insL := r.X - cli.X
        insT := r.Y - cli.Y
        insR := (cli.X + cli.W) - (r.X + r.W)
        insB := (cli.Y + cli.H) - (r.Y + r.H)

        c.InsetL := insL
        c.InsetT := insT
        c.InsetR := insR
        c.InsetB := insB

        if (insL < -4 || insT < -4 || insR < -4 || insB < -4)
            return -9999

        frac := (r.W * r.H) / (cli.W * cli.H)

        if (frac < 0.2)
            return -9999

        s := frac * 600

        ; video windows usually span the full width
        if (insL <= 2 && insR <= 2)
            s += 80

        ; horizontally centered
        s -= Min(Abs(insL - insR), 300) / 4

        c.Full := (insL <= 2 && insT <= 2 && insR <= 2 && insB <= 2)

        if c.Full
            s -= 250

        cls := StrLower(c.Class)
        s += Viewport.ClassBonus(cls)

        if (prog.PreferredClass != "" && cls = StrLower(prog.PreferredClass))
            s += 400

        ; containers that hold toolbars/status bars are not content windows
        s -= c.WideChrome * 140
        s += Min(c.Depth, 4) * 12

        ar := r.W / r.H

        if (ar > 6 || ar < 0.2)
            s -= 300

        return s
    }

    static Auto(hwnd, prog, cli)
    {
        ; 1) Saved detection from an earlier run: reuse it, never search again on its own
        if prog.AutoSaved
        {
            r := Viewport.FromSavedAuto(cli, prog)

            if r
                return Viewport.Make(r, "AUTO", prog.AutoConf, prog.AutoClass, true)
        }

        ; 2) Result of this session (also remembers "nothing found" for a few seconds)
        if Viewport.Cache.Has(hwnd)
        {
            c := Viewport.Cache[hwnd]

            if c.HasOwnProp("Fallback")
            {
                if (A_TickCount < c.Expires)
                    return Viewport.Make(cli, "CLIENT", c.Confidence)
            }
            else if (DllCall("IsWindow", "Ptr", c.Hwnd) && DllCall("IsWindowVisible", "Ptr", c.Hwnd))
            {
                r := WinRect(c.Hwnd)

                if (r && Viewport.Plausible(r, cli))
                    return Viewport.Make(r, "AUTO", c.Confidence, c.Class)
            }

            Viewport.Cache.Delete(hwnd)
        }

        ; 3) Search
        list := []
        chrome := []
        Viewport.Collect(hwnd, list, chrome)

        fallbackConf := chrome.Length ? 25 : 60

        if !list.Length
            return Viewport.Fallback(hwnd, cli, fallbackConf)

        for c in list
        {
            n := 0

            for r in chrome
            {
                if (r.W >= c.Rect.W * 0.25
                    && r.X >= c.Rect.X - 2 && r.Y >= c.Rect.Y - 2
                    && r.X + r.W <= c.Rect.X + c.Rect.W + 2
                    && r.Y + r.H <= c.Rect.Y + c.Rect.H + 2)
                {
                    n++
                }
            }

            c.WideChrome := n
        }

        best := 0
        bestScore := -99999
        secondScore := -99999

        for c in list
        {
            c.Score := Viewport.Score(c, cli, prog)

            if (c.Score > bestScore)
            {
                secondScore := bestScore
                bestScore := c.Score
                best := c
            }
            else if (c.Score > secondScore)
                secondScore := c.Score
        }

        if (!best || bestScore < 330 || best.Full)
            return Viewport.Fallback(hwnd, cli, fallbackConf)

        gap := (secondScore < -9000) ? 250 : (bestScore - secondScore)
        conf := Clamp(Round(40 + Min(35, (bestScore - 330) / 12) + Min(25, gap / 10)), 0, 100)

        Viewport.Cache[hwnd] := {Hwnd: best.Hwnd, Class: best.Class, Confidence: conf}

        if (conf >= 60)
            Viewport.Learn(prog, best.Class)

        ; Save sufficiently reliable detections so the next run does not have to search again
        if (conf >= 55)
            Viewport.SaveAuto(prog, best, conf)

        return Viewport.Make(best.Rect, "AUTO", conf, best.Class)
    }

    ; Nothing usable found: use the whole client area, remember that for a few seconds
    static Fallback(hwnd, cli, confidence)
    {
        Viewport.Cache[hwnd] := {Fallback: true, Confidence: confidence, Expires: A_TickCount + 5000}
        return Viewport.Make(cli, "CLIENT", confidence)
    }

    ; Stores the detected rectangle as margins relative to the client area
    static SaveAuto(prog, cand, conf)
    {
        prog.AutoSaved := true
        prog.AutoL := Max(0, cand.InsetL)
        prog.AutoT := Max(0, cand.InsetT)
        prog.AutoR := Max(0, cand.InsetR)
        prog.AutoB := Max(0, cand.InsetB)
        prog.AutoClass := cand.Class
        prog.AutoConf := conf
        QueueSave()
    }

    ; A class detected reliably three times in a row is remembered as preferred
    static Learn(prog, cls)
    {
        if (cls = "" || prog.PreferredClass != "")
            return

        v := Viewport.Votes.Has(prog.Name) ? Viewport.Votes[prog.Name] : {Class: "", Count: 0}

        if (v.Class = cls)
            v.Count++
        else
        {
            v.Class := cls
            v.Count := 1
        }

        Viewport.Votes[prog.Name] := v

        if (v.Count >= 3)
        {
            prog.PreferredClass := cls
            QueueSave()
        }
    }
}
