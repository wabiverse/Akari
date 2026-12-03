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

// swift-usd adds these functions to openusd for swift to call and no other openusd has them
// the plugin never calls one, a weak reference lets it load into an openusd without them
#if AKARI_VANILLA_OPENUSD && __APPLE__ && __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>

# define AKARI_STRING_(text) #text
# define AKARI_STRING(text) AKARI_STRING_(text)

// the mangled name of the openusd namespace, which starts with its length
# if PXR_PATCH_VERSION < 10
#  define AKARI_PXR "__ZN34" AKARI_STRING(PXR_INTERNAL_NS)
# else
#  define AKARI_PXR "__ZN35" AKARI_STRING(PXR_INTERNAL_NS)
# endif

// the linker only counts a weak reference that something uses
# define AKARI_WEAK(function, name) \
   extern "C" void function() __asm__(AKARI_PXR name) __attribute__((weak_import)); \
   __attribute__((used)) static void (*const function##Reference)() = function

AKARI_WEAK(sdfGetValueTypeName, "19SdfGetValueTypeNameENS_20SdfValueTypeNameTypeE");
AKARI_WEAK(stageCacheContextCreate, "20UsdStageCacheContext6CreateERNS_13UsdStageCacheE");
AKARI_WEAK(execUsdSystemCreate, "13ExecUsdSystem6CreateERKNS_8TfRefPtrINS_8UsdStageEEE");
AKARI_WEAK(hgiGLCreate, "5HgiGL6CreateEv");
AKARI_WEAK(hgiMetalCreate, "8HgiMetal6CreateEv");
AKARI_WEAK(engineSetViewportRenderOutput, "18UsdImagingGLEngine23SetViewportRenderOutputERKNS_7TfTokenE");
AKARI_WEAK(engineCreate, "18UsdImagingGLEngine6CreateERKNS_7SdfPathERKNSt3__16vectorIS1_NS4_9allocatorIS1_EEEESA_S3_RKNS_8HdDriverERKNS_7TfTokenEbbbb");
#endif
