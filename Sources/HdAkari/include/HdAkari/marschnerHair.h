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

#ifndef HDAKARI_MARSCHNER_HAIR_H
#define HDAKARI_MARSCHNER_HAIR_H

#include "HdAkari/pxrSurface.h"

PXR_NAMESPACE_OPEN_SCOPE

/// The `PxrMarschnerHair` inputs that shape its look, at their default values.
struct HdAkariMarschnerHair
{
  float diffuseGain = 0.0f;
  GfVec3f diffuseColor = GfVec3f(0.18f);

  float specularGainR = 1.0f;
  float specularGainTRT = 1.0f;
  float specularGainTT = 1.0f;
  float specularGainGLINTS = 1.0f;
  GfVec3f specularColorR = GfVec3f(1.0f);
  GfVec3f specularColorTRT = GfVec3f(0.4f);
  GfVec3f specularColorTT = GfVec3f(0.4f);
  float specularConeAngleR = 8.0f;
  float specularConeAngleTRT = 8.0f;
  float specularConeAngleTT = 8.0f;
  float specularOffset = -3.0f;
  float specularIor = 1.55f;
  float specularGlintWidth = 10.0f;

  float glowGain = 0.0f;
  GfVec3f glowColor = GfVec3f(0.0f);
  float presence = 1.0f;
};

/// Sets the input named `name` from `value`. Returns false when it isn't an input that shapes the look.
HDAKARI_API bool HdAkariSetMarschnerHairInput(HdAkariMarschnerHair &hair, TfToken const &name, VtValue const &value);

/// Whether the shading reads the input named `name`.
HDAKARI_API bool HdAkariMarschnerHairShades(TfToken const &name);

/// Returns the lobes the shading draws for `hair`. A color map tints the light inside of a hair when `isMapped` is on.
HDAKARI_API HdAkariLobes HdAkariHairLobes(HdAkariMarschnerHair const &hair, bool isMapped);

PXR_NAMESPACE_CLOSE_SCOPE

#endif  // HDAKARI_MARSCHNER_HAIR_H
