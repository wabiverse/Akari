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
import HdAkari
import HydraKit

extension Kraken.Layout
{
  /// Asks for mesh files of the format and imports each one into the scene.
  func askImport(_ format: Kraken.FileFormat)
  {
    Kraken.Lib.Dialogs.importMesh(format, near: sceneURL?.deletingLastPathComponent())
    { [weak self] url, options in
      self?.importMesh(url, options: options)
    }
  }

  /// Returns a new folder for the pictures of an import. It sits beside a saved scene, and in Kraken's own folder while the
  /// scene has no place of its own.
  private func pictureFolder(for name: String) -> URL
  {
    let home = if let sceneURL, !isShowcase
    {
      sceneURL.deletingLastPathComponent().appendingPathComponent("textures", isDirectory: true)
    }
    else
    {
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Kraken/Imports", isDirectory: true)
    }
    var folder = home.appendingPathComponent(name, isDirectory: true)
    var n = 1
    while FileManager.default.fileExists(atPath: folder.path)
    {
      folder = home.appendingPathComponent("\(name)_\(n)", isDirectory: true)
      n += 1
    }
    return folder
  }

  /// Reads a mesh file off the main thread and writes it into the scene as usd meshes, as one undo step.
  func importMesh(_ url: URL,
                  options: Kraken.MeshImport.Options = .init(),
                  at xyz: SIMD3<Double> = .zero,
                  under parent: String? = nil,
                  then done: (@MainActor @Sendable (Result<String, Error>) -> Void)? = nil)
  {
    guard let format = Kraken.FileFormat(of: url)
    else
    {
      done?(.failure(Kraken.MeshImport.Failure(description: "\(url.lastPathComponent) isn't a file Kraken can import")))
      return
    }

    if mode == .edit { exitEdit() }
    status = "Importing \(url.lastPathComponent)"
    let name = url.deletingPathExtension().lastPathComponent
    var options = options
    if options.pictures == nil { options.pictures = pictureFolder(for: name) }
    let settings = options

    DispatchQueue.global(qos: .userInitiated).async
    { [self] in
      let read = Result { try Kraken.MeshImport.find(url, settings) }

      DispatchQueue.main.async
      { [self] in
        let found: Kraken.MeshImport.Found
        switch read
        {
          case let .success(what):
            found = what
          case let .failure(error):
            status = "Couldn't import \(url.lastPathComponent), \(error)"
            done?(.failure(error))
            return
        }

        checkpoint("Import \(format.name)")
        onStage
        { [self] stage in
          let path: String
          let says: String
          switch found
          {
            case let .meshes(parts, paints):
              path = Kraken.MeshImport.author(stage,
                                              parts,
                                              paints,
                                              named: name,
                                              format: format,
                                              options: settings,
                                              at: xyz,
                                              under: parent)
              let faces = parts.reduce(0) { $0 + $1.counts.count }
              says = "\(parts.count) mesh\(parts.count == 1 ? "" : "es") with \(faces) faces"
            case let .character(scene):
              path = Kraken.GltfImport.author(stage,
                                              scene,
                                              named: name,
                                              options: settings,
                                              at: xyz,
                                              under: parent) ?? ""
              says = "a character with \(scene.skeleton?.names.count ?? 0) joints and \(scene.clips.count) clips"
          }

          DispatchQueue.main.async
          { [weak self] in
            guard let self else { return }

            status = "Imported \(url.lastPathComponent), \(says)"
            primsChanged()
            select([path])
            done?(.success(path))
          }
        }
      }
    }
  }
}
