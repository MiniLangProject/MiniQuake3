// SPDX-License-Identifier: GPL-2.0-or-later
// Resolves original QVM scene shader and skin handles to decoded PK3 images.
package mq3.renderer.qvm_scene_materials

import mq3.renderer.playable_materials as materials
import mq3.renderer.qvm_scene_geometry as sceneGeometry
import mq3.game.bg_public as bg
import mq3.shared.q_shared_header as qSharedLimits
import std.ds.hashmap as maps
import mq3.renderer.player_skins as playerSkins
import mq3.renderer.shader_parser as shaderParser
import mq3.renderer.shader_index as shaderIndex
import mq3.renderer.shader_remap as shaderRemap
import std.string as strings

/// Data record for `mq3.renderer.qvm_scene_materials.LoadedSkin`; groups `handle`, `skin`.
struct LoadedSkin
  /// Resource handle used to identify the registered or opened object.
  handle
  /// Parsed skin definition assigning shaders to model surfaces.
  skin
end struct
/// Data record for `mq3.renderer.qvm_scene_materials.Binding`; groups `shaderHandle`, `customSkin`, `shaderName`, `surfaceName`, `materialIndex`.
struct Binding
  /// Registered shader handle used to resolve the drawing material.
  shaderHandle
  /// Explicit skin handle overriding the model's default skin.
  customSkin
  /// Skin-selected shader name associated with a model surface during scene material resolution.
  shaderName
  /// Model-surface name used to select a skin or material mapping.
  surfaceName
  /// Index of the resolved material in the material catalog.
  materialIndex
end struct
/// Data record for `mq3.renderer.qvm_scene_materials.Texture`; groups `imageName`, `image`, `slot`.
struct Texture
  /// Virtual image path selected for this texture or material.
  imageName
  /// Decoded texture image assigned a native slot for scene-entity drawing.
  image
  /// Texture slot reserved for this image in the native drawing backend.
  slot
end struct
// Field layout intentionally matches playable_materials.Material so the
// existing multi-pass native batch path can consume QVM materials directly.
struct Material
  /// Index identifying the texture or BSP shader assigned to the surface.
  textureIndex
  /// Resolved scene material name used to select its runtime texture stages.
  shaderName
  /// Virtual image path selected for this texture or material.
  imageName
  /// Primary decoded image retained with the resolved scene material.
  image
  /// Texture slot reserved for this image in the native drawing backend.
  slot
  /// Ordered material stages evaluated when the shader is drawn.
  stages
  /// Ordered vertex deformations applied by the shader.
  deforms
  /// Whether the material draws both front and back faces.
  twoSided
  /// Shader ordering category used to schedule this material relative to other surfaces.
  sort
  /// Whether polygon-offset depth bias is applied while drawing.
  polygonOffset
  /// Whether mipmap generation is disabled for this material's textures.
  noMipMaps
  /// Offset in seconds applied to the material's shader time.
  timeOffset
  /// Upper limit applied to the shader's effect time; zero disables clamping.
  clampTime
  /// Whether the material bypasses the global texture downscaling setting.
  noPicMip
end struct
/// Data record for `mq3.renderer.qvm_scene_materials.ResolvedTriangle`; groups `triangle`, `materialIndex`.
struct ResolvedTriangle
  /// Source triangle paired with its resolved material.
  triangle
  /// Index of the resolved material in the material catalog.
  materialIndex
end struct
/// Data record for `mq3.renderer.qvm_scene_materials.Catalog`; groups `triangles`, `materials`, `textures`, `scriptIndex`, `scriptCount`, `loadedSkins`, and 7 further fields.
struct Catalog
  /// Triangle records or index triplets represented by this geometry.
  triangles
  /// Resolved drawing materials retained by the catalog.
  materials
  /// Texture resources retained by the material catalog.
  textures
  /// Index of parsed shader definitions used for material resolution.
  scriptIndex
  /// Number of shader script sources loaded into the catalog.
  scriptCount
  /// Skin definitions already loaded for material resolution.
  loadedSkins
  /// Bindings associating names or handles with their backing resources.
  bindings
  /// Number of triangles whose shaders resolved successfully.
  resolvedTriangles
  /// Number of triangles whose materials could not be resolved.
  unresolvedTriangles
  /// Next texture slot available for a newly loaded image.
  nextTextureSlot
  /// Most recently resolved surface-to-material binding.
  recentBinding
  /// Shader name substitutions and associated effect-time offsets.
  shaderRemaps
  /// Decoded images reused across material and skin lookups.
  imageCache
  /// Shader/surface lookup for the persistent binding records.
  bindingIndex
  /// Binding count represented by bindingIndex; rebuilds after count changes.
  bindingIndexCount
end struct

/// Builtin material selector used to draw beam geometry.
const BUILTIN_BEAM="$mq3/beam"
/// Builtin material selector used to draw projection-shadow geometry.
const BUILTIN_PROJECTION_SHADOW="$mq3/projectionShadow"

/// Creates error `7680` with message `"QVM scene materials: "+message`.
/// @param message Input used in the result expression `error(7680,"QVM scene materials: "+message)`.
function fail(message) return error(7680,"QVM scene materials: "+message) end function
// R_FindShader strips the extension before consulting shader text.
/// @param name Argument 1 supplied to `bytes`.
function strippedName(name)
  if name==void or name=="" then return "" end if
  data=bytes(name);count=0;while count<len(data) and data[count]!=46 count=count+1 end while
  return decode(slice(data,0,count))
end function
/// Returns `assets[handle-1]` from `mq3.renderer.qvm_scene_materials.typedName`; earlier branches return `""`.
/// @param assets Indexed input read at `handle-1`.
/// @param kinds Indexed input read at `handle-1`.
/// @param handle Input tested by `handle<=0 or handle>len(assets) or handle>len(kinds)`.
/// @param kindA Input tested by `kinds[handle-1]!=kindA and kinds[handle-1]!=kindB`.
/// @param kindB Input tested by `kinds[handle-1]!=kindA and kinds[handle-1]!=kindB`.
function typedName(assets,kinds,handle,kindA,kindB)
  if handle<=0 or handle>len(assets) or handle>len(kinds) then return "" end if
  if kinds[handle-1]!=kindA and kinds[handle-1]!=kindB then return "" end if
  return assets[handle-1]
end function
/// Returns `void` from `mq3.renderer.qvm_scene_materials.cachedSkin`; earlier branches return `item.skin`.
/// @param cache Sequence traversed as `item` while producing this result.
/// @param handle Input used by `for each item in cache if item.handle==handle then return item.skin`.
function cachedSkin(cache,handle)
  for each item in cache if item.handle==handle then return item.skin end if end for
  return void
end function
/// Computes `loadSkin` from `[skin,cache+[LoadedSkin(handle,skin)]]` using `mq3.renderer.qvm_scene_materials.cachedSkin`, `mq3.renderer.qvm_scene_materials.typedName`, `mq3.renderer.player_skins.load`.
/// @param archive Argument 1 supplied to `mq3.renderer.player_skins.load`.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.typedName`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.typedName`.
/// @param cache Value forwarded as `cache` to `mq3.renderer.qvm_scene_materials.cachedSkin`.
/// @param handle Value forwarded as `handle` to `mq3.renderer.qvm_scene_materials.cachedSkin`.
function loadSkin(archive,assets,kinds,cache,handle)
  found=cachedSkin(cache,handle);if found!=void then return [found,cache] end if
  path=typedName(assets,kinds,handle,"skin","skin")
  if path=="" then return [void,cache] end if
  skin=try(playerSkins.load(archive,path));if skin is error then return [void,cache] end if
  return [skin,cache+[LoadedSkin(handle,skin)]]
end function
// Skin registration in Quake resolves its mapped shaders before the first
// visible frame. Decode only skins already registered by this match; retain
// their images in the same bounded, archive-scoped cache used by bindTriangle.
// No runtime material or texture slot is allocated by this warmup.
/// @param catalog Mutable record or buffer; this call updates `catalog.loadedSkins`.
/// @param archive Value forwarded as `archive` to `mq3.renderer.qvm_scene_materials.loadSkin`.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.typedName`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.typedName`.
function warmRegisteredPlayerSkins(catalog,archive,assets,kinds)
  if catalog==void or archive==void or assets==void or kinds==void or len(assets)!=len(kinds) then return fail("invalid player skin warmup input") end if
  if len(assets)==0 then return 0 end if
  warmed=0
  for handle=1 to len(assets)
    path=typedName(assets,kinds,handle,"skin","skin")
    if path=="" then continue end if
    lower=strings.toLowerAscii(path)
    if not strings.startsWith(lower,"models/players/") or not strings.endsWith(lower,".skin") then continue end if
    if cachedSkin(catalog.loadedSkins,handle)!=void then continue end if
    loaded=loadSkin(archive,assets,kinds,catalog.loadedSkins,handle)
    skin=loaded[0];catalog.loadedSkins=loaded[1]
    if skin==void then continue end if
    for each mapping in skin.mappings
      ignored=materials.runtimeStagesCached(archive,catalog.scriptIndex,strippedName(mapping.shaderName),0,32768,catalog.imageCache)
    end for
    warmed=warmed+1
  end for
  return warmed
end function
// CG_RegisterGraphics registers these effects before play, but their stage
// images can otherwise be decoded on the first combat frame. Warm only names
// already present in this match's shader registry. Binding still owns runtime
// materials, sampler state, and texture-slot assignment.
/// Decodes the stage images of registered smoke, blood and explosion shaders.
/// @param catalog Catalog whose archive-scoped image cache receives decoded images.
/// @param archive Opened game archive supplying shader stage images.
/// @param assets Registered asset names from the current QVM match.
/// @param kinds Registered asset kinds corresponding to `assets`.
function warmRegisteredEffectImages(catalog,archive,assets,kinds)
  if catalog==void or archive==void or assets==void or kinds==void or len(assets)!=len(kinds) then return fail("invalid effect image warmup input") end if
  seen=maps.HashMap.new();warmed=0
  for handle=1 to len(assets)
    kind=kinds[handle-1]
    if kind!="shader" and kind!="shaderNoMip" then continue end if
    name=strippedName(assets[handle-1]);key=strings.toLowerAscii(name)
    if key!="smokepuff" and key!="shotgunsmokepuff" and key!="bloodtrail" and key!="bloodexplosion" and key!="bloodmark" and key!="rocketexplosion" then continue end if
    if seen.get(key)==true then continue end if
    seen.set(key,true)
    ignored=materials.runtimeStagesCached(archive,catalog.scriptIndex,name,0,32768,catalog.imageCache)
    warmed=warmed+1
  end for
  return warmed
end function
// CG_RegisterGraphics registers the server's CS_MODELS before play. Decode
// their MD3 stage images at this point, including alternate LOD surfaces.
// Texture slots and sampler settings still belong to the first actual binding.
/// @param catalog Record providing `catalog.scriptIndex`, `catalog.imageCache`.
/// @param archive Argument 1 supplied to `mq3.renderer.playable_materials.runtimeStagesCached`.
/// @param assets Indexed input read at `handle-1`.
/// @param kinds Indexed input read at `handle-1`.
/// @param modelAssets Indexed input read at `handle-1`.
/// @param configstrings Indexed input read at `slot`.
function warmServerModelImages(catalog,archive,assets,kinds,modelAssets,configstrings)
  names=maps.HashMap.new()
  for modelIndex=1 to qSharedLimits.MAX_MODELS-1
    slot=bg.CS_MODELS+modelIndex
    if slot>=len(configstrings) then break end if
    path=configstrings[slot]
    if path==void or path=="" then break end if
    lower=strings.toLowerAscii(path)
    if strings.endsWith(lower,".md3") then names.set(lower,true) end if
  end for
  shaders=maps.HashMap.new();warmed=0
  for handle=1 to len(assets)
    if handle>len(modelAssets) then break end if
    if kinds[handle-1]!="model" then continue end if
    path=strings.toLowerAscii(assets[handle-1])
    if names.get(path)!=true then continue end if
    model=modelAssets[handle-1]
    if model==void or typeof(model)=="string" or sceneGeometry.isInlineModel(model) then continue end if
    levels=[model];if sceneGeometry.isLodModel(model) then levels=model[1] end if
    for each level in levels
      if level==void then continue end if
      for each surface in level.surfaces
        for each shader in surface.shaders
          name=strippedName(shader);key=strings.toLowerAscii(name)
          if name=="" or shaders.get(key)==true then continue end if
          shaders.set(key,true)
          ignored=materials.runtimeStagesCached(archive,catalog.scriptIndex,name,0,32768,catalog.imageCache)
          warmed=warmed+1
        end for
      end for
    end for
  end for
  return warmed
end function
/// Returns `""` from `mq3.renderer.qvm_scene_materials.skinShader`; earlier branches return `""`, `mapping.shaderName`.
/// @param skin Record providing `skin.mappings`.
/// @param surfaceName Argument 2 supplied to `stringEqualsIgnoreCaseAscii`.
function skinShader(skin,surfaceName)
  if skin==void or surfaceName=="" then return "" end if
  for each mapping in skin.mappings if stringEqualsIgnoreCaseAscii(mapping.surface,surfaceName) then return mapping.shaderName end if end for
  return ""
end function
/// Returns `-1` from `mq3.renderer.qvm_scene_materials.materialIndex`; earlier branches return `-1`, `index`.
/// @param materialList Indexed input read at `index`.
/// @param name Argument 2 supplied to `stringEqualsIgnoreCaseAscii`.
function materialIndex(materialList,name)
  if len(materialList)==0 then return -1 end if
  for index=0 to len(materialList)-1 if stringEqualsIgnoreCaseAscii(materialList[index].shaderName,name) then return index end if end for
  return -1
end function
/// Computes `addTextures` from `textureList` using `mq3.renderer.qvm_scene_materials.Texture`.
/// @param textureList Input used by `result=textureList`.
/// @param stages Sequence traversed as `stage` while producing this result.
function addTextures(textureList,stages)
  result=textureList
  for each stage in stages
    if len(stage.images)>0 then for index=0 to len(stage.images)-1
      result=result+[Texture(stage.imageNames[index],stage.images[index],stage.slots[index])]
    end for end if
  end for
  return result
end function
/// Calls `mq3.renderer.playable_materials.Image` with `(1,1,bytes(4,255))` and returns its result.
function whiteImage() return materials.Image(1,1,bytes(4,255)) end function
/// Forwards `beamStage` to `mq3.renderer.playable_materials.RuntimeStage` and returns its result.
/// @param image White image used by the additive beam stage.
/// @param slot Native texture slot holding the white image.
function beamStage(image,slot)
  return materials.RuntimeStage(["$whiteimage"],[image],[slot],0.0,[],materials.BLEND_ADD,materials.ALPHA_TEST_NONE,"texture","vertex",shaderParser.blankWave(),"vertex",shaderParser.blankWave(),[255,255,255,255],false,false,false,false,256.0,[])
end function
/// Updates `output.materials`, `output.textures`, `output.nextTextureSlot` in `mq3.renderer.qvm_scene_materials.addBeamMaterial`; returns `index`.
/// @param output Mutable record or buffer; this call updates `output.materials`, `output.textures`, `output.nextTextureSlot`.
/// @param endSlot Input tested by `output.nextTextureSlot>=endSlot`.
function addBeamMaterial(output,endSlot)
  existing=materialIndex(output.materials,BUILTIN_BEAM);if existing>=0 then return existing end if
  if output.nextTextureSlot>=endSlot then return -1 end if
  image=whiteImage();slot=output.nextTextureSlot;stage=beamStage(image,slot);index=len(output.materials)
  output.materials=output.materials+[Material(index,BUILTIN_BEAM,"$whiteimage",image,slot,[stage],[],true,9.0,false,true,0.0,0.0,true)]
  output.textures=output.textures+[Texture("$whiteimage",image,slot)];output.nextTextureSlot=slot+1;return index
end function
/// Forwards `projectionShadowStage` to `mq3.renderer.playable_materials.RuntimeStage` and returns its result.
/// @param image White image used by the alpha-blended projection-shadow stage.
/// @param slot Native texture slot holding the white image.
function projectionShadowStage(image,slot)
  return materials.RuntimeStage(["$whiteimage"],[image],[slot],0.0,[],materials.BLEND_ALPHA,materials.ALPHA_TEST_NONE,"texture","vertex",shaderParser.blankWave(),"vertex",shaderParser.blankWave(),[255,255,255,255],false,false,false,false,256.0,[])
end function
/// Updates `output.materials`, `output.textures`, `output.nextTextureSlot` in `mq3.renderer.qvm_scene_materials.addProjectionShadowMaterial`; returns `index`.
/// @param output Mutable record or buffer; this call updates `output.materials`, `output.textures`, `output.nextTextureSlot`.
/// @param endSlot Input tested by `output.nextTextureSlot>=endSlot`.
function addProjectionShadowMaterial(output,endSlot)
  existing=materialIndex(output.materials,BUILTIN_PROJECTION_SHADOW);if existing>=0 then return existing end if
  if output.nextTextureSlot>=endSlot then return -1 end if
  image=whiteImage();slot=output.nextTextureSlot;stage=projectionShadowStage(image,slot);index=len(output.materials)
  output.materials=output.materials+[Material(index,BUILTIN_PROJECTION_SHADOW,"$whiteimage",image,slot,[stage],[],true,4.0,true,true,0.0,0.0,true)]
  output.textures=output.textures+[Texture("$whiteimage",image,slot)];output.nextTextureSlot=slot+1;return index
end function
/// Returns `false` from `mq3.renderer.qvm_scene_materials.hasImage`; earlier branches return `true`.
/// @param stages Sequence traversed as `stage` while producing this result.
function hasImage(stages)
  for each stage in stages if len(stage.images)>0 then return true end if end for
  return false
end function
/// Computes `resolveShaderName` from `[triangle.shaderName,skinCache]` using `mq3.renderer.qvm_scene_materials.typedName`, `mq3.renderer.qvm_scene_materials.loadSkin`, `mq3.renderer.qvm_scene_materials.skinShader`.
/// @param triangle Record providing `triangle.shaderHandle`, `triangle.customSkin`, `triangle.surfaceName`, `triangle.shaderName`.
/// @param archive Value forwarded as `archive` to `mq3.renderer.qvm_scene_materials.loadSkin`.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.typedName`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.typedName`.
/// @param skinCache Value forwarded as `cache` to `mq3.renderer.qvm_scene_materials.loadSkin`.
function resolveShaderName(triangle,archive,assets,kinds,skinCache)
  direct=typedName(assets,kinds,triangle.shaderHandle,"shader","shaderNoMip")
  if direct!="" then return [direct,skinCache] end if
  if triangle.customSkin>0 then
    loaded=loadSkin(archive,assets,kinds,skinCache,triangle.customSkin);skinCache=loaded[1]
    mapped=skinShader(loaded[0],triangle.surfaceName);if mapped!="" then return [mapped,skinCache] end if
  end if
  return [triangle.shaderName,skinCache]
end function
/// Returns `value` from `mq3.renderer.qvm_scene_materials.textKey`; earlier branches return `""`.
/// @param value Input tested by `value==void`.
function textKey(value) if value==void then return "" end if;return value end function
/// Compares shader handle, custom skin, normalized shader name, and surface name against a triangle's material binding.
/// @param binding Record providing `binding.shaderHandle`, `binding.customSkin`, `binding.shaderName`, `binding.surfaceName`.
/// @param triangle Record providing `triangle.shaderName`, `triangle.surfaceName`, `triangle.shaderHandle`, `triangle.customSkin`.
function sameBinding(binding,triangle)
  if binding==void then return false end if
  shader=textKey(triangle.shaderName);surface=textKey(triangle.surfaceName)
  return binding.shaderHandle==triangle.shaderHandle and binding.customSkin==triangle.customSkin and binding.shaderName==shader and binding.surfaceName==surface
end function

// Scene triangle count can be much larger than the number of shader/surface
// bindings. Keep the byte-exact comparison within each indexed bucket so
// shader-handle and skin changes still select the correct binding.
/// Add a binding to the shader/surface bucket index.
/// @param index Retained two-level hash map updated in place.
/// @param binding Binding record to index.
function indexBinding(index,binding)
  shader=textKey(binding.shaderName);surface=textKey(binding.surfaceName)
  surfaces=index.get(shader)
  if surfaces==void then surfaces=maps.HashMap.new();index.set(shader,surfaces) end if
  candidates=surfaces.get(surface)
  if candidates==void then candidates=[] end if
  surfaces.set(surface,candidates+[binding])
end function

/// Return the catalog's binding index, rebuilding it after external changes.
/// @param output Material catalog whose persistent index may be updated.
function ensureBindingIndex(output)
  if output.bindingIndex!=void and output.bindingIndexCount==len(output.bindings) then return output.bindingIndex end if
  index=maps.HashMap.new()
  for each binding in output.bindings indexBinding(index,binding) end for
  output.bindingIndex=index;output.bindingIndexCount=len(output.bindings)
  return index
end function

/// Return bindings with the same shader and surface names as a scene triangle.
/// @param index Retained two-level hash map of binding records.
/// @param triangle Scene triangle used to select a bucket.
function bindingCandidates(index,triangle)
  surfaces=index.get(textKey(triangle.shaderName))
  if surfaces==void then return void end if
  return surfaces.get(textKey(triangle.surfaceName))
end function
/// Updates `output.recentBinding` in `mq3.renderer.qvm_scene_materials.cachedBinding`; returns `-2`.
/// @param output Mutable record or buffer; this call updates `output.recentBinding`.
/// @param triangle Value forwarded as `triangle` to `mq3.renderer.qvm_scene_materials.sameBinding`.
function cachedBinding(output,triangle)
  if sameBinding(output.recentBinding,triangle) then return output.recentBinding.materialIndex end if
  candidates=bindingCandidates(ensureBindingIndex(output),triangle)
  if candidates!=void then for each binding in candidates if sameBinding(binding,triangle) then output.recentBinding=binding;return binding.materialIndex end if end for end if
  return -2
end function

/// Computes `bindingMatchesRegistry` from `stringEqualsIgnoreCaseAscii(output.materials[index].shaderName,strippedName(direct))` using `mq3.renderer.qvm_scene_materials.typedName`, `stringEqualsIgnoreCaseAscii`, `mq3.renderer.qvm_scene_materials.strippedName`.
/// @param output Record providing `output.materials`.
/// @param index Input tested by `index<0 or index>=len(output.materials)`.
/// @param triangle Record providing `triangle.shaderHandle`.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.typedName`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.typedName`.
function bindingMatchesRegistry(output,index,triangle,assets,kinds)
  direct=typedName(assets,kinds,triangle.shaderHandle,"shader","shaderNoMip")
  if direct=="" then return true end if
  if index<0 or index>=len(output.materials) then return false end if
  return stringEqualsIgnoreCaseAscii(output.materials[index].shaderName,strippedName(direct))
end function

/// Updates `output.recentBinding`, `output.bindings` in `mq3.renderer.qvm_scene_materials.storeBinding`; returns `binding`.
/// @param output Mutable record or buffer; this call updates `output.recentBinding`, `output.bindings`.
/// @param triangle Record providing `triangle.shaderHandle`, `triangle.customSkin`, `triangle.shaderName`, `triangle.surfaceName`.
/// @param index Value assigned to `binding.materialIndex`.
function storeBinding(output,triangle,index)
  binding=output.recentBinding
  if not sameBinding(binding,triangle) then
    binding=void;candidates=bindingCandidates(ensureBindingIndex(output),triangle)
    if candidates!=void then for each candidate in candidates if sameBinding(candidate,triangle) then binding=candidate;break end if end for end if
  end if
  if binding!=void then binding.materialIndex=index;output.recentBinding=binding;return binding end if
  binding=Binding(triangle.shaderHandle,triangle.customSkin,textKey(triangle.shaderName),textKey(triangle.surfaceName),index)
  output.bindings=output.bindings+[binding];output.recentBinding=binding
  indexBinding(output.bindingIndex,binding);output.bindingIndexCount=len(output.bindings)
  return binding
end function

// R_AddMD3Surfaces only submits a projection-shadow draw surface when the
// source surface resolves to SS_OPAQUE and lies outside fog. Geometry expansion
// keeps every projected triangle directly after its source triangle, allowing
// the material bridge to apply the original shader policy after skin/custom
// shader resolution without duplicating the shader registry here.
/// @param output Record providing `output.triangles`, `output.materials`.
/// @param triangle Record providing `triangle.fogIndex`, `triangle.entityIndex`, `triangle.surfaceIndex`.
/// @param outputIndex Input tested by `triangle.fogIndex>0 or outputIndex<=0`.
function projectionShadowEligible(output,triangle,outputIndex)
  if triangle.fogIndex>0 or outputIndex<=0 then return false end if
  source=output.triangles[outputIndex-1]
  if source==void or source.triangle.entityIndex!=triangle.entityIndex or source.triangle.surfaceIndex!=triangle.surfaceIndex then return false end if
  index=source.materialIndex
  if index<0 then return true end if
  return index<len(output.materials) and output.materials[index].sort==3.0
end function

// The mutable catalog owns these short-lived bindings. Prepared scene batches
// copy source fields into their own geometry; they never retain these wrappers.
// Reuse them instead of allocating one wrapper per triangle per view/frame.
/// @param output Mutable record or buffer; this call updates `output.triangles[outputIndex]`.
/// @param outputIndex Input used by `resolved=output.triangles[outputIndex]`.
/// @param triangle Value assigned to `resolved.triangle`.
/// @param materialIndex Value assigned to `resolved.materialIndex`.
function storeResolvedTriangle(output,outputIndex,triangle,materialIndex)
  resolved=output.triangles[outputIndex]
  if resolved==void then output.triangles[outputIndex]=ResolvedTriangle(triangle,materialIndex)
  else resolved.triangle=triangle;resolved.materialIndex=materialIndex end if
  return void
end function

/// Updates `output.unresolvedTriangles`, `output.loadedSkins`, `output.nextTextureSlot`, `output.materials`, `output.textures` in `mq3.renderer.qvm_scene_materials.bindTriangle`.
/// @param output Mutable record or buffer; this call updates `output.unresolvedTriangles`, `output.loadedSkins`, `output.nextTextureSlot`, `output.materials`, `output.textures`.
/// @param triangle Record providing `triangle.shaderName`, `triangle.shaderHandle`.
/// @param outputIndex Value forwarded as `outputIndex` to `mq3.renderer.qvm_scene_materials.projectionShadowEligible`.
/// @param archive Value forwarded as `archive` to `mq3.renderer.qvm_scene_materials.resolveShaderName`.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.bindingMatchesRegistry`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.bindingMatchesRegistry`.
/// @param endSlot Value forwarded as `endSlot` to `mq3.renderer.qvm_scene_materials.addBeamMaterial`.
function bindTriangle(output,triangle,outputIndex,archive,assets,kinds,endSlot)
  if triangle.shaderName==BUILTIN_PROJECTION_SHADOW and not projectionShadowEligible(output,triangle,outputIndex) then output.unresolvedTriangles=output.unresolvedTriangles+1;storeResolvedTriangle(output,outputIndex,triangle,-1);return void end if
  index=cachedBinding(output,triangle)
  // R_RemapShader preserves handles while changing the shader object they
  // resolve to. Reject a cached binding when that stable handle's registry
  // name changed so the replacement material is decoded on this refresh.
  if index!= -2 and not bindingMatchesRegistry(output,index,triangle,assets,kinds) then index= -2 end if
  if index== -2 then
    named=resolveShaderName(triangle,archive,assets,kinds,output.loadedSkins);shaderName=strippedName(named[0]);output.loadedSkins=named[1];index=-1
    if shaderName==BUILTIN_BEAM then index=addBeamMaterial(output,endSlot)
    else if shaderName==BUILTIN_PROJECTION_SHADOW then index=addProjectionShadowMaterial(output,endSlot)
    else if shaderName!="" then
      index=materialIndex(output.materials,shaderName)
      if index<0 then
        runtime=materials.runtimeStagesCached(archive,output.scriptIndex,shaderName,output.nextTextureSlot,endSlot,output.imageCache)
        // The original cgame registers lightningBoltNew, but Retail pak0 only
        // defines lightningBolt. Keep the registered handle/name, and borrow
        // its two additive stages only when neither a mod shader definition
        // nor a same-name image supplied a usable lightningBoltNew material.
        if stringEqualsIgnoreCaseAscii(shaderName,"lightningBoltNew") and output.scriptIndex!=void and shaderIndex.find(output.scriptIndex,shaderName)==void and not hasImage(runtime[0]) then
          runtime=materials.runtimeStagesCached(archive,output.scriptIndex,"lightningBolt",output.nextTextureSlot,endSlot,output.imageCache)
        end if
        stages=runtime[0];output.nextTextureSlot=runtime[1]
        firstName="";firstImage=void;firstSlot=-1
        for each stage in stages if firstSlot<0 and len(stage.images)>0 then firstName=stage.imageNames[0];firstImage=stage.images[0];firstSlot=stage.slots[0] end if end for
        noMip=runtime[6];noPicMip=runtime[8]
        if typedName(assets,kinds,triangle.shaderHandle,"shaderNoMip","shaderNoMip")!="" then noMip=true;noPicMip=true end if
        output.materials=output.materials+[Material(len(output.materials),shaderName,firstName,firstImage,firstSlot,stages,runtime[2],runtime[3],runtime[4],runtime[5],noMip,0.0,runtime[7],noPicMip)]
        index=len(output.materials)-1;output.textures=addTextures(output.textures,stages)
      end if
    end if
    storeBinding(output,triangle,index)
  end if
  offset=shaderRemap.timeOffsetForHandle(output.shaderRemaps,triangle.shaderHandle);if index>=0 and offset!=void then output.materials[index].timeOffset=offset end if
  if index>=0 and hasImage(output.materials[index].stages) then output.resolvedTriangles=output.resolvedTriangles+1 else output.unresolvedTriangles=output.unresolvedTriangles+1 end if
  storeResolvedTriangle(output,outputIndex,triangle,index);return void
end function

/// Validates asset/script inputs and binds each triangle into a material catalog with a bounded texture-slot range.
/// @param archive Argument 1 supplied to `mq3.renderer.playable_materials.imageCache`.
/// @param triangles Sequence traversed as `triangle` while producing this result.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.bindTriangle`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.bindTriangle`.
/// @param firstTextureSlot Value used for `mq3.renderer.qvm_scene_materials.Catalog.nextTextureSlot`.
/// @param maxTextureSlots Input tested by `firstTextureSlot<0 or maxTextureSlots<0`.
/// @param shaderRemaps Value used for `mq3.renderer.qvm_scene_materials.Catalog.shaderRemaps`.
/// @param scripts Indexed input read at `0`, `1`.
function buildIndexed(archive,triangles,assets,kinds,firstTextureSlot,maxTextureSlots,shaderRemaps,scripts)
  if archive==void or triangles==void or assets==void or kinds==void then return fail("archive, triangles and asset registry are required") end if
  if len(assets)!=len(kinds) then return fail("asset registry length mismatch") end if
  if firstTextureSlot<0 or maxTextureSlots<0 then return fail("invalid texture slot range") end if
  if scripts==void or len(scripts)!=2 or scripts[0]==void then return fail("shared shader index is required") end if
  output=Catalog(array(len(triangles),void),[],[],scripts[0],scripts[1],[],[],0,0,firstTextureSlot,void,shaderRemaps,materials.imageCache(archive),void,-1);endSlot=firstTextureSlot+maxTextureSlots;triangleIndex=0
  for each triangle in triangles bindTriangle(output,triangle,triangleIndex,archive,assets,kinds,endSlot);triangleIndex=triangleIndex+1 end for
  return output
end function
/// Returns `buildIndexed(archive,triangles,assets,kinds,firstTextureSlot,maxTextureSlots,shaderRemaps,scripts)` from `mq3.renderer.qvm_scene_materials.build`; earlier branches return `scripts`.
/// @param archive Argument 1 supplied to `mq3.renderer.playable_materials.buildScriptIndex`.
/// @param triangles Value forwarded as `triangles` to `mq3.renderer.qvm_scene_materials.buildIndexed`.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.buildIndexed`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.buildIndexed`.
/// @param firstTextureSlot Value forwarded as `firstTextureSlot` to `mq3.renderer.qvm_scene_materials.buildIndexed`.
/// @param maxTextureSlots Value forwarded as `maxTextureSlots` to `mq3.renderer.qvm_scene_materials.buildIndexed`.
/// @param shaderRemaps Value forwarded as `shaderRemaps` to `mq3.renderer.qvm_scene_materials.buildIndexed`.
function build(archive,triangles,assets,kinds,firstTextureSlot,maxTextureSlots,shaderRemaps)
  scripts=materials.buildScriptIndex(archive);if scripts is error then return scripts end if
  return buildIndexed(archive,triangles,assets,kinds,firstTextureSlot,maxTextureSlots,shaderRemaps,scripts)
end function

// Rebinds moving geometry while retaining decoded images and shader programs.
// Newly encountered registered shaders are appended within the original slot range.
/// @param catalog Mutable record or buffer; this call updates `catalog.triangles`, `catalog.resolvedTriangles`, `catalog.unresolvedTriangles`.
/// @param archive Value forwarded as `archive` to `mq3.renderer.qvm_scene_materials.bindTriangle`.
/// @param triangles Sequence traversed as `triangle` while producing this result.
/// @param assets Value forwarded as `assets` to `mq3.renderer.qvm_scene_materials.bindTriangle`.
/// @param kinds Value forwarded as `kinds` to `mq3.renderer.qvm_scene_materials.bindTriangle`.
/// @param endTextureSlot Value forwarded as `endSlot` to `mq3.renderer.qvm_scene_materials.bindTriangle`.
function refresh(catalog,archive,triangles,assets,kinds,endTextureSlot)
  if catalog==void or archive==void or triangles==void or endTextureSlot<catalog.nextTextureSlot then return fail("invalid refresh input") end if
  if catalog.triangles==void or len(catalog.triangles)!=len(triangles) then catalog.triangles=array(len(triangles),void) end if
  catalog.resolvedTriangles=0;catalog.unresolvedTriangles=0;triangleIndex=0
  for each triangle in triangles bindTriangle(catalog,triangle,triangleIndex,archive,assets,kinds,endTextureSlot);triangleIndex=triangleIndex+1 end for
  return catalog
end function
