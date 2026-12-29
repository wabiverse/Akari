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

#ifndef HDAKARI_MTLX_SURFACE_H
#define HDAKARI_MTLX_SURFACE_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Hd/material.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/material.h>
#endif

#include "HdAkari/api.h"
#include "HdAkari/materialBinding.h"
#include "HdAkari/pxrSurface.h"

PXR_NAMESPACE_OPEN_SCOPE

/// Folds a MaterialX surface's BSDF graph, with its layers, mixes, dielectrics, conductors and diffuse lobes, into one
/// look. Returns false when the network has no MaterialX surface. A displacement network's height becomes the normal
/// map when the surface has none. A mix whose mask reads position folds by how much of the bound mesh's object space
/// `points` it covers. Each such mask's mean lands in `spatialMeans`, or minus one when no points were given and the
/// base stood alone.
HDAKARI_API bool HdAkariApproximateMtlxSurface(HdMaterialNetwork const &network, HdMaterialNetwork const *displacement,
                                               HdAkariSurfaceLook &look, HdAkariMaterialTextures &textures,
                                               VtVec3fArray const *points = nullptr,
                                               std::vector<float> *spatialMeans = nullptr);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_MTLX_SURFACE_H
