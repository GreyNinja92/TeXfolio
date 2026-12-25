import Foundation

/// TeXgalley was called TeXfolio until 0.2: brings its settings and files over, once.
enum FormerName {
    static func bringOver() {
        let defaults = UserDefaults.standard, domain = Bundle.main.bundleIdentifier ?? "dev.texgalley.TeXgalley"
        guard !defaults.bool(forKey: "BroughtOverFromTeXfolio") else { return }
        let ours = defaults.persistentDomain(forName: domain) ?? [:]
        for (key, value) in defaults.persistentDomain(forName: "dev.texfolio.TeXfolio") ?? [:]
        where ours[key] == nil && !key.hasPrefix("NSWindow") && !key.hasPrefix("NSSplitView") {
            defaults.set(value, forKey: key)
        }
        let files = FileManager.default, support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = support.appendingPathComponent("TeXfolio"), new = support.appendingPathComponent("TeXgalley")
        for name in (try? files.contentsOfDirectory(atPath: old.path)) ?? [] where name != "mcp.sock" {
            try? files.createDirectory(at: new, withIntermediateDirectories: true)
            // Fails, and so changes nothing, where TeXgalley already has a file of that name.
            try? files.copyItem(at: old.appendingPathComponent(name), to: new.appendingPathComponent(name))
        }
        defaults.set(true, forKey: "BroughtOverFromTeXfolio")
    }
}
