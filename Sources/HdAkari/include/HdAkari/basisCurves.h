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
#ifndef HDAKARI_BASIS_CURVES_H
#define HDAKARI_BASIS_CURVES_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Hd/basisCurves.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/basisCurves.h>
#endif

#include "HdAkari/api.h"
#include "HdAkari/sceneData.h"

#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

class HdAkariScene;

/// A `UsdGeomBasisCurves` drawn as tubes of its `widths` along the evaluated curves, or as strands that face the camera
/// when its material is hair.
class HdAkariBasisCurves final : public HdBasisCurves
{
public:
  HDAKARI_API
  explicit HdAkariBasisCurves(SdfPath const &id);

  ~HdAkariBasisCurves() override;

  HDAKARI_API
  HdDirtyBits GetInitialDirtyBitsMask() const override;

  HDAKARI_API
  void Sync(HdSceneDelegate *delegate,
            HdRenderParam   *renderParam,
            HdDirtyBits     *dirtyBits,
            TfToken const   &reprToken) override;

  HDAKARI_API
  void Finalize(HdRenderParam *renderParam) override;

protected:
  HDAKARI_API
  void _InitRepr(TfToken const &reprToken, HdDirtyBits *dirtyBits) override;

  HDAKARI_API
  HdDirtyBits _PropagateDirtyBits(HdDirtyBits bits) const override;

private:
  /// Syncs the curves as hair. Returns false when they aren't.
  bool _SyncHair(HdSceneDelegate *sceneDelegate, HdRenderParam *renderParam, HdDirtyBits bits);

  /// Moves hair whose joints are all that changed. Returns false when it has to be laid out again.
  bool _PoseHair(HdSceneDelegate *sceneDelegate, HdAkariScene *scene, HdDirtyBits bits);

  uint64_t _dataGeneration = 0;

  /// The generation that the strands were last laid out in, or zero when they never were.
  uint64_t _hairLayout = 0;

  /// The influences that the curves came with then, and what they were laid out as.
  VtVec2fArray _hairInfluences;
  VtVec2fArray _laidOutInfluences;

  /// The tessellated tubes, which are reused while only a display property changes.
  bool _geometryBuilt = false;
  VtVec3fArray _tubePoints;
  VtVec3iArray _tubeTriangles;

  /// The inputs that the last topology revision was built from.
  VtVec3iArray _topologyTriangles;
  VtVec2fArray _topologyUvs;
  uint64_t _topologyRevision = 0;

  /// The skin that bends the hair, with the points and joint bounds it was laid out from.
  SdfPath _skinComputation;
  VtVec3fArray _skinRestPoints;
  std::vector<float> _skinJointBounds;
  uint64_t _skinRevision = 0;
};

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_BASIS_CURVES_H
