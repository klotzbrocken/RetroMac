// MARK: The simulated PC's files; a folder is an object, a file its size in KB.
const tracks = n => Object.fromEntries(Array.from({ length: n }, (_, i) => [`Track ${String(i + 1).padStart(2, "0")}.wav`, 31000 + (i * 7919) % 17000]));
const C = {
  Games: {
    Diablo: { Save: { "single_0.sv": 96, "single_1.sv": 104 }, "Diablo.exe": 741 }, "Half-Life": { SAVE: { "quick.sav": 1240, "autosave.sav": 980 }, "hl.exe": 1060 },
    Quake: { ID1: { "config.cfg": 2, "pak0.pak": 18276 }, "glquake.exe": 440 }, Quake2: { baseq2: { save: { "current.sav": 620 }, "config.cfg": 3, "pak0.pak": 179000 }, "quake2.exe": 350 }, Starcraft: { save: { "Zerg 04.snx": 210 }, "StarCraft.exe": 1080 },
  },
  "My Documents": { "Config backup.txt": 3, "LAN party list.doc": 24, "Letter.doc": 19, "Readme.txt": 2, Screenshots: { "shot0000.tga": 2305, "shot0001.tga": 2305, "shot0002.tga": 2305 } },
  Downloads: { "3dfx_v2_drivers.exe": 5210, "dx7aeng.exe": 6480, "live_drv.exe": 22840, "q2-3.20-x86-full.exe": 13120, "winamp250.exe": 2010 },
  MP3: { "Demo 01.mp3": 3810, "Demo 02.mp3": 4420, "Demo 03.mp3": 3290, "LAN mix.mp3": 58400 },
  Wave: tracks(14),
  "Program Files": { ahead: { "NERO.EXE": 5900 }, Netscape: { "netscape.exe": 4300 }, Winamp: { "winamp.exe": 640 } },
  "AUTOEXEC.BAT": 1, "CONFIG.SYS": 1,
};
const TYPES = [["CD-ROM (ISO)", "#ff0", "#0ff"], ["Audio-CD", "#f0f", "#ff0"], ["Mixed Mode CD", "#0f0", "#f0f"], ["CD-Copy", "#0ff", "#00f"], ["CD EXTRA", "#f80", "#0f0"]].map(([name, a, b]) => ({ name, a, b }));
const TABS = { "Audio-CD": ["Info", "CDA options", "Burn"], "CD-Copy": ["Image", "Read options", "Burn"] }, DATA = ["Info", "Multisession", "File options", "Vol. Descriptor", "Dates", "Burn"];
const SPEEDS = ["1x (150 KB/s)", "2x (300 KB/s)", "4x (600 KB/s)"], STORE = "gaming-pc-nero";
const sizeOf = f => typeof f === "number" ? f : Object.values(f).reduce((n, x) => n + sizeOf(x), 0);
const isSound = n => /\.(wav|mp3)$/i.test(n), minutes = (n, kb) => kb / (/mp3$/i.test(n) ? 938 : 10336);
const time = m => `${Math.floor(m)}:${String(Math.round(m % 1 * 59)).padStart(2, "0")}`;
const kb = n => n.toLocaleString("en-US") + " KB";

const fresh = () => ({ multi: "No Multisession", replace: true, add: true, remove: true, level: "Max. of 31 chars (ISO Level 2)", mode: "Mode 1", joliet: true, deep: true, label: "NEW", system: "", publisher: "", app: "NERO - BURNING ROM", dates: "Use date and time from the original file", pause: true, once: false, fast: false, readErrors: false, simulate: true, write: true, close: false, speed: SPEEDS[2], copies: 1 });
let type = TYPES[0], opts = fresh(), comp = null, page = "Multisession";   // comp: {type, name, items, changed}
const $work = $("#work"), say = t => $("#status").textContent = t;

function disc({ a, b }) {
  const t = document.createElement("template");
  t.innerHTML = `<svg width="32" height="32" style="shape-rendering:auto" aria-hidden="true"><circle cx="16" cy="16" r="14.5" fill="#dfdfdf" stroke="#000"/><path d="M16 16L6 5a15 15 0 0 1 8-3.500z" fill="${a}"/><path d="M16 16l10 11a15 15 0 0 1-8 3.500z" fill="${b}"/><path d="M16 16L29 9a15 15 0 0 1 1.500 6z" fill="#fff"/><circle cx="16" cy="16" r="5" fill="#c0c0c0" stroke="#808080"/><circle cx="16" cy="16" r="2" fill="#fff" stroke="#000"/></svg>`;
  return t.content.firstChild;
}

// MARK: The pages of a compilation
const set = k => v => { opts[k] = v; };
const line = (text, k) => el("label", {}, el("span", { style: "width:92px" }, text), el("input", { type: "text", value: opts[k], maxLength: 32, style: "flex:1", oninput: e => opts[k] = e.target.value }));
const facts = rows => el("div", { style: "display:grid;grid-template-columns:130px 1fr;gap:5px" }, rows.flat().map(t => el("span", {}, t)));
const PAGES = {
  Info() {
    const items = comp?.type === type ? comp.items : [];
    return [group("Information", false, facts([["Compilation type:", type.name], ["Items:", String(items.length)], ["Total size:", kb(items.reduce((n, i) => n + i.size, 0))], ["Recorder:", "D: ATAPI CD-RW"]]))];
  },
  Multisession(again) {
    return [group("Multisession", false, radios("multi", ["Start Multisession disc", "Continue Multisession disc", "No Multisession"], opts.multi, v => { opts.multi = v; again(v); })),
      group("Options for continuing", opts.multi !== "Continue Multisession disc", check("Replace files in compilation", opts.replace, set("replace")), check("Add new files to compilation", opts.add, set("add")), check("Remove deleted files from compilation", opts.remove, set("remove")))];
  },
  "File options": () => [group("File-/Directory name length", false, radios("level", ["Max. of 11 = 8 + 3 chars (ISO Level 1)", "Max. of 31 chars (ISO Level 2)"], opts.level, set("level"))),
    group("Format", false, el("div", { className: "row", style: "gap:20px" }, radios("mode", ["Mode 1", "Mode 2 / XA"], opts.mode, set("mode")))), group("Relax ISO restrictions", false, check("Joliet", opts.joliet, set("joliet")), check("Allow path depth of more than 8 directories", opts.deep, set("deep")))],
  "Vol. Descriptor": () => [group("ISO 9660 text", false, line("Volume label:", "label"), line("System:", "system"), line("Publisher:", "publisher"), line("Application:", "app"))],
  Dates: () => [group("File dates", false, radios("dates", ["Use date and time from the original file", "Use current date and time", "Use date and time of the compilation"], opts.dates, set("dates")))],
  "CDA options": () => [group("Audio files", false, check("No pause between tracks", !opts.pause, v => opts.pause = !v), check("Cache files on hard disk before burning", opts.once, set("once")))],
  Image: () => [group("Image file", false, el("div", {}, "C:\\WINDOWS\\TEMP\\NERO.NRG"), check("Delete image file after CD copy", true, () => {})), group("Copy", false, check("On the fly", opts.fast, set("fast")))],
  "Read options": () => [group("Data read errors", false, check("Ignore data read errors", opts.readErrors, set("readErrors")))],
  Burn: again => [group("Burn", false, check("Determine maximum speed", opts.fast, set("fast")), check("Simulation", opts.simulate, set("simulate")), check("Write", opts.write, set("write")), check("Finalize CD (No further writing possible!)", opts.close, set("close"))),
    group("Writing", false, field("Write speed:", combo(opts.speed, SPEEDS, set("speed"))), el("label", {}, "Number of copies:", el("input", { type: "text", value: opts.copies, maxLength: 2, style: "width:34px", oninput: e => opts.copies = Math.max(1, parseInt(e.target.value) || 1) })))],
};
function sheet() {
  const names = TABS[type.name] || DATA, box = el("div", { className: "grow col" });
  const draw = focus => {
    if (!names.includes(page)) page = names[0];
    box.replaceChildren(tabs(names, page, n => { page = n; draw(); }), el("div", { className: "page", role: "tabpanel" }, PAGES[page](draw)));
    if (focus) box.querySelector("input:checked")?.focus();
  };
  draw();
  return box;
}

// MARK: New Compilation
function wizard() {
  const types = el("div", {}), side = el("div", { className: "grow col" });
  const l = list(types, { keep: true, rows: () => TYPES, draw: t => [disc(t), el("b", {}, t.name)], pick: t => { type = t; side.replaceChildren(sheet()); }, open: begin });
  const back = () => comp ? desk() : $work.replaceChildren();
  $work.replaceChildren(el("div", { className: "raised", id: "new", role: "group", "aria-label": "New Compilation" },
    el("div", { className: "bar98" }, "New Compilation"),
    el("div", { className: "row", style: "padding:8px;gap:8px;height:303px" },
      el("div", { className: "sunken", id: "types" }, el("div", { className: "scroll", style: "height:100%;overflow-y:scroll" }, types)), side,
      el("div", { id: "buttons" }, el("button", { className: "btn raised first", onclick: begin }, label("&New")), el("button", { className: "btn raised", onclick: back }, "Cancel"), el("button", { className: "btn raised", style: "margin-top:34px", onclick: open }, label("&Open..."))))));
  side.append(sheet()); l.show(type);
  say("For Help, press F1");
}
async function keep() {   // false when the user would rather not go on
  if (!comp?.changed) return true;
  const a = await message("Nero - Burning Rom", `Save changes to ${comp.name}?`, "?", ["&Yes", "&No", "Cancel"]);
  return a === "No" || a === "Yes" && save();
}
const renew = async () => { if (await keep()) { opts = fresh(); page = "Multisession"; wizard(); } };
function begin() {
  if (type.name === "CD-Copy") return burn();
  comp = { type, name: type.name === "Audio-CD" ? "Audio1" : "ISO1", items: [], changed: false };
  desk();
}

// MARK: The compilation and the file browser
let mine, path = [];
const folder = () => path.reduce((f, n) => f[n], C);
const sound = () => type.name === "Audio-CD", lengthOf = i => minutes(i.name, i.size);
const full = () => sound() ? comp.items.reduce((m, i) => m + lengthOf(i) + (opts.pause ? 2 / 60 : 0), 0) / 74 : comp.items.reduce((n, i) => n + i.size, 0) / 1024 / 650;
function room() {
  const f = full(), r = $("#room");
  r.replaceChildren(el("div", { style: `width:calc(${Math.min(100, f / 1.14 * 100)}% - 2px);${f > 1 ? "background:#f00" : ""}` }), ...[0, 1, 2, 3, 4, 5].map(i => el("span", { style: `left:${(sound() ? i * 10 / 74 : i * 100 / 650) / 1.14 * 100}%` }, sound() ? i * 10 + " min" : i * 100 + " MB")), el("span", { className: "end", style: `left:${100 / 1.14}%` }, sound() ? "74" : "650"));
  r.setAttribute("aria-label", `${Math.round(f * 100)} percent of the disc`);
  say(sound() ? `${comp.items.length} tracks, ${time(full() * 74)} min` : `${comp.items.length} items, ${kb(comp.items.reduce((n, i) => n + i.size, 0))}`);
}
function add(name, f = folder()[name]) {
  if (sound() && typeof f !== "number") { for (const [n, x] of Object.entries(f)) if (isSound(n)) put(n, x); }
  else if (sound() && !isSound(name)) return message("Nero - Burning Rom", `${name} is no audio file. An Audio-CD takes WAV and MP3 files.`, "!");
  else if (!sound() && comp.items.some(i => i.name.toLowerCase() === name.toLowerCase())) return message("Nero - Burning Rom", `${name} is already in the compilation.`, "!");
  else put(name, f);
  mine.show(comp.items.at(-1)); room();
}
function put(name, f) { comp.items.push({ name, size: sizeOf(f), folder: typeof f !== "number" }); comp.changed = true; }
function remove() {
  const i = comp?.items.indexOf(mine.row); if (!(i >= 0)) return;
  comp.items.splice(i, 1); comp.changed = true; mine.show(); mine.choose(Math.min(i, comp.items.length - 1)); room();
}
async function rename() {
  const i = mine?.row; if (!comp || !i) return;
  const box = el("input", { type: "text", value: i.name, style: "width:100%", maxLength: 64 });
  if (await dialog("Rename", [el("div", {}, "New name:"), box], ["OK", "Cancel"], { width: 280, check: () => !!box.value.trim() })) { i.name = box.value.trim(); comp.changed = true; mine.show(i); }
}
function sign(isFolder) {
  const t = document.createElement("template");
  t.innerHTML = isFolder ? '<svg width="16" height="16"><path d="M1 4h5l1 2h8v8H1z" fill="#ff0" stroke="#808000"/></svg>' : '<svg width="16" height="16"><path d="M3 1h7l3 3v11H3z" fill="#fff" stroke="#000"/><path d="M5 7h6M5 9h6M5 11h4" stroke="#808080"/></svg>';
  return t.content.firstChild;
}
function desk() {
  const a = el("div", { style: "min-height:100%" }), b = el("div", { style: "min-height:100%" }), title = el("div", { className: "bar98" }), box = el("div", { className: "sunken grow" }, el("div", { className: "scroll", style: "height:100%" }, a));
  const tool = (t, act) => el("button", { className: "btn raised", style: "min-width:62px", onclick: act }, label(t));
  const addOne = () => theirs.row && theirs.row !== ".." && add(theirs.row);
  mine = list(a, { rows: () => comp.items, draw: i => [sign(i.folder), el("span", {}, i.name), el("span", { className: "num" }, sound() ? time(lengthOf(i)) : kb(i.size))], del: remove, open: rename,
    menu: i => i ? [["&Delete", remove], ["&Rename...", rename], null, ["&Properties", () => message("Properties", `${i.name}\n${kb(i.size)}`)]] : null });
  const theirs = list(b, {
    rows: () => { const f = folder(), n = Object.keys(f), dir = x => typeof f[x] !== "number"; return [...(path.length ? [".."] : []), ...n.filter(dir).sort(), ...n.filter(x => !dir(x)).sort()]; },
    draw: n => [sign(n === ".." || typeof folder()[n] !== "number"), el("span", {}, n), el("span", { className: "num" }, typeof folder()[n] === "number" ? kb(folder()[n]) : "")],
    open: n => { if (n === "..") path.pop(); else if (typeof folder()[n] === "number") return add(n); else path.push(n); go(); },
    menu: n => n && n !== ".." ? [["&Add to compilation", () => add(n)]] : null,
  });
  const go = () => { theirs.show(); theirs.choose(0); title.textContent = "File Browser - C:\\" + path.join("\\"); for (const r of b.children) r.draggable = r.children[1].textContent !== ".."; };
  b.ondragstart = e => e.dataTransfer.setData("text/plain", e.target.children[1].textContent);
  box.ondragover = e => { e.preventDefault(); box.classList.add("drop"); };
  box.ondragleave = () => box.classList.remove("drop");
  box.ondrop = e => { e.preventDefault(); box.classList.remove("drop"); const n = e.dataTransfer.getData("text/plain"); if (Object.hasOwn(folder(), n)) add(n); };
  $work.replaceChildren(el("div", { className: "col grow", style: "background:#c0c0c0" },
    el("div", { className: "bar" }, tool("&New", renew), tool("&Open...", open), tool("&Save", save), tool("&Add", addOne), tool("&Delete", remove), tool("&Write CD", burn)),
    el("div", { className: "row grow" },
      el("div", { className: "child raised" }, el("div", { className: "bar98" }, `${comp.name} - ${comp.type.name}`), box),
      el("div", { className: "child raised" }, title, el("div", { className: "sunken grow" }, el("div", { className: "scroll", style: "height:100%" }, b)))),
    el("div", { id: "room", role: "img" })));
  a.setAttribute("aria-label", "Compilation"); b.setAttribute("aria-label", "Files");
  mine.show(); go(); room(); b.focus();
}

// MARK: Save, open, burn
const saved = () => { try { return JSON.parse(localStorage.getItem(STORE)) || {}; } catch { return {}; } };
async function save() {
  if (!comp) return false;
  const box = el("input", { type: "text", value: comp.name, maxLength: 40, style: "flex:1" });
  if (!await dialog("Save As", [field("File name:", box)], ["&Save", "Cancel"], { width: 300, check: () => !!box.value.trim() })) return false;
  comp.name = box.value.trim(); comp.changed = false;
  const all = saved(); all[comp.name] = { type: type.name, items: comp.items, opts };
  try { localStorage.setItem(STORE, JSON.stringify(all)); } catch {}
  if ($("#room")) desk();
  return true;
}
async function open() {
  if (!await keep()) return;
  const all = saved(), node = el("div", {}), names = Object.keys(all).sort();
  if (!names.length) return message("Open", "There is no saved compilation on this PC yet.");
  const l = list(node, { keep: true, rows: () => names, draw: n => [sign(false), el("span", {}, n + ".nri")], open: () => $(".dlg .first").click() });
  l.show(); l.choose(0);
  if (!await dialog("Open", el("div", { className: "sunken scroll", style: "height:120px" }, node), ["&Open", "Cancel"], { width: 300 })) return;
  const c = all[l.row];
  type = TYPES.find(t => t.name === c.type) || TYPES[0]; opts = { ...fresh(), ...c.opts };
  comp = { type, name: l.row, items: c.items, changed: false };
  desk();
}
let burning = false;
async function burn() {
  const copy = type.name === "CD-Copy";
  if (burning || !copy && !comp) return;
  if (!copy && !comp.items.length) return message("Nero - Burning Rom", "The compilation is empty. Add files from the File Browser first.", "!");
  if (!copy && full() > 1) return message("Nero - Burning Rom", "There is not enough space to burn this compilation onto this disc.", "x");
  burning = true;
  page = "Burn";
  const ok = await dialog(copy ? "Copy CD" : "Write CD", el("div", { className: "col", style: "height:210px" }, sheet()), ["&Write", "Cancel"], { width: 380, check: () => opts.simulate || opts.write || (message("Nero - Burning Rom", "Choose Simulation, Write or both.", "!"), false) });
  if (ok) {
    const at = opts.speed, all = [], pass = what => [`${what} at ${at}`, "Writing Lead-In", ...[10, 25, 40, 55, 70, 85, 100].map(p => `${what}: ${p}% done`), "Writing Lead-Out"];
    if (copy) all.push("Reading source CD...", "Creating image file...");
    else all.push("Checking discs...", "Caching of files...");
    if (opts.simulate) all.push(...pass("Simulation"));
    if (opts.write) for (let i = 1; i <= Math.min(opts.copies, 3); i++) all.push(...pass(opts.copies > 1 ? `Copy ${i}` : "Writing"));
    const what = opts.write ? "Burn process" : "Simulation";
    if (await progress("Nero - Burning Rom", all, 420, 360)) await message("Nero - Burning Rom", `${what} completed successfully at ${at}.\n\nThis recorder belongs to a simulated PC: no disc was written.`);
    else await message("Nero - Burning Rom", "Burn process cancelled.", "!");
  }
  burning = false;
}

const idle = () => !comp, nothing = () => !comp || !mine?.row;
menubar($("#menu"), {
  "&File": [["&New...", renew, { key: "Ctrl+N" }], ["&Open...", open, { key: "Ctrl+O" }], ["&Save...", save, { key: "Ctrl+S", off: idle }], null, ["&Write CD...", burn, { off: () => !comp && type.name !== "CD-Copy" }], null, ["E&xit", async () => { if (await keep()) tell("close"); }]],
  "&Edit": [["&Delete", remove, { key: "Del", off: nothing }], ["&Rename...", rename, { key: "F2", off: nothing }], null, ["&Select First", () => { mine.choose(0); }, { off: () => !comp?.items.length }]],
  "&View": [["&Compilation", () => desk(), { off: idle, on: () => !!$("#room") }], ["&New Compilation", wizard, { on: () => !!$("#new") }]],
  "&Recorder": [["Recorder &Information", () => message("Recorder Information", "D: ATAPI CD-RW\n\nWrite speed: up to 4x (600 KB/s)\nMedia: CD-R, CD-RW, 74 min")], ["&Erase Rewritable Disc...", async () => { if (await message("Erase CD-RW", "Erase the rewritable disc in D:?", "?", ["&Yes", "&No"]) === "Yes" && await progress("Erase CD-RW", ["Erasing disc...", "Writing table of contents..."], 900)) message("Erase CD-RW", "The disc was erased.\n\nIt belongs to a simulated PC."); }]],
  "&Help": [["&About Nero", () => message("About Nero - Burning Rom", "Nero - Burning Rom 4.0\n\nA simulated PC of December 1999. No file of your Mac's is read and no disc is written.")]],
});
addEventListener("keydown", e => {
  if ($(".veil") || pops.length || e.target.matches("input[type=text]")) return;
  const act = e.key === "F2" ? rename : e.ctrlKey || e.metaKey ? { n: renew, o: open, s: save }[e.key] : null;
  if (act) { e.preventDefault(); act(); }
});
wizard();
