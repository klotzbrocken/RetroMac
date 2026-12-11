// The hardware profile of the Windows Gaming PC 99 and Sandra's 46 modules, in the original's order.
// Every module takes its values from PC, so no two of them can differ, on any Mac.
// RetroMac's settings change it through window.HARDWARE: texts by these names, for a number its digits.
const PC = {
  os: "Windows 98 Second Edition", osVersion: "4.10.2222 A", shell: "English", directx: "7.0",
  cpu: "AMD Athlon (K7 “Pluto”)", slot: "Slot A", speed: 750, clock: 100, bus: "EV6, 200 MT/s",
  board: "MSI MS-6191", chipset: "AMD-750 “Irongate”", bios: "Unknown",
  modules: 2, moduleSize: 128, moduleClass: "PC133", memoryClock: 100,
  display: "Matrox Millennium II", displayBus: "AGP", displayMemory: "4 MB WRAM", mode: "1024 × 768, High Color (16 bit)",
  accelerators: 2, accelerator: "3dfx Voodoo2", acceleratorMemory: 12,
  sound: "Creative Sound Blaster Live!", soundChip: "EMU10K1", soundSlot: 3, onboard: "ES1373",
  disk: "Maxtor DiamondMax 40 94098U8", diskMB: 40980, diskBus: "Ultra ATA/66", rpm: "5,400 rpm", fs: "FAT32",
  floppy: "3½″ floppy disk drive", burner: "ATAPI CD-RW drive",
};
for (const [k, v] of Object.entries(globalThis.HARDWARE || {})) {
  if (typeof PC[k] === "string" && v.trim()) PC[k] = v.trim();
  if (typeof PC[k] === "number" && (v > 0 || v === "0" && k === "accelerators")) PC[k] = +v;
}
PC.modules = Math.min(PC.modules, 4);
const SLOTS = [1, 2].slice(0, PC.accelerators);
const mhz = PC.speed + " MHz", memoryMode = `${PC.memoryClock} MHz (PC${PC.memoryClock})`, ram = PC.modules * PC.moduleSize + " MB";
const diskGB = (PC.diskMB * 1e6 / 2 ** 30).toFixed(2) + " GB (binary)", diskMB = PC.diskMB.toLocaleString("en-US") + " MB (decimal)";
const slotOf = n => "PCI slot " + n, sli = SLOTS.length > 1 ? [["Scan-Line Interleave", "Enabled"]] : [];
const display = PC.display + " " + PC.displayBus;
const cards = SLOTS.map((n, i) => ["3D accelerator " + (i + 1), `${PC.accelerator}, ${PC.acceleratorMemory} MB, ${slotOf(n)}`]);

// A row with a name alone heads the rows under it.
const DETAILS = {
  "System Summary": [["Operating system", `${PC.os} (${PC.osVersion})`], ["Processor", `${PC.cpu}, ${mhz}, ${PC.slot}`],
    ["Mainboard", `${PC.board}, ${PC.chipset}`], ["Memory", `${ram} SDRAM at ${PC.memoryClock} MHz`],
    ["Primary display", `${display}, ${PC.displayMemory}`], ...cards, ...sli,
    ["Sound card", `${PC.sound}, ${slotOf(PC.soundSlot)}`], ["Drive A:", PC.floppy], ["Drive C:", `${PC.disk}, ${diskMB}`], ["Drive D:", PC.burner]],
  "Mainboard Information": [["Mainboard", PC.board], ["Chipset", PC.chipset], ["Processor slot", `${PC.slot}, ${PC.cpu}`],
    ["Expansion slots"], [PC.displayBus, display], ...SLOTS.map(n => ["PCI " + n, PC.accelerator]), ["PCI " + PC.soundSlot, PC.sound],
    ["On board"], ["Audio " + PC.onboard, "Disabled"]],
  "CPU & BIOS Information": [["Processor", PC.cpu], ["Speed", mhz], ["Multiplier", +(PC.speed / PC.clock).toFixed(2) + "×"], ["Reference clock", PC.clock + " MHz"],
    ["Processor bus", PC.bus], ["Connection", PC.slot], ["BIOS"], ["BIOS version", PC.bios]],
  "Video System Information": [["Windows display"], ["Adapter", PC.display], ["Bus", PC.displayBus], ["Video memory", PC.displayMemory], ["Desktop", PC.mode],
    ...SLOTS.flatMap((n, i) => [["3D accelerator " + (i + 1)], ["Adapter", PC.accelerator], ["Bus", slotOf(n)], ["Memory", PC.acceleratorMemory + " MB on this card"]]),
    ...(sli.length ? [["Both accelerators"], ...sli, ["Textures", "Held by each card for itself"], ["Picture", "Passed through from the Windows display"]] : [])],
  "Windows Memory Information": [["Total memory", ram], ["Memory clock", memoryMode],
    ...Array.from({ length: PC.modules }, (_, i) => [["Module " + (i + 1)], ["Capacity", PC.moduleSize + " MB SDRAM"], ["Rated class", PC.moduleClass], ["Running at", memoryMode]]).flat()],
  "Drives Information": [["Drive A:"], ["Type", PC.floppy], ["Drive C:"], ["Model", PC.disk], ["Manufacturer’s capacity", diskMB], ["Size before formatting", diskGB],
    ["File system", PC.fs], ["Interface", PC.diskBus], ["Speed", PC.rpm], ["Drive D:"], ["Type", PC.burner]],
  "Sound Card Information": [["Sound card", PC.sound], ["Chip", PC.soundChip], ["Bus", slotOf(PC.soundSlot)], ["Game port", "Joystick"], ["On-board audio " + PC.onboard, "Disabled"]],
  "DirectX Information": [["DirectX version", PC.directx], ["Display", display], ...cards, ...sli, ["Sound", PC.sound], ["Input", "Joystick at the game port"]],
  "Network Information": [["Connection", "Offline"], ["PCI network adapter", "None"]],
  "Windows Information": [["Operating system", PC.os], ["Version", PC.osVersion], ["Language", PC.shell], ["DirectX version", PC.directx]],
};
const NAMES = ["Add New Module Wizard", "System Summary", "Mainboard Information", "CPU & BIOS Information", "APM & ACPI Information",
  "Video System Information", "Windows Memory Information", "DOS Memory Information", "Drives Information", "Ports Information",
  "Keyboard Information", "Mouse Information", "Sound Card Information", "Printer Information", "MCI Devices Information", "Windows Information",
  "WinSock Information", "Processes Information", "OLE Information", "DirectX Information", "Network Information", "Font Information",
  "CMOS Information", "CPU Benchmark", "CPU Multi-Media Benchmark", "Drives Benchmark", "CD-ROM/DVD Benchmark", "Memory Benchmark",
  "Network Benchmark", "CMOS Dump", "Hardware IRQ Settings", "Protected Mode Interrupt Handlers", "Real Mode Int Handlers", "DMA Settings",
  "I/O Settings", "Memory Resources", "Plug & Play Enumerator", "System.ini", "Win.ini", "Boot.ini", "AutoExec.nt", "Config.nt",
  "Environment Variables", "WebUpdate Wizard", "Performance Tune-up Wizard", "Create a Report Wizard"];
const MODULES = NAMES.map(name => ({ name, benchmark: name.endsWith("Benchmark"), rows: DETAILS[name] }));
