import AppKit

/// RetroMac's own windows (Applications, Calculator, Notepad, Clock, CPU) under the Copland
/// theme. Their pages draw Mac OS 9's Platinum; this lays Copland D11E4's own pieces over it —
/// the title bar boxes, the scroll arrows and the lavender thumbs from the StandardTheme `pixs`
/// (`Resources/Chrome/copland`). An inactive window is already flat and box-less from the pages'
/// own Platinum rules, as D11E4 drew it too. The native overlay over the title bar takes the mouse,
/// so a held box gets `is-press` from `setBtnState`, not `:active`. Injected like a Windows 98
/// scheme, as the page's `#w98scheme` style, with the body class `era-copland` for the pages' code.
enum CoplandWidgetChrome {

    static var js: String {
        let css = """
        body.theme-macos9 .m9-close,body.theme-macos9 .m9-zoom,body.theme-macos9 .m9-collapse{width:13px!important;height:13px!important;
          border:none!important;box-shadow:none!important;image-rendering:pixelated;background-size:13px 13px!important;background-repeat:no-repeat!important;}
        body.theme-macos9 .m9-close{background-image:\(url("close"))!important;margin:3px 0 0 4px!important;}
        body.theme-macos9 .m9-zoom{background-image:\(url("zoom"))!important;margin:3px 3px 0 0!important;}
        body.theme-macos9 .m9-collapse{background-image:\(url("collapse"))!important;margin:3px 4px 0 3px!important;}
        body.theme-macos9 .m9-close:active,body.theme-macos9 .m9-close.is-press{background-image:\(url("close-active"))!important;}
        body.theme-macos9 .m9-zoom:active,body.theme-macos9 .m9-zoom.is-press{background-image:\(url("zoom-active"))!important;}
        body.theme-macos9 .m9-collapse:active,body.theme-macos9 .m9-collapse.is-press{background-image:\(url("collapse-active"))!important;}
        body.theme-macos9 .m9-zoom::before,body.theme-macos9 .m9-zoom::after,
        body.theme-macos9 .m9-collapse::before,body.theme-macos9 .m9-collapse::after{content:none!important;}
        body.theme-macos9 .sb-btn{border:none!important;box-shadow:none!important;image-rendering:pixelated;
          background-size:100% 100%!important;background-repeat:no-repeat!important;}
        body.theme-macos9 .sb-btn[data-v="-1"]{background-image:\(url("sb-up"))!important;}
        body.theme-macos9 .sb-btn[data-v="1"]{background-image:\(url("sb-down"))!important;}
        body.theme-macos9 .sb-btn[data-h="-1"]{background-image:\(url("sb-left"))!important;}
        body.theme-macos9 .sb-btn[data-h="1"]{background-image:\(url("sb-right"))!important;}
        body.theme-macos9 .sb-btn[data-v="-1"]:active{background-image:\(url("sb-up-active"))!important;}
        body.theme-macos9 .sb-btn[data-v="1"]:active{background-image:\(url("sb-down-active"))!important;}
        body.theme-macos9 .sb-btn[data-h="-1"]:active{background-image:\(url("sb-left-active"))!important;}
        body.theme-macos9 .sb-btn[data-h="1"]:active{background-image:\(url("sb-right-active"))!important;}
        body.theme-macos9 .sb-trough{background:#eeeeee!important;}
        body.theme-macos9 .vsb .sb-arrows:first-child .sb-btn[data-v="1"],body.theme-macos9 .vsb .sb-arrows:last-child .sb-btn[data-v="-1"],
        body.theme-macos9 .hsb .sb-arrows:first-child .sb-btn[data-h="1"],body.theme-macos9 .hsb .sb-arrows:last-child .sb-btn[data-h="-1"]{display:none!important;}
        body.theme-macos9 .sb-thumb{border:none!important;box-shadow:none!important;image-rendering:pixelated;}
        body.theme-macos9 .sb-thumb[data-thumb="v"]{background:\(url("sb-thumb-v")) center/16px 19px no-repeat!important;}
        body.theme-macos9 .sb-thumb[data-thumb="h"]{background:\(url("sb-thumb-h")) center/19px 16px no-repeat!important;}
        body.theme-macos9 .sb-thumb::before,body.theme-macos9 .sb-thumb::after{content:none!important;}
        body.theme-macos9 .sb-idle .sb-thumb{display:none!important;}
        \(finder)
        """
        let literal = css.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "`", with: "\\`")
        return """
        (function(){var e=document.getElementById('w98scheme'); if(e) e.remove();
          var s=document.createElement('style'); s.id='w98scheme'; s.textContent=`\(literal)`;
          document.head.appendChild(s); document.body.classList.add('era-copland'); window.buildGrid&&buildGrid();})();
        """
    }

    /// The Applications window's and the folders' own measures, off D11E4's open disk: 32 px icons
    /// right over their 12 px name plates in Geneva 9, the three values under the title, the name
    /// field in turquoise while a name is typed, and the 20 px push button.
    private static let finder = """
        @font-face{font-family:Geneva_9_rest;src:local("Geneva");size-adjust:56.25%;}
        @font-face{font-family:Chicago_12;src:\(chicago) format("woff2");}
        body.era-copland .m9-plaque{background-image:none!important;padding:0 8px!important;font-family:Charcoal,ChicagoFLF,Chicago_12,sans-serif!important;font-size:16px!important;}
        body.era-copland .m9-info{display:grid!important;grid-template-columns:1fr auto 1fr;height:21px!important;flex:0 0 21px;line-height:19px!important;margin:0 4px!important;padding:0 10px 0 12px;
          background:#dddddd!important;border:1px solid #000!important;box-shadow:inset 0 1px #fff,inset 0 -1px #aaa!important;font:16px/19px Geneva_9,Geneva_9_rest!important;letter-spacing:0!important;white-space:nowrap;}
        body.era-copland .m9-info span:first-child{text-align:left;} body.era-copland .m9-info span:last-child{text-align:right;}
        body.era-copland .be-mid{margin-top:-1px!important;box-shadow:none!important;}
        body.era-copland .be-status{box-shadow:none!important;} body.era-copland .be-count{display:none!important;}
        body.era-copland .vsb,body.era-copland .hsb{background:#eeeeee;} body.era-copland .vsb{border-left:1px solid #000;width:15px;box-sizing:border-box;} body.era-copland .hsb{border-left:none;border-top:1px solid #000;height:15px;box-sizing:border-box;}
        body.era-copland .be-status{height:16px;border-top:none;border-bottom:1px solid #000;box-sizing:border-box;} body.era-copland .sb-trough{box-shadow:none;} body.era-copland .be-resize{height:auto;border-left:1px solid #000;border-top:1px solid #000;}
        /* The 16 px pictures bring their own black line all round; each side that lies on a line drawn already is cut off. */
        body.era-copland .sb-btn{width:14px;height:15px;font-size:0;background-size:16px 16px!important;background-position:-1px 0!important;}
        body.era-copland .sb-btn[data-v="-1"]{background-position:-1px -1px!important;}
        body.era-copland .hsb .sb-btn{width:15px;height:14px;background-position:0 -1px!important;} body.era-copland .hsb .sb-btn[data-h="-1"]{background-position:-1px -1px!important;}
        body.era-copland .sb-btn svg,body.era-copland .sb-thumb .grip{display:none;}
        body.era-copland .vsb.sb-idle .sb-btn[data-v="-1"]{background-image:\(url("sb-up", idle: true))!important;} body.era-copland .vsb.sb-idle .sb-btn[data-v="1"]{background-image:\(url("sb-down", idle: true))!important;}
        body.era-copland .hsb.sb-idle .sb-btn[data-h="-1"]{background-image:\(url("sb-left", idle: true))!important;} body.era-copland .hsb.sb-idle .sb-btn[data-h="1"]{background-image:\(url("sb-right", idle: true))!important;}
        body.era-copland .vsb:not(.sb-idle) .sb-trough{background:linear-gradient(90deg,#777 1px,#888 1px 2px,#aaa 2px calc(100% - 3px),#bbb calc(100% - 3px) calc(100% - 2px),#ccc calc(100% - 2px))!important;}
        body.era-copland .hsb:not(.sb-idle) .sb-trough{background:linear-gradient(#777 1px,#888 1px 2px,#aaa 2px calc(100% - 3px),#bbb calc(100% - 3px) calc(100% - 2px),#ccc calc(100% - 2px))!important;}
        body.era-copland .sb-thumb[data-thumb]{background-position:-1px -1px!important;}
        body.era-copland .be-grid:not(.list):not(.mini) .be-item{width:128px;padding-top:0;gap:0;}
        body.era-copland .be-grid:not(.list):not(.mini) .ic{width:32px;height:32px;}
        body.era-copland .ic img{image-rendering:pixelated;}
        body.era-copland .be-item .lbl{font:16px/12px Geneva_9,Geneva_9_rest;color:#000;background:#fff;padding:0 2px;height:12px;max-width:124px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}
        body.era-copland .be-item.sel .lbl{background:#000!important;color:#fff!important;}
        body.era-copland .be-item .lbl[hidden]{display:none;}
        body.era-copland .be-item{outline:none;}
        .cop-name{flex:0 0 auto;box-sizing:content-box;height:12px;margin-top:-1px;padding:1px;border:1px solid #000;outline:none;border-radius:0;min-width:20px;max-width:240px;text-align:center;
          font:16px/12px Geneva_9,Geneva_9_rest;color:#000;background:linear-gradient(#3ff,#3ff) content-box,#fff;position:relative;z-index:3;}
        .cop-name::selection{background:#3ff;color:#000;}
        body.era-copland .cop-note:not([hidden]){display:block;position:absolute;inset:24px 24px auto;z-index:1;text-align:center;font:16px/14px Geneva_9,Geneva_9_rest;color:#000;}
        .cop-note p{margin:0 auto 14px;max-width:340px;}
        .cop-btn{height:20px;margin:0 6px;padding:0 14px;font:16px/16px Geneva_9,Geneva_9_rest;color:#000;background:#ddd;border:1px solid #000;border-radius:3px;box-shadow:inset 1px 1px #fff,inset -1px -1px #777;}
        .cop-btn:active{background:#777;color:#fff;box-shadow:inset 1px 1px #555;}
        """

    /// The title font, for the pages that don't bring it themselves (the Calculator).
    private static let chicago: String = {
        let file = Bundle.main.resourceURL?.appendingPathComponent("Widgets/AppFolder/ChiKareGo2.woff2")
        return file.flatMap { try? Data(contentsOf: $0) }.map { "url(data:font/woff2;base64,\($0.base64EncodedString()))" } ?? "local(\"ChiKareGo2\")"
    }()

    /// A part as a data URL: the pages may only read their own folder. `idle`: with its arrow in
    /// #777, as D11E4 showed it with nothing to scroll.
    private static func url(_ name: String, idle: Bool = false) -> String {
        let key = idle ? name + "-idle" : name
        if let cached = cache[key] { return cached }
        let file = Bundle.main.resourceURL?.appendingPathComponent("Chrome/copland/\(name).png")
        var data = file.flatMap { try? Data(contentsOf: $0) }
        // Drawn over into RGBA first: the files are indexed, and those take no new colour.
        if idle, let src = data.flatMap(NSBitmapImageRep.init(data:)),
           let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: src.pixelsWide, pixelsHigh: src.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
           let ctx = NSGraphicsContext(bitmapImageRep: rep), let cg = src.cgImage {
            ctx.cgContext.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            ctx.flushGraphics()
            for y in 2..<rep.pixelsHigh - 2 { for x in 2..<rep.pixelsWide - 2 where (rep.colorAt(x: x, y: y)?.brightnessComponent ?? 1) < 0.1 {
                rep.setColor(NSColor(deviceRed: 0x77 / 255, green: 0x77 / 255, blue: 0x77 / 255, alpha: 1), atX: x, y: y)
            } }
            data = rep.representation(using: .png, properties: [:])
        }
        let value = data.map { "url(data:image/png;base64,\($0.base64EncodedString()))" } ?? "none"
        cache[key] = value
        return value
    }
    private static var cache: [String: String] = [:]
}
