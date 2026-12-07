import Foundation

/// KDBX's "VariantDictionary" format, used to encode KDF parameters in the outer header.
enum VariantValue {
    case uint32(UInt32)
    case uint64(UInt64)
    case bool(Bool)
    case int32(Int32)
    case int64(Int64)
    case string(String)
    case byteArray(Data)

    fileprivate var typeByte: UInt8 {
        switch self {
        case .uint32: return 0x04
        case .uint64: return 0x05
        case .bool: return 0x08
        case .int32: return 0x0C
        case .int64: return 0x0D
        case .string: return 0x18
        case .byteArray: return 0x42
        }
    }

    fileprivate var encodedValue: Data {
        switch self {
        case .uint32(let v): return LE.bytes(v)
        case .uint64(let v): return LE.bytes(v)
        case .bool(let v): return Data([v ? 1 : 0])
        case .int32(let v): return LE.bytes(v)
        case .int64(let v): return LE.bytes(v)
        case .string(let v): return Data(v.utf8)
        case .byteArray(let v): return v
        }
    }

    var asUInt32: UInt32? { if case .uint32(let v) = self { return v }; return nil }
    var asUInt64: UInt64? { if case .uint64(let v) = self { return v }; return nil }
    var asByteArray: Data? { if case .byteArray(let v) = self { return v }; return nil }
}

struct VariantDictionary {
    var items: [String: VariantValue] = [:]

    subscript(key: String) -> VariantValue? {
        get { items[key] }
        set { items[key] = newValue }
    }

    func encoded() throws -> Data {
        var out = Data()
        out.append(LE.bytes(UInt16(0x0100)))
        for (key, value) in items {
            out.append(value.typeByte)
            let keyData = Data(key.utf8)
            out.append(LE.bytes(UInt32(keyData.count)))
            out.append(keyData)
            let valueData = value.encodedValue
            out.append(LE.bytes(UInt32(valueData.count)))
            out.append(valueData)
        }
        out.append(0x00)
        return out
    }

    static func decode(_ data: Data) throws -> VariantDictionary {
        var reader = ByteReader(data)
        _ = try reader.readUInt16LE() // version, ignored (only major byte matters per spec)
        var dict = VariantDictionary()
        while true {
            let type = try reader.readByte()
            if type == 0x00 { break }
            let keyLen = try reader.readUInt32LE()
            let keyData = try reader.readBytes(Int(keyLen))
            guard let key = String(data: keyData, encoding: .utf8) else {
                throw KdbxError.malformedXml("VariantDictionary key is not valid UTF-8")
            }
            let valLen = try reader.readUInt32LE()
            let valData = try reader.readBytes(Int(valLen))
            var valReader = ByteReader(valData)
            let value: VariantValue
            switch type {
            case 0x04: value = .uint32(try valReader.readUInt32LE())
            case 0x05: value = .uint64(try valReader.readUInt64LE())
            case 0x08: value = .bool((try valReader.readByte()) != 0)
            case 0x0C: value = .int32(try valReader.readInt32LE())
            case 0x0D: value = .int64(try valReader.readInt64LE())
            case 0x18: value = .string(String(data: valData, encoding: .utf8) ?? "")
            case 0x42: value = .byteArray(valData)
            default:
                throw KdbxError.malformedXml("Unknown VariantDictionary value type 0x\(String(type, radix: 16))")
            }
            dict.items[key] = value
        }
        return dict
    }
}
