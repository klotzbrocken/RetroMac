// A key is {n: name, k: keys, v: values}, a value [name, "s" | "b" | "d", data]. Three of the six
// roots are windows on a part of another, so they share its arrays, which are changed in place.
const ROOTS = ["HKEY_CLASSES_ROOT", "HKEY_CURRENT_USER", "HKEY_LOCAL_MACHINE", "HKEY_USERS", "HKEY_CURRENT_CONFIG", "HKEY_DYN_DATA"];
const OWN = ["HKEY_LOCAL_MACHINE", "HKEY_USERS", "HKEY_DYN_DATA"], STORE = "gaming-pc-registry";
// What Windows writes anew when it finds other hardware at its start.
const FOUND = ["Enum\\PCI", "Enum\\SCSI", "hardware", "Software\\3Dfx Interactive", "Software\\Microsoft\\Direct3D", "System\\CurrentControlSet\\Services\\Class\\Display"];
const MACHINE = JSON.stringify(PC), STANDARD = JSON.stringify(PC_STANDARD);
const same = (a, b) => a.toLowerCase() === b.toLowerCase(), byName = (a, b) => a.localeCompare(b, "en", { sensitivity: "base" });
const keyOf = (n, o) => Object.entries(o).reduce((key, [name, x]) => {
  if (typeof x === "object" && !Array.isArray(x)) key.k.push(keyOf(name, x));
  else key.v.push([name, typeof x === "string" ? "s" : typeof x === "number" ? "d" : "b", x]);
  return key;
}, { n, k: [], v: [] });
const child = (key, name) => key?.k.find(k => same(k.n, name));

let root, at = "HKEY_LOCAL_MACHINE\\Software", opened = new Set(["", "HKEY_LOCAL_MACHINE"]), statusOn = true, sought = null;
function load(fresh) {
  let own = null;
  if (!fresh) try { own = JSON.parse(localStorage.getItem(STORE)); } catch {}
  own ||= OWN.map(n => keyOf(n, SEED[n]));
  const need = (key, ...path) => path.reduce((k, n) => child(k, n) || (k.k.push({ n, k: [], v: [] }), k.k.at(-1)), key);
  const [lm, users] = own;
  if ((localStorage.getItem(STORE + "-pc") || STANDARD) !== MACHINE) {
    const fresh = keyOf("", SEED.HKEY_LOCAL_MACHINE);
    for (const path of FOUND) {
      const names = path.split("\\"), last = names.pop(), into = need(lm, ...names), now = child(names.reduce(child, fresh), last);
      into.k = into.k.filter(k => !same(k.n, last)).concat(now || []);
    }
  }
  const parts = { HKEY_CLASSES_ROOT: need(lm, "Software", "CLASSES"), HKEY_CURRENT_USER: need(users, ".DEFAULT"), HKEY_CURRENT_CONFIG: need(lm, "Config", "0001") };
  root = { n: "My Computer", v: [], k: ROOTS.map(n => parts[n] ? { n, k: parts[n].k, v: parts[n].v } : own[OWN.indexOf(n)]) };
}
function save() { try { localStorage.setItem(STORE, JSON.stringify(OWN.map(n => child(root, n)))); localStorage.setItem(STORE + "-pc", MACHINE); } catch {} }
const find = path => path ? path.split("\\").reduce(child, root) : root;
const parent = path => path.slice(0, Math.max(0, path.lastIndexOf("\\")));
const join = (path, n) => path ? path + "\\" + n : n;
const isRoot = path => !path.includes("\\");
const sorted = (key, path) => path ? [...key.k].sort((a, b) => byName(a.n, b.n)) : key.k;

// MARK: Keys
const tree = $(".tree"), status = $("#status div");
let shown = [];
function paint() {
  shown = [];
  const out = [];
  (function walk(key, path, lines) {
    const kids = sorted(key, path), isOpen = opened.has(path), depth = lines.length;
    shown.push(path);
    const name = el("b", { className: path === at ? "sel" : "" }, key.n);
    out.push(el("div", { role: "treeitem", "aria-level": depth + 1, "aria-selected": path === at, ...(kids.length ? { "aria-expanded": isOpen } : {}) },
      lines.slice(0, -1).map(more => el("i", { className: more ? "line" : "none" })),
      depth ? el("i", { className: (kids.length ? "box " + (isOpen ? "minus " : "") : "") + (lines.at(-1) ? "" : "last") }) : null,
      icon(!depth ? "pc" : path === at ? "open" : "shut"), name));
    if (isOpen) kids.forEach((k, i) => walk(k, join(path, k.n), [...lines, i < kids.length - 1]));
  })(root, "", []);
  const top = tree.scrollTop;
  tree.replaceChildren(...out);
  tree.scrollTop = top;
  status.textContent = join("My Computer", at);
}
function go(path, focus) {
  at = path;
  for (let p = path; p; ) opened.add(p = parent(p));
  paint(); values.show();
  tree.children[shown.indexOf(at)]?.scrollIntoView({ block: "nearest", inline: "nearest" });
  if (focus) tree.focus();
}
function toggle(path, open = !opened.has(path)) {
  if (!find(path).k.length) return;
  open ? opened.add(path) : opened.delete(path);
  if (!open && at.startsWith(path ? path + "\\" : "") && at !== path) go(path); else paint();
}
tree.onmousedown = e => {
  const row = [...tree.children].indexOf(e.target.closest(".tree>div"));
  if (row < 0 || e.target.matches("input")) return;
  if (e.target.matches("i.box")) { e.preventDefault(); tree.focus(); return toggle(shown[row]); }
  if (!e.target.matches("i") && shown[row] !== at) go(shown[row]);
};
tree.ondblclick = e => { if (!e.target.matches("i,input")) toggle(at); };
tree.oncontextmenu = e => { if (!e.target.matches("input")) popup(keyMenu(), e.clientX, e.clientY); };
tree.onkeydown = e => {
  if (e.target !== tree) return;
  const i = shown.indexOf(at), kids = find(at).k.length, k = e.key;
  if (k === "ArrowDown" || k === "ArrowUp") { const to = shown[i + (k === "ArrowDown" ? 1 : -1)]; if (to !== undefined) go(to); }
  else if (k === "ArrowRight") { if (kids) opened.has(at) ? go(shown[i + 1]) : toggle(at); }
  else if (k === "ArrowLeft") { if (kids && opened.has(at)) toggle(at); else if (at) go(parent(at)); }
  else if (k === "Home") go(""); else if (k === "End") go(shown.at(-1));
  else if (k === "Enter") toggle(at);
  else if (k === "Delete" || k === "Backspace") deleteKey();
  else return;
  e.preventDefault();
};

// A name edited in its place. `commit` says whether the name is taken.
function rename(node, name, commit) {
  const box = el("input", { type: "text", value: name, spellcheck: false, "aria-label": "Name" });
  let over = false;
  const end = keep => { if (over) return; over = true; commit(keep ? box.value : name); };
  box.onkeydown = e => { e.stopPropagation(); if (e.key === "Enter") end(true); else if (e.key === "Escape") end(false); };
  box.onblur = () => end(true);
  box.ondblclick = box.onmousedown = e => e.stopPropagation();
  node.replaceWith(box); box.focus(); box.select();
}
const freeName = (base, names) => { let i = 1; while (names.some(n => same(n, base + i))) i++; return base + i; };
function newKey() {
  if (!at) return message("Error Creating Key", "Cannot create key: Error while opening the key My Computer.", "x");
  const key = find(at), n = freeName("New Key #", key.k.map(k => k.n));
  key.k.push({ n, k: [], v: [] }); save();
  go(join(at, n)); renameKey();
}
function renameKey() {
  if (isRoot(at)) return;
  const key = find(at), up = find(parent(at)), path = at;
  rename($(".sel", tree), key.n, name => {
    const bad = !name || name.includes("\\") ? "The key name must not be empty or contain a backslash." : up.k.some(k => k !== key && same(k.n, name)) ? "The specified key name already exists. Type another name and try again." : "";
    if (!bad) {
      key.n = name; save();
      const to = join(parent(path), name);
      opened = new Set([...opened].map(p => p === path || p.startsWith(path + "\\") ? to + p.slice(path.length) : p));
      at = at === path ? to : at;
    }
    go(at, true);
    if (bad) message("Error Renaming Key", `The Registry Editor cannot rename ${key.n}. ${bad}`, "x");
  });
}
async function deleteKey() {
  if (isRoot(at)) return at && message("Error Deleting Key", `Cannot delete ${at}: Error while deleting key.`, "x");
  const path = at, key = find(path), up = find(parent(path));
  if (await message("Confirm Key Delete", "Are you sure you want to delete this key and all of its subkeys?", "?", ["&Yes", "&No"]) !== "Yes") return;
  up.k.splice(up.k.indexOf(key), 1);
  opened = new Set([...opened].filter(p => p !== path && !p.startsWith(path + "\\")));
  save(); load(); go(parent(path), true);   // load: a shared part that was deleted stands empty again
}

// MARK: Values
const hex = (n, w) => n.toString(16).padStart(w, "0");
const shownData = ([, t, d]) => t === "s" ? `"${d}"` : t === "d" ? `0x${hex(d, 8)} (${d})` : d.length ? d.map(b => hex(b, 2)).join(" ") : "(zero-length binary value)";
const values = list($("#values"), {
  rows() {
    const all = [...(find(at)?.v || [])].sort((a, b) => byName(a[0], b[0]));
    return at && !all.some(v => v[0] === "") ? [["", "s", null], ...all] : all;
  },
  draw: v => [icon(v[1] === "s" ? "text" : "bits"), el("span", {}, v[0] || "(Default)"), el("span", {}, v[2] === null ? "(value not set)" : shownData(v))],
  open: v => modify(v), del: () => deleteValue(),
  menu: v => v ? [["&Modify", () => modify(v)], null, ["&Delete", deleteValue], ["&Rename", renameValue, { off: () => !v[0] }]] : [["&New", NEW]],
});
function newValue(type) {
  if (!at) return;
  const key = find(at), v = [freeName("New Value #", key.v.map(v => v[0])), type, type === "s" ? "" : type === "d" ? 0 : []];
  key.v.push(v); save(); values.show(v); values.choose(values.rows.indexOf(v)); renameValue();
}
function renameValue() {
  const v = values.row, key = find(at);
  if (!v?.[0]) return;
  rename($("[aria-selected=true] span", $("#values")), v[0], name => {
    const taken = key.v.some(o => o !== v && same(o[0], name));
    if (name && !taken) { v[0] = name; save(); }
    values.show(v); $("#values").focus();
    if (!name || taken) message("Error Renaming Value", `The Registry Editor cannot rename ${v[0]}. ${name ? "The specified value name already exists. Type another name and try again." : "Type a name and try again."}`, "x");
  });
}
async function deleteValue() {
  const v = values.row, key = find(at), i = key.v.indexOf(v);
  if (i < 0) return;
  if (await message("Confirm Value Delete", "Are you sure you want to delete this value?", "?", ["&Yes", "&No"]) !== "Yes") return;
  key.v.splice(i, 1); save(); values.show(); $("#values").focus();
}
async function modify(v) {
  const name = el("input", { type: "text", readOnly: true, value: v[0] || "(Default)", style: "width:100%" });
  let box, base = 16, body;
  if (v[1] === "b") box = el("textarea", { rows: 6, value: v[2].map(b => hex(b, 2)).join(" "), spellcheck: false });
  else box = el("input", { type: "text", value: v[1] === "d" ? hex(v[2], 1) : v[2] ?? "", spellcheck: false, style: "width:100%" });
  const read = () => {
    const t = box.value.trim();
    if (v[1] === "s") return box.value;
    if (v[1] === "d") { const n = (base === 16 ? /^[0-9a-f]{1,8}$/i : /^\d{1,10}$/).test(t) ? parseInt(t, base) : NaN; return n <= 0xffffffff ? n : null; }
    const s = t.replace(/\s+/g, ""); return /^([0-9a-f]{2})*$/i.test(s) ? (s.match(/../g) || []).map(b => parseInt(b, 16)) : null;
  };
  const top = [el("div", {}, "Value name:"), name, el("div", {}, "Value data:")];
  if (v[1] === "d") body = [...top.slice(0, 2), el("div", { className: "row", style: "gap:10px" }, el("div", { className: "grow col", style: "gap:8px" }, top[2], box), group("Base", false, radios("base", ["Hexadecimal", "Decimal"], "Hexadecimal", o => { const n = read(); base = o === "Decimal" ? 10 : 16; if (n !== null) box.value = n.toString(base); })))];
  else body = [...top, box];
  const what = { s: "String", d: "DWORD Value", b: "Binary Value" }[v[1]];
  const bad = () => { if (read() !== null) return true; message("Error Editing Value", v[1] === "b" ? "Type pairs of the digits 0 to 9 and A to F." : "The number is not valid or too large for a DWORD value.", "x"); return false; };
  if (!await dialog("Edit " + what, body, ["OK", "Cancel"], { width: 330, check: bad })) return;
  v[2] = read();
  const key = find(at);
  if (!key.v.includes(v)) key.v.push(v);   // a default value that was not set
  save(); values.show(v); $("#values").focus();
}

// MARK: Find
const look = { text: "", keys: true, names: true, data: true, whole: false };
async function seek() {
  const box = el("input", { type: "text", value: look.text, style: "flex:1" });
  const ok = await dialog("Find", [field("Find what:", box), group("Look at", false, check("Keys", look.keys, b => look.keys = b), check("Values", look.names, b => look.names = b), check("Data", look.data, b => look.data = b)), check("Match whole string only", look.whole, b => look.whole = b)], ["&Find Next", "Cancel"], { width: 320, check: () => !!box.value });
  if (ok) { look.text = box.value; next(); }
}
function next() {
  if (!look.text) return seek();
  const hit = t => look.whole ? same(t, look.text) : t.toLowerCase().includes(look.text.toLowerCase());
  const all = [];   // every place in the order of the tree, from the chosen one on
  (function walk(key, path) {
    all.push([path, null, look.keys && path && hit(key.n)]);
    for (const v of [...key.v].sort((a, b) => byName(a[0], b[0]))) all.push([path, v, look.names && hit(v[0] || "(Default)") || look.data && hit(v[1] === "s" ? v[2] : shownData(v))]);
    for (const k of sorted(key, path)) walk(k, join(path, k.n));
  })(root, "");
  const here = all.findIndex(([p, v]) => p === at && v === (key => key.v.includes(values.row) ? values.row : null)(find(at)));
  const found = all.slice(here + 1).find(x => x[2]);
  if (!found) return message("Registry Editor", "Finished searching through the registry.");
  go(found[0], !found[1]);
  if (found[1]) { values.choose(values.rows.indexOf(found[1])); $("#values").focus(); }
}

// MARK: Menus
const NEW = [["&Key", newKey], null, ["&String Value", () => newValue("s")], ["&Binary Value", () => newValue("b")], ["&DWORD Value", () => newValue("d")]];
const onValue = () => document.activeElement !== tree && !!values.row;
const off = () => true, noKey = () => isRoot(at);
const keyMenu = () => [[opened.has(at) && find(at).k.length ? "&Collapse" : "&Expand", () => toggle(at), { off: () => !find(at).k.length }], ["&New", NEW, { off: () => !at }], ["&Find...", seek], null, ["&Delete", deleteKey, { off: noKey }], ["&Rename", renameKey, { off: noKey }], null, ["&Copy Key Name", copy]];
function copy() {
  const t = el("textarea", { value: join("My Computer", at) });
  document.body.append(t); t.select(); document.execCommand("copy"); t.remove(); tree.focus();
}
async function restore() {
  if (await message("Restore Registry", "Put this PC's registry back as it was?\nEverything you changed in it is lost.", "?", ["&Yes", "&No"]) !== "Yes") return;
  load(true); save(); opened = new Set(["", "HKEY_LOCAL_MACHINE"]); go("HKEY_LOCAL_MACHINE\\Software", true);
}
// The menu takes the focus, so what it acts on is what was chosen last.
let last = "key";
tree.addEventListener("focus", () => last = "key"); $("#values").addEventListener("focus", () => last = "value");
const onVal = () => last === "value" && !!values.row;
menubar($("#menu"), {
  "&Registry": [["&Import Registry File...", null, { off }], ["&Export Registry File...", null, { off }], null, ["&Connect Network Registry...", null, { off }], ["&Disconnect Network Registry...", null, { off }], null, ["&Print...", null, { off }], null, ["Re&store Registry...", restore], null, ["E&xit", () => tell("close")]],
  "&Edit": [["&New", NEW, { off: () => !at }], null, ["&Delete", () => onVal() ? deleteValue() : deleteKey(), { key: "Del", off: () => onVal() ? !find(at).v.includes(values.row) : noKey() }], ["&Rename", () => onVal() ? renameValue() : renameKey(), { key: "F2", off: () => onVal() ? !values.row[0] : noKey() }], null, ["&Copy Key Name", copy], null, ["&Find...", seek, { key: "Ctrl+F" }], ["Find Ne&xt", next, { key: "F3" }]],
  "&View": [["Status &Bar", () => { statusOn = !statusOn; $("#status").hidden = !statusOn; $("#status").style.display = statusOn ? "" : "none"; }, { on: () => statusOn }], null, ["&Refresh", () => go(at, true), { key: "F5" }]],
  "&Help": [["&About Registry Editor", () => message("About Registry Editor", "Registry Editor\nWindows 98 Second Edition\n\nThis is the registry of a simulated PC. Nothing in it belongs to your Mac, and your changes stay in this window.")]],
});
addEventListener("keydown", e => {
  if ($(".veil") || pops.length || e.target.matches("input")) return;
  if (e.key === "F2") onVal() ? renameValue() : renameKey();
  else if (e.key === "F3") next(); else if (e.key === "F5") go(at, true);
  else if ((e.ctrlKey || e.metaKey) && e.key === "f") seek();
  else return;
  e.preventDefault();
});
$("#split").onpointerdown = e => {
  const s = e.currentTarget; s.setPointerCapture(e.pointerId);
  s.onpointermove = m => $("#tree").style.width = Math.max(80, Math.min(innerWidth - 120, m.clientX)) + "px";
  s.onpointerup = () => s.onpointermove = null;
};

load(); go(at, true);
