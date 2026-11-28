import Foundation

/// Cleans SMS text before parsing: Arabic-Indic digits become 0-9, invisible
/// direction marks are removed, and line endings are unified.
public enum TextNormalizer {
    public static func normalize(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0660...0x0669:
                out.append(Unicode.Scalar(scalar.value - 0x0660 + 0x30)!)
            case 0x06F0...0x06F9:
                out.append(Unicode.Scalar(scalar.value - 0x06F0 + 0x30)!)
            case 0x200E, 0x200F, 0x061C, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF:
                continue
            case 0x00A0, 0x202F:
                out.append(" ")
            case 0x0D:
                out.append("\n")
            default:
                out.append(scalar)
            }
        }
        return String(out)
    }
}

enum RX {
    /// Returns the full match and every capture group of the first match, or nil.
    static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return (0..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : ns.substring(with: range)
        }
    }
}
