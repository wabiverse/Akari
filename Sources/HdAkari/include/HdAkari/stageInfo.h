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
#ifndef HDAKARI_STAGE_INFO_H
#define HDAKARI_STAGE_INFO_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Sdf/path.h>
# include <Usd/stage.h>
#else
# include <pxr/pxr.h>
# include <pxr/usd/sdf/path.h>
# include <pxr/usd/usd/stage.h>
#endif

#include "HdAkari/api.h"

#include <cstdint>
#include <string>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

/// What a final render needs to know about a stage.
struct HdAkariStageInfo
{
  /// Every camera prim's path, in traversal order.
  std::vector<std::string> cameras;

  /// The camera that the stage's render settings render through, or empty when there is none.
  std::string renderCamera;

  /// The image size that the stage's render settings ask for, or zero when there is none.
  int renderWidth = 0;
  int renderHeight = 0;

  double startTimeCode = 0;
  double endTimeCode = 0;
  double timeCodesPerSecond = 24;

  /// The rate that the stage asks to be played back at. It is the time code rate when the stage doesn't author one.
  double framesPerSecond = 24;

  /// The first spatial audio prim's resolved file, or empty when there is none.
  std::string soundtrack;

  /// The time code that the soundtrack starts playing at.
  double soundtrackStartTimeCode = 0;

  /// How many seconds into the file playback begins.
  double soundtrackMediaOffset = 0;
  double soundtrackGain = 1;

  /// The color management that the layer was authored with.
  bool hasColorManagement = false;
  std::string viewTransform;
  std::string look;
  double exposure = 0;
  double gamma = 1;
};

HDAKARI_API HdAkariStageInfo HdAkariInspectStage(UsdStage *stage);

/// Sets the stage that the next Hydra syncs come from, so mesh sync can read the levels a mesh asks for.
HDAKARI_API void HdAkariSetSyncStage(UsdStage *stage);

/// Sets whether the next syncs are for a final render, so meshes refine to their render level.
HDAKARI_API void HdAkariSetSubdivisionRender(bool render);

/// Returns the refine level that the mesh at `path` asks for this sync. Its own Akari subdivision levels win over the
/// global ones.
bool HdAkariPrimSubdivisionLevel(SdfPath const &path, int *level);

/// Returns the diffuse and specular multipliers that a glowing mesh at `path` lights with. They are left as they are
/// when it authors none.
void HdAkariPrimLightLobes(SdfPath const &path, float *diffuse, float *specular);

/// Asks Hydra to sync the mesh at `path` again for edits it doesn't track, from the thread that Hydra renders on.
HDAKARI_API void HdAkariMarkMeshDirty(std::string const &path);

/// Holds the prim at `path` for a notice that its transform changed, which `HdAkariSendXformsDirty` sends. A running
/// game moves prims through a scene index after this one, and the notice passes through it to every render index.
HDAKARI_API void HdAkariQueueXformDirty(std::string const &path);

/// Tells Hydra that the prims `HdAkariQueueXformDirty` held have moved. It is called just before Hydra pulls a frame.
HDAKARI_API void HdAkariSendXformsDirty();

/// Hands the skinned mesh at `path` this frame's joint matrices, which are `count` row major 4x4s in skeleton order
/// that take bind space into skeleton space, the way UsdSkel's skinning transforms do. A running game poses its rigs
/// this way, so they move without anything written to the stage. The mesh syncs them once `HdAkariSendLiveSkins` runs.
HDAKARI_API void HdAkariSetLiveSkin(std::string const &path, float const *matrices, size_t count);

/// Lets every mesh posed by `HdAkariSetLiveSkin` go back to the joints its stage animates, from the next sync on.
HDAKARI_API void HdAkariClearLiveSkins();

/// Lets the one mesh at `path` go back to the joints its stage animates, from the next sync on. The animation tab poses
/// a character live while a drag moves it, and lets go of it this way, leaving any game rig posed as it is.
HDAKARI_API void HdAkariClearLiveSkin(std::string const &path);

/// Tells Hydra which skinned meshes got new joints since the last call. It is called just before Hydra pulls a frame.
HDAKARI_API void HdAkariSendLiveSkins();

/// Hides the prim at `path` and everything under it while `hidden` is true, or shows it, even if the stage has it invisible. A
/// running game hides what it isn't using this way, like a spark waiting to be thrown, so it neither draws nor lights
/// the scene and nothing is written to the stage. Hydra hears about it once `HdAkariSendLiveHidden` runs.
HDAKARI_API void HdAkariSetLiveHidden(std::string const &path, bool hidden);

/// Shows everything that `HdAkariSetLiveHidden` hid, from the next frame on.
HDAKARI_API void HdAkariClearLiveHidden();

/// Returns whether a running game hid the prim at `path` or one above it.
HDAKARI_API bool HdAkariIsLiveHidden(SdfPath const &path);

/// Tells Hydra which prims were hidden or shown since the last call. It is called just before Hydra pulls a frame.
HDAKARI_API void HdAkariSendLiveHidden();

/// Returns the joint matrices that a game handed the mesh at `path`, or false when nothing poses it live.
bool HdAkariLiveSkin(SdfPath const &path, std::vector<float> *matrices);

/// Asks Hydra to sync these meshes' materials again, after their material changed how they draw. The meshes are held
/// until `HdAkariSendMaterialUsersDirty` runs, because a material changes in the middle of a sync.
/// With `rebuilds` they lay out their uvs again too, for a material that moved in the atlas.
HDAKARI_API void HdAkariMarkMaterialUsersDirty(SdfPathVector const &paths, bool rebuilds = false);

/// Sends the meshes that `HdAkariMarkMaterialUsersDirty` held on to Hydra. It is called once a sync is over.
HDAKARI_API void HdAkariSendMaterialUsersDirty();

/// Returns the stage's time codes per second, without walking the stage like `HdAkariInspectStage` does.
HDAKARI_API double HdAkariTimeCodesPerSecond(UsdStage *stage);

/// Moves `xyz` between the own space of the prim at `path` and the world at `timeCode`. Returns false when there is no
/// such prim.
HDAKARI_API bool HdAkariPrimTransformPoint(UsdStage *stage, std::string const &path, double timeCode, bool toLocal,
                                           double *xyz);

/// Returns the center of the bounds of the prim at `path` in its own space at `timeCode`, or false when there is no
/// such prim.
HDAKARI_API bool HdAkariPrimLocalCenter(UsdStage *stage, std::string const &path, double timeCode, double *xyz);

/// Returns whether the layer at `path` opens, or false when it is missing or fails to parse.
HDAKARI_API bool HdAkariLayerOpens(std::string const &path);

/// A camera's `shutter:open` and `shutter:close` at `timeCode`, in frames around it.
struct HdAkariShutter
{
  double open = 0;
  double close = 0;
};

HDAKARI_API HdAkariShutter HdAkariCameraShutter(UsdStage *stage, std::string const &path, double timeCode);

/// A camera's lens for depth of field, with its bloom, streak and flare strengths. An fstop of 0 is a pinhole.
struct HdAkariCameraLens
{
  double fStop = 0;
  double focusDistance = 0;
  double focalLength = 50;
  double horizontalAperture = 36;
  double bloom = 0.04;
  bool hasBloom = false;
  double streak = 0;
  double flare = 0;
};

HDAKARI_API HdAkariCameraLens HdAkariCameraLensAt(UsdStage *stage, std::string const &path, double timeCode);

/// The froxel fog that the stage's render settings author. Each `has` flag is false where its value isn't authored.
struct HdAkariStageVolume
{
  bool hasDensity = false;
  double density = 0;
  bool hasAnisotropy = false;
  double anisotropy = 0;
  bool hasMaxDistance = false;
  double maxDistance = 0;
  bool hasEnabled = false;
  bool enabled = true;

  /// The fog's shape, noise, wind and swirl, with a ground layer that thins above `floorHeight` and the haze above it.
  double noiseAmount = 0;
  double noiseScale = 1.5;
  double noiseOctaves = 4;
  double windX = 0, windY = 0, windZ = 0;
  double swirl = 0;
  double heightFalloff = 0;
  double floorHeight = 0;
  double hazeDensity = 0;

  /// How much the sky and environment light the fog. It is 1 by default, and the cinematic look wants the lights alone.
  double ambient = 1;

  /// How much the sun scatters in the fog. It is 1 by default, and 0 indoors, where its shadow can't be trusted to
  /// reach.
  double sunScatter = 1;

  /// The stage time in seconds that the flow is evaluated at.
  double seconds = 0;
};

/// Returns the fog that the prim at `settings` authors at `timeCode`.
HDAKARI_API HdAkariStageVolume HdAkariStageVolumeAt(UsdStage *stage, SdfPath const &settings, double timeCode);

/// The fog smoke simulation that the stage's render settings ask for through `akari:fogSim:*`.
struct HdAkariFogSim
{
  bool enable = false;
  double minX = -14, minY = -12, minZ = -0.65;
  double maxX = 14, maxY = 12, maxZ = 2.4;
  int resolution = 192;
  double vorticity = 2.5;
  double startFrame = 1;
  int substeps = 2;
  double dissipation = 0.15;
  double settle = 0.12;
  double replenish = 0.6;
  double damping = 0.4;
};

HDAKARI_API HdAkariFogSim HdAkariFogSimAt(UsdStage *stage, SdfPath const &settings, double timeCode);

/// Writes up to `capacity` fog disturbers into `out`, as eight floats each with position, radius, velocity and lift.
HDAKARI_API int HdAkariFogDisturbersAt(UsdStage *stage, double timeCode, float *out, int capacity, double window = 1.0);

/// Finds the prims whose place or shape changes over time, once per stage. HdAkariIsMover answers from what this found.
HDAKARI_API void HdAkariFindMovers(UsdStage *stage);

/// Returns whether a prim changes over time, by itself or along with something above it.
HDAKARI_API bool HdAkariIsMover(std::string const &path);

/// Writes the first frame that each light probe prim is visible, so a viewport can bake them all as the stage loads.
HDAKARI_API int HdAkariProbeBakeTimes(UsdStage *stage, double *out, int capacity);

/// Writes the brightest distant light's directions over time into `out`, at least `spacingDegrees` apart.
HDAKARI_API int HdAkariSunDirections(UsdStage *stage, float *out, int capacity, double spacingDegrees);

/// An Akari attribute that a render settings prim authors, in the kinds that the Swift engine reads its settings in.
struct HdAkariRenderSettingValue
{
  /// The attribute's name, such as akari:quality.
  std::string name;

  /// The kind of value: 0 is a flag, 1 a whole number, 2 a number, 3 text and 4 three numbers.
  int32_t kind = 3;
  double x = 0;
  double y = 0;
  double z = 0;
  std::string text;
};

/// Returns the prim that the stage's renderSettingsPrimPath metadata names, or an empty string when it names none.
HDAKARI_API std::string HdAkariStageRenderSettingsPath(UsdStage *stage);

/// Names the prim at `path` as the stage's render settings in its root layer, so Hydra hosts pick it. Returns false
/// when the stage already names a prim that is there.
HDAKARI_API bool HdAkariNameStageRenderSettings(UsdStage *stage, std::string const &path);

/// Returns every Akari attribute that the prim at `settings` authors, with its value at `timeCode`.
HDAKARI_API std::vector<HdAkariRenderSettingValue> HdAkariRenderSettingValues(UsdStage *stage, SdfPath const &settings,
                                                                              double timeCode);

/// Writes the Akari setting `name` on the prim at `settings` into the stage's edit target, making the attribute with
/// the USD value type `type` when there is none yet. It is written at `timeCode`, or as the default value when that is
/// nan.
HDAKARI_API bool HdAkariSetRenderSetting(UsdStage *stage, std::string const &settings, std::string const &name,
                                         std::string const &type, double x, double y, double z,
                                         std::string const &text, double timeCode);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_STAGE_INFO_H
