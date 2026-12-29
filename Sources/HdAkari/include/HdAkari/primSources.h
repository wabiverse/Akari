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

#ifndef HDAKARI_PRIM_SOURCES_H
#define HDAKARI_PRIM_SOURCES_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Sdf/path.h>
# include <Sdf/types.h>
#else
# include <pxr/pxr.h>
# include <pxr/usd/sdf/path.h>
# include <pxr/usd/sdf/types.h>
#endif

#include "HdAkari/api.h"

#include <cstddef>
#include <cstdint>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

class HdAkariScene;
class HdRenderIndex;

/// One copy of an instanced mesh, by its place among the mesh's instances.
struct HdAkariInstanceSlot
{
  int32_t primId = -1;
  int32_t slot = 0;
};

/// Which of the drawn meshes some prims of the stage cover.
struct HdAkariPrimLabels
{
  /// For each prim id, the place of its prim in the list that was asked about, counted from one, or zero for none.
  std::vector<int32_t> labels;

  /// The covered copies of each labeled mesh that is only covered in part.
  std::vector<HdAkariInstanceSlot> slots;

  /// How many of the prims cover anything that is drawn.
  size_t found = 0;
};

/// Tells the scene which render index its meshes come from.
void HdAkariReadSourcesFrom(HdAkariScene *scene, HdRenderIndex const *index);

/// Finds the drawn meshes that are at or under each of these prims, telling the instances of a mesh apart. It reads
/// where the meshes come from again when `refresh` is on or when the scene's prim ids changed.
HDAKARI_API HdAkariPrimLabels HdAkariLabelPrims(HdAkariScene *scene, SdfPathVector const &paths, bool refresh);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_PRIM_SOURCES_H
