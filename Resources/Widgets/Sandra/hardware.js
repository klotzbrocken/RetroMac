// The hardware of the Windows Gaming PC 99, which SiSoft Sandra, Norton Utilities and Regedit all read,
// so no two of them can differ, on any Mac.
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
const PC_STANDARD = { ...PC };
for (const [k, v] of Object.entries(globalThis.HARDWARE || {})) {
  if (typeof PC[k] === "string" && v.trim()) PC[k] = v.trim();
  if (typeof PC[k] === "number" && (v > 0 || v === "0" && k === "accelerators")) PC[k] = +v;
}
PC.modules = Math.min(PC.modules, 4);
const SLOTS = [1, 2].slice(0, PC.accelerators);
const diskGB = (PC.diskMB * 1e6 / 2 ** 30).toFixed(2) + " GB";
/** A part without its code name: "AMD Athlon" of "AMD Athlon (K7 “Pluto”)". */
const brief = s => s.replace(/ *(\([^)]*\)|“[^”]*”)/g, "").trim() || s;
