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
import LabGL

extension Akari
{
  /// The uniforms that the compute and depth kernels declare. `index` picks one member of a numbered family.
  enum ComputeUniform: String, CaseIterable
  {
    case active = "u_active"
    case alphaTest = "u_alphaTest"
    case boxCount = "u_boxCount"
    case budget = "u_budget"
    case cameraWorld = "u_cameraWorld"
    case casterCount = "u_casterCount"
    case count
    case d
    case dgrid
    case directionalRefOffset = "u_directionalRefOffset"
    case dirty = "u_dirty"
    case dst = "u_dst"
    case eyeToFitEye = "u_eyeToFitEye"
    case eyeToLightRotation = "u_eyeToLightRotation"
    case glassLight = "u_glassLight"
    case glassMatrix = "u_glassMatrix"
    case glassShapeX = "u_glassShapeX"
    case glassShapeY = "u_glassShapeY"
    case glassInverse = "u_glassInverse"
    case glassLightSample = "u_glassLightSample"
    case glassWater = "u_glassWater"
    case glassWaterBounds = "u_glassWaterBounds"
    case glassWaterWaves = "u_glassWaterWaves"
    case waterOcean = "u_waterOcean"
    case glassWaterTurn = "u_glassWaterTurn"
    case glassAxisFocus = "u_glassAxisFocus"
    case glassTintCutoff = "u_glassTintCutoff"
    case glassEdge = "u_glassEdge"
    case glassSlots = "u_glassSlots"
    case glassSun = "u_glassSun"
    case grid
    case gridMax = "u_gridMax"
    case gridMin = "u_gridMin"
    case gridSize = "u_gridSize"
    case invProj = "u_invProj"
    case ior = "u_ior"
    case paneThickness = "u_paneThickness"
    case invView = "u_invView"
    case l
    case layer
    case lightAxis = "u_lightAxis"
    case lightColor = "u_lightColor"
    case lightCount = "u_lightCount"
    case lightHeight = "u_lightHeight"
    case lightLodBias = "u_lightLodBias"
    case lightMapped = "u_lightMapped"
    case lightPos = "u_lightPos"
    case lightPosRadius = "u_lightPosRadius"
    case lightTint = "u_lightTint"
    case lightWidth = "u_lightWidth"
    case lightX = "u_lightX"
    case lightY = "u_lightY"
    case lightZ = "u_lightZ"
    case lodRange = "u_lodRange"
    case march = "u_march"
    case maxViewPerTilemap = "u_max_view_per_tilemap"
    case mode = "u_mode"
    case noise
    case origin
    case pages = "u_pages"
    case params = "u_params"
    case proj = "u_proj"
    case resident = "u_resident"
    case screen = "u_screen"
    case sim
    case sky = "u_sky"
    case slotCount = "u_slotCount"
    case src = "u_src"
    case step
    case strength = "u_strength"
    case sun = "u_sun"
    case sunColor = "u_sunColor"
    case sunMap = "u_sunMap"
    case skyTint = "u_skyTint"
    case sunLevels = "u_sunLevels"
    case sunMatrix = "u_sunMatrix"
    case tile = "u_tile"
    case value = "u_value"
    case view = "u_view"
    case vgrid
    case viewBase = "u_viewBase"
    case viewProj = "u_viewProj"
    case volume = "u_volume"
    case weight = "u_weight"
    case wind

    func name(_ index: Int? = nil) -> String
    {
      index.map { rawValue + String($0) } ?? rawValue
    }
  }
}

extension gl
{
  static func setShaderUniform(_ shader: GLuint,
                               _ uniform: Akari.ComputeUniform,
                               _ value: some UniformValue)
  {
    withUnsafeBytes(of: value)
    {
      setShaderUniform(shader,
                       name: uniform.name(),
                       type: type(of: value).glType,
                       data: $0.baseAddress)
    }
  }
}
