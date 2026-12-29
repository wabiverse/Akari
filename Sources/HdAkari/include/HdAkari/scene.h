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
#ifndef HDAKARI_SCENE_H
#define HDAKARI_SCENE_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Sdf/path.h>
# include <Gf/matrix4d.h>
# include <Gf/matrix4f.h>
# include <Gf/vec2f.h>
# include <Gf/vec3d.h>
# include <Gf/vec3f.h>
# include <Gf/vec3i.h>
# include <Vt/array.h>
# include <Vt/types.h>
# include <Arch/swiftInterop.h>
# include <Tf/sharedPtrRetainReleaseHelper.h>
# include <Tf/stringUtils.h>
#else
# include <pxr/pxr.h>
# include <pxr/usd/sdf/path.h>
# include <pxr/base/gf/matrix4d.h>
# include <pxr/base/gf/matrix4f.h>
# include <pxr/base/gf/vec2f.h>
# include <pxr/base/gf/vec3d.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/gf/vec3i.h>
# include <pxr/base/vt/array.h>
# include <pxr/base/vt/types.h>
# include <HdAkari/swiftInterop.h>
# include <HdAkari/sharedPtrRetainReleaseHelper.h>
# include <pxr/base/tf/stringUtils.h>
#endif

#include "HdAkari/api.h"

#include <algorithm>
#include <iterator>
#include <cmath>
#include <cstdint>
#include <cstring>

#include <memory>
#include <mutex>
#include <string>
#include <atomic>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "HdAkari/sceneData.h"
#include "HdAkari/meshUtils.h"

PXR_NAMESPACE_OPEN_SCOPE

class HdAkariPrimSources;

/// Makes the part of a scene that knows where its meshes come from on the stage.
std::shared_ptr<HdAkariPrimSources> HdAkariMakePrimSources();

/// A mesh that is drawn, by its path in hydra.
struct HdAkariDrawnPrim
{
  SdfPath id;
  int32_t primId = -1;
};

/// A thread safe registry of the meshes and lights that the delegate synced. It is written from sync threads and
/// snapshotted to draw.
class SWIFT_SHARED_REFERENCE(HdAkariSceneRetain, HdAkariSceneRelease)
HdAkariScene
{
public:
  /// Tells scenes apart, so the render side drops caches from a scene that went away with its stage.
  uint64_t Id() const
  {
    return _id;
  }

  void UpdateMesh(HdAkariMeshData data)
  {
    HdAkariInternMeshArrays(data);

    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(data.id);
    const bool geometryChanged = it == _meshes.end() || data.dataRevision != it->second.dataRevision;
    const bool renumbered = it == _meshes.end() || data.primId != it->second.primId;

    _dirtyMeshes.insert(data.id);
    _meshes[data.id] = std::move(data);
    if (geometryChanged) {
      _revision.fetch_add(1, std::memory_order_relaxed);
    }

    if (renumbered) {
      _primIdRevision.fetch_add(1, std::memory_order_relaxed);
    }
  }

  /// Updates only an existing mesh's display properties, without copying its points and indices.
  void UpdateMeshDisplay(SdfPath const &id,
                         GfMatrix4d const &xf,
                         GfVec3f const &color,
                         float opacity,
                         float roughness,
                         float metallic,
                         HdAkariSurface const &surface,
                         bool visible)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end()) return;

    auto &m = it->second;

    // Face subsets can add their own cutouts that only a full sync sees, so this never clears one.
    const bool shadowCutout = m.shadowCutout || surface.shadowCutout;
    const bool changed = m.transform != xf || m.displayColor != color || m.opacity != opacity ||
                         m.roughness != roughness || m.metallic != metallic || m.visible != visible ||
                         m.transparent != surface.transparent || m.emitter != surface.emitter ||
                         m.emission != surface.emission || m.shadowCutout != shadowCutout;

    m.transform = xf;
    m.displayColor = color;
    m.opacity = opacity;
    m.roughness = roughness;
    m.metallic = metallic;
    m.transparent = surface.transparent;
    m.emitter = surface.emitter;
    m.emission = surface.emission;
    m.shadowCutout = shadowCutout;
    m.visible = visible;

    if (changed) {
      _dirtyMeshes.insert(id);
      _revision.fetch_add(1, std::memory_order_relaxed);
    }
  }

  /// Gives an existing mesh the prim id that Hydra renumbered it to.
  void UpdateMeshPrimId(SdfPath const &id, int32_t primId)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end() || it->second.primId == primId) return;

    it->second.primId = primId;
    _dirtyMeshes.insert(id);
    _revision.fetch_add(1, std::memory_order_relaxed);
    _primIdRevision.fetch_add(1, std::memory_order_relaxed);
  }

  /// Moves, shows or hides an existing mesh. Returns false when it isn't stored yet.
  bool UpdateMeshTransform(SdfPath const &id, GfMatrix4d const &xf, bool visible)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end()) return false;

    auto &m = it->second;
    if (m.transform != xf || m.visible != visible) {
      m.transform = xf;
      m.visible = visible;
      _dirtyMeshes.insert(id);
      _revision.fetch_add(1, std::memory_order_relaxed);
    }

    return true;
  }

  /// Swaps new points into an existing mesh, keeping its triangles, UVs and material. Returns false when it isn't
  /// stored yet.
  bool UpdateMeshPoints(SdfPath const &id,
                        VtVec3fArray const &points,
                        GfMatrix4d const &xf,
                        bool visible,
                        uint64_t dataRevision)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end()) return false;

    auto &m = it->second;
    m.points = points;

    // A moving cage drops its coarse copy, since that copy would not move with it.
    m.coarsePoints = VtVec3fArray();
    m.coarseTriangles = VtVec3iArray();
    m.coarseUvs = VtVec2fArray();
    m.coarseTriangleFaces = VtIntArray();

    m.transform = xf;
    m.visible = visible;
    m.dataRevision = dataRevision;

    _dirtyMeshes.insert(id);
    _revision.fetch_add(1, std::memory_order_relaxed);

    return true;
  }

  /// Swaps in a refined mesh's moving cage for the GPU to refine, with stencils only on the first cage. Returns false
  /// when it isn't stored yet.
  bool UpdateMeshCage(SdfPath const &id,
                      VtVec3fArray const &cagePoints,
                      HdAkariStencils const *stencils,
                      GfMatrix4d const &xf,
                      bool visible,
                      uint64_t dataRevision)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end()) return false;

    auto &m = it->second;
    if (stencils) m.stencils = *stencils;
    if (m.stencils.IsEmpty()) return false;

    m.cagePoints = cagePoints;
    m.coarsePoints = VtVec3fArray();
    m.coarseTriangles = VtVec3iArray();
    m.coarseUvs = VtVec2fArray();
    m.coarseTriangleFaces = VtIntArray();

    m.transform = xf;
    m.visible = visible;
    m.dataRevision = dataRevision;

    _dirtyMeshes.insert(id);
    _revision.fetch_add(1, std::memory_order_relaxed);

    return true;
  }

  /// Swaps in this frame's joints and bounds on a GPU skinned mesh. Returns false when it isn't stored yet.
  bool UpdateMeshSkin(SdfPath const &id,
                      VtMatrix4fArray const &xforms,
                      GfVec3f const &lo,
                      GfVec3f const &hi,
                      GfMatrix4d const &xf,
                      bool visible,
                      uint64_t dataRevision)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end() || it->second.skinInfluencesPerPoint == 0) return false;

    auto &m = it->second;
    m.skinXforms = xforms;
    m.skinMin = lo;
    m.skinMax = hi;
    m.transform = xf;
    m.visible = visible;
    m.dataRevision = dataRevision;

    _dirtyMeshes.insert(id);
    _revision.fetch_add(1, std::memory_order_relaxed);

    return true;
  }

  /// Copies only a stored mesh's points, indices and UVs, for syncs that changed only its look or transform.
  bool CopyMeshGeometry(SdfPath const &id, HdAkariMeshData &dst) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end()) return false;

    dst.points = it->second.points;
    dst.triangleIndices = it->second.triangleIndices;
    dst.uvs = it->second.uvs;

    return true;
  }

  /// `primId` stops a prim that Hydra finalizes after its replacement synced from taking the new one with it.
  void RemoveMesh(SdfPath const &id, int32_t primId = -1)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _meshes.find(id);
    if (it == _meshes.end() || (primId >= 0 && it->second.primId >= 0 && it->second.primId != primId)) return;

    _meshes.erase(it);
    _dirtyMeshes.insert(id);
    _revision.fetch_add(1, std::memory_order_relaxed);
    _primIdRevision.fetch_add(1, std::memory_order_relaxed);
  }

  /// Bumped whenever a mesh is added, removed or renumbered or an instancer changes which instances it draws, so
  /// whatever maps prim ids to prims knows to look again.
  uint64_t PrimIdRevision() const
  {
    return _primIdRevision.load(std::memory_order_relaxed);
  }

  /// Notes that an instancer draws other instances than before.
  void InstancesChanged()
  {
    _primIdRevision.fetch_add(1, std::memory_order_relaxed);
  }

  std::vector<HdAkariDrawnPrim> DrawnPrims() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    std::vector<HdAkariDrawnPrim> out;
    out.reserve(_meshes.size());
    for (auto const &kv : _meshes) out.push_back({kv.first, kv.second.primId});
    return out;
  }

  /// Knows where the meshes come from on the stage.
  HdAkariPrimSources &PrimSources() const
  {
    return *_primSources;
  }

  size_t MeshCount() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return _meshes.size();
  }

  size_t TriangleCount() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    size_t n = 0;
    for (auto const &kv : _meshes) {
      n += kv.second.TriangleCount();
    }

    return n;
  }

  /// Copies out the visible meshes for a frame, so drawing never holds the lock while it touches the GPU.
  std::vector<HdAkariMeshData> Snapshot() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    std::vector<HdAkariMeshData> out;
    out.reserve(_meshes.size());
    for (auto const &kv : _meshes) {
      if (kv.second.visible) {
        out.push_back(kv.second);
      }
    }

    return out;
  }

  /// Takes the meshes changed since the last call, so a frame copies only what moved.
  HdAkariMeshChanges DrainMeshChanges()
  {
    std::lock_guard<std::mutex> lock(_mutex);
    HdAkariMeshChanges out;
    out.updated.reserve(_dirtyMeshes.size());
    for (SdfPath const &id : _dirtyMeshes) {
      auto it = _meshes.find(id);
      if (it != _meshes.end() && it->second.visible) {
        out.updated.push_back(it->second);
      } else {
        out.removed.push_back(HdAkariPathKey(id));
      }
    }

    _dirtyMeshes.clear();
    return out;
  }

  /// Bumped whenever mesh geometry changes, so the render side can skip recording again.
  uint64_t Revision() const
  {
    return _revision.load(std::memory_order_relaxed);
  }

  void UpdateLight(HdAkariLightData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _lights[data.id] = std::move(data);
    _lightRevision.fetch_add(1, std::memory_order_relaxed);
  }

  void RemoveLight(SdfPath const &id)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _lights.erase(id);
    _lightRevision.fetch_add(1, std::memory_order_relaxed);
  }

  size_t LightCount() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return _lights.size();
  }

  /// Copies out the visible lights for a frame, like `Snapshot` does for meshes.
  std::vector<HdAkariLightData> LightSnapshot() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    std::vector<HdAkariLightData> out;
    out.reserve(_lights.size());
    for (auto const &kv : _lights) {
      if (kv.second.visible) {
        out.push_back(kv.second);
      }
    }

    return out;
  }

  /// A counter bumped on every `UpdateLight` and `RemoveLight`.
  uint64_t LightRevision() const
  {
    return _lightRevision.load(std::memory_order_relaxed);
  }

  void UpdateDome(HdAkariDomeData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);

    // Hydra syncs a dome with keyed attributes on every frame, so only a real change counts as an edit.
    auto found = _domes.find(data.id);
    if (found != _domes.end() && SameDome(found->second, data)) {
      return;
    }

    _domes[data.id] = std::move(data);
    _domeRevision.fetch_add(1, std::memory_order_relaxed);
  }

  static bool SameDome(HdAkariDomeData const &a, HdAkariDomeData const &b)
  {
    return a.transform == b.transform
      && a.colorR == b.colorR
      && a.colorG == b.colorG
      && a.colorB == b.colorB
      && a.intensity == b.intensity
      && a.exposure == b.exposure
      && a.textureFile == b.textureFile
      && a.textureAcesCg == b.textureAcesCg
      && a.visible == b.visible
      && a.cameraVisible == b.cameraVisible
      && a.refractionVisible == b.refractionVisible;
  }

  void RemoveDome(SdfPath const &id)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_domes.erase(id) > 0) {
      _domeRevision.fetch_add(1, std::memory_order_relaxed);
    }
  }

  /// Returns the brightest visible dome, so a cross fade hands over to the one fading in. Returns false when there is
  /// none.
  bool DomeSnapshot(HdAkariDomeData &out) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    float best = -1.0f;
    for (auto const &kv : _domes) {
      HdAkariDomeData const &d = kv.second;

      // High dynamic range images always win over plain ones.
      const size_t dot = d.textureFile.rfind('.');
      const std::string ext = dot == std::string::npos ? std::string() : TfStringToLower(d.textureFile.substr(dot + 1));
      const bool hdr = ext == "exr" || ext == "hdr" || ext == "tx";

      const float level = (hdr ? 1e6f : 0.0f) + d.intensity * std::exp2(d.exposure) * std::max({d.colorR, d.colorG, d.colorB});
      if (d.visible && level > best) { out = d; best = level; }
    }

    return best >= 0.0f;
  }

  void UpdateDistant(HdAkariDistantData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _distants[data.id] = std::move(data);
  }

  void RemoveDistant(SdfPath const &id)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _distants.erase(id);
  }

  /// Returns the brightest visible distant light, which is the one that shades as the sun. Returns false when there is
  /// none.
  bool DistantSnapshot(HdAkariDistantData &out) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    float best = -1.0f;
    for (auto const &kv : _distants) {
      HdAkariDistantData const &d = kv.second;
      const float power = d.intensity * std::exp2(d.exposure) * std::max({d.colorR, d.colorG, d.colorB});
      if (d.visible && power > best) { best = power; out = d; }
    }

    return best >= 0.0f;
  }

  /// A counter bumped on every `UpdateDome` and `RemoveDome`.
  uint64_t DomeRevision() const
  {
    return _domeRevision.load(std::memory_order_relaxed);
  }

  void UpdateProbe(HdAkariLightProbeData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _probes[data.id] = std::move(data);
    _probeRevision.fetch_add(1, std::memory_order_relaxed);
  }

  /// Copies the stored bounds, for when only the transform changed.
  bool CopyProbeBounds(SdfPath const &id, HdAkariLightProbeData &dst) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _probes.find(id);
    if (it == _probes.end()) return false;

    dst.minX = it->second.minX; dst.minY = it->second.minY; dst.minZ = it->second.minZ;
    dst.maxX = it->second.maxX; dst.maxY = it->second.maxY; dst.maxZ = it->second.maxZ;

    return true;
  }

  void RemoveProbe(SdfPath const &id)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_probes.erase(id) > 0) {
      _probeRevision.fetch_add(1, std::memory_order_relaxed);
    }
  }

  std::vector<HdAkariLightProbeData> ProbeSnapshot() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    std::vector<HdAkariLightProbeData> out;
    out.reserve(_probes.size());
    for (auto const &kv : _probes) {
      if (kv.second.visible) out.push_back(kv.second);
    }

    return out;
  }

  /// A counter bumped on every `UpdateProbe` and `RemoveProbe`.
  uint64_t ProbeRevision() const
  {
    return _probeRevision.load(std::memory_order_relaxed);
  }

  void UpdateAtmosphere(HdAkariAtmosphereData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _atmospheres[data.id] = std::move(data);
    _atmosphereRevision.fetch_add(1, std::memory_order_relaxed);
  }

  void RemoveAtmosphere(SdfPath const &id)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_atmospheres.erase(id) > 0) {
      _atmosphereRevision.fetch_add(1, std::memory_order_relaxed);
    }
  }

  /// Returns the first visible planet, or false when there is none.
  bool AtmosphereSnapshot(HdAkariAtmosphereData &out) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    for (auto const &kv : _atmospheres) {
      if (kv.second.visible) { out = kv.second; return true; }
    }

    return false;
  }

  /// A counter bumped on every `UpdateAtmosphere` and `RemoveAtmosphere`.
  uint64_t AtmosphereRevision() const
  {
    return _atmosphereRevision.load(std::memory_order_relaxed);
  }

  void UpdateVolume(HdAkariVolumeData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _volumes[data.id] = std::move(data);
    _volumeRevision.fetch_add(1, std::memory_order_relaxed);
  }

  void RemoveVolume(SdfPath const &id)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_volumes.erase(id) > 0) _volumeRevision.fetch_add(1, std::memory_order_relaxed);
  }

  void UpdateField(HdAkariFieldData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _fields[data.id] = std::move(data);
    _volumeRevision.fetch_add(1, std::memory_order_relaxed);
  }

  void RemoveField(SdfPath const &id)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_fields.erase(id) > 0) _volumeRevision.fetch_add(1, std::memory_order_relaxed);
  }

  /// Returns the visible volumes, each with its density field's file resolved.
  std::vector<HdAkariVolumeData> VolumeSnapshot() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    std::vector<HdAkariVolumeData> out;
    for (auto const &kv : _volumes) {
      if (!kv.second.visible) continue;

      HdAkariVolumeData v = kv.second;
      auto it = _fields.find(v.densityField);
      if (it == _fields.end() || it->second.filePath.empty()) continue;

      v.densityFile = it->second.filePath;
      if (!it->second.fieldName.empty()) v.densityName = it->second.fieldName;
      out.push_back(std::move(v));
    }

    return out;
  }

  /// A counter bumped on every volume or field change.
  uint64_t VolumeRevision() const
  {
    return _volumeRevision.load(std::memory_order_relaxed);
  }

  void UpdateStyle(HdAkariStyleData data)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _styles.find(data.primId);

    // Skip the revision bump when nothing about the style changed.
    if (it != _styles.end()) {
      HdAkariStyleData const &a = it->second;
      const float x[] = {a.shadingModel, a.color, a.unlit, a.assemble, a.frontX, a.frontY, a.frontZ, a.frontRadius, a.frontBand,
                         a.frontGlowR, a.frontGlowG, a.frontGlowB, a.frontGlow, a.wireR, a.wireG, a.wireB, a.wireGlow,
                         a.centerX, a.centerY, a.centerZ, a.size, a.hasCenter ? 1.0f : 0.0f, a.wireSpacing};
      const float y[] = {data.shadingModel, data.color, data.unlit, data.assemble, data.frontX, data.frontY, data.frontZ,
                         data.frontRadius, data.frontBand, data.frontGlowR, data.frontGlowG, data.frontGlowB,
                         data.frontGlow, data.wireR, data.wireG, data.wireB, data.wireGlow,
                         data.centerX, data.centerY, data.centerZ, data.size, data.hasCenter ? 1.0f : 0.0f,
                         data.wireSpacing};
      if (std::equal(std::begin(x), std::end(x), std::begin(y))) return;
    }

    _styles[data.primId] = data;
    _styleRevision.fetch_add(1, std::memory_order_relaxed);
  }

  void RemoveStyle(int32_t primId)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_styles.erase(primId) > 0) _styleRevision.fetch_add(1, std::memory_order_relaxed);
  }

  std::vector<HdAkariStyleData> StyleSnapshot() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    std::vector<HdAkariStyleData> out;
    out.reserve(_styles.size());
    for (auto const &kv : _styles) out.push_back(kv.second);

    return out;
  }

  /// A counter bumped on every `UpdateStyle` and `RemoveStyle`.
  uint64_t StyleRevision() const
  {
    return _styleRevision.load(std::memory_order_relaxed);
  }

private:
  /// Counts up from one, so a fresh scene never carries the id of a dropped one.
  static uint64_t NextId()
  {
    static std::atomic<uint64_t> counter{0};
    return counter.fetch_add(1, std::memory_order_relaxed) + 1;
  }

  const uint64_t _id{NextId()};
  mutable std::mutex _mutex;

  std::unordered_map<SdfPath, HdAkariMeshData, SdfPath::Hash> _meshes;
  std::unordered_set<SdfPath, SdfPath::Hash> _dirtyMeshes;
  std::atomic<uint64_t> _revision{0};
  std::atomic<uint64_t> _primIdRevision{0};
  std::shared_ptr<HdAkariPrimSources> _primSources{HdAkariMakePrimSources()};

  std::unordered_map<SdfPath, HdAkariLightData, SdfPath::Hash> _lights;
  std::atomic<uint64_t> _lightRevision{0};

  std::unordered_map<SdfPath, HdAkariLightProbeData, SdfPath::Hash> _probes;
  std::atomic<uint64_t> _probeRevision{0};

  std::unordered_map<SdfPath, HdAkariDomeData, SdfPath::Hash> _domes;
  std::atomic<uint64_t> _domeRevision{0};

  std::unordered_map<SdfPath, HdAkariDistantData, SdfPath::Hash> _distants;

  std::unordered_map<SdfPath, HdAkariAtmosphereData, SdfPath::Hash> _atmospheres;
  std::atomic<uint64_t> _atmosphereRevision{0};

  std::unordered_map<SdfPath, HdAkariVolumeData, SdfPath::Hash> _volumes;
  std::unordered_map<SdfPath, HdAkariFieldData, SdfPath::Hash> _fields;
  std::atomic<uint64_t> _volumeRevision{0};

  std::unordered_map<int32_t, HdAkariStyleData> _styles;
  std::atomic<uint64_t> _styleRevision{0};
};

PXR_NAMESPACE_CLOSE_SCOPE

inline void HdAkariSceneRetain(PXR_INTERNAL_NS::HdAkariScene *scene)
{
  PXR_INTERNAL_NS::Tf_SharedPtrRetainReleaseHelper<PXR_INTERNAL_NS::HdAkariScene>::Retain(scene);
}

inline void HdAkariSceneRelease(PXR_INTERNAL_NS::HdAkariScene *scene)
{
  PXR_INTERNAL_NS::Tf_SharedPtrRetainReleaseHelper<PXR_INTERNAL_NS::HdAkariScene>::Release(scene);
}

#endif // HDAKARI_SCENE_H
