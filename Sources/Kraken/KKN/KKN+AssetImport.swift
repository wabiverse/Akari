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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken
{
  /// Copies models into a library, each into a folder of its own with everything it uses, so that nothing goes missing
  /// when the files they came from are moved or deleted.
  enum AssetImport
  {
    struct Failure: Error, CustomStringConvertible
    {
      let description: String
    }

    /// The files that hold a model. Motion capture has only bones, so it isn't one.
    nonisolated static let extensions = AssetScan.extensions
      .union(FileFormat.extensions)
      .subtracting(FileFormat.bvh.extensions)

    /// Copies one model, and returns the folder it went into.
    nonisolated static func copy(_ file: URL,
                                 into library: URL) throws -> URL
    {
      guard extensions.contains(file.pathExtension.lowercased())
      else { throw Failure(description: "\(file.lastPathComponent) isn't a model Kraken can import") }

      let folder = freeFolder(file.deletingPathExtension().lastPathComponent, in: library)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      do
      {
        if FileFormat(of: file) != nil { try convert(file, into: folder) }
        else if file.pathExtension.lowercased() == "usdz"
        {
          try FileManager.default.copyItem(at: file, to: main(file, in: folder))
        }
        else { try gather(file, into: folder) }
      }
      catch
      {
        // Half a model is worse than none.
        try? FileManager.default.removeItem(at: folder)
        throw error
      }
      return folder
    }

    private nonisolated static func gather(_ file: URL,
                                           into folder: URL) throws
    {
      if let problem = KrakenArgs.usdProblem(file.path) { throw Failure(description: problem.message) }
      guard Pixar.HdAkariCopyWithDependencies(std.string(file.path), std.string(folder.path))
      else { throw Failure(description: "\(file.lastPathComponent) couldn't be copied with the files it uses") }

      let copy = folder.appendingPathComponent(file.lastPathComponent)
      let home = main(file, in: folder)
      if copy != home { try FileManager.default.moveItem(at: copy, to: home) }
    }

    /// Where the model itself goes in its folder. It shares the folder's name, which tells it from the files it uses.
    private nonisolated static func main(_ file: URL,
                                         in folder: URL) -> URL
    {
      folder.appendingPathComponent(folder.lastPathComponent).appendingPathExtension(file.pathExtension)
    }

    /// Writes a model of another format as a usd layer.
    private nonisolated static func convert(_ file: URL,
                                            into folder: URL) throws
    {
      guard let format = FileFormat(of: file) else { return }

      let name = folder.lastPathComponent
      var options = MeshImport.Options()
      options.pictures = folder.appendingPathComponent("textures", isDirectory: true)
      let found = try MeshImport.find(file, options)

      let stage = UsdStage.createNew(folder.appendingPathComponent("\(name).usdc").path)
      _ = UsdGeom.setUpAxis(for: stage, to: .y)
      _ = UsdGeom.setMetersPerUnit(for: stage, to: 1)
      let path = SceneEdit.uniqueChild(stage, Sdf.Path("/"), name)
      let root = UsdGeom.Xform.define(stage, path: path).GetPrim()
      stage.SetDefaultPrim(root)

      switch found
      {
        case let .meshes(parts, paints):
          _ = MeshImport.author(stage,
                                parts,
                                paints,
                                named: name,
                                format: format,
                                options: options,
                                under: path.string)
        case let .character(scene):
          _ = GltfImport.author(stage,
                                scene,
                                named: name,
                                options: options,
                                under: path.string)
      }
      stage.save()
    }

    /// Returns a folder of this name that isn't there yet, with a number after the name when it is taken.
    private nonisolated static func freeFolder(_ name: String,
                                               in library: URL) -> URL
    {
      let names = [name] + (2 ..< 1000).map { "\(name) \($0)" }
      let free = names.first { !FileManager.default.fileExists(atPath: library.appendingPathComponent($0).path) }
      return library.appendingPathComponent(free ?? UUID().uuidString, isDirectory: true)
    }
  }
}

extension Kraken.AssetLibrary
{
  /// Copies models into the user's own assets, shows them there, and returns how many came in.
  @discardableResult
  func bringIn(_ files: [URL]) async -> Int
  {
    let mine = Self.mine
    let results = await Task.detached(priority: .userInitiated)
    {
      files.map { file in Result { try Kraken.AssetImport.copy(file, into: mine) } }
    }.value

    var taken = 0
    for (file, result) in zip(files, results)
    {
      switch result
      {
        case .success: taken += 1
        case let .failure(error):
          Kraken.MessageBus.shared.post(.engine,
                                        "Couldn't import \(file.lastPathComponent): \(error)",
                                        level: .warning)
      }
    }
    guard taken > 0 else { return 0 }

    rescan()
    Kraken.AssetShelf.objects.search = ""
    Kraken.AssetShelf.objects.catalog = [Self.mineName]
    return taken
  }

  /// Asks for models to copy into the user's own assets.
  func askImport()
  {
    Kraken.Lib.Dialogs.openModels { files in Task { await self.bringIn(files) } }
  }
}
