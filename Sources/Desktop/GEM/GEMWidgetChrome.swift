import Foundation

/// RetroMac's widgets (clock, calculator, Notepad, CPU monitor, Explorer, Run) under Atari TOS 4.04.
/// The pages have no GEM furniture of their own: they draw their Windows 98 furniture
/// (`RetroFrameTheme.widgetKey`) and this layer repaints it as the APPS window draws itself
/// (`GEMAppsView`): 20-unit gadgets in one black line each, raised in white and #B2B2B2 over the
/// #CFCFCF face, the close box at the left of the title bar and the full box at its right, the
/// title centred in the 8 × 16 font, black in the front window and white behind it. One unit is
/// one point here, the widgets' own size, where APPS at "TOS original" draws two.
enum GEMWidgetChrome {
    /// A `GEMChrome` bitmap as an SVG data URL, "#" set in `ink`, one unit a pixel, crisp.
    static func svg(_ rows: [String], ink: String, crisp: Bool = true) -> String {
        var d = ""
        for (y, row) in rows.enumerated() {
            for (x, c) in row.enumerated() where c == "#" { d += "M\(x) \(y)h1v1h-1z" }
        }
        let w = rows.map(\.count).max() ?? 0
        return "url(\"data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='\(w)' height='\(rows.count)'\(crisp ? " shape-rendering='crispEdges'" : "")><path fill='\(ink)' d='\(d)'/></svg>\")"
    }

    /// MultiTOS's iconify box, as `GEMOverlayBar` draws it.
    static let iconifyMark = ["#########", "#.......#", "#.......#", "#.......#", "####....#", "####....#", "####....#", "####....#", "#########"]

    /// PxPlus IBM VGA 8x16 (the Notepad's copy, CC BY-SA 4.0) inlined, since most widget pages may
    /// read only their own folder. Empty when the app bundle has no copy (tests): the stack falls back.
    static let fontFace: String = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Widgets/Notepad/fonts/PxPlus_IBM_VGA_8x16.ttf"),
              let data = try? Data(contentsOf: url) else { return "" }
        return "@font-face{font-family:\"RMGEMVGA\";src:url(data:font/ttf;base64,\(data.base64EncodedString()));}"
    }()

    static var css: String {
        let b = "body.theme-gem.theme-win98"
        let off = "\(b).rm-blur, \(b).inactive"   // the widget's panel is not key (WidgetBlur; the Explorer's own class)
        let font = "\"RMGEMVGA\",\"PxVGA\",Menlo,monospace"
        let raised = "inset 0 0 0 1px #000,inset 2px 2px 0 #FFF,inset -2px -2px 0 #B2B2B2"
        let marks: [(String, [String], Int, Int)] = [("w98close", GEMChrome.closeMark, 7, 5), ("w98max", GEMChrome.fullMark, 7, 4), ("w98min", iconifyMark, 6, 6)]
        var markCSS = ""
        for (id, rows, x, y) in marks {
            let w = rows.map(\.count).max() ?? 0
            markCSS += """
            \(b) #\(id)::before { left:\(x)px!important; top:\(y)px!important; width:\(w)px!important; height:\(rows.count)px!important;
              background:\(svg(rows, ink: "black")) no-repeat!important; }
            \(b) #\(id):active::before, \(b) #\(id).is-press::before, \(off.split(separator: ",").map { "\($0) #\(id)::before" }.joined(separator: ","))
              { background:\(svg(rows, ink: "white")) no-repeat!important; }

            """
        }
        return fontFace + """
        \(b) .w98-menubar, \(b) .np-status, \(b) .w98-menubar span, \(b) .menu, \(b) .w98-mi, \(b) .w98-drop {
          font-family:\(font)!important; font-size:16px!important; font-weight:400!important; -webkit-font-smoothing:none; }
        \(b) #win, \(b) .window {
          background:#CFCFCF!important; padding:0!important; border:none!important; border-radius:0!important; box-shadow:none!important;
          outline:none!important; }
        /* The window's black line over everything in it, which an outline is not. */
        \(b) #win::after, \(b) .window::after {
          content:""; position:absolute; inset:0; border:1px solid #000; pointer-events:none; z-index:100; }
        \(b) .window::after { border-width:1.6667px; }
        \(b) .w98-title {
          margin:0!important; height:20px!important; flex:0 0 20px!important; padding:0!important; gap:0!important; background:none!important; }
        \(b) .w98-ico, \(b) .w98-title .ico16, \(b) #w98help { display:none!important; }
        /* The CPU monitor draws at 0.6 and counter-scales its chrome, as every theme there does. */
        \(b) .window .w98-title { zoom:1.6667; }
        \(b) .w98-cap {
          flex:1 1 auto!important; align-self:stretch; height:20px; display:flex!important; align-items:center; justify-content:center;
          margin:0 -1px!important; padding:0 8px!important; background:#CFCFCF!important; color:#000!important; text-shadow:none!important;
          font:400 16px/16px \(font)!important; -webkit-font-smoothing:none; box-shadow:\(raised)!important; }
        \(off.split(separator: ",").map { "\($0) .w98-cap" }.joined(separator: ",")) { color:#FFF!important; }
        \(b) .w98-title .w98-btn {
          position:relative; width:20px!important; height:20px!important; flex:0 0 20px!important; margin:0!important; padding:0!important;
          border:none!important; background:#CFCFCF!important; font-size:0!important; color:transparent!important; box-shadow:\(raised)!important; }
        \(b) .w98-title .w98-btn:active, \(b) .w98-title .w98-btn.is-press { background:#000!important; box-shadow:inset 0 0 0 1px #000!important; }
        \(b) #w98close { order:-1; }
        \(b) .w98-title .w98-btn::after { content:none!important; }
        \(b) .w98-title .w98-btn::before {
          content:""!important; position:absolute!important; transform:none!important; border:none!important; box-shadow:none!important;
          right:auto!important; bottom:auto!important; }
        \(markCSS)
        \(b) .body, \(b) .np-toolbar, \(b) .memind, \(b) .np-status, \(b) .menu { background:#CFCFCF!important; }
        \(b) .w98-menubar { background:#FFF!important; color:#000!important; box-shadow:inset 0 -1px 0 #000, inset 1px 0 0 #000, inset -1px 0 0 #000!important;
          border:none!important; height:19px!important; padding:0 8px!important; align-items:center; }
        \(b) .w98-menubar span, \(b) .w98-m { padding:0 8px!important; line-height:16px!important; font-size:16px!important; color:#000!important; }
        \(b) .w98-m.open { background:#000!important; color:#FFF!important; box-shadow:none!important; }
        \(b) .w98-drop { background:#FFF!important; color:#000!important; padding:0!important; box-shadow:inset 0 0 0 1px #000!important; border:none!important; }
        \(b) .w98-mi { line-height:16px!important; padding:0 8px 0 24px!important; color:#000!important; }
        \(b) .w98-mi:hover { background:#000!important; color:#FFF!important; }
        \(b) .np-toolbar, \(b) .np-status { border:none!important; box-shadow:inset 0 0 0 1px #000!important; }
        \(b) .k, \(b) button {
          background:#CFCFCF!important; border:none!important; border-radius:0!important; color:#000!important; box-shadow:\(raised)!important; }
        \(b) .k:active, \(b) button:active { background:#000!important; color:#FFF!important; box-shadow:inset 0 0 0 1px #000!important; }
        \(b) #pad, \(b) textarea, \(b) input, \(b) .disp, \(b) .display, \(b) #display, \(b) .main {
          background:#FFF!important; color:#000!important; border:none!important; border-radius:0!important; box-shadow:inset 0 0 0 1px #000!important; }
        """
    }

    /// Marks the page as GEM and lays the repaint over its Windows 98 chrome, wrapped in a function
    /// like the Win98 scheme injection so nothing collides with the page's own globals.
    static var js: String {
        "(function(){var e=document.getElementById('w98scheme'); if(e) e.remove(); document.body.classList.add('theme-gem');"
            + " var st=document.createElement('style'); st.id='w98scheme'; st.textContent=`\(css)`; document.head.appendChild(st);})();"
    }
}
