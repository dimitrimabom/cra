import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// What Foundation and the C library give on Apple platforms and Windows leaves out: a relative date
// formatter, NSData's raw deflate, and the IP address parsers. Compiled on Windows only; on Apple
// platforms (and Linux, where Foundation has them) this file adds nothing.

#if os(Windows)

// MARK: Geometry

extension CGRect {
    /// CoreGraphics' meaning: rects that only share an edge do not intersect, and a null rect never does.
    /// swift-corelibs-foundation counts a shared edge, which made Cra see windows and tap zones overlap that don't.
    func intersects(_ other: CGRect) -> Bool {
        if isNull || other.isNull { return false }
        return minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }
}

// MARK: Cookies

extension HTTPCookiePropertyKey {
    /// The key Apple's HTTPCookie reads a cookie's SameSite attribute from.
    static let sameSitePolicy = HTTPCookiePropertyKey("SameSite")
}

// MARK: Memory

/// There is no autorelease pool off Apple platforms; the body just runs.
public func autoreleasepool<T>(invoking body: () throws -> T) rethrows -> T { try body() }

// MARK: Relative dates

/// The English forms of Foundation's RelativeDateTimeFormatter that Cra uses ("5 minutes ago",
/// "yesterday"). The unit is the largest that fits, rounded down, as Foundation picks it.
final class RelativeDateTimeFormatter {
    enum UnitsStyle { case full, spellOut, short, abbreviated }
    enum DateTimeStyle { case numeric, named }

    var locale: Locale = Locale(identifier: "en_US")
    var unitsStyle: UnitsStyle = .full
    var dateTimeStyle: DateTimeStyle = .numeric

    func localizedString(fromTimeInterval interval: TimeInterval) -> String {
        localizedString(for: Date(timeIntervalSinceReferenceDate: interval), relativeTo: Date(timeIntervalSinceReferenceDate: 0))
    }

    func localizedString(for date: Date, relativeTo reference: Date) -> String {
        let seconds = Int(date.timeIntervalSince(reference).rounded())
        let magnitude = abs(seconds)
        let (count, unit): (Int, String)
        switch magnitude {
        case ..<60: (count, unit) = (magnitude, "second")
        case ..<3_600: (count, unit) = (magnitude / 60, "minute")
        case ..<86_400: (count, unit) = (magnitude / 3_600, "hour")
        case ..<604_800: (count, unit) = (magnitude / 86_400, "day")
        case ..<2_592_000: (count, unit) = (magnitude / 604_800, "week")
        case ..<31_536_000: (count, unit) = (magnitude / 2_592_000, "month")
        default: (count, unit) = (magnitude / 31_536_000, "year")
        }
        if dateTimeStyle == .named {
            switch (unit, seconds < 0) {
            case ("day", true) where count == 1: return "yesterday"
            case ("day", false) where count == 1: return "tomorrow"
            case ("second", _) where count == 0: return "now"
            default: break
            }
        }
        let noun = count == 1 ? unit : unit + "s"
        return seconds < 0 ? "\(count) \(noun) ago" : "in \(count) \(noun)"
    }
}

// MARK: NSData compression (raw deflate, which is what Apple's .zlib is)

extension NSData {
    public enum CompressionAlgorithm { case zlib }

    public func compressed(using algorithm: CompressionAlgorithm) throws -> NSData {
        NSData(data: RawDeflate.compress(Data(referencing: self)))
    }

    public func decompressed(using algorithm: CompressionAlgorithm) throws -> NSData {
        NSData(data: try RawDeflate.decompress(Data(referencing: self)))
    }
}

/// RFC 1951 without a library: `compress` writes stored blocks (valid, and any inflater reads them, but
/// nothing gets smaller); `decompress` reads any deflate stream, so links made on a Mac open here.
enum RawDeflate {
    struct Failure: Error {}

    static func compress(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var out = Data()
        if bytes.isEmpty { out.append(contentsOf: [0x01, 0x00, 0x00, 0xff, 0xff]); return out }
        var index = 0
        while index < bytes.count {
            let n = min(65_535, bytes.count - index)
            out.append(index + n == bytes.count ? 1 : 0)
            out.append(UInt8(n & 0xff)); out.append(UInt8(n >> 8))
            out.append(UInt8(~n & 0xff)); out.append(UInt8((~n >> 8) & 0xff))
            out.append(contentsOf: bytes[index..<index + n])
            index += n
        }
        return out
    }

    private struct Huffman {
        var count = [Int](repeating: 0, count: 16)
        var symbol: [Int]

        init(lengths: [Int]) {
            symbol = [Int](repeating: 0, count: lengths.count)
            for length in lengths { count[length] += 1 }
            var offsets = [Int](repeating: 0, count: 16)
            for length in 1..<15 { offsets[length + 1] = offsets[length] + count[length] }
            for (value, length) in lengths.enumerated() where length != 0 {
                symbol[offsets[length]] = value
                offsets[length] += 1
            }
        }
    }

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                                     35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                                      3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distanceBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
                                       257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distanceExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
                                        7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

    static func decompress(_ data: Data, limit: Int = 64 << 20) throws -> Data {
        let input = [UInt8](data)
        var position = 0, bitBuffer = 0, bitCount = 0
        var out = [UInt8]()

        func bits(_ need: Int) throws -> Int {
            var value = bitBuffer
            while bitCount < need {
                guard position < input.count else { throw Failure() }
                value |= Int(input[position]) << bitCount
                position += 1
                bitCount += 8
            }
            bitBuffer = value >> need
            bitCount -= need
            return value & ((1 << need) - 1)
        }

        func decode(_ table: Huffman) throws -> Int {
            var code = 0, first = 0, index = 0
            for length in 1...15 {
                code |= try bits(1)
                let count = table.count[length]
                if code - count < first { return table.symbol[index + (code - first)] }
                index += count
                first += count
                first <<= 1
                code <<= 1
            }
            throw Failure()
        }

        func codes(_ literals: Huffman, _ distances: Huffman) throws {
            while true {
                var symbol = try decode(literals)
                if symbol < 256 {
                    out.append(UInt8(symbol))
                } else if symbol == 256 {
                    return
                } else {
                    symbol -= 257
                    guard symbol < 29 else { throw Failure() }
                    let length = lengthBase[symbol] + (try bits(lengthExtra[symbol]))
                    let distanceSymbol = try decode(distances)
                    guard distanceSymbol < 30 else { throw Failure() }
                    let distance = distanceBase[distanceSymbol] + (try bits(distanceExtra[distanceSymbol]))
                    guard distance <= out.count, out.count + length <= limit else { throw Failure() }
                    for _ in 0..<length { out.append(out[out.count - distance]) }
                }
            }
        }

        var last = 0
        repeat {
            last = try bits(1)
            switch try bits(2) {
            case 0:
                bitBuffer = 0
                bitCount = 0
                guard position + 4 <= input.count else { throw Failure() }
                let length = Int(input[position]) | Int(input[position + 1]) << 8
                let inverse = Int(input[position + 2]) | Int(input[position + 3]) << 8
                guard length == (~inverse & 0xffff) else { throw Failure() }
                position += 4
                guard position + length <= input.count, out.count + length <= limit else { throw Failure() }
                out.append(contentsOf: input[position..<position + length])
                position += length
            case 1:
                var lengths = [Int](repeating: 8, count: 288)
                for i in 144..<256 { lengths[i] = 9 }
                for i in 256..<280 { lengths[i] = 7 }
                try codes(Huffman(lengths: lengths), Huffman(lengths: [Int](repeating: 5, count: 30)))
            case 2:
                let literalCount = try bits(5) + 257
                let distanceCount = try bits(5) + 1
                let codeCount = try bits(4) + 4
                guard literalCount <= 286, distanceCount <= 30 else { throw Failure() }
                let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
                var lengths = [Int](repeating: 0, count: 19)
                for i in 0..<codeCount { lengths[order[i]] = try bits(3) }
                let lengthTable = Huffman(lengths: lengths)
                var all = [Int](repeating: 0, count: literalCount + distanceCount)
                var index = 0
                while index < all.count {
                    let symbol = try decode(lengthTable)
                    if symbol < 16 {
                        all[index] = symbol
                        index += 1
                    } else {
                        var previous = 0
                        var repeats = 0
                        if symbol == 16 {
                            guard index > 0 else { throw Failure() }
                            previous = all[index - 1]
                            repeats = 3 + (try bits(2))
                        } else if symbol == 17 {
                            repeats = 3 + (try bits(3))
                        } else {
                            repeats = 11 + (try bits(7))
                        }
                        guard index + repeats <= all.count else { throw Failure() }
                        for _ in 0..<repeats { all[index] = previous; index += 1 }
                    }
                }
                try codes(Huffman(lengths: Array(all[0..<literalCount])),
                          Huffman(lengths: Array(all[literalCount...])))
            default:
                throw Failure()
            }
        } while last == 0
        return Data(out)
    }
}

// MARK: Address parsing (inet_aton, inet_pton)

private func parseNumber(_ text: String) -> UInt64? {
    guard !text.isEmpty else { return nil }
    if text.hasPrefix("0x") || text.hasPrefix("0X") { return UInt64(text.dropFirst(2), radix: 16) }
    if text.hasPrefix("0"), text.count > 1 { return UInt64(text.dropFirst(), radix: 8) }
    return UInt64(text, radix: 10)
}

/// inet_aton's forms: a.b.c.d, a.b.c, a.b and a, each part decimal, 0x hex or 0 octal.
func parseIPv4(_ text: String) -> UInt32? {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...4).contains(parts.count) else { return nil }
    var numbers: [UInt64] = []
    for part in parts {
        guard let number = parseNumber(String(part)) else { return nil }
        numbers.append(number)
    }
    for number in numbers.dropLast() where number > 255 { return nil }
    let lastLimit = (UInt64(1) << UInt64(8 * (5 - numbers.count))) - 1
    guard let last = numbers.last, last <= lastLimit else { return nil }
    var result = last
    for (index, number) in numbers.dropLast().enumerated() { result |= number << UInt64(24 - 8 * index) }
    return UInt32(result)
}

/// inet_pton(AF_INET6): the 16 bytes of `text`, with an embedded dotted quad allowed at the end.
func parseIPv6(_ text: String) -> [UInt8]? {
    var text = text
    if text.contains(".") {
        guard let colon = text.lastIndex(of: ":") else { return nil }
        let quad = text[text.index(after: colon)...].split(separator: ".", omittingEmptySubsequences: false)
        guard quad.count == 4 else { return nil }
        var bytes: [UInt64] = []
        for part in quad {
            guard part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = UInt64(part), value <= 255 else { return nil }
            bytes.append(value)
        }
        text = String(text[...colon]) + String(bytes[0] << 8 | bytes[1], radix: 16) + ":" + String(bytes[2] << 8 | bytes[3], radix: 16)
    }
    func groups(_ text: Substring) -> [UInt16]? {
        if text.isEmpty { return [] }
        var result: [UInt16] = []
        for part in text.split(separator: ":", omittingEmptySubsequences: false) {
            guard (1...4).contains(part.count), let value = UInt16(part, radix: 16) else { return nil }
            result.append(value)
        }
        return result
    }
    let halves = text.components(separatedBy: "::")
    var all: [UInt16]
    switch halves.count {
    case 1:
        guard let g = groups(Substring(halves[0])), g.count == 8 else { return nil }
        all = g
    case 2:
        guard let head = groups(Substring(halves[0])), let tail = groups(Substring(halves[1])),
              head.count + tail.count <= 7 else { return nil }
        all = head + [UInt16](repeating: 0, count: 8 - head.count - tail.count) + tail
    default:
        return nil
    }
    return all.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xff)] }
}

#endif
