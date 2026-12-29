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
#ifndef HDAKARI_RENDER_DELEGATE_H
#define HDAKARI_RENDER_DELEGATE_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Hd/renderDelegate.h>
# include <Hd/resourceRegistry.h>
# include <Hgi/hgiImpl.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/renderDelegate.h>
# include <pxr/imaging/hd/resourceRegistry.h>
# include <pxr/imaging/hgi/hgi.h>
#endif

#include "HdAkari/api.h"

#include <memory>
#include <mutex>

PXR_NAMESPACE_OPEN_SCOPE

class HdAkariRenderParam;
class HdAkariScene;
class HdAkariTextureAtlas;

/// The Hydra render delegate for Akari is a thin adapter that forwards to the Swift `Akari.RenderDelegate` and holds
/// Hydra's per renderer state. This function returns the settings of a Swift `Akari.RenderEngine`, each with the value
/// it draws with now as its default.
HDAKARI_API HdRenderSettingDescriptorList HdAkariRenderSettingDescriptors(void *engine);

class HdAkariRenderDelegate final : public HdRenderDelegate
{
public:
  HDAKARI_API HdAkariRenderDelegate();
  HDAKARI_API explicit HdAkariRenderDelegate(HdRenderSettingsMap const &settingsMap);
  HDAKARI_API ~HdAkariRenderDelegate() override;

  HdAkariRenderDelegate(const HdAkariRenderDelegate &) = delete;
  HdAkariRenderDelegate &operator=(const HdAkariRenderDelegate &) = delete;

  /// Hydra hands over the graphics interface through the drivers.
  HDAKARI_API void SetDrivers(HdDriverVector const &drivers) override;

  // Supported prim types.
  HDAKARI_API const TfTokenVector &GetSupportedRprimTypes() const override;
  HDAKARI_API const TfTokenVector &GetSupportedSprimTypes() const override;
  HDAKARI_API const TfTokenVector &GetSupportedBprimTypes() const override;

  HDAKARI_API HdResourceRegistrySharedPtr GetResourceRegistry() const override;

  /// Returns the universal context first, then glslfx, where many USD assets keep their preview surface.
  HDAKARI_API TfTokenVector GetMaterialRenderContexts() const override;

  HDAKARI_API HdRenderParam *GetRenderParam() const override;

  // Render pass.
  HDAKARI_API HdRenderPassSharedPtr CreateRenderPass(HdRenderIndex *index,
                                                     HdRprimCollection const &collection) override;

  // Prim factories.
  HDAKARI_API HdInstancer *CreateInstancer(HdSceneDelegate *delegate, SdfPath const &id) override;
  HDAKARI_API void DestroyInstancer(HdInstancer *instancer) override;

  HDAKARI_API HdRprim *CreateRprim(TfToken const &typeId, SdfPath const &rprimId) override;
  HDAKARI_API void DestroyRprim(HdRprim *rPrim) override;

  HDAKARI_API HdSprim *CreateSprim(TfToken const &typeId, SdfPath const &sprimId) override;
  HDAKARI_API HdSprim *CreateFallbackSprim(TfToken const &typeId) override;
  HDAKARI_API void DestroySprim(HdSprim *sPrim) override;

  HDAKARI_API HdBprim *CreateBprim(TfToken const &typeId, SdfPath const &bprimId) override;
  HDAKARI_API HdBprim *CreateFallbackBprim(TfToken const &typeId) override;
  HDAKARI_API void DestroyBprim(HdBprim *bPrim) override;

  HDAKARI_API void CommitResources(HdChangeTracker *tracker) override;

  HDAKARI_API HdAovDescriptor GetDefaultAovDescriptor(TfToken const &name) const override;

  /// The Swift engine's settings, read and written live so hosts show what Akari draws with.
  HDAKARI_API HdRenderSettingDescriptorList GetRenderSettingDescriptors() const override;
  HDAKARI_API void SetRenderSetting(TfToken const &key, VtValue const &value) override;
  HDAKARI_API VtValue GetRenderSetting(TfToken const &key) const override;

  /// Returns the namespace that a render settings prim's attributes must be in for Hydra to hand them to Akari.
  HDAKARI_API TfTokenVector GetRenderSettingsNamespaces() const override;

private:
  void _Initialize();

  Hgi *_hgi = nullptr;                       // shared with hydra, not owned
  void *_renderEngine = nullptr;             // the retained swift `Akari.RenderEngine`
  void *_swiftDelegate = nullptr;            // the retained swift `Akari.RenderDelegate`

  // Shared with Swift.
  std::shared_ptr<HdAkariScene> _scene;      // the mesh registry the rprims fill
  std::shared_ptr<HdAkariTextureAtlas> _textureAtlas; // the shared roughness, metallic and opacity atlas
  std::shared_ptr<HdAkariRenderParam> _renderParam;

  HdResourceRegistrySharedPtr _resourceRegistry;

  /// The supported prim types, read from the Swift delegate on first use. The constants below stand in when there is no
  /// delegate.
  mutable TfTokenVector _supportedRprimTypes;
  mutable TfTokenVector _supportedSprimTypes;
  mutable TfTokenVector _supportedBprimTypes;

  static const TfTokenVector SUPPORTED_RPRIM_TYPES;
  static const TfTokenVector SUPPORTED_SPRIM_TYPES;
  static const TfTokenVector SUPPORTED_BPRIM_TYPES;
};

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_RENDER_DELEGATE_H
