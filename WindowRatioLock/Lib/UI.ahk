#Requires AutoHotkey v2.0

;==============================================================================
; UI - modern dark/light theme toolkit based on GDI+
; All class dimensions are "logical pixels" (96 dpi) and are scaled internally.
;==============================================================================

class UI
{
    static Scale := 1
    static GdipToken := 0

    ; Color palette (RRGGBB)
    static BG        := 0x16171B
    static CARD      := 0x1F2127
    static FIELD     := 0x2A2D36
    static BORDER    := 0x353946
    static TEXT      := 0xECEEF3
    static MUTED     := 0x8D92A3
    static ACCENT    := 0x4C8DFF
    static ACCENT_DK := 0x3A74E0
    static DANGER    := 0xFF6B6E
    static OK        := 0x3DDC84
    static WARN      := 0xF5B84B
    static OFF       := 0x4B4F5E
    static Mode      := "DARK"

    ; Does Windows use the light app theme?
    static SystemIsLight()
    {
        try
            return (RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme") = 1)
        catch
            return false
    }

    ; mode: DARK | LIGHT | SYSTEM
    static SetTheme(mode)
    {
        if (mode = "SYSTEM")
            mode := UI.SystemIsLight() ? "LIGHT" : "DARK"

        if (mode = "LIGHT")
        {
            UI.Mode := "LIGHT"
            UI.BG := 0xEEF0F4
            UI.CARD := 0xFFFFFF
            UI.FIELD := 0xF0F2F6
            UI.BORDER := 0xD5D9E2
            UI.TEXT := 0x1C1E26
            UI.MUTED := 0x6A7080
            UI.ACCENT := 0x2F6FED
            UI.ACCENT_DK := 0x2459C9
            UI.DANGER := 0xD93C40
            UI.OK := 0x1FA855
            UI.WARN := 0xC98200
            UI.OFF := 0xB4BAC8
        }
        else
        {
            UI.Mode := "DARK"
            UI.BG := 0x16171B
            UI.CARD := 0x1F2127
            UI.FIELD := 0x2A2D36
            UI.BORDER := 0x353946
            UI.TEXT := 0xECEEF3
            UI.MUTED := 0x8D92A3
            UI.ACCENT := 0x4C8DFF
            UI.ACCENT_DK := 0x3A74E0
            UI.DANGER := 0xFF6B6E
            UI.OK := 0x3DDC84
            UI.WARN := 0xF5B84B
            UI.OFF := 0x4B4F5E
        }
    }

    static Init()
    {
        if UI.GdipToken
            return

        dpi := 0

        try
            dpi := DllCall("GetDpiForSystem", "UInt")

        if !dpi
            dpi := A_ScreenDPI

        UI.Scale := dpi / 96

        if !DllCall("GetModuleHandle", "Str", "gdiplus", "Ptr")
            DllCall("LoadLibrary", "Str", "gdiplus")

        input := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        NumPut("UInt", 1, input, 0)
        token := 0
        DllCall("gdiplus\GdiplusStartup", "UPtr*", &token, "Ptr", input, "Ptr", 0)
        UI.GdipToken := token
    }

    static Shutdown()
    {
        if UI.GdipToken
        {
            DllCall("gdiplus\GdiplusShutdown", "Ptr", UI.GdipToken)
            UI.GdipToken := 0
        }
    }

    static S(v) => Round(v * UI.Scale)

    static Pos(x, y, w := 0, h := 0)
    {
        s := "x" UI.S(x) " y" UI.S(y)

        if w
            s .= " w" UI.S(w)

        if h
            s .= " h" UI.S(h)

        return s
    }

    static Hex(c) => Format("{:06X}", c)
    static Argb(c, a := 255) => (Round(a) << 24) | c

    static Mix(a, b, t)
    {
        r := Round(((a >> 16) & 0xFF) * (1 - t) + ((b >> 16) & 0xFF) * t)
        g := Round(((a >> 8) & 0xFF) * (1 - t) + ((b >> 8) & 0xFF) * t)
        bl := Round((a & 0xFF) * (1 - t) + (b & 0xFF) * t)
        return (r << 16) | (g << 8) | bl
    }

    static MouseX(ctrl)
    {
        pt := Buffer(8, 0)
        DllCall("GetCursorPos", "Ptr", pt)
        DllCall("ScreenToClient", "Ptr", ctrl.Hwnd, "Ptr", pt)
        return NumGet(pt, 0, "Int")
    }

    static MouseY(ctrl)
    {
        pt := Buffer(8, 0)
        DllCall("GetCursorPos", "Ptr", pt)
        DllCall("ScreenToClient", "Ptr", ctrl.Hwnd, "Ptr", pt)
        return NumGet(pt, 4, "Int")
    }

    static SetImage(ctrl, cv)
    {
        hbm := cv.Hbitmap()

        try
            ctrl.Value := "HBITMAP:" hbm
        catch
            DllCall("DeleteObject", "Ptr", hbm)
    }

    static DarkTitleBar(hwnd, dark := true)
    {
        v := dark ? 1 : 0

        if (DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 20, "Int*", &v, "UInt", 4) != 0)
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 19, "Int*", &v, "UInt", 4)
    }

    static DarkTheme(hwnd, name := "DarkMode_Explorer")
    {
        try
            DllCall("uxtheme\SetWindowTheme", "Ptr", hwnd, "Str", name, "Ptr", 0)
    }

    static MakeCard(gui, x, y, w, h, title, drawFn := 0)
    {
        cv := Canvas(w, h, UI.BG)
        cv.RRect(0, 0, w, h, 14, UI.CARD)
        cv.RRectStroke(0.5, 0.5, w - 1, h - 1, 14, UI.BORDER, 1)

        if (title != "")
            cv.Text(title, 20, 12, w - 40, 24, UI.TEXT, 15, true)

        if drawFn
            drawFn(cv)

        pic := gui.AddPicture(UI.Pos(x, y, w, h))
        UI.SetImage(pic, cv)
        return pic
    }

    ; Draws a card again (same size / title) with a drawing function that may have changed,
    ; e.g. grayed texts of a switched-off area
    static RedrawCard(pic, w, h, title, drawFn := 0)
    {
        cv := Canvas(w, h, UI.BG)
        cv.RRect(0, 0, w, h, 14, UI.CARD)
        cv.RRectStroke(0.5, 0.5, w - 1, h - 1, 14, UI.BORDER, 1)

        if (title != "")
            cv.Text(title, 20, 12, w - 40, 24, UI.TEXT, 15, true)

        if drawFn
            drawFn(cv)

        UI.SetImage(pic, cv)
    }
}


;==============================================================================
; Canvas - GDI+ drawing surface
;==============================================================================

class Canvas
{
    __New(w, h, bg)
    {
        UI.Init()

        this.K := UI.Scale
        this.W := Round(w * this.K)
        this.H := Round(h * this.K)

        bmp := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0"
            , "Int", this.W, "Int", this.H, "Int", 0
            , "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp)
        this.Bmp := bmp

        g := 0
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp, "Ptr*", &g)
        this.G := g

        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", g, "Int", 4)
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", g, "Int", 2)
        DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", g, "Int", 4)
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", g, "UInt", UI.Argb(bg))
    }

    __Delete()
    {
        if (this.HasProp("G") && this.G)
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", this.G)

        if (this.HasProp("Bmp") && this.Bmp)
            DllCall("gdiplus\GdipDisposeImage", "Ptr", this.Bmp)
    }

    Hbitmap()
    {
        hbm := 0
        DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", this.Bmp, "Ptr*", &hbm, "UInt", 0xFF000000)
        return hbm
    }

    Brush(color, alpha := 255)
    {
        b := 0
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", UI.Argb(color, alpha), "Ptr*", &b)
        return b
    }

    RoundPath(x, y, w, h, r)
    {
        k := this.K
        x *= k
        y *= k
        w *= k
        h *= k
        d := Min(r * 2 * k, w, h)

        path := 0
        DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path)

        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x, "Float", y
            , "Float", d, "Float", d, "Float", 180, "Float", 90)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x + w - d, "Float", y
            , "Float", d, "Float", d, "Float", 270, "Float", 90)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x + w - d, "Float", y + h - d
            , "Float", d, "Float", d, "Float", 0, "Float", 90)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x, "Float", y + h - d
            , "Float", d, "Float", d, "Float", 90, "Float", 90)
        DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)

        return path
    }

    RRect(x, y, w, h, r, color, alpha := 255)
    {
        path := this.RoundPath(x, y, w, h, r)
        brush := this.Brush(color, alpha)
        DllCall("gdiplus\GdipFillPath", "Ptr", this.G, "Ptr", brush, "Ptr", path)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    }

    RRectStroke(x, y, w, h, r, color, width := 1, alpha := 255)
    {
        path := this.RoundPath(x, y, w, h, r)
        pen := 0
        DllCall("gdiplus\GdipCreatePen1", "UInt", UI.Argb(color, alpha)
            , "Float", width * this.K, "Int", 2, "Ptr*", &pen)
        DllCall("gdiplus\GdipDrawPath", "Ptr", this.G, "Ptr", pen, "Ptr", path)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    }

    Circle(cx, cy, r, color, alpha := 255)
    {
        k := this.K
        brush := this.Brush(color, alpha)
        DllCall("gdiplus\GdipFillEllipse", "Ptr", this.G, "Ptr", brush
            , "Float", (cx - r) * k, "Float", (cy - r) * k
            , "Float", r * 2 * k, "Float", r * 2 * k)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
    }

    ; Draws a GDI+ bitmap scaled into the rectangle
    Image(bmp, x, y, w, h)
    {
        k := this.K

        DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", this.G, "Int", 7)
        DllCall("gdiplus\GdipDrawImageRectI", "Ptr", this.G, "Ptr", bmp
            , "Int", Round(x * k), "Int", Round(y * k), "Int", Round(w * k), "Int", Round(h * k))
    }

    ; align: 0 left, 1 center, 2 right
    Text(str, x, y, w, h, color, px := 14, bold := false, align := 0, wrap := false, alpha := 255)
    {
        k := this.K
        family := 0
        font := 0
        fmt := 0
        brush := this.Brush(color, alpha)

        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &family)
        DllCall("gdiplus\GdipCreateFont", "Ptr", family, "Float", px * k
            , "Int", bold ? 1 : 0, "Int", 2, "Ptr*", &font)
        DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", &fmt)
        DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", align)
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", wrap ? 0 : 1)

        if !wrap
        {
            DllCall("gdiplus\GdipSetStringFormatFlags", "Ptr", fmt, "Int", 0x1000)
            DllCall("gdiplus\GdipSetStringFormatTrimming", "Ptr", fmt, "Int", 3)
        }

        rc := Buffer(16, 0)
        NumPut("Float", x * k, "Float", y * k, "Float", w * k, "Float", h * k, rc)

        DllCall("gdiplus\GdipDrawString", "Ptr", this.G, "WStr", str, "Int", -1
            , "Ptr", font, "Ptr", rc, "Ptr", fmt, "Ptr", brush)

        DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", fmt)
        DllCall("gdiplus\GdipDeleteFont", "Ptr", font)
        DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", family)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
    }
}


;==============================================================================
; Toggle switch (animated)
;==============================================================================

class UIToggle
{
    __New(gui, x, y, value := false, onChange := 0, bg := UI.CARD)
    {
        this.WL := 44
        this.HL := 24
        this.Bg := bg
        this.Value := value ? true : false
        this.Anim := this.Value ? 1.0 : 0.0
        this.Target := this.Anim
        this.OnChange := onChange
        this.Enabled := true
        this.Timer := ObjBindMethod(this, "Step")

        this.Ctrl := gui.AddPicture(UI.Pos(x, y, this.WL, this.HL) " +0x100")
        this.Ctrl.OnEvent("Click", (*) => this.Toggle())
        this.Draw()
    }

    Draw()
    {
        t := this.Anim
        w := this.WL
        h := this.HL
        a := this.Enabled ? 255 : 100

        cv := Canvas(w, h, this.Bg)
        cv.RRect(0, 0, w, h, h / 2, UI.Mix(UI.OFF, UI.ACCENT, t), a)

        pad := 3
        r := (h - pad * 2) / 2
        cx := pad + r + t * (w - pad * 2 - r * 2)
        cv.Circle(cx, h / 2, r, 0xFFFFFF, a)

        UI.SetImage(this.Ctrl, cv)
    }

    Step()
    {
        d := this.Target - this.Anim

        if (Abs(d) < 0.08)
        {
            this.Anim := this.Target
            SetTimer(this.Timer, 0)
        }
        else
            this.Anim += d * 0.45

        this.Draw()
    }

    Toggle()
    {
        if this.Enabled
            this.Set(!this.Value, true)
    }

    Set(value, notify := false, animate := true)
    {
        value := value ? true : false

        if (value = this.Value)
            return

        this.Value := value
        this.Target := value ? 1.0 : 0.0

        if animate
            SetTimer(this.Timer, 15)
        else
        {
            this.Anim := this.Target
            this.Draw()
        }

        if (notify && this.OnChange)
            (this.OnChange)(value)
    }

    SetEnabled(on)
    {
        this.Enabled := on ? true : false
        this.Draw()
    }
}


;==============================================================================
; Slider (draggable, with value label)
;==============================================================================

class UISlider
{
    __New(gui, x, y, w, minV, maxV, value, onChange := 0, formatFn := 0, bg := UI.CARD, labelW := 54)
    {
        this.LabelW := labelW
        this.WL := w
        this.HL := 28
        this.Bg := bg
        this.Min := minV
        this.Max := maxV
        this.Value := Min(maxV, Max(minV, value))
        this.OnChange := onChange
        this.Fmt := formatFn ? formatFn : (v) => v
        this.Enabled := true

        this.Ctrl := gui.AddPicture(UI.Pos(x, y, w, this.HL) " +0x100")
        this.Ctrl.OnEvent("Click", (*) => this.Drag())
        this.Draw()
    }

    X0() => 11
    X1() => this.WL - this.LabelW - 11

    Draw()
    {
        a := this.Enabled ? 255 : 100
        r := 9
        x0 := this.X0()
        x1 := this.X1()
        cy := this.HL / 2
        frac := (this.Value - this.Min) / (this.Max - this.Min)
        kx := x0 + frac * (x1 - x0)

        cv := Canvas(this.WL, this.HL, this.Bg)
        cv.RRect(x0, cy - 2, x1 - x0, 4, 2, UI.OFF, a)

        if (kx - x0 > 1)
            cv.RRect(x0, cy - 2, kx - x0, 4, 2, UI.ACCENT, a)

        if this.Enabled
            cv.Circle(kx, cy, r + 4, UI.ACCENT, 45)

        cv.Circle(kx, cy, r, 0xFFFFFF, a)
        cv.Circle(kx, cy, r - 5, UI.ACCENT, a)
        cv.Text((this.Fmt)(this.Value), this.WL - this.LabelW, 0, this.LabelW, this.HL, UI.TEXT, 14, true, 2, false, a)

        UI.SetImage(this.Ctrl, cv)
    }

    Drag()
    {
        if !this.Enabled
            return

        try
        {
            Loop
            {
                this.SetFromMouse()

                if !GetKeyState("LButton", "P")
                    break

                Sleep(15)
            }
        }
    }

    SetFromMouse()
    {
        mx := UI.MouseX(this.Ctrl) / UI.Scale
        x0 := this.X0()
        x1 := this.X1()

        frac := Min(1, Max(0, (mx - x0) / (x1 - x0)))
        v := Round(this.Min + frac * (this.Max - this.Min))

        if (v = this.Value)
            return

        this.Value := v
        this.Draw()

        if this.OnChange
            (this.OnChange)(v)
    }

    ; Set the value without triggering the callback
    Set(v)
    {
        this.Value := Min(this.Max, Max(this.Min, v))
        this.Draw()
    }

    SetEnabled(on)
    {
        this.Enabled := on ? true : false
        this.Draw()
    }
}


;==============================================================================
; Segmented control
;==============================================================================

class UISegmented
{
    __New(gui, x, y, w, h, items, value := 1, onChange := 0, bg := UI.CARD)
    {
        this.WL := w
        this.HL := h
        this.Bg := bg
        this.Items := items
        this.Value := value
        this.OnChange := onChange
        this.Enabled := true

        this.Ctrl := gui.AddPicture(UI.Pos(x, y, w, h) " +0x100")
        this.Ctrl.OnEvent("Click", (*) => this.OnClick())
        this.Draw()
    }

    Draw()
    {
        w := this.WL
        h := this.HL
        n := this.Items.Length
        pad := 3
        segW := (w - pad * 2) / n
        a := this.Enabled ? 255 : 110

        cv := Canvas(w, h, this.Bg)
        cv.RRect(0, 0, w, h, 10, UI.FIELD, a)

        if (this.Value >= 1 && this.Enabled)
            cv.RRect(pad + (this.Value - 1) * segW, pad, segW, h - pad * 2, 8, UI.ACCENT)

        for i, label in this.Items
        {
            active := (i = this.Value && this.Enabled)
            cv.Text(label, pad + (i - 1) * segW, 0, segW, h
                , active ? 0xFFFFFF : UI.MUTED, 13, active, 1, false, a)
        }

        UI.SetImage(this.Ctrl, cv)
    }

    OnClick()
    {
        if !this.Enabled
            return

        n := this.Items.Length
        pad := 3
        segW := (this.WL - pad * 2) / n
        mx := UI.MouseX(this.Ctrl) / UI.Scale
        idx := Min(n, Max(1, Floor((mx - pad) / segW) + 1))

        if (idx != this.Value)
            this.Set(idx, true)
    }

    Set(idx, notify := false)
    {
        this.Value := idx
        this.Draw()

        if (notify && this.OnChange)
            (this.OnChange)(idx)
    }

    SetEnabled(on)
    {
        this.Enabled := on ? true : false
        this.Draw()
    }
}


;==============================================================================
; Button
;==============================================================================

class UIButton
{
    __New(gui, x, y, w, h, label, onClick, style := "accent", bg := UI.CARD)
    {
        this.WL := w
        this.HL := h
        this.Label := label
        this.Callback := onClick
        this.Style := style
        this.Bg := bg
        this.Enabled := true
        this.Redraw := ObjBindMethod(this, "Draw")

        this.Ctrl := gui.AddPicture(UI.Pos(x, y, w, h) " +0x100")
        this.Ctrl.OnEvent("Click", (*) => this.OnClick())
        this.Draw()
    }

    Draw(pressed := false)
    {
        w := this.WL
        h := this.HL
        a := this.Enabled ? 255 : 90
        cv := Canvas(w, h, this.Bg)

        switch this.Style
        {
            case "danger":
                cv.RRect(0, 0, w, h, 10, pressed ? UI.Mix(UI.FIELD, UI.DANGER, 0.25) : UI.FIELD, a)
                cv.RRectStroke(0.5, 0.5, w - 1, h - 1, 10, UI.DANGER, 1, a * 0.6)
                txt := UI.DANGER

            case "ghost":
                cv.RRect(0, 0, w, h, 10, pressed ? UI.BORDER : UI.FIELD, a)
                cv.RRectStroke(0.5, 0.5, w - 1, h - 1, 10, UI.BORDER, 1, a)
                txt := UI.TEXT

            default:
                cv.RRect(0, 0, w, h, 10, pressed ? UI.ACCENT_DK : UI.ACCENT, a)
                txt := 0xFFFFFF
        }

        cv.Text(this.Label, 0, 0, w, h, txt, 13.5, true, 1, false, a)
        UI.SetImage(this.Ctrl, cv)
    }

    SetLabel(text)
    {
        this.Label := text
        this.Draw()
    }

    OnClick()
    {
        if !this.Enabled
            return

        this.Draw(true)
        SetTimer(this.Redraw, -90)
        (this.Callback)()
    }

    SetEnabled(on)
    {
        this.Enabled := on ? true : false
        this.Draw()
    }
}


;==============================================================================
; Text label (wrapping, dynamically changeable)
;==============================================================================

class UILabel
{
    __New(gui, x, y, w, h, bg := UI.CARD)
    {
        this.WL := w
        this.HL := h
        this.Bg := bg
        this.Ctrl := gui.AddPicture(UI.Pos(x, y, w, h))
        this.Set("")
    }

    Set(text, color := 0x8D92A3)
    {
        cv := Canvas(this.WL, this.HL, this.Bg)
        cv.Text(text, 0, 0, this.WL, this.HL, color, 12, false, 0, true)
        UI.SetImage(this.Ctrl, cv)
    }
}


;==============================================================================
; Program list (custom drawn: icon, name, active dot, mouse wheel, scrollbar)
;==============================================================================

class UIList
{
    static Instances := Map()
    static WheelHooked := false

    __New(gui, x, y, w, h, onSelect, bg := UI.CARD)
    {
        this.WL := w
        this.HL := h
        this.Bg := bg
        this.RowH := 46
        this.Items := []
        this.Selected := 0
        this.Scroll := 0
        this.OnSelect := onSelect
        this.Icons := Map()

        this.Ctrl := gui.AddPicture(UI.Pos(x, y, w, h) " +0x100")
        this.Ctrl.OnEvent("Click", (*) => this.OnClick())
        UIList.Instances[this.Ctrl.Hwnd] := this

        if !UIList.WheelHooked
        {
            OnMessage(0x20A, UIListWheel)       ; WM_MOUSEWHEEL
            UIList.WheelHooked := true
        }

        this.Draw()
    }

    ; Frees all GDI+ bitmaps
    Free()
    {
        for name, bmp in this.Icons
        {
            if bmp
                DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
        }

        this.Icons.Clear()

        if UIList.Instances.Has(this.Ctrl.Hwnd)
            UIList.Instances.Delete(this.Ctrl.Hwnd)
    }

    ; items: array of {Name, Text, Path, Active}
    SetItems(items, selected := 0)
    {
        this.Items := items
        this.Selected := (selected >= 1 && selected <= items.Length) ? selected : 0
        this.EnsureVisible()
        this.Draw()
    }

    MaxScroll() => Max(0, this.Items.Length * this.RowH + 8 - this.HL)

    EnsureVisible()
    {
        if (this.Selected >= 1)
        {
            top := 4 + (this.Selected - 1) * this.RowH
            bottom := top + this.RowH

            if (top < this.Scroll)
                this.Scroll := top - 4
            else if (bottom > this.Scroll + this.HL - 4)
                this.Scroll := bottom - this.HL + 4
        }

        this.Scroll := Min(this.MaxScroll(), Max(0, this.Scroll))
    }

    ; Loads the program icon as a GDI+ bitmap (0 = none found)
    Icon(item)
    {
        if this.Icons.Has(item.Name)
            return this.Icons[item.Name]

        bmp := 0

        if (item.Path != "" && FileExist(item.Path))
        {
            hIcon := 0

            try
                DllCall("shell32\ExtractIconExW", "WStr", item.Path, "Int", 0, "Ptr*", &hIcon, "Ptr", 0, "UInt", 1, "UInt")

            if hIcon
            {
                DllCall("gdiplus\GdipCreateBitmapFromHICON", "Ptr", hIcon, "Ptr*", &bmp)
                DllCall("DestroyIcon", "Ptr", hIcon)
            }
        }

        this.Icons[item.Name] := bmp
        return bmp
    }

    Draw()
    {
        w := this.WL
        h := this.HL
        rowH := this.RowH
        overflow := (this.MaxScroll() > 0)
        textRight := overflow ? 30 : 22

        cv := Canvas(w, h, this.Bg)

        for i, it in this.Items
        {
            y := 4 + (i - 1) * rowH - this.Scroll

            if (y + rowH < 0 || y > h)
                continue

            rowInner := rowH - 6

            if (i = this.Selected)
            {
                cv.RRect(2, y, w - 4 - (overflow ? 8 : 0), rowInner, 10, UI.FIELD)
                cv.RRect(2, y + 10, 3, rowInner - 20, 1.5, UI.ACCENT)
            }

            bmp := this.Icon(it)
            ty := y + (rowInner - 28) / 2

            if bmp
                cv.Image(bmp, 16, ty, 28, 28)
            else
            {
                cv.RRect(16, ty, 28, 28, 8, UI.Mix(UI.ACCENT, this.Bg, 0.75))
                cv.Text(StrUpper(SubStr(it.Text, 1, 1)), 16, ty, 28, 28, UI.ACCENT, 14, true, 1)
            }

            cv.Text(it.Text, 54, y, w - 54 - textRight - 14, rowInner
                , it.Active ? UI.TEXT : UI.MUTED, 14, (i = this.Selected))

            cv.Circle(w - textRight, y + rowInner / 2, 4, it.Active ? UI.OK : UI.OFF)
        }

        if overflow
        {
            content := this.Items.Length * rowH + 8
            thumbH := Max(28, h * h / content)
            thumbY := 4 + (this.Scroll / this.MaxScroll()) * (h - thumbH - 8)
            cv.RRect(w - 7, thumbY, 4, thumbH, 2, UI.OFF)
        }

        UI.SetImage(this.Ctrl, cv)
    }

    OnClick()
    {
        my := UI.MouseY(this.Ctrl) / UI.Scale
        idx := Floor((my - 4 + this.Scroll) / this.RowH) + 1

        if (idx >= 1 && idx <= this.Items.Length && idx != this.Selected)
            this.Select(idx, true)
    }

    Select(idx, notify := false)
    {
        this.Selected := idx
        this.EnsureVisible()
        this.Draw()

        if (notify && this.OnSelect)
            (this.OnSelect)(idx)
    }

    Wheel(delta)
    {
        if (this.MaxScroll() <= 0)
            return

        this.Scroll := Min(this.MaxScroll(), Max(0, this.Scroll - delta / 120 * this.RowH))
        this.Draw()
    }
}

; Mouse wheel: applies to the list under the mouse pointer
UIListWheel(wParam, lParam, msg, hwnd)
{
    MouseGetPos(, , , &ctrlHwnd, 2)

    if (!ctrlHwnd || !UIList.Instances.Has(ctrlHwnd))
        return

    delta := (wParam >> 16) & 0xFFFF

    if (delta > 32767)
        delta -= 65536

    UIList.Instances[ctrlHwnd].Wheel(delta)
    return 0
}


;==============================================================================
; Aspect ratio preview (a filled rectangle with the exact proportions)
;==============================================================================

class UIPreview
{
    __New(gui, x, y, w, h, bg := UI.CARD)
    {
        this.WL := w
        this.HL := h
        this.Bg := bg
        this.Ctrl := gui.AddPicture(UI.Pos(x, y, w, h))
        this.Update(16, 9)
    }

    Update(rw, rh)
    {
        cv := Canvas(this.WL, this.HL, this.Bg)

        if (rw > 0 && rh > 0)
        {
            margin := 3
            scale := Min((this.WL - margin * 2) / rw, (this.HL - margin * 2) / rh)
            bw := rw * scale
            bh := rh * scale
            bx := (this.WL - bw) / 2
            by := (this.HL - bh) / 2

            cv.RRect(bx, by, bw, bh, 5, UI.ACCENT, 55)
            cv.RRectStroke(bx + 0.5, by + 0.5, bw - 1, bh - 1, 5, UI.ACCENT, 2)

            ; tiny "title bar" strip so it reads as a window
            if (bw > 18 && bh > 16)
                cv.RRect(bx + 5, by + 5, bw - 10, 3, 1.5, UI.ACCENT, 170)
        }

        UI.SetImage(this.Ctrl, cv)
    }
}


;==============================================================================
; Rounded corners and toast notifications
;==============================================================================

ApplyRounded(hwnd, w := 0, h := 0, r := 12)
{
    pref := 2   ; DWMWCP_ROUND (Windows 11)
    hr := DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 33
        , "Int*", &pref, "UInt", 4, "UInt")

    ; Windows 10: rounded region set directly via API (no window lookup)
    if (hr != 0 && w && h)
    {
        rgn := DllCall("CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", w + 1, "Int", h + 1
            , "Int", r * 2, "Int", r * 2, "Ptr")
        DllCall("SetWindowRgn", "Ptr", hwnd, "Ptr", rgn, "Int", true)
    }
}

global ToastGui := 0
global ToastText := 0

ShowStatus(text)
{
    global ToastGui, ToastText

    UI.Init()

    if !IsObject(ToastGui)
    {
        ToastGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 -DPIScale", "WindowRatioLock")
        ToastGui.BackColor := UI.Hex(UI.CARD)
        ToastGui.MarginX := UI.S(26)
        ToastGui.MarginY := UI.S(14)
        ToastGui.SetFont("s11 c" UI.Hex(UI.TEXT), "Segoe UI")
        ToastText := ToastGui.AddText("Center +0x4000 w" UI.S(380), "")
    }

    ToastText.Text := text
    ToastGui.Show("NoActivate AutoSize x-32000 y-32000")
    ToastGui.GetPos(, , &w, &h)

    MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
    ToastGui.Move(l + (r - l - w) // 2, b - h - UI.S(40))

    ApplyRounded(ToastGui.Hwnd, w, h, UI.S(14))

    SetTimer(HideStatus, -2200)
}

HideStatus()
{
    global ToastGui

    if IsObject(ToastGui)
    {
        try
            ToastGui.Hide()
    }
}
