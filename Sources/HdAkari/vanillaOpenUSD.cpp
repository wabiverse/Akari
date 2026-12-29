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

// swift-usd adds these functions to OpenUSD for Swift to call, and no other OpenUSD has them. The plugin never calls
// one, and a weak reference lets it load into an OpenUSD without them.
#if AKARI_VANILLA_OPENUSD && __APPLE__ && __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>

# include <vector>

// The compiler mangles these into whatever namespace pxrns.h names, and a custom OpenUSD keeps the released one. A
// member mangles like a function in a namespace of its class name, and return types are not part of the name.
# define AKARI_WEAK __attribute__((weak_import))

PXR_NAMESPACE_OPEN_SCOPE

class HdDriver;
class SdfPath;
class SdfValueTypeNameType;
class TfToken;
class UsdStage;
class UsdStageCache;

template <class T>
class TfRefPtr;

AKARI_WEAK void SdfGetValueTypeName(SdfValueTypeNameType type);

namespace UsdStageCacheContext
{
  AKARI_WEAK void Create(UsdStageCache &cache);
}

namespace ExecUsdSystem
{
  AKARI_WEAK void Create(TfRefPtr<UsdStage> const &stage);
}

namespace HgiGL
{
  AKARI_WEAK void Create();
}

namespace HgiMetal
{
  AKARI_WEAK void Create();
}

namespace UsdImagingGLEngine
{
  AKARI_WEAK void SetViewportRenderOutput(TfToken const &name);

  AKARI_WEAK void Create(SdfPath const &rootPath,
                         std::vector<SdfPath> const &excludedPaths,
                         std::vector<SdfPath> const &invisedPaths,
                         SdfPath const &sceneDelegateID,
                         HdDriver const &driver,
                         TfToken const &rendererPluginId,
                         bool gpuEnabled,
                         bool displayUnloadedPrimsWithBounds,
                         bool allowAsynchronousSceneProcessing,
                         bool enableUsdDrawModes);
}

// The linker only counts a weak reference that something uses.
__attribute__((used)) static void const *const akariWeakReferences[] = {
  reinterpret_cast<void const *>(&SdfGetValueTypeName),
  reinterpret_cast<void const *>(&UsdStageCacheContext::Create),
  reinterpret_cast<void const *>(&ExecUsdSystem::Create),
  reinterpret_cast<void const *>(&HgiGL::Create),
  reinterpret_cast<void const *>(&HgiMetal::Create),
  reinterpret_cast<void const *>(&UsdImagingGLEngine::SetViewportRenderOutput),
  reinterpret_cast<void const *>(static_cast<void (*)(SdfPath const &,
                                                      std::vector<SdfPath> const &,
                                                      std::vector<SdfPath> const &,
                                                      SdfPath const &,
                                                      HdDriver const &,
                                                      TfToken const &,
                                                      bool,
                                                      bool,
                                                      bool,
                                                      bool)>(&UsdImagingGLEngine::Create)),
};

PXR_NAMESPACE_CLOSE_SCOPE
#endif
