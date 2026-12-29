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
import Foundation
import LabGL

public extension Akari.ShadowAtlas
{
  /// What the shadow page store holds and how much drawing it saved, as totals since it opened.
  struct PageStoreStats: Sendable, Equatable
  {
    /// Whether loads go through the gpu's io queue rather than the cpu.
    public var streams = false
    /// Whether the pages are kept in the scene's cache folder for later runs. This is false while another instance
    /// holds it.
    public var persists = false
    public var storedPages = 0
    /// The pages an earlier run left that a tilemap of this run picked up.
    public var adoptedPages = 0
    public var capturedPages = 0
    public var loadedPages = 0
    /// The pages the store handed a tile instead of a redraw.
    public var restoredPages = 0
    /// Stored tile frames still waiting on their page after the restore, held back from a redraw.
    public var waitingPages = 0
    /// The pages drawn with their static casters, counted with the store on or off.
    public var drawnPages = 0
    /// Whether a restored page shows on the frame it lands. This is true while the scene has no dynamic casters to draw
    /// over it.
    public var restoresShow = false
    /// The texels the check run compared, and how many of them differed.
    public var checkedTexels = 0
    public var mismatchedTexels = 0
    /// The glass light tiles streamed off the disk instead of drawn, and the ones written to it.
    public var glassLoaded = 0
    public var glassWritten = 0

    public init()
    {}
  }

  /// How the page store keeps its files. This is set from the app's preferences on any thread, and read by the render
  /// each frame.
  final class PageCache: @unchecked Sendable
  {
    private let lock = NSLock()
    private var storedLimits = Akari.CacheLimits.shadowPages
    private var storedPersists = true
    private var clears = 0

    /// How many scenes, bytes and days the cache folder keeps.
    public var limits: Akari.CacheLimits
    {
      get { lock.withLock { storedLimits } }
      set { lock.withLock { storedLimits = newValue } }
    }

    /// Whether static pages are kept between runs. Otherwise each run keeps them in a file of its own that goes away
    /// when the run ends.
    public var persists: Bool
    {
      get { lock.withLock { storedPersists } }
      set { lock.withLock { storedPersists = newValue } }
    }

    /// Empties the cache folder, including the open scene's pages, at the start of the next frame.
    public func clear()
    {
      lock.withLock { clears += 1 }
    }

    var clearRequests: Int
    {
      lock.withLock { clears }
    }

    /// The folder each scene's pages are kept in.
    public var folder: URL
    {
      Akari.CacheFolder.named("ShadowPages")
    }

    /// What the cache folder takes on disk.
    public var diskBytes: Int
    {
      Akari.CacheFolder.allocatedBytes(of: folder)
    }

    /// How many scenes the cache folder holds pages for.
    public var sceneCount: Int
    {
      Akari.CacheFolder.entries(in: folder).count
    }
  }

  /// The one page cache every shadow atlas of the process follows.
  static let pageCache = PageCache()
}

extension Akari.ShadowAtlas
{
  /// The most pages a scene's file holds, at a quarter of a megabyte each, which is enough for every frame of a moving
  /// sun's playback within the cache's size.
  static let storePages = 32768
  /// The pages the file grows by at a time, so it only takes room for the pages written to it and the io queue rarely
  /// opens it again.
  static let storeGrowPages = 256
  /// The room the store always leaves on the disk. Past it, the file stops growing and its oldest pages make room for
  /// new ones.
  static let storeDiskReserve = 2_000_000_000
  /// The frames a file handle that the io queue no longer loads from stays open, which is long enough for every load
  /// sent on it to land.
  static let storeRetireFrames = 64
  /// The pages read back from the file that are waiting on the tile that asked for them, which is enough for a whole
  /// cut's prefetch.
  static let stagingPages = 512
  /// The loads started per frame, at a quarter megabyte each.
  static let storeLoadsPerFrame = 64
  /// The frames a loaded page stays on the restore list past the frame it was loaded for.
  static let stagedFrames = 6
  /// How many timeline frames ahead the store prefetches what an earlier pass waited on.
  static let storePrefetchFrames = 12
  /// The store frames whose timeline frame is kept for the reports that are still on their way back.
  static let storeTimelineKept = 16
  /// The frames a stored tile shows its coarser level while waiting for its page before it redraws after all. This is
  /// long enough for the report's readback and any load to land, and a page that never comes is redrawn.
  static let storeHoldFrames = 24
  /// The static pages copied out to the file per frame.
  static let storeCapturesPerFrame = 64
  /// Every tile of every tilemap, both the point lights' and the sun's.
  static let storeTiles = maxTiles
  /// The tiles the gpu learns were found on disk per frame, which is a whole scene's worth of resident lights and sun.
  static let storeAdoptsPerFrame = 8192
  /// The frames the static scene must hold still before a folder made during this run counts as its own and not as part
  /// of a load.
  static let storeSettleFrames = 60
  /// The waiting tiles one report lists.
  static let storeNeedsReported = 1024
  /// The report's frame, count and restores, which come ahead of the tiles.
  static let storeReportHeader = 4
  /// The capture's tile and page pairs, which come ahead of the texels.
  static let storeCaptureHeader = storeCapturesPerFrame * 2
  static let storePageTexels = pageResolution * pageResolution
  static let storePageBytes = storePageTexels * MemoryLayout<UInt32>.size

  /// The index file's magic, version and page size ahead of its entries, followed by a key, tile and check per page.
  static let storeIndexMagic: UInt64 = 0x3157_4441_4853_4B41
  static let storeIndexVersion: UInt32 = 2
  static let storeIndexHeader = 16
  static let storeIndexEntry = 16

  /// Compares every restored page with a redraw of it instead of skipping the redraw. Set `AKARI_SHADOW_STORE_CHECK` to
  /// turn it on.
  static let checksStore = getenv("AKARI_SHADOW_STORE_CHECK") != nil

  /// This is the same on every run and machine, and never zero.
  static func stableKey(_ words: [UInt64]) -> UInt64
  {
    var key: UInt64 = 14_695_981_039_346_656_037
    for word in words
    {
      key = (key ^ word) &* 1_099_511_628_211
    }

    return key == 0 ? 1 : key
  }

  static func stableKey(_ kind: UInt64,
                        _ matrix: Akari.Matrix4,
                        _ values: [Float]) -> UInt64
  {
    stableKey([kind] + matrix.m.map { UInt64($0.bitPattern) } + values.map { UInt64($0.bitPattern) })
  }

  /// Returns the static casters as one key. The order they come in doesn't change it.
  static func sceneKey(_ casters: [Casters]) -> UInt64
  {
    var sum: UInt64 = 0
    var count: UInt64 = 0
    for part in casters
    {
      for key in part.keys
      {
        var z = key &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        sum &+= z ^ (z >> 31)
        count += 1
      }
    }

    return stableKey([
      sum,
      count,
      UInt64(pageResolution),
    ])
  }

  /// The folder a static scene's pages are kept in.
  static func storeFolder(for sceneKey: UInt64) -> URL
  {
    pageCache.folder.appendingPathComponent(String(format: "%016llx", sceneKey),
                                            isDirectory: true)
  }

  /// The static scene the store opens a folder for, and how many frames it has held still.
  struct StoreScene
  {
    var key: UInt64 = 0
    var steady = 0
    /// Whether an earlier run left a folder for the key, which then opens at once instead of waiting for the scene to
    /// settle.
    var onDisk = false
    /// The generations the last store ended on. The next one starts past them, so no captured mark of the old one
    /// matches.
    var generations = [UInt32](repeating: 0, count: maxTilemaps)
    var clears = 0
  }

  /// Static pages are written to a file once drawn, and read back through the io queue when a tile needs one again, so
  /// the page is restored rather than redrawn. Each scene keeps its own folder, and a later run picks up what it left.
  final class PageStore
  {
    let fd: Int32
    let indexFD: Int32
    let path: String
    /// The io queue's handle on the file, and the size the file had when it was opened, which is as far as it loads.
    var file: GLuint
    var fileBytes: off_t
    /// The handles the io queue loaded from before the file grew, each closed once the loads sent on it have landed.
    var retiredFiles: [(file: GLuint, frame: UInt64)] = []
    let staging: GLuint
    let report: GLuint

    /// The static scene the store's folder holds pages of, and that folder. It is nil when another instance holds it.
    let sceneKey: UInt64
    let folder: URL?
    /// The folder was made for this run and its scene has not held still yet, so a scene that is still loading leaves
    /// no folder behind.
    var fresh = false
    var settled = false
    let limits: Akari.CacheLimits
    let persists: Bool
    /// The pages the file may hold, which is what the cache's byte limit leaves room for.
    let slotLimit: Int
    /// The most pages the file holds from here on, which is less than the limit once the disk ran short of room.
    var slotRoom: Int

    /// Each tile's page in the file, or -1 when it holds none for the tile's current key.
    var slotOfTile: [Int32]
    var tileOfSlot: [Int32]
    var slotUsed: [UInt64]
    var freeSlots: [Int32]

    /// What a file slot holds across runs: the key of the tilemap it was drawn for and the tile in it, or 0 when it is
    /// free.
    var slotKey: [UInt64]
    var slotTile: [Int32]
    /// The material set each slot was drawn under during this run, or -1 for a slot an earlier run left.
    var slotEpoch: [Int32]
    var epoch: Int32 = 0
    /// Every page on file, by its tilemap key and tile, whether a tilemap of this run holds it or not.
    var stored: [UInt64: [Int32: Int32]] = [:]

    /// Each tilemap's key this frame, made from its light face or sun level and what it sees through. It is 0 while it
    /// has none.
    var tilemapKeys: [UInt64]

    /// This counts up when a tilemap's key changes or it goes dirty, and every page captured before then belongs to the
    /// old one.
    var generations: [UInt32]
    /// The tiles found on file that the gpu has not been told about yet.
    var adoptions: [Int32] = []
    var adoptedCount = 0

    var stagedTile: [Int32]
    /// The last store frame each staging slot stays on the restore list.
    var stagedUntil: [UInt64]
    /// The io ticket each staging slot's load went out on, or 0 once it can be read.
    var stagedTicket: [UInt64]
    var uncommittedSlots: [Int] = []
    var stagedOfTile: [Int32: Int] = [:]

    /// The tiles that waited on their page at each timeline frame, which is what a later pass over the same frames
    /// prefetches.
    var waitedAt: [Int: Set<Int32>] = [:]
    var timelineOfFrame: [UInt32: Int?] = [:]
    var stagingCursor = 0
    var stagedCount = 0

    /// What each frame in flight captured under. Its pages are filed under their key unless what the tilemap sees has
    /// changed since.
    var captureGenerations: [[UInt32]]
    var captureKeys: [[UInt64]]
    var captureStales: [[UInt32]]
    /// This is bumped when a tilemap's casters change under the same key, and a page captured before that is never
    /// filed.
    var stales = [UInt32](repeating: 0, count: Akari.ShadowAtlas.maxTilemaps)
    var captureFrames: [UInt64]

    var tickets: [UInt64] = []
    var frame = UInt64(bufferRing + 1)
    var reportFrame: UInt32 = .max
    var fingerprint: [UInt] = []
    var stats = PageStoreStats()

    init?(sceneKey: UInt64,
          limits: Akari.CacheLimits,
          persists: Bool,
          generations: [UInt32])
    {
      let pageBytes = Akari.ShadowAtlas.storePageBytes
      let slotLimit = max(min(Akari.ShadowAtlas.storePages, limits.bytes / pageBytes), Akari.ShadowAtlas.storeCapturesPerFrame)

      guard let opened = Self.openFiles(sceneKey: persists ? sceneKey : 0) else { return nil }

      // The io queue checks loads against the size the file had when it opened. A new file starts with room for one
      // step of pages, and the file grows a step at a time as pages are written, opening the io queue's handle again
      // each time.
      var info = stat()
      let grow = off_t(Akari.ShadowAtlas.storeGrowPages * pageBytes)
      guard
        fstat(opened.pages, &info) == 0,
        info.st_size > 0 || ftruncate(opened.pages, grow) == 0
      else
      {
        Self.closeFiles(opened)
        return nil
      }

      let file = gl.openIOFile(opened.path)
      guard file != 0
      else
      {
        Self.closeFiles(opened)
        return nil
      }

      let staging = gl.createTextureArray(width: GLsizei(Akari.ShadowAtlas.pageResolution),
                                          height: GLsizei(Akari.ShadowAtlas.pageResolution),
                                          layers: GLsizei(Akari.ShadowAtlas.stagingPages),
                                          format: GLenum(GL_R32UI))
      let reportBytes = (Akari.ShadowAtlas.storeReportHeader + Akari.ShadowAtlas.storeNeedsReported) * MemoryLayout<UInt32>.size
      let report = gl.createComputeReadback(sizeBytes: GLsizei(reportBytes), ringSize: 3)
      guard staging != 0, report != 0
      else
      {
        var texture = staging
        if texture != 0 { gl.deleteTextures(count: 1, textures: &texture) }
        if report != 0 { gl.deleteComputeReadback(report) }
        gl.closeIOFile(file)
        Self.closeFiles(opened)
        return nil
      }

      fd = opened.pages
      indexFD = opened.index
      path = opened.path
      folder = opened.folder
      self.file = file
      fileBytes = max(info.st_size, grow)
      self.staging = staging
      self.report = report
      self.sceneKey = sceneKey
      self.limits = limits
      self.persists = persists
      self.slotLimit = slotLimit
      slotRoom = slotLimit

      slotOfTile = [Int32](repeating: -1, count: Akari.ShadowAtlas.storeTiles)
      tileOfSlot = [Int32](repeating: -1, count: slotLimit)
      slotUsed = [UInt64](repeating: 0, count: slotLimit)
      slotKey = [UInt64](repeating: 0, count: slotLimit)
      slotTile = [Int32](repeating: -1, count: slotLimit)
      slotEpoch = [Int32](repeating: -1, count: slotLimit)
      freeSlots = []
      tilemapKeys = [UInt64](repeating: 0, count: Akari.ShadowAtlas.maxTilemaps)
      self.generations = generations.map { $0 == .max ? 1 : $0 &+ 1 }
      stagedTile = [Int32](repeating: -1, count: Akari.ShadowAtlas.stagingPages)
      stagedUntil = [UInt64](repeating: 0, count: Akari.ShadowAtlas.stagingPages)
      stagedTicket = [UInt64](repeating: 0, count: Akari.ShadowAtlas.stagingPages)
      captureGenerations = [[UInt32]](repeating: [], count: Akari.ShadowAtlas.bufferRing)
      captureKeys = [[UInt64]](repeating: [], count: Akari.ShadowAtlas.bufferRing)
      captureStales = [[UInt32]](repeating: [], count: Akari.ShadowAtlas.bufferRing)
      captureFrames = [UInt64](repeating: 0, count: Akari.ShadowAtlas.bufferRing)
      stats.streams = gl.ioStreams() != 0
      stats.persists = folder != nil

      readIndex()
      freeSlots = (0 ..< Int32(slotLimit)).reversed().filter { slotKey[Int($0)] == 0 }
      stats.storedPages = slotLimit - freeSlots.count

      // The file only keeps room for the pages on file. A file from an earlier run may be far longer, and anything past
      // its last page is cut away.
      let last = slotKey.lastIndex { $0 != 0 } ?? -1
      fit(slots: last + 1)

      if let folder
      {
        Akari.CacheFolder.touch(folder)
        pruneCache()
      }
    }

    deinit
    {
      var texture = staging
      gl.deleteTextures(count: 1, textures: &texture)
      gl.deleteComputeReadback(report)
      gl.closeIOFile(file)
      for retired in retiredFiles
      {
        gl.closeIOFile(retired.file)
      }
      close(fd)
      if indexFD >= 0 { close(indexFD) }

      // A file of this run's own goes away when the run is done with it. It stays on disk until then, so the io queue
      // can open it again as it grows.
      if folder == nil { unlink(path) }

      if let folder
      {
        Akari.CacheFolder.touch(folder)
        pruneCache()
      }
    }

    // MARK: file size

    /// Sizes the file to hold `slots` pages, rounded up to whole steps, and opens the io queue's handle on it again
    /// when its size changed. The old handle stays open until the loads sent on it have landed.
    func fit(slots: Int)
    {
      let pageBytes = Akari.ShadowAtlas.storePageBytes
      let steps = max((slots + Akari.ShadowAtlas.storeGrowPages - 1) / Akari.ShadowAtlas.storeGrowPages, 1)
      let bytes = off_t(min(steps * Akari.ShadowAtlas.storeGrowPages, slotLimit) * pageBytes)
      guard bytes != fileBytes, ftruncate(fd, bytes) == 0 else { return }

      let reopened = gl.openIOFile(path)
      guard reopened != 0 else { return }

      retiredFiles.append((file, frame))
      file = reopened
      fileBytes = bytes
    }

    /// Grows the file by a step when the pages written reach past what the io queue's handle loads from. The writes
    /// before it run in the same frame as, and before, any load of those pages. Every step it grows by also counts
    /// against the cache folder's limit, so the scenes used longest ago make room for it.
    func grow(toHold slots: Int)
    {
      guard off_t(slots * Akari.ShadowAtlas.storePageBytes) > fileBytes else { return }

      // Pages past the end were written already, so the file always takes them. With the disk short of room, it holds
      // what it has from then on, and its oldest pages make room for new ones.
      if Self.freeBytes(fd) < Akari.ShadowAtlas.storeDiskReserve + Akari.ShadowAtlas.storeGrowPages * Akari.ShadowAtlas.storePageBytes
      {
        slotRoom = min(slotRoom, max(slots, Akari.ShadowAtlas.storeCapturesPerFrame))
      }

      fit(slots: slots)
      pruneCache()
    }

    /// Returns what the disk the file is on has left.
    private static func freeBytes(_ fd: Int32) -> Int
    {
      var volume = statfs()
      guard fstatfs(fd, &volume) == 0 else { return .max }

      return Int(volume.f_bavail) * Int(volume.f_bsize)
    }

    /// Closes the handles the io queue no longer loads from, once every load sent on them has had time to land.
    func closeRetiredFiles()
    {
      retiredFiles.removeAll
      { retired in
        guard frame >= retired.frame + UInt64(Akari.ShadowAtlas.storeRetireFrames) else { return false }

        gl.closeIOFile(retired.file)
        return true
      }
    }

    /// Keeps the whole cache folder within its byte limit and scene count, dropping the scenes used longest ago and
    /// never this one, which counts first. It runs off the render thread, since it walks and deletes files.
    func pruneCache()
    {
      guard let folder else { return }

      let limits = limits
      let keeping = folder.standardizedFileURL
      DispatchQueue.global(qos: .utility).async
      {
        Akari.CacheFolder.prune(Akari.ShadowAtlas.pageCache.folder,
                                limits: limits,
                                keeping: [keeping])
      }
    }

    // MARK: files

    private struct Opened
    {
      var pages: Int32
      var index: Int32
      var path: String
      var folder: URL?
    }

    /// Returns the scene's folder locked to this instance, or a file of this run's own when the scene has no key or
    /// another instance holds its folder.
    private static func openFiles(sceneKey: UInt64) -> Opened?
    {
      if sceneKey != 0
      {
        let folder = Akari.ShadowAtlas.storeFolder(for: sceneKey)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let index = open(folder.appendingPathComponent("index").path, O_CREAT | O_RDWR, 0o600)
        if index >= 0, flock(index, LOCK_EX | LOCK_NB) == 0
        {
          let path = folder.appendingPathComponent("pages").path
          let pages = open(path, O_CREAT | O_RDWR, 0o600)
          if pages >= 0
          {
            return Opened(pages: pages,
                          index: index,
                          path: path,
                          folder: folder)
          }
        }

        if index >= 0 { close(index) }
      }

      removeAbandonedFiles()

      let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(temporaryPrefix)\(getpid())-\(UInt64.random(in: 1 ... .max))").path
      let pages = open(path, O_CREAT | O_RDWR | O_TRUNC, 0o600)
      guard pages >= 0 else { return nil }

      return Opened(pages: pages,
                    index: -1,
                    path: path,
                    folder: nil)
    }

    /// The start of a temporary page file's name. The process that made it comes next.
    private static let temporaryPrefix = "akari-shadow-pages-"

    /// Deletes the temporary page files of runs that ended without cleaning up.
    private static func removeAbandonedFiles()
    {
      let folder = FileManager.default.temporaryDirectory
      let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []

      for name in names where name.hasPrefix(temporaryPrefix)
      {
        let owner = name.dropFirst(temporaryPrefix.count).prefix { $0 != "-" }
        guard let pid = pid_t(owner), kill(pid, 0) != 0, errno == ESRCH else { continue }

        unlink(folder.appendingPathComponent(name).path)
      }
    }

    private static func closeFiles(_ opened: Opened)
    {
      close(opened.pages)
      if opened.index >= 0 { close(opened.index) }
      if opened.folder == nil { unlink(opened.path) }
    }

    /// Guards an entry against a torn write. A page whose entry doesn't check out is dropped.
    private static func check(_ key: UInt64,
                              _ tile: Int32) -> UInt32
    {
      UInt32(truncatingIfNeeded: ((key ^ UInt64(UInt32(bitPattern: tile))) &* 0x9E37_79B9_7F4A_7C15) >> 32)
    }

    /// Picks up the pages an earlier run left, starting the folder over when its index is from another layout.
    private func readIndex()
    {
      guard indexFD >= 0 else { return }

      let header = Akari.ShadowAtlas.storeIndexHeader
      let entry = Akari.ShadowAtlas.storeIndexEntry
      var bytes = [UInt8](repeating: 0, count: header + Akari.ShadowAtlas.storePages * entry)
      let read = bytes.withUnsafeMutableBytes { pread(indexFD, $0.baseAddress, $0.count, 0) }

      let matches = read >= header && bytes.withUnsafeBytes
      {
        $0.loadUnaligned(fromByteOffset: 0, as: UInt64.self) == Akari.ShadowAtlas.storeIndexMagic
          && $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self) == Akari.ShadowAtlas.storeIndexVersion
          && $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self) == UInt32(Akari.ShadowAtlas.pageResolution)
      }

      guard matches
      else
      {
        resetFiles()
        return
      }

      bytes.withUnsafeBytes
      { raw in
        for slot in 0 ..< max(min(Akari.ShadowAtlas.storePages, (read - header) / entry), 0)
        {
          let at = header + slot * entry
          let key = raw.loadUnaligned(fromByteOffset: at, as: UInt64.self)
          let tile = raw.loadUnaligned(fromByteOffset: at + 8, as: Int32.self)
          let check = raw.loadUnaligned(fromByteOffset: at + 12, as: UInt32.self)
          guard key != 0 else { continue }

          guard
            slot < slotLimit,
            check == Self.check(key, tile),
            tile >= 0,
            Int(tile) < Akari.ShadowAtlas.tilesPerTilemap
          else
          {
            clearEntry(slot)
            continue
          }

          slotKey[slot] = key
          slotTile[slot] = tile
          stored[key, default: [:]][tile] = Int32(slot)
        }
      }
    }

    /// An empty index, and a file whose old pages no longer take up disk space.
    private func resetFiles()
    {
      guard indexFD >= 0 else { return }

      _ = ftruncate(indexFD, 0)
      var header = [UInt8](repeating: 0, count: Akari.ShadowAtlas.storeIndexHeader)
      header.withUnsafeMutableBytes
      {
        $0.storeBytes(of: Akari.ShadowAtlas.storeIndexMagic,
                      toByteOffset: 0,
                      as: UInt64.self)
        $0.storeBytes(of: Akari.ShadowAtlas.storeIndexVersion,
                      toByteOffset: 8,
                      as: UInt32.self)
        $0.storeBytes(of: UInt32(Akari.ShadowAtlas.pageResolution),
                      toByteOffset: 12,
                      as: UInt32.self)
      }
      _ = header.withUnsafeBytes { pwrite(indexFD, $0.baseAddress, $0.count, 0) }
      _ = ftruncate(indexFD, off_t(Akari.ShadowAtlas.storeIndexHeader + Akari.ShadowAtlas.storePages * Akari.ShadowAtlas.storeIndexEntry))

      // The old pages no longer take up disk space, and init then sizes the file for the pages on file, which is none.
      _ = ftruncate(fd, 0)
      fileBytes = 0
    }

    /// Writes a slot's entry as it stands. Its page is written before it, and its entry is cleared before the page is
    /// reused.
    private func writeEntry(_ slot: Int)
    {
      guard indexFD >= 0 else { return }

      var bytes = [UInt8](repeating: 0, count: Akari.ShadowAtlas.storeIndexEntry)
      if slotKey[slot] != 0
      {
        bytes.withUnsafeMutableBytes
        {
          $0.storeBytes(of: slotKey[slot],
                        toByteOffset: 0,
                        as: UInt64.self)
          $0.storeBytes(of: slotTile[slot],
                        toByteOffset: 8,
                        as: Int32.self)
          $0.storeBytes(of: Self.check(slotKey[slot], slotTile[slot]),
                        toByteOffset: 12,
                        as: UInt32.self)
        }
      }

      let offset = off_t(Akari.ShadowAtlas.storeIndexHeader + slot * Akari.ShadowAtlas.storeIndexEntry)
      _ = bytes.withUnsafeBytes { pwrite(indexFD, $0.baseAddress, $0.count, offset) }
    }

    private func clearEntry(_ slot: Int)
    {
      guard indexFD >= 0 else { return }

      let bytes = [UInt8](repeating: 0, count: Akari.ShadowAtlas.storeIndexEntry)
      let offset = off_t(Akari.ShadowAtlas.storeIndexHeader + slot * Akari.ShadowAtlas.storeIndexEntry)
      _ = bytes.withUnsafeBytes { pwrite(indexFD, $0.baseAddress, $0.count, offset) }
    }

    // MARK: tilemaps

    /// Follows each tilemap's key. A tilemap whose key changed or that went dirty starts a new generation and picks up
    /// what the file holds for its key. `restale` starts every tilemap over.
    func update(keys: [UInt64],
                dirty: SIMD4<Int32>,
                restale: Bool)
    {
      for tilemap in 0 ..< Akari.ShadowAtlas.maxTilemaps
      {
        let isDirty = tilemap < Akari.ShadowAtlas.maxPunctualTilemaps
          && (UInt32(bitPattern: dirty[tilemap / 32]) >> UInt32(tilemap % 32)) & 1 != 0
        guard restale
          || isDirty
          || keys[tilemap] != tilemapKeys[tilemap] else { continue }

        if restale || isDirty { stales[tilemap] &+= 1 }
        invalidate(tilemap: tilemap)
        tilemapKeys[tilemap] = keys[tilemap]
        adopt(tilemap: tilemap)
      }
    }

    /// Starts a tilemap's next generation and lets go of its tiles. Their pages stay on file under the old key.
    private func invalidate(tilemap: Int)
    {
      generations[tilemap] &+= 1
      if generations[tilemap] == 0 { generations[tilemap] = 1 }

      let base = tilemap * Akari.ShadowAtlas.tilesPerTilemap
      for tile in base ..< base + Akari.ShadowAtlas.tilesPerTilemap
      {
        forget(tile: tile)
      }
    }

    /// Hands a tilemap the pages on file for its key. The gpu marks them as captured, so their tiles are restored.
    private func adopt(tilemap: Int)
    {
      let key = tilemapKeys[tilemap]
      guard key != 0, let pages = stored[key] else { return }

      let base = Int32(tilemap * Akari.ShadowAtlas.tilesPerTilemap)
      for (local, slot) in pages where tileOfSlot[Int(slot)] < 0
      {
        let tile = base + local
        slotOfTile[Int(tile)] = slot
        tileOfSlot[Int(slot)] = tile
        slotUsed[Int(slot)] = frame
        adoptions.append(tile)
      }
    }

    private func forget(tile: Int)
    {
      let slot = slotOfTile[tile]
      if slot >= 0
      {
        slotOfTile[tile] = -1
        tileOfSlot[Int(slot)] = -1
      }

      // A staged page stays out of reuse until the frames that may still read it are done.
      if let staged = stagedOfTile.removeValue(forKey: Int32(tile))
      {
        stagedTile[staged] = -1
      }
    }

    /// Frees a slot and its entry.
    private func drop(slot: Int)
    {
      let key = slotKey[slot]
      if key != 0
      {
        stored[key]?[slotTile[slot]] = nil
        if stored[key]?.isEmpty == true { stored[key] = nil }
      }

      let tile = tileOfSlot[slot]
      if tile >= 0 { slotOfTile[Int(tile)] = -1 }

      tileOfSlot[slot] = -1
      slotKey[slot] = 0
      slotTile[slot] = -1
      slotEpoch[slot] = -1
      clearEntry(slot)
      freeSlots.append(Int32(slot))
    }

    /// Drops what this run drew while the materials were still loading. What earlier runs left stays.
    func dropWrittenThisRun()
    {
      for slot in 0 ..< slotLimit where slotKey[slot] != 0 && slotEpoch[slot] >= 0
      {
        drop(slot: slot)
      }
    }

    /// Drops every page on file, because the materials changed under them or the cache was cleared.
    func dropAll()
    {
      for slot in 0 ..< slotLimit where slotKey[slot] != 0
      {
        drop(slot: slot)
      }

      waitedAt.removeAll()
    }

    /// Returns a free file slot, or the one used longest ago.
    private func takeSlot() -> Int
    {
      if let free = freeSlots.lastIndex(where: { Int($0) < slotRoom }) { return Int(freeSlots.remove(at: free)) }

      var oldest = 0
      for slot in 1 ..< slotRoom where slotUsed[slot] < slotUsed[oldest]
      {
        oldest = slot
      }

      drop(slot: oldest)
      return Int(freeSlots.removeLast())
    }

    /// Files the pages a frame in flight captured under the key they were drawn for, so a key that comes back streams
    /// them at once. A tilemap that kept its key and generation also takes the page as its own.
    func write(capture: UnsafeRawPointer,
               count: Int,
               ring: Int)
    {
      defer { captureFrames[ring] = 0 }
      guard
        captureFrames[ring] != 0,
        captureGenerations[ring].count == generations.count,
        captureKeys[ring].count == generations.count,
        captureStales[ring].count == stales.count
      else { return }

      let list = capture.assumingMemoryBound(to: UInt32.self)
      var end = 0
      defer { grow(toHold: end) }
      for n in 0 ..< min(count, Akari.ShadowAtlas.storeCapturesPerFrame)
      {
        let tile = Int(list[n * 2])
        guard tile < Akari.ShadowAtlas.storeTiles else { continue }

        let tilemap = tile / Akari.ShadowAtlas.tilesPerTilemap
        let key = captureKeys[ring][tilemap]
        let current = captureGenerations[ring][tilemap] == generations[tilemap]
        guard
          key != 0,
          captureStales[ring][tilemap] == stales[tilemap],
          !current || slotOfTile[tile] < 0
        else { continue }

        // An older page of the same tile under the same key is stale, since it was drawn before something it sees
        // changed.
        let local = Int32(tile % Akari.ShadowAtlas.tilesPerTilemap)
        if let old = stored[key]?[local] { drop(slot: Int(old)) }

        let slot = takeSlot()
        let texels = capture + (Akari.ShadowAtlas.storeCaptureHeader + n * Akari.ShadowAtlas.storePageTexels) * MemoryLayout<UInt32>.size
        var written = 0
        while written < Akari.ShadowAtlas.storePageBytes
        {
          let count = pwrite(fd,
                             texels + written,
                             Akari.ShadowAtlas.storePageBytes - written,
                             off_t(slot * Akari.ShadowAtlas.storePageBytes + written))
          guard count > 0 else { break }
          written += count
        }

        guard written == Akari.ShadowAtlas.storePageBytes
        else
        {
          freeSlots.append(Int32(slot))
          continue
        }

        slotKey[slot] = key
        slotTile[slot] = local
        slotEpoch[slot] = epoch
        stored[key, default: [:]][local] = Int32(slot)
        writeEntry(slot)
        end = max(end, slot + 1)

        slotUsed[slot] = frame
        stats.capturedPages += 1
        guard current else { continue }

        slotOfTile[tile] = Int32(slot)
        tileOfSlot[slot] = Int32(tile)
      }
    }

    // MARK: staging

    /// What staging a tile's page did.
    enum Staged
    {
      /// A load started.
      case loaded
      /// The page was already staged, or nothing was stored to load.
      case kept
      /// No staging slot is free this frame.
      case full
    }

    /// Keeps a tile's stored page in staging and on the restore list until `until`, loading it when it isn't staged
    /// yet. A page that is still listed only stays longer, and a slot leaves the list before a frame in flight could
    /// see it reused.
    func stage(tile: Int32,
               until: UInt64) -> Staged
    {
      guard
        tile >= 0,
        Int(tile) < Akari.ShadowAtlas.storeTiles,
        case let slot = slotOfTile[Int(tile)],
        slot >= 0
      else { return .kept }

      if let staged = stagedOfTile[tile], stagedUntil[staged] >= frame
      {
        stagedUntil[staged] = max(stagedUntil[staged], until)
        return .kept
      }

      guard let target = takeStaging() else { return .full }

      if let old = stagedOfTile[tile] { stagedTile[old] = -1 }
      stagedOfTile[tile] = target
      stagedTile[target] = tile
      stagedUntil[target] = until
      stagedTicket[target] = Self.uncommitted
      uncommittedSlots.append(target)
      slotUsed[Int(slot)] = frame

      gl.ioLoad(file: file,
                offset: UInt64(slot) * UInt64(Akari.ShadowAtlas.storePageBytes),
                target: GLenum(GL_TEXTURE_2D_ARRAY),
                texture: staging,
                level: 0,
                x: 0,
                y: 0,
                layer: GLint(target),
                width: GLsizei(Akari.ShadowAtlas.pageResolution),
                height: GLsizei(Akari.ShadowAtlas.pageResolution),
                format: GLenum(GL_RED_INTEGER),
                type: GL_UNSIGNED_INT,
                bytesPerRow: GLsizei(Akari.ShadowAtlas.pageResolution * MemoryLayout<UInt32>.size))
      stats.loadedPages += 1
      return .loaded
    }

    /// A staging slot whose load is queued but not committed yet.
    static let uncommitted = UInt64.max

    /// Sends the loads staged since the last commit. Each slot joins the restore list once its ticket lands.
    func commit()
    {
      guard !uncommittedSlots.isEmpty else { return }
      defer { uncommittedSlots.removeAll(keepingCapacity: true) }

      let ticket = gl.ioCommit()
      guard ticket != 0
      else
      {
        // Nothing went out, so the slots hold nothing and leave the list.
        for slot in uncommittedSlots
        {
          stagedUntil[slot] = 0
          if stagedTile[slot] >= 0 { stagedOfTile.removeValue(forKey: stagedTile[slot]) }
          stagedTile[slot] = -1
        }
        return
      }

      tickets.append(ticket)
      for slot in uncommittedSlots
      {
        stagedTicket[slot] = ticket
      }
    }

    /// Returns whether a staging slot's page has landed.
    func landed(slot: Int) -> Bool
    {
      let ticket = stagedTicket[slot]
      guard ticket != 0 else { return true }
      guard ticket != Self.uncommitted, gl.ioStatus(ticket) == GLint(LGL_IO_COMPLETE) else { return false }

      stagedTicket[slot] = 0
      return true
    }

    /// The timeline frame each recent store frame showed, so a report lands on the frame that asked.
    func remember(timelineFrame: Int?)
    {
      let serial = UInt32(truncatingIfNeeded: frame)
      timelineOfFrame[serial] = timelineFrame
      timelineOfFrame.removeValue(forKey: serial &- UInt32(Akari.ShadowAtlas.storeTimelineKept))
    }

    /// Stages the pages that tiles of a recent frame waited on, and remembers them on that frame's timeline frame for
    /// the next pass.
    func load(report serial: UInt32,
              waiting: UnsafePointer<UInt32>,
              count: Int,
              budget: inout Int)
    {
      let timelineFrame = timelineOfFrame[serial] ?? nil
      let until = frame + UInt64(Akari.ShadowAtlas.stagedFrames)
      for n in 0 ..< count
      {
        let tile = Int32(bitPattern: waiting[n])
        if let timelineFrame { waitedAt[timelineFrame, default: []].insert(tile) }
        guard budget > 0 else { continue }

        switch stage(tile: tile, until: until)
        {
          case .loaded: budget -= 1
          case .kept: break
          case .full: budget = 0
        }
      }
    }

    /// Stages ahead what the coming timeline frames waited on in an earlier pass, so a cut finds its pages loaded.
    func prefetch(from timelineFrame: Int,
                  budget: inout Int)
    {
      for lead in 1 ... Akari.ShadowAtlas.storePrefetchFrames
      {
        guard budget > 0, let tiles = waitedAt[timelineFrame + lead] else { continue }

        let until = frame + UInt64(lead + Akari.ShadowAtlas.stagedFrames)
        for tile in tiles where budget > 0
        {
          switch stage(tile: tile, until: until)
          {
            case .loaded: budget -= 1
            case .kept: break
            case .full: budget = 0
          }
        }
      }
    }

    /// Returns a staging slot that no frame in flight can still read.
    private func takeStaging() -> Int?
    {
      let settled = UInt64(Akari.ShadowAtlas.bufferRing + 1)
      for step in 0 ..< Akari.ShadowAtlas.stagingPages
      {
        let slot = (stagingCursor + step) % Akari.ShadowAtlas.stagingPages
        guard
          stagedUntil[slot] + settled <= frame,
          landed(slot: slot)
        else { continue }

        if stagedTile[slot] >= 0 { stagedOfTile.removeValue(forKey: stagedTile[slot]) }
        stagedTile[slot] = -1
        stagingCursor = (slot + 1) % Akari.ShadowAtlas.stagingPages
        return slot
      }

      return nil
    }

    /// Returns whether a load failed. The pages it was meant to fill were restored with whatever staging held.
    func loadFailed() -> Bool
    {
      while let ticket = tickets.first
      {
        switch gl.ioStatus(ticket)
        {
          case GLint(LGL_IO_FAILED): return true
          case GLint(LGL_IO_COMPLETE): tickets.removeFirst()
          default: return false
        }
      }

      return false
    }
  }

  /// Each tilemap's store key this frame. A light face is keyed by its view and the glass it sees through, and the
  /// sun's level by its view and whether its glass map shadows the glass.
  func storeKeys() -> [UInt64]
  {
    var keys = [UInt64](repeating: 0, count: Self.maxTilemaps)
    for (light, faces) in frameFit.punctualFaces.enumerated() where faces.count == Self.facesPerLight
    {
      let glass = Float((glassSlots >> UInt32(light)) & 1)
      for (face, fit) in faces.enumerated()
      {
        keys[light * Self.facesPerLight + face] = Self.stableKey(1,
                                                                 fit.viewProjection,
                                                                 [
                                                                   fit.near,
                                                                   fit.far,
                                                                   glass,
                                                                 ])
      }
    }

    for (index, slot) in frameFit.slots.enumerated() where index < frameFit.directional.count
    {
      keys[Self.directionalTilemapBase + slot] = Self.stableKey(2,
                                                                frameFit.directional[index].viewProjection,
                                                                [glassSun ? 1 : 0])
    }

    return keys
  }

  /// Opens the store for the settled static scene, writes what an earlier frame captured, and starts loading what
  /// recent frames waited on. Returns the dirty faces, widened to every face when a load failed.
  func beginStoreFrame(dirty: SIMD4<Int32>,
                       staticCasters: [Casters]) -> SIMD4<Int32>
  {
    let built = [
      Kernel.storeRestore,
      .storeRestoreCopy,
      .storeHold,
      .storeReport,
      .storeCapture,
      .storeCaptureCopy,
      .storeAdopt,
    ].allSatisfy { kernels[$0].isBuilt }

    // The drawn count runs with the store off too, so the two can be compared.
    var drawn = 0
    withMappedBuffer(buffers[.storeCounters], as: UInt32.self) { drawn = Int($0[4]) }
    storeStats.drawnPages = drawn

    guard streamsPages, built, !storeFailed
    else
    {
      closeStore()
      return dirty
    }

    // The static scene names the folder, and it is recomputed only when the static casters changed.
    if storeScene.key == 0 || frameFit.staticRedraw != 0
    {
      let key = Self.sceneKey(staticCasters)
      if key != storeScene.key
      {
        storeScene.key = key
        storeScene.steady = 0
        storeScene.onDisk = FileManager.default.fileExists(atPath: Self.storeFolder(for: key).appendingPathComponent("index").path)
      }
    }
    storeScene.steady += 1

    // A clear empties every folder, and the open one goes through its store so its own files stay consistent.
    let cache = Self.pageCache
    let clears = cache.clearRequests
    if clears != storeScene.clears
    {
      storeScene.clears = clears
      store?.dropAll()
      Akari.CacheFolder.clear(cache.folder,
                              keeping: Set([store?.folder?.standardizedFileURL].compactMap(\.self)))
    }

    let limits = cache.limits
    let persists = cache.persists
    if store?.sceneKey != storeScene.key
      || store?.limits != limits
      || store?.persists != persists
    {
      // The store opens at once, so every page drawn from the first frame is filed and streams back when its key
      // returns.
      closeStore()
      store = PageStore(sceneKey: storeScene.key,
                        limits: limits,
                        persists: persists,
                        generations: storeScene.generations)
      if store == nil
      {
        storeFailed = true
        Akari.Log.error("shadow", "the shadow page store could not open its file, pages redraw instead")
        return dirty
      }
      store?.fresh = !storeScene.onDisk
    }

    guard let store else { return dirty }
    if storeScene.steady >= Self.storeSettleFrames { store.settled = true }

    // The staged pages may hold anything after a failed load, so every face redraws and the store closes.
    if store.loadFailed()
    {
      Akari.Log.error("shadow", "a shadow page load failed, the store closes and every point light page redraws")
      closeStore()
      storeFailed = true
      return SIMD4(repeating: -1)
    }

    store.frame += 1
    store.closeRetiredFiles()

    // The materials decide what the static depth lets through. While they load, a page drawn during this run is dropped
    // and an earlier run's page is kept. A change once they are loaded stales every page.
    let fingerprint: [UInt] = [
      UInt(materialAtlas),
      UInt(materialConstants),
      UInt(styles),
    ]
    var restale = false
    if fingerprint != store.fingerprint
    {
      if store.fingerprint.isEmpty || store.fingerprint.contains(0) { store.dropWrittenThisRun() }
      else { store.dropAll() }

      store.fingerprint = fingerprint
      store.epoch += 1
      restale = true
    }

    store.update(keys: storeKeys(),
                 dirty: dirty,
                 restale: restale)

    // This frame's ring slot was last written three frames ago, so the gpu is done with it.
    if
      let args = gl.mapBuffer(frame[.storeCaptureArgs]),
      let capture = gl.mapBuffer(frame[.storeCapture])
    {
      store.write(capture: capture,
                  count: Int(args.assumingMemoryBound(to: UInt32.self)[2]),
                  ring: ringCursor)
      gl.unmapBuffer(frame[.storeCapture])
      gl.unmapBuffer(frame[.storeCaptureArgs])
    }

    for args in [
      frame[.storeRestoreArgs],
      frame[.storeCaptureArgs],
    ]
    {
      withMappedBuffer(args, as: UInt32.self)
      {
        $0[0] = UInt32(Self.pageResolution / 16)
        $0[1] = UInt32(Self.pageResolution / 16)
        $0[2] = 0
      }
    }

    store.remember(timelineFrame: timelineFrame)
    var budget = Self.storeLoadsPerFrame

    var size: GLsizei = 0
    if
      let raw = gl.computeReadbackLatest(store.report, size: &size),
      size >= GLsizei(Self.storeReportHeader * MemoryLayout<UInt32>.size)
    {
      let report = raw.assumingMemoryBound(to: UInt32.self)
      if report[0] != store.reportFrame
      {
        store.reportFrame = report[0]
        store.load(report: report[0],
                   waiting: report + Self.storeReportHeader,
                   count: min(Int(report[1]), Self.storeNeedsReported),
                   budget: &budget)
      }
    }

    // Nothing waits on a load, neither the gpu nor the cpu. A page joins the restore list on the frame it lands, and
    // its tile shows the coarser level until then.
    if let timelineFrame { store.prefetch(from: timelineFrame, budget: &budget) }
    store.commit()

    store.stagedCount = 0
    withMappedBuffer(frame[.storeStaged], as: UInt32.self)
    { staged in
      for slot in 0 ..< Self.stagingPages where store.stagedTile[slot] >= 0
        && store.stagedUntil[slot] >= store.frame
        && store.landed(slot: slot)
      {
        staged[store.stagedCount * 2] = UInt32(store.stagedTile[slot])
        staged[store.stagedCount * 2 + 1] = UInt32(slot)
        store.stagedCount += 1
      }
    }

    withMappedBuffer(frame[.storeGenerations], as: UInt32.self)
    { generations in
      for tilemap in 0 ..< Self.maxTilemaps
      {
        generations[tilemap] = store.generations[tilemap]
      }
    }

    store.adoptedCount = min(store.adoptions.count, Self.storeAdoptsPerFrame)
    if store.adoptedCount > 0
    {
      withMappedBuffer(frame[.storeAdopted], as: UInt32.self)
      { adopted in
        for n in 0 ..< store.adoptedCount
        {
          adopted[n] = UInt32(store.adoptions[n])
        }
      }

      store.adoptions.removeFirst(store.adoptedCount)
      store.stats.adoptedPages += store.adoptedCount
    }

    withMappedBuffer(buffers[.storeCounters], as: UInt32.self)
    { counters in
      store.stats.mismatchedTexels = Int(counters[0])
      store.stats.checkedTexels = Int(counters[1])
      store.stats.restoredPages = Int(counters[2])
      store.stats.waitingPages = Int(counters[3])
    }

    store.stats.storedPages = store.slotLimit - store.freeSlots.count
    storeStats = store.stats
    storeStats.drawnPages = drawn

    return dirty
  }

  /// Closes the store, keeping its generations so the next one starts past them.
  func closeStore()
  {
    guard let closing = store else { return }
    storeScene.generations = closing.generations
    let unsettled = closing.fresh && !closing.settled ? closing.folder : nil
    store = nil

    // A scene whose casters changed before it held still was only part of a load, and its folder would never be opened
    // again.
    if let unsettled { try? FileManager.default.removeItem(at: unsettled) }
  }

  /// Tells the gpu which tiles were found on file, hands the staged pages to the tiles still waiting on them, then
  /// lists the tiles that still wait.
  func dispatchStoreRestore(hasDynamicCasters: Bool)
  {
    guard let store else { return }

    if store.adoptedCount > 0
    {
      let adopt = kernels[.storeAdopt]
      adopt.set(.params, SIMD4<Int32>(Int32(store.adoptedCount),
                                      0,
                                      0,
                                      0))
      adopt.bind(frame[.storeGenerations],
                 buffers[.storeCaptured],
                 frame[.storeAdopted])
      adopt.dispatch((store.adoptedCount + 63) / 64)
      store.adoptedCount = 0
    }

    store.stats.restoresShow = !hasDynamicCasters
    if store.stagedCount > 0
    {
      countRestoredPages()
      // With nothing dynamic to draw over it, a restored page shows this frame without waiting on its view's draw.
      let restore = kernels[.storeRestore]
      restore.set(.params, SIMD4<Int32>(Int32(store.stagedCount),
                                        Self.checksStore ? 1 : 0,
                                        hasDynamicCasters ? 0 : 1,
                                        0))
      restore.bind(buffers[.tiles],
                   frame[.storeStaged],
                   buffers[.storeRestoreList],
                   frame[.storeRestoreArgs])
      restore.dispatch((store.stagedCount + 63) / 64)

      if !Self.checksStore
      {
        let copy = kernels[.storeRestoreCopy]
        copy.bind(buffers[.storeRestoreList])
        copy.image(store.staging,
                   at: 0,
                   format: GLenum(GL_R32UI))
        copy.image(staticAtlas,
                   at: 1,
                   format: GLenum(GL_R32UI))
        copy.image(atlas,
                   at: 2,
                   format: GLenum(GL_R32UI))
        copy.dispatch(indirect: frame[.storeRestoreArgs])
      }
    }

    // A final frame never shows a coarse stand in, and the check redraws what it restored to compare the two, so
    // neither case holds. Nor does a scene with dynamic casters, since the coarse level stands in with them where they
    // were and they move every frame.
    let holds = !Self.checksStore
      && !drawsEveryTile
      && !hasDynamicCasters
    let report = gl.computeReadbackCurrentBuffer(store.report)
    let hold = kernels[.storeHold]
    hold.set(.params, SIMD4<Int32>(Int32(truncatingIfNeeded: store.frame),
                                   Int32(Self.storeHoldFrames),
                                   holds ? 1 : 0,
                                   0))
    hold.bind(buffers[.tiles],
              frame[.storeGenerations],
              buffers[.storeCaptured],
              buffers[.storeHeld],
              buffers[.storeNeeded],
              report)
    hold.dispatch((Self.storeTiles + 63) / 64)

    let stamp = kernels[.storeReport]
    stamp.set(.params, SIMD4<Int32>(Int32(truncatingIfNeeded: store.frame),
                                    0,
                                    0,
                                    0))
    stamp.bind(buffers[.storeNeeded],
               frame[.storeRestoreArgs],
               buffers[.storeCounters],
               report)
    stamp.readback(store.report, at: 3)
    stamp.dispatch(1)
  }

  /// Copies a few static pages the store doesn't hold yet out for the cpu to write, after this frame's draws.
  func dispatchStoreCapture()
  {
    if kernels[.storeDrawn].isBuilt
    {
      kernels[.storeDrawn].bind(buffers[.tiles],
                                buffers[.storeCounters])
      kernels[.storeDrawn].dispatch((Self.storeTiles + 63) / 64)
    }

    guard let store else { return }

    store.captureGenerations[ringCursor] = store.generations
    store.captureKeys[ringCursor] = store.tilemapKeys
    store.captureStales[ringCursor] = store.stales
    store.captureFrames[ringCursor] = store.frame

    let capture = kernels[.storeCapture]
    capture.set(.params, SIMD4<Int32>(Int32(Self.storeCapturesPerFrame),
                                      0,
                                      0,
                                      0))
    capture.bind(buffers[.tiles],
                 frame[.storeGenerations],
                 buffers[.storeCaptured],
                 frame[.storeCaptureArgs],
                 frame[.storeCapture])
    capture.dispatch((Self.storeTiles + 63) / 64)

    let copy = kernels[.storeCaptureCopy]
    copy.bind(frame[.storeCapture])
    copy.image(staticAtlas,
               at: 0,
               format: GLenum(GL_R32UI))
    copy.dispatch(indirect: frame[.storeCaptureArgs])

    if Self.checksStore, store.stagedCount > 0, kernels[.storeVerify].isBuilt
    {
      let verify = kernels[.storeVerify]
      verify.bind(buffers[.tiles],
                  buffers[.storeRestoreList],
                  buffers[.storeCounters])
      verify.image(store.staging,
                   at: 0,
                   format: GLenum(GL_R32UI))
      verify.image(staticAtlas,
                   at: 1,
                   format: GLenum(GL_R32UI))
      verify.dispatch(indirect: frame[.storeRestoreArgs])
    }
  }
}
