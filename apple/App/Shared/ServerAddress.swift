import Foundation

/// Where the Spiccioli server runs. `make api` serves on localhost:8000, which the iOS simulator
/// reaches directly. Override with `defaults write dev.spiccioli.app serverURL <url>` on the Mac.
enum ServerAddress {
    static var url: URL {
        UserDefaults.standard.string(forKey: "serverURL").flatMap(URL.init(string:))
            ?? URL(string: "http://localhost:8000")!
    }
}
