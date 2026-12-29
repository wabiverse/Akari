/* -----------------------------------------------------------------
 * :: :  A  K  A  R  I  :                                         ::
 * -----------------------------------------------------------------
 * Redistribution  and  use  in  source  and  binary  forms, with or
 * without  modification,  are permitted provided that the following
 * conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *
 * 2. Redistributions  in  binary  form  must  reproduce  the  above
 *    copyright  notice,  this  list of conditions and the following
 *    disclaimer   in   the  documentation  and/or  other  materials
 *    provided with the distribution.
 *
 * 3. Neither the name of  the copyright holder nor the names of its
 *    contributors  may  be  used  to  endorse  or  promote products
 *    derived  from  this  software  without  specific prior written
 *    permission.
 *
 * THIS   SOFTWARE   IS   PROVIDED  BY  THE  COPYRIGHT  HOLDERS  AND
 * CONTRIBUTORS  "AS  IS"  AND  ANY  EXPRESS  OR IMPLIED WARRANTIES,
 * INCLUDING,   BUT  NOT  LIMITED  TO,  THE  IMPLIED  WARRANTIES  OF
 * MERCHANTABILITY   AND   FITNESS  FOR  A  PARTICULAR  PURPOSE  ARE
 * DISCLAIMED.   IN   NO   EVENT   SHALL  THE  COPYRIGHT  HOLDER  OR
 * CONTRIBUTORS  BE  LIABLE  FOR  ANY  DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL,  EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED  TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF
 * USE,  DATA,  OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED
 * AND  ON  ANY  THEORY  OF  LIABILITY,  WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN
 * ANY  WAY  OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 *
 *                               Copyright (C) 2026 Wabi Foundation.
 *                                              All rights reserved.
 * -----------------------------------------------------------------
 *  . x x x . o o o . x x x . : : : .    o  x  o    . : : : .
 * ----------------------------------------------------------------- */

import Foundation

/// the keys the screen understands, decoded from raw terminal input
enum Key: Equatable
{
  case up
  case down
  case left
  case right
  case pageUp
  case pageDown
  case home
  case end
  case enter
  case escape
  case tab
  case backTab
  case backspace
  case delete
  case character(Character)
  case control(Character)
}

/// raw input, the alternate screen and drawing a whole frame at once
final class Terminal
{
  private var original = termios()
  private var active = false

  var size: (width: Int, height: Int)
  {
    var window = winsize()
    if ioctl(STDOUT_FILENO, TIOCGWINSZ, &window) == 0, window.ws_col > 0
    {
      return (Int(window.ws_col), Int(window.ws_row))
    }
    return (100, 30)
  }

  func start()
  {
    guard !active else { return }

    tcgetattr(STDIN_FILENO, &original)
    var raw = original
    raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG | IEXTEN)
    raw.c_iflag &= ~tcflag_t(IXON | ICRNL | BRKINT | INPCK | ISTRIP)

    // a read gives up after a tenth of a second so the screen can follow a resize
    withUnsafeMutableBytes(of: &raw.c_cc)
    { bytes in
      bytes[Int(VMIN)] = 0
      bytes[Int(VTIME)] = 1
    }
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)

    write("\u{1b}[?1049h\u{1b}[?25l")
    active = true
  }

  func stop()
  {
    guard active else { return }

    write("\u{1b}[0m\u{1b}[?25h\u{1b}[?1049l")
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &original)
    active = false
  }

  func write(_ text: String)
  {
    fputs(text, stdout)
    fflush(stdout)
  }

  func draw(_ lines: [String])
  {
    var frame = "\u{1b}[H"
    for (row, line) in lines.enumerated()
    {
      frame += "\u{1b}[\(row + 1);1H" + line + Style.reset + "\u{1b}[K"
    }
    frame += "\u{1b}[J"
    write(frame)
  }

  /// how far a styled line's text reaches, without its styles or the blanks that fill it
  static func visibleWidth(_ line: String) -> Int
  {
    var visible = line.replacingOccurrences(of: "\u{1b}\\[[0-9;?]*[A-Za-z]",
                                            with: "",
                                            options: .regularExpression)
    while visible.last == " "
    {
      visible.removeLast()
    }
    return visible.count
  }

  /// the visible columns from start up to end of a styled line, with the styles active at start
  static func slice(_ line: String,
                    from start: Int,
                    to end: Int) -> String
  {
    var output = ""
    var active = ""
    var column = 0
    var started = false
    var characters = line.makeIterator()

    while let character = characters.next()
    {
      if character == "\u{1b}"
      {
        var sequence = String(character)
        while let next = characters.next()
        {
          sequence.append(next)
          if next.isLetter, sequence.count > 2 { break }
        }
        active = sequence == Style.reset ? "" : active + sequence
        if started { output += sequence }
        continue
      }
      if column >= end { break }
      if column >= start
      {
        if !started
        {
          output += active
          started = true
        }
        output.append(character)
      }
      column += 1
    }
    // a line shorter than start still takes its place
    if column < end, column >= start || !started
    {
      output += Style.reset + String(repeating: " ", count: end - max(column, start))
    }
    return output + Style.reset
  }

  /// every key waiting, empty when none came within a tenth of a second
  func keys() -> [Key]
  {
    var buffer = [UInt8](repeating: 0, count: 256)
    let count = read(STDIN_FILENO, &buffer, buffer.count)
    guard count > 0 else { return [] }

    return Terminal.decode(Array(buffer[0 ..< count]))
  }

  /// one key at a time, waiting as long as it takes
  func waitForKey() -> Key
  {
    while true
    {
      if let key = keys().first { return key }
    }
  }

  static func decode(_ bytes: [UInt8]) -> [Key]
  {
    var keys = [Key]()
    var index = 0

    let sequences: [([UInt8], Key)] = [
      (Array("[A".utf8), .up),
      (Array("[B".utf8), .down),
      (Array("[C".utf8), .right),
      (Array("[D".utf8), .left),
      (Array("OA".utf8), .up),
      (Array("OB".utf8), .down),
      (Array("OC".utf8), .right),
      (Array("OD".utf8), .left),
      (Array("[5~".utf8), .pageUp),
      (Array("[6~".utf8), .pageDown),
      (Array("[3~".utf8), .delete),
      (Array("[H".utf8), .home),
      (Array("[F".utf8), .end),
      (Array("[1~".utf8), .home),
      (Array("[4~".utf8), .end),
      (Array("OH".utf8), .home),
      (Array("OF".utf8), .end),
      (Array("[Z".utf8), .backTab),
    ]

    while index < bytes.count
    {
      let byte = bytes[index]
      switch byte
      {
        case 0x1B:
          let rest = Array(bytes[(index + 1)...])
          if let (sequence, key) = sequences.first(where: { rest.starts(with: $0.0) })
          {
            keys.append(key)
            index += 1 + sequence.count
          }
          else
          {
            keys.append(.escape)
            index += 1
          }
          continue
        case 13,
             10: keys.append(.enter)
        case 9: keys.append(.tab)
        case 127,
             8: keys.append(.backspace)
        case 1 ... 26: keys.append(.control(Character(UnicodeScalar(byte + 96))))
        default:
          // a utf8 character spans as many bytes as its lead byte says
          let length = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : byte >= 0xC0 ? 2 : 1
          let end = min(index + length, bytes.count)
          if let text = String(bytes: bytes[index ..< end], encoding: .utf8)
          {
            keys += text.map { .character($0) }
          }
          index = end
          continue
      }
      index += 1
    }
    return keys
  }
}

/// truecolor styles in pink, cyan and white over a deep indigo
enum Style
{
  static let reset = "\u{1b}[0m"
  static let bold = "\u{1b}[1m"
  static let dim = "\u{1b}[2m"
  static let italic = "\u{1b}[3m"
  static let underline = "\u{1b}[4m"

  static func color(_ red: Int,
                    _ green: Int,
                    _ blue: Int) -> String
  {
    "\u{1b}[38;2;\(red);\(green);\(blue)m"
  }

  static func background(_ red: Int,
                         _ green: Int,
                         _ blue: Int) -> String
  {
    "\u{1b}[48;2;\(red);\(green);\(blue)m"
  }

  static let text = color(242, 240, 255)
  static let muted = color(160, 148, 214)
  static let faint = color(112, 100, 166)
  static let rose = color(255, 64, 170)
  static let coral = color(255, 120, 210)
  static let gold = color(255, 110, 199)
  static let mint = color(0, 232, 255)
  static let sky = color(255, 255, 255)
  static let violet = color(170, 116, 255)
  static let red = color(255, 72, 96)

  static let selection = background(48, 22, 84)
  static let panel = background(26, 18, 52)
  static let field = background(42, 30, 78)
  static let focused = background(78, 30, 112)
  static let chip = background(52, 26, 92)

  static let pink = (255, 64, 170)
  static let cyan = (0, 232, 255)

  /// a blend from pink to cyan, one color per character
  static func gradient(_ text: String,
                       from start: (Int, Int, Int) = pink,
                       to end: (Int, Int, Int) = cyan) -> String
  {
    let characters = Array(text)
    let steps = max(characters.count - 1, 1)
    return characters.enumerated().map
    { index, character in
      let t = Double(index) / Double(steps)
      let red = Int(Double(start.0) + (Double(end.0) - Double(start.0)) * t)
      let green = Int(Double(start.1) + (Double(end.1) - Double(start.1)) * t)
      let blue = Int(Double(start.2) + (Double(end.2) - Double(start.2)) * t)
      return color(red, green, blue) + String(character)
    }.joined() + reset
  }
}

/// one screen row, styled pieces that never run past the width
struct Line
{
  let limit: Int
  var background = ""
  private(set) var text = ""
  private(set) var width = 0

  init(_ limit: Int,
       background: String = "")
  {
    self.limit = limit
    self.background = background
    text = background
  }

  /// ends the piece before a column, so one cell never runs into the next
  mutating func add(_ piece: String,
                    _ style: String = "",
                    until column: Int? = nil)
  {
    let room = min(column ?? limit, limit) - width
    guard room > 0, !piece.isEmpty else { return }

    var fitted = piece
    if fitted.count > room
    {
      fitted = String(fitted.prefix(max(room - 1, 0))) + "…"
    }
    text += background + style + fitted + Style.reset + background
    width += fitted.count
  }

  /// already styled text whose visible width is known, like a gradient
  mutating func addStyled(_ styled: String,
                          width visible: Int)
  {
    guard width + visible <= limit else { return }

    text += styled + background
    width += visible
  }

  mutating func pad(to column: Int)
  {
    if column > width { add(String(repeating: " ", count: min(column, limit) - width)) }
  }

  mutating func fill()
  {
    pad(to: limit)
  }
}
