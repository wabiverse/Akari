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
#ifndef HDAKARI_BRIDGE_DELEGATE_CALLS_H
#define HDAKARI_BRIDGE_DELEGATE_CALLS_H

/* the parts of `HdRenderDelegate` implemented in swift */

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/** called once for each string the swift delegate lists */
typedef void (*AKStringCallback)(const char *value, void *context);

/**
 * the supported hydra prim type tokens, handed out through a callback.
 *
 * @param delegate  the retained `Akari.RenderDelegate` as an opaque pointer.
 * @param cb        called once for each supported token.
 * @param context   passed through to `cb`, the adapter's `TfTokenVector`.
 */
void AKRenderDelegateSupportedRprimTypes(void *delegate, AKStringCallback cb, void *context);
void AKRenderDelegateSupportedSprimTypes(void *delegate, AKStringCallback cb, void *context);
void AKRenderDelegateSupportedBprimTypes(void *delegate, AKStringCallback cb, void *context);

/**
 * the packed aov descriptor for `name` as an `AK_AOV_FORMAT` code. the adapter
 * maps the code back to an `HdAovDescriptor` with its format, multisampling
 * and clear value.
 *
 * @param delegate  the retained `Akari.RenderDelegate` as an opaque pointer.
 * @param name      the aov name, such as color, depth or `primId`.
 */
int32_t AKRenderDelegateDefaultAovDescriptor(void *delegate, const char *name);

/**
 * the factories behind `CreateRprim`, `CreateSprim` and `CreateBprim`. each
 * returns the renderer's class name for a prim type, or null to decline it.
 * the c++ adapter maps each known name onto the hydra subclass it constructs.
 *
 * @param delegate  the retained `Akari.RenderDelegate` as an opaque pointer.
 * @param typeId    the hydra prim type token, such as mesh.
 */
const char *AKRenderDelegateRprimClassName(void *delegate, const char *typeId);
const char *AKRenderDelegateSprimClassName(void *delegate, const char *typeId);
const char *AKRenderDelegateBprimClassName(void *delegate, const char *typeId);

/**
 * called once for each render setting the swift engine reports.
 *
 * @param key     the hydra setting token, such as akari:quality.
 * @param name    the label a host shows next to it.
 * @param kind    0 a flag, 1 a whole number, 2 a number, 3 text, 4 three numbers such as a color.
 * @param numbers three numbers, the first is the value of a flag or number kind, flags are 0 or 1.
 * @param text    the value of a text kind, empty for the others.
 * @param context passed through from the caller.
 */
typedef void (*AKSettingCallback)(const char *key, const char *name, int32_t kind,
                                  const double *numbers, const char *text, void *context);

/**
 * every render setting the engine owns with its current value as the
 * default, what hosts like usdview list. hydra pushes those defaults back
 * when a renderer starts, so they must be what the engine already draws with.
 *
 * @param engine  the retained `Akari.RenderEngine` as an opaque pointer.
 */
void AKRenderEngineSettingDescriptors(void *engine, AKSettingCallback cb, void *context);

/**
 * the live value of one render setting, reported once through `cb`.
 *
 * @return false for a key the engine doesn't own, `cb` isn't called then.
 */
bool AKRenderEngineGetSetting(void *engine, const char *key, AKSettingCallback cb, void *context);

/**
 * edits one render setting, the engine picks it up at the start of its next frame.
 *
 * @return false for a key the engine doesn't own.
 */
bool AKRenderEngineSetSetting(void *engine, const char *key, int32_t kind, const double *numbers, const char *text);

/**
 * hands the engine the akari settings the stage's active render settings prim
 * authors, laid over its own settings each frame until the next call. a count
 * of zero takes them back.
 *
 * @param keys    the settings' tokens, such as akari:quality.
 * @param kinds   each setting's kind, coded as the setting callback codes them.
 * @param numbers three numbers for each setting.
 * @param texts   each setting's text, empty for the kinds that aren't text.
 */
void AKRenderEngineSetStageSettings(void *engine, int32_t count, const char *const *keys, const int32_t *kinds,
                                    const double *numbers, const char *const *texts);

#ifdef __cplusplus
}
#endif

#endif // HDAKARI_BRIDGE_DELEGATE_CALLS_H
