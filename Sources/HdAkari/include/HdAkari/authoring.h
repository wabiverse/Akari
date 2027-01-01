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

#ifndef HDAKARI_AUTHORING_H
#define HDAKARI_AUTHORING_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Sdf/layer.h>
# include <Usd/attribute.h>
# include <Usd/prim.h>
# include <Vt/value.h>
#else
# include <pxr/pxr.h>
# include <pxr/usd/sdf/layer.h>
# include <pxr/usd/usd/attribute.h>
# include <pxr/usd/usd/prim.h>
# include <pxr/base/vt/value.h>
#endif

#include "HdAkari/api.h"

#include <cstddef>
#include <string>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

/// Records every change to `layer` from now on for undo, until the journal is cleared.
HDAKARI_API void HdAkariJournalWatch(SdfLayerHandle const &layer);

/// Returns how many changes the journal holds before the current state.
HDAKARI_API size_t HdAkariJournalPosition();

/// Undoes or redoes changes until `position` of them are applied. A new change after an undo drops the ones past it.
HDAKARI_API void HdAkariJournalSeek(size_t position);

/// Forgets every recorded change.
HDAKARI_API void HdAkariJournalClear();

/// While the journal is suspended, changes still mark their layer as changed, but undo never takes them back.
HDAKARI_API void HdAkariJournalSuspend(bool suspend);

/// Replaces everything in `layer` with what the file at `path` holds. Neither file is written, and the layer is left
/// with unsaved changes. Undo can't take a restore back.
HDAKARI_API bool HdAkariRestoreLayer(SdfLayerHandle const &layer, std::string const &path);

/// Does the same as HdAkariRestoreLayer, for a layer that was just opened and isn't part of a stage yet.
HDAKARI_API bool HdAkariRestoreOpenedLayer(SdfLayerRefPtr const &layer, std::string const &path);

/// Starts collecting USD errors and warnings for the app to show. They still print to the terminal. Calling it twice is
/// safe.
HDAKARI_API void HdAkariDiagnosticsInstall();

/// Returns the oldest collected error or warning, or an empty string when there are none. The level is set to 1 for a
/// warning and 2 for an error.
HDAKARI_API std::string HdAkariDiagnosticsNext(int *level);

/// Returns a value as the properties panel shows it.
HDAKARI_API std::string HdAkariDescribeValue(VtValue const &value);

/// Returns whether a layer was opened or made, or false when it couldn't be, as for a folder the app can't write to.
HDAKARI_API bool HdAkariIsLayer(SdfLayerRefPtr const &layer);

/// Points every relative file path in `layer` that was written for the folder `from` at the same file from the folder
/// `to`. A path that also finds a file in `to`, or that finds none in `from`, stays as it is.
HDAKARI_API void HdAkariMoveAssetPaths(SdfLayerRefPtr const &layer, std::string const &from, std::string const &to);

/// Writes up to 3 of a value's numbers into `out` and returns how many it wrote, or 0 when the value isn't numeric.
HDAKARI_API int HdAkariValueNumbers(VtValue const &value, double *out);

/// Returns the times that `attribute` has keys at.
HDAKARI_API std::vector<double> HdAkariTimeSamples(UsdAttribute const &attribute);

/// Returns an array attribute's numbers at `time` laid end to end: vectors by their parts, quaternions as i j k then
/// the real part, and matrices row by row. A nan time reads the default value.
HDAKARI_API std::vector<double> HdAkariArrayNumbers(UsdAttribute const &attribute, double time);

/// Returns a token or string array attribute's default value, with one string per element.
HDAKARI_API std::vector<std::string> HdAkariArrayStrings(UsdAttribute const &attribute);

/// Writes `value` to `attribute` at `time`, or as its default when `time` is nan.
HDAKARI_API bool HdAkariSetValue(UsdAttribute const &attribute, VtValue const &value, double time);

/// Returns a spline laid out as numbers. It starts with its curve type (0 bezier, 1 hermite) and the mode and slope it
/// extrapolates with before its first knot and after its last. Then every knot follows as ten numbers: its time, its
/// value, the value just before it (nan when it has one value), the interpolation after it (0 block, 1 held, 2 linear,
/// 3 curve), the width and slope of the tangent before it and after it, and whether Ts eases the tangent before it and
/// after it on its own (0 or 1).
HDAKARI_API std::vector<double> HdAkariSplineData(UsdAttribute const &attribute);

/// Returns whether `attribute` holds a spline rather than time samples.
HDAKARI_API bool HdAkariHasSpline(UsdAttribute const &attribute);

/// Writes spline numbers to `attribute` as its spline, in the attribute's own value type.
HDAKARI_API bool HdAkariSetSplineData(UsdAttribute const &attribute, std::vector<double> const &data);

/// takes the edit target's keys and spline off `attribute` and leaves `value` as its default, never removing the attribute
HDAKARI_API bool HdAkariClearKeys(UsdAttribute const &attribute, VtValue const &value);

/// Returns the spline as Ts keeps it, with eased tangents worked out and knots in time order.
HDAKARI_API std::vector<double> HdAkariSplineNormalized(std::vector<double> const &data);

/// Returns the spline's value at `time`.
HDAKARI_API double HdAkariSplineEval(std::vector<double> const &data, double time);

/// Returns the spline's value at each of `times`, building the spline once for all of them.
HDAKARI_API std::vector<double> HdAkariSplineValues(std::vector<double> const &data, std::vector<double> const &times);

/// Returns the spline with a knot added at `time` that keeps its shape, as an animator's breakdown does.
HDAKARI_API std::vector<double> HdAkariSplineBreakdown(std::vector<double> const &data, double time);

/// Returns the spline between `start` and `end` as polylines for drawing. Each polyline is its point count followed by
/// time and value pairs. `timeScale` and `valueScale` are pixels per unit, so the lines are accurate to within
/// `tolerance` pixels.
HDAKARI_API std::vector<double> HdAkariSplineSamples(std::vector<double> const &data,
                                                     double start,
                                                     double end,
                                                     double timeScale,
                                                     double valueScale,
                                                     double tolerance);

/// Returns the animation variable `name` on `prim`. It is a custom double, made the first time it is asked for, that
/// holds the spline an animator shapes.
HDAKARI_API UsdAttribute HdAkariAvar(UsdPrim const &prim, std::string const &name);

/// Returns the names of every avar on `prim`, which are the custom doubles under `akari:avar:`.
HDAKARI_API std::vector<std::string> HdAkariAvarNames(UsdPrim const &prim);

/// Writes the scene as it is now to `path`, with unsaved edits and sublayers merged into one layer and its asset paths
/// made absolute, so another stage can reference it from any folder. References stay references.
HDAKARI_API bool HdAkariExportScene(UsdStage *stage, std::string const &path);

/// Writes a pose to a skel animation prim at `time`, or as its default when `time` is nan. The pose is its joints, then
/// ten numbers for each joint: its translation, its rotation as i j k and the real part, and its scale.
HDAKARI_API bool HdAkariWriteSkelPose(UsdPrim const &animation,
                                      std::vector<std::string> const &joints,
                                      std::vector<double> const &pose,
                                      double time);

/// Writes a whole motion to a skel animation prim, in place of every sample it held at the edit target. `poses` has one
/// pose after another, each with ten numbers for each joint like the function above, and `weights` has one number for
/// each blend shape at each of the `times`.
HDAKARI_API bool HdAkariWriteSkelPoses(UsdPrim const &animation,
                                       std::vector<std::string> const &joints,
                                       std::vector<double> const &poses,
                                       std::vector<std::string> const &shapes,
                                       std::vector<double> const &weights,
                                       std::vector<double> const &times);

/// Returns how many points a mesh holds. It is read once, so a caller can tell a heavy mesh from a light one without
/// copying the points out.
HDAKARI_API size_t HdAkariPointCount(UsdPrim const &mesh);

/// Writes a new skeleton's joints and its rest and bind pose. `rest` has three numbers for each joint, giving where it
/// stands in its parent, and `bind` has three, giving where it stands in the skeleton, with the joints unturned and
/// unscaled. An armature that the add menu drops in starts this way, with its bones along the lines between the joints.
HDAKARI_API bool HdAkariDefineSkeleton(UsdPrim const &skeleton,
                                       std::vector<std::string> const &joints,
                                       std::vector<double> const &rest,
                                       std::vector<double> const &bind);

/// Copies a skel animation's joints, transforms and blend shape weights, with every time sample of them, onto another
/// animation prim at the current edit target, clearing what it held. A skeleton kept bound to that one prim shows a new
/// clip without its binding changing, which would resync every skinned mesh under it.
HDAKARI_API bool HdAkariCopySkelAnimation(UsdPrim const &from, UsdPrim const &to);

/// Skins `mesh` by `skinning`, which has sixteen numbers for each joint of the skeleton named in `joints`, its inverse
/// bind matrix times its pose in skeleton space. It writes the points into the mesh prim `ghost` in skeleton space with
/// the same faces, placed by the sixteen numbers of `skeletonToWorld` and tinted see through, for an onion skin of the
/// frames around the playhead.
HDAKARI_API bool HdAkariWriteGhostMesh(UsdPrim const &ghost,
                                       UsdPrim const &mesh,
                                       std::vector<std::string> const &joints,
                                       std::vector<double> const &skinning,
                                       std::vector<double> const &skeletonToWorld,
                                       std::vector<double> const &tint);

/// Copies a layer into `folder` with every layer, texture and other file it uses, and points the copies at each other.
/// The files it was made from are only read.
HDAKARI_API bool HdAkariCopyWithDependencies(std::string const &file, std::string const &folder);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_AUTHORING_H
