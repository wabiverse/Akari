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
import HdAkari
import HydraKit
import LabCamera
import LabCameraCxx

public extension Akari.GPU
{
  /// The Hgi that Hydra hands Akari. LabGL submits on its queue and uses it to wrap the final color texture into the
  /// color AOV.
  final class HydraContext
  {
    public let backend: Akari.GPU.Backend
    public let hgi: Pixar.HgiMetal

    public init(hgi: Pixar.HgiMetal,
                backend: Akari.GPU.Backend)
    {
      self.hgi = hgi
      self.backend = backend
    }

    /// Whether this context was made for `other`.
    public func wraps(_ other: Pixar.HgiMetal) -> Bool
    {
      #if canImport(HgiMetal)
        unsafeBitCast(hgi, to: UnsafeRawPointer.self) == unsafeBitCast(other, to: UnsafeRawPointer.self)
      #else
        // apple/SwiftUsd's HgiMetal is a wrapper, and each Hgi has its own queue, so the queue tells them apart.
        (hgi.GetQueue() as AnyObject) === (other.GetQueue() as AnyObject)
      #endif
    }
  }

  /// The AOV render buffers that Hydra wants Akari to fill.
  struct HydraTarget
  {
    public var color: Pixar.HdAkariRenderBuffer?
    public var depth: Pixar.HdAkariRenderBuffer?
    public var primId: Pixar.HdAkariRenderBuffer?
    public var instanceId: Pixar.HdAkariRenderBuffer?
    public var width: Int
    public var height: Int
  }
}

public extension Akari
{
  /// The view the frame is rendered from.
  struct Camera: Sendable
  {
    /// The world to view matrix.
    public var view: Matrix4
    /// The view to clip matrix.
    public var projection: Matrix4
    /// The stage's world scale, which is how many meters one world unit measures.
    public var metersPerUnit: Float

    public init(view: Matrix4,
                projection: Matrix4,
                metersPerUnit: Float = 1)
    {
      self.view = view
      self.projection = projection
      self.metersPerUnit = metersPerUnit
    }

    /// Whether view rays run parallel, meaning the projection has no perspective divide.
    public var isOrthographic: Bool
    {
      abs(projection[2, 3]) < 1e-6 && abs(projection[3, 3] - 1) < 1e-6
    }

    public var isPerspective: Bool
    {
      !isOrthographic
    }

    /// The physical camera that `view` and `projection` describe.
    public var lens: lc_camera
    {
      var camera = lc_camera.defaultCamera
      let columns = view.simd.columns
      camera.mount.setViewTransform(lc_m44f(lc_v4f(columns.0),
                                            lc_v4f(columns.1),
                                            lc_v4f(columns.2),
                                            lc_v4f(columns.3)))

      let a = projection[2, 2]
      let b = projection[3, 2]

      if isOrthographic
      {
        camera.projection = lc_projection_orthographic
        camera.ortho_height = lc_meters(2 / max(abs(projection[1, 1]), 1e-9))
        camera.optics.znear = (b + 1) / a
        camera.optics.zfar = (b - 1) / a
      }
      else
      {
        camera.optics.znear = abs(b / (a - 1))
        camera.optics.zfar = abs(b / (a + 1))
        camera.optics.focal_length = camera.sensor.focalLength(verticalFOV: lc_radians(2 * atan(1 / projection[1, 1])))

        // an off center projection is a shifted lens, in millimeters of the sensor it frames
        let height = camera.sensor.aperture.y.mm
        let halfAperture = SIMD2(height * Float(abs(projection[1, 1] / projection[0, 0])), height) * 0.5
        camera.sensor.shift.x = lc_millimeters(Float(projection[2, 0]) * halfAperture.x)
        camera.sensor.shift.y = lc_millimeters(Float(projection[2, 1]) * halfAperture.y)
      }

      return camera
    }

    /// Returns half the width and height that the view spans at a distance in front of the camera.
    public func halfSize(at distance: Float) -> SIMD2<Float>
    {
      let halfHeight = lens.pixelSize(at: distance, viewportHeight: 2)
      let aspect = abs(projection[1, 1] / projection[0, 0])
      return SIMD2(halfHeight * aspect, halfHeight)
    }

    /// Returns how wide one pixel is at a distance in front of the camera.
    public func pixelSize(at distance: Float,
                          viewportHeight: Int) -> Float
    {
      lens.pixelSize(at: distance, viewportHeight: Float(max(viewportHeight, 1)))
    }

    /// Returns the near and far clip distances, tightened to what `bounds` spans.
    public func clipRange(within bounds: (min: SIMD3<Float>, max: SIMD3<Float>)?) -> (near: Float, far: Float)
    {
      var camera = lens

      if let bounds
      {
        camera.setClippingPlanes(minNear: camera.optics.znear,
                                 maxFar: camera.optics.zfar,
                                 bound1: lc_v3f(bounds.min),
                                 bound2: lc_v3f(bounds.max))
      }

      return (camera.optics.znear, camera.optics.zfar)
    }

    /// Returns `meters` converted to world units.
    public func world(meters: Float) -> Float
    {
      meters / max(metersPerUnit, 1e-9)
    }
  }
}

public extension Akari.GPU
{
  /// Immutable per frame data for a pass.
  struct FrameContext: @unchecked Sendable
  {
    public let gpu: Akari.GPU.HydraContext
    public let labfx: Akari.LabFXEngine
    public let camera: Akari.Camera
    /// `camera` without the TAA sub pixel jitter, used for reprojection.
    public let unjitteredCamera: Akari.Camera
    public let target: Akari.GPU.HydraTarget
    public let settings: RenderSettings
    public let frameIndex: UInt64
    /// True when the camera moved since the last frame, so TAA doesn't ghost behind the change.
    public let cameraMoved: Bool
    /// True when rendering a still for output instead of for interaction.
    public let isFinalRender: Bool
    /// What the viewport outlines, if anything.
    public let selection: Akari.Selection?
    /// The opaque `HdAkariRenderParam`.
    public let renderParam: Pixar.HdAkariRenderParam
  }

  /// Mutable per frame state.
  struct FrameState
  {
    public var target: Akari.GPU.HydraTarget
    public var resources: [RenderTargetID: RenderTargetDesc] = [:]

    public init(target: Akari.GPU.HydraTarget)
    {
      self.target = target
    }

    public mutating func declare(_ id: Akari.GPU.RenderTargetID,
                                 _ desc: Akari.GPU.RenderTargetDesc)
    {
      resources[id] = desc
    }
  }

  /// Named transient targets that are passed between stages.
  enum RenderTargetID: String, Sendable
  {
    case gbufferAlbedo
    case gbufferNormal
    case gbufferMaterial
    case depth
    case sceneColorHDR
    case screenSpaceGI
    case volumeScatter
    case volumeIntegrated
    case reflections
    case history
    case bloomChain
  }

  struct RenderTargetDesc: Sendable
  {
    public var width: Int
    public var height: Int
    public var format: Akari.GPU.RenderTargetFormat
    public var scale: Float

    public init(width: Int,
                height: Int,
                format: Akari.GPU.RenderTargetFormat,
                scale: Float = 1)
    {
      self.width = width
      self.height = height
      self.format = format
      self.scale = scale
    }
  }

  enum RenderTargetFormat: Sendable
  {
    case rgba8
    case rgba16f
    case rgba32f
    case r16f
    case rg16f
    case depth32f
  }

  /// One node in the frame graph.
  protocol RenderPassNode: Sendable
  {
    var id: RenderPassID { get }
    func isEnabled(for settings: RenderSettings) -> Bool
    func execute(_ state: inout Akari.GPU.FrameState,
                 _ ctx: Akari.GPU.FrameContext)
  }
}

public extension Akari.GPU.RenderPassNode
{
  func isEnabled(for _: RenderSettings) -> Bool
  {
    true
  }
}
