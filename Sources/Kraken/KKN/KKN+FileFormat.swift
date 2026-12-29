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
  /// The kinds of file that aren't usd and that Kraken imports into the open scene, whatever they hold.
  enum FileFormat: String, CaseIterable
  {
    case gltf
    case bvh
    case obj
    case stl

    /// Every file ending that can be imported.
    nonisolated static let extensions = Set(allCases.flatMap(\.extensions))

    /// The format of a file by its ending, or nil when Kraken can't import it.
    nonisolated init?(of url: URL)
    {
      let ending = url.pathExtension.lowercased()
      guard let format = Self.allCases.first(where: { $0.extensions.contains(ending) }) else { return nil }

      self = format
    }

    /// The name the import menu shows.
    var label: String
    {
      switch self
      {
        case .gltf: "glTF 2.0 (.glb, .gltf)"
        case .bvh: "Motion Capture (.bvh)"
        case .obj: "Wavefront (.obj)"
        case .stl: "STL (.stl)"
      }
    }

    /// The endings that files of this format have.
    nonisolated var extensions: Set<String>
    {
      switch self
      {
        case .gltf: GltfImport.extensions
        case .bvh: BvhImport.extensions
        default: [rawValue]
      }
    }

    /// The name an import has in the undo history.
    nonisolated var name: String
    {
      switch self
      {
        case .gltf: "glTF"
        case .bvh: "Motion Capture"
        case .obj: "Wavefront"
        case .stl: "STL"
      }
    }

    /// The axes that files of this format usually face and point up along.
    nonisolated var axes: (forward: MeshImport.Axis, up: MeshImport.Axis)
    {
      switch self
      {
        case .obj,
             .gltf,
             .bvh: (.minusZ, .y)
        case .stl: (.y, .z)
      }
    }
  }
}
