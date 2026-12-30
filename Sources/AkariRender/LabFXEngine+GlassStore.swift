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

extension Akari.LabFXEngine
{
  /// Keeps each glass light's maps on disk once a still scene settles, and streams them back instead of drawing them
  /// again.
  final class GlassStore
  {
    /// One of the glass atlases a tile is kept in, in the order a tile's file lays them out.
    struct Plane
    {
      var texture: GLuint
      var bytes: Int
      var format: GLenum
      var type: GLenum
    }

    /// This is bumped whenever the glass maps draw differently, so older files are never read.
    static let version: UInt64 = 2
    /// The most map files a scene keeps. The ones used longest ago go first, so the maps of lights and glass that have
    /// since moved or changed don't pile up.
    static let filesPerScene = 32
    /// The frames the atlases must hold the same maps before they are written, so maps that are redrawn every frame
    /// never go to disk.
    static let settleFrames = 2
    /// The frames a capture waits for the gpu to finish before its buffer is read.
    static let captureDelay = 3
    /// The tiles captured in one frame, so a scene with many glass lights spreads its copies out.
    static let capturesPerFrame = 4

    static var texels: Int
    {
      Akari.RenderGraph.GlassAtlas.tile * Akari.RenderGraph.GlassAtlas.tile
    }

    /// The bytes a texel takes across every plane. See `planes`.
    static let texelBytes = 88

    static var tileBytes: Int
    {
      texels * texelBytes
    }

    /// The atlases of one tile in file order: the near and far sides of the nearest glass, then of the glass behind it,
    /// then the light let through.
    static func planes(_ textures: GlassTextures) -> [Plane]
    {
      let wide: GLenum = GL_RGBA
      let single = GLenum(GL_RED)
      let float: GLenum = GL_FLOAT
      let half = GLenum(GL_HALF_FLOAT)
      return [
        Plane(texture: textures.near.surface,
              bytes: 16,
              format: wide,
              type: float),
        Plane(texture: textures.near.normal,
              bytes: 8,
              format: wide,
              type: half),
        Plane(texture: textures.far.surface,
              bytes: 4,
              format: single,
              type: float),
        Plane(texture: textures.far.normal,
              bytes: 8,
              format: wide,
              type: half),
        Plane(texture: textures.behindNear.surface,
              bytes: 16,
              format: wide,
              type: float),
        Plane(texture: textures.behindNear.normal,
              bytes: 8,
              format: wide,
              type: half),
        Plane(texture: textures.behindFar.surface,
              bytes: 4,
              format: single,
              type: float),
        Plane(texture: textures.behindFar.normal,
              bytes: 8,
              format: wide,
              type: half),
        Plane(texture: textures.transmit.near,
              bytes: 8,
              format: wide,
              type: half),
        Plane(texture: textures.transmit.behind,
              bytes: 8,
              format: wide,
              type: half),
      ]
    }

    fileprivate enum Kernel: Akari.ComputeKernelName
    {
      case capture
      case restore

      static let label = "glass-store"
      var glsl: String
      {
        ""
      }

      var msl: String
      {
        switch self
        {
          case .capture: GlassStore.captureMSL
          case .restore: GlassStore.restoreMSL
        }
      }

      var threadgroup: SIMD3<Int>
      {
        SIMD3(16, 16, 1)
      }
    }

    /// A tile copied into a buffer that the cpu reads once the gpu is done with it.
    private final class Write: @unchecked Sendable
    {
      let key: UInt64
      let url: URL
      let buffer: GLuint
      let frame: Int
      var started = false
      private let lock = NSLock()
      private var finished = false

      init(key: UInt64,
           url: URL,
           buffer: GLuint,
           frame: Int)
      {
        self.key = key
        self.url = url
        self.buffer = buffer
        self.frame = frame
      }

      var done: Bool
      {
        lock.withLock { finished }
      }

      func finish()
      {
        lock.withLock { finished = true }
      }
    }

    /// A tile waiting for this frame's capture pass.
    struct Capture
    {
      var key: UInt64
      var tile: Int
    }

    private struct Bytes: @unchecked Sendable
    {
      let pointer: UnsafeMutableRawPointer
    }

    private var kernels = Akari.ComputeKernels<Kernel>()
    private var failed = false
    private var frame = 0
    private var writes: [Write] = []
    private let writing = DispatchGroup()
    private let queue = DispatchQueue(label: "foundation.wabi.akari.glass-store",
                                      qos: .utility)

    /// The static scene whose folder the files go in.
    private(set) var sceneKey: UInt64 = 0
    /// Each frame's file key of the maps the atlases hold, whether drawn or streamed, and the texture uploads they saw.
    var residentKeys: [UInt64] = []
    var residentUploads = 0
    /// How many frames the atlases have held the same maps.
    private var steady = 0
    /// The keys whose files are whole on disk. A write joins only once it is renamed into place.
    private var ready: Set<UInt64> = []
    /// The keys captured once during this run, so a write that failed is not tried again every frame.
    private var attempted: Set<UInt64> = []
    private var clears = 0
    private(set) var pending: [Capture] = []
    /// The tiles streamed into buffers this frame, which the store pass copies into the atlases before anything reads
    /// them.
    private(set) var staged: [(tile: Int, buffer: GLuint)] = []
    /// The copied buffers, kept until the frames that read them are done.
    private var retired: [(buffer: GLuint, frame: Int)] = []

    private(set) var loadedTiles = 0
    private(set) var writtenTiles = 0

    func precompileShaders()
    {
      guard kernels.isEmpty, !failed else { return }
      kernels = .precompile()
    }

    private func prepare() -> Bool
    {
      if failed { return false }
      precompileShaders()
      if !kernels.allBuilt
      {
        guard kernels.wait().isEmpty
        else
        {
          Akari.Log.error("glass", "glass store kernel failed to compile, glass maps are drawn every time")
          failed = true
          return false
        }
      }

      return true
    }

    /// Every map file starts with this, and the files of this version start with `versionPrefix`.
    private static let filePrefix = "glass-"
    private static var versionPrefix: String
    {
      "\(filePrefix)v\(version)-"
    }

    static func url(_ key: UInt64,
                    scene: UInt64) -> URL
    {
      Akari.ShadowAtlas.storeFolder(for: scene).appendingPathComponent(versionPrefix + String(format: "%016llx",
                                                                                              key))
    }

    /// Removes the scene's map files that an older version wrote, and the ones used longest ago past `filesPerScene`.
    private static func prune(_ folder: URL)
    {
      Akari.CacheFolder.prune(folder,
                              prefix: filePrefix,
                              current: versionPrefix,
                              count: filesPerScene)
    }

    /// Starts over for another static scene, and trims what its folder holds off the render thread.
    func open(scene: UInt64)
    {
      guard scene != sceneKey else { return }
      sceneKey = scene
      residentKeys = []
      steady = 0
      ready = []
      attempted = []
      guard scene != 0 else { return }
      let folder = Akari.ShadowAtlas.storeFolder(for: scene)
      queue.async { Self.prune(folder) }
    }

    /// Marks the maps the atlases now hold. A change starts the count over before they are written.
    func hold(_ keys: [UInt64],
              uploads: Int)
    {
      if keys == residentKeys, uploads == residentUploads
      {
        steady += 1
      }
      else
      {
        steady = 0
        residentKeys = keys
        residentUploads = uploads
      }
    }

    /// The atlases lost what they held, either through a rebuild or a frame with no glass.
    func forget()
    {
      residentKeys = []
      steady = 0
    }

    var settled: Bool
    {
      steady >= Self.settleFrames
    }

    /// Clearing the cache in the preferences removes the open scene's glass files too.
    func clear(requests: Int)
    {
      guard requests != clears else { return }
      clears = requests
      ready = []
      attempted = []
      guard sceneKey != 0 else { return }
      let folder = Akari.ShadowAtlas.storeFolder(for: sceneKey)
      for url in (try? FileManager.default.contentsOfDirectory(at: folder,
                                                               includingPropertiesForKeys: nil)) ?? []
        where url.lastPathComponent.hasPrefix(Self.filePrefix)
      {
        try? FileManager.default.removeItem(at: url)
      }
    }

    /// Returns whether a key's file is whole on disk, from this run's writes or an earlier run's.
    func exists(_ key: UInt64) -> Bool
    {
      if ready.contains(key) { return true }
      guard FileManager.default.fileExists(atPath: Self.url(key, scene: sceneKey).path) else { return false }
      ready.insert(key)
      return true
    }

    /// Streams each tile's file into a buffer of its own. The store pass copies them into the atlases once the gpu has
    /// them.
    func load(_ tiles: [(key: UInt64, tile: Int)]) -> Bool
    {
      guard prepare() else { return false }

      var files: [GLuint] = []
      var buffers: [(tile: Int, buffer: GLuint)] = []
      defer { files.forEach { gl.closeIOFile($0) } }
      let discard = { buffers.forEach { gl.deleteBuffer($0.buffer) } }
      for (key, tile) in tiles
      {
        let url = Self.url(key, scene: sceneKey)
        let file = gl.openIOFile(url.path)
        guard file != 0
        else
        {
          discard()
          return false
        }
        files.append(file)

        let buffer = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ,
                                     sizeBytes: GLsizei(Self.tileBytes))
        guard buffer != 0
        else
        {
          discard()
          return false
        }
        buffers.append((tile, buffer))

        gl.ioLoad(file: file,
                  offset: 0,
                  buffer: buffer,
                  bufferOffset: 0,
                  size: UInt64(Self.tileBytes))
        Akari.CacheFolder.touch(url)
      }

      let ticket = gl.ioCommit()
      guard ticket != 0
      else
      {
        discard()
        return false
      }
      gl.ioWaitGPU(ticket)
      staged += buffers
      loadedTiles += tiles.count
      return true
    }

    /// Copies the tiles streamed this frame into the atlases. The store pass runs this before the maps are read.
    func restore(_ textures: GlassTextures)
    {
      defer { staged = [] }
      guard !staged.isEmpty else { return }

      let planes = Self.planes(textures)
      guard !planes.contains(where: { $0.texture == 0 })
      else
      {
        staged.forEach { gl.deleteBuffer($0.buffer) }
        return
      }

      let formats: [GLenum] = [
        GL_RGBA32F,
        GLenum(GL_RGBA16F),
        GLenum(GL_R32F),
        GLenum(GL_RGBA16F),
        GL_RGBA32F,
        GLenum(GL_RGBA16F),
        GLenum(GL_R32F),
        GLenum(GL_RGBA16F),
        GLenum(GL_RGBA16F),
        GLenum(GL_RGBA16F),
      ]
      let kernel = kernels[.restore]
      for (tile, buffer) in staged
      {
        let origin = Akari.RenderGraph.GlassAtlas.origin(tile)
        kernel.set(.params, SIMD4<Int32>(Int32(origin.x),
                                         Int32(origin.y),
                                         0,
                                         0))
        kernel.bind(buffer)
        for (index, plane) in planes.enumerated()
        {
          kernel.image(plane.texture,
                       at: index,
                       format: formats[index])
        }
        let groups = Akari.RenderGraph.GlassAtlas.tile / 16
        kernel.dispatch(groups, groups)
        retired.append((buffer, frame))
      }
    }

    /// Picks the tiles this frame's capture pass copies, which are the ones with no file yet.
    func queue(_ tiles: [(key: UInt64, tile: Int)])
    {
      pending = []
      let busy = Set(writes.map(\.key))
      for (key, tile) in tiles where !attempted.contains(key)
        && !busy.contains(key)
        && !exists(key)
      {
        attempted.insert(key)
        pending.append(Capture(key: key, tile: tile))
        if pending.count == Self.capturesPerFrame { break }
      }
    }

    /// Copies the pending tiles into buffers. The capture pass runs this after the maps are drawn.
    func capture(_ textures: GlassTextures)
    {
      defer { pending = [] }
      guard !pending.isEmpty, sceneKey != 0, prepare() else { return }

      let planes = Self.planes(textures)
      guard !planes.contains(where: { $0.texture == 0 }) else { return }

      let kernel = kernels[.capture]
      for capture in pending
      {
        let buffer = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_WRITE | LGL_BUFFER_MAP_READ,
                                     sizeBytes: GLsizei(Self.tileBytes))
        guard buffer != 0 else { return }

        let origin = Akari.RenderGraph.GlassAtlas.origin(capture.tile)
        kernel.set(.params, SIMD4<Int32>(Int32(origin.x),
                                         Int32(origin.y),
                                         0,
                                         0))
        kernel.bind(buffer)
        for (index, plane) in planes.enumerated()
        {
          kernel.sample(plane.texture, at: index)
        }
        let groups = Akari.RenderGraph.GlassAtlas.tile / 16
        kernel.dispatch(groups, groups)

        writes.append(Write(key: capture.key,
                            url: Self.url(capture.key, scene: sceneKey),
                            buffer: buffer,
                            frame: frame))
      }
    }

    /// Hands the captures the gpu is done with to the disk, and frees the buffers that were already written.
    func flush()
    {
      frame += 1
      retired.removeAll
      { old in
        guard frame - old.frame >= Self.captureDelay else { return false }
        gl.deleteBuffer(old.buffer)
        return true
      }
      writes.removeAll
      { write in
        // The file is renamed into place only once it is whole, so it streams in from the next frame on.
        if write.done
        {
          gl.unmapBuffer(write.buffer)
          gl.deleteBuffer(write.buffer)
          if exists(write.key) { writtenTiles += 1 }
          return true
        }

        guard !write.started, frame - write.frame >= Self.captureDelay else { return false }
        guard let pointer = gl.mapBuffer(write.buffer)
        else
        {
          gl.deleteBuffer(write.buffer)
          return true
        }

        write.started = true
        let bytes = Bytes(pointer: pointer)
        writing.enter()
        queue.async
        { [writing] in
          defer
          {
            write.finish()
            writing.leave()
          }

          let folder = write.url.deletingLastPathComponent()
          try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
          let temporary = write.url.appendingPathExtension("partial")
          let data = Data(bytesNoCopy: bytes.pointer,
                          count: Self.tileBytes,
                          deallocator: .none)
          guard (try? data.write(to: temporary)) != nil else { return }
          _ = rename(temporary.path, write.url.path)
          Self.prune(folder)
        }
        return false
      }
    }

    func release()
    {
      writing.wait()
      for write in writes
      {
        if write.started { gl.unmapBuffer(write.buffer) }
        gl.deleteBuffer(write.buffer)
      }
      writes = []
      pending = []
      for buffer in staged.map(\.buffer) + retired.map(\.buffer)
      {
        gl.deleteBuffer(buffer)
      }
      staged = []
      retired = []
      kernels.release()
    }

    /// Copies one tile of every glass atlas into a buffer laid out plane after plane, with the rows packed.
    private static let captureMSL = #"""
      #include <metal_stdlib>
      using namespace metal;
      struct U { int4 params; };

      kernel void compute_main(constant U& u [[buffer(0)]],
                               device uchar* out [[buffer(1)]],
                               texture2d<float> near [[texture(0)]],
                               texture2d<float> nearNormal [[texture(1)]],
                               texture2d<float> far [[texture(2)]],
                               texture2d<float> farNormal [[texture(3)]],
                               texture2d<float> behindNear [[texture(4)]],
                               texture2d<float> behindNearNormal [[texture(5)]],
                               texture2d<float> behindFar [[texture(6)]],
                               texture2d<float> behindFarNormal [[texture(7)]],
                               texture2d<float> transmit [[texture(8)]],
                               texture2d<float> transmitBehind [[texture(9)]],
                               uint2 gid [[thread_position_in_grid]])
      {
        const uint side = \#(Akari.RenderGraph.GlassAtlas.tile);
        if (gid.x >= side || gid.y >= side) return;
        const uint n = side * side;
        uint i = gid.y * side + gid.x;
        uint2 t = uint2(u.params.xy) + gid;

        ((device float4*)(out))[i] = near.read(t);
        ((device half4*)(out + n * 16))[i] = half4(nearNormal.read(t));
        ((device float*)(out + n * 24))[i] = far.read(t).x;
        ((device half4*)(out + n * 28))[i] = half4(farNormal.read(t));
        ((device float4*)(out + n * 36))[i] = behindNear.read(t);
        ((device half4*)(out + n * 52))[i] = half4(behindNearNormal.read(t));
        ((device float*)(out + n * 60))[i] = behindFar.read(t).x;
        ((device half4*)(out + n * 64))[i] = half4(behindFarNormal.read(t));
        ((device half4*)(out + n * 72))[i] = half4(transmit.read(t));
        ((device half4*)(out + n * 80))[i] = half4(transmitBehind.read(t));
      }
      """#

    /// Writes one tile of every glass atlas back from a buffer laid out like a capture.
    private static let restoreMSL = #"""
      #include <metal_stdlib>
      using namespace metal;
      struct U { int4 params; };

      kernel void compute_main(constant U& u [[buffer(0)]],
                               const device uchar* in [[buffer(1)]],
                               texture2d<float, access::write> near [[texture(0)]],
                               texture2d<float, access::write> nearNormal [[texture(1)]],
                               texture2d<float, access::write> far [[texture(2)]],
                               texture2d<float, access::write> farNormal [[texture(3)]],
                               texture2d<float, access::write> behindNear [[texture(4)]],
                               texture2d<float, access::write> behindNearNormal [[texture(5)]],
                               texture2d<float, access::write> behindFar [[texture(6)]],
                               texture2d<float, access::write> behindFarNormal [[texture(7)]],
                               texture2d<float, access::write> transmit [[texture(8)]],
                               texture2d<float, access::write> transmitBehind [[texture(9)]],
                               uint2 gid [[thread_position_in_grid]])
      {
        const uint side = \#(Akari.RenderGraph.GlassAtlas.tile);
        if (gid.x >= side || gid.y >= side) return;
        const uint n = side * side;
        uint i = gid.y * side + gid.x;
        uint2 t = uint2(u.params.xy) + gid;

        near.write(((const device float4*)(in))[i], t);
        nearNormal.write(float4(((const device half4*)(in + n * 16))[i]), t);
        far.write(float4(((const device float*)(in + n * 24))[i]), t);
        farNormal.write(float4(((const device half4*)(in + n * 28))[i]), t);
        behindNear.write(((const device float4*)(in + n * 36))[i], t);
        behindNearNormal.write(float4(((const device half4*)(in + n * 52))[i]), t);
        behindFar.write(float4(((const device float*)(in + n * 60))[i]), t);
        behindFarNormal.write(float4(((const device half4*)(in + n * 64))[i]), t);
        transmit.write(float4(((const device half4*)(in + n * 72))[i]), t);
        transmitBehind.write(float4(((const device half4*)(in + n * 80))[i]), t);
      }
      """#
  }
}

extension Akari.LabFXEngine
{
  /// Returns the key a glass light's tile is filed under, made from everything its maps are drawn from that holds
  /// across launches.
  func glassStoreKeys(_ frames: [GlassFrame],
                      scene: UInt64) -> [UInt64]
  {
    var content: [UInt64] = [
      GlassStore.version,
      scene,
      UInt64(Akari.RenderGraph.GlassAtlas.tile),
      UInt64(Self.transparencyIOR.bitPattern),
    ]
    let deformer = geometry.deformer
    for (index, bounds) in deformer.glassBounds.enumerated()
    {
      for lane in 0 ..< 3
      {
        content.append(UInt64(bounds.min[lane].bitPattern))
        content.append(UInt64(bounds.max[lane].bitPattern))
      }
      if index < deformer.glassTints.count
      {
        for lane in 0 ..< 4
        {
          content.append(UInt64(deformer.glassTints[index][lane].bitPattern))
        }
      }

      // An edit syncs the mesh again, so edited glass never reads maps drawn before the edit, while a reload counts as
      // the same glass.
      if index < deformer.glassRevisions.count { content.append(deformer.glassRevisions[index]) }
    }
    let shared = Akari.ShadowAtlas.stableKey(content)

    return frames.map
    { frame in
      var words: [UInt64] = [
        shared,
        UInt64(frame.tile),
      ]
      frame.matrix.withUnsafeFloats
      {
        for float in $0
        {
          words.append(UInt64(float.bitPattern))
        }
      }
      for lane in 0 ..< 4
      {
        words.append(UInt64(frame.light[lane].bitPattern))
      }
      return Akari.ShadowAtlas.stableKey(words)
    }
  }

  /// Returns a key for how the glass's own materials look, which other materials never change.
  private var glassLook: Int
  {
    let rows = materialAtlas.look(ofRows: geometry.deformer.glassRows)
    let texels = geometry.deformer.hasTexturedGlass ? materialAtlas.texelUploads : 0
    return Int(truncatingIfNeeded: Akari.ShadowAtlas.stableKey([
      rows,
      texels,
    ]))
  }

  /// Streams the glass maps off the disk whenever their files are ready instead of drawing them, and keeps the maps the
  /// atlases hold while what they are drawn from stays the same. `redraws` draws them again even when the atlases or a
  /// file hold them.
  func streamGlassMaps(_ frames: [GlassFrame],
                       drawsMaps: Bool,
                       redraws: Bool = false,
                       assembling: Bool) -> (draws: Bool, loaded: Bool)
  {
    let cache = Akari.ShadowAtlas.pageCache
    let scene = shadowAtlas.storeScene.key
    let store = glassStore
    store.flush()
    store.open(scene: scene)
    store.clear(requests: cache.clearRequests)

    let usable = scene != 0
      && water == nil
      && causticLightSample == nil
      && !frames.isEmpty
    guard usable
    else
    {
      store.forget()
      store.queue([])
      return (drawsMaps, false)
    }

    let keys = glassStoreKeys(frames, scene: scene)
    let tiles = Array(zip(keys, frames.map(\.tile)))
    let uploads = glassLook

    // The atlases already hold these maps, so a change elsewhere in the scene draws nothing.
    if transparency.glassMapsDrawn,
       !assembling,
       !redraws,
       keys == store.residentKeys,
       uploads == store.residentUploads
    {
      store.hold(keys, uploads: uploads)
      store.queue(store.settled ? tiles : [])
      return (false, false)
    }

    // Maps that a file already holds stream in instead of being drawn, whether the file was written during this run or
    // an earlier one.
    if drawsMaps,
       !assembling,
       !redraws,
       keys.allSatisfy({ store.exists($0) })
    {
      if store.load(tiles)
      {
        store.hold(keys, uploads: uploads)
        store.queue([])
        return (false, true)
      }
    }

    // These maps were drawn this frame, and they are written once the atlases have held them for a moment.
    if drawsMaps
    {
      store.hold(keys, uploads: uploads)
    }
    store.queue([])
    return (drawsMaps, false)
  }

  /// The store pass. It copies the tiles streamed this frame into the atlases, and copies the tiles picked this frame
  /// out of them.
  fileprivate func storeGlass()
  {
    glassStore.restore(transparency.glassTextures)
    glassStore.capture(transparency.glassTextures)
  }

  func attachGlassStore()
  {
    runtime.setPassCallback(.storeGlass,
                            callback: akariStoreGlass,
                            userdata: Unmanaged.passUnretained(self).toOpaque())
  }
}

private func akariStoreGlass(_ userdata: UnsafeMutableRawPointer?,
                             _: Int32,
                             _: Int32)
{
  userdata.map { Unmanaged<Akari.LabFXEngine>.fromOpaque($0).takeUnretainedValue() }?.storeGlass()
}
