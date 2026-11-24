import Foundation

/// Where the Spiccioli server runs.
///
/// The build configuration decides: `SPICCIOLI_SERVER_URL` in `project.yml` is written into
/// Info.plist as `SpiccioliServerURL` (Debug → `make api` on localhost:8000, which the iOS
/// simulator reaches directly; Release → the production server). On the Mac,
/// `defaults write dev.spiccioli.app serverURL <url>` overrides it without rebuilding.
enum ServerAddress {
    static var url: URL {
        let override = UserDefaults.standard.string(forKey: "serverURL")
        if let override, let url = URL(string: override) {
            return url
        }
        guard
            let value = Bundle.main.object(forInfoDictionaryKey: "SpiccioliServerURL") as? String,
            let url = URL(string: value), url.scheme != nil
        else {
            preconditionFailure(
                "SpiccioliServerURL is missing from Info.plist: set SPICCIOLI_SERVER_URL in project.yml"
            )
        }
        return url
    }
}
