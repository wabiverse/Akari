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

import AkariRender
import CryptoKit
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if !os(macOS)
  import UIKit
#endif

extension Kraken
{
  /// Describes how an asset sits where it is dropped, read from its `akari:placement` asset info.
  enum AssetPlacement: String, Codable
  {
    /// The asset stands upright on whatever is under it, or on the floor below when it is dropped on a wall.
    case floor
    /// The asset hangs with its back on the surface and its front along the surface normal.
    case wall
    /// The asset's up axis follows the surface normal.
    case surface
  }

  /// One asset in a library: a model placed by reference, or a material bound by reference.
  struct LibraryAsset: Codable, Hashable, Identifiable
  {
    enum Kind: String, Codable
    {
      case model
      case material
      /// A whole scene, which opens in place of the one that is open rather than being placed in it.
      case showcase
    }

    var name: String
    /// The absolute path of the layer the asset lives in.
    var file: String
    /// The prim in that layer, or empty for the layer's default prim.
    var prim: String
    var kind: Kind
    /// The asset's model kind: component, assembly, or empty.
    var modelKind = ""
    var catalog: [String] = []
    var placement = AssetPlacement.floor
    /// The absolute path of an image to show the asset with.
    var thumbnail: String?
    var isZUp = false
    var metersPerUnit = 1.0
    /// The asset's bounds in its own space, min followed by max.
    var bounds: [Double] = []
    /// The variants of the asset's shading variant set, which a material of the same name selects.
    var shadingVariants: [String] = []
    var library = ""
    /// A fingerprint of what the layer holds, used to name its cached thumbnail.
    var fingerprint = ""

    var id: String
    {
      file + "<" + prim + ">"
    }

    var catalogPath: String
    {
      catalog.joined(separator: "/")
    }

    /// The prim name given to a placement or material reference.
    var primName: String
    {
      let last = prim.split(separator: "/").last.map(String.init) ?? ""
      return last.isEmpty ? URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent : last
    }

    var lo: SIMD3<Double>
    {
      bounds.count == 6 ? SIMD3(bounds[0], bounds[1], bounds[2]) : SIMD3(repeating: -0.5)
    }

    var hi: SIMD3<Double>
    {
      bounds.count == 6 ? SIMD3(bounds[3], bounds[4], bounds[5]) : SIMD3(repeating: 0.5)
    }

    /// Whether placing the asset marks the new prim instanceable. Components are instanceable, while assemblies hold
    /// their own instances.
    var instanceable: Bool
    {
      kind == .model && modelKind == "component"
    }
  }

  /// Reads assets out of usd layers, along with their kind, catalog, placement and preview from asset info.
  enum AssetScan
  {
    nonisolated static let extensions: Set<String> = [
      "usd",
      "usda",
      "usdc",
      "usdz",
    ]

    /// Returns every asset in the layers under `root`. An asset's folders become its catalog when it doesn't name one.
    nonisolated static func scan(_ root: URL,
                                 library: String) -> [LibraryAsset]
    {
      guard let walker = FileManager.default.enumerator(at: root,
                                                        includingPropertiesForKeys: [.isDirectoryKey],
                                                        options: [
                                                          .skipsHiddenFiles,
                                                          .skipsPackageDescendants,
                                                        ])
      else { return [] }
      var files: [URL] = []
      for case let url as URL in walker
      {
        // Thumbnails and textures sit beside assets, and they hold no layers.
        if [
          "thumbnails",
          "textures",
          "maps",
        ].contains(url.lastPathComponent.lowercased())
        {
          walker.skipDescendants()
          continue
        }

        if extensions.contains(url.pathExtension.lowercased()) { files.append(url) }
      }

      let rootDepth = root.standardizedFileURL.pathComponents.count
      if library == AssetLibrary.mineName { files = files.filter { isWhole($0, in: root) } }
      return topmost(entries(adoptingSidecars(files))).sorted { $0.path < $1.path }.flatMap
      { url -> [LibraryAsset] in
        let folders = Array(url.standardizedFileURL.deletingLastPathComponent().pathComponents.dropFirst(rootDepth))
        if folders.contains(where: { $0.lowercased() == "showcases" })
        {
          return [showcase(url,
                           library: library,
                           folders: folders)]
        }

        var assets = describe(url,
                              library: library,
                              folders: folders)
        if assets.count == 1, assets[0].thumbnail == nil { assets[0].thumbnail = picture(of: url) }
        return assets
      }
    }

    /// Whether a layer is a model of its own, and not a part of something imported. An import has a folder with the name of
    /// its model, and everything else in that folder is what the model is made of.
    private nonisolated static func isWhole(_ file: URL,
                                            in root: URL) -> Bool
    {
      let steps = file.standardizedFileURL.pathComponents.dropFirst(root.standardizedFileURL.pathComponents.count)
      guard steps.count > 1, let name = steps.first else { return true }

      let folder = root.appendingPathComponent(name)
      let main = extensions.map { folder.appendingPathComponent("\(name).\($0)").standardizedFileURL }
        .first { FileManager.default.fileExists(atPath: $0.path) }
      return main.map { $0 == file.standardizedFileURL } ?? true
    }

    /// Returns the picture that ships with a layer, a png of the same name in the thumbnails folder beside it.
    nonisolated static func picture(of url: URL) -> String?
    {
      let picture = url.deletingLastPathComponent()
        .appendingPathComponent("thumbnails")
        .appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".png")
      return FileManager.default.fileExists(atPath: picture.path) ? picture.path : nil
    }

    /// Describes a showcase scene by its place in the library. The stage itself stays closed, since a showcase can bring
    /// in a whole castle.
    nonisolated static func showcase(_ url: URL,
                                     library: String,
                                     folders: [String]) -> LibraryAsset
    {
      let stem = url.deletingPathExtension().lastPathComponent
      var words = words(stem)
      if words.count > 1, words.last == "Showcase" { words.removeLast() }

      var asset = LibraryAsset(name: words.joined(separator: " "),
                               file: url.path,
                               prim: "",
                               kind: .showcase,
                               library: library,
                               fingerprint: fingerprint(url))
      asset.catalog = (library.isEmpty ? [] : [library]) + folders.map(readable(folder:))
      asset.thumbnail = picture(of: url)
      return asset
    }

    /// A `name.akari.usda` file beside an asset stands in for it. It is a layer stack of Kraken's own opinions over the
    /// untouched asset.
    nonisolated static func adoptingSidecars(_ files: [URL]) -> [URL]
    {
      let suffix = ".akari.usda"
      let sidecars = Set(files.compactMap
      { url -> String? in
        let name = url.lastPathComponent
        return name.hasSuffix(suffix) ? url.deletingLastPathComponent().appendingPathComponent(String(name.dropLast(suffix.count))).path : nil
      })

      guard !sidecars.isEmpty else { return files }
      return files.filter { $0.lastPathComponent.hasSuffix(suffix) || !sidecars.contains($0.deletingPathExtension().path) }
    }

    /// Leaves out a layer that another one in its folder is built over, like a character under a layer of its polished
    /// poses, so the two show up as the one asset they are. Only a file whose name begins with the other's is opened to
    /// find out.
    nonisolated static func topmost(_ files: [URL]) -> [URL]
    {
      func stem(_ url: URL) -> String
      {
        url.deletingPathExtension().lastPathComponent
      }

      let byFolder = Dictionary(grouping: files) { $0.deletingLastPathComponent().standardizedFileURL.path }
      return byFolder.values.flatMap
      { group -> [URL] in
        var under: Set<String> = []
        for file in group where !file.deletingLastPathComponent().path.lowercased().contains("/showcases")
        {
          let bases = group.filter { stem($0) != stem(file) && stem(file).hasPrefix(stem($0)) }
          guard !bases.isEmpty, KrakenArgs.usdProblem(file.path) == nil else { continue }

          // The stage is held until its layers are read, since they close along with it.
          let stage = UsdStage.open(file.path, load: .none)
          let layers = withExtendedLifetime(stage)
          {
            Set(stage.GetLayerStack(false).map { URL(fileURLWithPath: $0.realPath).standardizedFileURL.path })
          }
          under.formUnion(bases.map(\.standardizedFileURL.path).filter(layers.contains))
        }
        return group.filter { !under.contains($0.standardizedFileURL.path) }
      }
    }

    /// Returns the layers that assets open by: an asset's interface file, or the layer named after its folder when
    /// there is one.
    nonisolated static func entries(_ files: [URL]) -> [URL]
    {
      let parts: Set = [
        "payload",
        "geo",
        "geom",
        "geometry",
        "mtl",
        "material",
        "materials",
        "look",
        "looks",
        "proxy",
        "render",
        "sim",
        "rig",
        "anim",
        "class",
        "classes",
      ]
      let byFolder = Dictionary(grouping: files) { $0.deletingLastPathComponent().standardizedFileURL.path }
      return byFolder.values.flatMap
      { group -> [URL] in
        let folder = group[0].deletingLastPathComponent().lastPathComponent.lowercased()
        if let own = group.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == folder }) { return [own] }
        return group.filter
        { url in
          let stem = url.deletingPathExtension().lastPathComponent.lowercased()
          let tail = stem.split(separator: "_").last.map(String.init) ?? stem
          return !parts.contains(stem)
            && !parts.contains(tail)
            && !stem.hasPrefix("lod")
        }
      }
    }

    /// Returns a hash of the layer's bytes, or its size and date for a big layer.
    nonisolated static func fingerprint(_ url: URL) -> String
    {
      let values = try? url.resourceValues(forKeys: [
        .fileSizeKey,
        .contentModificationDateKey,
      ])
      let size = values?.fileSize ?? 0
      guard size <= 8 << 20, let data = try? Data(contentsOf: url)
      else
      {
        return "\(size)@\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
      }

      return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Returns the fingerprint of an asset and of every layer it draws from, so that a change to any of them counts.
    private nonisolated static func fingerprint(_ url: URL,
                                                under stage: UsdStage) -> String
    {
      let own = url.standardizedFileURL.path
      let layers = withExtendedLifetime(stage)
      {
        Set(stage.GetUsedLayers(true).map { URL(fileURLWithPath: $0.realPath).standardizedFileURL.path })
      }
      let others = layers.filter { $0 != own && FileManager.default.fileExists(atPath: $0) }.sorted()
      return ([url] + others.map { URL(fileURLWithPath: $0) }).map { fingerprint($0) }.joined(separator: "+")
    }

    /// Returns the assets of one layer. The whole layer becomes one asset when nothing in it says it is an asset.
    nonisolated static func describe(_ url: URL,
                                     library: String = "",
                                     folders: [String] = []) -> [LibraryAsset]
    {
      guard KrakenArgs.usdProblem(url.path) == nil else { return [] }

      // Payloads stay unloaded, so a kit's geometry is only read once an asset is placed or rendered.
      let stage = UsdStage.open(url.path, load: .none)
      let base = LibraryAsset(name: "",
                              file: url.path,
                              prim: "",
                              kind: .model,
                              isZUp: UsdGeom.getUpAxis(for: stage) == .z,
                              metersPerUnit: UsdGeom.getMetersPerUnit(for: stage),
                              library: library,
                              fingerprint: Self.fingerprint(url, under: stage))
      var purposes = Pixar.TfTokenVector()
      purposes.push_back(.default_)
      purposes.push_back(.render)
      var boxes = Pixar.UsdGeomBBoxCache(Pixar.UsdTimeCode.Default(),
                                         purposes,
                                         true,
                                         false)
      let home = stage.GetDefaultPrim()
      var found: [LibraryAsset] = []

      func visit(_ prim: UsdPrim,
                 depth: Int)
      {
        for child in OutlinerScan.children(prim)
        {
          // Skip the class and source prims that a layer keeps for itself.
          if child.name.string.hasPrefix("__") || child.IsAbstract() { continue }
          var kind = Tf.Token()
          _ = Pixar.UsdModelAPI(child).GetKind(&kind)
          let model = kind.string
          if model == "component" || model == "assembly"
          {
            found.append(asset(child,
                               base,
                               stage,
                               model: model,
                               folders: folders,
                               boxes: &boxes,
                               home: home))
            continue
          }

          if child.isA(.material)
          {
            found.append(asset(child,
                               base,
                               stage,
                               model: "",
                               folders: folders,
                               boxes: &boxes,
                               home: home))
            continue
          }

          // Groups, scopes and plain transforms hold assets, while anything drawn is part of an asset.
          if depth < 4, !child.isA(.gprim), !child.isA(.pointInstancer) { visit(child, depth: depth + 1) }
        }
      }

      visit(stage.GetPseudoRoot(), depth: 0)

      // A file without models that draws anything is one asset with its looks inside. Only a file that holds nothing
      // but looks offers them one by one.
      let root = home.isValid ? home : OutlinerScan.children(stage.GetPseudoRoot())
        .first { $0.isA(.imageable) && !$0.name.string.hasPrefix("__") }
      if let root, root.isValid, !found.contains(where: { $0.kind == .model }), found.isEmpty || draws(root)
      {
        return [asset(root,
                      base,
                      stage,
                      model: "",
                      folders: folders,
                      boxes: &boxes,
                      home: home)]
      }

      return found
    }

    /// Returns whether anything under the prim draws, either geometry or a payload that brings some in.
    private nonisolated static func draws(_ prim: UsdPrim,
                                          depth: Int = 0) -> Bool
    {
      if prim.isA(.gprim)
        || prim.isA(.pointInstancer)
        || prim.HasAuthoredPayloads()
      {
        return true
      }
      guard depth < 12 else { return false }
      return OutlinerScan.children(prim).contains { !$0.isA(.material) && draws($0, depth: depth + 1) }
    }

    private nonisolated static func asset(_ prim: UsdPrim,
                                          _ base: LibraryAsset,
                                          _ stage: UsdStage,
                                          model: String,
                                          folders: [String],
                                          boxes: inout Pixar.UsdGeomBBoxCache,
                                          home: UsdPrim) -> LibraryAsset
    {
      var asset = base
      let path = prim.GetPath().string
      asset.prim = home.isValid && home.GetPath().string == path ? "" : path
      asset.kind = prim.isA(.material) ? .material : .model
      asset.modelKind = model
      let named = info(prim, "name")
      let cleaned = readable(prim.name.string)
      asset.name = named.isEmpty ? cleaned.name : named
      let catalog = info(prim, "akari:catalog")
      let top = base.library.isEmpty ? [] : [base.library]
      if !catalog.isEmpty
      {
        asset.catalog = top + catalog.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      }
      else
      {
        // Use the folders an asset sits in, leaving out the asset's own folder and the folders that every asset of a
        // kit sits in.
        let stem = URL(fileURLWithPath: base.file).deletingPathExtension().lastPathComponent.lowercased()
        let kept = folders.filter { !noiseFolders.contains($0.lowercased()) && $0.lowercased() != stem }.map(readable(folder:))
        asset.catalog = top + kept
        if asset.kind == .model, named.isEmpty, let group = cleaned.group { asset.catalog.append(group) }
        if asset.catalog.count == top.count, base.library != AssetLibrary.mineName { asset.catalog.append(asset.kind == .material ? "Materials" : "Unassigned") }
      }

      asset.placement = AssetPlacement(rawValue: info(prim, "akari:placement").lowercased()) ?? .floor
      let image = info(prim, "previews:thumbnails:default:defaultImage")
      if !image.isEmpty { asset.thumbnail = anchored(image, to: base.file) }
      if asset.kind == .model
      {
        asset.bounds = SceneEdit.drawnBounds(prim,
                                             &boxes,
                                             Pixar.UsdTimeCode.Default()) ?? asset.bounds

        asset.shadingVariants = SceneEdit.variantSets(stage, path)
          .first { shadingSet($0.name) }?.variants ?? []
      }

      return asset
    }

    /// Folders whose names say what a file is rather than what it shows.
    nonisolated static let noiseFolders: Set<String> = [
      "3d_assets",
      "assets",
      "asset",
      "models",
      "model",
      "materials",
      "material",
      "geometry",
      "geo",
      "usd",
      "source",
      "export",
      "exports",
    ]

    /// The words a kit starts a model's name with, and the catalog it files each one under.
    nonisolated static let groups: [String: String] = [
      "bldg": "Buildings",
      "building": "Buildings",
      "prop": "Props",
      "veh": "Vehicles",
      "vehicle": "Vehicles",
      "char": "Characters",
      "env": "Environment",
      "fol": "Plants",
      "plant": "Plants",
      "tree": "Plants",
      "fx": "Effects",
      "light": "Lights",
      "furn": "Furniture",
      "asset": "Sets",
      "set": "Sets",
    ]

    /// Returns the words of a name, split at underscores and where lower case turns to upper case, so
    /// `CyberpunkDJBooth` becomes cyberpunk dj booth.
    nonisolated static func words(_ name: String) -> [String]
    {
      var out: [String] = []
      for token in name.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " }).map(String.init)
      {
        var word = ""
        let characters = Array(token)
        for (i, c) in characters.enumerated()
        {
          let previous = i > 0 ? characters[i - 1] : " "
          let next = i + 1 < characters.count ? characters[i + 1] : " "
          let breaks = c.isUppercase && (previous.isLowercase || (previous.isUppercase && next.isLowercase))
          if breaks, !word.isEmpty
          {
            out.append(word)
            word = ""
          }

          word.append(c)
        }

        if !word.isEmpty { out.append(word) }
      }

      return out
    }

    nonisolated static func readable(folder: String) -> String
    {
      words(folder).joined(separator: " ")
    }

    /// Returns a prim name made readable, with a kit's code prefixes like `KB3D_SHG_` left off and its group word taken
    /// out.
    nonisolated static func readable(_ name: String) -> (name: String, group: String?)
    {
      var tokens = name.split(separator: "_").map(String.init)

      // Leading codes are short tokens of capitals and digits. They are kept when nothing else would be left.
      while tokens.count > 1,
            let first = tokens.first,
            first.count <= 5,
            first == first.uppercased(),
            first.contains(where: \.isLetter),
            tokens.dropFirst().contains(where: { $0.contains(where: \.isLowercase) })
      {
        tokens.removeFirst()
      }

      var parts = words(tokens.joined(separator: "_"))
      var group: String?
      if parts.count > 1, let found = groups[parts[0].lowercased()]
      {
        group = found
        parts.removeFirst()
      }

      let joined = parts.joined(separator: " ")
      return (joined.isEmpty ? name : joined, group)
    }

    /// Returns whether a variant set swaps an asset's look, the way a shading or material variant does.
    nonisolated static func shadingSet(_ name: String) -> Bool
    {
      let lower = name.lowercased()
      return lower.contains("shading")
        || lower.contains("material")
        || lower.contains("look")
    }

    /// Returns a string entry of the prim's asset info. A colon in the key reaches into nested dictionaries.
    nonisolated static func info(_ prim: UsdPrim,
                                 _ key: String) -> String
    {
      String(Pixar.HdAkariDescribeValue(prim.GetAssetInfoByKey(Tf.Token(key))))
    }

    /// Returns an asset path from asset info, made absolute against the layer it came from.
    nonisolated static func anchored(_ path: String,
                                     to file: String) -> String
    {
      if path.hasPrefix("/") { return path }
      return URL(fileURLWithPath: file).deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL.path
    }
  }

  /// The libraries the asset browser shows, scanned off the main thread.
  @MainActor
  final class AssetLibrary: ObservableObject
  {
    static let shared = AssetLibrary()

    @Published private(set) var assets: [LibraryAsset] = []
    @Published private(set) var scanning = false
    /// Bumped when assets or their thumbnails change, for the views that draw them.
    private(set) var revision = 0

    private static let foldersKey = "KrakenAssetLibraries"

    /// The library shipped in the app bundle, followed by the user's own folders.
    var roots: [(url: URL, name: String)]
    {
      var roots: [(URL, String)] = []
      if let bundled = Self.bundled { roots.append((bundled, "Wabi Assets Library")) }
      if FileManager.default.fileExists(atPath: Self.mine.path) { roots.append((Self.mine, Self.mineName)) }
      let env = ProcessInfo.processInfo.environment["KRAKEN_ASSET_LIBRARY"] ?? ""
      for path in env.split(separator: ":") + (UserDefaults.standard.stringArray(forKey: Self.foldersKey) ?? []).map({ Substring($0) })
      {
        let url = URL(fileURLWithPath: String(path))
        roots.append((url, AssetScan.readable(folder: url.lastPathComponent)))
      }

      #if !os(macOS)
        for url in picked
        {
          roots.append((url, AssetScan.readable(folder: url.lastPathComponent)))
        }
      #endif

      return roots
    }

    /// The library in the app's resources.
    private static let bundled = Bundle.akariResource("AssetLibrary", in: "Akari_Kraken")

    nonisolated static let mineName = "My Assets"

    /// The user's own assets. On iOS they live in the documents folder that the Files app shows.
    static var mine: URL
    {
      #if os(macOS)
        URL.applicationSupportDirectory.appendingPathComponent("Kraken/Assets")
      #else
        URL.documentsDirectory.appendingPathComponent("Assets", isDirectory: true)
      #endif
    }

    #if !os(macOS)
      private static let bookmarksKey = "KrakenAssetLibraryBookmarks"

      /// The folders picked in the Files app, kept open for as long as Kraken runs.
      private var picked: [URL] = []
    #endif

    private init()
    {
      #if !os(macOS)
        try? FileManager.default.createDirectory(at: Self.mine, withIntermediateDirectories: true)
        openPicked()

        // Assets dropped in from the Files app show up when Kraken comes back to the foreground.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                               object: nil,
                                               queue: .main)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.rescan() }
        }
      #endif

      rescan()
    }

    #if !os(macOS)
      /// Opens the folders that were picked before. iOS only lets Kraken back into them through their bookmarks.
      private func openPicked()
      {
        var bookmarks = UserDefaults.standard.array(forKey: Self.bookmarksKey) as? [Data] ?? []
        picked = []
        for i in bookmarks.indices
        {
          var stale = false
          guard let url = try? URL(resolvingBookmarkData: bookmarks[i],
                                   bookmarkDataIsStale: &stale) else { continue }
          _ = url.startAccessingSecurityScopedResource()
          if stale, let fresh = try? url.bookmarkData() { bookmarks[i] = fresh }
          picked.append(url)
        }

        UserDefaults.standard.set(bookmarks, forKey: Self.bookmarksKey)
      }
    #endif

    /// Whether something changed on disk while a scan was already on its way.
    private var isStale = false

    func rescan()
    {
      guard !scanning
      else
      {
        isStale = true
        return
      }

      isStale = false
      AssetThumbnails.shared.retryFailed()
      scanning = true
      let roots = roots
      DispatchQueue.global(qos: .userInitiated).async
      { [weak self] in
        var found: [LibraryAsset] = []
        for root in roots
        {
          found += AssetScan.scan(root.url, library: root.name)
        }
        let assets = found
        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }
          self.scanning = false
          self.assets = assets
          self.revision += 1
          AssetThumbnails.shared.prepare(assets)
          Console.info("asset browser found \(assets.count) assets in \(roots.count) libraries")
          if self.isStale { self.rescan() }
        }
      }
    }

    /// Keeps a folder as a library from now on, along with everything below it that its layers reference.
    func add(folder: URL)
    {
      #if os(macOS)
        var folders = UserDefaults.standard.stringArray(forKey: Self.foldersKey) ?? []
        guard !folders.contains(folder.path) else { return }
        folders.append(folder.path)
        UserDefaults.standard.set(folders, forKey: Self.foldersKey)
      #else
        guard !picked.contains(where: { $0.standardizedFileURL == folder.standardizedFileURL }) else { return }
        _ = folder.startAccessingSecurityScopedResource()
        guard let bookmark = try? folder.bookmarkData() else { return }
        var bookmarks = UserDefaults.standard.array(forKey: Self.bookmarksKey) as? [Data] ?? []
        bookmarks.append(bookmark)
        UserDefaults.standard.set(bookmarks, forKey: Self.bookmarksKey)
        picked.append(folder)
      #endif

      rescan()
    }

    /// Describes how an asset leaves the library. The samples that Kraken ships with have no removal.
    enum Removal
    {
      /// Something that was imported into my assets. It is deleted from disk along with everything that came in with
      /// it.
      case delete(URL)
      /// A folder kept as a library. It is forgotten, and its files are left where they are.
      case forget(URL)
    }

    func removal(for asset: LibraryAsset) -> Removal?
    {
      let file = URL(fileURLWithPath: asset.file).standardizedFileURL.path
      let mine = Self.mine.standardizedFileURL
      if file.hasPrefix(mine.path + "/")
      {
        let imported = file.dropFirst(mine.path.count + 1).split(separator: "/").first.map(String.init) ?? ""
        return imported.isEmpty ? nil : .delete(mine.appendingPathComponent(imported))
      }

      var folders = (UserDefaults.standard.stringArray(forKey: Self.foldersKey) ?? []).map { URL(fileURLWithPath: $0) }
      #if !os(macOS)
        folders += picked
      #endif
      return folders.first { file.hasPrefix($0.standardizedFileURL.path + "/") }.map { .forget($0) }
    }

    func remove(_ removal: Removal)
    {
      switch removal
      {
        case let .delete(url):
          try? FileManager.default.removeItem(at: url)
        case let .forget(folder):
          let kept = (UserDefaults.standard.stringArray(forKey: Self.foldersKey) ?? [])
            .filter { URL(fileURLWithPath: $0).standardizedFileURL != folder.standardizedFileURL }
          UserDefaults.standard.set(kept, forKey: Self.foldersKey)
          #if !os(macOS)
            if let index = picked.firstIndex(where: { $0.standardizedFileURL == folder.standardizedFileURL })
            {
              picked[index].stopAccessingSecurityScopedResource()
              picked.remove(at: index)
              UserDefaults.standard.set(picked.compactMap { try? $0.bookmarkData() },
                                        forKey: Self.bookmarksKey)
            }
          #endif
      }

      rescan()
    }

    func asset(id: String) -> LibraryAsset?
    {
      assets.first { $0.id == id }
    }

    func changed()
    {
      revision += 1
    }
  }

  /// One asset browser panel's view of the libraries: its kind of asset, the catalog it shows, and its search.
  @MainActor
  final class AssetShelf: ObservableObject
  {
    static let objects = AssetShelf(kind: .model, title: "Objects")
    static let materials = AssetShelf(kind: .material, title: "Materials")

    let kind: LibraryAsset.Kind
    let title: String
    /// The catalog shown, or empty to show every asset of the shelf's kind.
    @Published var catalog: [String] = []
    @Published var search = ""

    private init(kind: LibraryAsset.Kind,
                 title: String)
    {
      self.kind = kind
      self.title = title
    }

    /// One row of the catalog tree.
    struct CatalogRow: Equatable
    {
      var path: [String]
      var count: Int
      var hasChildren: Bool
    }

    /// Returns an asset's catalog as the shelf files it. A material shelf leaves off the materials catalog that its
    /// materials sit in.
    func path(_ asset: LibraryAsset) -> [String]
    {
      kind == .material ? asset.catalog.filter { $0 != "Materials" } : asset.catalog
    }

    var all: [LibraryAsset]
    {
      // The showcases sit with the objects, since both are things to open or put in a scene.
      AssetLibrary.shared.assets.filter { $0.kind == kind || (kind == .model && $0.kind == .showcase) }
    }

    /// The assets the panel shows, under the catalog and matching the search.
    var shown: [LibraryAsset]
    {
      let words = search.lowercased().split(separator: " ").map(String.init)
      return all.filter
      { asset in
        path(asset).starts(with: catalog)
          && words.allSatisfy { asset.name.lowercased().contains($0) || asset.catalogPath.lowercased().contains($0) }
      }
      .sorted { (path($0).joined(separator: "/"), $0.name) < (path($1).joined(separator: "/"), $1.name) }
    }

    /// Every catalog and its parents in tree order, with how many assets sit at or under each.
    var catalogs: [CatalogRow]
    {
      var counts: [[String]: Int] = [:]
      for asset in all
      {
        let path = path(asset)
        for depth in stride(from: 1,
                            through: path.count,
                            by: 1)
        {
          counts[Array(path.prefix(depth)), default: 0] += 1
        }
      }

      let paths = counts.keys.sorted { $0.joined(separator: "\u{1}") < $1.joined(separator: "\u{1}") }
      return paths.map
      { path in
        CatalogRow(path: path,
                   count: counts[path] ?? 0,
                   hasChildren: paths.contains { $0.count == path.count + 1 && $0.starts(with: path) })
      }
    }
  }
}
