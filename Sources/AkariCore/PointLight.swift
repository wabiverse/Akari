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

public extension Akari
{
  enum Lux
  {
    /// One Akari point light from the scene.
    public struct PointLight: Sendable
    {
      /// The world-space position.
      public var position: SIMD3<Float>
      /// The linear color of the light it emits.
      public var color: SIMD3<Float>
      /// The radiant intensity.
      public var intensity: Float
      /// The sphere radius in world units.
      public var radius: Float
      /// Scales its diffuse and specular lobes, which are UsdLux's `diffuse` and `specular`.
      public var diffuse: Float
      public var specular: Float
      /// A tube light's half length along its axis in world units, and its radius. It is zero for a sphere.
      public var halfAxis: SIMD3<Float>
      public var tubeRadius: Float
      /// A rect light's half extents in world units. The light emits away from their cross product. They are zero for
      /// other lights.
      public var halfWidth: SIMD3<Float> = .zero
      public var halfHeight: SIMD3<Float> = .zero
      /// A glowing mesh's outline in world units, which lights exactly like its whole surface. Its rect has the same
      /// area, for passes that shade rects.
      public var outline: [SIMD3<Float>] = []
      /// Whether the outline lights from both of its sides, as a double sided glowing mesh does.
      public var twoSided = false
      /// The most outline points that the lighting pass reads.
      public static let maxOutlinePoints = 32
      /// How far the light moved since the last frame, since its shadow maps may still be from where it was.
      public var moved: Float = 0
      /// This is false when its glow shouldn't show to the camera. The light still lights the scene.
      public var cameraVisible = true
      /// When this is false, the light itself is hidden from what is seen through glass. It still lights what lies
      /// behind the glass.
      public var refractionVisible = true
      /// When this is false, the light is left out of the light probes' bounce.
      public var probes = true
      /// The irradiance below which its shadow no longer shows.
      public var shadowFloor: Float = 1e-3

      /// The world direction that the light emits along.
      public var axis: SIMD3<Float> = SIMD3(0, 0, -1)

      /// The cone cutoff angle in radians.
      public var coneCutoff: Float = .pi

      /// The angle in radians where the soft cone edge starts.
      public var coneSmoothStart: Float = .pi

      /// The power of the axis cosine that scales the emission.
      public var focus: Float = 0

      /// The color that the emission fades toward off axis.
      public var focusTint: SIMD3<Float> = .zero

      /// The light casts shadows unless UsdLux turns them off.
      public var castsShadow = true

      /// The color that the shadowed light fades to.
      public var shadowColor: SIMD3<Float> = .zero

      /// The focus taken around the axis. UsdLux's reference renderer narrows each point of a lamp around its own
      /// normal, so a sphere's surface spreads its focus evenly in every direction, and only a point, tube or rect
      /// keeps it.
      public var axisFocus: Float
      {
        radius > 0
          && halfWidth == .zero
          && halfAxis == .zero ? 0 : focus
      }

      /// The light is shaped when a cone or focus limits its emission.
      public var shaped: Bool
      {
        coneCutoff < .pi || axisFocus > 0
      }

      public init(position: SIMD3<Float>,
                  color: SIMD3<Float>,
                  intensity: Float,
                  radius: Float,
                  diffuse: Float = 1,
                  specular: Float = 1,
                  halfAxis: SIMD3<Float> = .zero,
                  tubeRadius: Float = 0)
      {
        self.position = position
        self.color = color
        self.intensity = intensity
        self.radius = radius
        self.diffuse = diffuse
        self.specular = specular
        self.halfAxis = halfAxis
        self.tubeRadius = tubeRadius
      }

      /// The distance where the light's falloff drops below `shadowFloor`, which is the farthest its shadow can show.
      public var reach: Float
      {
        radius * (max(intensity, 0) * max(max(color.x, color.y), color.z) / max(shadowFloor, 1e-6)).squareRoot()
      }
    }
  }
}
