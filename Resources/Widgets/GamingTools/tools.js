// What the four tools of the Windows Gaming PC 99 share: the menus, dialogs, lists and keys of a Windows 98
// program. Everything happens in the page; only closing, minimising and opening another tool go out.
const $ = (s, r = document) => r.querySelector(s);
const tell = m => window.webkit?.messageHandlers?.tool?.postMessage(m);
const wait = ms => new Promise(r => setTimeout(r, ms));

// Text always goes in as text: names typed by the user end up here.
function el(tag, props = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) if (k === "style" || k === "role" || k.includes("-")) e.setAttribute(k, v); else e[k] = v;
  e.append(...kids.flat(Infinity).filter(k => k != null));
  return e;
}
// An icon drawn in the page: <symbol id>.
function icon(id, size = 16) {
  const t = document.createElement("template");
  t.innerHTML = `<svg width="${size}" height="${size}" aria-hidden="true"><use href="#${id}"/></svg>`;
  return t.content.firstChild;
}
// "&File" is File with its F underlined.
const plain = t => t.replace("&", "");
function label(t) {
  const i = t.indexOf("&");
  return i < 0 ? [t] : [t.slice(0, i), el("u", {}, t[i + 1]), t.slice(i + 2)];
}

// MARK: Menus
// An item is [text, action or items, {key, off, on}], a line is null.
let pops = [], bar = null;
function closeMenus(depth = 0) {
  while (pops.length > depth) pops.pop().remove();
  if (!depth && bar) { bar.setAttribute("aria-expanded", false); bar = null; }
}
function popup(items, x, y, depth = 0) {
  closeMenus(depth);
  const box = el("div", { className: "pop raised", role: "menu" });
  for (const item of items) {
    if (!item) { box.append(el("hr")); continue; }
    const [text, act, o = {}] = item, off = !!o.off?.(), sub = Array.isArray(act);
    const b = el("button", { role: "menuitem", "aria-disabled": off }, el("i", {}, o.on?.() ? "✓" : ""), el("b", {}, label(text)), el("span", {}, sub ? "▸" : o.key || ""));
    const more = () => { const r = b.getBoundingClientRect(); popup(act, r.right - 3, r.top - 3, depth + 1); };
    b.onmouseenter = () => { closeMenus(depth + 1); b.focus(); if (sub && !off) more(); };
    b.onclick = () => { if (off) return; if (sub) return more(); closeMenus(); act(); };
    b.sub = sub && !off ? more : null;
    box.append(b);
  }
  document.body.append(box);
  const r = box.getBoundingClientRect();
  box.style.left = Math.max(0, Math.min(x, innerWidth - r.width)) + "px";
  box.style.top = Math.max(0, Math.min(y, innerHeight - r.height)) + "px";
  pops.push(box);
  box.onkeydown = e => {
    const all = [...box.querySelectorAll("button")], i = all.indexOf(document.activeElement), k = e.key;
    if (k === "ArrowDown" || k === "ArrowUp") all[(i + (k === "ArrowDown" ? 1 : all.length - 1) + (i < 0 && k === "ArrowUp" ? 1 : 0)) % all.length].focus();
    else if (k === "ArrowRight" && all[i]?.sub) { all[i].sub(); $("button", pops.at(-1)).focus(); }
    else if (k === "ArrowLeft" && depth) { closeMenus(depth); }
    else if ((k === "ArrowRight" || k === "ArrowLeft") && bar) step(k === "ArrowRight" ? 1 : -1);
    else if (k === "Escape") { const b = bar; closeMenus(); b?.focus(); }
    else if (k.length === 1 && !e.metaKey && !e.ctrlKey) { const b = all.find(b => $("u", b)?.textContent.toLowerCase() === k.toLowerCase()); if (!b) return; b.click(); }
    else return;
    e.preventDefault(); e.stopPropagation();
  };
  return box;
}
function step(by) {
  const all = [...bar.parentNode.children], b = all[(all.indexOf(bar) + by + all.length) % all.length];
  b.open(); $("button", pops.at(-1)).focus();
}
function menubar(node, menus) {
  node.setAttribute("role", "menubar");
  node.replaceChildren(...Object.entries(menus).map(([name, items]) => {
    const b = el("button", { role: "menuitem", "aria-haspopup": true, "aria-expanded": false }, label(name));
    b.open = () => { const r = b.getBoundingClientRect(); popup(items, r.left, r.bottom); bar = b; b.setAttribute("aria-expanded", true); };
    b.onmousedown = e => { e.preventDefault(); const was = bar === b; closeMenus(); if (!was) { b.open(); pops[0].tabIndex = -1; pops[0].focus(); } };
    b.onclick = e => { if (e.detail === 0) { b.open(); $("button", pops[0]).focus(); } };   // Enter or Space
    b.onmouseenter = () => { if (bar && bar !== b) b.open(); };
    return b;
  }));
}
addEventListener("mousedown", e => { if (pops.length && !e.target.closest(".pop,.menu")) closeMenus(); }, true);
addEventListener("blur", () => closeMenus());
addEventListener("contextmenu", e => e.preventDefault());

// MARK: Dialogs
// Resolves to the pressed button's text, or null for Cancel, Esc and the close box. `check` may keep it open.
function dialog(title, body, buttons = ["OK"], { width, check, side, name } = {}) {
  let done;
  const before = document.activeElement, p = new Promise(r => done = r);
  const shut = v => { if (!veil.isConnected) return; veil.remove(); before?.focus?.(); done(v); };
  const press = t => { const v = plain(t); if (v === "Cancel") return shut(null); if (check && check(v) === false) return; shut(v); };
  const foot = el("footer", {}, buttons.map((t, i) => el("button", { className: "btn raised" + (i ? "" : " first"), onclick: () => press(t) }, label(t))));
  const head = el("header", {}, title, el("button", { className: "raised", title: "Close", "aria-label": "Close", tabIndex: -1, onclick: () => shut(null) }));
  const main = el("main", {}, body);
  const box = el("div", { className: "dlg raised", role: "dialog", "aria-modal": true, "aria-label": name || title }, head, main, buttons.length ? foot : null);
  if (width) box.style.width = width + "px";
  const veil = el("div", { className: "veil" }, box);
  veil.onkeydown = e => {
    if (pops.length) return;
    if (e.key === "Escape") shut(null);
    else if (e.key === "Enter" && buttons.length && !(e.target.matches("button,textarea"))) press(buttons[0]);
    else if (e.key === "Tab") {   // stays in the dialog
      const all = [...box.querySelectorAll("button,input,textarea,[tabindex]")].filter(x => x.tabIndex >= 0 && !x.disabled && !x.closest("fieldset:disabled")), i = all.indexOf(document.activeElement);
      if (all.length) all[(i + (e.shiftKey ? all.length - 1 : 1)) % all.length].focus();
    } else return;
    e.preventDefault(); e.stopPropagation();
  };
  head.onpointerdown = e => {
    if (e.target !== head) return;
    const r = box.getBoundingClientRect(), dx = e.clientX - r.left, dy = e.clientY - r.top;
    head.setPointerCapture(e.pointerId);
    head.onpointermove = m => { box.style.position = "fixed"; box.style.left = m.clientX - dx + "px"; box.style.top = Math.max(0, Math.min(innerHeight - 20, m.clientY - dy)) + "px"; };
    head.onpointerup = () => head.onpointermove = null;
  };
  document.body.append(veil);
  box.tabIndex = -1;
  ($("input:not([readonly]),textarea", main) || $(".first", foot) || box).focus();
  $("input[type=text]:not([readonly])", main)?.select();
  return Object.assign(p, { box, close: shut });
}
const SIGNS = { "i": ["#fff", "#000080", "i"], "!": ["#ff0", "#000", "!"], "?": ["#fff", "#000080", "?"], "x": ["#f00", "#fff", "✕"] };
function message(title, text, sign = "i", buttons = ["OK"]) {
  const [back, ink, t] = SIGNS[sign];
  return dialog(title, el("div", { style: "display:flex;gap:12px;align-items:center;max-width:340px" },
    el("span", { "aria-hidden": true, style: `flex:none;width:32px;height:32px;border-radius:${sign === "!" ? 4 : 16}px;border:1px solid #000;background:${back};color:${ink};font:bold 20px/30px serif;text-align:center` }, t),
    el("div", { style: "white-space:pre-line" }, text)), buttons);
}
// Goes through the steps with a bar; true at the end, null when cancelled.
async function progress(title, steps, ms = 500, width = 330) {
  const text = el("div", { "aria-live": "polite" }), fill = el("div");
  const d = dialog(title, [text, el("div", { className: "well" }, fill)], ["Cancel"], { width });
  let gone = false; d.then(() => gone = true);
  for (let i = 0; i < steps.length * 4 && !gone; i++) {
    text.textContent = steps[i >> 2];
    fill.style.width = (i + 1) / steps.length * 25 + "%";
    await wait(ms / 4);
  }
  if (gone) return null;
  d.close(true);
  return true;
}
// A drop-down list.
function combo(value, options, change) {
  const b = el("button", { className: "sunken combo", "aria-haspopup": "listbox" }, el("span", {}, value));
  b.onclick = () => { const r = b.getBoundingClientRect(); popup(options.map(o => [o, () => { b.firstChild.textContent = o; change(o); }, { on: () => b.firstChild.textContent === o }]), r.left, r.bottom).style.minWidth = r.width + "px"; };
  return b;
}
const field = (text, input) => el("label", {}, el("span", {}, text), input);
const check = (text, on, change, off) => el("label", {}, el("input", { type: "checkbox", checked: on, disabled: !!off, onchange: e => change(e.target.checked) }), el("span", {}, text));
const radios = (name, options, value, change) => options.map(o => el("label", {}, el("input", { type: "radio", name, checked: o === value, onchange: () => change(o) }), el("span", {}, o)));
const group = (title, off, ...kids) => el("fieldset", { disabled: off }, el("legend", {}, title), kids);
function tabs(names, at, pick) {
  return el("div", { className: "tabs", role: "tablist" }, names.map(n => el("button", { role: "tab", "aria-selected": n === at, onclick: () => pick(n) }, n)));
}

// MARK: Lists
// One chosen row. o: rows() → array, draw(row) → cells, and optionally pick, open, del, menu(row).
function list(node, o) {
  let rows = [], at = -1;
  node.classList.add("list"); node.setAttribute("role", "listbox"); node.tabIndex = 0;
  const api = {
    get row() { return rows[at]; },
    get rows() { return rows; },
    show(keep) {
      const was = keep ?? rows[at];
      rows = o.rows();
      node.replaceChildren(...rows.map(r => el("div", { className: "li", role: "option" }, o.draw(r))));
      at = -1; api.choose(rows.indexOf(was), true);
    },
    choose(i, quiet) {
      node.children[at]?.setAttribute("aria-selected", false);
      at = i < rows.length ? i : -1;
      const e = node.children[at];
      e?.setAttribute("aria-selected", true);
      if (!quiet) { e?.scrollIntoView({ block: "nearest" }); o.pick?.(rows[at]); }
    },
  };
  const hit = e => { const li = e.target.closest(".li"); return li ? [...node.children].indexOf(li) : -1; };
  node.addEventListener("mousedown", e => { const i = hit(e); if (i >= 0 || !o.keep) api.choose(i); });
  node.addEventListener("dblclick", e => { if (hit(e) >= 0) o.open?.(rows[at]); });
  node.addEventListener("contextmenu", e => { const m = o.menu?.(rows[at]); if (m) popup(m, e.clientX, e.clientY); });
  node.addEventListener("keydown", e => {
    const page = Math.max(1, Math.floor((node.closest(".scroll") || node).clientHeight / 17) - 2);
    const to = { ArrowDown: at + 1, ArrowUp: at - 1, PageDown: at + page, PageUp: at - page, Home: 0, End: rows.length - 1 }[e.key];
    if (to !== undefined) api.choose(Math.max(0, Math.min(rows.length - 1, to)));
    else if (e.key === "Enter") rows[at] && o.open?.(rows[at]);
    else if (e.key === "Delete" || e.key === "Backspace") rows[at] && o.del?.(rows[at]);
    else return;
    e.preventDefault();
  });
  return api;
}

// The window's own keys.
addEventListener("keydown", e => {
  const m = e.metaKey && e.key === "w" || e.altKey && e.key === "F4" ? "close" : e.metaKey && e.key === "m" ? "minimize" : "";
  if (!m) return;
  e.preventDefault();
  tell(m);
});
