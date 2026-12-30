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

#if canImport(Metal)
  import Metal
#endif
#if canImport(MetalFX)
  import MetalFX
#endif

public extension Akari.GPU
{
  /// What the GPU and machine running Akari can do. It is read once, so every feature takes the best path this device
  /// has.
  struct Capabilities: Sendable, CustomStringConvertible
  {
    /// The block compression that material textures upload with, best first.
    public enum TextureCompression: String, Sendable
    {
      /// Supported on Macs and on Apple9 GPUs onward, which means the A17 Pro and M1 and up.
      case bc7
      /// Supported on every Apple GPU, and the only block format that iPhones before the A17 Pro have.
      case astc
      /// Uncompressed RGBA8.
      case none
    }

    /// The GPU's name, with the emulated profile when one stands in for it.
    public var name: String
    public var textureCompression: TextureCompression
    /// Whether the MetalFX temporal and spatial scalers are available.
    public var temporalUpscaling: Bool
    /// Linear filtering of 32 bit float textures, which only Apple9 GPUs and Macs support.
    public var float32Filtering: Bool
    /// The machine's physical memory in bytes.
    public var memory: UInt64
    /// The most views that one draw amplifies to. The shadow maps render one page per view.
    public var maxAmplificationViews: Int

    /// How much of the machine's memory the scene may take.
    public var memoryBudget: UInt64
    {
      UInt64(Double(memory) * 0.65)
    }

    /// The number of 256 squared texel shadow pages that the virtual shadow maps keep in each of their two pools. At
    /// 2048 pages, each pool takes half a GB.
    public var shadowPages: Int
    {
      // iOS reports a little under the marketed size, so an 8 GB phone reads as about 7.5 GB.
      memory >= 7 << 30 ? 2048 : memory >= 5 << 30 ? 1024 : 512
    }

    /// The largest side that a material texture atlas grows to. At 8192, each of its RGBA8 layers takes a quarter GB.
    public var atlasSide: Int
    {
      memory >= 12 << 30 ? 16384 : memory >= 6 << 30 ? 8192 : 4096
    }

    /// The largest render scale that the scene buffers allocate at, since a 4 GB phone cannot hold dozens of them at
    /// its native size.
    public var renderScaleCeiling: Float
    {
      memory >= 5 << 30 ? .infinity : 0.67
    }

    #if os(macOS)
      /// How much the MetalFX temporal scaler holds on top of the scene. On an M5 it is too little to measure.
      public static let temporalUpscalingReserve: UInt64 = 256 << 20
      /// The memory pressure at which the temporal scaler steps aside, where 2 is a warning and 4 is critical. A Mac
      /// spends hours at a warning with a large scene open, and the scaler gives next to nothing back.
      public static let temporalUpscalingPressure: Int32 = 4
      /// Whether the temporal scaler steps aside for a slow frame, and only comes back while the scene leaves room for
      /// it. A Mac gains nothing from either, and a scene near the limit would lose it and its generated frames at random.
      public static let temporalUpscalingStepsAside = false
    #else
      /// How much the MetalFX temporal scaler holds on top of the scene, since it builds a Neural Engine model for each
      /// size.
      public static let temporalUpscalingReserve: UInt64 = 2 << 30
      /// The memory pressure at which the temporal scaler steps aside, where 2 is a warning and 4 is critical.
      public static let temporalUpscalingPressure: Int32 = 2
      /// Whether the temporal scaler steps aside for a slow frame, and only comes back while the scene leaves room for
      /// it.
      public static let temporalUpscalingStepsAside = true
    #endif

    /// Whether the temporal scaler can ever fit beside a scene on this machine. It never does on a 4 GB phone.
    public var temporalUpscalingFits: Bool
    {
      temporalUpscaling && memoryBudget > Self.temporalUpscalingReserve + (1 << 30)
    }

    public var description: String
    {
      "\(name), \(textureCompression.rawValue) textures, metalfx \(temporalUpscalingFits ? "on" : temporalUpscaling ? "out of memory" : "unsupported"), \(shadowPages) shadow pages, \(memory >> 30) gb"
    }

    public init(name: String,
                textureCompression: TextureCompression,
                temporalUpscaling: Bool,
                float32Filtering: Bool,
                memory: UInt64,
                maxAmplificationViews: Int)
    {
      self.name = name
      self.textureCompression = textureCompression
      self.temporalUpscaling = temporalUpscaling
      self.float32Filtering = float32Filtering
      self.memory = memory
      self.maxAmplificationViews = maxAmplificationViews
    }

    /// This device, or the profile that `AKARI_DEVICE` names so a Mac can run another device's paths.
    /// `AKARI_TEXTURE_COMPRESSION` picks the block format.
    public static let current: Capabilities =
    {
      let environment = ProcessInfo.processInfo.environment
      var capabilities = environment["AKARI_DEVICE"].flatMap { emulated[$0.lowercased()] } ?? detect()
      if let format = environment["AKARI_TEXTURE_COMPRESSION"].flatMap({ TextureCompression(rawValue: $0.lowercased()) })
      {
        capabilities.textureCompression = format
      }

      return capabilities
    }()

    /// The devices a Mac can stand in for, named by `AKARI_DEVICE`.
    public static let emulated: [String: Capabilities] = [
      "iphone13": Capabilities(name: "Apple A15 GPU (emulated)",
                               textureCompression: .astc,
                               temporalUpscaling: true,
                               float32Filtering: false,
                               memory: 4 << 30,
                               maxAmplificationViews: 2),
      // The gpu of a virtual Mac, which is what continuous integration renders on.
      "virtualmac": Capabilities(name: "Apple Paravirtual device (emulated)",
                                 textureCompression: .bc7,
                                 temporalUpscaling: false,
                                 float32Filtering: true,
                                 memory: 14 << 30,
                                 maxAmplificationViews: 2),
    ]

    private static func detect() -> Capabilities
    {
      let memory = ProcessInfo.processInfo.physicalMemory
      #if canImport(Metal)
        if let device = MTLCreateSystemDefaultDevice()
        {
          var upscaling = false
          #if canImport(MetalFX)
            upscaling = MTLFXTemporalScalerDescriptor.supportsDevice(device)
              && MTLFXSpatialScalerDescriptor.supportsDevice(device)
          #endif
          let views = [8, 4, 2].first { device.supportsVertexAmplificationCount($0) }

          // The family goes in the name, so the log of a machine nobody can reach still tells what its gpu can do.
          let family = (1 ... 12).last { MTLGPUFamily(rawValue: 1000 + $0).map(device.supportsFamily) ?? false } ?? 0
          let textures = device.readWriteTextureSupport.rawValue
          return Capabilities(name: "\(device.name) (family \(family), \(views ?? 1) views, tier \(textures) textures)",
                              textureCompression: device.supportsBCTextureCompression ? .bc7 : device.supportsFamily(.apple2) ? .astc : .none,
                              temporalUpscaling: upscaling,
                              float32Filtering: device.supports32BitFloatFiltering,
                              memory: memory,
                              maxAmplificationViews: views ?? 2)
        }
      #endif
      return Capabilities(name: "OpenGL",
                          textureCompression: .none,
                          temporalUpscaling: false,
                          float32Filtering: true,
                          memory: memory,
                          maxAmplificationViews: 2)
    }
  }
}
