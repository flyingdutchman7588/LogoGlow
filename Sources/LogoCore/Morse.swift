import Foundation

/// A message as flashes. A dot is one unit long, a dash three; the gaps are one unit within
/// a letter, three between letters and seven between words.
public struct Morse: Sendable, Equatable {
  /// Lit for `on` units, then dim for `gap` units. `index` is the letter's place in `text`.
  public struct Flash: Sendable, Equatable { public var on, gap: Double, index: Int }
  public static let unit = 0.3, longest = 100
  public static let table: [Character: String] = [
    "A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".", "F": "..-.", "G": "--.", "H": "....", "I": "..",
    "J": ".---", "K": "-.-", "L": ".-..", "M": "--", "N": "-.", "O": "---", "P": ".--.", "Q": "--.-", "R": ".-.",
    "S": "...", "T": "-", "U": "..-", "V": "...-", "W": ".--", "X": "-..-", "Y": "-.--", "Z": "--..",
    "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-", "5": ".....", "6": "-....", "7": "--...",
    "8": "---..", "9": "----.", ".": ".-.-.-", ",": "--..--", "?": "..--..", "'": ".----.", "!": "-.-.--",
    "/": "-..-.", "(": "-.--.", ")": "-.--.-", "&": ".-...", ":": "---...", ";": "-.-.-.", "=": "-...-",
    "+": ".-.-.", "-": "-....-", "\"": ".-..-.", "@": ".--.-."]
  /// What is really sent: capitals, single spaces, without the characters Morse doesn't have.
  public let text: String
  public let skipped: String
  public let flashes: [Flash]

  public init(_ message: String) {
    let plain = message.replacingOccurrences(of: "’", with: "'").folding(options: .diacriticInsensitive, locale: nil).uppercased()
    var out = "", bad = ""
    for c in plain {
      if c.isWhitespace { if !out.isEmpty, out.last != " " { out.append(" ") } }
      else if Self.table[c] != nil { out.append(c) } else if !bad.contains(c) { bad.append(c) }
    }
    text = String(out.prefix(Self.longest)).trimmingCharacters(in: .whitespaces); skipped = bad
    var all: [Flash] = []
    for (i, c) in text.enumerated() {
      guard let code = Self.table[c] else { all[all.count - 1].gap = 7; continue }
      for s in code { all.append(Flash(on: s == "." ? 1 : 3, gap: 1, index: i)) }
      all[all.count - 1].gap = 3
    }
    flashes = all
  }
  public static func code(for c: Character) -> String { (table[c] ?? "").replacingOccurrences(of: ".", with: "·").replacingOccurrences(of: "-", with: "–") }
  public var seconds: Double { flashes.reduce(0) { $0 + $1.on + $1.gap } * Self.unit }

  /// Reads flashes back: (seconds lit, seconds dim after). For the tests and the hardware check.
  public static func decode(_ seen: [(on: Double, gap: Double)]) -> String {
    let letters = Dictionary(uniqueKeysWithValues: table.map { ($1, $0) }); var out = "", code = ""
    for (i, s) in seen.enumerated() {
      code += s.on < 2 * unit ? "." : "-"
      if i == seen.count - 1 || s.gap > 2 * unit { out.append(letters[code] ?? "#"); code = "" }
      if i < seen.count - 1, s.gap > 5 * unit { out.append(" ") }
    }
    return out
  }
}
