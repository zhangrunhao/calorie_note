import Foundation

enum BackupHeader {
    // JSONSerialization has already parsed the object, but loses duplicate keys and number spelling.
    static func version(in data: Data, root: [String: Any]) throws -> Int64 {
        var depth = 0
        var keys = 0
        var version: Int64?
        var keyStart = data.startIndex
        var comma = false
        var index = data.startIndex
        while index < data.endIndex {
            let byte = data[index]
            index += 1
            switch byte {
            case 9, 10, 13, 32: continue
            case 34:
                keyStart = index - 1
                skipString(in: data, index: &index)
            case 91, 123: depth += 1
            case 93, 125:
                guard !comma else { throw LedgerBackup.Invalid() }
                depth -= 1
            case 58 where depth == 1:
                keys += 1
                let key = try JSONDecoder().decode(String.self, from: data[keyStart..<(index - 1)])
                if key == "version" { version = try integer(in: data[index...]) }
            default: break
            }
            comma = byte == 44
        }
        guard keys == root.count, let version, version > 0 else { throw LedgerBackup.Invalid() }
        return version
    }

    private static func skipString(in data: Data, index: inout Data.Index) {
        while index < data.endIndex {
            let byte = data[index]
            index += 1
            if byte == 34 { return }
            if byte == 92 { index += 1 }
        }
    }

    private static func integer(in suffix: Data) throws -> Int64 {
        let token = suffix.drop(while: isWhitespace).prefix { !isWhitespace($0) && $0 != 44 && $0 != 125 }
        guard let first = token.first, (49...57).contains(first),
              let text = String(data: token, encoding: .utf8), let value = Int64(text) else {
            throw LedgerBackup.Invalid()
        }
        return value
    }

    private static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 9 || byte == 10 || byte == 13 || byte == 32
    }
}
