import Foundation

@main
@MainActor
enum CatalogChecks {
    static func main() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("AppAtlasCatalog-" + UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }

        let installs = root.appendingPathComponent("Applications")
        let utilities = installs.appendingPathComponent("Utilities")
        let first = try application("Editor", in: installs)
        let nested = try application("Utility", in: utilities)
        _ = try application("Helper", in: first.appendingPathComponent("Contents/Helpers"))
        let ordinaryFolder = installs.appendingPathComponent("Plain Folder")
        try files.createDirectory(at: ordinaryFolder, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: installs.appendingPathComponent("Editor Alias.app"), withDestinationURL: first)

        let catalog = AppCatalog.discover(in: [installs, utilities])
        precondition(catalog.map(\.name) == ["Editor", "Utility"])
        precondition(Set(catalog.map(\.url.path)) == Set([first.path, nested.path]))
        precondition(!AppCatalog.isApplication(ordinaryFolder))

        let store = root.appendingPathComponent("library.json")
        let shelf = Shelf(file: store)
        let group = Group(name: "工作")
        shelf.change("新建分类") { $0.groups.append(group) }
        shelf.add([first], to: group.id)
        let originalID = shelf.library.entries[0].id
        let initial = await shelf.refreshApplications(roots: [installs])
        precondition(initial == 1)
        precondition(shelf.library.entries.first { $0.id == originalID }?.group == group.id)
        precondition(shelf.library.entries.first { $0.path == nested.path }?.group == nil)
        let duplicateRefresh = await shelf.refreshApplications(roots: [installs])
        precondition(duplicateRefresh == 0)

        let arrival = try application("New Application", in: installs)
        let refreshed = await shelf.refreshApplications(roots: [installs])
        precondition(refreshed == 1)
        precondition(shelf.library.entries.first { $0.path == arrival.path }?.group == nil)
        precondition(Shelf(file: store).library == shelf.library)
        shelf.undo()
        precondition(shelf.library.entries.count == 2 && files.fileExists(atPath: arrival.path))
        print("PASS discovery, nested apps, helper exclusion, deduplication, categories, persistence and undo.")
    }

    private static func application(_ name: String, in parent: URL) throws -> URL {
        let app = parent.appendingPathComponent(name + ".app", isDirectory: true)
        let binaryDir = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: binaryDir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: binaryDir.appendingPathComponent("Fixture"))
        let info = ["CFBundleExecutable": "Fixture", "CFBundleIdentifier": "local.appatlas.test." + UUID().uuidString,
                    "CFBundleName": name, "CFBundlePackageType": "APPL", "CFBundleVersion": "1"]
        let xml = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try xml.write(to: app.appendingPathComponent("Contents/Info.plist"))
        return AppCatalog.canonicalURL(app)
    }
}
