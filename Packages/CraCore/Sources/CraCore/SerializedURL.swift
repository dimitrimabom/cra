import Foundation

/// A link that has already been escaped by a browser or a URL template. Raw search terms
/// and local filenames still need their own escaping before they become addresses.
public enum SerializedURL {
    public static func parse(_ address: String, relativeTo base: URL? = nil) -> URL? {
        guard let original = URL(string: address, relativeTo: base) else { return nil }
        guard original.relativeString != address else { return original.absoluteURL }

        // A literal | in Office's ofe|u| or [] in a query makes URL(string:) escape that
        // whole component again on macOS 27 (%20 becomes %2520, https: becomes https%3A).
        // Reading the bytes escapes just the stray characters. It also accepts bad ports
        // and can spell a host differently, so keep Foundation's validation and authority.
        #if os(Windows)
        let spelled = URL(string: escapingStrays(in: address), relativeTo: base)?.absoluteString
        #else
        let spelled = URL(dataRepresentation: Data(address.utf8), relativeTo: base)?.absoluteString
        #endif
        guard let encoded = spelled,
              let repaired = URL(string: encoded, encodingInvalidCharacters: false),
              let before = URLComponents(url: original, resolvingAgainstBaseURL: true),
              let after = URLComponents(url: repaired, resolvingAgainstBaseURL: false),
              before.scheme != nil, before.scheme == after.scheme,
              before.encodedHost == after.encodedHost, before.port == after.port,
              before.percentEncodedUser == after.percentEncodedUser,
              before.percentEncodedPassword == after.percentEncodedPassword else { return original.absoluteURL }
        return repaired
    }

    #if os(Windows)
    /// What URL(dataRepresentation:) does on Apple platforms: percent-escape only the bytes a URL can't hold
    /// (space, | [ ] " < > \ ^ ` { }, controls and non-ASCII), and leave valid %XX escapes and an IPv6 host's brackets alone.
    private static func escapingStrays(in address: String) -> String {
        let bytes = Array(address.utf8)
        var authority = 0..<0
        if let colon = address.range(of: "://") {
            let start = address.utf8.distance(from: address.utf8.startIndex, to: colon.upperBound.samePosition(in: address.utf8) ?? address.utf8.startIndex)
            var end = start
            while end < bytes.count, bytes[end] != 0x2F, bytes[end] != 0x3F, bytes[end] != 0x23 { end += 1 }
            authority = start..<end
        }
        let strays = Set("\"<>\\^`{|}[] ".utf8)
        func isHex(_ b: UInt8) -> Bool { (0x30...0x39).contains(b) || (0x41...0x46).contains(b) || (0x61...0x66).contains(b) }
        var out = [UInt8]()
        for (i, b) in bytes.enumerated() {
            if b == 0x25 {
                if i + 2 < bytes.count, isHex(bytes[i + 1]), isHex(bytes[i + 2]) { out.append(b) } else { out.append(contentsOf: Array("%25".utf8)) }
            } else if (b == 0x5B || b == 0x5D) && authority.contains(i) {
                out.append(b)
            } else if b < 0x21 || b >= 0x7F || strays.contains(b) {
                out.append(contentsOf: Array(String(format: "%%%02X", b).utf8))
            } else {
                out.append(b)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
    #endif
}
