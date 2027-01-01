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

#ifndef HDAKARI_HIERARCHY_H
#define HDAKARI_HIERARCHY_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Usd/stage.h>
#else
# include <pxr/pxr.h>
# include <pxr/usd/usd/stage.h>
#endif

#include "HdAkari/api.h"

#include <string>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

/// Moves a prim in the edit target layer and repoints what targets it. Returns the new path, or an empty string on
/// failure.
HDAKARI_API std::string HdAkariMovePrim(UsdStage *stage, std::string const &path, std::string const &destination);

/// Returns the references that a file has on its prims, as it is on disk. Each is three strings: the prim that has the
/// reference, the asset it names and the prim in that asset, which is empty for the default one.
HDAKARI_API std::vector<std::string> HdAkariReferences(std::string const &file);

/// Returns the references that a file has on its prims, as it is on disk. Each is three strings: the prim that has the
/// reference, the asset it names and the prim in that asset, which is empty for the default one.
HDAKARI_API std::vector<std::string> HdAkariReferences(std::string const &file);

/// Adds a variant, and its set when the set is new, and selects it when asked.
HDAKARI_API bool HdAkariAddVariant(UsdStage *stage, std::string const &path, std::string const &set,
                                   std::string const &variant, bool select);

/// Selects a variant in one of a prim's sets.
HDAKARI_API bool HdAkariSelectVariant(UsdStage *stage, std::string const &path, std::string const &set,
                                      std::string const &variant);

/// Returns a prim's variant sets, each as its name, selection and variants separated by tabs.
HDAKARI_API std::vector<std::string> HdAkariVariantSets(UsdStage *stage, std::string const &path);

/// Returns a prim's variant selection path.
HDAKARI_API std::string HdAkariVariantSelectionPath(std::string const &path, std::string const &set,
                                                    std::string const &variant);

/// Sets the root layer's up axis, default prim and documentation, leaving the ones passed empty alone.
HDAKARI_API bool HdAkariSetStageMetadata(UsdStage *stage, std::string const &upAxis, std::string const &defaultPrim,
                                         std::string const &documentation);

/// Sets the root layer's meters per unit and kilograms per unit, leaving the ones passed as 0 or less alone. Returns
/// whether every value given was set.
HDAKARI_API bool HdAkariSetStageUnits(UsdStage *stage, double metersPerUnit, double kilogramsPerUnit);

/// Returns how many kilograms one unit of mass on the stage is, which is 1 when the stage doesn't say.
HDAKARI_API double HdAkariStageKilogramsPerUnit(UsdStage *stage);

/// Returns every prim path that a material binding or a material's own arcs name on the stage, along with each of
/// their parents, so a material is in use when its path is listed. Composed bindings count on every prim, including
/// inactive prims, the prims inside instances and collection bindings. The stage's own layers count too, in every
/// variant whether it is selected or not.
HDAKARI_API std::vector<std::string> HdAkariMaterialsInUse(UsdStage *stage);

/// Returns every prim path that something on the stage points at: the targets of every relationship, such as a
/// constraint, a camera's aim, a collection or a skeleton binding, and the prims that internal inherits, specializes
/// and references name. Composed relationships count on every prim, including inactive prims and the prims inside
/// instances, and the stage's own layers count too, in every variant whether it is selected or not.
HDAKARI_API std::vector<std::string> HdAkariTargetedPrims(UsdStage *stage);

/// Returns what each of a prim's attributes does, as the attribute's name and its schema's description separated by
/// a tab. A shader's inputs use the help text of the shader node when the attribute has no description of its own.
HDAKARI_API std::vector<std::string> HdAkariPropertyDocs(UsdStage *stage, std::string const &path);

/// Sets an attribute back to its schema's fallback value, or a shader input to its node's default, on the given frame
/// when the attribute is animated. When neither defines one, it takes the edit target's value away only if a weaker
/// layer holds a value to show again. The attribute is never removed. Returns false when there is nothing to go back to.
HDAKARI_API bool HdAkariResetToDefault(UsdStage *stage, std::string const &path, std::string const &name, double time);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_HIERARCHY_H
