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

import AkariCore
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.SceneEdit
{
  /// Adds a title that is laid over the camera's finished frame, on top of the ones already there, and returns its path.
  nonisolated static func addTitle(_ stage: UsdStage,
                                   _ kind: Akari.Title.Kind,
                                   named name: String? = nil) -> String
  {
    let home = Sdf.Path(Akari.Title.home)
    let path = uniqueChild(stage, home, name ?? kind.rawValue)

    return Kraken.Authoring.inDepartment(stage, for: path)
    {
      stage.definePrim(home, type: "Scope")

      let prim = stage.definePrim(path, type: "Scope")
      prim.akari.title.kind = Tf.Token(kind.rawValue)
      prim.akari.title.opacity = 1
      switch kind
      {
        case .text:
          prim.akari.title.text = "Title"
        case .image:
          prim.akari.title.size = 0.3
        case .color:
          prim.akari.title.color = Pixar.GfVec3f(0, 0, 0)
      }
      return path.string
    }
  }

  /// Sets the picture a title shows, or takes it off with no file.
  @discardableResult
  nonisolated static func setTitleImage(_ stage: UsdStage,
                                        _ path: String,
                                        _ file: URL?) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      let name = Tf.Token("akari:title:image")
      let attribute = prim.attribute(named: name) ?? prim.createAttribute(name: name, typeName: .asset)
      return attribute?.set(Pixar.SdfAssetPath(std.string(file.map { link(to: $0, stage) } ?? ""))) ?? false
    }
  }
}

// MARK: layout

extension Kraken.Layout
{
  /// Adds a title over the camera's frame and selects it, ready to edit in its panel.
  func addTitle(_ kind: Akari.Title.Kind)
  {
    if mode == .edit { exitEdit() }
    checkpoint("Add \(kind.rawValue) Title")
    onStage
    { [self] stage in
      let path = Kraken.SceneEdit.addTitle(stage, kind)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }

        primsChanged()
        select([path])
      }
    }
  }
}
