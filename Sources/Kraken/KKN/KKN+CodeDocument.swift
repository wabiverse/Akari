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

extension Kraken
{
  /// the Swift that a code editor works on, such as a scene's script or the code of a node
  @MainActor
  protocol CodeDocument: AnyObject
  {
    var text: String { get }

    /// whether the code is a file of its own, which can be saved and halted
    var isFile: Bool { get }

    var isRunning: Bool { get }

    /// is called when the document puts a whole new text in place
    var onText: (String) -> Void { get set }

    /// is called with what the language server says about the text
    var onDiagnostics: ([SwiftLanguageServer.Diagnostic]) -> Void { get set }

    /// takes what was typed
    func changed(_ text: String)

    /// is called when the editor loses the keyboard
    func left()

    func run()

    func save()

    func halt()

    /// asks what could be typed at a place in the text
    func completions(line: Int,
                     column: Int) async -> [SwiftLanguageServer.Completion]
  }
}

extension Kraken.ScriptEditor: Kraken.CodeDocument
{
  var isFile: Bool
  {
    true
  }

  var isRunning: Bool
  {
    phase == .running
  }

  var onDiagnostics: ([Kraken.SwiftLanguageServer.Diagnostic]) -> Void
  {
    get { language.onDiagnostics }
    set { language.onDiagnostics = newValue }
  }

  func left() {}

  func save()
  {
    save(then: {})
  }

  func completions(line: Int,
                   column: Int) async -> [Kraken.SwiftLanguageServer.Completion]
  {
    await language.completions(line: line, column: column)
  }
}
