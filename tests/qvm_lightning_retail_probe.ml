// SPDX-License-Identifier: GPL-2.0-or-later
// The original cgame registers lightningBoltNew, while Retail pak0 only ships
// the older lightningBolt shader. Exercise the actual QVM material bridge.
import mq3.format.pk3 as pk3
import mq3.renderer.playable_materials as materials
import mq3.renderer.qvm_scene_materials as sceneMaterials
import mq3.renderer.shader_index as shaderIndex

struct LightningTriangle shaderHandle customSkin shaderName surfaceName end struct
function require(ok,label) if not ok then return error(7698,"Retail lightning material: "+label) end if;return 1 end function

function main(args)
  if len(args)!=1 then return error(7698,"usage: qvm_lightning_retail_probe <pak0.pk3>") end if
  archive=pk3.open(args[0]);if archive is error then return archive end if
  scripts=materials.buildScriptIndex(archive);if scripts is error then return scripts end if
  count=0
  count=count+require(shaderIndex.find(scripts[0],"lightningBoltNew")==void and shaderIndex.find(scripts[0],"lightningBolt")!=void,"Retail shader-name mismatch reproduced")
  triangle=LightningTriangle(1,0,"lightningBoltNew","");assets=["lightningBoltNew"];kinds=["shader"]
  catalog=sceneMaterials.buildIndexed(archive,[triangle],assets,kinds,512,16,void,scripts);if catalog is error then return catalog end if
  count=count+require(catalog.resolvedTriangles==1 and catalog.unresolvedTriangles==0 and len(catalog.materials)==1,"lightning geometry resolves through the registered shader handle")
  bolt=catalog.materials[0]
  count=count+require(bolt.shaderName=="lightningBoltNew" and bolt.twoSided and bolt.sort==9.0,"registered identity and translucent two-sided render policy are preserved")
  count=count+require(len(bolt.stages)==2 and len(catalog.textures)==2,"both Retail lightning passes are submitted")
  count=count+require(bolt.stages[0].blend==materials.BLEND_ADD and bolt.stages[1].blend==materials.BLEND_ADD,"both passes keep additive GL_ONE/GL_ONE blending")
  count=count+require(bolt.stages[0].imageNames[0]=="gfx/misc/lightning3.jpg" and bolt.stages[1].imageNames[0]=="gfx/misc/lightning3.jpg","shader TGA reference resolves the shipped JPEG image")
  count=count+require(len(bolt.stages[0].uvMods)==2 and len(bolt.stages[1].uvMods)==2,"both animated UV scale and scroll pairs are retained")
  beforeSlot=catalog.nextTextureSlot;beforeMaterials=len(catalog.materials)
  updated=sceneMaterials.refresh(catalog,archive,[triangle],assets,kinds,528);if updated is error then return updated end if
  count=count+require(catalog.resolvedTriangles==1 and catalog.unresolvedTriangles==0 and catalog.nextTextureSlot==beforeSlot and len(catalog.materials)==beforeMaterials,"steady lightning frames reuse the cached material")
  // A mod-provided lightningBoltNew definition must win over the Retail alias.
  overrideText="lightningBoltNew\n{\n cull none\n {\n map gfx/misc/lightning3.tga\n blendFunc GL_SRC_ALPHA GL_ONE_MINUS_SRC_ALPHA\n }\n}\nlightningBolt\n{\n cull none\n {\n map gfx/misc/lightning3.tga\n blendFunc GL_ONE GL_ONE\n }\n}\n"
  overrideIndex=shaderIndex.build(overrideText);if overrideIndex is error then return overrideIndex end if
  overridden=sceneMaterials.buildIndexed(archive,[triangle],assets,kinds,600,16,void,[overrideIndex,1]);if overridden is error then return overridden end if
  count=count+require(overridden.resolvedTriangles==1 and len(overridden.materials[0].stages)==1 and overridden.materials[0].stages[0].blend==materials.BLEND_ALPHA,"explicit lightningBoltNew shader takes precedence")
  missingIndex=shaderIndex.build("");if missingIndex is error then return missingIndex end if
  missing=sceneMaterials.buildIndexed(archive,[triangle],assets,kinds,700,16,void,[missingIndex,0]);if missing is error then return missing end if
  count=count+require(missing.resolvedTriangles==0 and missing.unresolvedTriangles==1,"fallback does not invent an unavailable shader")
  print("PASS: "+str(count)+" Retail lightning material contracts");return 0
end function
