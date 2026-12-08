import AppKit

@main
@MainActor
enum AppAtlas {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var browser: Browser!
    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        let roots = (options["AppAtlasScanRoot"] as? String)
            .map { [URL(fileURLWithPath: $0, isDirectory: true)] } ?? AppCatalog.defaultRoots
        let shelf = if let path = options["AppAtlasLibrary"] as? String {
            Shelf(file: URL(fileURLWithPath: path))
        } else { Shelf() }
        browser = Browser(shelf: shelf, discoveryRoots: roots)
        browser.show()
        NSApp.activate(ignoringOtherApps: true)
        if shelf.library.entries.isEmpty { browser.refreshApps() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        browser.show(); return true
    }
    func applicationDidBecomeActive(_ notification: Notification) { browser?.shelf.scan() }
}
