import Foundation

struct InstalledApplication {
    let url: URL
    let name: String
}

enum AppCatalog {
    static var defaultRoots: [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true)
        ]
    }

    static func canonicalURL(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    static func isApplication(_ url: URL) -> Bool {
        applicationBundle(at: url) != nil
    }

    static func application(at url: URL) -> InstalledApplication? {
        guard let bundle = applicationBundle(at: url) else { return nil }
        let path = canonicalURL(url)
        let displayName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let localName = try? path.resourceValues(forKeys: [.localizedNameKey]).localizedName
        let name = (displayName?.isEmpty == false ? displayName : localName) ?? path.lastPathComponent
        let stripped = name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
        return InstalledApplication(url: path, name: stripped)
    }

    private static func applicationBundle(at url: URL) -> Bundle? {
        guard url.isFileURL else { return nil }
        let path = canonicalURL(url)
        guard path.pathExtension.caseInsensitiveCompare("app") == .orderedSame,
              !path.pathComponents.contains(".Trash"),
              !path.pathComponents.contains(".Trashes"),
              path.path != canonicalURL(Bundle.main.bundleURL).path,
              let bundle = Bundle(url: path),
              bundle.bundleIdentifier != "local.appatlas.desktop",
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path),
              (try? canonicalURL(executable).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        if let kind = bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String, kind != "APPL" {
            return nil
        }
        return bundle
    }

    static func discover(in roots: [URL]) -> [InstalledApplication] {
        var visited = Set<String>()
        var found: [InstalledApplication] = []
        for root in roots where root.isFileURL {
            let directory = canonicalURL(root)
            guard let files = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in files {
                guard url.pathExtension.caseInsensitiveCompare("app") == .orderedSame else { continue }
                files.skipDescendants()
                let path = canonicalURL(url)
                guard visited.insert(path.path).inserted,
                      let application = application(at: path) else { continue }
                found.append(application)
            }
        }
        return found.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.url.path < rhs.url.path : order == .orderedAscending
        }
    }
}
