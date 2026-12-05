import Foundation

/// BeOS R5: the widgets' yellow tab drawn like the real windows' tab (`TitleBarOverlayController
/// .drawBeOS`): square, flat #FFCB00 with its bevels, close box at 5, title 7 past it, zoom box
/// with its inner box at the right, grey once the widget is not key (`rm-blur`). The sizes go
/// with each widget's own close box, so the CPU Monitor, drawn larger and scaled down, matches.
enum BeOSWidgetChrome {
    static let css = """
    .tab,.be-tab{background:#FFCB00!important;border:1px solid #505050!important;border-bottom:none!important;
      border-radius:0!important;box-shadow:inset 1px 1px 0 #FFEC9C,inset -1px 0 0 #C89A00!important;box-sizing:border-box;
      gap:calc(var(--bk,1)*7px)!important;padding:0 calc(var(--bk,1)*59px) 0 calc(var(--bk,1)*5px)!important;
      min-width:calc(var(--bk,1)*120px);max-width:100%;}
    .tab b,.be-title{color:#000!important;font-family:Helvetica,Arial,sans-serif!important;font-weight:700!important;
      overflow:hidden;text-overflow:ellipsis;min-width:0;}
    .closebox,.be-close,.tab::after,.be-tab::after,.tab::before,.be-tab::before{border:1px solid #505050!important;
      border-radius:0!important;box-sizing:border-box;background:linear-gradient(135deg,#FFEC9C,#FFCB00)!important;
      box-shadow:none!important;}
    .closebox,.be-close{flex:0 0 auto;}
    .be-zoom{display:none!important;}
    .tab::after,.be-tab::after{content:"";position:absolute;right:calc(var(--bk,1)*5px);top:50%;
      width:var(--bz,13px);height:var(--bz,13px);margin-top:calc(var(--bz,13px)/-2);}
    .tab::before,.be-tab::before{content:"";position:absolute;z-index:1;
      right:calc(var(--bk,1)*5px + var(--bz,13px) - var(--bk,1)*8px);top:50%;
      width:calc(var(--bk,1)*6px);height:calc(var(--bk,1)*6px);margin-top:calc(var(--bz,13px)/-2 + var(--bk,1)*2px);}
    body.rm-blur .tab,body.rm-blur .be-tab{background:#E8E8E8!important;box-shadow:inset 1px 1px 0 #FFFFFF,inset -1px 0 0 #B8B8B8!important;}
    body.rm-blur .closebox,body.rm-blur .be-close,body.rm-blur .tab::after,body.rm-blur .be-tab::after,
    body.rm-blur .tab::before,body.rm-blur .be-tab::before{background:linear-gradient(135deg,#FFFFFF,#E8E8E8)!important;}
    """

    /// The tab's scale comes from its close box: 13 px on most widgets, larger where the page is scaled down.
    static let js = "(function(){var e=document.getElementById('w98scheme'); if(e) e.remove(); var st=document.createElement('style'); st.id='w98scheme'; st.textContent=`\(css)`; document.head.appendChild(st); document.querySelectorAll('.tab,.be-tab').forEach(function(t){var c=t.querySelector('.closebox,.be-close'); if(!c) return; var bz=c.offsetWidth||13; t.style.setProperty('--bz',bz+'px'); t.style.setProperty('--bk',bz/13);});})();"
}
