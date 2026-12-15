import Foundation

enum KioskOrientation: String {
    case portrait
    case landscape
}

struct KioskSettings: Equatable {
    private enum Key {
        static let address = "pageURL"
        static let refreshSeconds = "refreshSeconds"
        static let orientation = "orientation"
    }

    static let refreshRange = 15...86_400

    let address: String
    let refreshSeconds: Int
    let orientation: KioskOrientation

    var url: URL? { Self.pageURL(from: address) }

    init(defaults: UserDefaults = .standard) {
        address = defaults.string(forKey: Key.address) ?? ""
        let seconds = defaults.integer(forKey: Key.refreshSeconds)
        refreshSeconds = Self.refreshRange.contains(seconds) ? seconds : 300
        orientation = KioskOrientation(rawValue: defaults.string(forKey: Key.orientation) ?? "") ?? .portrait
    }

    init?(address: String, refreshSeconds: Int, orientation: KioskOrientation) {
        guard Self.refreshRange.contains(refreshSeconds), let url = Self.pageURL(from: address) else { return nil }
        self.address = url.absoluteString
        self.refreshSeconds = refreshSeconds
        self.orientation = orientation
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let url else { return }
        defaults.set(url.absoluteString, forKey: Key.address)
        defaults.set(refreshSeconds, forKey: Key.refreshSeconds)
        defaults.set(orientation.rawValue, forKey: Key.orientation)
    }

    func allowsMainDocument(_ destination: URL) -> Bool {
        guard let url,
            var expected = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let actual = URLComponents(url: destination, resolvingAgainstBaseURL: false)
        else { return false }
        expected.fragment = actual.fragment
        return actual == expected
    }

    private static func pageURL(from address: String) -> URL? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: address),
            let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = components.host, !host.isEmpty,
            components.user == nil, components.password == nil
        else { return nil }
        components.scheme = scheme
        components.host = host.lowercased()
        if components.path.isEmpty { components.path = "/" }
        if (scheme == "http" && components.port == 80) || (scheme == "https" && components.port == 443) {
            components.port = nil
        }
        return components.url
    }
}
