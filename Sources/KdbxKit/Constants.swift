import Foundation

enum KdbxConstants {
    static let signature1: UInt32 = 0x9AA2_D903
    static let signature2: UInt32 = 0xB54B_FB67
    static let fileVersion4_0: UInt32 = 0x0004_0000

    enum Cipher {
        static let aes256 = UUID(uuidString: "31C1F2E6-BF71-4350-BE58-05216AFC5AFF")!
        static let chacha20 = UUID(uuidString: "D6038A2B-8B6F-4CB5-A524-339A31DBB59A")!
    }

    enum Kdf {
        static let aesKdbx3 = UUID(uuidString: "C9D9F39A-628A-4460-BF74-0D08C18A4FEA")!
        static let aesKdbx4 = UUID(uuidString: "7C02BB82-79A7-4AC0-927D-114A00648238")!
        static let argon2d = UUID(uuidString: "EF636DDF-8C29-444B-91F7-A9A403E30A0C")!
        static let argon2id = UUID(uuidString: "9E298B19-56DB-4773-B23D-FC3EC6F0A1E6")!
    }

    enum OuterHeaderField: UInt8 {
        case endOfHeader = 0
        case comment = 1
        case cipherID = 2
        case compressionFlags = 3
        case masterSeed = 4
        case encryptionIV = 7
        case kdfParameters = 11
        case publicCustomData = 12
    }

    enum InnerHeaderField: UInt8 {
        case end = 0
        case innerRandomStreamID = 1
        case innerRandomStreamKey = 2
        case binary = 3
    }

    enum ProtectedStreamAlgo: UInt32 {
        case arcFourVariant = 1
        case salsa20 = 2
        case chaCha20 = 3
    }

    static let salsa20FixedIV = Data([0xE8, 0x30, 0x09, 0x4B, 0x97, 0x20, 0x5D, 0x2A])
}
