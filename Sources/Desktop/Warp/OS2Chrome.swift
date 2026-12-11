import AppKit

/// Presentation Manager's window chrome under OS/2 Warp 4 (Lastenheft 32, part 4): the scale its
/// title bar is drawn at, and the system menu's entries.
enum OS2Bar {
    /// Points per Warp pixel, as the WarpCenter.
    static let u = WarpCenterView.u
    /// Warp 4's title bar: 18 pixels, the sunken title box from edge to edge.
    static let rows: CGFloat = 18

    /// The marks in the buttons, read pixel for pixel off Warp 4's Window List and System Clock:
    /// "w" white, "g" #828282. Warp 4 had no close button; the widgets' cross is etched to match.
    static let hide = ["ggggggg...", "g......w..", "g.....w.g.", "g....w.g.w", "g...w.g..w", "g..w.g...w", "g.w.g....w", ".w.g.....w", "..g......w", "...wwwwwww"]
    static let restore = ["wwww..wwwg", "w........g", "w.gg..gw.g", "w.g....w.g", "..........", "..........", "w.g....w.g", "w.gw..ww.g", "w........g", "gggg..gggg"]
    static let maximize = ["gggggggggw", "g........w", "g........w", "g........w", "g........w", "g........w", "g........w", "g........w", "g........w", "gwwwwwwwww"]
    static let close = ["..........", "wg.....wg.", ".wg...wg..", "..wg.wg...", "...wgg....", "...wgg....", "..wg.wg...", ".wg...wg..", "wg.....wg.", ".........."]

    /// A whole button of 14 by 14 pixels. Pressed, its edge is turned round and its mark moves a
    /// pixel down and right; Restore stands without an edge until the window is maximised.
    static func button(_ mark: [String], pressed: Bool = false, framed: Bool = true) -> [String] {
        var b = Array(repeating: Array(repeating: Character("."), count: 14), count: 14)
        if framed {
            let (light, shade): (Character, Character) = pressed ? ("g", "w") : ("w", "g")
            for i in 0..<14 { b[0][i] = light; b[13][i] = shade }
            for i in 0..<14 { b[i][0] = light; b[i][13] = shade }
        }
        let d = pressed ? 3 : 2
        for (y, row) in mark.enumerated() { for (x, c) in row.enumerated() where c != "." { b[y + d][x + d] = c } }
        return b.map { String($0) }
    }
}

extension WarpMenus {
    /// PM's system menu, what a Mac window can do of it: Move and Size are the window's own edges.
    static func windowMenu(restore: (() -> Void)?, minimize: (() -> Void)?, maximize: (() -> Void)?, close: (() -> Void)?) -> [CDEMenuItem] {
        func item(_ t: String, _ a: (() -> Void)?) -> CDEMenuItem { CDEMenuItem(title: t, enabled: a != nil, action: a) }
        return [item("Restore", restore), item("Move", nil), item("Size", nil), item("Minimize", minimize), item("Maximize", maximize),
                .separator, item("Close", close),
                .separator, CDEMenuItem(title: "Window List", icon: icon("wc_windowlist.png"), submenu: windowList())]
    }
}

/// RetroMac's widgets (clock, calculator, Notepad, CPU monitor) under OS/2 Warp 4. As with CDE,
/// Photon and KDE the pages draw their Windows 98 furniture (`RetroFrameTheme.widgetKey`) and this
/// layer repaints it as PM drew a window, measured off the System Setup window: the frame grey
/// and white outside, white and grey inside; the icon as the system menu; the title in a sunken
/// #2800AA box in white bold; the buttons `OS2Bar.button`'s, all at `OS2Bar.u`. Warp 4 had no close button; a widget has no
/// system menu, so its close keeps one.
enum OS2WidgetChrome {
    /// As high as the bar over an app's window, and its parts at the same scale.
    static let bar = "\(Int(OS2Bar.rows * OS2Bar.u))px"
    /// The three buttons, at rest and pressed, as pictures of `OS2Bar.button`. Not crisp: at 1.5
    /// points a pixel a 1x screen would draw some lines twice as thick as others.
    private static let marks = [("w98min", OS2Bar.hide), ("w98max", OS2Bar.maximize), ("w98close", OS2Bar.close)].flatMap { id, mark in
        [false, true].map { pressed in
            let rows = OS2Bar.button(mark, pressed: pressed)
            func layer(_ c: Character, _ ink: String) -> String { GEMWidgetChrome.svg(rows.map { String($0.map { $0 == c ? "#" : "." }) }, ink: ink, crisp: false) }
            return "body.theme-os2.theme-win98 .w98-title #\(id)\(pressed ? ".is-press" : "") { background:\(layer("g", "%23828282")) 0 0/21px 21px,\(layer("w", "%23FFF")) 0 0/21px 21px,#CFCFCF!important; }"
        }
    }.joined(separator: "\n    ")

    static let css = """
    body.theme-os2.theme-win98, body.theme-os2.theme-win98 .w98-menubar, body.theme-os2.theme-win98 .np-status,
    body.theme-os2.theme-win98 .w98-menubar span, body.theme-os2.theme-win98 .menu, body.theme-os2.theme-win98 .w98-mi {
      font-family:Helvetica,Arial,sans-serif!important; }
    body.theme-os2.theme-win98 #win, body.theme-os2.theme-win98 .window {
      background:#CFCFCF!important; padding:4px!important; border:none!important; border-radius:0!important;
      box-shadow:inset 1px 1px 0 #828282,inset -1px -1px 0 #000,inset 2px 2px 0 #FFF,inset -2px -2px 0 #828282!important; }
    body.theme-os2.theme-win98 .w98-title {
      height:\(bar)!important; flex:0 0 \(bar)!important; margin:0!important; padding:0 3px 0 0!important; gap:0!important; align-items:center;
      background:#CFCFCF!important; box-shadow:none!important; }
    body.theme-os2.theme-win98 .w98-title .w98-ico { width:24px!important; height:24px!important; flex:0 0 24px!important; margin:0 0 0 6px!important; background-size:100% 100%!important; }
    body.theme-os2.theme-win98 .w98-cap {
      flex:1 1 auto; align-self:stretch; display:flex!important; align-items:center; margin:0 3px!important; padding:0 6px 0 15px!important;
      background:#2800AA!important; color:#FFF!important; text-shadow:none!important;
      box-shadow:inset 1.5px 1.5px 0 #828282,inset -1.5px -1.5px 0 #FFF; font:700 15px Helvetica,Arial,sans-serif!important; }
    body.theme-os2.theme-win98 .w98-title .w98-btn {
      position:relative; width:21px!important; height:21px!important; flex:0 0 21px!important; margin:0 6px 0 0!important; padding:0!important;
      border:none!important; box-shadow:none!important; font-size:0!important; color:transparent!important; }
    body.theme-os2.theme-win98 .w98-title .w98-btn::before, body.theme-os2.theme-win98 .w98-title .w98-btn::after { content:none!important; }
    \(marks)
    /* A button that does nothing is left out, as PM left it out of a window that cannot be hidden or maximised. */
    body.theme-os2.theme-win98 .w98-title .w98-dis, body.theme-os2.theme-win98 #win:has(#disp) #w98max { display:none!important; }
    /* Notepad fills its window: the frame belongs inside, or it runs off the right and the bottom. */
    body.theme-os2.theme-win98 #win:has(#pad) { box-sizing:border-box; }
    /* The CPU monitor draws at 0.6 and counter-scales its chrome, as every theme there does. */
    body.theme-os2.theme-win98 .window .w98-title { zoom:1.6667; }
    body.theme-os2.theme-win98 .body, body.theme-os2.theme-win98 .np-toolbar, body.theme-os2.theme-win98 .memind,
    body.theme-os2.theme-win98 .w98-menubar, body.theme-os2.theme-win98 .np-status, body.theme-os2.theme-win98 .menu {
      background:#CFCFCF!important; }
    body.theme-os2.theme-win98 .w98-menubar span { font-weight:700!important; color:#000!important; }
    body.theme-os2.theme-win98 .k, body.theme-os2.theme-win98 button {
      background:#CFCFCF!important; border:1px solid #000!important; border-radius:0!important; color:#000!important;
      box-shadow:inset 1px 1px 0 #FFF,inset -1px -1px 0 #828282!important; }
    body.theme-os2.theme-win98 .k:active, body.theme-os2.theme-win98 button:active {
      box-shadow:inset 1px 1px 0 #828282,inset -1px -1px 0 #FFF!important; }
    body.theme-os2.theme-win98 #pad, body.theme-os2.theme-win98 textarea, body.theme-os2.theme-win98 input,
    body.theme-os2.theme-win98 .display, body.theme-os2.theme-win98 #display {
      background:#FFF!important; color:#000!important; border:none!important; box-shadow:inset 1px 1px 0 #828282,inset -1px -1px 0 #FFF!important; }
    """

    /// Marks the page as OS/2 and lays the repaint over its Windows 98 chrome.
    static let js = "(function(){var e=document.getElementById('w98scheme'); if(e) e.remove(); document.body.classList.add('theme-os2');"
        + " var st=document.createElement('style'); st.id='w98scheme'; st.textContent=`\(css)`; document.head.appendChild(st);})();"
}
