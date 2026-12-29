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

/// The lighting, shading and post features that Akari can turn on per frame.
public struct RenderFeatures: OptionSet, Sendable
{
  public let rawValue: Int
  public init(rawValue: Int)
  {
    self.rawValue = rawValue
  }

  /// Image based lighting from an environment map, with prefiltered specular, irradiance and the BRDF table.
  public static let imageBasedLighting = RenderFeatures(rawValue: 1 << 0)
  /// Baked or streamed light probes and irradiance volumes for indirect diffuse.
  public static let lightProbes = RenderFeatures(rawValue: 1 << 1)
  /// Shadow maps for punctual and area lights, and cascades for the sun.
  public static let shadowMaps = RenderFeatures(rawValue: 1 << 2)
  /// Screen space reflections.
  public static let screenSpaceReflections = RenderFeatures(rawValue: 1 << 5)
  /// Screen space global illumination through a horizon scan.
  public static let screenSpaceGI = RenderFeatures(rawValue: 1 << 6)
  /// Temporal anti aliasing and reprojection, which also steadies the screen space effects.
  public static let temporalAA = RenderFeatures(rawValue: 1 << 7)
  /// Bloom.
  public static let bloom = RenderFeatures(rawValue: 1 << 8)
  /// Depth of field.
  public static let depthOfField = RenderFeatures(rawValue: 1 << 9)
  /// Participating media through froxel volumetrics.
  public static let volumetrics = RenderFeatures(rawValue: 1 << 10)
  /// Ray tracing, which is the switch over the traced screen space reflections and GI. When it is off, they fall back
  /// to the light probes.
  public static let hardwareRayTracing = RenderFeatures(rawValue: 1 << 11)
  /// Moves the scene's render resolution with whatever the GPU hardware can support.
  public static let dynamicResolution = RenderFeatures(rawValue: 1 << 13)
  /// Motion blur over the camera's shutter open and close.
  public static let motionBlur = RenderFeatures(rawValue: 1 << 14)

  /// The whole realtime stack, with bloom only when the camera or the user asks for it.
  public static let fullFidelity: RenderFeatures = [
    .imageBasedLighting,
    .lightProbes,
    .shadowMaps,
    .hardwareRayTracing,
    .screenSpaceReflections,
    .screenSpaceGI,
    .temporalAA,
    .depthOfField,
    .dynamicResolution,
    .motionBlur,
  ]

  /// A leaner set tuned for high fps in an interactive viewport.
  public static let game60fps: RenderFeatures = [
    .imageBasedLighting,
    .shadowMaps,
    .hardwareRayTracing,
    .screenSpaceReflections,
    .temporalAA,
    .dynamicResolution,
  ]

  /// Whether reflections are traced, which needs ray tracing on with screen space reflections under it.
  public var tracesReflections: Bool
  {
    contains(.hardwareRayTracing) && contains(.screenSpaceReflections)
  }

  /// Whether indirect light is traced, which needs ray tracing on with screen space GI under it.
  public var tracesGI: Bool
  {
    contains(.hardwareRayTracing) && contains(.screenSpaceGI)
  }
}
