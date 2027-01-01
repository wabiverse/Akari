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

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Sdf/attributeSpec.h>
# include <Sdf/layer.h>
# include <Sdf/namespaceEdit.h>
# include <Sdf/primSpec.h>
# include <Sdf/reference.h>
# include <Sdf/relationshipSpec.h>
# include <Tf/stringUtils.h>
# include <Usd/editContext.h>
# include <Usd/editTarget.h>
# include <Usd/prim.h>
# include <Usd/primRange.h>
# include <Usd/relationship.h>
# include <UsdShade/shader.h>
# include <Sdr/registry.h>
# include <Sdr/shaderNode.h>
# include <Sdr/shaderProperty.h>
# include <Usd/variantSets.h>
# include <UsdGeom/metrics.h>
# include <UsdGeom/tokens.h>
#else
# include <pxr/pxr.h>
# include <pxr/usd/sdf/attributeSpec.h>
# include <pxr/usd/sdf/layer.h>
# include <pxr/usd/sdf/namespaceEdit.h>
# include <pxr/usd/sdf/primSpec.h>
# include <pxr/usd/sdf/reference.h>
# include <pxr/usd/sdf/relationshipSpec.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/usd/usd/editContext.h>
# include <pxr/usd/usd/editTarget.h>
# include <pxr/usd/usd/prim.h>
# include <pxr/usd/usd/primRange.h>
# include <pxr/usd/usd/relationship.h>
# include <pxr/usd/usdShade/shader.h>
# include <pxr/usd/sdr/registry.h>
# include <pxr/usd/sdr/shaderNode.h>
# include <pxr/usd/sdr/shaderProperty.h>
# include <pxr/usd/usd/variantSets.h>
# include <pxr/usd/usdGeom/metrics.h>
# include <pxr/usd/usdGeom/tokens.h>
#endif

#include "HdAkari/hierarchy.h"

#include <optional>
#include <unordered_set>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

/// Repoints every target and connection in the layer from one path to another.
void
_Repoint(SdfLayerHandle const &layer, SdfPath const &from, SdfPath const &to)
{
  std::vector<SdfPath> specs;
  layer->Traverse(SdfPath::AbsoluteRootPath(), [&specs](SdfPath const &p) { specs.push_back(p); });
  auto fix = [&from, &to](SdfPath const &p) -> std::optional<SdfPath> {
    return p.HasPrefix(from) ? p.ReplacePrefix(from, to) : p;
  };
  for (SdfPath const &p : specs) {
    if (!p.IsPropertyPath()) {
      continue;
    }
    switch (layer->GetSpecType(p)) {
      case SdfSpecTypeRelationship:
        if (SdfRelationshipSpecHandle rel = layer->GetRelationshipAtPath(p)) {
          rel->GetTargetPathList().ModifyItemEdits(fix);
        }
        break;
      case SdfSpecTypeAttribute:
        if (SdfAttributeSpecHandle attr = layer->GetAttributeAtPath(p)) {
          if (attr->HasConnectionPaths()) {
            attr->GetConnectionPathList().ModifyItemEdits(fix);
          }
        }
        break;
      default:
        break;
    }
  }
}

} // namespace

std::string
HdAkariMovePrim(UsdStage *stage, std::string const &path, std::string const &destination)
{
  if (!stage || !SdfPath::IsValidPathString(path) || !SdfPath::IsValidPathString(destination)) {
    return {};
  }
  SdfPath const from(path), to(destination);
  if (from == to) {
    return path;
  }
  if (!from.IsPrimPath() || !to.IsPrimPath() || to.HasPrefix(from) || stage->GetPrimAtPath(to)) {
    return {};
  }

  // The edit target may be a variant whose specs live under its selection path.
  UsdEditTarget const target = stage->GetEditTarget();
  SdfLayerHandle const layer = target.GetLayer();
  SdfPath const specFrom = target.MapToSpecPath(from), specTo = target.MapToSpecPath(to);
  if (!layer || specFrom.IsEmpty() || specTo.IsEmpty() || !layer->GetPrimAtPath(specFrom) ||
      layer->GetPrimAtPath(specTo)) {
    return {};
  }
  SdfPath const parent = specTo.GetParentPath();
  if (!parent.IsAbsoluteRootPath() && !layer->GetPrimAtPath(parent)) {
    SdfCreatePrimInLayer(layer, parent);
  }
  SdfBatchNamespaceEdit edits;
  edits.Add(SdfNamespaceEdit::ReparentAndRename(specFrom, parent, specTo.GetNameToken(), SdfNamespaceEdit::AtEnd));
  if (!layer->CanApply(edits) || !layer->Apply(edits)) {
    return {};
  }
  _Repoint(layer, from, to);
  SdfLayerHandle const root = stage->GetRootLayer();
  if (root->HasDefaultPrim() && SdfPath::AbsoluteRootPath().AppendChild(root->GetDefaultPrim()) == from) {
    root->SetDefaultPrim(to.IsRootPrimPath() ? to.GetNameToken() : TfToken());
  }
  return to.GetString();
}

std::vector<std::string>
HdAkariReferences(std::string const &file)
{
  std::vector<std::string> out;
  const SdfLayerRefPtr layer = SdfLayer::OpenAsAnonymous(file);
  if (!layer) return out;

  layer->Traverse(SdfPath::AbsoluteRootPath(), [&](SdfPath const &path) {
    const SdfPrimSpecHandle spec = path.IsPrimPath() ? layer->GetPrimAtPath(path) : SdfPrimSpecHandle();
    if (!spec) return;

    for (SdfReference const &reference : spec->GetReferenceList().GetAddedOrExplicitItems()) {
      out.insert(out.end(), {path.GetString(), reference.GetAssetPath(), reference.GetPrimPath().GetString()});
    }
  });
  return out;
}

bool
HdAkariAddVariant(UsdStage *stage, std::string const &path, std::string const &set, std::string const &variant,
                  bool select)
{
  if (!stage || !SdfPath::IsValidPathString(path) || set.empty() || variant.empty()) {
    return false;
  }
  UsdPrim prim = stage->GetPrimAtPath(SdfPath(path));
  if (!prim) {
    return false;
  }
  UsdVariantSet variants = prim.GetVariantSets().AddVariantSet(set);
  if (!variants.IsValid() || !variants.AddVariant(variant)) {
    return false;
  }
  return !select || variants.SetVariantSelection(variant);
}

bool
HdAkariSelectVariant(UsdStage *stage, std::string const &path, std::string const &set, std::string const &variant)
{
  if (!stage || !SdfPath::IsValidPathString(path)) {
    return false;
  }
  UsdPrim prim = stage->GetPrimAtPath(SdfPath(path));
  if (!prim || !prim.GetVariantSets().HasVariantSet(set)) {
    return false;
  }
  return prim.GetVariantSet(set).SetVariantSelection(variant);
}

std::vector<std::string>
HdAkariVariantSets(UsdStage *stage, std::string const &path)
{
  std::vector<std::string> out;
  if (!stage || !SdfPath::IsValidPathString(path)) {
    return out;
  }
  UsdPrim prim = stage->GetPrimAtPath(SdfPath(path));
  if (!prim) {
    return out;
  }
  UsdVariantSets sets = prim.GetVariantSets();
  for (std::string const &name : sets.GetNames()) {
    UsdVariantSet set = sets.GetVariantSet(name);
    std::string entry = name + "\t" + set.GetVariantSelection();
    for (std::string const &v : set.GetVariantNames()) {
      entry += "\t" + v;
    }
    out.push_back(entry);
  }
  return out;
}

std::string
HdAkariVariantSelectionPath(std::string const &path, std::string const &set, std::string const &variant)
{
  if (!SdfPath::IsValidPathString(path)) {
    return {};
  }
  return SdfPath(path).AppendVariantSelection(set, variant).GetString();
}

bool
HdAkariSetStageMetadata(UsdStage *stage, std::string const &upAxis, std::string const &defaultPrim,
                        std::string const &documentation)
{
  if (!stage) {
    return false;
  }
  bool ok = true;
  UsdStagePtr const weak(stage);
  UsdEditContext context(weak, UsdEditTarget(stage->GetRootLayer()));
  if (upAxis == "Z" || upAxis == "z") {
    ok = UsdGeomSetStageUpAxis(weak, UsdGeomTokens->z) && ok;
  }
  else if (upAxis == "Y" || upAxis == "y") {
    ok = UsdGeomSetStageUpAxis(weak, UsdGeomTokens->y) && ok;
  }
  if (defaultPrim == "/") {
    stage->ClearDefaultPrim();
  }
  else if (!defaultPrim.empty() && SdfPath::IsValidPathString(defaultPrim)) {
    UsdPrim prim = stage->GetPrimAtPath(SdfPath(defaultPrim));
    if (prim && prim.GetPath().IsRootPrimPath()) {
      stage->SetDefaultPrim(prim);
    }
    else {
      ok = false;
    }
  }
  if (!documentation.empty()) {
    stage->GetRootLayer()->SetDocumentation(documentation);
  }
  return ok;
}

bool
HdAkariSetStageUnits(UsdStage *stage, double metersPerUnit, double kilogramsPerUnit)
{
  if (!stage) {
    return false;
  }
  bool ok = true;
  UsdStagePtr const weak(stage);
  UsdEditContext context(weak, UsdEditTarget(stage->GetRootLayer()));
  if (metersPerUnit > 0) {
    ok = UsdGeomSetStageMetersPerUnit(weak, metersPerUnit) && ok;
  }
  // The physics schema registers this field, so it is set by name and the stage only refuses it when that schema
  // isn't loaded.
  if (kilogramsPerUnit > 0) {
    ok = stage->SetMetadata(TfToken("kilogramsPerUnit"), VtValue(kilogramsPerUnit)) && ok;
  }
  return ok;
}

double
HdAkariStageKilogramsPerUnit(UsdStage *stage)
{
  if (!stage) {
    return 1.0;
  }
  double value = 1.0;
  if (stage->HasAuthoredMetadata(TfToken("kilogramsPerUnit"))) {
    stage->GetMetadata(TfToken("kilogramsPerUnit"), &value);
  }
  return value > 0 ? value : 1.0;
}

std::vector<std::string>
HdAkariMaterialsInUse(UsdStage *stage)
{
  if (!stage) {
    return {};
  }

  std::unordered_set<SdfPath, SdfPath::Hash> named;
  auto binding = [](TfToken const &name) { return TfStringStartsWith(name.GetString(), "material:binding"); };
  auto name = [&named](SdfPath const &path) {
    if (path.IsEmpty()) {
      return;
    }
    // Specs inside a variant name paths that include the variant selection, but the stage composes them without
    // it, so the selection is stripped.
    SdfPath const prim = path.GetPrimPath().StripAllVariantSelections();
    if (prim.IsPrimPath()) {
      named.insert(prim);
    }
  };

  // Gather the composed bindings on every prim the stage holds, including collection bindings.
  for (UsdPrim const &prim : stage->Traverse(UsdTraverseInstanceProxies(UsdPrimAllPrimsPredicate))) {
    for (UsdRelationship const &relationship : prim.GetRelationships()) {
      if (!binding(relationship.GetName())) {
        continue;
      }
      SdfPathVector targets;
      relationship.GetTargets(&targets);
      for (SdfPath const &target : targets) {
        name(target);
      }
    }
  }

  // Also gather what the stage's own layers author. This finds the bindings of prims that a variant or a
  // deactivation keeps out of the composed stage, and the materials that inherit, specialize or reference another.
  for (SdfLayerHandle const &layer : stage->GetLayerStack(true)) {
    std::vector<SdfPath> specs;
    layer->Traverse(SdfPath::AbsoluteRootPath(), [&specs](SdfPath const &p) { specs.push_back(p); });
    for (SdfPath const &p : specs) {
      SdfSpecType const type = layer->GetSpecType(p);
      if (type == SdfSpecTypeRelationship && binding(p.GetNameToken())) {
        if (SdfRelationshipSpecHandle const relationship = layer->GetRelationshipAtPath(p)) {
          for (SdfPath const &target : relationship->GetTargetPathList().GetAddedOrExplicitItems()) {
            name(target.MakeAbsolutePath(p.GetPrimPath()));
          }
        }
      }
      else if (type == SdfSpecTypePrim || type == SdfSpecTypeVariant) {
        SdfPrimSpecHandle const spec = layer->GetPrimAtPath(p);
        if (!spec) {
          continue;
        }
        for (SdfPath const &base : spec->GetInheritPathList().GetAddedOrExplicitItems()) {
          name(base.MakeAbsolutePath(p.GetPrimPath()));
        }
        for (SdfPath const &base : spec->GetSpecializesList().GetAddedOrExplicitItems()) {
          name(base.MakeAbsolutePath(p.GetPrimPath()));
        }
        for (SdfReference const &reference : spec->GetReferenceList().GetAddedOrExplicitItems()) {
          if (reference.GetAssetPath().empty()) {
            name(reference.GetPrimPath().MakeAbsolutePath(p.GetPrimPath()));
          }
        }
      }
    }
  }

  // A prim that holds a named prim is in use as well, so a material nested inside another keeps the outer one.
  std::unordered_set<SdfPath, SdfPath::Hash> used;
  for (SdfPath const &path : named) {
    for (SdfPath p = path; p.IsPrimPath() && used.insert(p).second; p = p.GetParentPath()) {
    }
  }

  std::vector<std::string> out;
  out.reserve(used.size());
  for (SdfPath const &path : used) {
    out.push_back(path.GetString());
  }
  return out;
}

std::vector<std::string>
HdAkariTargetedPrims(UsdStage *stage)
{
  if (!stage) {
    return {};
  }

  std::unordered_set<SdfPath, SdfPath::Hash> named;
  auto name = [&named](SdfPath const &path) {
    if (path.IsEmpty()) {
      return;
    }
    // A target inside a variant names a path with the variant selection in it, but the stage composes the prim
    // without it, so the selection is stripped.
    SdfPath const prim = path.GetPrimPath().StripAllVariantSelections();
    if (prim.IsPrimPath()) {
      named.insert(prim);
    }
  };

  for (UsdPrim const &prim : stage->Traverse(UsdTraverseInstanceProxies(UsdPrimAllPrimsPredicate))) {
    for (UsdRelationship const &relationship : prim.GetRelationships()) {
      SdfPathVector targets;
      relationship.GetTargets(&targets);
      for (SdfPath const &target : targets) {
        name(target);
      }
    }
  }

  // The stage's own layers are read as well, so that a relationship in a variant that isn't selected, or on a prim
  // that is deactivated, still counts.
  for (SdfLayerHandle const &layer : stage->GetLayerStack(true)) {
    std::vector<SdfPath> specs;
    layer->Traverse(SdfPath::AbsoluteRootPath(), [&specs](SdfPath const &p) { specs.push_back(p); });
    for (SdfPath const &p : specs) {
      SdfSpecType const type = layer->GetSpecType(p);
      if (type == SdfSpecTypeRelationship) {
        if (SdfRelationshipSpecHandle const relationship = layer->GetRelationshipAtPath(p)) {
          for (SdfPath const &target : relationship->GetTargetPathList().GetAddedOrExplicitItems()) {
            name(target.MakeAbsolutePath(p.GetPrimPath()));
          }
        }
      }
      else if (type == SdfSpecTypePrim || type == SdfSpecTypeVariant) {
        SdfPrimSpecHandle const spec = layer->GetPrimAtPath(p);
        if (!spec) {
          continue;
        }
        for (SdfPath const &base : spec->GetInheritPathList().GetAddedOrExplicitItems()) {
          name(base.MakeAbsolutePath(p.GetPrimPath()));
        }
        for (SdfPath const &base : spec->GetSpecializesList().GetAddedOrExplicitItems()) {
          name(base.MakeAbsolutePath(p.GetPrimPath()));
        }
        for (SdfReference const &reference : spec->GetReferenceList().GetAddedOrExplicitItems()) {
          if (reference.GetAssetPath().empty()) {
            name(reference.GetPrimPath().MakeAbsolutePath(p.GetPrimPath()));
          }
        }
      }
    }
  }

  std::vector<std::string> out;
  out.reserve(named.size());
  for (SdfPath const &path : named) {
    out.push_back(path.GetString());
  }
  return out;
}

std::vector<std::string>
HdAkariPropertyDocs(UsdStage *stage, std::string const &path)
{
  std::vector<std::string> out;
  if (!stage || !SdfPath::IsValidPathString(path)) {
    return out;
  }
  UsdPrim const prim = stage->GetPrimAtPath(SdfPath(path));
  if (!prim) {
    return out;
  }

  // A shader's node describes its inputs when their attributes carry no documentation of their own.
  SdrShaderNodeConstPtr node = nullptr;
  if (UsdShadeShader const shader{prim}) {
    TfToken id;
    if (shader.GetShaderId(&id)) {
      node = SdrRegistry::GetInstance().GetShaderNodeByIdentifier(id);
    }
  }

  static std::string const inputs = "inputs:";
  for (UsdAttribute const &attribute : prim.GetAttributes()) {
    std::string doc = attribute.GetDocumentation();
    std::string const &name = attribute.GetName().GetString();
    if (doc.empty() && node && TfStringStartsWith(name, inputs)) {
      if (SdrShaderPropertyConstPtr const input = node->GetShaderInput(TfToken(name.substr(inputs.size())))) {
        doc = input->GetHelp();
      }
    }
    if (doc.empty()) {
      continue;
    }
    // A tooltip reads best as one line, so the lines of the description are joined.
    for (char &c : doc) {
      if (c == '\n' || c == '\t') {
        c = ' ';
      }
    }
    out.push_back(name + "\t" + TfStringTrim(doc));
  }
  return out;
}

bool
HdAkariResetToDefault(UsdStage *stage, std::string const &path, std::string const &name, double time)
{
  if (!stage || !SdfPath::IsValidPathString(path)) {
    return false;
  }
  UsdPrim const prim = stage->GetPrimAtPath(SdfPath(path));
  UsdAttribute attribute = prim ? prim.GetAttribute(TfToken(name)) : UsdAttribute();
  if (!attribute) {
    // an attribute nothing has authored still holds its default
    return bool(prim);
  }

  // the default is the schema fallback, or the default its shader node gives a shader input
  VtValue fallback;
  bool defined = prim.GetPrimDefinition().GetAttributeFallbackValue(attribute.GetName(), &fallback)
    && !fallback.IsEmpty();
  static std::string const inputs = "inputs:";
  std::string const &full = attribute.GetName().GetString();
  if (!defined && TfStringStartsWith(full, inputs)) {
    TfToken id;
    UsdShadeShader const shader{prim};
    SdrShaderNodeConstPtr const node = shader && shader.GetShaderId(&id)
      ? SdrRegistry::GetInstance().GetShaderNodeByIdentifier(id) : nullptr;
    SdrShaderPropertyConstPtr const input = node ? node->GetShaderInput(TfToken(full.substr(inputs.size()))) : nullptr;
    if (input) {
      fallback = input->GetDefaultValueAsSdfType();
      defined = !fallback.IsEmpty();
    }
  }

  if (defined) {
    return attribute.GetNumTimeSamples() > 0 ? attribute.Set(fallback, UsdTimeCode(time)) : attribute.Set(fallback);
  }

  // with no default anywhere, only an opinion over a weaker layer's value can be taken away
  SdfLayerHandle const target = stage->GetEditTarget().GetLayer();
  bool weaker = false;
  bool here = false;
  for (SdfPropertySpecHandle const &spec : attribute.GetPropertyStack()) {
    SdfAttributeSpecHandle const held = TfDynamic_cast<SdfAttributeSpecHandle>(spec);
    if (!held) continue;
    bool const valued = held->HasDefaultValue() || held->GetLayer()->GetNumTimeSamplesForPath(held->GetPath()) > 0;
    if (held->GetLayer() == target) here = here || valued;
    else weaker = weaker || valued;
  }

  // the weaker value shows again, and the property itself always stays
  if (!weaker || !here) return false;
  SdfAttributeSpecHandle const own = target->GetAttributeAtPath(attribute.GetPath());
  if (!own) return false;
  if (own->HasDefaultValue()) own->ClearDefaultValue();
  for (double t : target->ListTimeSamplesForPath(own->GetPath())) target->EraseTimeSample(own->GetPath(), t);
  return true;
}

PXR_NAMESPACE_CLOSE_SCOPE
