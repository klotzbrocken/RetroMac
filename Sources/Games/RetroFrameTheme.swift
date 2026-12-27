import AppKit

/// Central place for theme-aware window framing of launched content (games, TV/video).
/// Games/engines that support it draw a matching window frame (e.g. Pac-Man's BeOS Lasche);
/// external engines (GZDoom, ares, …) ignore it. Default falls back to current behaviour.
enum RetroFrameTheme {

    /// Active RetroMac theme key handed to launched processes via RETROMAC_THEME.
    ///
    /// This one value drives the window chrome, window borders, widget chrome, TV chrome and the
    /// context-menu style across ~30 call sites. It is therefore the single place that decides
    /// "which era does this theme look like" — so it reads the theme's DECLARED `chrome.style`
    /// (Manifest 2.0). A theme can pick its renderer without any central switch being edited;
    /// the display-name heuristic below survives only for pre-2.0 themes that declare nothing.
    /// A slug for the ACTIVE theme by name, for the places that need one era rather than the
    /// chrome family. `key()` collapses Windows 95, 98 and Me into `win98` on purpose, because
    /// they draw the same chrome — but they do not furnish their windows the same way, and Me is
    /// the one with the web-view panel and without the navigation toolbar.
    ///
    /// Empty when no theme is on, so a caller can add nothing rather than a misleading class.
    static func eraSlug() -> String {
        guard AppSettings.shared.dockEnabled,
              let name = ThemeManager.shared.activeTheme?.config.name, !name.isEmpty else { return "" }
        let lower = name.lowercased()
        var out = ""
        var lastWasDash = false
        for ch in lower {
            if ch.isLetter || ch.isNumber { out.append(ch); lastWasDash = false }
            else if !lastWasDash && !out.isEmpty { out.append("-"); lastWasDash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    /// The chrome a widget page draws. The pages have none for CDE, Photon, KDE or GEM: they draw
    /// their Windows 98 furniture and `CDEWidgetChrome` / `PhotonWidgetChrome` / `KDEWidgetChrome` / `OS2WidgetChrome` /
    /// `GEMWidgetChrome` repaint it.
    static func widgetKey(_ key: String = key()) -> String {
        if key == "xpaqua" { return "macosx" }   // Windows XP · Aqua wears 10.0's windows
        if key == "xpbeos" { return "winxp" }    // XP's pages, dressed by BeWidgetChrome; Mac OS X · BeOS keeps 10.0's
        return ["cde", "photon", "kde", "gem", "os2"].contains(key) ? "win98" : key
    }

    static func key() -> String {
        // Only frame launched content (TV window chrome, game frames) when a theme
        // is actually ON. After a clean launch ThemeManager still remembers the last
        // theme, but dockEnabled == false means "no theme active" — TV/games must not
        // inherit a stale theme's window chrome / menu bar.
        guard AppSettings.shared.dockEnabled else { return "default" }
        guard let config = ThemeManager.shared.activeTheme?.config else { return "default" }
        if let declared = config.chromeKey, !declared.isEmpty { return declared }
        return legacyKeyFromName(config.name)
    }

    /// Pre-Manifest-2.0 fallback: guess the chrome from the display name. Kept byte-for-byte as it
    /// was so imported themes without a `chrome.style` keep rendering exactly as before.
    static func legacyKeyFromName(_ displayName: String) -> String {
        let name = displayName.lowercased()
        if name.contains("beos"), !name.contains("windows"), !name.contains("mac os") { return "beos" }   // not XP or OS X in its look
        if name.contains("mac os 9") || name.contains("copland") { return "macos9" }
        if name.contains("mac os 6") { return "macos6" }     // authentic 1-bit System 6 chrome (System6Chrome)
        if name.contains("system 7") { return "system7" }    // System 7.1 (System7Chrome)
        // The Aqua family splits in two. "macosx" is Cheetah-era Aqua: pinstripes, gel controls,
        // candy scrollbars. 10.6 dropped all of that for a flat unified grey title bar, and 10.8 kept
        // it, so Snow Leopard and Mountain Lion share their own key instead of borrowing 2001's look.
        if name.contains("snow leopard") || name.contains("mountain lion") || name.contains("mavericks") { return "snowleopard" }
        if name.contains("mac os x") { return "macosx" }
        if name.contains("windows 7") || name.contains("windows vista") { return "win7" }   // Aero glass chrome (drawWin7)
        if name.contains("windows 98") { return "win98" }
        if name.contains("gaming pc") { return "win98" }    // the Windows Gaming PC 99 runs 98 SE
        if name.contains("windows 95") { return "win98" }   // Win95 reuses the 98 chrome (solid navy via chromeColors)
        if name.contains("windows me") { return "win98" }   // Millennium Edition reuses the 98 chrome
        if name.contains("windows nt") { return "win98" }   // NT 4.0 wore 95's chrome
        if name.contains("windows 2000") { return "win98" }   // 2000 kept the 98 frame, recoloured
        if name.contains("windows 3") { return "win31" }   // flat pre-3D window frame
        if name.contains("windows xp"), name.contains("aqua") { return "xpaqua" }
        if name.contains("windows xp"), name.contains("beos") { return "xpbeos" }
        if name.contains("windows xp") || name == "xp" || name.hasPrefix("xp ") { return "winxp" }
        if name.contains("longhorn") { return "winxp" }   // Longhorn 4051 wears XP's chrome in Slate
        if name.contains("rhapsody") { return "macos9" }  // Rhapsody DR2 wore Mac OS 8's Platinum
        if name.contains("maiks favourite") || name.contains("maiks favorite") { return "maiksfav" }
        if name.contains("nextstep") || name.contains("next step") { return "nextstep" }
        if name.contains("solaris") { return "cde" }   // Solaris 8, the Common Desktop Environment
        if name.contains("qnx") { return "photon" }    // QNX 6.2.1, Photon
        if name.hasPrefix("kde") { return "kde" }       // KDE 1.0
        if name.contains("os/2") { return "os2" }      // OS/2 Warp 4, Presentation Manager
        if name.contains("futurama") { return "futurama" }
        if name.contains("halloween") { return "halloween" }   // fireballs for the lights
        if name.contains("amiga") || name.contains("workbench") { return "amiga" }   // AmigaOS 4.1
        if name.contains("atari") { return "gem" }   // TOS 4.04, GEM on the Falcon030
        if name.contains("irix") { return "irix" }   // IRIX 6.5, 4Dwm
        return "default"
    }

    /// Windows Vista declares Windows 7's chrome key ("win7"): the Aero frames, widgets and tray are
    /// the same. Ask this only where Vista looks different — the black glass taskbar, the Start
    /// menu's foot and the one-line clock.
    static var isVista: Bool {
        ThemeManager.shared.activeTheme?.config.id == WindowsAppearance.Era.vista.rawValue
    }
    /// Windows 7 itself, by its stable id: the Superbar's Peek and the Libraries are only its own.
    static var isSeven: Bool {
        ThemeManager.shared.activeTheme?.config.id == WindowsAppearance.Era.seven.rawValue
    }

    /// Longhorn 4051 declares XP's chrome key ("winxp"): taskbar, tray, task buttons, Start menu
    /// and title bars are XP's, recoloured in Slate. Ask this where Slate looks different.
    static var isLonghorn: Bool {
        key() == "winxp" && ThemeManager.shared.activeTheme?.config.id == "com.retromac.microsoft.longhorn4051"
    }

    /// The two concepts Windows XP runs in another system's clothes: XP's taskbar, Start menu and
    /// ways, in 10.0's look ("xpaqua") or BeOS R5's ("xpbeos", see `XPBeOS`). Keys of their own,
    /// so that neither XP's Luna nor the Mac's Dock is taken for them.
    static var isXPAqua: Bool { ["xpaqua", "xpbeos"].contains(key()) }

    /// Rhapsody DR2 declares Mac OS 9's chrome key ("macos9"): Platinum windows and the
    /// Application menu, with NeXT's Workspace Manager behind them. Ask this where DR2 differs.
    static var isRhapsody: Bool {
        ThemeManager.shared.activeTheme?.config.id == "com.retromac.apple.rhapsody-dr2"
    }

    /// Process environment to merge into a launched game so it can match the RetroMac theme.
    static func gameEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["RETROMAC_THEME"] = key()
        return env
    }

    /// The face of System 6, Mac OS 9 or Mac OS X for a widget page. A page may read only its own
    /// folder, so the font goes in with the script.
    static func macFaceJS() -> String {
        // --mac-font is what the clock's canvas writes in.
        let text = "body,body button,body select,body .k,body .tab b,body .be-item .lbl,body .m9-info,body .np-status"
        var css = ""
        func face(_ name: String, _ file: String) -> String {
            let data = Bundle.main.resourceURL.flatMap { try? Data(contentsOf: $0.appendingPathComponent(file)) }
            return data.map { "@font-face{font-family:\(name);src:url(data:font/opentype;base64,\($0.base64EncodedString()));}" } ?? ""
        }
        switch ClassicMenuBarProfile.active {
        case .system6: css = face("Chicago", "Widgets/AppFolder/ChiKareGo2.woff2")
            + "\(text){font-family:Chicago,Geneva,sans-serif!important;font-size:16px!important;font-weight:400!important;}body{--mac-font:16px Chicago;}"
        case .macOS9: css = face("Charcoal", "Fonts/ClioSans97-RetroMac.otf") 
            + "\(text),#npfile{font-family:Charcoal,Geneva,sans-serif!important;font-weight:400!important;}body .k{font-size:12px!important;}body{--mac-font:13px Charcoal;}"
        case let p? where p.aqua && p != .luna && p != .beos: 
            css = "\(text){font-family:'Lucida Grande',sans-serif!important;}body .k{font-size:12px!important;}body{--mac-font:bold 12px 'Lucida Grande';}"
        default: break
        }
        return """
        (function(){var f=document.getElementById('rm-macface'),css=`\(css)`;
        if(!f){f=document.createElement('style');f.id='rm-macface';document.head.appendChild(f);}
        if(f.textContent!==css)f.textContent=css;})();
        """
    }

    /// What a widget page runs to dress itself: its `setTheme`, and under a theme with 10.4's
    /// metal (`chrome.titleBar: "brushed"`) a layer that turns the Aqua bar and frame into it,
    /// with the same profile `AquaChrome.brushedBar` draws natively.
    static func widgetThemeJS(_ key: String) -> String {
        var js = "window.setTheme && window.setTheme('\(key)');"
        let on = AquaChrome.brushed && key == "macosx"
        js += """
        (function(){var s=document.getElementById('rm-brushed');
        if(!s){s=document.createElement('style');s.id='rm-brushed';s.textContent=`\(brushedCSS)`;document.head.appendChild(s);}
        document.body.classList.toggle('brushed',\(on));
        var l=document.getElementById('rm-lion');
        if(!l){l=document.createElement('style');l.id='rm-lion';l.textContent=`\(lionCSS)`;document.head.appendChild(l);}
        document.body.classList.toggle('lion',\(key == "snowleopard" && SnowLeopardChrome.lion));
        var g=document.getElementById('rm-slate');
        if(!g){g=document.createElement('style');g.id='rm-slate';g.textContent=`\(slateCSS)`;document.head.appendChild(g);}
        document.body.classList.toggle('slate',\(key == "winxp" && isLonghorn));
        var u=document.getElementById('rm-luna');
        if(!u){u=document.createElement('style');u.id='rm-luna';u.textContent=`\(lunaCSS)`;document.head.appendChild(u);}
        document.body.classList.toggle('luna',\(key == "macosx" && MacLuna.isOn));})();
        """
        return js + macFaceJS() + WindowsAppearance.widgetJS(key)   // XP's Luna scheme, the glass colour of Vista and 7
    }

    /// Longhorn 4051's Slate over the widgets' Luna: the graphite frame, the caption that changes
    /// brightness across its width, and the drawn Slate caption buttons (Resources/Chrome/slate).
    /// Each widget names its XP caption a little differently; all of the names are covered.
    private static let slateCSS = """
    body.slate.theme-winxp #win,body.slate.theme-winxp .window{background:#4C4F4D!important;}
    body.slate.theme-winxp .xp-title,body.slate.theme-winxp .xp-caption{
      background:linear-gradient(to bottom,rgba(255,255,255,.22),rgba(0,0,0,.18)),
        linear-gradient(to right,#4B504D 0%,#8A8C87 30%,#A6A5A6 43%,#A6A6A8 56%,#8B8C86 68%,#737476 81%,#555756 100%)!important;
      box-shadow:none!important;}
    body.slate.theme-winxp.inactive .xp-title,body.slate.theme-winxp.inactive .xp-caption{opacity:.85;}
    body.slate.theme-winxp .xp-close,body.slate.theme-winxp .xp-min,body.slate.theme-winxp .xp-max,
    body.slate.theme-winxp #xpclose,body.slate.theme-winxp #xpmin,body.slate.theme-winxp #xpmax{
      background-color:transparent!important;border:none!important;box-shadow:none!important;
      background-size:21px 21px!important;background-repeat:no-repeat!important;background-position:center!important;}
    body.slate.theme-winxp .xp-close::before,body.slate.theme-winxp .xp-close::after,body.slate.theme-winxp .xp-min::before,
    body.slate.theme-winxp .xp-min::after,body.slate.theme-winxp .xp-max::before,body.slate.theme-winxp .xp-max::after{content:none!important;}
    body.slate.theme-winxp .xp-close,body.slate.theme-winxp #xpclose{background-image:-webkit-image-set(url(../../Chrome/slate/close.png) 1x,url(../../Chrome/slate/close@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-close:hover,body.slate.theme-winxp #xpclose:hover{background-image:-webkit-image-set(url(../../Chrome/slate/close-hover.png) 1x,url(../../Chrome/slate/close-hover@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-close:active,body.slate.theme-winxp #xpclose:active{background-image:-webkit-image-set(url(../../Chrome/slate/close-active.png) 1x,url(../../Chrome/slate/close-active@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-min,body.slate.theme-winxp #xpmin{background-image:-webkit-image-set(url(../../Chrome/slate/min.png) 1x,url(../../Chrome/slate/min@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-min:hover,body.slate.theme-winxp #xpmin:hover{background-image:-webkit-image-set(url(../../Chrome/slate/min-hover.png) 1x,url(../../Chrome/slate/min-hover@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-min:active,body.slate.theme-winxp #xpmin:active{background-image:-webkit-image-set(url(../../Chrome/slate/min-active.png) 1x,url(../../Chrome/slate/min-active@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-max,body.slate.theme-winxp #xpmax{background-image:-webkit-image-set(url(../../Chrome/slate/max.png) 1x,url(../../Chrome/slate/max@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-max:hover,body.slate.theme-winxp #xpmax:hover{background-image:-webkit-image-set(url(../../Chrome/slate/max-hover.png) 1x,url(../../Chrome/slate/max-hover@2x.png) 2x)!important;}
    body.slate.theme-winxp .xp-max:active,body.slate.theme-winxp #xpmax:active{background-image:-webkit-image-set(url(../../Chrome/slate/max-active.png) 1x,url(../../Chrome/slate/max-active@2x.png) 2x)!important;}
    """

    /// Mac OS X · Luna over the widgets' 10.0: the blue bar and frame, and the drawn square buttons
    /// (Resources/Chrome/macluna). CPU Monitor's page is scaled 5/3 (it has .mx-btn lights). A button
    /// the widget does not use shows its disabled picture: only the folder page minimises, only it
    /// and CPU Monitor zoom.
    private static let lunaCSS: String = {
        let sel = "body.luna.theme-macosx:not(.theme-snowleopard)"
        func pic(_ n: String) -> String { "background-image:-webkit-image-set(url(../../Chrome/macluna/\(n).png) 1x,url(../../Chrome/macluna/\(n)@2x.png) 2x)!important;" }
        func rows(_ c: [Int], _ k: Double) -> String {
            c.enumerated().map { i, v in String(format: "#%06X %.2fpx %.2fpx", v, Double(i) * k, Double(i + 1) * k) }.joined(separator: ",")
        }
        let caption = Array(MacLuna.caption.prefix(30)) + [0x0B40B0]
        return """
        \(sel) #win,\(sel) .window,\(sel) .be-win{border:none!important;border-radius:9px 9px 0 0!important;padding:0 3px 3px!important;
          box-sizing:border-box!important;background:#0951D8!important;box-shadow:inset 0 0 0 1px #002E9A!important;}
        \(sel) .window{border-radius:15px 15px 0 0!important;padding:0 5px 5px!important;}
        \(sel) .mx-title{height:31px!important;flex:0 0 31px!important;margin:0 -3px!important;padding:0 0 0 6px!important;border:none!important;box-sizing:border-box!important;
          background:linear-gradient(to bottom,\(rows(caption, 1)))!important;box-shadow:inset 1px 0 0 #002E9A,inset -1px 0 0 #002E9A!important;}
        \(sel) .mx-title:has(.mx-btn){height:51.67px!important;flex:0 0 51.67px!important;margin:0 -5px!important;padding:0 0 0 10px!important;
          background:linear-gradient(to bottom,\(rows(caption, 5.0 / 3)))!important;}
        \(sel) .mx-lights{gap:3px!important;margin:-1px 0 0!important;}
        \(sel) .mx-title:has(.mx-btn) .mx-lights{gap:5px!important;margin:-1.67px 0 0!important;}
        \(sel) .mx-gel,\(sel) .mx-btn{width:22px!important;height:22px!important;flex:0 0 22px!important;border:none!important;border-radius:0!important;
          box-shadow:none!important;background-color:transparent!important;background-repeat:no-repeat!important;background-size:100% 100%!important;}
        \(sel) .mx-btn{width:36.67px!important;height:36.67px!important;flex:0 0 36.67px!important;}
        \(sel) .mx-gel::before,\(sel) .mx-btn::before,\(sel) .mx-gel::after,\(sel) .mx-btn::after{display:none!important;}
        \(sel) .mx-glyph,\(sel) .mx-pill,\(sel) .mx-toolbar,\(sel) .mx-proxy{display:none!important;}
        \(sel) .mx-close{\(pic("close"))}
        \(sel) .mx-close:active,\(sel) .mx-close.is-press{\(pic("close-active"))}
        \(sel) .mx-min{\(pic("minimize-disabled"))}
        \(sel) .be-win .mx-min{\(pic("minimize"))}
        \(sel) .be-win .mx-min:active,\(sel) .be-win .mx-min.is-press{\(pic("minimize-active"))}
        \(sel) .mx-zoom{\(pic("zoom-disabled"))}
        \(sel) .be-win .mx-zoom,\(sel) .window .mx-zoom{\(pic("zoom"))}
        \(sel) .be-win .mx-zoom:active,\(sel) .be-win .mx-zoom.is-press,\(sel) .window .mx-zoom.is-press{\(pic("zoom-active"))}
        \(sel) .mx-cap,\(sel) .mx-caption{font:700 15px "Trebuchet MS",Tahoma,sans-serif!important;color:#fff!important;text-shadow:1px 1px 1px rgba(6,34,95,.85)!important;}
        \(sel) .window .mx-caption{font-size:25px!important;}
        \(sel) .body,\(sel) .np-toolbar,\(sel) .np-status,\(sel) .be-status{background:#ECE9D8!important;}
        \(sel) .be-item .lbl{font-family:Tahoma,sans-serif!important;}
        \(sel) .be-grid .be-item.sel .lbl,\(sel) .be-grid.list .be-item.sel{background:#316AC5!important;color:#fff!important;}
        """
    }()

    /// 10.9's caption over the widgets' 10.6 one, the same values SnowLeopardChrome draws.
    /// CPU Monitor's page is scaled 5/3 (it has .mx-btn lights), so its lines are too.
    private static let lionCSS = """
    body.lion.theme-snowleopard .mx-title{background:linear-gradient(to bottom,#eaeaea,#d3d3d3)!important;
      box-shadow:inset 0 1px 0 #f3f3f3,inset 0 -1px 0 #7f7f7f!important;}
    body.lion.theme-snowleopard .mx-title:has(.mx-btn){box-shadow:inset 0 1.67px 0 #f3f3f3,inset 0 -1.67px 0 #7f7f7f!important;}
    body.lion.theme-snowleopard .mx-cap,body.lion.theme-snowleopard .mx-caption{font-weight:400!important;}
    """

    private static let brushedCSS = """
    body.brushed #win,body.brushed .window{border-color:#7e7e7e!important;
      background:repeating-linear-gradient(to bottom,rgba(255,255,255,.05) 0 1px,rgba(0,0,0,.035) 1px 2px,rgba(255,255,255,0) 2px 3px),
        linear-gradient(to right,#b6b6b6,#c4c4c4 20%,#cfcfcf 35%,#dadada 50%,#d0d0d0 65%,#c4c4c4 80%,#b6b6b6)!important;}
    body.brushed .mx-title{border-bottom:1px solid #8e8e8e!important;
      background:linear-gradient(to bottom,#f5f5f5 0 1px,transparent 1px),
        repeating-linear-gradient(to bottom,rgba(255,255,255,.05) 0 1px,rgba(0,0,0,.035) 1px 2px,rgba(255,255,255,0) 2px 3px),
        linear-gradient(to right,#b6b6b6,#c4c4c4 20%,#cfcfcf 35%,#dadada 50%,#d0d0d0 65%,#c4c4c4 80%,#b6b6b6)!important;}
    body.brushed .mx-toolbar,body.brushed .be-win{border-bottom-color:#8e8e8e!important;
      background:repeating-linear-gradient(to bottom,rgba(255,255,255,.05) 0 1px,rgba(0,0,0,.035) 1px 2px,rgba(255,255,255,0) 2px 3px),
        linear-gradient(to right,#b6b6b6,#c4c4c4 20%,#cfcfcf 35%,#dadada 50%,#d0d0d0 65%,#c4c4c4 80%,#b6b6b6)!important;}
    body.brushed .mx-cap,body.brushed .mx-caption{text-shadow:0 1px 0 rgba(255,255,255,.7)!important;}
    """

}
