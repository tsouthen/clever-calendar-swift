import Foundation

/// One content line: `NAME;PARAM=value:VALUE`.
struct ICSProperty: Sendable {
    /// Upper-cased property name.
    var name: String
    /// Upper-cased parameter names; multiple values are joined with commas, quotes removed.
    var parameters: [String: String]
    var value: String

    /// A comma-separated TEXT list (e.g. CATEGORIES), split on unescaped commas, unescaped,
    /// trimmed, empty items dropped.
    var listValues: [String] {
        var items: [String] = []
        var current = ""
        var escaping = false
        for c in value {
            if escaping {
                current.append(c == "n" || c == "N" ? "\n" : c)
                escaping = false
            } else if c == "\\" {
                escaping = true
            } else if c == "," {
                items.append(current)
                current = ""
            } else {
                current.append(c)
            }
        }
        items.append(current)
        return items.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The value with TEXT escapes (`\n`, `\,`, `\;`, `\\`) decoded.
    var textValue: String {
        guard value.contains("\\") else { return value }
        var result = ""
        result.reserveCapacity(value.count)
        var escaping = false
        for c in value {
            if escaping {
                switch c {
                case "n", "N": result.append("\n")
                default: result.append(c)
                }
                escaping = false
            } else if c == "\\" {
                escaping = true
            } else {
                result.append(c)
            }
        }
        return result
    }
}

/// A `BEGIN:X` … `END:X` block.
struct ICSComponent: Sendable {
    var name: String
    var properties: [ICSProperty] = []
    var children: [ICSComponent] = []

    func first(_ name: String) -> ICSProperty? {
        properties.first { $0.name == name }
    }

    func all(_ name: String) -> [ICSProperty] {
        properties.filter { $0.name == name }
    }
}

/// Turns iCalendar text into a component tree. Lenient: malformed lines are skipped,
/// unbalanced `END`s are ignored and unclosed components are closed at end of input.
enum ICSReader {
    static func components(from text: String) -> [ICSComponent] {
        components(fromBytes: text.utf8)
    }

    static func components(fromBytes bytes: some Collection<UInt8>) -> [ICSComponent] {
        var roots: [ICSComponent] = []
        var stack: [ICSComponent] = []

        func closeTop() {
            let component = stack.removeLast()
            if stack.isEmpty {
                roots.append(component)
            } else {
                stack[stack.count - 1].children.append(component)
            }
        }

        for line in unfoldedLines(bytes) {
            guard let property = parseLine(line) else { continue }
            switch property.name {
            case "BEGIN":
                stack.append(ICSComponent(name: property.value.trimmingCharacters(in: .whitespaces).uppercased()))
            case "END":
                let name = property.value.trimmingCharacters(in: .whitespaces).uppercased()
                guard let index = stack.lastIndex(where: { $0.name == name }) else { continue }
                while stack.count > index { closeTop() }
            default:
                if !stack.isEmpty {
                    stack[stack.count - 1].properties.append(property)
                }
            }
        }
        while !stack.isEmpty { closeTop() }
        return roots
    }

    /// Splits on CR/LF and joins folded continuation lines (those starting with a space or tab).
    /// Works on bytes so a fold that splits a multi-byte character is rejoined correctly.
    static func unfoldedLines(_ bytes: some Collection<UInt8>) -> [String] {
        var lines: [String] = []
        var current: [UInt8] = []
        for raw in bytes.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
            var slice = Array(raw)
            if slice.last == UInt8(ascii: "\r") { slice.removeLast() }
            guard let first = slice.first else { continue }
            if first == UInt8(ascii: " ") || first == UInt8(ascii: "\t") {
                current.append(contentsOf: slice.dropFirst())
            } else {
                if !current.isEmpty { lines.append(String(decoding: current, as: UTF8.self)) }
                current = slice
            }
        }
        if !current.isEmpty { lines.append(String(decoding: current, as: UTF8.self)) }
        return lines
    }

    static func parseLine(_ line: String) -> ICSProperty? {
        let bytes = Array(line.utf8)
        let colon = UInt8(ascii: ":"), semicolon = UInt8(ascii: ";"), equals = UInt8(ascii: "=")
        let comma = UInt8(ascii: ","), quote = UInt8(ascii: "\"")
        func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }

        var i = 0
        while i < bytes.count, bytes[i] != colon, bytes[i] != semicolon { i += 1 }
        guard i < bytes.count, i > 0 else { return nil }
        let name = text(0..<i).uppercased()

        var parameters: [String: String] = [:]
        while i < bytes.count, bytes[i] == semicolon {
            i += 1
            let nameStart = i
            while i < bytes.count, bytes[i] != equals, bytes[i] != colon, bytes[i] != semicolon { i += 1 }
            let parameterName = text(nameStart..<i).uppercased()
            var values: [String] = []
            if i < bytes.count, bytes[i] == equals {
                i += 1
                while true {
                    if i < bytes.count, bytes[i] == quote {
                        i += 1
                        let start = i
                        while i < bytes.count, bytes[i] != quote { i += 1 }
                        values.append(text(start..<i))
                        if i < bytes.count { i += 1 }
                    } else {
                        let start = i
                        while i < bytes.count, bytes[i] != comma, bytes[i] != semicolon, bytes[i] != colon { i += 1 }
                        values.append(text(start..<i))
                    }
                    if i < bytes.count, bytes[i] == comma { i += 1 } else { break }
                }
            }
            parameters[parameterName] = values.joined(separator: ",")
        }
        guard i < bytes.count, bytes[i] == colon else { return nil }
        return ICSProperty(name: name, parameters: parameters, value: text((i + 1)..<bytes.count))
    }
}
