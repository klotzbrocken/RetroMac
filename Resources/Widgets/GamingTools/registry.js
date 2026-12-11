// The simulated PC's registry as it stands before anyone edits it. An object is a key, a text a
// string value, a number a DWORD, an array a binary one; "" is a key's default value.
// It describes the PC of Sandra/hardware.js and the programs on its desktop. No serial numbers.
const SEED = (() => {
  const type = (name, icon, open) => ({ "": name, DefaultIcon: { "": icon }, shell: { open: { command: { "": open } } } });
  const gone = (name, cmd) => ({ DisplayName: name, UninstallString: cmd });
  const card = (name, maker, more) => ({ DeviceDesc: name, Mfg: maker, Class: "Display", ConfigFlags: [0, 0, 0, 0], ...more });
  // A part the user put in has no maker and no PCI numbers here: which ones it had, nobody typed.
  const own = part => PC[part] !== PC_STANDARD[part];
  const maker = name => /intel|pentium|celeron/i.test(name) ? "GenuineIntel" : /amd|athlon|duron|\bk6/i.test(name) ? "AuthenticAMD" : /cyrix/i.test(name) ? "CyrixInstead" : null;
  const unknown = (n, name, cls) => ({ [`VEN_0000&DEV_000${n}`]: { [`BUS_00&DEV_0${n}&FUNC_00`]: { DeviceDesc: name, Class: cls } } });
  const display = `${PC.display} ${PC.displayBus}`, voodoo = SLOTS.length > 0 && /3dfx|voodoo/i.test(PC.accelerator);
  const boards = item => Object.fromEntries(SLOTS.map((n, i) => [`BUS_00&DEV_${["09", "0A"][i]}&FUNC_00`, item(i)]));
  const user = {
    AppEvents: { Schemes: { "": ".Default", Apps: { ".Default": { ".Default": { ".Current": { "": "C:\\WINDOWS\\MEDIA\\DING.WAV" } }, SystemExit: { ".Current": { "": "C:\\WINDOWS\\MEDIA\\The Microsoft Sound.wav" } }, SystemStart: { ".Current": { "": "C:\\WINDOWS\\MEDIA\\The Microsoft Sound.wav" } } } } } },
    "Control Panel": {
      Appearance: { Current: "Windows Standard", Schemes: {} },
      Colors: { ActiveTitle: "0 0 128", GradientActiveTitle: "16 132 208", Background: "0 128 128", ButtonFace: "192 192 192", Hilight: "0 0 128", Window: "255 255 255" },
      Cursors: {}, Desktop: { DragFullWindows: "0", FontSmoothing: "0", MenuShowDelay: "400", ScreenSaveActive: "1", ScreenSaveTimeOut: "900", TileWallpaper: "0", Wallpaper: "", UserPreferencemask: [0xbe, 0, 0, 0], WindowMetrics: { MinAnimate: "1", "Shell Icon Size": "32" } },
      International: { Locale: "00000409" }, Mouse: { DoubleClickSpeed: "500", MouseSpeed: "1" },
    },
    "InstallLocationsMRU": { a: "D:\\", MRUList: "a" }, "keyboard layout": { preload: { 1: { "": "00000409" } } }, Network: {}, RemoteAccess: { Addresses: {}, Profile: {} },
    Software: {
      "Ahead": { "Nero - Burning Rom": { General: { SpeedIndex: 2, Simulation: 0, Write: 1 }, Recorder: { Speed: 600 } } },
      "Blizzard Entertainment": { Starcraft: { "Intro": [1, 0, 0, 0], "Gamma": 100, speed: 4, "music volume": 50 } },
      "GameSpy": { "GameSpy 3D": { Profile: "Zob The Slayer", Filter: "Favorites", "Max Pings": 10, "Timeout": 1000 } },
      Microsoft: {
        "Internet Explorer": { Main: { "Start Page": "about:blank", Show_ToolBar: "yes", "Window Title": "Microsoft Internet Explorer" }, TypedURLs: {} },
        RegEdt32: {}, Notepad: {},
        Windows: { CurrentVersion: {
          Explorer: { "Shell Folders": { Desktop: "C:\\WINDOWS\\Desktop", Favorites: "C:\\WINDOWS\\Favorites", Personal: "C:\\My Documents", Programs: "C:\\WINDOWS\\Start Menu\\Programs", Recent: "C:\\WINDOWS\\Recent", SendTo: "C:\\WINDOWS\\SendTo", "Start Menu": "C:\\WINDOWS\\Start Menu" }, RunMRU: { a: "regedit\\1", b: "dxdiag\\1", c: "winipcfg\\1", MRUList: "abc" }, RecentDocs: {} },
          Policies: { Explorer: { NoDriveTypeAutoRun: [0x95, 0, 0, 0] } }, Run: {}, Telephony: {},
        } },
      },
      Netscape: { "Netscape Navigator": { Main: { "Home Page": "about:blank" } } },
      Nullsoft: { Winamp: { "": "C:\\Program Files\\Winamp" } },
      SiSoftware: { Sandra: { "Splash Screen": 1, Wizard: 0 } },
      Valve: { "Half-Life": { Settings: { EngineD3D: 0, EngineDLL: voodoo ? "3dfxgl.dll" : "opengl32.dll", ScreenWidth: 1024, ScreenHeight: 768, User: "Player" } } },
    },
  };
  return {
    HKEY_LOCAL_MACHINE: {
      Config: { "0001": { Display: { Settings: { BitsPerPixel: "16", Resolution: "1024,768", "fonts.fon": "vgasys.fon" } }, Enum: {}, System: { CurrentControlSet: { Control: { Print: { Printers: {} } } } } } },
      Driver: {},
      Enum: {
        BIOS: { "*PNP0501": { "0D": { DeviceDesc: "Communications Port", Class: "Ports", PORTNAME: "COM1" } }, "*PNP0303": { "09": { DeviceDesc: "Standard 101/102-Key or Microsoft Natural Keyboard", Class: "Keyboard" } } },
        FLOP: { GENERIC_NEC__FLOPPY_DISK_: { "ROOT&*PNP0700&0": { DeviceDesc: "GENERIC NEC FLOPPY DISK", Class: "DiskDrive", CurrentDriveLetterAssignment: "A", Removable: [1] } } },
        Gameport: { "*PNPB02F": { "0": { DeviceDesc: "Gameport Joystick", Class: "MEDIA" } } },
        PCI: {
          ...(own("display") || own("displayBus") ? unknown(1, display, "Display") : { "VEN_102B&DEV_051F": { "BUS_01&DEV_05&FUNC_00": card(display, "Matrox Graphics Inc.", { Driver: "Display\\0000" }) } }),
          ...(!SLOTS.length ? {} : own("accelerator") ? { "VEN_0000&DEV_0002": boards(() => ({ DeviceDesc: PC.accelerator, Class: "MEDIA" })) }
            : { "VEN_121A&DEV_0002": boards(i => card("3Dfx Voodoo2 Accelerator", "3dfx Interactive, Inc.", { Class: "MEDIA", Driver: "3dfx\\000" + i })) }),
          ...(own("sound") ? unknown(3, PC.sound, "MEDIA") : { "VEN_1102&DEV_0002": { "BUS_00&DEV_0B&FUNC_00": { DeviceDesc: "Creative SB Live!", Mfg: "Creative", Class: "MEDIA" } } }),
          ...(own("chipset") ? unknown(4, brief(PC.chipset) + " Processor to PCI Controller", "System")
            : { "VEN_1022&DEV_7006": { "BUS_00&DEV_00&FUNC_00": { DeviceDesc: "AMD-751 Processor to PCI Controller", Mfg: "Advanced Micro Devices", Class: "System" } } }),
        },
        SCSI: { "ATAPI___CD-RW": { "0": { DeviceDesc: own("burner") ? PC.burner : "ATAPI CD-RW", Class: "CDROM", CurrentDriveLetterAssignment: "D" } } },
        ESDI: { GENERIC_IDE__DISK_TYPE80_: { "MF&CHILD0000": { DeviceDesc: "GENERIC IDE DISK TYPE80", Class: "DiskDrive", CurrentDriveLetterAssignment: "C", DMACurrentlyUsed: [1] } } },
      },
      hardware: { DESCRIPTION: { System: { CentralProcessor: { "0": own("cpu") ? { "": brief(PC.cpu), ...(maker(PC.cpu) && { VendorIdentifier: maker(PC.cpu) }) } : { "": "AMD Athlon(tm) Processor", Identifier: "x86 Family 6 Model 1 Stepping 2", VendorIdentifier: "AuthenticAMD" } }, FloatingPointProcessor: { "0": {} }, MultifunctionAdapter: {} } }, devicemap: { serialcomm: { COM1: "COM1" } } },
      Network: { Logon: { PrimaryProvider: "Microsoft Network", username: "Player" } },
      Security: { Provider: { Platform_Type: [0] } },
      Software: {
        ...(voodoo && { "3Dfx Interactive": { [PC.accelerator.replace(/^3dfx /i, "")]: { Glide: { FX_GLIDE_SWAPINTERVAL: "0", ...(!own("accelerator") && { SSTV2_GRXCLK: "90", SSTV2_REFRESH_800x600: "85" }), SST_SLI_DETECT: SLOTS.length > 1 ? "1" : "0" }, D3D: {} } } }),
        Ahead: { "Nero - Burning Rom": { Info: { Version: "4.0.7.8" } } },
        "Blizzard Entertainment": { Archives: {}, Starcraft: { InstallPath: "C:\\Games\\Starcraft", Program: "C:\\Games\\Starcraft\\Starcraft.exe" }, Diablo: { InstallPath: "C:\\Games\\Diablo" } },
        CLASSES: {
          ".bat": { "": "batfile" }, ".bmp": { "": "Paint.Picture", "Content Type": "image/bmp" }, ".exe": { "": "exefile", "Content Type": "application/x-msdownload" }, ".htm": { "": "htmlfile", "Content Type": "text/html" },
          ".mp3": { "": "Winamp.File" }, ".nri": { "": "NeroISO_Document" }, ".reg": { "": "regfile" }, ".txt": { "": "txtfile", "Content Type": "text/plain" }, ".wav": { "": "SoundRec", "Content Type": "audio/wav" },
          batfile: type("MS-DOS Batch File", "C:\\WINDOWS\\SYSTEM\\shell32.dll,-153", '"%1" %*'), CLSID: { "{20D04FE0-3AEA-1069-A2D8-08002B30309D}": { "": "My Computer", DefaultIcon: { "": "explorer.exe,0" } }, "{645FF040-5081-101B-9F08-00AA002F954E}": { "": "Recycle Bin", DefaultIcon: { "": "C:\\WINDOWS\\SYSTEM\\shell32.dll,31" } } },
          exefile: type("Application", "%1", '"%1" %*'), NeroISO_Document: type("Nero ISO Compilation", "C:\\Program Files\\ahead\\Nero\\NERO.EXE,1", '"C:\\Program Files\\ahead\\Nero\\NERO.EXE" "%1"'),
          regfile: type("Registration Entries", "C:\\WINDOWS\\regedit.exe,1", 'regedit.exe "%1"'), txtfile: type("Text Document", "C:\\WINDOWS\\SYSTEM\\shell32.dll,-152", "C:\\WINDOWS\\NOTEPAD.EXE %1"), "Winamp.File": type("Winamp media file", "C:\\Program Files\\Winamp\\Winamp.exe,1", '"C:\\Program Files\\Winamp\\Winamp.exe" "%1"'),
        },
        "Electronic Arts": {}, Intel: {},
        "LucasArts Entertainment Company LLC": { "X-Wing Alliance": { "v1.0": { "Install Path": "C:\\Games\\XWA", "CD Path": "D:\\" } } },
        Microsoft: {
          Active: {}, DirectDraw: { EmulationOnly: 0 }, Direct3D: { Drivers: SLOTS.length ? { [PC.accelerator]: { Description: PC.accelerator + " Direct3D HAL" } } : { [PC.display]: { Description: PC.display + " Direct3D HAL" } } }, DirectX: { Version: "4.07.00.0700", InstalledVersion: [0, 0, 0, 7, 0, 0, 0, 0] },
          Games: { "Age of Empires": { "1.00": { InstallationDirectory: "C:\\Games\\Age of Empires", LangID: 9, Launched: "1" } } },
          "Internet Explorer": { Version: "5.00.2614.3500" },
          Windows: { CurrentVersion: {
            "": "", CommonFilesDir: "C:\\Program Files\\Common Files", DevicePath: "C:\\WINDOWS\\INF", FirstInstallDateTime: [0x2f, 0x8a, 0x6d, 0x27], OldWinVer: "", ProductName: "Microsoft Windows 98", ProgramFilesDir: "C:\\Program Files", RegisteredOrganization: "", RegisteredOwner: "Player", SubVersionNumber: " A ", Version: "Windows 98", VersionNumber: "4.10.2222", SystemRoot: "C:\\WINDOWS",
            Applets: { Defrag: { Settings: { DisableScreenSaver: "YES" } } }, Explorer: { Tips: { 0: "Welcome" } }, Fonts: { "Arial (TrueType)": "ARIAL.TTF", "MS Sans Serif 8,10,12,14,18,24": "SSERIFE.FON", "Tahoma (TrueType)": "TAHOMA.TTF", "Verdana (TrueType)": "VERDANA.TTF" },
            Run: { ScanRegistry: "C:\\WINDOWS\\scanregw.exe /autorun", TaskMonitor: "C:\\WINDOWS\\taskmon.exe", SystemTray: "SysTray.Exe", LoadPowerProfile: "Rundll32.exe powrprof.dll,LoadCurrentPwrScheme", "Norton CrashGuard Monitor": "C:\\Program Files\\Norton Utilities\\CGMENU.EXE" },
            RunOnce: {}, RunServices: { LoadPowerProfile: "Rundll32.exe powrprof.dll,LoadCurrentPwrScheme", SchedulingAgent: "mstask.exe" },
            Uninstall: { "GameSpy 3D": gone("GameSpy 3D", "C:\\PROGRA~1\\GAMESPY\\UNWISE.EXE C:\\PROGRA~1\\GAMESPY\\INSTALL.LOG"), "Half-Life": gone("Half-Life", "C:\\WINDOWS\\IsUninst.exe -fC:\\Games\\Half-Life\\Uninst.isu"), "Nero - Burning Rom!UninstallKey": gone("Nero - Burning Rom", "C:\\WINDOWS\\UNNERO.EXE"), "Norton Utilities": gone("Norton Utilities 3.0 for Windows", "C:\\WINDOWS\\IsUninst.exe"), "Quake II": gone("Quake II", "C:\\WINDOWS\\IsUninst.exe -fC:\\Games\\Quake2\\Uninst.isu"), Starcraft: gone("Starcraft", "C:\\WINDOWS\\SCunin.exe"), Winamp: gone("Winamp (remove only)", '"C:\\Program Files\\Winamp\\UninstWA.exe"') },
            Setup: { BootDir: "C:\\", SourcePath: "C:\\WINDOWS\\OPTIONS\\CABS\\", SetupFlags: [1, 4, 0, 0] },
          } },
        },
        Netscape: { "Netscape Navigator": { "CurrentVersion": "4.7 (en)", "4.7 (en)": { Main: { "Install Directory": "C:\\Program Files\\Netscape\\Communicator" } } } },
        SiSoftware: { Sandra: { Version: "5.30.99.8" } },
        Symantec: { "Norton Utilities": { Version: "3.0", "Program Directory": "C:\\Program Files\\Norton Utilities" }, SymEvent: {} },
        Valve: { "Half-Life": { InstallPath: "C:\\Games\\Half-Life", Version: "1.0.1.3" } },
        Westwood: { "Tiberian Sun": { InstallPath: "C:\\Games\\SUN\\SUN.EXE", Name: "Tiberian Sun", Version: 0x10003 } },
      },
      System: { CurrentControlSet: { Control: { "Current User": "Player", ComputerName: { ComputerName: { ComputerName: "GAMING-PC" } }, FileSystem: { NameCache: [0xa9, 0x0a, 0, 0], PathCache: [0x20, 0, 0, 0], ReadAheadThreshold: [0, 0, 1, 0], Win31FileSystem: [0] }, Shutdown: { FastReboot: "0" }, TimeZoneInformation: { StandardName: "GMT Standard Time" } }, Services: { Class: { Display: { "0000": { DriverDesc: display, ...(!own("display") && { ProviderName: "Matrox Graphics Inc." }) } }, CDROM: {}, Modem: {} }, VxD: { VCACHE: {}, VMM: {} }, Winsock2: { Parameters: {} } } } },
    },
    HKEY_USERS: { ".DEFAULT": user },
    HKEY_DYN_DATA: { "Config Manager": { Enum: { C1172C60: { Allocation: [], HardWareKey: "HTREE\\ROOT\\0", Problem: [0, 0, 0, 0], Status: [0x4f, 0x6a, 0, 0] } } }, PerfStats: { StartStat: {}, StatData: { "KERNEL\\CPUUsage": [3, 0, 0, 0], "KERNEL\\Threads": [0x47, 0, 0, 0], "VMM\\cpgFree": [0x10, 0x8c, 0, 0] }, StopStat: {} } },
  };
})();
