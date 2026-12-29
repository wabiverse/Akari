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
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend

  extension Kraken
  {
    /// The code of a node in a small box, with completions and errors as it is typed. What was typed counts once command
    /// return is pressed or the box is left.
    struct CodeBox: View
    {
      let code: String
      let width: Double
      var height = 230.0
      let commit: (String) -> Void

      var body: some View
      {
        NativeView(make: { CodeBoxView() },
                   update: { [code, commit] view in
                     view.document.commit = commit
                     view.document.show(code, isEditing: view.surface.isEditing)
                   },
                   size: { [width, height] _ in ViewSize(width, height) })
      }
    }

    /// The box keeps the code of its node beside the surface that edits it.
    final class CodeBoxView: NSView, Dismantling
    {
      let document: Nodes.Script.Document
      let surface: ScriptEditorSurface

      override var isFlipped: Bool
      {
        true
      }

      init()
      {
        let document = Nodes.Script.Document()
        self.document = document
        surface = ScriptEditorSurface(script: document)
        super.init(frame: .zero)
        addSubview(surface)
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      override func setFrameSize(_ size: NSSize)
      {
        super.setFrameSize(size)
        surface.frame = bounds
      }

      /// The view can go while the caret is still in it, and what was typed counts then too.
      func dismantle()
      {
        document.left()
        surface.dismantle()
      }
    }
  }
#endif
