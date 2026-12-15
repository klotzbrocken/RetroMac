import Foundation

/// The Stream Deck's page (Lastenheft 69, sections 11 and 13): the prototype Stream-Deck-Themes.html
/// with its 23 designs and the neutral one, fed by the Mac instead of simulated. German like the TV
/// page. `/*DESIGNS*/` takes StreamDeck.designs when served.
extension StreamDeck {
    static let page: String = {
        let list = designs.map { ["id": $0.id, "key": $0.key, "name": $0.name, "fam": $0.id.hasPrefix("com.retromac.apple") ? "mac" : "win"] }
        let json = (try? JSONSerialization.data(withJSONObject: list)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return template.replacingOccurrences(of: "/*DESIGNS*/[]", with: json)
    }()

    // MS Sans Serif by lou, https://fontstruct.com/fontstructions/show/1384746 · CC BY-SA 3.0 (Resources/Widgets/GamingTools/fonts).
    private static let template = #"""
<!doctype html><html lang=de><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name=apple-mobile-web-app-capable content=yes><meta name=mobile-web-app-capable content=yes><title>RetroMac Stream Deck</title>
<style>
@font-face{font-family:MS;src:url(deck/font.ttf)}
*{box-sizing:border-box}body{--face:#c0c0c0;--blue:#000080;--out:inset 2px 2px white,inset -2px -2px #111,inset 4px 4px #dfdfdf,inset -4px -4px #808080;--in:inset 2px 2px #808080,inset -2px -2px white,inset 4px 4px #111,inset -4px -4px #dfdfdf;--l:#808080;--hi:white;--r:0px;--text:black;margin:0;background:#008080;font:16.5px MS,Arial,sans-serif;min-height:100svh;display:grid;place-items:center;padding:14px;color:var(--text)}
body.light{font:16px -apple-system,BlinkMacSystemFont,Arial,sans-serif;--face:#f6f7fa;--blue:#2255a7;--out:0 1px 2px #101b3520,inset 0 0 0 1px #23345720;--in:inset 0 0 0 2px #3061b9;--r:13px;--l:#d4d9e3;--hi:transparent;--text:#1f2940;background:#dfe6ef}
main{width:min(1100px,100%);min-width:0;background:var(--face);padding:6px;box-shadow:var(--out);border-radius:var(--r)}
button,select,input{font:inherit;color:inherit;background:var(--face);border:0;box-shadow:var(--out);border-radius:var(--r);padding:6px 14px;min-height:44px;cursor:pointer;touch-action:manipulation}
.light button,.light select{background:white;font-weight:550}
button:disabled{opacity:.55;cursor:default}button:active:not(:disabled),button[aria-pressed=true]{box-shadow:var(--in);background:repeating-conic-gradient(#ddd 0 25%,#eee 0 50%) 0 0/3px 3px}
.light button[aria-pressed=true]{background:#e0edff;color:#143f87}button:focus-visible,select:focus-visible{outline:2px dotted var(--blue);outline-offset:-6px}
img{image-rendering:pixelated;display:block;width:24px}header,nav,.row,footer,.bar,button{display:flex;align-items:center;gap:9px}button{justify-content:center}
header{padding:5px 8px;background:var(--blue);color:white;font-size:18px;font-weight:bold;border-radius:var(--r)}.light header{padding:10px 14px}
header small{font-weight:400;font-size:14px;margin-left:auto}
nav{border-bottom:1px solid var(--l);box-shadow:0 1px var(--hi);gap:2px;padding:3px 5px}
nav button,footer button{background:none!important;box-shadow:none;min-height:40px;padding:4px 11px}nav button:hover,footer button:hover{background:var(--blue)!important;color:white}
#link{margin-left:auto;display:flex;align-items:center;gap:8px;font-size:15px;padding-right:8px}
i{display:inline-block;background:#666;width:11px;height:11px;border:1px solid #444;box-shadow:1px 1px white,inset 1px 1px #222}
.on i{background:#19e451}.light i{border-radius:50%;box-shadow:none;border:0}.light .on i{background:#099361}
#body{padding:12px 16px 10px;display:grid;grid-template-columns:3fr 2fr;gap:14px}
fieldset{border:1px solid var(--l);box-shadow:1px 1px var(--hi),inset 1px 1px var(--hi);border-radius:var(--r);padding:12px;margin:0;min-width:0}legend{padding:0 7px}
.light legend{font-weight:600;color:#4c5770;font-size:14px}
.span{grid-column:1/-1}
.bar{display:grid;grid-template-columns:auto 1fr auto auto auto auto;gap:10px}
.time{display:flex;align-items:center;gap:12px;padding-left:5px}.time img{width:32px}.clock{font:bold 30px/1.15 "Courier New",monospace;font-variant-numeric:tabular-nums;letter-spacing:-1px}
#date{color:#333;font-size:15px}#timeleft{box-shadow:var(--in);background:#101711;color:#a0ff98;padding:6px 14px;border-radius:var(--r);text-shadow:0 0 7px #89ff9a55;min-width:128px}
#go{min-width:100px}#timerLabel{margin-left:auto}
.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}.grid.tools{grid-template-columns:repeat(2,1fr)}.grid.themes{grid-template-columns:repeat(4,1fr)}
.key{position:relative;min-width:0;flex-direction:column;min-height:clamp(105px,17vh,166px);padding:12px 5px;gap:9px;font-size:19px}
.key img{width:56px;height:56px;object-fit:contain}.key .state{position:absolute;top:11px;right:12px;font-size:13px;display:flex;align-items:center;gap:6px}
.key[aria-pressed=true]:after{content:'';position:absolute;inset:7px;border:1px dotted #222}.light .key:after{display:none}
#themes button{min-height:78px;gap:12px;padding:6px;position:relative}
#themes img{width:44px;image-rendering:auto}.tools .key img{width:48px;height:48px}.tools .key{font-size:17px}
#msg{padding:8px 12px;box-shadow:inset 1px 1px var(--l),inset -1px -1px var(--hi);border-radius:var(--r);line-height:1.35}
footer{margin:0 16px;justify-content:space-between;font-size:14px;color:#373c48}footer button{text-decoration:underline}
dialog{background:var(--face);border:none;box-shadow:var(--out);padding:6px;width:min(460px,96%);border-radius:var(--r);color:inherit}dialog::backdrop{background:#00122c55}#fields{padding:10px 16px;line-height:1.4}#fields label{margin:6px 0;display:flex;align-items:center;gap:10px}select{flex:1;min-width:0;background:white;box-shadow:var(--in)}.row{justify-content:flex-end;padding:9px 16px;flex-wrap:wrap}#ok{min-width:100px}body.fold #body,body.fold footer{display:none}
@media(max-width:900px){#body{gap:10px;padding:10px}.bar{gap:7px}.key{font-size:16px}.tools .key{font-size:15px}.key img{width:48px;height:48px}fieldset{padding:9px}#themes button{font-size:15px}.tools .key img{width:38px;height:38px}#date{display:none}.bar{grid-template-columns:1fr auto auto auto auto}}
@media(max-width:720px){body{padding:4px;display:block;font-size:15px}main{padding:4px}header{font-size:16px}header small{font-size:12px}nav{flex-wrap:wrap;padding:0}nav button{padding:2px 8px;min-height:44px}#link{font-size:13px;padding:0}#host{display:none}#body{grid-template-columns:1fr;padding:7px;gap:8px}.grid{gap:6px}fieldset{padding:7px}.key,.tools .key{font-size:15px;min-height:89px;gap:5px;padding:8px 4px}.key img{width:40px;height:40px}.tools .key,.grid.themes button{flex-direction:row;min-height:61px;font-size:14px}.tools .key img,#themes img{width:30px;height:30px}.tools .key img{width:26px;height:26px}.key .state{position:static;font-size:0;gap:0}.state i{width:9px;height:9px}.grid.themes{grid-template-columns:1fr 1fr}#themes button{min-height:58px;font-size:14px;gap:6px}.clock{font-size:21px}.time{padding:0;gap:5px}.time img{width:20px}#timeleft{min-width:0;padding:6px}#timerLabel{display:none}.bar{grid-template-columns:1fr auto auto auto;gap:5px}.bar button{padding:4px 9px}#go{min-width:66px}#msg{font-size:14px}footer{margin:0 6px;font-size:12px;gap:4px}footer button{padding:4px;min-height:44px}.light .key{font-size:13px}}
@media(max-width:400px){.time img{display:none}.tools .key{font-size:13px;gap:4px}header small{display:none}#link{font-size:12px}.light nav button{padding:2px 6px;font-size:13px}.light #themes button{font-size:12px}}
#themes button{flex-direction:row;padding:8px;gap:9px;font-size:16.5px}
.light #apps img{image-rendering:auto}
@media(max-width:900px){#themes button{flex-direction:column;font-size:14px}}
@media(max-width:720px){#themes button{flex-direction:row;font-size:14px}.tools .key{padding:6px}}
@media(max-width:400px){#themes button{font-size:13px;gap:4px}}
body{padding:max(4px,env(safe-area-inset-top)) max(4px,env(safe-area-inset-right)) max(4px,env(safe-area-inset-bottom)) max(4px,env(safe-area-inset-left));min-height:100dvh}
nav button,footer button{min-height:44px}
dialog{max-height:90dvh;overflow:auto}
dialog .row{position:sticky;bottom:0;background:var(--face)}
@media(orientation:portrait){
body{display:grid;place-items:center}
#body{grid-template-columns:minmax(0,1fr)}
.grid.themes{grid-template-columns:repeat(2,minmax(0,1fr))}
#themes button,.tools .key{flex-direction:row}
.tools .key .state{position:static}
#apps .key{min-height:clamp(74px,calc(18dvh - 54px),168px)}
.tools .key,#themes button{min-height:clamp(52px,calc(10dvh - 22px),110px)}
}
@media(orientation:portrait) and (min-width:721px){
main{max-width:960px}
#date{display:block;font-size:14px}.bar{grid-template-columns:auto 1fr auto auto auto auto}
#themes button,.tools .key,.key{font-size:19px}
.key img{width:60px;height:60px}.tools .key img,#themes img{width:44px;height:44px}
}
@media(orientation:portrait) and (max-height:770px){
#body{gap:4px;padding:4px}fieldset{padding:5px}.key img{width:32px;height:32px}
#msg{padding:5px}.tools .key,#themes button{padding:4px}
}
@media(orientation:landscape) and (min-height:601px){
#body{grid-template-columns:3fr 2fr;gap:10px}.grid.themes{grid-template-columns:repeat(4,1fr)}
.key{min-height:clamp(96px,calc(27dvh - 76px),182px)}
#themes button{min-height:clamp(68px,10dvh,112px)}
}
@media(orientation:landscape) and (max-height:600px){
body,body.light{font-size:14px;display:grid}
main{display:grid;grid-template-columns:1fr auto;padding:4px;max-width:1024px}
main>header,.light main>header{font-size:15px;padding:3px 9px;gap:6px}
header small{font-size:13px}#host,#date,#timerLabel{display:none}
nav{padding:0;flex-wrap:nowrap;border:none;box-shadow:none}
nav button{padding:4px 10px}#link{padding:0 7px;font-size:13px}
#body,footer{grid-column:1/-1}
#body{grid-template-columns:55fr 45fr;gap:4px 7px;padding:4px 5px}
.bar{grid-template-columns:1fr auto auto auto;gap:5px}
.time{gap:8px}.time img{width:26px}.clock{font-size:23px}
#timeleft,#go{min-width:82px;padding:4px 10px}
fieldset{padding:4px 5px 5px}legend{font-size:13px}
.grid{gap:5px}.grid.themes{grid-template-columns:repeat(4,minmax(0,1fr))}
.key,.tools .key,#themes button,.light .key{min-height:clamp(48px,calc((100dvh - 218px)/3),114px);padding:4px;gap:5px;font-size:14px;flex-direction:row}
.key img,.tools .key img,#themes img{width:clamp(23px,7.7dvh,40px);height:auto}
.key .state{position:static;font-size:0;gap:0}.state i{width:9px;height:9px}
#msg{font-size:13px;padding:4px 7px}
footer{font-size:12px;margin:0 6px}
}
@media(orientation:landscape) and (max-height:600px) and (max-width:760px){
#current{display:none}nav button{padding:4px 6px}
#body{grid-template-columns:1.1fr 1fr;gap:3px;padding:3px}
.grid{gap:3px}.key,.tools .key,#themes button,.light .key{font-size:12px;gap:3px}
.tools .key img,#themes img,.key img{width:22px}
}
@media(max-width:360px){
#themes button,.tools .key,.light .key{font-size:12px;gap:3px}
#themes img,.tools .key img{width:20px}.bar button{padding:4px 7px}
}
@media(orientation:landscape) and (max-height:600px){
main{position:relative}
#msg{min-height:44px;display:flex;align-items:center}
footer{position:absolute;bottom:8px;right:4px}footer span{display:none}
}
@media(orientation:landscape) and (max-width:640px){
main>header,.light main>header{font-size:13px;padding:2px}
main>header img{display:none}nav button,#link{font-size:12px}
}
@media(orientation:landscape) and (max-height:600px){
.key,.tools .key,#themes button,.light .key{min-height:clamp(44px,calc((100dvh - 234px)/3),114px)}
}
@media(orientation:portrait) and (max-height:705px){
#apps .key{min-height:69px}.tools .key,#themes button{min-height:45px}
.light main>header{padding:4px 8px}
}
body{background:var(--bg) center/cover;--metal:linear-gradient(#ededed,#bcbcbc)}
body.tile{background-size:auto}
main{box-shadow:var(--out),0 9px 20px #0005}
@media(min-width:980px) and (min-height:720px) and (orientation:landscape){main{width:min(1096px,94%)}}
@media(min-width:720px) and (min-height:980px) and (orientation:portrait){main{width:94%}}
#choices{display:grid;grid-template-columns:repeat(2,1fr);gap:6px}
#choices button{padding:5px;font-size:14px;justify-content:start}
#choices img,header img{image-rendering:auto}
#choices h3{grid-column:1/-1;margin:5px}
header small{white-space:nowrap}
.Windows30,.Windows31{--face:#c4c4c4;--blue:#000095;--out:inset 0 0 0 1px black,1px 2px #111,inset 3px 3px white,inset -3px -3px gray}
:is(.Windows30,.Windows31) main{border:3px double #181818}
:is(.Windows30,.Windows31) .key{border-radius:4px}
.Windows30 .key{background-color:white}
.Windows98 header,.WindowsMe header,.Windows2000 header{background:linear-gradient(90deg,#000080,#1084d0)}
.Windows2000{--face:#d4d0c8}.Windows2000 header{background:linear-gradient(90deg,#0a246a,#a6caf0)}
.WindowsMe{--face:#d7d6ca}.WindowsNT4-Workstation header{background:#000076}
.GamingPC1999 header{background:linear-gradient(90deg,#451000,#9c3403)}
:is(.WindowsXP,.WindowsLonghorn4051,.WindowsVista,.Windows7,.mac){font-family:Tahoma,Arial,sans-serif}
:is(.WindowsXP,.WindowsLonghorn4051){--face:#ece9d8;--out:inset 0 0 0 1px #30476b,inset 0 0 0 3px #fff9,0 2px 2px #0003;--r:5px;--blue:#0054ea}
:is(.WindowsXP,.WindowsLonghorn4051,.WindowsVista,.Windows7,.mac) img{image-rendering:auto}
:is(.WindowsXP,.WindowsLonghorn4051) main{border:3px solid var(--blue);border-radius:10px 10px 2px 2px;padding:0}
:is(.WindowsXP,.WindowsLonghorn4051) header{background:linear-gradient(#5297ff,#0a69f0 16%,#0057ee 65%,#0640b5);text-shadow:1px 1px #002574}
:is(.WindowsXP,.WindowsLonghorn4051,.Windows7,.WindowsVista,.mac) button:not(nav button,footer button){background:linear-gradient(white,#faf9f4 70%,#e0ddca)}
:is(.WindowsXP,.WindowsLonghorn4051,.Windows7,.WindowsVista,.mac) button[aria-pressed=true]{background:linear-gradient(#9dcbff,#e6f5ff);box-shadow:inset 0 0 0 2px #236fb6,inset 0 2px 6px #2e75bc88}
:is(.WindowsXP,.WindowsLonghorn4051) legend{color:#003399}
.WindowsLonghorn4051{--blue:#293747;--face:#e8ebef}
.WindowsLonghorn4051 header{background:linear-gradient(#798599,#465361 44%,#303a47 45%,#424c59)}
:is(.Windows7,.WindowsVista){--r:5px;--face:#f3f6fa;--out:inset 0 0 0 1px #8696a2,inset 0 0 0 2px white,0 1px 3px #0002;--blue:#1e5275}
:is(.Windows7,.WindowsVista) main{border-radius:10px;background:linear-gradient(125deg,#e4f5ff80,#90cfff57 24%,#fff6 25%,#fff1 47%,#c8eaff99 55%),#7cb5e649;backdrop-filter:blur(15px)}
.WindowsVista main{background:linear-gradient(135deg,#506274b5,#18212e99 40%,#09131aaa 41%,#21374a9c)}
:is(.Windows7,.WindowsVista) header{background:transparent;color:black;text-shadow:0 0 5px white,0 0 9px white,0 0 13px white}
.WindowsVista header,.WindowsVista footer{color:white;text-shadow:0 1px 3px #000}
.Windows7 footer{background:#e4f3ffbb;margin:0;padding:0 8px}
:is(.Windows7,.WindowsVista) #body{background:var(--face)}
:is(.Windows7,.WindowsVista) nav{background:linear-gradient(#fcfdff,#d5e6f6);border-radius:3px 3px 0 0}
:is(.Windows7,.WindowsVista) .key:not([aria-pressed=true]){background:linear-gradient(#fff,#f8fbfe 48%,#e4eef8 49%,#ebf4fc)}
.mac{font-family:"Lucida Grande",Arial,sans-serif;--face:#ddd;--blue:#245498;--r:5px;--out:inset 0 0 0 1px #737373,inset 0 2px white,0 1px 1px #fff8}
.mac header{color:#171717;background:var(--metal);text-shadow:0 1px #fff8;position:relative}
.mac header:before{content:'';width:13px;height:13px;border-radius:50%;margin-right:41px;background:radial-gradient(circle at 45% 25%,white,#ef5749 35%,#be1b16);box-shadow:19px 0 #f7b52e,38px 0 #65bd3b,inset 0 0 1px #000}
.mac header img{display:none}
.mac button:not(nav button,footer button,[aria-pressed=true]){background:linear-gradient(#fff,#e1e1e1)}
.mac:not(.platinum,.early) .key[aria-pressed=true]{background:linear-gradient(#77a7e1,#dbedff 46%,#89c2fc 49%,#b6e6ff);border-radius:8px}
.mac:not(.platinum,.early) .key:after{display:none}
.mac.platinum,.mac.early{--face:#ddd;--r:0;--out:inset 1px 1px #fff,inset -1px -1px #555,0 0 0 1px #191919}
.mac:is(.platinum,.early) header{background:repeating-linear-gradient(#ddd 0 2px,#fff 2px 3px,#888 3px 4px);text-shadow:0 0 3px #fff,0 0 4px white}
.mac:is(.platinum,.early) header:before{background:var(--metal);box-shadow:0 0 0 1px #333,inset 1px 1px gray,inset -1px -1px white;border-radius:0;margin-right:0}
.mac:is(.platinum,.early) header b,.mac:is(.platinum,.early) header small{background:var(--face);padding:1px 5px}
.mac.platinum .key:not([aria-pressed=true]){background:#d5d5d5}
.mac.early{--face:white;--out:inset 0 0 0 2px black;--l:black;--blue:black}
.mac.early main{filter:grayscale(1) contrast(1.3)}
.mac.early button:not(nav button,footer button){border-radius:8px;background:white}
.mac.early .key[aria-pressed=true]{background:#111;color:#fff}
.mac.early header{background:repeating-linear-gradient(black 0 1px,white 1px 3px)}
.MacOS7-Authentic{--face:#f4f4f4}
.MacOS7-Authentic main{filter:grayscale(.25)}
.RhapsodyDR2 .key:not([aria-pressed=true]){background:#eee}
.MacOS9-Classic{--face:#ccc}
.MacOSX-Cheetah main{background:repeating-linear-gradient(white 0 2px,#ececec 2px 4px)}
.MacOSX-Cheetah button:not(nav button,footer button),.MacOSX-Tiger button:not(nav button,footer button){border-radius:13px;background:linear-gradient(#eee,#fff 47%,#dadada 50%,white)}
.MacOSX-Tiger main{background:repeating-linear-gradient(#ffffff12 0 1px,#00000006 1px 3px),linear-gradient(100deg,#b9b9b9,#ddd,#b7b7b7)}
.MacOSX-SnowLeopard{--face:#e9e9e9;--metal:linear-gradient(#dedede,#aaa)}
.MacOSX-Aqua{--face:#efefef;--metal:linear-gradient(#eee,#bcbcbc)}
.MacOSX-Mavericks{--face:#f6f6f6;--metal:linear-gradient(#f1f1f1,#cfcfcf)}
@media(max-width:720px),(max-height:600px){.mac header:before{display:none}.mac header b{font-size:13px}.key .state{font-size:0;gap:0}.tools .key{font-size:13px}}
@media(max-height:600px){.mac header:after{color:#333!important;border-color:#888!important}}
.mac.MacOS7-Authentic{--face:#f7f7f7}
.mac.MacOS7-Authentic .key:not([aria-pressed=true]){background:#fafafa}
.mac.early button.key[aria-pressed=true]{background:#161616;color:white}
.mac.early button.key[aria-pressed=true] img{filter:invert(1)}
.mac:not(.platinum,.early) #msg{box-shadow:inset 0 1px #0002;background:#fff4}
.mac:not(.platinum,.early) fieldset{box-shadow:none;border-color:#0003}
.mac:not(.platinum,.early) .key{border-radius:9px}
.mac.platinum .key[aria-pressed=true]{background:#aaaaca;box-shadow:inset 1px 1px 2px #222,0 0 0 1px #181818}
@media(max-width:400px){#choices button{font-size:12px;padding:4px;gap:4px}}
#grant{display:flex;align-items:center;gap:12px;flex-wrap:wrap;padding:8px 12px;box-shadow:inset 1px 1px var(--l),inset -1px -1px var(--hi);border-radius:var(--r)}
#grant[hidden]{display:none}#code{font:bold 26px "Courier New",monospace;letter-spacing:3px}#ask{margin-left:auto}
.key.missing{opacity:.6}.key:disabled{opacity:.5}
#gate{position:fixed;inset:0;display:grid;place-items:center;text-align:center;padding:24px;white-space:pre-line;background:#000c;color:#fff;font:18px -apple-system,sans-serif;z-index:9}#gate[hidden]{display:none}
#choices button.cur{outline:2px solid var(--blue)}
</style>
<main><header><span id=badge></span><b>RetroMac Stream Deck</b><small id=current></small></header>
<nav><button id=edit>Belegung</button><button id=skin>Ansicht</button><button id=tv>TV</button><div id=link><i></i><span id=host></span><span id=connected>Verbinde…</span></div></nav>
<div id=body>
<div class="span bar"><div class=time><span data-s=clock></span><time id=now class=clock></time></div><span id=date></span><span id=timerLabel>Timer</span><button id=timeleft class=clock aria-label="Timerdauer wählen">25:00</button><button id=go>Start</button><button id=reset>Reset</button></div>
<div class=span id=grant hidden><span id=gtext></span><b id=code></b><button id=ask>Freigabe anfragen</button></div>
<fieldset><legend>Programme</legend><div class=grid id=apps></div></fieldset>
<fieldset><legend>RetroMac</legend><div class="grid tools"><button class=key id=shader><span data-s=computer></span>Shader<span class=state></span></button><button class=key id=wall><span data-s=screensaver></span>Live Wallpaper<span class=state></span></button><button class=key id=rescue><span data-s=menu-sysguard></span>Rescue Desktop</button><button class=key id=crash><span data-s=defrag></span>Crash …</button></div></fieldset>
<fieldset class=span><legend>Themes</legend><div class="grid themes" id=themes></div></fieldset>
<div class=span id=msg role=status>Verbinde mit dem Mac…</div></div></main>
<dialog id=dialog><header id=title></header><form id=form><div id=fields></div><div class=row><button type=button id=cancel>Abbrechen</button><button id=ok>OK</button></div></form></dialog>
<div id=gate hidden></div>
<script>
const designs=/*DESIGNS*/[],tiles=['Windows30','MacOS6-Classic','MacOS7-Authentic','MacOS8-Copland','RhapsodyDR2'],platinum=['MacOS7-Authentic','MacOS8-Copland','RhapsodyDR2','MacOS9-Authentic','MacOS9-Classic'];
const $=s=>document.getElementById(s);
// The invitation sits in the fragment, which never reaches a server log; it leaves the history at once.
const inv=new URLSearchParams(location.hash.slice(1)).get('i');if(location.hash)history.replaceState(null,'',location.pathname);
let s=JSON.parse(sessionStorage.getItem('tv')||'null'),st=null,lastOK=0,sending=false,style=localStorage.getItem('deckStyle')||'auto',design='';
let secs=1500,duration=1500,deadline=0,task;
const q=p=>'r/'+s.id+'/'+p+(p.includes('?')?'&':'?')+'k='+s.key,post=p=>fetch(q(p),{method:'POST'});
const icon=(k,n,d)=>{const i=document.createElement('img');i.alt='';i.src=q('deck/icon?d='+encodeURIComponent(d||design)+'&k='+k+'&n='+encodeURIComponent(n));i.onerror=()=>i.style.visibility='hidden';return i};
function gate(t){$('gate').textContent=t;$('gate').hidden=!t}
function msg(t){$('msg').textContent=t}
function modal(title,text,ok,fn){$('title').textContent=title;$('fields').textContent=text;$('ok').textContent=ok;$('cancel').hidden=!fn;task=fn;$('dialog').showModal();if(fn)$('cancel').focus()}
$('form').onsubmit=e=>{e.preventDefault();if(task&&task()===false)return;$('dialog').close()};$('cancel').onclick=()=>$('dialog').close();
const job=()=>Date.now().toString(36)+Math.random().toString(36).slice(2,10);
const online=()=>st&&Date.now()-lastOK<5000;
const granted=()=>online()&&st.mode=='deck'&&st.grant=='granted'&&!st.busy;
async function start(){
 if(!s){if(!inv)return gate('Am Mac „TV & Stream Deck …“ öffnen, „Gerät verbinden“ wählen und den QR-Code scannen.');
  const r=await fetch('pair?i='+inv+(navigator.maxTouchPoints>1?'&touch=1':''),{method:'POST'});
  if(!r.ok)return gate('Diese Einladung ist abgelaufen oder schon benutzt.\nAm Mac neu einladen und scannen.');
  const p=await r.json();gate('Verbinde '+p.name+'…');
  for(;;){const w=await fetch('pair/wait?r='+p.request+'&p='+p.poll);if(!w.ok)return gate('Der Mac hat die Verbindung abgelehnt.');const j=await w.json();if(!j.pending){s=j;break}}
  sessionStorage.setItem('tv',JSON.stringify(s));gate('')}
 await post('mode?m=deck');poll();setInterval(poll,1000)}
async function poll(){
 if(!s)return;const c=new AbortController(),t=setTimeout(()=>c.abort(),4000);
 try{const r=await fetch(q('deck/state'),{signal:c.signal});
  if(r.status==403){sessionStorage.removeItem('tv');s=null;return gate('Die Verbindung wurde am Mac beendet.\nFür eine neue am Mac „Gerät verbinden“ wählen.')}
  const j=await r.json();if(j.mode=='tv')return location.replace('./');
  const first=!st;st=j;lastOK=Date.now();if(first)msg('Bereit. Wähle eine App oder ein Theme.')}catch(e){}finally{clearTimeout(t)}
 render()}
function paint(){
 const want=style=='auto'?(st?st.design:'neutral'):style;if(want==design)return;design=want;
 const d=designs.find(x=>x.key==design);
 document.body.className=d?d.fam+' '+d.key+(tiles.includes(d.key)?' tile':'')+(d.key=='MacOS6-Classic'?' early':platinum.includes(d.key)?' platinum':''):'light';
 document.body.style.setProperty('--bg',d?'url('+q('deck/icon?d='+d.key+'&k=wall&n=-')+')':'none');
 $('badge').replaceChildren(...(d?[icon('badge',d.id)]:[]));
 document.querySelectorAll('[data-s]').forEach(e=>e.replaceChildren(icon('symbol',e.dataset.s)));
 built=''}
let built='';
function key(id,name,img,fn){const b=document.createElement('button');b.id=id;b.className='key';b.append(img,document.createTextNode(name));b.onclick=fn;return b}
function build(){
 const sig=design+JSON.stringify(st.apps)+JSON.stringify(st.themes);if(sig==built)return;built=sig;
 $('apps').replaceChildren(...st.apps.map((a,i)=>{const b=key('a'+i,a.name,icon('app',a.b),()=>send('app',i));b.classList.toggle('missing',a.missing);if(a.missing)b.title='Fehlt am Mac';return b}));
 $('themes').replaceChildren(...st.themes.map((t,i)=>{const b=key('t'+i,t.name,icon('badge',t.id),()=>send('theme',i));b.classList.toggle('missing',t.missing);return b}))}
function pressed(e,v){e.setAttribute('aria-pressed',String(!!v))}
function render(){
 paint();const on=online();
 $('link').classList.toggle('on',on);$('connected').textContent=!st?'Verbinde…':on?'Verbunden':Date.now()-lastOK<10000?'Verbindung prüfen…':'Offline';
 $('host').textContent=st?st.mac+' · ':'';$('current').textContent=st?(on?st.themeName:'Offline'):'';
 if(!st)return;build();
 const g=$('grant'),ok=granted();g.hidden=st.grant=='granted'||!on;
 $('code').textContent=st.grant=='pending'?st.code.replace(/(\d{3})(\d{3})/,'$1 $2'):'';
 $('gtext').textContent=st.grant=='pending'?'Warte auf Freigabe am Mac. Dieselbe Zahl muss dort stehen:':st.grant=='denied'?'Der Mac hat die Steuerung abgelehnt.':'Die Steuerung des Macs ist noch nicht freigegeben.';
 $('ask').hidden=st.grant=='pending';
 document.querySelectorAll('.key').forEach(e=>e.disabled=!ok||sending);
 $('rescue').disabled=!(on&&st.grant=='granted')||sending;
 const mine=st.crash&&st.crashOurs;$('crash').disabled=!(on&&st.grant=='granted'&&(st.crashOK||mine))||sending;
 $('crash').title=st.crashOK?'':'Crash ist am Mac nicht freigegeben';$('crash').lastChild.textContent=mine?'Crash beenden':'Crash …';
 st.apps.forEach((a,i)=>pressed($('a'+i),on&&st.front==a.b));st.themes.forEach((t,i)=>pressed($('t'+i),on&&st.theme==t.id));
 ['shader','wall'].forEach((id,i)=>{const lit=on&&st.effect==i+1,e=$(id),x=e.querySelector('.state');pressed(e,lit);x.className='state'+(lit?' on':'');x.innerHTML='<i></i>'+(on?(lit?'Ein':'Aus'):'?')})}
async function send(a,n,s1){
 if(!granted()&&a!='rescue'&&a!='crashend')return;sending=true;render();
 try{const r=await post('deck/do?a='+a+'&n='+(n??-1)+'&s='+(s1?1:0)+'&v='+st.v+'&j='+job());msg(r.ok?(await r.json()).message:'Der Mac hat den Befehl abgelehnt.')}
 catch(e){msg('Keine Verbindung. Der Befehl wurde nicht gesendet.')}
 sending=false;poll()}
$('shader').onclick=()=>send('shader',-1,st.effect!=1);$('wall').onclick=()=>send('wall',-1,st.effect!=2);
$('rescue').onclick=()=>send('rescue');
$('crash').onclick=()=>{if(st.crash&&st.crashOurs)return send('crashend');
 modal('Crash simulieren?',st.mac+' · '+st.themeName+'\nDie Simulation läuft am Mac. Escape am Mac oder „Crash beenden“ hält sie an. Keine App wird beendet.','Simulieren',()=>{send('crash')})};
$('ask').onclick=async()=>{try{await post('deck/ask')}catch(e){}poll()};
$('tv').onclick=async()=>{try{await post('mode?m=tv')}catch(e){}location.replace('./')};
$('edit').onclick=()=>{if(!st)return;modal('Belegung','Die Tasten legst du am Mac fest: TV & Stream Deck › Tastenbelegung. Eine neue Belegung braucht dort eine neue Freigabe.\n\nProgramme: '+st.apps.map(a=>a.name+(a.missing?' (fehlt)':'')).join(', ')+'\nThemes: '+st.themes.map(t=>t.name+(t.missing?' (fehlt)':'')).join(', ')+'\n\nFreigabe: '+(st.grant=='granted'?'Apps, Themes, Effekte und Rescue'+(st.crashOK?', Crash':'; Crash gesperrt'):'keine'),'Schließen')};
$('skin').onclick=()=>{
 modal('Ansicht · Design des Decks','','Schließen');const c=document.createElement('div');c.id='choices';$('fields').append(c);
 const pick=(v,label,img)=>{const b=document.createElement('button');b.type='button';if(img)b.append(img);b.append(label);b.classList.toggle('cur',style==v);
  b.onclick=()=>{style=v;localStorage.setItem('deckStyle',v);design='';render();$('dialog').close();msg('Ansicht: '+label+' · Mac-Theme unverändert.')};c.append(b)};
 pick('auto','Wie mein Mac');pick('neutral','Neutral');
 designs.forEach((d,i)=>{if(i==0||d.fam=='mac'&&designs[i-1].fam!='mac'){const h=document.createElement('h3');h.textContent=d.fam=='mac'?'Apple':'Microsoft';c.append(h)}pick(d.key,d.name,icon('badge',d.id,d.key))})};
function select(name,choices,index,id){const l=document.createElement('label');l.textContent=name;const x=document.createElement('select');x.id=id;choices.forEach((v,i)=>x.add(new Option(v,i,false,i===index)));l.append(x);$('fields').append(l)}
function tick(){const now=new Date();$('now').textContent=now.toLocaleTimeString('de-DE',{hour:'2-digit',minute:'2-digit'});$('date').textContent=now.toLocaleDateString('de-DE',{weekday:'long',day:'numeric',month:'long'});
 if(deadline){secs=Math.max(0,Math.ceil((deadline-Date.now())/1000));if(!secs){deadline=0;msg('Timer abgelaufen.')}}
 $('timeleft').textContent=[Math.floor(secs/60),secs%60].map(v=>String(v).padStart(2,'0')).join(':');$('go').textContent=deadline?'Pause':secs&&secs<duration?'Weiter':'Start'}
$('timeleft').onclick=()=>{const a=[1,5,10,15,20,25,30,45,60,90];modal('Timer einstellen','Übernehmen setzt die laufende Zeit zurück.','Übernehmen',()=>{deadline=0;duration=secs=60*a[+$('minutes').value];tick()});select('Dauer',a.map(n=>n+(n===1?' Minute':' Minuten')),a.indexOf(duration/60),'minutes')};
$('go').onclick=()=>{tick();deadline=deadline?0:Date.now()+(secs||duration)*1000;tick()};$('reset').onclick=()=>{deadline=0;secs=duration;tick()};
document.addEventListener('visibilitychange',()=>{tick();if(!document.hidden)poll()});
tick();setInterval(tick,500);setInterval(render,1000);start();
</script></html>

"""#
}
