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
#ifndef HDAKARI_SKINNING_H
#define HDAKARI_SKINNING_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Gf/matrix4f.h>
# include <Gf/vec3f.h>
# include <Sdf/path.h>
# include <Vt/types.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/gf/matrix4f.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/usd/sdf/path.h>
# include <pxr/base/vt/types.h>
#endif

#include "HdAkari/sceneData.h"

#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

class HdSceneDelegate;

/// Returns the linear skinning computation behind a prim's points, or an empty path when they aren't skinned.
SdfPath HdAkariSkinComputation(HdSceneDelegate *sceneDelegate, SdfPath const &id);

/// How many joints a skinning computation takes.
size_t HdAkariSkinJointCount(HdSceneDelegate *sceneDelegate, SdfPath const &comp);

/// The points a skinning computation bends, before the prim's bind transform, and that transform.
VtVec3fArray HdAkariSkinRestPoints(HdSceneDelegate *sceneDelegate, SdfPath const &comp);
VtVec3fArray HdAkariSkinRestNormals(HdSceneDelegate *sceneDelegate, SdfPath const &comp);
GfMatrix4f HdAkariSkinBind(HdSceneDelegate *sceneDelegate, SdfPath const &comp);

/// Reads the bind space rest points, the influences of each point and the rest bounds of each joint.
bool HdAkariReadSkinRest(HdSceneDelegate *sceneDelegate, SdfPath const &comp, size_t jointCount,
                         HdAkariMeshData &data, std::vector<float> &jointBounds);

/// Reads the matrix of each joint for this frame, along with the bounds they move the points to.
bool HdAkariReadSkinXforms(HdSceneDelegate *sceneDelegate, SdfPath const &id, SdfPath const &comp,
                           std::vector<float> const &jointBounds, VtMatrix4fArray &out, GfVec3f &lo, GfVec3f &hi);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_SKINNING_H
