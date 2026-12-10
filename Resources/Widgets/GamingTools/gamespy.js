// A piece of the original picture.
const piece = (x, y, w, h, style = "") => el("i", { className: "s", "aria-hidden": true, style: `background-position:-${x}px -${y}px;width:${w}px;height:${h}px;${style}` });
const pen = document.createElement("canvas").getContext("2d");
// Cut off the way Windows did, with three full stops.
function fit(text, width) {
  pen.font = '11px "MS Sans Serif 8"';
  if (pen.measureText(text).width <= width) return text;
  while (text && pen.measureText(text + "...").width > width) text = text.slice(0, -1);
  return text + "...";
}
// The same numbers every time: a small generator with a seed.
function dice(seed) {
  let a = 0;
  for (const c of seed) a = Math.imul(a ^ c.charCodeAt(0), 2654435761) >>> 0;
  const roll = n => { a = a + 0x6d2b79f5 >>> 0; let t = Math.imul(a ^ a >>> 15, a | 1); t ^= t + Math.imul(t ^ t >>> 7, t | 61); return ((t ^ t >>> 14) >>> 0) % n; };
  return Object.assign(roll, { of: list => list[roll(list.length)] });
}

// MARK: Games, sources and servers
const GAMES = {
  Quake: { icon: [24, 71, 14, 17], maps: ["Introduction", "The Slipgate Complex", "Castle Of The Damned", "The Necropolis", "The Grisly Grotto", "Gloom Keep", "The Door To Chthon", "The House Of Chthon", "The Ogre Citadel", "The Crypt Of Decay", "The Ebon Fortress", "The Wizard's Manse", "The Dismal Oubliette", "Termination Central", "The Vaults Of Zin", "The Tomb Of Terror", "The Tower Of Despair", "The Elder God Shrine", "The Palace Of Hate", "The Pain Maze", "Azure Agony", "Claustrophobopolis", "The Abandoned Base", "The Bad Place", "The Cistern", "The Dark Zone"] },
  QuakeWorld: { icon: [24, 191, 15, 17], maps: ["The Abandoned Base", "The Bad Place", "The Dark Zone", "Claustrophobopolis", "The Cistern", "The Place Of Two Deaths"] },
  Quake2: { icon: [24, 211, 14, 17], maps: ["The Edge", "Tokay's Towers", "The Frag Pipe", "The Slimy Place", "The Warehouse", "Outer Base", "Installation", "Comm Center", "Lost Station", "Ammo Depot", "Capture Showdown", "McKinley Revival", "Stronghold Opposition"] },
  Hexen2: { icon: [24, 372, 14, 14], maps: ["Blackmarsh", "Barbican", "The Mill", "The Stables", "Palace Entrance", "Temple Of The Sun", "Tower Of The Dark Mage"] },
};
const tree = [
  { name: "Quake", open: true, of: [["Unbound", 1], ["Stomped", 1, 1], ["Gameaholic"], ["Pipo"], ["IronMan"]] },
  { name: "QuakeWorld", of: [["Unbound", 1], ["Gameaholic"], ["QW Master"]] },
  { name: "Quake2", open: true, of: [["Unbound", 1], ["Gameaholic"], ["telefrag"], ["id", 1, 1], ["PQ", 1], ["Aphrodisiac"], ["Q2 CTF"]] },
  { name: "Hexen2", open: true, of: [["Unbound", 1], ["HexenWorld", 1, 1], ["Gameaholic", 1, 1]] },
].map(g => ({ ...g, of: g.of.map(([name, fresh, on]) => ({ name, fresh: !!fresh, on: !!on, game: g.name })) }));

const DAY = "Thu Mar 26 21:14:08 1998";
// The ten of the original, with the dots before the symbol: [picture row, name, ping, map, players, of, game, buddies].
const REAL = [[0, "FaradicQS", 266, "Gloom Keep", 1, 16, "", 2], [1, "Fastrans Crctf Scrim", 310, "The Necropolis", 0, 16, "", 0], [2, "Flashnet 666", 330, "The House Of Chthon", 0, 16, "", 0], [3, "Fragland_Q1/SW", 552, "The Door To Chthon", 0, 10, "", 0], [4, "Frozen Death II", 405, "The Dark Zone", 3, 16, "", 5], [5, "FvF-Non Custom-Teamplay", 291, "Introduction", 5, 16, "", 4], [6, "Fwip-SCTF601B", 403, "The Necropolis", 0, 16, "", 0], [7, "g_QuAkE", 845, "The Wizard's Manse", 2, 16, "", 3], [8, "Gaf Central GafMatch", 488, "Court of the 1000 Winds", 2, 16, "", 1], [9, "GameFiend Headhunters", 275, "Introduction", 0, 12, "hh", 0]]
  .map(([art, name, ping, map, n, max, mod, pals]) => ({ art, name, ping, map, n, max, mod, pals, fav: true, game: "Quake", at: DAY }));
const FIRST = "Abattoir,Acid Bath,Aftermath,Altar Of Pain,Anvil,Arcane,Armory,Asylum,Axe Grinder,Badlands,Bedlam,Blood Bath,Bonecrusher,Boot Camp,Brimstone,Cathedral,Catacombs,Chaos,Citadel,Crossbow,Darkside,Deathtrap,Demon's Den,Dungeon,Eclipse,Elder Gods,Exile".split(",");
const LAST = "Gibfest,Gladiator,Grave Digger,Grunt House,Hades,Hammerfall,Haunted,Hellfire,Hive,Hypoxia,Icebox,Impact,Inferno,Ironworks,Jester,Juggernaut,Kamikaze,Killing Floor,Knights,Labyrinth,Last Stand,Lava Pit,Lightning Gun,Lost Souls,Madhouse,Mayhem,Meat Grinder,Midnight,Monastery,Nailgun Alley,Nemesis,Nightshade,Nirvana,Oblivion,Ogre's Nest,Outland,Overkill,Pandemonium,Pentagram,Purgatory,Quad Damage,Quicksand,Rampage,Ranger Station,Razor,Rocket Arena,Ruins,Sanctuary,Scrag Yard,Shambler's Den,Slipgate,Spawn Point,Stone Temple,Sudden Death,Swamp,Telefrag Central,Temple,The Pit,Thunderbolt,Torture Chamber,Twilight,Underworld,Undertow,Valhalla,Vengeance,Vore Lair,Warlock,Wasteland,Wetworks,Whiplash,Wolfpack,Wraith,Xtreme,Yardstick,Zealot,Zero Hour,Zombie Farm,Zone,Zoo".split(",");
const order = (a, b) => a < b ? -1 : a > b ? 1 : 0, low = t => t.toLowerCase();
function made(name, roll, game, fav) {
  const max = roll.of([8, 10, 12, 16, 16, 16]), n = roll(5) < 3 ? 0 : 1 + roll(max);
  return { name, ping: 90 + roll(40) * roll(22), map: roll.of(GAMES[game].maps), n, max, mod: roll(6) ? "" : roll.of(["ctf", "rune", "hh", "tf", "arena"]), pals: 0, fav, game, at: DAY };
}
// 1153 Quake servers, of which 324 are favorites, the ten of the picture in their place among them.
const quake = (() => {
  const roll = dice("Stomped"), ends = ["", " DM", " TF"], all = (words, n) => words.flatMap(w => ends.map(e => w + e)).slice(0, n);
  const fav = [...all(FIRST, 79).map(n => made(n, roll, "Quake", true)), ...REAL, ...all(LAST, 235).map(n => made(n, roll, "Quake", true))];
  const rest = [...FIRST, ...LAST].flatMap(w => [" CTF", " Rune", " 2", " 3", " Arena", " II", " Ctf 2", " Clan", " Net"].map(e => w + e)).slice(0, 829);
  return [...fav, ...rest.map(n => made(n, roll, "Quake", false))];
})();
const lists = new Map();
function serversOf(source) {
  if (source.game === "Quake" && source.name === "Stomped") return quake;
  if (!lists.has(source)) {
    const roll = dice(source.game + source.name), names = [...FIRST, ...LAST].filter(() => roll(3)).map(w => w + roll.of(["", " DM", " CTF", " Net", " 2"]));
    lists.set(source, names.map(n => made(n, roll, source.game, roll(3) === 0)));
  }
  return lists.get(source);
}

const tones = [0, 1, 2, 3, 4].map(i => [152, 326 + 17 * i]);
const TEAM = [["Candy&lollies", 17, 0], ["I.][[Hi!!!]][.I", 18, 1], ["Boomer", 11, 3], ["Mista_Twista", 0, 2], ["ben", 1, 4]].map(([name, frags, id], i) => ({ name, frags, id, tone: i }));
const NICKS = "Zed,Gibbler,Railgunner,Dr. Frag,Sparky,NailBiter,Ogre_Boy,Shub,Camper,Lag Monster,Trigger,Mr. Pink,Vore,Grunt,Skid,Toast,Nine,Axeman,HeadHunter,Duke,Moe,Cujo,Rocket Rick,Newbie,Static,Phantom,Blitz,Wizard,Fiend,Kermit".split(",");
function playersOf(s) {
  if (s.art === 5 && s.n === 5) return TEAM;
  const roll = dice(s.name), left = [...NICKS];
  return Array.from({ length: s.n }, (_, i) => ({ name: left.splice(roll(left.length), 1)[0] || "player", frags: roll(30), id: i, tone: roll(5) }));
}
function rulesOf(s) {
  if (s.art === 5) return [["fraglimit", "30"], ["noexit", "3"], ["sv_friction", "4"], ["sv_gravity", "800"], ["sv_maxspeed", "320"], ["teamplay", "1024?FVF"], ["timelimit", "0"]];
  const roll = dice(s.name + "rules");
  if (s.game === "Quake2") return [["cheats", "0"], ["deathmatch", "1"], ["dmflags", String(roll(1024))], ["fraglimit", roll.of(["20", "30", "50"])], ["gamename", s.mod || "baseq2"], ["maxclients", String(s.max)], ["protocol", "34"], ["timelimit", roll.of(["0", "15", "20"])], ["version", "3.14 x86"]];
  return [["fraglimit", roll.of(["0", "20", "30", "50"])], ["noexit", roll.of(["0", "1", "2"])], ["sv_friction", "4"], ["sv_gravity", roll(8) ? "800" : "100"], ["sv_maxspeed", "320"], ["teamplay", s.mod === "ctf" ? "1" : "0"], ["timelimit", roll.of(["0", "15", "20", "30"])]];
}

// MARK: The three lists
const FILTERS = { "All Servers": () => true, Favorites: s => s.fav, "Not Empty": s => s.n > 0, "Not Full": s => s.n < s.max, "With Buddies": s => s.pals > 0 };
let source = tree[0].of[1], filter = "Favorites", sortBy = 0, down = false;
const COLS = [["Server Name", 143, s => low(s.name)], ["Ping", 37, s => s.ping], ["Map", 120, s => s.map], ["Players", 59, s => s.n], ["Game", 49, s => s.mod], ["Buddies", 54, s => s.pals], ["Last Update", 85, s => s.at], ["Last Played", 67, s => s.played || ""]];
const DATA = [s => s.name, s => String(s.ping), s => s.map, s => `${s.n}/${s.max}`, s => s.mod, s => String(s.pals), s => s.at, s => s.played || "Not yet"];
const visible = () => source.fresh ? serversOf(source).filter(FILTERS[filter]).sort((a, b) => (down ? -1 : 1) * order(COLS[sortBy][2](a), COLS[sortBy][2](b)) || order(low(a.name), low(b.name))) : [];
const cell = (text, width, cls = "") => el("span", { className: cls, style: `width:${width}px` }, text);
function art(s) {   // the buddies' dots and the yellow one of an empty server, then the game's symbol
  if (s.art !== undefined) return [piece(150, 112 + 17 * s.art, 39, 17)];
  const [x, y, w, h] = GAMES[s.game].icon;
  return s.game === "Quake" ? [s.n ? el("span", { style: "width:22px" }) : piece(150, 129, 22, 17), piece(172, 129, 17, 17)]
    : [el("span", { style: "width:23px;position:relative" }, s.n ? null : piece(168, 139, 7, 7, "position:absolute;left:15px;top:10px")), piece(x, y, w, h, `margin-right:${16 - w}px;filter:brightness(1.34)`)];
}
const servers = list($("#servers").lastElementChild, {
  keep: true, rows: visible,
  draw: s => [...art(s), el("span", { className: "name", style: "width:103px;margin-right:1px" }, fit(s.name, 102)), ...COLS.slice(1).map(([, w], i) => cell(fit(DATA[i + 1](s), w - 10), w))],
  pick: detail, open: () => launch(), del: () => remove(),
  menu: s => s ? [["&Launch Game and Join", launch], ["&Observe", () => launch("observe")], null, ["&Refresh Selected Server", () => refresh([s])], ["&Copy Server Info", copy], ["&Delete Server", remove]] : null,
});
const players = list($("#players").lastElementChild, {
  keep: true, rows: () => servers.row ? playersOf(servers.row) : [],
  draw: p => [piece(...tones[p.tone], 32, 16, "margin-left:2px;margin-right:1px"), cell(fit(p.name, 110), 115, "name"), cell(p.frags, 37, "num"), cell("", 63), el("span", { style: "width:57px;padding-left:20px" }, p.id)],
});
const rules = list($("#rules").lastElementChild, { keep: true, rows: () => servers.row ? rulesOf(servers.row) : [], draw: ([a, b]) => [cell(a, 70), cell(b, 76, "num")] });
function detail() { players.show(); rules.show(); }
function heads() {
  $("#servers .heads").replaceChildren(...COLS.flatMap(([name, w], i) => {
    const b = el("button", { style: `width:${i === 4 ? 47 : w}px`, tabIndex: -1, onclick: () => { down = sortBy === i && !down; sortBy = i; heads(); servers.show(); } }, name + (sortBy === i ? down ? " 1<" : " 1>" : ""));
    return i === 4 ? [b, el("span", { style: "width:2px" })] : [b];
  }));
  $("#players .heads").replaceChildren(...[["Player Name", 150], ["Frags", 38, 4], ["Ping", 63, 4], ["User ID", 56]].map(([n, w, right]) => el("span", { style: `width:${w}px;padding:2px ${right || 0}px 0 ${right ? 0 : 7}px;text-align:${right ? "right" : "left"}` }, n)));
  $("#rules .heads").replaceChildren(...[["Rule", 70], ["Value", 79]].map(([n, w]) => el("span", { style: `width:${w}px;padding:2px 0 0 ${n === "Value" ? 8 : 7}px` }, n)));
}
const say = t => $("#status").textContent = t;
const visibleNow = n => `, ${servers.rows.length} are visible.`;
function tell98(n, secs) { say(`${n} servers refreshed [ ${secs.toFixed(3)} secs,  ${(n / secs).toFixed(3)} / sec]${visibleNow()}`); }

// MARK: Sources
const treeBox = $("#tree");
let flat = [];
function paintTree() {
  flat = tree.flatMap(g => [g, ...(g.open ? g.of : [])]);
  treeBox.replaceChildren(...flat.map(x => {
    if (x.of) { const [a, b, w, h] = GAMES[x.name].icon; return el("div", { role: "treeitem", "aria-expanded": !!x.open }, piece(...(x.open ? [6, 71] : [6, 191]), 17, 16, "left:2px;top:2px"), piece(a, b, w, h, `left:20px;top:${x.name === "Hexen2" ? 3 : 2}px`), x.name); }
    const [a, b] = x.on ? [24, 112] : x.fresh ? [23, 91] : [24, 131];
    return el("div", { role: "treeitem", "aria-level": 2, "aria-selected": x.on, className: (x.on ? "on" : "") + (x === source ? " now" : "") }, piece(a, b, 16, 16, x.on ? "left:20px;top:3px" : x.fresh ? "left:19px;top:2px" : "left:20px;top:2px"), x.name);
  }));
}
async function choose(x) {
  if (x.of) { x.open = !x.open; return paintTree(); }
  for (const g of tree) for (const s of g.of) s.on = s === x;
  source = x; paintTree(); servers.show(); detail();
  if (!x.fresh) await updateSource(); else say(`${serversOf(x).length} servers in memory${visibleNow()}`);
}
async function updateSource() {
  const x = source;
  say(`Updating ${x.game}/${x.name}...`);
  await wait(700);
  x.fresh = true;
  paintTree();
  if (x === source) { servers.show(); detail(); say(`${serversOf(x).length} servers in memory${visibleNow()}`); }
}
treeBox.onmousedown = e => { const i = [...treeBox.children].indexOf(e.target.closest("#tree>div")); if (i >= 0) choose(flat[i]); };
treeBox.onkeydown = e => {
  const i = flat.indexOf(source), by = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (!by) return;
  e.preventDefault();
  for (let j = i + by; flat[j]; j += by) if (!flat[j].of) return choose(flat[j]);
};

// MARK: Commands
const need = () => servers.row || (message("GameSpy 3D", "Select a server first."), null);
async function refresh(some) {
  if (!some.length) return;
  const roll = dice(String(performance.now())), secs = .3 + some.length * .011 + roll(400) / 1000, row = servers.row;
  say(`Refreshing ${some.length} servers...`);
  await wait(Math.min(1500, 250 + some.length * 4));
  for (const s of some) {
    s.ping = Math.max(60, s.ping + roll(61) - 30); s.at = new Date().toString().slice(0, 24);
    if (roll(3) === 0 && s.art !== 5) s.n = Math.max(0, Math.min(s.max, s.n + roll(5) - 2));
  }
  servers.show(row); detail(); tell98(some.length, secs);
}
async function launch(how) {
  const s = need(); if (!s) return;
  if (s.n >= s.max && how !== "observe") return message("GameSpy 3D", `${s.name} is full (${s.n}/${s.max}).`, "!");
  if (await progress(how === "observe" ? "Observing" : "Launching " + s.game, [`Looking for ${s.name}...`, `Connecting to ${s.name}...`], 700)) {
    s.played = new Date().toString().slice(0, 24); servers.show(s);
    message("GameSpy 3D", `${s.name} does not answer.\n\nThis server list belongs to a simulated PC. To play, open the game on the desktop.`);
  }
}
async function remove() {
  const s = need(); if (!s) return;
  if (await message("GameSpy 3D", `Delete ${s.name} from the list?`, "?", ["&Yes", "&No"]) !== "Yes") return;
  const all = serversOf(source), i = servers.rows.indexOf(s);
  all.splice(all.indexOf(s), 1); servers.show(); servers.choose(Math.min(i, servers.rows.length - 1));
  say(`${all.length} servers in memory${visibleNow()}`);
}
async function add() {
  const name = el("input", { type: "text", style: "flex:1" }), port = el("input", { type: "text", value: source.game === "Quake2" ? "27910" : "26000", style: "width:60px" });
  if (!await dialog("Add Server", [field("Server Name:", name), field("Port:", port)], ["OK", "Cancel"], { width: 300, check: () => !!name.value.trim() })) return;
  const s = { ...made(name.value.trim(), dice(name.value), source.game, true), n: 0 };
  source.fresh = true; serversOf(source).push(s); paintTree(); servers.show(s); servers.choose(servers.rows.indexOf(s));
  say(`${s.name} added${visibleNow()}`);
}
async function findPlayer() {
  const box = el("input", { type: "text", style: "flex:1" });
  if (!await dialog("Find Player", [field("Player Name:", box)], ["&Find", "Cancel"], { width: 300, check: () => !!box.value.trim() })) return;
  const rows = servers.rows, from = rows.indexOf(servers.row) + 1, q = low(box.value.trim());
  const s = [...rows.slice(from), ...rows.slice(0, from)].find(s => playersOf(s).some(p => low(p.name).includes(q)));
  if (!s) return message("Find Player", `${box.value} is not on any of the visible servers.`);
  servers.choose(rows.indexOf(s));
  players.choose(players.rows.findIndex(p => low(p.name).includes(q)));
}
function copy() {
  const s = need(); if (!s) return;
  const t = el("textarea", { value: `${s.name}  ${s.game}  ${s.map}  ${s.n}/${s.max}  ping ${s.ping}` });
  document.body.append(t); t.select(); document.execCommand("copy"); t.remove(); say(`${s.name} copied to the clipboard.`);
}
function favorite() {
  const s = need(); if (!s) return;
  s.fav = !s.fav; say(`${s.name} is ${s.fav ? "now" : "no longer"} a favorite.`); if (filter === "Favorites") servers.show();
}
function info() {
  const s = need(); if (!s) return;
  message(s.name, `${s.game}${s.mod ? ", " + s.mod : ""}\nMap: ${s.map}\nPlayers: ${s.n} of ${s.max}\nPing: ${s.ping}\nLast update: ${s.at}`);
}
const idle = what => () => message("GameSpy 3D", `${what} has nothing to do on this simulated PC.`);
const setFilter = f => { filter = f; $("#filter .combo span").textContent = f; servers.show(); detail(); say(`${servers.rows.length} servers are visible.`); };
const all = () => refresh(servers.rows), about = () => message("About GameSpy 3D", "GameSpy 3D 2.08\n\nThe session of the program's own help file, on a simulated PC. No server is asked and nothing leaves your Mac.");
let watching = 0;
function monitor() {
  const s = need(); if (!s) return;
  if (watching) { clearInterval(watching); watching = 0; return say(`Stopped monitoring${visibleNow()}`); }
  watching = setInterval(() => refresh([s]), 3000); say(`Monitoring ${s.name}...`);
}

// The toolbar's buttons, at the places the help file gives for them.
const TOOLS = [["Print", 1, 21, idle("Print")], ["Copy Server Info", 23, 45, copy], ["Add Server", 46, 73, add], ["Delete Server", 73, 95, remove], ["Select First Server", 96, 118, () => servers.choose(0)], ["Launch Game and Join", 122, 146, () => launch()], ["Record Demo", 147, 169, idle("Record Demo")], ["Observe", 169, 192, () => launch("observe")], ["Keep Trying a Full Server", 193, 214, idle("Keep Trying")], ["Update This Source", 215, 240, () => updateSource()], ["Update All Sources", 242, 265, async () => { for (const g of tree) for (const s of g.of) s.fresh = true; await updateSource(); }], ["Refresh Selected Server", 267, 290, () => { const s = need(); if (s) refresh([s]); }], ["Refresh All Visible Servers", 291, 315, all], ["Monitor Server", 316, 338, monitor], ["Find Player", 340, 364, findPlayer], ["Favorite", 366, 388, favorite], ["Server Properties", 391, 416, info], ["Player Properties", 417, 439, () => { const p = players.row; message("Player Properties", p ? `${p.name}\nFrags: ${p.frags}\nUser ID: ${p.id}` : "Select a player first."); }], ["Chat", 440, 462, idle("Chat")], ["Games and Filters", 464, 488, idle("Games and Filters")], ["Options", 489, 511, idle("Options")], ["Help", 516, 540, about]];
$("#bar").append(piece(4, 42, 545, 25), ...TOOLS.map(([title, a, b, act]) => el("button", { title, "aria-label": title, style: `left:${a + 1}px;width:${b - a}px`, onclick: act })));
const drop = combo(filter, Object.keys(FILTERS), setFilter);
$("#filter").append(drop); drop.append(piece(274, 71, 15, 16, "position:absolute;left:4px;top:3px"));

const selected = () => { const s = need(); if (s) refresh([s]); };
menubar($("#menu"), {
  "&GameSpy": [["&Games and Filters...", idle("Games and Filters")], ["&Options...", idle("Options")], null, ["E&xit", () => tell("close")]],
  "&Server": [["&Launch Game and Join", () => launch(), { key: "Enter" }], ["&Observe", () => launch("observe")], null, ["&Add Server...", add, { key: "Ins" }], ["&Delete Server", remove, { key: "Del" }], ["&Favorite", favorite, { on: () => !!servers.row?.fav }], null, ["&Refresh Selected Server", selected, { key: "F5" }], ["Refresh All &Visible Servers", all, { key: "F6" }], null, ["&Properties", info]],
  "&View": [...COLS.slice(0, 6).map(([name], i) => ["By " + name, () => { sortBy = i; down = false; heads(); servers.show(); }, { on: () => sortBy === i }]), null, ...Object.keys(FILTERS).map(f => [f, () => setFilter(f), { on: () => filter === f }])],
  "&Tools": [["&Find Player...", findPlayer, { key: "F3" }], ["&Monitor Server", monitor, { on: () => !!watching }], ["&Update This Source", () => updateSource()]],
  "&Community": [["&Chat", idle("Chat")], ["&Buddies", () => setFilter("With Buddies")]],
  "&Help": [["&About GameSpy 3D", about]],
});
addEventListener("keydown", e => {
  if ($(".veil") || pops.length) return;
  const act = { F3: findPlayer, F5: selected, F6: all, Insert: add }[e.key];
  if (act) { e.preventDefault(); act(); }
});

document.fonts.load('11px "MS Sans Serif 8"').finally(() => {
  heads(); paintTree(); servers.show();
  const i = servers.rows.findIndex(s => s.art === 0);
  servers.choose(i + 5);
  $("#servers").scrollTop = i * 17;
  say("4 servers refreshed [ 6.603 secs,  0.606 / sec], 324 are visible.");
});
