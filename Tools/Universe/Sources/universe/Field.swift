import Foundation

// a single line of editable text with a cursor
struct Field
{
  var text: String
  var cursor: Int

  init(_ text: String)
  {
    self.text = text
    cursor = text.count
  }

  // true when the key was an edit this field took
  mutating func handle(_ key: Key) -> Bool
  {
    var characters = Array(text)
    switch key
    {
      case .left: cursor = max(cursor - 1, 0)
      case .right: cursor = min(cursor + 1, characters.count)
      case .home, .control("a"): cursor = 0
      case .end, .control("e"): cursor = characters.count
      case .backspace:
        guard cursor > 0 else { return true }
        characters.remove(at: cursor - 1)
        cursor -= 1
      case .delete, .control("d"):
        guard cursor < characters.count else { return true }
        characters.remove(at: cursor)
      case .control("u"):
        characters.removeAll()
        cursor = 0
      case .control("w"):
        // the word before the cursor, and the separators after it
        var start = cursor
        while start > 0, "/ .-_:".contains(characters[start - 1]) { start -= 1 }
        while start > 0, !"/ .-_:".contains(characters[start - 1]) { start -= 1 }
        characters.removeSubrange(start ..< cursor)
        cursor = start
      case let .character(character):
        characters.insert(character, at: cursor)
        cursor += 1
      default: return false
    }
    text = String(characters)
    return true
  }

  // the visible part of the text with a block cursor, scrolled so the cursor stays in view
  func rendered(width: Int, focused: Bool, placeholder: String) -> (String, Int)
  {
    guard width > 2 else { return ("", 0) }

    if text.isEmpty, !focused
    {
      let shown = String(placeholder.prefix(width))
      return (Style.muted + Style.italic + shown + Style.reset, shown.count)
    }

    let characters = Array(text)
    let start = max(0, cursor - width + 2)
    let end = min(characters.count, start + width - 1)
    var output = Style.text
    for index in start ..< end
    {
      let character = String(characters[index])
      output += focused && index == cursor ? Style.reset + "\u{1b}[7m" + character + Style.reset + Style.text : character
    }
    var visible = end - start
    if focused, cursor >= end
    {
      output += "\u{1b}[7m \u{1b}[27m"
      visible += 1
    }
    if text.isEmpty, focused
    {
      let room = width - visible
      if room > 0
      {
        output += Style.muted + Style.italic + String(placeholder.prefix(room)) + Style.reset
        visible += min(room, placeholder.count)
      }
    }
    return (output + Style.reset, visible)
  }

  // the whole text over as many rows as it needs with a block cursor, or the placeholder while empty
  func rows(width: Int, focused: Bool, enabled: Bool, placeholder: String) -> [(String, Int)]
  {
    guard width > 2 else { return [("", 0)] }

    let isPlaceholder = text.isEmpty && enabled
    let style = isPlaceholder ? Style.muted + Style.italic : enabled ? Style.text : Style.faint
    var characters = Array(isPlaceholder ? placeholder : text)
    // the cursor needs a cell of its own after the last character
    if focused, !isPlaceholder { characters.append(" ") }
    if characters.isEmpty { return [("", 0)] }

    return stride(from: 0, to: characters.count, by: width).map
    { start in
      let end = min(start + width, characters.count)
      var output = style
      for index in start ..< end
      {
        let character = String(characters[index])
        output += focused && index == cursor ? "\u{1b}[7m" + character + "\u{1b}[27m" : character
      }
      return (output + Style.reset, end - start)
    }
  }
}
