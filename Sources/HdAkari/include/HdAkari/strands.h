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
#ifndef HDAKARI_STRANDS_H
#define HDAKARI_STRANDS_H

#include "HdAkari/sceneData.h"

PXR_NAMESPACE_OPEN_SCOPE

/// The curves of a hair prim as its stage has them, with everything but the counts given for each point.
struct HdAkariHairCurves
{
  VtIntArray counts;
  VtVec3fArray points;
  VtVec3fArray normals; // out of the hair, or empty to point away from its middle
  VtFloatArray widths;  // one for each point, each curve or the whole prim
  VtVec3fArray colors;  // one for each point or each curve, or empty

  // From the last time the hair was laid out, each empty once what it is made from changed.
  VtVec3iArray laidOutTriangles;
  VtVec2fArray laidOutInfluences;
};

/// Lays hair out for the GPU, which turns every strand to the camera and draws fewer, wider ones from afar. All the
/// strands get the same number of points and come in an order that any first part of spreads over the whole head. The
/// skin in `data` has to match the curves' points, and comes out matching the new ones.
void HdAkariLayOutStrands(HdAkariHairCurves const &curves, HdAkariMeshData &data);

/// Gives each strand point its color, packed into the uv of an untextured material.
void HdAkariColorStrands(HdAkariHairCurves const &curves, HdAkariMeshData &data);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_STRANDS_H
