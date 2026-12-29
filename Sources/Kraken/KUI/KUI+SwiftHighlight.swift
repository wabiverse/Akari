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
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// The swift console colors, which the highlighting and the prim icons share.
  enum Synthwave
  {
    static let pink = PlatformColor(srgbRed: 1, green: 0.43, blue: 0.72, alpha: 1)
    static let cyan = PlatformColor(srgbRed: 0.43, green: 0.82, blue: 1, alpha: 1)
    static let magenta = PlatformColor(srgbRed: 0.95, green: 0.58, blue: 0.92, alpha: 1)
    static let violet = PlatformColor(srgbRed: 0.68, green: 0.58, blue: 1, alpha: 1)
    static let lavender = PlatformColor(srgbRed: 0.82, green: 0.74, blue: 1, alpha: 1)
    static let orange = PlatformColor(srgbRed: 1, green: 0.72, blue: 0.45, alpha: 1)
    static let gold = PlatformColor(srgbRed: 1, green: 0.86, blue: 0.45, alpha: 1)
    static let mint = PlatformColor(srgbRed: 0.45, green: 0.94, blue: 0.8, alpha: 1)
    static let green = PlatformColor(srgbRed: 0.55, green: 0.95, blue: 0.58, alpha: 1)
    /// A soft, yellowish green for xforms, kept apart from the brighter camera green and the bluer mint.
    static let sage = PlatformColor(srgbRed: 0.72, green: 0.86, blue: 0.56, alpha: 1)
    static let coral = PlatformColor(srgbRed: 1, green: 0.47, blue: 0.5, alpha: 1)
    static let red = PlatformColor(srgbRed: 1, green: 0.36, blue: 0.5, alpha: 1)
    static let text = PlatformColor(srgbRed: 0.88, green: 0.87, blue: 0.93, alpha: 1)
    static let dim = PlatformColor(srgbRed: 0.55, green: 0.53, blue: 0.64, alpha: 1)
    static let comment = PlatformColor(srgbRed: 0.47, green: 0.45, blue: 0.56, alpha: 1)
    static let background = PlatformColor(srgbRed: 0.105, green: 0.105, blue: 0.105, alpha: 1)
    static let field = PlatformColor(srgbRed: 0.135, green: 0.135, blue: 0.135, alpha: 1)

    /// A sunset from pink down to cyan, with one color per row of the console wordmark.
    static let horizon = [
      pink,
      PlatformColor(srgbRed: 0.93, green: 0.44, blue: 0.81, alpha: 1),
      PlatformColor(srgbRed: 0.82, green: 0.47, blue: 0.9, alpha: 1),
      violet,
      PlatformColor(srgbRed: 0.54, green: 0.7, blue: 1, alpha: 1),
      cyan,
    ]

    @MainActor static let font = PlatformFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    @MainActor static let bold = PlatformFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
  }

  /// Colors swift source by its tokens. It lexes instead of parsing, so half typed code still gets colors.
  enum SwiftHighlight
  {
    enum Role: Equatable
    {
      case plain
      case keyword
      case type
      case member
      case function
      case string
      case number
      case comment
      case directive
      /// A word that makes a prim, which gets the color of its icon.
      case prim(PrimIcon)

      var color: PlatformColor
      {
        switch self
        {
          case .plain: Synthwave.text
          case .keyword: Synthwave.pink
          case .type: Synthwave.cyan
          case .member: Synthwave.magenta
          case .function: Synthwave.mint
          case .string: Synthwave.orange
          case .number: Synthwave.violet
          case .comment: Synthwave.comment
          case .directive: Synthwave.gold
          case let .prim(icon): icon.tint
        }
      }
    }

    struct Token: Equatable
    {
      /// The utf16 range of the token, which is how NSString and the text views count.
      var range: NSRange
      var role: Role
    }

    static let keywords: Set<String> = [
      "actor",
      "any",
      "as",
      "associatedtype",
      "async",
      "await",
      "break",
      "case",
      "catch",
      "class",
      "continue",
      "default",
      "defer",
      "deinit",
      "do",
      "else",
      "enum",
      "extension",
      "fallthrough",
      "false",
      "fileprivate",
      "final",
      "for",
      "func",
      "guard",
      "if",
      "import",
      "in",
      "init",
      "inout",
      "internal",
      "is",
      "lazy",
      "let",
      "mutating",
      "nil",
      "nonisolated",
      "open",
      "operator",
      "override",
      "private",
      "protocol",
      "public",
      "repeat",
      "rethrows",
      "return",
      "self",
      "Self",
      "some",
      "static",
      "struct",
      "subscript",
      "super",
      "switch",
      "throw",
      "throws",
      "true",
      "try",
      "typealias",
      "var",
      "weak",
      "where",
      "while",
      "consuming",
      "borrowing",
      "sending",
    ]

    /// Returns the role of each token in the source, and leaves plain text out.
    static func tokens(_ source: String) -> [Token]
    {
      let text = Array(source.utf16)
      var tokens: [Token] = []
      var i = 0

      func at(_ k: Int) -> UInt16
      {
        k < text.count ? text[k] : 0
      }
      func isDigit(_ c: UInt16) -> Bool
      {
        (48 ... 57).contains(c)
      }
      func isWord(_ c: UInt16) -> Bool
      {
        let underscore = c == 95
        let letter = (65 ... 90).contains(c) || (97 ... 122).contains(c)

        // Anything past ascii counts, so names written in other scripts stay whole.
        let wide = c > 127
        return underscore
          || letter
          || isDigit(c)
          || wide
      }

      /// Tells whether a dot at k is the decimal point of a number, with a digit right after it.
      func isDecimalPoint(_ k: Int) -> Bool
      {
        at(k) == 46 && isDigit(at(k + 1))
      }
      func add(_ start: Int,
               _ role: Role)
      {
        // A token never runs past the end, whatever a scan above stepped over.
        i = min(i, text.count)
        tokens.append(Token(range: NSRange(location: start, length: i - start), role: role))
      }

      /// Finds the last character before k that isn't a space, to tell members and calls apart.
      func previous(_ k: Int) -> UInt16
      {
        let blanks: Set<UInt16> = [
          32,
          9,
          10,
        ]
        var j = k - 1
        while j >= 0, blanks.contains(text[j])
        {
          j -= 1
        }
        return j >= 0 ? text[j] : 0
      }

      while i < text.count
      {
        let c = text[i]
        let start = i

        if c == 47, at(i + 1) == 47
        {
          while i < text.count, text[i] != 10
          {
            i += 1
          }
          add(start, .comment)
        }
        else if c == 47, at(i + 1) == 42
        {
          // Block comments nest in swift.
          var depth = 0
          repeat
          {
            if at(i) == 47, at(i + 1) == 42
            {
              depth += 1
              i += 2
            }
            else if at(i) == 42, at(i + 1) == 47
            {
              depth -= 1
              i += 2
            }
            else
            {
              i += 1
            }
          }
          while depth > 0 && i < text.count
          add(start, .comment)
        }
        else if c == 34
        {
          let triple = at(i + 1) == 34 && at(i + 2) == 34
          i += triple ? 3 : 1
          while i < text.count
          {
            // A backslash escapes the next character.
            if text[i] == 92
            {
              // A backslash typed last has nothing after it to escape.
              i = min(i + 2, text.count)
              continue
            }

            if triple, text[i] == 34, at(i + 1) == 34, at(i + 2) == 34
            {
              i += 3
              break
            }
            if !triple, text[i] == 34
            {
              i += 1
              break
            }
            if !triple, text[i] == 10 { break }
            i += 1
          }
          add(start, .string)
        }
        // A number can start with its decimal point, like .5, but a dot after a word is a member, as in a.5.
        else if isDigit(c) || isDecimalPoint(i) && !isWord(previous(i))
        {
          while i < text.count, isWord(text[i]) || isDecimalPoint(i)
          {
            i += 1
          }
          add(start, .number)
        }
        else if c == 64 || c == 35, isWord(at(i + 1))
        {
          i += 1
          while i < text.count, isWord(text[i])
          {
            i += 1
          }
          add(start, .directive)
        }
        else if c == 36, isDigit(at(i + 1))
        {
          i += 1
          while i < text.count, isDigit(text[i])
          {
            i += 1
          }
          add(start, .member)
        }
        else if isWord(c)
        {
          while i < text.count, isWord(text[i])
          {
            i += 1
          }
          let word = String(utf16CodeUnits: Array(text[start ..< i]), count: i - start)
          let afterDot = previous(start) == 46
          let capitalized = word.first?.isUppercase == true

          // A word is called when a parenthesis or a trailing closure comes after it.
          let parenthesis = at(i) == 40
          let brace = at(i) == 123
          let spacedBrace = at(i) == 32 && at(i + 1) == 123
          let calls = parenthesis
            || brace
            || spacedBrace

          // A kind like .cube or a builder like Sphere makes a prim, while a lowercase word on its own is just a name.
          if let icon = PrimIcon(script: word), afterDot || capitalized
          {
            add(start, .prim(icon))
          }
          else if !afterDot, keywords.contains(word)
          {
            add(start, .keyword)
          }
          else if afterDot
          {
            add(start, calls ? .function : .member)
          }
          else if capitalized
          {
            add(start, .type)
          }
          else if calls
          {
            add(start, .function)
          }
        }
        else
        {
          i += 1
        }
      }

      return tokens
    }

    /// Returns the prims a cell makes, in the order it names them.
    static func prims(_ source: String) -> [PrimIcon]
    {
      tokens(source).compactMap
      { token in
        if case let .prim(icon) = token.role { icon } else { nil }
      }
    }

    /// Colors the tokens of the source in place and keeps the other attributes.
    @MainActor
    static func color(_ text: NSMutableAttributedString,
                      source: String,
                      offset: Int = 0)
    {
      for token in tokens(source)
      {
        let range = NSRange(location: token.range.location + offset, length: token.range.length)
        // An attribute past the end of the storage throws, and text that changed under it must not take Kraken down.
        guard range.upperBound <= text.length else { continue }

        text.addAttribute(.foregroundColor,
                          value: token.role.color,
                          range: range)
        if case .prim = token.role
        {
          text.addAttribute(.font,
                            value: Synthwave.bold,
                            range: range)
        }
      }
    }
  }
}
