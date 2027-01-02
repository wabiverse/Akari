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

#if canImport(Darwin)
  import Darwin
#endif

#if os(Android)
  import AndroidBackend

  public typealias PlatformBackend = AndroidBackend
#elseif os(Linux)
  import GtkBackend

  public typealias PlatformBackend = GtkBackend
#elseif os(Windows)
  import WinUIBackend

  public typealias PlatformBackend = WinUIBackend
#elseif os(macOS)
  import AppKitBackend

  public typealias PlatformBackend = AppKitBackend
#else
  import UIKitBackend

  public typealias PlatformBackend = UIKitBackend
#endif

extension Kraken.Lib
{
  /// Opens and makes the stages Kraken works on, and sets up the app around them.
  enum StageManager
  {
    /// Raises the open file limit to 8192, since launchd starts apps with a much lower one.
    static func raiseOpenFileLimit()
    {
      #if canImport(Darwin)
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return }
        let cap: rlim_t = 8192
        let target = limit.rlim_max == rlim_t(bitPattern: -1) ? cap : min(limit.rlim_max, cap)
        guard target > limit.rlim_cur else { return }
        limit.rlim_cur = target
        _ = setrlimit(RLIMIT_NOFILE, &limit)
      #endif
    }

    /// iOS starts apps at the root of the file system, so relative paths go to the app's documents instead.
    static func enterWorkingFolder()
    {
      #if !os(macOS)
        FileManager.default.changeCurrentDirectoryPath(URL.documentsDirectory.path)
      #endif
    }

    /// The folder holding the bundled asset library.
    nonisolated static let libraryHome = Bundle.akariResource("AssetLibrary",
                                                              in: "Akari_Kraken")?.deletingLastPathComponent()

    /// A bundled library file as a path that usd finds through its search path, or nil outside the library.
    nonisolated static func libraryPath(_ file: String) -> String?
    {
      // The library sits in a bundle of its own next to the app's, or straight in the app's resources.
      guard
        let range = file.range(of: "/AssetLibrary/"),
        isShipped(file)
        || file.contains("Akari_Kraken")
        || file.contains("/Kraken.app/")
      else { return nil }
      return "AssetLibrary/" + file[range.upperBound...]
    }

    /// Returns whether a file is part of the library that ships with this Kraken, which is never written to.
    nonisolated static func isShipped(_ file: String) -> Bool
    {
      guard let home = libraryHome?.path else { return false }

      return file.hasPrefix(home + "/AssetLibrary/")
    }

    /// Adds the bundled library to the usd search path.
    static func searchLibrary()
    {
      guard let home = libraryHome?.path else { return }

      let others = ProcessInfo.processInfo.environment["PXR_AR_DEFAULT_SEARCH_PATH"].map { $0 + ":" } ?? ""
      setenv("PXR_AR_DEFAULT_SEARCH_PATH", others + home, 1)
    }

    /// Opens a stage with its library paths pointed at this install.
    nonisolated static func openStage(_ path: String) -> UsdStage
    {
      withExtendedLifetime(repairLibraryPaths(path)) { UsdStage.open(path) }
    }

    /// Points library paths saved by an older install at this one. The layers have to stay alive until the stage opens.
    private nonisolated static func repairLibraryPaths(_ path: String) -> [Pixar.SdfLayerRefPtr]
    {
      var held: [Pixar.SdfLayerRefPtr] = []
      var seen = Set<String>()
      let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent + "_"

      func repair(_ file: String)
      {
        guard seen.insert(file).inserted, FileManager.default.fileExists(atPath: file) else { return }

        let opened = Pixar.SdfLayer.FindOrOpen(std.string(file), Pixar.SdfLayer.FileFormatArguments())
        guard Pixar.HdAkariIsLayer(opened) else { return }

        held.append(opened)
        let layer = opened.pointee
        let folder = URL(fileURLWithPath: file).deletingLastPathComponent()

        for dependency in Array(layer.GetCompositionAssetDependencies())
        {
          let asset = String(dependency)
          if let portable = libraryPath(asset), portable != asset
          {
            _ = layer.UpdateCompositionAssetDependency(dependency, std.string(portable))
          }
          else if URL(fileURLWithPath: asset).lastPathComponent.hasPrefix(stem)
          {
            // Department layers can reference the library too.
            repair(URL(fileURLWithPath: asset, relativeTo: folder).standardizedFileURL.path)
          }
        }
      }

      repair(path)
      return held
    }

    /// Registers the schemas of clocks and sequences. Usd reads every schema once, as its own plugins are set up, so
    /// these have to be there before that. The renderer needs those plugins first and is registered after them.
    static func registerSchemas()
    {
      guard let url = Bundle.hdAkari.url(forResource: "sequencesPlugInfo", withExtension: "json")
      else
      {
        Console.warn("sequencesPlugInfo.json is missing from the bundle so sequences won't work",
                     from: .akari)
        return
      }

      Pixar.PlugRegistry.GetInstance().RegisterPlugins(std.string(url.path))
    }

    static func registerAkariPlugin()
    {
      guard let url = Bundle.hdAkari.url(forResource: "plugInfo", withExtension: "json")
      else
      {
        Console.warn("plugInfo.json is missing from the bundle so Akari won't register", from: .akari)
        return
      }

      Pixar.PlugRegistry.GetInstance().RegisterPlugins(std.string(url.deletingLastPathComponent().path))
      Console.detail("registered \(url.path)", from: .akari)
    }

    /// Frames the stage from the front right and above, far enough back to see around it.
    static func frameStartView(_ hydra: Hydra.RenderEngine)
    {
      hydra.setupCamera()
      hydra.viewCamera.rotation = Pixar.GfVec3d(-30, 45, 0)
      hydra.viewCamera.distance *= 2
    }

    /// A new in-memory scene with just the cube that Add > Cube makes. It has no wrapper prim,
    /// default prim or material, so select all and delete leaves it empty. Saving sets a
    /// default prim once the scene has a single root.
    /// The cube a new scene starts with, which is selected.
    static let startingCube = "/Cube"

    static func newStage() -> UsdStage
    {
      let stage = UsdStage.createInMemory("untitled.usda")
      _ = UsdGeom.setUpAxis(for: stage, to: .y)
      _ = UsdGeom.setMetersPerUnit(for: stage, to: 1)

      // The starting cube is not an edit to undo.
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      _ = Kraken.SceneEdit.add(stage, .cube, at: .zero)
      return stage
    }

    static func buildStage() -> (stage: UsdStage, fileURL: URL?)
    {
      (newStage(), nil)
    }

    static func openOrCreateStage() -> (stage: UsdStage, fileURL: URL?)
    {
      guard let path = Kraken.parseArgs().scene else { return buildStage() }
      guard let problem = KrakenArgs.usdProblem(path)
      else
      {
        let stage = openStage(path)
        Kraken.SceneEdit.adoptLegacyBindings(stage)
        return (stage: stage, fileURL: URL(filePath: path))
      }
      Console.error(problem.message)
      exit(problem.code)
    }
  }
}
