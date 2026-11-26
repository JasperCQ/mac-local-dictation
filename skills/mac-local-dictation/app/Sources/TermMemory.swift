import Foundation

// The persistent store contains spelling pairs only, never the draft or its surroundings.
final class TermMemory {
    struct Entry: Codable, Equatable { let heard: String; let written: String }
    let defaults: UserDefaults
    private let key = "DictationTermCorrections"
    private(set) var entries: [Entry]
    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries = defaults.data(forKey:key).flatMap { try? JSONDecoder().decode([Entry].self, from:$0) } ?? []
    }
    private let seeds = ["Codex","README","Claude"]
    var hints: String {
        var seen = Set<String>()
        return (entries.reversed().map(\.written) + seeds).filter { seen.insert($0).inserted }.prefix(64).joined(separator:" ")
    }
    static func english(_ s: String) -> Bool {
        s.range(of:#"^[A-Za-z][A-Za-z0-9_.+-]{0,39}$"#, options:.regularExpression) != nil
    }
    static func permitted(_ source: String, _ replacement: String) -> Bool {
        guard source != replacement, !source.isEmpty, source.count <= 40, replacement.count >= 2 else { return false }
        if english(replacement) {
            return english(source) || source.range(of:#"^[\p{Han}]{1,8}$"#, options:.regularExpression) != nil
        }
        guard [source,replacement].allSatisfy({ $0.range(of:#"^[\p{Han}]{2,8}$"#, options:.regularExpression) != nil }) else { return false }
        return source.applyingTransform(.mandarinToLatin,reverse:false) == replacement.applyingTransform(.mandarinToLatin,reverse:false)
    }
    func remember(_ source: String, _ replacement: String) {
        guard Self.permitted(source,replacement) else { return }
        entries.removeAll { $0.heard.caseInsensitiveCompare(source) == .orderedSame }
        entries = entries.compactMap { entry in
            guard entry.written == source else { return entry }
            return entry.heard == replacement ? nil : Entry(heard:entry.heard,written:replacement)
        }
        entries.append(Entry(heard:source,written:replacement))
        entries = Array(entries.suffix(128))
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data,forKey:key) }
    }
    func corrected(_ text: String) -> String {
        let rules = Array(entries.reversed()) + seeds.map { Entry(heard:$0,written:$0) }
        var map = [String:String]()
        for rule in rules where map[rule.heard.lowercased()] == nil { map[rule.heard.lowercased()] = rule.written }
        let expressions = map.keys.sorted { $0.count > $1.count }.map { word -> String in
            let literal = NSRegularExpression.escapedPattern(for:word)
            return Self.english(word) ? "(?<![a-zA-Z0-9_])" + literal + "(?![a-zA-Z0-9_])" : literal
        }
        guard let regex = try? NSRegularExpression(pattern:expressions.joined(separator:"|"), options:.caseInsensitive) else { return text }
        let result = NSMutableString(string:text)
        for m in regex.matches(in:text,range:NSRange(text.startIndex...,in:text)).reversed() {
            let key = (text as NSString).substring(with:m.range).lowercased()
            if let replacement = map[key] { result.replaceCharacters(in:m.range,with:replacement) }
        }
        return result as String
    }
    // Expand a one-letter edit (READM → README) to the complete technical term.
    static func change(from before: String, to after: String) -> Entry? {
        let a = Array(before), b = Array(after)
        var left = 0, endA = a.count, endB = b.count
        while left < min(endA,endB), a[left] == b[left] { left += 1 }
        guard left < max(endA,endB) else { return nil }
        while endA > left, endB > left, a[endA-1] == b[endB-1] { endA -= 1; endB -= 1 }
        while left > 0, asciiWord(a[left-1]) { left -= 1 }
        while endA < a.count, endB < b.count, asciiWord(a[endA]) { endA += 1; endB += 1 }
        let x = String(a[left..<endA]), y = String(b[left..<endB])
        return permitted(x,y) ? Entry(heard:x,written:y) : nil
    }
    static func asciiWord(_ char: Character) -> Bool {
        char.isASCII && (char.isLetter || char.isNumber || "_+-".contains(char))
    }
}
