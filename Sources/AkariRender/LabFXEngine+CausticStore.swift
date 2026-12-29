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
  /// Keeps each glass light's finished caustic tile on disk once a still scene settles, and streams it back through
  /// staging buffers instead of tracing it again. It uses the same capture and restore path as the glass maps.
  final class CausticStore
  {
    /// This is bumped whenever the caustics are traced or drawn differently, so that older files are never read.
    static let version: UInt64 = 11
    /// The most tile files a scene keeps. The ones used longest ago go first, so the tiles of lights and glass that
    /// have since moved or changed don't pile up.
    static let filesPerScene = 64
    /// The number of frames a tile must stay finished before it is written, so a tile that is traced again every frame
    /// never goes to disk.
    static let settleFrames = 2
    /// The number of frames a capture waits for the gpu to finish before its buffer is read.
    static let captureDelay = 3
    /// The most tiles captured in one frame.
    static let capturesPerFrame = 2

    static var texels: Int
    {
      Akari.RenderGraph.GlassAtlas.tile * Akari.RenderGraph.GlassAtlas.tile
    }

    /// The bytes each texel takes: the caustic as four floats, then its weighted distance from the light as one float.
    static let texelBytes = 20

    static var tileBytes: Int
    {
      texels * texelBytes
    }

    fileprivate enum Kernel: Akari.ComputeKernelName
    {
      case capture
      case restore

      static let label = "caustic-store"
      var glsl: String
      {
        ""
      }

      var msl: String
      {
        switch self
        {
          case .capture: CausticStore.captureMSL
          case .restore: CausticStore.restoreMSL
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

    private struct Bytes: @unchecked Sendable
    {
      let pointer: UnsafeMutableRawPointer
    }

    private var kernels = Akari.ComputeKernels<Kernel>()
    private var failed = false
    private var frame = 0
    private var writes: [Write] = []
    private let writing = DispatchGroup()
    private let queue = DispatchQueue(label: "foundation.wabi.akari.caustic-store",
                                      qos: .utility)

    /// The static scene whose folder the files are written to.
    private(set) var sceneKey: UInt64 = 0
    /// The keys whose files are complete on disk. A write is only added once its file has been renamed into place.
    private var ready: Set<UInt64> = []
    /// The keys captured once during this run, so a write that failed is not retried every frame.
    private var attempted: Set<UInt64> = []
    /// The keys whose files streamed in, but whose tiles were traced again over newer shadow pages. Their files are
    /// written over once the new tiles settle.
    private var stale: Set<UInt64> = []
    private var clears = 0
    /// The tiles that this frame's store pass copies out of the atlas.
    private(set) var pending: [(key: UInt64, tile: Int)] = []
    /// The tiles streamed into buffers this frame. The store pass copies them into the atlas before any sample adds to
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
          Akari.Log.error("glass", "caustic store kernel failed to compile, glass caustics are traced every time")
          failed = true
          return false
        }
      }

      return true
    }

    /// Every tile file starts with this, and the files of this version start with `versionPrefix`.
    private static let filePrefix = "caustic-"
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

    /// Removes the scene's tile files that an older version wrote, and the ones used longest ago past `filesPerScene`.
    private static func prune(_ folder: URL)
    {
      Akari.CacheFolder.prune(folder,
                              prefix: filePrefix,
                              current: versionPrefix,
                              count: filesPerScene)
    }

    /// Starts over for a different static scene, and trims what its folder holds off the render thread.
    func open(scene: UInt64)
    {
      guard scene != sceneKey else { return }
      sceneKey = scene
      ready = []
      attempted = []
      stale = []
      guard scene != 0 else { return }
      let folder = Akari.ShadowAtlas.storeFolder(for: scene)
      queue.async { Self.prune(folder) }
    }

    /// Clearing the cache in the preferences removes the open scene's caustic files as well.
    func clear(requests: Int)
    {
      guard requests != clears else { return }
      clears = requests
      ready = []
      attempted = []
      stale = []
      guard sceneKey != 0 else { return }
      let folder = Akari.ShadowAtlas.storeFolder(for: sceneKey)
      for url in (try? FileManager.default.contentsOfDirectory(at: folder,
                                                               includingPropertiesForKeys: nil)) ?? []
        where url.lastPathComponent.hasPrefix(Self.filePrefix)
      {
        try? FileManager.default.removeItem(at: url)
      }
    }

    /// Returns whether a key's file is complete on disk, whether it was written during this run or an earlier one.
    func exists(_ key: UInt64) -> Bool
    {
      guard sceneKey != 0 else { return false }
      if ready.contains(key) { return true }
      guard FileManager.default.fileExists(atPath: Self.url(key, scene: sceneKey).path) else { return false }
      ready.insert(key)
      return true
    }

    /// Streams each tile's file into its own staging buffer. The store pass copies them into the atlas once the gpu has
    /// them.
    func load(_ tiles: [(key: UInt64, tile: Int)]) -> Bool
    {
      guard !tiles.isEmpty, prepare() else { return false }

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

    /// Copies the tiles streamed in this frame into the caustic atlas. The store pass runs this before any sample adds
    /// to them.
    func restore(_ caustic: (color: GLuint, depth: GLuint))
    {
      defer { staged = [] }
      guard !staged.isEmpty else { return }
      guard caustic.color != 0, caustic.depth != 0, prepare()
      else
      {
        staged.forEach { gl.deleteBuffer($0.buffer) }
        return
      }

      let kernel = kernels[.restore]
      for (tile, buffer) in staged
      {
        let origin = Akari.RenderGraph.GlassAtlas.origin(tile)
        kernel.set(.params, SIMD4<Int32>(Int32(origin.x),
                                         Int32(origin.y),
                                         0,
                                         0))
        kernel.bind(buffer)
        kernel.image(caustic.color,
                     at: 0,
                     format: GL_RGBA32F)
        kernel.image(caustic.depth,
                     at: 1,
                     format: GLenum(GL_R32F))
        let groups = Akari.RenderGraph.GlassAtlas.tile / 16
        kernel.dispatch(groups, groups)
        retired.append((buffer, frame))
      }
    }

    /// Marks a tile that streamed in from its file as traced again. Its file was traced over shadow pages that have
    /// changed since, so the new tile replaces it once it settles.
    func replace(_ key: UInt64)
    {
      guard key != 0 else { return }
      stale.insert(key)
      attempted.remove(key)
    }

    /// Picks the finished tiles that this frame's store pass copies out, which are the ones with no file yet or a stale
    /// one.
    func queue(_ tiles: [(key: UInt64, tile: Int)])
    {
      pending = []
      let busy = Set(writes.map(\.key))
      for (key, tile) in tiles where key != 0
        && !attempted.contains(key)
        && !busy.contains(key)
        && (stale.contains(key) || !exists(key))
      {
        attempted.insert(key)
        stale.remove(key)
        pending.append((key, tile))
        if pending.count == Self.capturesPerFrame { break }
      }
    }

    /// Copies the pending tiles into buffers. The store pass runs this while the atlas still holds them finished.
    func capture(_ caustic: (color: GLuint, depth: GLuint))
    {
      defer { pending = [] }
      guard !pending.isEmpty, sceneKey != 0, caustic.color != 0, caustic.depth != 0, prepare() else { return }

      let kernel = kernels[.capture]
      for (key, tile) in pending
      {
        let buffer = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_WRITE | LGL_BUFFER_MAP_READ,
                                     sizeBytes: GLsizei(Self.tileBytes))
        guard buffer != 0 else { return }

        let origin = Akari.RenderGraph.GlassAtlas.origin(tile)
        kernel.set(.params, SIMD4<Int32>(Int32(origin.x),
                                         Int32(origin.y),
                                         0,
                                         0))
        kernel.bind(buffer)
        kernel.sample(caustic.color, at: 0)
        kernel.sample(caustic.depth, at: 1)
        let groups = Akari.RenderGraph.GlassAtlas.tile / 16
        kernel.dispatch(groups, groups)

        writes.append(Write(key: key,
                            url: Self.url(key, scene: sceneKey),
                            buffer: buffer,
                            frame: frame))
      }
    }

    /// Hands the captures the gpu has finished to the disk, and frees the buffers that were already written.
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
        // The file is only renamed into place once it is complete, so it streams in from the next frame on.
        if write.done
        {
          gl.unmapBuffer(write.buffer)
          gl.deleteBuffer(write.buffer)

          // The write may have replaced a stale file or removed it, so the disk is asked again.
          ready.remove(write.key)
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

          // A tile that holds no light at all is never kept, and a stale file it would have replaced is removed. Its
          // rays most likely landed on shadow pages that were not drawn yet, and a file would bring that empty tile
          // back every time it streams in. A tile that truly holds nothing is cheap to trace again.
          let colors = bytes.pointer.assumingMemoryBound(to: UInt32.self)
          let lit = (0 ..< Self.texels).contains
          { texel in
            (0 ..< 3).contains { colors[texel * 4 + $0] & 0x7FFF_FFFF != 0 }
          }
          guard lit
          else
          {
            try? FileManager.default.removeItem(at: write.url)
            return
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

    /// Copies one tile of the caustic atlas into a buffer, with the caustic's four floats first and then its distances,
    /// in tightly packed rows.
    private static let captureMSL = #"""
      #include <metal_stdlib>
      using namespace metal;
      struct U { int4 params; };

      kernel void compute_main(constant U& u [[buffer(0)]],
                               device uchar* out [[buffer(1)]],
                               texture2d<float> caustic [[texture(0)]],
                               texture2d<float> depth [[texture(1)]],
                               uint2 gid [[thread_position_in_grid]])
      {
        const uint side = \#(Akari.RenderGraph.GlassAtlas.tile);
        if (gid.x >= side || gid.y >= side) return;
        const uint n = side * side;
        uint i = gid.y * side + gid.x;
        uint2 t = uint2(u.params.xy) + gid;

        ((device float4*)(out))[i] = caustic.read(t);
        ((device float*)(out + n * 16))[i] = depth.read(t).x;
      }
      """#

    /// Writes one tile of the caustic atlas back from a buffer laid out the same way as a capture.
    private static let restoreMSL = #"""
      #include <metal_stdlib>
      using namespace metal;
      struct U { int4 params; };

      kernel void compute_main(constant U& u [[buffer(0)]],
                               const device uchar* in [[buffer(1)]],
                               texture2d<float, access::write> caustic [[texture(0)]],
                               texture2d<float, access::write> depth [[texture(1)]],
                               uint2 gid [[thread_position_in_grid]])
      {
        const uint side = \#(Akari.RenderGraph.GlassAtlas.tile);
        if (gid.x >= side || gid.y >= side) return;
        const uint n = side * side;
        uint i = gid.y * side + gid.x;
        uint2 t = uint2(u.params.xy) + gid;

        caustic.write(((const device float4*)(in))[i], t);
        depth.write(float4(((const device float*)(in + n * 16))[i]), t);
      }
      """#
  }
}
