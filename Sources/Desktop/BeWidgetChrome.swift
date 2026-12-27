import WebKit

/// BeOS R5's look over the pages of the two *What if* desktops: the widgets, and on Windows XP
/// also the Explorer, Run and the Task Manager. The page stays the host's own (`theme-winxp`,
/// `theme-macosx`), with its buttons, menus and `regions()`; only its materials change, as
/// `BeLook` draws them natively. The class sits on `html`, since `setTheme` rewrites the body's.
enum BeWidgetChrome {
    /// After a page has its theme: dress it, or take the dress off again.
    static func dress(_ webView: WKWebView) {
        let host = BeLook.host
        webView.evaluateJavaScript(js(host))
        if host != nil { webView.window?.hasShadow = false }   // R5's windows threw none
    }

    static func js(_ host: BeLook.Host?) -> String {
        guard let host else { return "document.documentElement.classList.remove('be','be-xp','be-mac');" }
        return """
        (function(){
          var root=document.documentElement, xp=\(host == .xp), t=document.getElementById(xp?'xptitle':'mxtitle');
          root.classList.remove('be-xp','be-mac'); root.classList.add('be',xp?'be-xp':'be-mac');
          var st=document.getElementById('be-skin'); if(!st){ st=document.createElement('style'); st.id='be-skin'; document.head.appendChild(st); }
          st.textContent=`\(css)`;
          if(document.getElementById('scaler')) root.style.setProperty('--k','1.66667');   // the CPU Monitor is drawn larger and scaled down
          if(document.getElementById('disp')) root.classList.add('be-calc');
          if(document.getElementById('face')){ root.classList.add('be-clock');
            window.style=function(){ return {bg:'#fff',ring:'#505050',tick:'#505050',hand:'#000',sec:'#D02020',num:false,face:'#fff'}; }; window.draw&&window.draw(); }
          if(!t) return;
          var w=t.parentElement; w.classList.add('be-w'); if(getComputedStyle(w).position==='static') w.style.position='relative';
          if(t.querySelector('.be-l')) return;
          var l=document.createElement('span'), r=document.createElement('span'), right=/^xp(min|max|close|help)$/; l.className='be-l'; r.className='be-r';
          Array.from(t.childNodes).forEach(function(n){ var btns=n.classList&&n.classList.contains('xp-btns');
            (btns||right.test(n.id||'')?r:l).appendChild(n); });
          t.appendChild(l); t.appendChild(r);
        })();
        """
    }

    private static func sign(_ path: String) -> String {
        "url(\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 15 15' shape-rendering='crispEdges'%3E%3Cg fill='none' stroke='%23000'%3E\(path)%3C/g%3E%3C/svg%3E\")"
    }
    private static let close = sign("%3Cpath shape-rendering='auto' stroke-width='1.3' d='M4 4l7 7M11 4l-7 7'/%3E")
    private static let minimize = sign("%3Cpath stroke-width='2' d='M4 11h7'/%3E")
    private static let maximize = sign("%3Cpath d='M4.5 4.5h6v6h-6z'/%3E")

    static let css = """
    .be-l,.be-r{display:contents;}
    html.be{--k:1;}
    html.be body{font-family:Helvetica,Arial,sans-serif!important;color:#000!important;--mac-font:11px Helvetica;--sel:#656565;}
    html.be body button,html.be body input,html.be body select,html.be body .k{font-family:Helvetica,Arial,sans-serif!important;}

    /* The window: no corners, no shadow, a dark line with light and shade in it under the tab. */
    html.be .be-w{isolation:isolate;background:none!important;border:none!important;border-radius:0!important;box-shadow:none!important;
      overflow:visible!important;padding:0 calc(var(--k)*4px) calc(var(--k)*4px)!important;box-sizing:border-box!important;}
    html.be .be-w::before{content:"";position:absolute;z-index:-1;left:0;right:0;bottom:0;top:calc(var(--k)*24px);background:#DADADA;border:calc(var(--k)*1px) solid #505050;
      box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #fff,inset calc(var(--k)*-1px) calc(var(--k)*-1px) 0 #989898;}
    html.be .be-w #xptitle,html.be .be-w #mxtitle{height:calc(var(--k)*24px)!important;flex:0 0 calc(var(--k)*24px)!important;box-sizing:content-box!important;padding:0!important;gap:0!important;
      margin:0 calc(var(--k)*-4px) calc(var(--k)*4px)!important;background:none!important;border:none!important;border-radius:0!important;box-shadow:none!important;align-items:stretch!important;}
    html.be.be-xp .be-w #xptitle,html.be.be-mac .be-w #mxtitle{display:flex!important;}
    html.be .be-w #mxtitle::before,html.be .be-w #mxtitle::after,html.be .be-w #xptitle::before,html.be .be-w #xptitle::after{content:none!important;}
    html.be .be-l,html.be .be-r{display:flex;align-items:center;box-sizing:border-box;height:calc(var(--k)*24px);border:calc(var(--k)*1px) solid #505050;border-bottom:none;}
    html.be .be-l{flex:0 1 auto;min-width:0;gap:calc(var(--k)*6px);padding:0 calc(var(--k)*18px) 0 calc(var(--k)*6px);background:#FFCB00;
      box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #FFEC9C,inset calc(var(--k)*-1px) 0 0 #C89A00;min-width:min(calc(var(--k)*120px),60%);}
    html.be .be-r{flex:0 0 auto;margin-left:auto;gap:calc(var(--k)*5px);padding:0 calc(var(--k)*7px);background:#DADADA;
      box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #fff,inset calc(var(--k)*-1px) 0 0 #B8B8B8;}
    html.be .be-l{margin-right:calc(var(--k)*8px);} html.be .be-r:empty{display:none;}
    html.be body.inactive .be-l,html.be body.rm-blur .be-l,html.be .inactive .be-l{background:#E8E8E8;box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #fff,inset calc(var(--k)*-1px) 0 0 #B8B8B8;}
    html.be body.max #xptitle .be-l{margin-right:0;} html.be body.max #xptitle{background:linear-gradient(#505050 1px,#DADADA 1px)!important;}
    html.be .be-l .xp-cap,html.be .be-l .xp-caption,html.be .be-l .mx-cap,html.be .be-l .mx-caption{position:static!important;transform:none!important;flex:0 1 auto!important;width:auto!important;margin:0!important;padding:0!important;
      display:block!important;text-align:left!important;color:#000!important;opacity:1!important;text-shadow:none!important;font:bold calc(var(--k)*12.5px)/calc(var(--k)*23px) Helvetica,Arial,sans-serif!important;letter-spacing:0!important;
      white-space:nowrap;overflow:hidden;text-overflow:ellipsis;visibility:visible!important;}
    html.be body.inactive .be-l .xp-cap,html.be body.rm-blur .be-l [class*=cap],html.be .inactive .be-l [class*=cap]{color:#4A4A4A!important;}
    html.be .mx-proxy,html.be .xp-ico,html.be .xp-sysicon,html.be .mx-toolbar,html.be #mxpill{display:none!important;} html.be .memind{background:#DADADA!important;}
    html.be .be-r .xp-btns{display:contents!important;}

    /* The buttons: 15 squares on XP's gray group with their signs, and in the tab on OS X, where the pointer brings the signs. */
    html.be #xpmin,html.be #xpmax,html.be #xpclose,html.be #xphelp,html.be .mx-gel,html.be .mx-btn{all:unset;display:block!important;flex:0 0 auto!important;min-width:0!important;margin:0!important;box-sizing:border-box;position:relative;cursor:default;
      width:calc(var(--k)*15px)!important;height:calc(var(--k)*15px)!important;border:calc(var(--k)*1px) solid #505050!important;border-radius:0!important;opacity:1!important;
      background:#DADADA no-repeat center/100% 100%!important;box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #fff,inset calc(var(--k)*-1px) calc(var(--k)*-1px) 0 #989898!important;}
    html.be #xpmin::before,html.be #xpmin::after,html.be #xpmax::before,html.be #xpmax::after,html.be #xpclose::before,html.be #xpclose::after,html.be .mx-gel::before,html.be .mx-gel::after,html.be .mx-btn::before,html.be .mx-btn::after{content:none!important;}
    html.be #xphelp{text-align:center;font:bold calc(var(--k)*11px)/calc(var(--k)*13px) Helvetica!important;color:#000!important;}
    html.be .mx-gel,html.be .mx-btn{background-color:#FFCB00!important;box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #FFEC9C,inset calc(var(--k)*-1px) calc(var(--k)*-1px) 0 #C89A00!important;}
    html.be body.rm-blur .mx-gel,html.be body.rm-blur .mx-btn{background-color:#E8E8E8!important;box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #fff,inset calc(var(--k)*-1px) calc(var(--k)*-1px) 0 #B8B8B8!important;}
    html.be .mx-glyph{display:none!important;}
    html.be .mx-lights{display:flex!important;flex:0 0 auto!important;width:auto!important;gap:calc(var(--k)*5px)!important;margin:0 calc(var(--k)*4px) 0 calc(var(--k)*-2px)!important;position:static!important;}
    html.be .mx-gel:not([id]),html.be .mx-btn:not([id]),html.be #scaler #mxmin,html.be.be-calc #xpmax{display:none!important;}   /* this window has no such button */
    html.be #xpclose,html.be #mxclose.is-hover,html.be #mxclose.is-press,html.be .mx-lights:hover #mxclose{background-image:\(close)!important;}
    html.be #xpmin,html.be #mxmin.is-hover,html.be #mxmin.is-press,html.be .mx-lights:hover #mxmin{background-image:\(minimize)!important;}
    html.be #xpmax,html.be #mxzoom.is-hover,html.be #mxzoom.is-press,html.be .mx-lights:hover #mxzoom{background-image:\(maximize)!important;}
    html.be .be-l .is-press,html.be .be-r .is-press,html.be .be-r span:active:not(.xp-btns){filter:none!important;background-color:#C4C4C4!important;box-shadow:inset calc(var(--k)*1px) calc(var(--k)*1px) 0 #989898,inset calc(var(--k)*-1px) calc(var(--k)*-1px) 0 #fff!important;}
    html.be .be-l .is-press{background-color:#E0AE00!important;}

    /* What the pages share: gray faces, square raised keys, white wells, the dark selection. */
    html.be .body{background:none!important;border:none!important;border-radius:0!important;box-shadow:none!important;margin:0!important;}
    html.be body button{box-sizing:border-box;border:1px solid #505050!important;border-radius:0!important;color:#000!important;background:#DADADA!important;text-shadow:none!important;
      box-shadow:inset 1px 1px 0 #fff,inset -1px -1px 0 #989898!important;filter:none!important;}
    html.be body button:active:not(:disabled),html.be body button.on{background:#C4C4C4!important;box-shadow:inset 1px 1px 0 #989898,inset -1px -1px 0 #fff!important;}
    html.be body button.def,html.be body #accept{outline:1px solid #505050;outline-offset:1px;} html.be body button:focus-visible{outline:2px solid #316FA0;outline-offset:1px;}
    html.be body button:disabled{color:#808080!important;}
    html.be body input:not([type=checkbox]),html.be body select{border:1px solid #505050!important;border-radius:0!important;background:#fff!important;color:#000!important;box-shadow:inset 1px 1px 0 #B8B8B8!important;outline:none;}
    html.be body input:focus-visible,html.be body select:focus-visible{outline:2px solid #316FA0!important;outline-offset:-1px;}
    html.be ::-webkit-scrollbar{width:15px!important;height:15px!important;} html.be ::-webkit-scrollbar-track{background:#B8B8B8!important;border:1px solid #808080!important;}
    html.be ::-webkit-scrollbar-thumb,html.be ::-webkit-scrollbar-thumb:hover{border:1px solid #505050!important;border-radius:0!important;background:#DADADA!important;box-shadow:inset 1px 1px 0 #fff,inset -1px -1px 0 #989898!important;}
    html.be ::-webkit-scrollbar-button,html.be ::-webkit-scrollbar-corner{background:#DADADA!important;border:none!important;border-radius:0!important;} html.be ::-webkit-scrollbar-button{display:none!important;}

    /* Menus */
    html.be .menubar,html.be .w98-menubar{background:none!important;border:none!important;box-shadow:none!important;font:14px Helvetica,Arial,sans-serif!important;height:24px!important;flex:0 0 24px!important;align-items:center!important;color:#000!important;padding:0 6px!important;}
    html.be .menubar .m,html.be .menubar>span,html.be .w98-m{height:22px!important;line-height:22px!important;padding:0 7px!important;box-sizing:border-box;border:none!important;box-shadow:none!important;}
    html.be .menubar u,html.be .w98-menubar u,html.be .addr u,html.be .btns u,html.be .open u{text-decoration:none;}
    html.be .menubar .m.open,html.be .menubar>span.open,html.be .menubar>span:hover,html.be .w98-m.open,html.be .w98-m:hover{background:#656565!important;color:#fff!important;}
    html.be .menu,html.be .w98-drop,html.be #ctx{background:#DADADA!important;color:#000!important;border:1px solid #505050!important;border-radius:0!important;padding:3px!important;font:14px Helvetica,Arial,sans-serif!important;
      box-shadow:inset 1px 1px 0 #fff,inset -1px -1px 0 #989898!important;}
    html.be .mi,html.be .w98-mi,html.be .menu>div:not(.sep):not(.msep){height:24px!important;line-height:24px!important;padding-top:0!important;padding-bottom:0!important;box-sizing:border-box;}
    html.be .mi:hover:not(.dis),html.be .w98-mi:hover:not(.w98-dis),html.be .menu>div:hover:not(.dis):not(.sep):not(.msep){background:#656565!important;color:#fff!important;}
    html.be .mi.dis,html.be .w98-dis,html.be .menu>div.dis{color:#808080!important;text-shadow:none!important;}

    /* Clock, Calculator, Notepad, CPU Monitor */
    html.be.be-clock .body{padding:8px!important;}
    html.be.be-calc .body{padding:8px!important;} html.be .disp{background:#fff!important;color:#000!important;border:1px solid #505050!important;border-radius:0!important;box-shadow:inset 1px 1px 0 #B8B8B8!important;font:18px Helvetica,Arial,sans-serif!important;}
    html.be .k.dig{background:#fff!important;} html.be .k{color:#000!important;font-weight:400!important;font-size:12px!important;}
    html.be .np-toolbar,html.be .np-status{background:#DADADA!important;border:none!important;color:#000!important;} html.be .np-status{display:flex!important;font:12px Helvetica,Arial,sans-serif!important;padding:4px 6px 0!important;}
    html.be #npedit{margin:0!important;padding:0!important;border:1px solid #505050!important;box-shadow:none!important;background:#fff!important;}
    html.be #scaler .body{padding:20px!important;} html.be .led-well{background:#fff!important;background-image:none!important;border:2px solid #505050!important;border-radius:0!important;box-shadow:none!important;}
    html.be .led{border-radius:0!important;box-shadow:none!important;background-image:none!important;} html.be .led.off{background:#E8E8E8!important;}
    html.be .led.sys{background:#316FA0!important;} html.be .led.user{background:#FFCB00!important;box-shadow:inset 0 0 0 2px #C89A00!important;}
    html.be .legend i.s{background:#316FA0!important;border-radius:0!important;} html.be .legend i.u{background:#FFCB00!important;border-radius:0!important;}

    /* The folder and TV pages */
    html.be .be-menubar{background:none!important;border:none!important;box-shadow:none!important;margin:0!important;color:#000!important;font:14px Helvetica,Arial,sans-serif!important;}
    html.be .be-mid{margin:0!important;background:#fff!important;border:1px solid #505050!important;box-sizing:border-box;} html.be .be-content{background:#fff!important;box-shadow:none!important;}
    html.be .be-status{background:none!important;border:none!important;box-shadow:none!important;margin:0!important;color:#000!important;font:13px Helvetica,Arial,sans-serif!important;}
    html.be .vsb,html.be .hsb,html.be .sb-trough{background:#B8B8B8!important;border-color:#808080!important;}
    html.be .sb-thumb,html.be .sb-btn{background:#DADADA!important;border:1px solid #505050!important;border-radius:0!important;box-shadow:inset 1px 1px 0 #fff,inset -1px -1px 0 #989898!important;color:#000!important;}
    html.be .be-item .lbl{font-family:Helvetica,Arial,sans-serif!important;} html.be .be-grid .be-item.sel .lbl,html.be .be-grid.list .be-item.sel{background:#656565!important;color:#fff!important;}

    /* Explorer */
    html.be .frame{background:none!important;margin:0!important;} html.be #toolbar,html.be .addr{background:none!important;border:none!important;border-top:1px solid #989898!important;box-shadow:inset 0 1px 0 #fff!important;font:13px Helvetica,Arial,sans-serif;}
    html.be .addr{height:32px;gap:10px!important;padding:0 6px!important;} html.be .addr span{font-weight:700;} html.be .addr input{height:24px;box-sizing:border-box;font-size:13px!important;padding:0 8px!important;}
    html.be .tbtn{border:1px solid transparent!important;border-radius:0!important;font-size:13px;} html.be .tbtn:hover:not(.dis){background:#E8E8E8!important;border-color:#808080!important;} html.be .sep{background:#989898!important;} html.be #toolbar svg,html.be #toolbar img{filter:grayscale(1);}
    html.be .main{border:1px solid #505050!important;background:#fff!important;} html.be .side{background:#DADADA!important;border:1px solid #505050;border-right:none;box-shadow:inset 1px 1px 0 #fff;font-size:12px;}
    html.be .xpbox{border-radius:0!important;border:1px solid #989898;} html.be .xpbox h3{background:#C4C4C4!important;color:#000!important;font:bold 12px Helvetica,Arial,sans-serif!important;}
    html.be .xpbox div{background:#E8E8E8!important;} html.be .xpbox a{color:#000!important;} html.be .xpbox a:hover{color:#000!important;}
    html.be .status{background:none!important;border:none!important;box-shadow:none!important;color:#000!important;height:24px!important;font:13px Helvetica,Arial,sans-serif!important;} html.be .status span{border:none!important;}
    html.be .it.selected .nm{background:#656565!important;color:#fff!important;} html.be .it.selected img,html.be .it.selected svg{filter:brightness(.72)!important;}
    html.be #list.icons{display:grid;grid-template-columns:repeat(auto-fill,minmax(118px,1fr));gap:18px 0;padding:22px 6px;justify-items:center;}
    html.be .icons .it{width:114px!important;padding:0!important;} html.be .icons .it img,html.be .icons .it svg{width:48px!important;height:48px!important;}
    html.be .icons .it .nm{font-size:13px;line-height:16px;margin-top:5px;padding:0 4px;max-width:114px;box-sizing:border-box;}
    html.be #list .grp{grid-column:1/-1;justify-self:stretch;color:#000;font:bold 13px Helvetica,Arial,sans-serif;margin:0;} html.be #list .grp i{background:#989898;} html.be .dhead span{background:#DADADA!important;box-shadow:inset 1px 1px 0 #fff,inset -1px -1px 0 #989898!important;}
    html.be .footer{background:none!important;border:none!important;} html.be #mbox{background:#DADADA!important;border:1px solid #505050!important;border-radius:0!important;box-shadow:inset 1px 1px 0 #fff,inset -1px -1px 0 #989898!important;}
    html.be #mbox .xp-title,html.be #mbox .w98-title{border-radius:0!important;background:#FFCB00!important;color:#000!important;}

    /* Task Manager */
    html.be .inner{background:none!important;margin:0!important;} html.be .page{background:none!important;border:1px solid #808080!important;box-shadow:inset 1px 1px 0 #fff!important;border-radius:0!important;}
    html.be .tabs .tab{background:#C4C4C4!important;border:1px solid #808080!important;border-bottom:none!important;border-radius:0!important;box-shadow:inset 1px 1px 0 #fff!important;color:#000!important;} html.be .tabs .tab.on{background:#DADADA!important;}
    html.be .tabs .tab::before,html.be .tabs .tab::after{content:none!important;}
    html.be .grp{border-color:#989898!important;border-radius:0!important;} html.be .page .grp>b{background:#DADADA!important;color:#000!important;}
    html.be .lv{border:1px solid #505050!important;} html.be .lv th{background:#DADADA!important;box-shadow:inset 1px 1px 0 #fff,inset -1px -1px 0 #989898!important;} html.be .lv tr.sel td,html.be .lv tr.on td{background:#656565!important;color:#fff!important;}
    """
}
