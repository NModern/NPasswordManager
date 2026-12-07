import Foundation

/// KDBX4 encodes dates as Base64 of an 8-byte little-endian signed seconds count since
/// 0001-01-01T00:00:00 UTC (the .NET DateTime epoch), not ISO-8601 strings as in KDBX3.
enum KdbxDate {
    /// Seconds from 0001-01-01T00:00:00Z to the Unix epoch (1970-01-01T00:00:00Z).
    private static let secondsFromYear1ToUnixEpoch: Int64 = 62_135_596_800

    static func encode(_ date: Date) -> String {
        let secs = Int64(date.timeIntervalSince1970.rounded()) + secondsFromYear1ToUnixEpoch
        return LE.bytes(secs).base64EncodedString()
    }

    static func decode(_ base64: String) -> Date? {
        guard let data = Data(base64Encoded: base64), data.count == 8 else { return nil }
        var reader = ByteReader(data)
        guard let secs = try? reader.readInt64LE() else { return nil }
        return Date(timeIntervalSince1970: Double(secs - secondsFromYear1ToUnixEpoch))
    }
}
