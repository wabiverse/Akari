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
#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Tf/notice.h>
# include <Tf/stringUtils.h>
# include <Tf/weakBase.h>
# include <Usd/notice.h>
# include <Usd/prim.h>
# include <UsdShade/material.h>
# include <UsdShade/nodeGraph.h>
# include <UsdShade/shader.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/tf/notice.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/base/tf/weakBase.h>
# include <pxr/usd/usd/notice.h>
# include <pxr/usd/usd/prim.h>
# include <pxr/usd/usdShade/material.h>
# include <pxr/usd/usdShade/nodeGraph.h>
# include <pxr/usd/usdShade/shader.h>
#endif

#include "HdAkari/shadingEdits.h"

#include <mutex>
#include <string>
#include <unordered_map>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

/// Hears every stage's changes and counts the ones to shading.
class ShadingEdits : public TfWeakBase
{
public:
  static ShadingEdits &Shared()
  {
    static ShadingEdits *shared = new ShadingEdits;
    return *shared;
  }

  uint64_t Count(UsdStage const *stage)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return _counts[stage];
  }

private:
  ShadingEdits()
  {
    TfNotice::Register(TfCreateWeakPtr(this), &ShadingEdits::_Changed);
  }

  void _Changed(UsdNotice::ObjectsChanged const &notice)
  {
    UsdStageWeakPtr const stage = notice.GetStage();
    if (!stage || !_IsCounted(get_pointer(stage)) || !_TouchesShading(stage, notice)) return;

    std::lock_guard<std::mutex> lock(_mutex);
    ++_counts[get_pointer(stage)];
  }

  /// Stages that nobody asked about cost nothing more than this.
  bool _IsCounted(UsdStage const *stage)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return _counts.count(stage) > 0;
  }

  static bool _TouchesShading(UsdStageWeakPtr const &stage, UsdNotice::ObjectsChanged const &notice)
  {
    for (SdfPath const &path : notice.GetResyncedPaths()) {
      if (path.IsPropertyPath() ? _IsShadingProperty(stage, path) : _IsShadingPrim(stage, path)) return true;
    }
    for (SdfPath const &path : notice.GetChangedInfoOnlyPaths()) {
      if (path.IsPropertyPath() && _IsShadingProperty(stage, path)) return true;
    }
    return false;
  }

  /// The name rules out points and transforms, which change every frame of a drag, before any prim is looked up.
  static bool _IsShadingProperty(UsdStageWeakPtr const &stage, SdfPath const &path)
  {
    std::string const &name = path.GetName();
    if (TfStringStartsWith(name, "material:binding")) return true;

    return (TfStringStartsWith(name, "inputs:") || TfStringStartsWith(name, "outputs:"))
        && _IsShadingPrim(stage, path.GetPrimPath());
  }

  /// A prim that is gone could have been a shader, so it counts as one.
  static bool _IsShadingPrim(UsdStageWeakPtr const &stage, SdfPath const &path)
  {
    UsdPrim const prim = stage->GetPrimAtPath(path);
    return !prim || prim.IsPseudoRoot() || prim.IsA<UsdShadeShader>() || prim.IsA<UsdShadeNodeGraph>();
  }

  std::mutex _mutex;
  std::unordered_map<UsdStage const *, uint64_t> _counts;
};

} // namespace

uint64_t HdAkariShadingEdits(UsdStage *stage)
{
  return stage ? ShadingEdits::Shared().Count(stage) : 0;
}

PXR_NAMESPACE_CLOSE_SCOPE
