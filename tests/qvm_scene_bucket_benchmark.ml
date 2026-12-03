import mq3.renderer.qvm_scene_geometry as sceneGeometry
import mq3.renderer.qvm_scene_materials as sceneMaterials
import mq3.renderer.qvm_scene_batch as sceneBatch
import mq3.renderer.playable_world_batch as worldBatch
import mq3.renderer.playable_materials as materials
import mq3.renderer.shader_parser as shaderParser
import mq3.platform.playable_window as window

const FRAMES=400

function sourceTriangle(index)
  x=(index%48)*3.0;y=(index/48)*2.0;color=[128+index%128,255,192,255]
  return sceneGeometry.Triangle([[x,y,0.0],[x+2.0,y,0.0],[x,y+1.5,0.0]],[[0.0,0.0],[1.0,0.0],[0.0,1.0]],[[0.0,0.0,1.0],[0.0,0.0,1.0],[0.0,0.0,1.0]],[color,color,color],color,[0.0,0.0],0.0,0,0,1,"fx","surface",index,0,0,[[0.0,0.0],[0.0,0.0],[0.0,0.0]],-1,-1,false,void,void,void,void)
end function

function runtimeMaterial(index,image,stages)
  return sceneMaterials.Material(index,"fx","fx",image,336,stages,[],false,3.0,false,false,0.0,0.0,false)
end function

function main(args)
  mode="single";if len(args)>0 then mode=args[0] end if
  if mode!="single" and mode!="dense" and mode!="sparse" then return error(7685,"expected single, dense or sparse") end if
  image=materials.Image(1,1,bytes([255,255,255,255]))
  dynamic=materials.RuntimeStage(["fx"],[image],[336],0.0,[],materials.BLEND_ADD,materials.ALPHA_TEST_NONE,"texture","identitylighting",shaderParser.blankWave(),"identity",shaderParser.blankWave(),[255,255,255,255],false,false,false,false,256.0,[])
  opaque=materials.RuntimeStage(["fx"],[image],[336],0.0,[],materials.BLEND_OPAQUE,materials.ALPHA_TEST_NONE,"texture","identitylighting",shaderParser.blankWave(),"identity",shaderParser.blankWave(),[255,255,255,255],false,false,true,false,256.0,[])
  materialsList=[runtimeMaterial(0,image,[dynamic])]
  triangles=1728
  if mode=="dense" then materialsList=[runtimeMaterial(0,image,[dynamic,dynamic,dynamic,dynamic])] end if
  if mode=="sparse" then
    triangles=1408
    // Q3DM1 Retail probe: five retained passes covering 375 of 1408
    // source triangles (120+120+7+120+8); the remainder has an opaque base.
    materialsList=[runtimeMaterial(0,image,[dynamic,dynamic]),runtimeMaterial(1,image,[dynamic]),runtimeMaterial(2,image,[dynamic]),runtimeMaterial(3,image,[dynamic]),runtimeMaterial(4,image,[opaque])]
  end if
  resolved=array(triangles,void)
  for index=0 to triangles-1
    materialIndex=0
    if mode=="sparse" then
      if index>=120 then materialIndex=1 end if
      if index>=127 then materialIndex=2 end if
      if index>=247 then materialIndex=3 end if
      if index>=255 then materialIndex=4 end if
    end if
    resolved[index]=sceneMaterials.ResolvedTriangle(sourceTriangle(index),materialIndex)
  end for
  catalog=sceneMaterials.Catalog(resolved,materialsList,[],void,0,[],[],triangles,0,337,void,void,void,void,-1)
  retained=sceneBatch.build(catalog);if retained is error then return retained end if
  flags=array(len(materialsList),false);passCount=len(retained.batch.passes);matched=0
  for each pass in retained.batch.passes matched=matched+len(pass.sourcePositions) end for
  requests=gc_stat(22);bytes=gc_stat(23);pauses=gc_stat(24);started=window.milliseconds()
  for frame=0 to FRAMES-1
    refreshed=worldBatch.refreshMaterials(retained.batch,retained.geometry,catalog,flags)
    if refreshed is error or refreshed==false then return error(7685,"material refresh changed topology") end if
  end for
  materialMs=window.milliseconds()-started;materialRequests=gc_stat(22)-requests;materialBytes=gc_stat(23)-bytes;materialPauseNs=gc_stat(24)-pauses
  requests=gc_stat(22);bytes=gc_stat(23);pauses=gc_stat(24);started=window.milliseconds()
  for frame=0 to FRAMES-1
    retained=sceneBatch.refresh(retained,catalog);if retained is error then return retained end if
  end for
  sceneMs=window.milliseconds()-started;sceneRequests=gc_stat(22)-requests;sceneBytes=gc_stat(23)-bytes;scenePauseNs=gc_stat(24)-pauses
  fresh=sceneBatch.build(catalog);if fresh is error then return fresh end if
  if retained.batch.base.data!=fresh.batch.base.data or len(retained.batch.passes)!=len(fresh.batch.passes) then return error(7685,"refreshed material topology differs from fresh build") end if
  for index=0 to len(retained.batch.passes)-1
    if retained.batch.passes[index].commands.data!=fresh.batch.passes[index].commands.data then return error(7685,"refreshed stage commands differ from fresh build") end if
  end for
  print("QVM bucket benchmark mode="+mode+" triangles="+str(triangles)+" passes="+str(passCount)+" matched="+str(matched)+" frames="+str(FRAMES)+" material_ms="+str(materialMs)+" material_requests="+str(materialRequests)+" material_bytes="+str(materialBytes)+" material_gc_pause_ns="+str(materialPauseNs)+" scene_ms="+str(sceneMs)+" scene_requests="+str(sceneRequests)+" scene_bytes="+str(sceneBytes)+" scene_gc_pause_ns="+str(scenePauseNs))
  return 0
end function
