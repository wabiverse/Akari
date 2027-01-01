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

extension Kraken
{
  /// The menu that picks a model for a node, from the asset library or from a file.
  @MainActor
  enum ModelMenu
  {
    /// What a field shows for a model, which asks for one while there is none.
    static func title(_ model: String) -> String
    {
      guard !model.isEmpty else { return "Pick a Model" }

      return (model as NSString).pathExtension.hasPrefix("usd") ? (model as NSString).lastPathComponent : model
    }

    /// The models of every library by their catalogs, such as props or furniture, with the chosen one checked.
    /// A file beside `scene` goes by its name there.
    static func entries(chosen: String,
                        beside scene: URL?,
                        pick: @escaping (String) -> Void) -> [MenuEntry]
    {
      let shelves = shelves(chosen: chosen, pick: pick)
      #if os(macOS)
        return shelves + [
          .separator,
          MenuEntry(title: "From a File…") { choose(beside: scene, pick) },
        ]
      #else
        return shelves
      #endif
    }

    private static func shelves(chosen: String,
                                pick: @escaping (String) -> Void) -> [MenuEntry]
    {
      let models = AssetLibrary.shared.assets.filter { $0.kind == .model }
      guard !models.isEmpty else { return [.header(AssetLibrary.shared.scanning ? "Loading the Library" : "The Library Is Empty")] }

      return Dictionary(grouping: models) { $0.catalog.dropFirst().first ?? $0.catalog.first ?? "Other" }
        .sorted { $0.key < $1.key }
        .map
        { shelf, models in
          MenuEntry.submenu(shelf, models.sorted { $0.name < $1.name }.map
          { model in
            MenuEntry(title: model.name, checked: model.name == chosen) { pick(model.name) }
          })
        }
    }

    #if os(macOS)
      private static func choose(beside scene: URL?,
                                 _ pick: @escaping (String) -> Void)
      {
        let request = FileRequest("Pick a Model",
                                  action: "Pick",
                                  filter: .scenes)
        FileBrowser.askOne(request)
        { file in
          pick(SceneEdit.assetPath(file.path, inside: scene?.deletingLastPathComponent()))
        }
      }
    #endif
  }
}
