import XCTest
import JavaScriptCore
import WebKit
@testable import RetroMac

/// The Windows Gaming PC 99 (LASTENHEFT-GAMING-PC-1999, chapter 6).
final class GamingPCTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private static func sandra(_ file: String) throws -> String { try String(contentsOf: resources.appendingPathComponent("Widgets/Sandra/" + file), encoding: .utf8) }
    private func theme() throws -> ThemeBundle {
        try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/GamingPC1999.retromactheme"), isBuiltIn: true)
    }

    func testDesktopCarriesTheSpecifiedLinksAndItsDummiesOpenNothing() throws {
        let t = try theme(), icons = t.config.desktopIcons ?? []
        XCTAssertEqual(icons.filter { $0.gridX == 0 }.map(\.name), ["My Computer", "My Documents", "Network Neighborhood", "Recycle Bin"])
        XCTAssertEqual(icons.filter { $0.gridX == 1 }.map(\.name), ["GLQuake", "Quake II", "Half-Life", "Age of Empires", "StarCraft", "Diablo",
                                                                    "The Curse of Monkey Island", "X-Wing Alliance", "Command & Conquer: Tiberian Sun"])
        XCTAssertEqual(icons.filter { $0.gridX == 2 }.map(\.name), ["Tweak UI", "Norton Commander", "Norton Utilities 3.0", "GameSpy 3D",
                                                                    "Nero Burning ROM", "Winamp", "Netscape Communicator 4", "Regedit", "SiSoft Sandra"])
        XCTAssertEqual(t.config.finder, "explorer", "My Computer and My Documents open 98's Explorer")
        XCTAssertEqual(icons.filter { $0.type == "sandra" }.map(\.name), ["SiSoft Sandra"])
        for e in icons {
            XCTAssertNotNil(t.iconResource(e.icon), e.icon)
            XCTAssertEqual(DesktopIconsController.isShortcut(e), e.gridX != 0, "only links carry the arrow: \(e.name)")
            // Nothing a dummy could hand on: no address, path, program or argument, and a type nothing opens.
            if e.gridX == 0, e.name != "Recycle Bin" {
                XCTAssertTrue(["folder", "network"].contains(e.type), "opens the Mac's: \(e.name)")
            } else if ["game", "hubapp", "tool"].contains(e.type) {
                let id = try XCTUnwrap(e.args?.first, e.name)
                switch e.type {
                case "game": XCTAssertTrue(id == "starcraft" || InternetArchive.title(id: id) != nil || GamePorts.all.contains { $0.id == id }, id)
                case "hubapp": XCTAssertTrue(AppCatalog.catalogue.contains { $0.id == id }, id)
                default: XCTAssertNotNil(GamingTool(rawValue: id), id)
                }
            } else if e.type != "sandra" {
                XCTAssertTrue(["object", "shortcut", "unported"].contains(e.type), e.name)
                XCTAssertTrue(e.url == nil && e.path == nil && e.bundleID == nil && e.args == nil, e.name)
                DesktopLauncher.launch(e)
            }
        }
        XCTAssertEqual(icons.filter { $0.type == "game" }.count, 8)
        XCTAssertEqual(icons.filter { $0.type == "unported" }.map(\.name), ["Age of Empires"])
        XCTAssertEqual(icons.filter { $0.type == "shortcut" }.map(\.name), [])
        XCTAssertEqual(icons.first { $0.name.hasPrefix("Netscape") }?.args, ["reframe", "--theme=netscape"])
        XCTAssertEqual(Set(icons.filter { $0.type == "tool" }.compactMap { $0.args?.first }), Set(GamingTool.allCases.map(\.rawValue)))
        XCTAssertEqual(JohnnyCastaway.desktopEntry(themeID: t.stableID)?.name, nil, "nobody else's icons")
        XCTAssertNil(AppCatalog.stressExeEntry(themeID: t.stableID))
    }

    /// The tools say whose PC they show and load nothing from elsewhere; Tweak UI alone is a picture.
    func testToolPagesStayOnTheSimulatedPC() throws {
        let dir = Self.resources.appendingPathComponent("Widgets/GamingTools"), t = try theme()
        for tool in GamingTool.allCases {
            let html = try String(contentsOf: dir.appendingPathComponent("\(tool.rawValue).html"), encoding: .utf8)
            XCTAssertTrue(html.contains("simulated PC"), tool.rawValue)
            XCTAssertTrue(html.contains(tool == .tweakUI ? "role=\"img\"" : "role=\"application\""), tool.rawValue)
            if tool == .tweakUI { for s in ["<button", "<input", "<a ", "tabindex", "onclick"] { XCTAssertFalse(html.contains(s), s) } }
            XCTAssertNotNil(t.iconResource(tool.icon), tool.icon)
        }
        for f in try FileManager.default.contentsOfDirectory(atPath: dir.path) where ["html", "js", "css"].contains((f as NSString).pathExtension) {
            let text = try String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8)
            for s in ["http", "fetch(", "XMLHttpRequest"] { XCTAssertFalse(text.contains(s), "\(f): \(s)") }
        }
    }

    /// One of the pages, off screen, with a storage of its own.
    @MainActor private func page(_ tool: GamingTool, store: WKWebsiteDataStore, hardware: [String: String] = [:]) async throws -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = store
        if [.nortonUtilities, .regedit].contains(tool) {
            let script = try XCTUnwrap(SandraController.hardwareScript(hardware)) + "\n" + Self.sandra("hardware.js")
            c.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let w = WKWebView(frame: NSRect(x: 0, y: 0, width: tool.size.width, height: tool.size.height), configuration: c)
        let root = Self.resources.appendingPathComponent("Widgets/GamingTools")
        w.loadFileURL(root.appendingPathComponent("\(tool.rawValue).html"), allowingReadAccessTo: root)
        for _ in 0..<100 where w.isLoading || w.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        return w
    }
    @MainActor @discardableResult private func run(_ w: WKWebView, _ js: String) async throws -> String? {
        try await w.callAsyncJavaScript("const pause = () => new Promise(r => setTimeout(r, 20)); const ok = async t => { [...document.querySelectorAll('.dlg footer button')].find(b => b.textContent === t).click(); await pause(); }; \(js)",
                                        contentWorld: .page) as? String
    }

    /// Keys and values are created, changed, renamed and deleted, the six roots share what they
    /// shared, and it is all still there the next time, until the registry is restored.
    @MainActor func testRegeditEditsTheSimulatedRegistry() async throws {
        let store = WKWebsiteDataStore.nonPersistent(), w = try await page(.regedit, store: store)
        let key = "'HKEY_LOCAL_MACHINE\\\\Software\\\\RetroMac'", enter = "document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));"
        var r = try await run(w, "go('HKEY_LOCAL_MACHINE\\\\Software'); newKey(); document.activeElement.value = 'RetroMac'; \(enter) newValue('d'); document.activeElement.value = '<b>Level</b>'; \(enter) modify(values.row); document.querySelector('.dlg input:not([readonly])').value = 'ff'; await ok('OK'); return JSON.stringify(find(\(key)).v)")
        XCTAssertEqual(r, "[[\"<b>Level</b>\",\"d\",255]]")
        r = try await run(w, "return document.querySelector('#values').textContent + document.querySelectorAll('#values b').length")
        XCTAssertEqual(r, "(Default)(value not set)<b>Level</b>0x000000ff (255)0", "a name is text, never markup")
        r = try await run(w, "modify(values.row); document.querySelector('.dlg input:not([readonly])').value = 'xyz'; await ok('OK'); const n = document.querySelectorAll('.dlg').length; await ok('OK'); for (const d of [...document.querySelectorAll('.dlg header button')].reverse()) d.click(); await pause(); return n + ' ' + find(\(key)).v[0][2]")
        XCTAssertEqual(r, "2 255", "nonsense is refused")

        let again = try await page(.regedit, store: store)
        r = try await run(again, "return String(find(\(key))?.v.length)")
        XCTAssertEqual(r, "1", "kept for the next time")
        r = try await run(again, "go(\(key)); values.choose(1); deleteValue(); await ok('No'); const a = find(\(key)).v.length; values.choose(1); deleteValue(); await ok('Yes'); const b = find(\(key)).v.length; deleteKey(); await ok('Yes'); return [a, b, !!find(\(key)), at].join()")
        XCTAssertEqual(r, "1,0,false,HKEY_LOCAL_MACHINE\\Software")
        r = try await run(again, "go('HKEY_LOCAL_MACHINE'); deleteKey(); await ok('OK'); go('HKEY_CLASSES_ROOT\\\\.txt'); deleteKey(); await ok('Yes'); const gone = !find('HKEY_LOCAL_MACHINE\\\\Software\\\\CLASSES\\\\.txt'); restore(); await ok('Yes'); return [!!find('HKEY_LOCAL_MACHINE'), gone, !!find('HKEY_CLASSES_ROOT\\\\.txt')].join()")
        XCTAssertEqual(r, "true,true,true", "a root stays, a shared key goes in both places, and Restore brings it back")
    }

    /// Other hardware stands in the registry and in Norton's System Information; the registry keeps
    /// what was written into it, and the first PC comes back whole.
    @MainActor func testRegeditAndNortonTakeTheHardwareFromSettings() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let lm = "HKEY_LOCAL_MACHINE\\\\", cpu = "find('\(lm)hardware\\\\DESCRIPTION\\\\System\\\\CentralProcessor\\\\0').v", pci = "find('\(lm)Enum\\\\PCI')"
        let enter = "document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));"
        let first = try await page(.regedit, store: store)
        let standard = try await run(first, "return JSON.stringify(\(pci))")
        var r = try await run(first, "go('\(lm)Software'); newKey(); document.activeElement.value = 'RetroMac'; \(enter) return JSON.stringify(\(cpu))")
        XCTAssertEqual(r, #"[["","s","AMD Athlon(tm) Processor"],["Identifier","s","x86 Family 6 Model 1 Stepping 2"],["VendorIdentifier","s","AuthenticAMD"]]"#)
        XCTAssertTrue(standard?.contains("Matrox Millennium II AGP") == true && standard?.contains("DEV_0A") == true)

        let other = ["cpu": "Intel Pentium III (Coppermine)", "speed": "733", "display": "GeForce 256", "accelerators": "0", "disk": "IBM Deskstar", "diskMB": "20000"]
        let second = try await page(.regedit, store: store, hardware: other)
        r = try await run(second, "return JSON.stringify([\(cpu), !!find('\(lm)Software\\\\RetroMac'), !!find('\(lm)Software\\\\3Dfx Interactive')])")
        XCTAssertEqual(r, #"[[["","s","Intel Pentium III"],["VendorIdentifier","s","GenuineIntel"]],true,false]"#)
        let pciNow = try await run(second, "save(); return JSON.stringify(\(pci))")
        XCTAssertTrue(pciNow?.contains("GeForce 256 AGP") == true && pciNow?.contains("Creative SB Live!") == true)
        XCTAssertFalse(pciNow?.contains("Matrox") == true || pciNow?.contains("Voodoo") == true)

        let back = try await page(.regedit, store: store)
        r = try await run(back, "return JSON.stringify(\(pci))")
        XCTAssertEqual(r, standard)

        for (hardware, says) in [([:], ["AMD Athlon, 750 MHz", "MSI MS-6191, AMD-750", "256 MB SDRAM", "Second board3dfx Voodoo2, 12 MB", "38.17 GB"]),
                                 (other, ["Intel Pentium III, 733 MHz", "GeForce 256, AGP", "IBM Deskstar, FAT32", "18.63 GB"])] {
            let norton = try await page(.nortonUtilities, store: store, hardware: hardware)
            r = try await run(norton, "sysInfo(); await pause(); let t = ''; for (let i = 0; i < 5; i++) { document.querySelectorAll('.dlg [role=tab]')[i].click(); await pause(); t += document.querySelector('.dlg .page').textContent; } return t")
            for s in says { XCTAssertTrue(r?.contains(s) == true, "\(s): \(r ?? "")") }
            XCTAssertEqual(r?.contains("Scan-Line Interleave"), hardware.isEmpty)
        }
    }

    @MainActor func testGameSpyNeroAndNortonCanBeUsed() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let spy = try await page(.gamespy, store: store)
        var r = try await run(spy, "for (let i = 0; i < 50 && !servers.rows.length; i++) await pause(); const a = [servers.rows.length, servers.row.name, players.rows.length]; document.querySelectorAll('#servers .heads button')[1].click(); const p = servers.rows.map(s => s.ping); a.push(p.every((x, i) => !i || p[i - 1] <= x)); remove(); await ok('Yes'); a.push(servers.rows.length); choose(tree[2].of[0]); a.push(servers.rows.every(s => s.game === 'Quake2')); return a.join()")
        XCTAssertEqual(r, "324,FvF-Non Custom-Teamplay,5,true,323,true")
        let nero = try await page(.nero, store: store)
        r = try await run(nero, "const a = [document.querySelectorAll('fieldset:disabled').length]; document.querySelectorAll('input[type=radio]')[1].click(); a.push(document.querySelectorAll('fieldset:disabled').length); begin(); add('Games'); add('MP3'); mine.choose(0); remove(); a.push(comp.items.length); save(); document.querySelector('.dlg input').value = 'Backup'; await ok('Save'); a.push(Object.keys(saved()).join()); return a.join()")
        XCTAssertEqual(r, "1,0,1,Backup")
        let norton = try await page(.nortonUtilities, store: store)
        r = try await run(norton, "const a = []; for (const b of [0, 1, 2, 3]) { document.querySelectorAll('[aria-pressed]')[b].dispatchEvent(new MouseEvent('click')); a.push(document.querySelectorAll('.tool-row').length); } document.querySelector('.tool-row').dispatchEvent(new MouseEvent('click')); a.push(document.querySelector('.dlg').getAttribute('aria-label')); return a.join()")
        XCTAssertEqual(r, "5,3,3,3,System Information")
    }

    // MARK: - The games' files

    private func folder(_ files: [String: String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rm-port-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (f, text) in files {
            let url = dir.appendingPathComponent(f)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        return dir
    }

    func testPortsTakeOnlyACompleteGame() throws {
        for p in GamePorts.all {
            let all = try folder(Dictionary(uniqueKeysWithValues: p.needs.map { ($0[0], "x") }))
            XCTAssertEqual(p.missing(in: all), [], p.id)
            for group in p.needs {   // any single file missing is noticed, and named
                let one = try folder(Dictionary(uniqueKeysWithValues: p.needs.filter { $0 != group }.map { ($0[0], "x") }))
                XCTAssertEqual(p.missing(in: one).count, 1, "\(p.id): \(group)")
                XCTAssertNil(p.folder(in: one), p.id)
            }
        }
        let halflife = try XCTUnwrap(GamePorts.all.first { $0.id == "halflife" })
        let game = try folder(["valve/liblist.gam": "x", "valve/pak0.pak": "x"])
        XCTAssertEqual(halflife.folder(in: game)?.path, game.path)
        XCTAssertEqual(halflife.folder(in: game.appendingPathComponent("valve"))?.path, game.path, "valve itself will do")
        let diablo = try XCTUnwrap(GamePorts.all.first { $0.id == "diablo" })
        let cd = try folder(["DIABDAT.MPQ": "x"])
        XCTAssertEqual(diablo.folder(in: cd.appendingPathComponent("DIABDAT.MPQ"))?.path, cd.path, "the file will do")
    }

    /// RetroHub shows a card for every game the desktop links to and its own catalogue lacks.
    func testEveryGameOfTheDesktopIsInRetroHub() throws {
        let linked = Set((try theme().config.desktopIcons ?? []).filter { $0.type == "game" }.compactMap { $0.args?.first })
        let cards = GamePorts.cards.map(\.id), own = InternetArchive.catalogue.map(\.id)
        XCTAssertEqual(cards.count, 6)
        XCTAssertTrue(Set(cards).isDisjoint(with: own), "a card's id is its state's key")
        XCTAssertEqual(linked.subtracting(cards).subtracting(own), [])
        for c in GamePorts.cards {
            XCTAssertNotNil(try theme().iconResource(c.icon), c.id)
            XCTAssertFalse(c.text.isEmpty, c.id)
        }
    }

    func testCopyingKeepsWhatIsThere() throws {
        let from = try folder(["valve/pak0.pak": "game", "valve/config.cfg": "new", "valve/maps/a.bsp": "map"])
        let to = try folder(["valve/config.cfg": "mine", "valve/SAVE/one.sav": "save"])
        try GamePort.merge(from, into: to)
        func text(_ f: String) -> String? { try? String(contentsOf: to.appendingPathComponent(f), encoding: .utf8) }
        XCTAssertEqual(text("valve/pak0.pak"), "game")
        XCTAssertEqual(text("valve/maps/a.bsp"), "map")
        XCTAssertEqual(text("valve/config.cfg"), "mine")
        XCTAssertEqual(text("valve/SAVE/one.sav"), "save")
        XCTAssertFalse(try FileManager.default.subpathsOfDirectory(atPath: to.path).contains { $0.contains(".retromac-") })
    }

    /// A link inside the game's folder that points back up is not copied into itself.
    func testCopyingLeavesOutLinkedFolders() throws {
        let from = try folder(["valve/pak0.pak": "game", "outside/x": "x"]), to = try folder([:])
        try FileManager.default.createSymbolicLink(at: from.appendingPathComponent("valve/loop"), withDestinationURL: from)
        try GamePort.merge(from.appendingPathComponent("valve"), into: to.appendingPathComponent("valve"))
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: to.path).sorted(), ["valve", "valve/pak0.pak"])
    }

    func testWallpapersAreThereAndQuakeIsTheDefault() throws {
        let t = try theme(), files = t.config.wallpapers?.map(\.file) ?? []
        XCTAssertEqual(files.count, 12)
        XCTAssertEqual(t.config.wallpaper, "quake-2.jpg")
        for f in files { XCTAssertNotNil(t.rootResource(f).flatMap { NSImage(contentsOf: $0) }, f) }
        for w in t.config.wallpapers ?? [] { XCTAssertTrue(w.name.contains("modern") || w.name.contains("period") || w.name.contains("unknown"), "its age is named: \(w.name)") }
    }

    func testIconMappingsResolve() throws {
        let t = try theme()
        for f in Array(t.config.iconMappings.values) + ["start.png", "showdesktop.png", "volume.png", "3dfx.png", "dxdiag.png", "menu-programs.png"] {
            XCTAssertNotNil(t.iconResource(f), f)
        }
    }

    /// Every link stands on the screen at the three sizes of the acceptance list, each group in a
    /// column of its own, none on another.
    func testGroupsFlowOnEveryScreen() throws {
        let c = try theme().config
        let groups = (c.desktopIcons ?? []).map { $0.gridX ?? 0 }
        for (w, h, columns) in [(800.0, 600.0, 5), (1024.0, 768.0, 3), (1920.0, 1080.0, 3)] {
            let rows = Int((h - 28 - 16) / Double(c.desktopCellHeight ?? 0))
            let cells = DesktopIconsController.flow(groups: groups, rows: rows)
            XCTAssertEqual(cells.count, 22)
            XCTAssertEqual(Set(cells.map { "\($0.col):\($0.row)" }).count, 22, "\(w)")
            XCTAssertEqual((cells.map(\.col).max() ?? 0) + 1, columns, "\(w)")
            XCTAssertTrue(cells.allSatisfy { $0.row < rows })
            for i in groups.indices where i > 0 && groups[i] != groups[i - 1] { XCTAssertEqual(cells[i].row, 0) }
            let width = DesktopIconsController.flowWidth(cells, cell: c.desktopCellWidth ?? 0, least: 78, screen: w)
            XCTAssertLessThanOrEqual(16 + width * CGFloat(columns), w / 2 + 16, "the right half stays free at \(w)")
        }
        XCTAssertTrue(DesktopIconsController.flow(groups: [], rows: 5).isEmpty)
    }

    func testArrowKeysReachTheNextIcon() {
        // Two columns of three; the panel counts up from the bottom.
        let f = [(0, 2), (0, 1), (0, 0), (1, 2), (1, 1)].map { NSRect(x: $0.0 * 110, y: $0.1 * 78, width: 110, height: 78) }
        XCTAssertEqual(DesktopIconsController.neighbour(of: 0, in: f, dx: 0, dy: -1), 1)
        XCTAssertEqual(DesktopIconsController.neighbour(of: 1, in: f, dx: 0, dy: 1), 0)
        XCTAssertEqual(DesktopIconsController.neighbour(of: 1, in: f, dx: 1, dy: 0), 4)
        XCTAssertEqual(DesktopIconsController.neighbour(of: 4, in: f, dx: -1, dy: 0), 1)
        XCTAssertNil(DesktopIconsController.neighbour(of: 0, in: f, dx: 0, dy: 1))
        XCTAssertNil(DesktopIconsController.neighbour(of: 0, in: f, dx: -1, dy: 0))
    }

    func testWallpaperPositions() {
        let wide = CGSize(width: 1920, height: 1108), old = CGSize(width: 640, height: 480), screen = CGSize(width: 1024, height: 768)
        XCTAssertEqual(ThemeManager.wallpaperRect(image: old, screen: screen, position: "center"), CGRect(x: 192, y: 144, width: 640, height: 480))
        XCTAssertEqual(ThemeManager.wallpaperRect(image: old, screen: screen, position: "stretch"), CGRect(origin: .zero, size: screen))
        let fit = ThemeManager.wallpaperRect(image: wide, screen: screen, position: "fit")
        XCTAssertEqual(fit.width, 1024, accuracy: 0.01)
        XCTAssertEqual(fit.width / fit.height, wide.width / wide.height, accuracy: 0.01)
        XCTAssertGreaterThan(fit.minY, 80)
    }

    /// What a fitted picture leaves free takes the colour of the edge beside it.
    func testStripsTakeThePicturesEdge() throws {
        let image = NSImage(size: NSSize(width: 100, height: 50), flipped: false) { r in
            NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1).setFill(); r.fill()
            NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1).setFill(); NSRect(x: 0, y: 25, width: 100, height: 25).fill()
            return true
        }
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 100, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        ThemeManager.fillStrips(around: NSRect(x: 0, y: 25, width: 100, height: 50), in: NSRect(x: 0, y: 0, width: 100, height: 100), of: image)
        NSGraphicsContext.restoreGraphicsState()
        // A bitmap's rows count from the top.
        let top = try XCTUnwrap(rep.colorAt(x: 50, y: 5)), bottom = try XCTUnwrap(rep.colorAt(x: 50, y: 95))
        XCTAssertGreaterThan(top.redComponent, 0.9); XCTAssertLessThan(top.blueComponent, 0.1)
        XCTAssertGreaterThan(bottom.blueComponent, 0.9); XCTAssertLessThan(bottom.redComponent, 0.1)
        XCTAssertEqual(rep.colorAt(x: 50, y: 50)?.alphaComponent, 0)
    }

    /// Overview and single modules agree, and say what the hardware profile says.
    func testSandraReportsOneMachine() throws {
        let source = try Self.sandra("hardware.js") + Self.sandra("modules.js")
        let js = try XCTUnwrap(JSContext())
        js.exceptionHandler = { _, e in XCTFail(e?.toString() ?? "script error") }
        js.evaluateScript(source)
        func module(_ name: String) -> String {
            js.evaluateScript("(MODULES.find(m => m.name === \"\(name)\").rows || []).map(r => r.join(\"=\")).join(\"\\n\")").toString()
        }
        XCTAssertEqual(js.evaluateScript("MODULES.length").toInt32(), 46)
        XCTAssertEqual(js.evaluateScript("Object.keys(DETAILS).every(k => NAMES.includes(k))").toBool(), true)
        XCTAssertEqual(js.evaluateScript("MODULES.filter(m => m.benchmark && !m.rows).length").toInt32(), 6)
        let expected: [String: [String]] = [
            "System Summary": ["750 MHz", "Slot A", "MS-6191", "256 MB SDRAM at 100 MHz", "Millennium II AGP", "12 MB, PCI slot 1", "12 MB, PCI slot 2",
                               "Scan-Line Interleave=Enabled", "Sound Blaster Live!, PCI slot 3", "94098U8, 40,980 MB", "4.10.2222 A"],
            "Mainboard Information": ["MS-6191", "AMD-750", "AGP=Matrox Millennium II", "PCI 1=3dfx Voodoo2", "PCI 2=3dfx Voodoo2", "PCI 3=Creative", "ES1373=Disabled"],
            "CPU & BIOS Information": ["750 MHz", "7.5×", "100 MHz", "EV6, 200 MT/s", "BIOS version=Unknown"],
            "Windows Memory Information": ["Total memory=256 MB", "128 MB", "Rated class=PC133", "Running at=100 MHz (PC100)"],
            "Video System Information": ["AGP", "4 MB WRAM", "1024 × 768, High Color (16 bit)", "12 MB on this card", "Scan-Line Interleave=Enabled"],
            "Drives Information": ["94098U8", "40,980 MB (decimal)", "38.17 GB (binary)", "FAT32", "ATA/66", "5,400 rpm", "CD-RW"],
            "Sound Card Information": ["EMU10K1", "PCI slot 3", "Joystick"],
            "DirectX Information": ["7.0", "12 MB, PCI slot 1", "Enabled"],
            "Network Information": ["Connection=Offline", "PCI network adapter=None"],
        ]
        for (name, values) in expected {
            let text = module(name)
            for v in values { XCTAssertTrue(text.contains(v), "\(name): \(v)\n\(text)") }
            XCTAssertFalse(text.contains("24 MB"), "the accelerators' memories are not added up")
        }
    }

    /// Settings' own hardware reaches every module, and what it leaves empty or cannot be stays the PC's.
    func testSandraTakesTheHardwareFromSettings() throws {
        let source = try Self.sandra("hardware.js") + Self.sandra("modules.js")
        let offered = SandraController.hardware.flatMap(\.parts).map(\.id), own = SandraController.profile(try Self.sandra("hardware.js"))
        XCTAssertEqual(offered.filter { own.values[$0] == nil }, [], "Settings offers only what the page has")
        XCTAssertEqual(own.values["speed"], "750")
        XCTAssertTrue(own.numbers.isSuperset(of: ["speed", "diskMB"]))
        XCTAssertFalse(own.numbers.contains("cpu"))

        let js = try XCTUnwrap(JSContext())
        js.exceptionHandler = { _, e in XCTFail(e?.toString() ?? "script error") }
        js.evaluateScript("var window = globalThis")
        js.evaluateScript(try XCTUnwrap(SandraController.hardwareScript([
            "cpu": "Intel \"Coppermine\" </script>", "speed": "733", "clock": "133", "accelerators": "0", "modules": "900", "moduleSize": "0", "board": " ", "os": "x"])))
        js.evaluateScript(source)
        let text = js.evaluateScript("JSON.stringify(DETAILS)").toString() ?? ""
        for v in ["Intel \\\"Coppermine\\\" </script>, 733 MHz", "5.51×", "512 MB SDRAM at 100 MHz", "MSI MS-6191"] { XCTAssertTrue(text.contains(v), v) }
        for v in ["Athlon", "Voodoo2", "Scan-Line", "Both accelerators", "NaN"] { XCTAssertFalse(text.contains(v), v) }
    }
}
