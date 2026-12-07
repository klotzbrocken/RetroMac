import XCTest
@testable import RetroMac

/// Windows 7's Explorer (Lastenheft 38, W05): Libraries and the other places, and the breadcrumb.
final class ExplorerSevenTests: XCTestCase {
    private let home = FileManager.default.homeDirectoryForCurrentUser

    func testLibrariesShowTheFourMacFoldersAsTiles() {
        let page = ExplorerListing.placePage("libraries", found: [], searchIn: "")
        let items = page["items"] as? [[String: Any]] ?? []
        XCTAssertEqual(items.compactMap { $0["name"] as? String }, ["Documents", "Music", "Pictures", "Videos"])
        XCTAssertEqual(items.compactMap { $0["special"] as? String }, ["documents", "music", "pictures", "videos"])
        XCTAssertEqual(page["view"] as? String, "tiles")
        XCTAssertEqual(page["links"] as? Bool, true, "a library stands for a folder: no Delete or Cut on it")
        XCTAssertEqual(ExplorerListing.libraries.first { $0.key == "videos" }?.folder, "Movies")
    }

    func testPlacesAreTheirOwnURLs() {
        let lib = ExplorerListing.place("libraries")
        XCTAssertFalse(lib.isFileURL)
        XCTAssertEqual(ExplorerListing.placeName(lib), "libraries")
        XCTAssertNil(ExplorerListing.placeName(home))
        XCTAssertEqual(ExplorerListing.placeNamed(" libraries "), lib)
        XCTAssertEqual(ExplorerListing.placeNamed("Recent Places"), ExplorerListing.place("recent"))
        XCTAssertEqual(ExplorerListing.searchScopes(lib).count, 4)
    }

    func testTheBreadcrumbOfAFolderInALibrary() {
        let pictures = home.appendingPathComponent("Pictures")
        let top = ExplorerListing.seven(pictures, searchIn: "")
        XCTAssertEqual((top["crumbs"] as? [[String: Any]])?.compactMap { $0["name"] as? String }, ["Libraries", "Pictures"])
        XCTAssertEqual(top["nav"] as? String, "pictures")
        XCTAssertEqual(top["detIcon"] as? String, "pictures")
        let sub = ExplorerListing.seven(pictures.appendingPathComponent("Holiday"), searchIn: "")
        let crumbs = sub["crumbs"] as? [[String: Any]] ?? []
        XCTAssertEqual(crumbs.compactMap { $0["name"] as? String }, ["Libraries", "Pictures", "Holiday"])
        XCTAssertEqual(crumbs.last?["path"] as? String, pictures.appendingPathComponent("Holiday").path)
        XCTAssertEqual(sub["nav"] as? String, "")
        XCTAssertEqual(sub["detIcon"] as? String, "folder")
    }

    /// Vista had no Libraries: Pictures is a folder of the user's, reached from Computer.
    func testVistaHasNoLibraries() {
        let pictures = home.appendingPathComponent("Pictures")
        let vista = ExplorerListing.seven(pictures, searchIn: "", libraries: false)
        let names = (vista["crumbs"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        XCTAssertEqual(names.first, "Computer")
        XCTAssertFalse(names.contains("Libraries"))
        XCTAssertEqual(vista["detIcon"] as? String, "folder")
    }

    func testComputerAndAFolderOutsideTheLibraries() {
        let computer = ExplorerListing.seven(nil, searchIn: "")
        XCTAssertEqual((computer["crumbs"] as? [[String: Any]])?.compactMap { $0["name"] as? String }, ["Computer"])
        XCTAssertEqual(computer["nav"] as? String, "mycomputer")
        let apps = ExplorerListing.seven(URL(fileURLWithPath: "/Applications"), searchIn: "")
        let names = (apps["crumbs"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        XCTAssertEqual(names.first, "Computer")
        XCTAssertTrue(names[1].hasSuffix("(C:)"))
        XCTAssertEqual(names.count, 3)
    }

    func testAnEmptyHomegroupSaysSo() {
        let page = ExplorerListing.placePage("homegroup", found: [], searchIn: "")
        XCTAssertTrue((page["items"] as? [Any])?.isEmpty == true)
        XCTAssertFalse((page["note"] as? String ?? "").isEmpty)
        XCTAssertEqual(ExplorerListing.placePage("search", found: [], searchIn: "Music")["title"] as? String, "Search Results in Music")
    }

    func testAnAppIconGoesToThePageAt64PixelsAndQuickly() throws {
        // All Programs on 7 took seconds per folder: each icon went to the page as a TIFF of every size up to 1024.
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Calculator.app")
        let start = Date()
        let url = try XCTUnwrap(ExplorerListing.pngDataURL(icon))
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.2)
        let data = try XCTUnwrap(Data(base64Encoded: String(url.dropFirst("data:image/png;base64,".count))))
        XCTAssertEqual(NSBitmapImageRep(data: data)?.pixelsWide, 64)
    }
}
