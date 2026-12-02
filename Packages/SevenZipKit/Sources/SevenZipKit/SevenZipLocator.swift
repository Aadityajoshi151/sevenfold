import Foundation

/// Finds the `7zz` executable to use.
public enum SevenZipLocator {
    /// Environment variable that overrides everything else (handy for tests and CI).
    public static let environmentKey = "SEVENFOLD_7ZZ"

    /// Search order:
    /// 1. `SEVENFOLD_7ZZ` environment variable
    /// 2. The copy bundled inside the app (Contents/MacOS/7zz)
    /// 3. Homebrew (Apple Silicon, then Intel)
    public static func candidates(bundle: Bundle = .main) -> [URL] {
        var urls: [URL] = []
        if let override = ProcessInfo.processInfo.environment[environmentKey], !override.isEmpty {
            urls.append(URL(fileURLWithPath: override))
        }
        if let bundled = bundle.url(forAuxiliaryExecutable: "7zz") {
            urls.append(bundled)
        }
        urls.append(URL(fileURLWithPath: "/opt/homebrew/bin/7zz"))
        urls.append(URL(fileURLWithPath: "/usr/local/bin/7zz"))
        return urls
    }

    public static func locate(bundle: Bundle = .main) -> URL? {
        candidates(bundle: bundle).first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }
}
