// The first category is the one in the picture; the other three and the tools' own windows are
// drawn after what the program could do. All of it runs on the simulated PC alone.

function svg(tag, props, ...kids) {
  const e = document.createElementNS($("svg").namespaceURI, tag);
  for (const [k, v] of Object.entries(props)) e.setAttribute(k, v);
  e.append(...kids.flat(Infinity));
  return e;
}
const under = t => { const i = t.indexOf("&"); return i < 0 ? [t] : [t.slice(0, i), svg("tspan", { "text-decoration": "underline" }, t[i + 1]), t.slice(i + 2)]; };
const lines = t => el("div", { style: "white-space:pre-line" }, t);
const well = (node, height) => el("div", { className: "sunken" }, el("div", { className: "scroll", style: `height:${height}px` }, node));

const CATS = [
  { id: "c-fix", name: "&Find and Fix Problems", at: [["&Find and Fix", "Problems"], 89.45], tools: ["windoctor", "crashguard", "diskdoctor", "unerase", "compare"] },
  { id: "c-speed", name: "&Improve Performance", at: [["&Improve", "Performance"], 153.45], tools: ["space", "speeddisk", "optimize"] },
  { id: "c-care", name: "&Preventative Maintenance", at: [["&Preventative", "Maintenance"], 218.45], tools: ["sysdoctor", "rescue", "image"] },
  { id: "c-info", name: "&Troubleshoot", at: [["&Troubleshoot"], 282.45], tools: ["sysinfo", "tracker", "regedit"] },
];
const TOOLS = {
  windoctor: ["Norton &WinDoctor", "Check your system for problems", "WinDoctor looks through the registry, shortcuts and programs of Windows and repairs what does not fit together.", winDoctor],
  crashguard: ["Norton Crash&Guard", "Monitor and recover from crashes", "CrashGuard stands between a crashing program and Windows, so that you can save your work.", crashGuard],
  diskdoctor: ["Norton &Disk Doctor", "Diagnose and repair problems with your disk", "Disk Doctor tests the partition table, the folders and the surface of a disk and repairs what it finds.", diskDoctor],
  unerase: ["&UnErase Wizard", "Recover your erased files", "The UnErase Wizard brings back files that were deleted and emptied from the Recycle Bin.", unErase],
  compare: ["Norton File &Compare", "Compare different versions of your files", "File Compare shows two versions of a file side by side and marks what differs.", compare],
  space: ["&Space Wizard", "Find files you no longer need", "The Space Wizard finds temporary, duplicate and rarely used files and deletes them.", space],
  speeddisk: ["Speed &Disk", "Put the files on your disk in order", "Speed Disk moves the pieces of a file together, so that the disk reads them in one go.", speedDisk],
  optimize: ["&Optimization Wizard", "Make Windows run faster", "The Optimization Wizard sets the size of the swap file and packs the registry.", optimize],
  sysdoctor: ["Norton S&ystem Doctor", "Watch your system while you work", "The System Doctor shows with its sensors how Windows, memory and disks are doing.", sysDoctor],
  rescue: ["&Rescue Disk", "Keep a copy of your settings on diskettes", "Rescue writes start-up files, CMOS data and partition tables to diskettes.", rescue],
  image: ["Norton I&mage", "Take a snapshot of your disk's index", "Image saves the boot record, the file allocation table and the main folder of a drive.", image],
  sysinfo: ["System &Information", "See what is in your computer", "System Information lists the hardware and the memory of this PC.", sysInfo],
  tracker: ["Registry Trac&ker", "See what changed in the registry", "The Registry Tracker takes snapshots of the registry and of start-up files and shows what changed.", tracker],
  regedit: ["Registry &Editor", "Change the registry by hand", "The Registry Editor opens the keys and values of the registry.", () => tell("regedit")],
};
let cat = 0, last = "windoctor";

function hot(name, act, rect, ...kids) {
  const [x, y, width, height] = rect;
  const g = svg("g", { class: "hot", role: "button", tabindex: 0, "aria-label": name }, svg("rect", { class: "hit", x, y, width, height, fill: "transparent" }), kids);
  g.onclick = act;
  g.onkeydown = e => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); act(); } };
  return g;
}
const use = (id, at) => svg("use", { href: "#" + id, transform: at });
const text = (x, y, cls, t, more = {}) => svg("text", { x, y, class: cls, ...more }, under(t));
function paint(focus) {
  const now = CATS[cat];
  $("#stage").replaceChildren(
    text(469, 59, "", now.name, { "font-size": 15.5, "font-weight": "bold", fill: "#ffff60", "text-anchor": "middle" }),
    ...CATS.map((c, i) => {
      const [words, y] = c.at, fill = i === cat ? "#ffff60" : "#a4d4f4", pic = svg("g", i === cat ? { filter: "url(#glow)" } : {}, use(c.id, `translate(26.45 ${y}) scale(1.15)`));
      const g = hot(plain(c.name), () => { cat = i; last = c.tools[0]; paint("cat"); }, [14, y - 8, 160, 54], pic, words.map((w, j) => text(75, y + 15.55 + 16 * j, "cat", w, { fill })));
      g.setAttribute("aria-pressed", i === cat);
      return g;
    }),
    ...now.tools.flatMap((id, i) => {
      const [name, what, help, act] = TOOLS[id], y = 86 + 50 * i;
      const row = hot(`${plain(name)}: ${what}`, () => { last = id; paint("tool"); act(); }, [196, y - 6, 342, 46], use(id, `translate(203 ${y})`), text(249, y + 14, "tool", name), text(249, y + 29, "desc", what));
      row.classList.add("tool-row"); row.classList.toggle("last", id === last);
      return [row, hot(`About ${plain(name)}`, () => message(plain(name), help, "?"), [544, y + 2, 28, 30], use("book", `translate(548 ${y + 6})`))];
    }));
  if (focus) (focus === "cat" ? $("#stage").querySelectorAll("[aria-pressed]")[cat] : $("#stage .last")).focus();
}

// MARK: Find and Fix
let mended = false;
async function winDoctor() {
  if (!await progress("Norton WinDoctor", ["ActiveX/COM sections", "Application paths", "Device drivers", "Fonts", "Help files", "Program shortcuts", "Shared DLLs", "Software location", "Windows startup"].map(s => `Analyzing: ${s}...`), 350)) return;
  const found = mended ? [] : [["Missing program shortcuts", "\"Age of Empires Readme\" points to D:\\README.TXT, which is not there."], ["Invalid application paths", "The path of SETUP32.EXE leads to a folder that is gone."], ["Invalid shared DLLs", "C:\\WINDOWS\\SYSTEM\\OLDGLIDE.DLL is listed but missing."], ["Windows startup", "A start-up entry of an uninstalled joystick driver is left over."]];
  if (!found.length) return message("Norton WinDoctor", "WinDoctor found no problems on this PC.");
  const node = el("div", {}), about = el("div", { style: "height:28px" });
  const l = list(node, { keep: true, rows: () => found, draw: f => [el("b", { style: "color:#c00000" }, "●"), el("span", {}, f[0])], pick: f => about.textContent = f ? f[1] : "" });
  l.show(); l.choose(0);
  if (await dialog("Norton WinDoctor", [el("div", {}, `${found.length} problems were found.`), well(node, 90), about], ["&Repair All", "Cancel"], { width: 380 }) && await progress("Norton WinDoctor", found.map(f => `Repairing: ${f[0]}...`), 500)) {
    mended = true; message("Norton WinDoctor", `${found.length} of ${found.length} problems were repaired.`);
  }
}
const guard = { on: true, freeze: true };
async function crashGuard() {
  const was = { ...guard };
  const ok = await dialog("Norton CrashGuard", [group("Protection", false, check("Guard against crashes", guard.on, v => guard.on = v), check("Check for programs that no longer answer", guard.freeze, v => guard.freeze = v)),
    group("Stopped crashes", false, el("pre", {}, "12/04/99 23:41  QUAKE2.EXE    Anti-Freeze\n12/06/99 01:12  EXPLORER.EXE  Crash\n12/09/99 22:05  NETSCAPE.EXE  Crash"))], ["OK", "Cancel"], { width: 340 });
  if (!ok) Object.assign(guard, was);
}
async function diskDoctor() {
  let fix = true;
  const l = drives("C:");
  if (!await dialog("Norton Disk Doctor", [el("div", {}, "Select the drives to diagnose:"), l.node, check("Automatically fix errors", fix, v => fix = v)], ["&Diagnose", "Cancel"], { width: 320 })) return;
  if (l.list.row[0] === "A:") return message("Norton Disk Doctor", "Drive A: is not ready.\nInsert a diskette and try again.", "!");
  if (await progress("Diagnosing Drive " + l.list.row[0], ["Partition Table", "Boot Record", "File Structure", "Directory Structure", "Cross-linked files", "Free space", "Surface Test: 25%", "Surface Test: 50%", "Surface Test: 75%", "Surface Test: 100%"], 450))
    message("Norton Disk Doctor", `Drive ${l.list.row[0]}\n\nPartition Table: OK\nBoot Record: OK\nFile Structure: ${fix ? "1 error, fixed" : "1 error, not fixed"}\nDirectory Structure: OK\nSurface Test: OK`);
}
const DRIVES = [["A:", "3½ Floppy"], ["C:", `Hard disk, ${diskGB}, ${PC.fs}`]];
function drives(first) {
  const node = el("div", {}), l = list(node, { keep: true, rows: () => DRIVES, draw: d => [el("span", { style: "width:26px" }, d[0]), el("span", {}, d[1])] });
  l.show(); l.choose(DRIVES.findIndex(d => d[0] === first));
  return { list: l, node: well(node, 54) };
}
const erased = [["Savegame Episode 3.sav", "C:\\Games\\Quake\\ID1", "Good"], ["Clan page.htm", "C:\\My Documents", "Good"], ["LAN mix.m3u", "C:\\MP3", "Good"], ["autoexec.cfg", "C:\\Games\\Quake2\\baseq2", "Average"], ["Letter (old).doc", "C:\\My Documents", "Poor"]];
async function unErase() {
  if (!await progress("UnErase Wizard", ["Searching drive C: for erased files..."], 1500)) return;
  for (;;) {
    if (!erased.length) return message("UnErase Wizard", "There are no more erased files to recover.");
    const node = el("div", {}), l = list(node, { keep: true, rows: () => erased, draw: f => [el("span", { style: "width:150px" }, f[0]), el("span", { style: "width:158px" }, f[1]), el("span", {}, f[2])], open: () => $(".dlg .first").click() });
    l.show(); l.choose(0);
    if (!await dialog("UnErase Wizard", [el("div", {}, "Select the file to recover. The last column is its condition."), well(node, 108)], ["&Recover", "Cancel"], { width: 410 })) return;
    const f = l.row;
    erased.splice(erased.indexOf(f), 1);
    await message("UnErase Wizard", f[2] === "Poor" ? `${f[0]} was partly overwritten. The first 4 KB could be recovered.` : `${f[0]} was recovered to ${f[1]}.`, f[2] === "Poor" ? "!" : "i");
  }
}
function compare() {
  const a = ["bind w +forward", "bind s +back", "bind a +moveleft", "bind d +moveright", "sensitivity 5", "r_mode 4", "gl_driver 3dfxgl", "cl_maxfps 60", "name Player", "rate 2500"], b = [...a];
  b[4] = "sensitivity 8"; b[5] = "r_mode 6"; b[7] = "cl_maxfps 90"; b[9] = "rate 3800";
  const pane = (name, t) => el("div", { className: "grow" }, el("div", { style: "padding-bottom:3px" }, name), el("div", { className: "sunken" }, el("pre", { className: "scroll", style: "height:150px" }, t.map((x, i) => el("div", { className: a[i] !== b[i] ? "new" : "" }, x)))));
  dialog("Norton File Compare", [el("div", { className: "row", style: "gap:6px" }, pane("config.bak", a), pane("config.cfg", b)), el("div", {}, "4 of 10 lines differ.")], ["Close"], { width: 430 });
}

// MARK: Performance
const junk = [["C:\\WINDOWS\\TEMP\\*.TMP", 38], ["C:\\Downloads\\dx7aeng.exe", 6], ["C:\\WINDOWS\\Temporary Internet Files", 24], ["C:\\Games\\Quake2\\demo copy.zip", 39]];
async function space() {
  if (!await progress("Space Wizard", ["Looking for temporary files...", "Looking for duplicate files...", "Looking for rarely used files..."], 600)) return;
  if (!junk.length) return message("Space Wizard", "There are no files left that could be deleted.");
  const on = new Set(junk), sum = el("div"), add = () => sum.textContent = `${[...on].reduce((n, j) => n + j[1], 0)} MB will be freed.`;
  add();
  if (!await dialog("Space Wizard", [el("div", {}, "Select the files to delete:"), group("Files", false, junk.map(j => check(`${j[0]}  (${j[1]} MB)`, true, v => { v ? on.add(j) : on.delete(j); add(); }))), sum], ["&Finish", "Cancel"], { width: 350, check: () => on.size > 0 })) return;
  const n = [...on].reduce((n, j) => n + j[1], 0);
  for (const j of on) junk.splice(junk.indexOf(j), 1);
  message("Space Wizard", `${n} MB were freed on drive C:.`);
}
let blocks = null;
async function speedDisk() {
  const N = 44 * 14;
  blocks ||= Array.from({ length: N }, (_, i) => { const r = Math.imul(i + 7, 2654435761) >>> 24; return i < 30 ? "a" : i === 260 || i === 411 ? "u" : r < 70 ? "f" : r < 150 ? "b" : r < 165 ? "a" : ""; });
  const map = el("div", { id: "map", role: "img", "aria-label": "Map of drive C:" }, blocks.map(b => el("i", { className: b }))), say = el("div", { "aria-live": "polite" }, blocks.includes("f") ? "Drive C: is 88% unfragmented." : "Drive C: is 100% unfragmented."), run = el("button", { className: "btn raised first" }, "Start");
  const key = [["a", "Applications"], ["b", "Documents"], ["f", "Fragmented"], ["", "Free"], ["u", "Unmovable"]].map(([c, t]) => el("span", { className: "row", style: "gap:4px;align-items:center" }, el("span", { id: "map", style: "grid-template-columns:9px" }, el("i", { className: c })), t));
  const d = dialog("Speed Disk - C:", [say, el("div", { className: "sunken", style: "width:443px" }, map), el("div", { className: "row", style: "gap:12px" }, key), el("div", { className: "row", style: "justify-content:center" }, run)], [], { width: 471 });
  let going = false, open = true; d.then(() => open = false);
  run.onclick = async () => {
    if (going) { going = false; return; }
    if (!blocks.includes("f")) return message("Speed Disk", "Drive C: is already in order.");
    going = true; run.textContent = "Stop";
    const show = i => map.children[i].className = blocks[i];
    for (let to = 0; to < N && open && going; to++) {
      if (blocks[to] === "u" || blocks[to] === "a") continue;
      let from = blocks.findIndex((b, i) => i >= to && b === "a"); if (from < 0) from = blocks.findIndex((b, i) => i >= to && (b === "b" || b === "f"));
      if (from < 0) break;
      const what = blocks[from] === "f" ? "b" : blocks[from];
      if (from === to) blocks[to] = what; else { blocks[from] = blocks[to]; blocks[to] = what; show(from); }
      map.children[to].className = "w"; say.textContent = `Optimizing... ${Math.round(to / N * 160) > 99 ? 99 : Math.round(to / N * 160)}%`;
      await wait(16); show(to);
    }
    going = false; run.textContent = "Start";
    say.textContent = blocks.includes("f") ? "Stopped." : "Drive C: is 100% unfragmented.";
  };
  run.focus();
}
async function optimize() {
  let swap = true, reg = true;
  if (!await dialog("Optimization Wizard", [lines("This wizard makes Windows start and run faster. Choose what to optimize:"), check("Swap file: fixed size of 384 MB on drive C:", swap, v => swap = v), check("Registry: rebuild and pack", reg, v => reg = v)], ["&Finish", "Cancel"], { width: 330, check: () => swap || reg })) return;
  if (await progress("Optimization Wizard", [swap && "Setting the swap file...", reg && "Rebuilding the registry...", reg && "Packing SYSTEM.DAT and USER.DAT..."].filter(Boolean), 800)) message("Optimization Wizard", "The changes take effect when this PC starts again." + (reg ? "\nThe registry shrank from 5,812 KB to 4,960 KB." : ""));
}

// MARK: Maintenance
function sysDoctor() {
  const G = [["CPU Usage", 12, 25, "%"], ["Physical Memory", 61, 6, "%"], ["Virtual Memory", 78, 4, "%"], ["Disk Space C:", 68, 0, "%"], ["User Resources", 81, 3, "%"], ["GDI Resources", 84, 2, "%"], ["Disk Integrity", 100, 0, " OK"], ["Open Files", 74, 9, ""]];
  const show = G.map(([name]) => { const v = el("div", { style: "color:#50ff80;font-weight:bold;padding-top:4px" }), bar = el("div", { style: "height:10px;margin:8px 6px 0;background:#50ff80" }); return { node: el("div", { className: "gauge" }, el("div", { className: "sunken" }, v, bar), el("div", {}, name)), v, bar }; });
  let t = 0; const draw = () => { G.forEach(([, base, swing, unit], i) => { const n = Math.round(Math.max(0, Math.min(100, base + swing * Math.sin(t * (.7 + i * .13) + i)))); show[i].v.textContent = unit === " OK" ? "OK" : n + unit; show[i].bar.style.width = n * .74 + "px"; }); t++; };
  draw(); const clock = setInterval(draw, 900);
  dialog("Norton System Doctor", el("div", { style: "display:grid;grid-template-columns:repeat(4,92px);gap:8px" }, show.map(s => s.node)), ["Close"]).then(() => clearInterval(clock));
}
async function rescue() {
  if (!await dialog("Rescue Disk", [lines("Rescue needs two formatted 1.44 MB diskettes. Label them \"Rescue 1\" and \"Rescue 2\"."), field("Drive:", combo("A: 3½ Floppy", ["A: 3½ Floppy"], () => {}))], ["&Create", "Cancel"], { width: 330 })) return;
  for (const n of [1, 2]) {
    if (!await message("Rescue Disk", `Insert the diskette "Rescue ${n}" in drive A: and click OK.`, "i", ["OK", "Cancel"])) return;
    if (!await progress("Rescue Disk", n === 1 ? ["Copying system files...", "Saving CMOS information...", "Saving partition tables..."] : ["Copying Norton Disk Doctor...", "Copying UnErase..."], 800)) return;
  }
  message("Rescue Disk", "The rescue set is complete. Keep the diskettes in a safe place.");
}
async function image() {
  let copy = true; const l = drives("C:");
  if (!await dialog("Norton Image", [el("div", {}, "Select the drive:"), l.node, check("Create Image Backup file", copy, v => copy = v)], ["&Image", "Cancel"], { width: 320 })) return;
  if (l.list.row[0] === "A:") return message("Norton Image", "Drive A: is not ready.", "!");
  if (await progress("Norton Image", ["Saving the boot record...", "Saving the file allocation table...", "Saving the main folder..."], 600)) message("Norton Image", "IMAGE.DAT was saved on drive C:.");
}

// MARK: Troubleshoot
function sysInfo() {
  const P = {
    System: [["Operating system", "Windows 98 SE, 4.10.2222 A"], ["Main processor", `${brief(PC.cpu)}, ${PC.speed} MHz`], ["Main board", `${PC.board}, ${brief(PC.chipset)}`], ["Memory", PC.modules * PC.moduleSize + " MB SDRAM"], ["Keyboard", "101/102 keys"], ["CD-ROM", PC.burner + " (D:)"]],
    Display: [["Video card", `${PC.display}, ${PC.displayBus}, ${PC.displayMemory}`], ["Resolution", "1024 x 768, 16 bit"], ...SLOTS.map((n, i) => [i ? "Second board" : "3D accelerator", `${PC.accelerator}, ${PC.acceleratorMemory} MB`]), ...(SLOTS.length > 1 ? [["Scan-Line Interleave", "Enabled"]] : [])],
    Multimedia: [["Sound card", PC.sound], ["Joystick", "Gameport"], ["DirectX", "7.0"]],
    Drive: [["Drive C:", `${PC.disk}, ${PC.fs}`], ["Total space", diskGB], ["Drive D:", PC.burner], ["Drive A:", PC.floppy]],
    Internet: [["Connection", "Offline"], ["Network card", "None"]],
  };
  const box = el("div", { className: "col", style: "height:200px" }), draw = n => box.replaceChildren(tabs(Object.keys(P), n, draw), el("div", { className: "page", role: "tabpanel" }, el("div", { style: "display:grid;grid-template-columns:130px 1fr;gap:6px" }, P[n].flat().map(t => el("span", {}, t)))));
  draw("System");
  dialog("System Information", box, ["Close"], { width: 390 });
}
const shots = [["12/01/99 20:14", "Quake II 3.20 installed", 14], ["12/04/99 18:32", `${SLOTS.length ? PC.accelerator : PC.display} drivers installed`, 37], ["12/08/99 21:07", "Nero - Burning Rom installed", 22]];
async function tracker() {
  for (;;) {
    const node = el("div", {}), l = list(node, { keep: true, rows: () => shots, draw: s => [el("span", { style: "width:100px" }, s[0]), el("span", { style: "width:190px" }, s[1]), el("span", {}, s[2] + " keys")] });
    l.show(); l.choose(shots.length - 1);
    if (!await dialog("Registry Tracker", [el("div", {}, "Snapshots of the registry:"), well(node, 108)], ["&Take Snapshot", "Close"], { width: 390, check: v => v === "Close" || true }).then(v => v === "Take Snapshot")) return;
    if (!await progress("Registry Tracker", ["Reading HKEY_LOCAL_MACHINE...", "Reading HKEY_USERS...", "Comparing..."], 500)) return;
    const d = new Date(), two = n => String(n).padStart(2, "0");
    shots.push([`${two(d.getMonth() + 1)}/${two(d.getDate())}/99 ${two(d.getHours())}:${two(d.getMinutes())}`, "Snapshot by hand", 0]);
  }
}

// MARK: The three at the bottom
let start = "Find and Fix Problems";
const FOOT = [["LiveUpdate", 188, 118, async () => { if (await dialog("LiveUpdate", [el("div", {}, "How do you want to connect to the LiveUpdate server?"), combo("Internet", ["Internet", "Modem"], () => {})], ["&Next", "Cancel"], { width: 320 }) && await progress("LiveUpdate", ["Connecting to the LiveUpdate server..."], 2000)) message("LiveUpdate", "LiveUpdate could not connect to the server.\nThis PC is offline.", "!"); }],
  ["Options", 328, 102, async () => { let pick = start; if (await dialog("Norton Utilities Options", group("Show first when the Integrator opens", false, radios("start", CATS.map(c => plain(c.name)), start, v => pick = v)), ["OK", "Cancel"], { width: 300 })) { start = pick; try { localStorage.setItem("gaming-pc-norton", start); } catch {} } }],
  ["Help", 446, 90, () => message(NAME, "Norton Utilities 3.0 for Windows\n\nChoose a group on the left, then a tool. The books on the right tell what each tool does.\n\nAll of it belongs to a simulated PC; nothing of your Mac is examined or changed.", "?")]];
const foot = $("#foot"), pics = [...foot.children];
foot.replaceChildren(...FOOT.map(([name, x, w, act], i) => hot(name, act, [x, 355, w, 37], pics.slice(i * 2, i * 2 + 2))));
try { start = localStorage.getItem("gaming-pc-norton") || start; } catch {}
cat = Math.max(0, CATS.findIndex(c => plain(c.name) === start)); last = CATS[cat].tools[0];
addEventListener("keydown", e => {   // the arrow keys go through the buttons
  if ($(".veil") || pops.length) return;
  const by = { ArrowDown: 1, ArrowUp: -1 }[e.key], all = [...document.querySelectorAll(".hot")], i = all.indexOf(document.activeElement);
  if (by) { e.preventDefault(); all[(i + by + all.length) % all.length].focus(); }
});
paint();
