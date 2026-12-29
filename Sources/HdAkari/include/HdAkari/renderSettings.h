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
#ifndef HDAKARI_RENDER_SETTINGS_H
#define HDAKARI_RENDER_SETTINGS_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Hd/renderSettings.h>
# include <Vt/value.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/renderSettings.h>
# include <pxr/base/vt/value.h>
#endif

#include "HdAkari/stageInfo.h"

PXR_NAMESPACE_OPEN_SCOPE

/// The stage's render settings prim as Hydra hands it to Akari. While it is the active one, every Akari setting it
/// authors goes to the Swift engine, which is how hosts that reach the stage only through Hydra read them.
class HdAkariRenderSettings final : public HdRenderSettings
{
public:
  explicit HdAkariRenderSettings(SdfPath const &id);

  /// Takes the settings back off the engine when Hydra removes the prim.
  void Finalize(HdRenderParam *renderParam) override;

protected:
  void _Sync(HdSceneDelegate *sceneDelegate, HdRenderParam *renderParam, HdDirtyBits const *dirtyBits) override;

private:
  /// Hands the engine every Akari setting that the prim authors, or none while it isn't active.
  void _Apply(void *engine);

  /// The engine that the prim last handed settings to, so they can be taken back.
  void *_engine = nullptr;
};

/// Reads a value that Hydra or the stage holds into the kind code, numbers and text of `out`. Returns false for a type
/// that Akari doesn't read.
bool HdAkariRenderSettingParts(VtValue const &value, HdAkariRenderSettingValue *out);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_RENDER_SETTINGS_H
