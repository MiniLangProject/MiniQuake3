import mq3.renderer.qvm_scene_geometry as sceneGeometry
import mq3.renderer.qvm_scene_materials as sceneMaterials
import mq3.renderer.qvm_scene_batch as sceneBatch
import mq3.renderer.playable_materials as materials
import mq3.renderer.shader_parser as shaderParser
import mq3.renderer.playable_world_batch as worldBatch
import mq3.renderer.playable_fog as playableFog
import mq3.renderer.playable_dynamic_lights as dynamicLights
import mq3.compat.numeric as numeric

function require(condition,message) if not condition then return error(7685,"QVM scene batch: "+message) end if;return 1 end function
function sourceTriangleFx(x,color,entityColor,shaderHandle,renderfx)
  return sceneGeometry.Triangle([[x,0.0,0.0],[x,1.0,0.0],[x,0.0,1.0]],[[0.0,0.0],[1.0,0.0],[0.0,1.0]],[[1.0,0.0,0.0],[1.0,0.0,0.0],[1.0,0.0,0.0]],[color,color,color],entityColor,[0.25,-0.125],1.0,0,0,shaderHandle,"","",0,0,renderfx,[[0.1,0.2],[0.3,0.4],[0.5,0.6]],3,2,false,void,void,void,void)
end function
function sourceTriangle(x,color,entityColor,shaderHandle) return sourceTriangleFx(x,color,entityColor,shaderHandle,0) end function
function catalogFor(triangles,materialList)
  resolved=array(len(triangles),void);index=0
  for each triangle in triangles materialIndex=-1;if len(materialList)>0 then materialIndex=0 end if;resolved[index]=sceneMaterials.ResolvedTriangle(triangle,materialIndex);index=index+1 end for
  return sceneMaterials.Catalog(resolved,materialList,[],void,0,[],[],len(triangles),0,336,void,void,void,void,-1)
end function

function main(args)
  count=0;white=[255,255,255,255];red=[255,32,16,255]
  vertexSource=sourceTriangle(0.0,white,white,0)
  count=count+require(sceneBatch.sourceVertexId(vertexSource,1,99)==99,"missing QVM vertex IDs use the fallback index")
  vertexSource.vertexIds=[11,-1,13]
  count=count+require(sceneBatch.sourceVertexId(vertexSource,0,99)==11 and sceneBatch.sourceVertexId(vertexSource,1,99)==99,"QVM vertex IDs preserve valid slots and replace negative slots")
  count=count+require(not sceneBatch.depthHack(vertexSource) and sceneBatch.renderable(sceneMaterials.ResolvedTriangle(vertexSource,-1)),"default scene triangle remains visible outside the weapon depth range")
  catalog=catalogFor([sourceTriangle(1.0,white,white,0)],[]);prepared=sceneBatch.build(catalog);if prepared is error then return prepared end if
  firstBinding=catalog.triangles[0];sceneMaterials.refresh(catalog,1,[sourceTriangle(3.0,red,white,0)],[],[],336)
  count=count+require(firstBinding.triangle.positions[0][0]==3.0 and prepared.geometry.triangles[0].vertices[0].position[0]==1.0,"mutable material wrappers do not mutate a previously prepared view geometry")
  catalog.triangles[0]=sceneMaterials.ResolvedTriangle(sourceTriangle(7.0,red,[12,34,56,78],0),-1)
  refreshed=sceneBatch.refresh(prepared,catalog);if refreshed is error then return refreshed end if
  fresh=sceneBatch.build(catalog);if fresh is error then return fresh end if
  count=count+require(refreshed==prepared and refreshed.batch.base.data==fresh.batch.base.data,"static refresh reuses prepared storage with fresh-build byte parity")
  count=count+require(refreshed.geometry.triangles[0].vertices[0].position[0]==7.0 and refreshed.geometry.triangles[0].vertices[0].color==red and refreshed.geometry.triangles[0].vertices[0].entityColor==[12,34,56,78] and refreshed.geometry.triangles[0].vertices[0].entityTexCoord==[0.25,-0.125] and refreshed.geometry.triangles[0].vertices[0].shaderTime==1.0,"converted vertices update entity state in place")
  count=count+require(refreshed.geometry.triangles[0].vertices[0].lightmapUV==[0.1,0.2] and refreshed.geometry.triangles[0].lightmapIndex==3 and refreshed.geometry.triangles[0].fogIndex==2,"QVM batch retains inline BSP lightmap and fog coordinates")
  volume=playableFog.Fog("fog",[0.25,0.5,0.75],100.0,1.0/800.0,[[-10.0,-10.0,-10.0],[30.0,10.0,10.0]],[0.0,0.0,0.0,0.0],false);fogCatalog=playableFog.Catalog([void,void,volume],319,playableFog.textureImage())
  attached=sceneBatch.attachFog(refreshed,fogCatalog);count=count+require(attached==1 and refreshed.batch.fogBatch.commands.count==1 and refreshed.batch.fogBatch.fogIndexes==[2],"QVM inline BSP triangle reaches the final fog overlay")
  catalog.triangles[0]=sceneMaterials.ResolvedTriangle(sourceTriangle(8.0,red,[12,34,56,78],0),-1);refogged=sceneBatch.refresh(refreshed,catalog);if refogged is error then return refogged end if;attached=sceneBatch.attachFog(refogged,fogCatalog)
  count=count+require(attached==1 and refogged.batch.fogBatch.sourcePositions[0][0][0]==8.0,"refreshed QVM geometry rebuilds fog coordinates from the current frame")
  clearSource=sourceTriangle(9.0,red,white,0);clearSource.fogIndex=0;catalog.triangles[0]=sceneMaterials.ResolvedTriangle(clearSource,-1)
  cleared=sceneBatch.refresh(refogged,catalog);if cleared is error then return cleared end if;attached=sceneBatch.attachFog(cleared,fogCatalog)
  count=count+require(attached==0 and cleared.batch.fogBatch==void and cleared.batch.fogCatalog==void,"a scene leaving a fog volume drops its old overlay")

  image=materials.Image(1,1,bytes([255,255,255,255]))
  stage=materials.RuntimeStage(["fx"],[image],[336],0.0,[materials.UvMod("entitytranslate",0.0,0.0,0.0,0.0,0.0,0.0,shaderParser.blankWave())],materials.BLEND_ADD,materials.ALPHA_TEST_NONE,"texture","identitylighting",shaderParser.blankWave(),"identity",shaderParser.blankWave(),[255,255,255,255],false,false,false,false,256.0,[])
  material=sceneMaterials.Material(0,"fx","fx",image,336,[stage],[],false,3.0,false,false,0.0,0.0,false)
  dynamicCatalog=catalogFor([sourceTriangle(2.0,white,white,1)],[material]);dynamicPrepared=sceneBatch.build(dynamicCatalog);if dynamicPrepared is error then return dynamicPrepared end if
  dynamicCatalog.triangles[0]=sceneMaterials.ResolvedTriangle(sourceTriangle(9.0,red,[19,29,39,49],1),0)
  dynamicRefreshed=sceneBatch.refresh(dynamicPrepared,dynamicCatalog);if dynamicRefreshed is error then return dynamicRefreshed end if
  dynamicFresh=sceneBatch.build(dynamicCatalog);if dynamicFresh is error then return dynamicFresh end if
  count=count+require(len(dynamicRefreshed.batch.passes)==1 and dynamicRefreshed.batch.passes[0].commands.data==dynamicFresh.batch.passes[0].commands.data,"dynamic pass refresh has fresh-build byte parity")
  count=count+require(dynamicRefreshed.batch.passes[0].sourcePositions==dynamicFresh.batch.passes[0].sourcePositions and dynamicRefreshed.batch.passes[0].sourceColors==dynamicFresh.batch.passes[0].sourceColors and dynamicRefreshed.batch.passes[0].sourceEntityColors==dynamicFresh.batch.passes[0].sourceEntityColors and dynamicRefreshed.batch.passes[0].sourceEntityTexCoords==dynamicFresh.batch.passes[0].sourceEntityTexCoords and dynamicRefreshed.batch.passes[0].sourceShaderTimes==dynamicFresh.batch.passes[0].sourceShaderTimes,"dynamic pass source arrays stay synchronized")
  worldBatch.updatePass(dynamicRefreshed.batch.passes[0],3000);u=numeric.bitsFloat(numeric.readU32(dynamicRefreshed.batch.passes[0].commands.data,32));v=numeric.bitsFloat(numeric.readU32(dynamicRefreshed.batch.passes[0].commands.data,36))
  count=count+require(u==0.5 and v==0.75,"QVM entity texture translation reaches retained UVs with shader-time offset")
  // Interleave material IDs so a refresh must retain each stage's source
  // triangle order while keeping fog slots aligned with those same triangles.
  firstA=sourceTriangle(30.0,white,white,1);firstA.fogIndex=2
  middleB=sourceTriangle(31.0,white,white,1);middleB.fogIndex=2
  lastA=sourceTriangle(32.0,white,white,1);lastA.fogIndex=3
  twoStage=sceneMaterials.Material(0,"twoStage","twoStage",image,336,[stage,stage],[],false,3.0,false,false,0.0,0.0,false)
  otherStage=sceneMaterials.Material(1,"otherStage","otherStage",image,336,[stage],[],false,3.0,false,false,0.0,0.0,false)
  interleaved=catalogFor([firstA,middleB,lastA],[twoStage,otherStage]);interleaved.triangles[1]=sceneMaterials.ResolvedTriangle(middleB,1)
  interleavedPrepared=sceneBatch.build(interleaved);if interleavedPrepared is error then return interleavedPrepared end if
  retainedFirstPass=interleavedPrepared.batch.passes[0]
  firstA=sourceTriangle(40.0,red,white,1);firstA.fogIndex=2
  middleB=sourceTriangle(41.0,red,white,1);middleB.fogIndex=2
  lastA=sourceTriangle(42.0,red,white,1);lastA.fogIndex=3
  interleaved.triangles=[sceneMaterials.ResolvedTriangle(firstA,0),sceneMaterials.ResolvedTriangle(middleB,1),sceneMaterials.ResolvedTriangle(lastA,0)]
  interleavedRefreshed=sceneBatch.refresh(interleavedPrepared,interleaved);if interleavedRefreshed is error then return interleavedRefreshed end if
  interleavedFresh=sceneBatch.build(interleaved);if interleavedFresh is error then return interleavedFresh end if
  count=count+require(interleavedRefreshed==interleavedPrepared and interleavedRefreshed.batch.passes[0]==retainedFirstPass and len(interleavedRefreshed.batch.passes)==3 and interleavedRefreshed.batch.passes[0].textureIndex==0 and interleavedRefreshed.batch.passes[1].textureIndex==0 and interleavedRefreshed.batch.passes[2].textureIndex==1 and interleavedRefreshed.batch.passes[0].sourcePositions[0][0][0]==40.0 and interleavedRefreshed.batch.passes[0].sourcePositions[1][0][0]==42.0 and interleavedRefreshed.batch.passes[2].sourcePositions[0][0][0]==41.0,"interleaved material stages preserve stable source order on retained refresh")
  count=count+require(interleavedRefreshed.batch.passes[0].commands.data==interleavedFresh.batch.passes[0].commands.data and interleavedRefreshed.batch.passes[1].commands.data==interleavedFresh.batch.passes[1].commands.data and interleavedRefreshed.batch.passes[2].commands.data==interleavedFresh.batch.passes[2].commands.data,"all interleaved stage commands match a fresh build")
  interleavedFog=playableFog.Catalog([void,void,volume,volume],319,playableFog.textureImage())
  fogCount=sceneBatch.attachFog(interleavedRefreshed,interleavedFog);if fogCount is error then return fogCount end if
  count=count+require(interleavedRefreshed.batch.passes[0].fogIndexes==[2,3] and interleavedRefreshed.batch.passes[1].fogIndexes==[2,3] and interleavedRefreshed.batch.passes[2].fogIndexes==[2],"interleaved and repeated shader stages receive fog in source order")
  identity=[[1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,1.0]];brushBounds=[[-1.0,-1.0,-1.0],[1.0,1.0,1.0]];brushTriangle=sourceTriangle(4.0,white,white,1);brushTriangle.dynamicLight=true;brushTriangle.dynamicLightOrigin=[4.0,0.0,0.0];brushTriangle.dynamicLightAxis=identity;brushTriangle.dynamicLightBounds=brushBounds;brushCatalog=catalogFor([brushTriangle,sourceTriangle(5.0,white,white,1)],[material]);brushPrepared=sceneBatch.build(brushCatalog);if brushPrepared is error then return brushPrepared end if;lightCatalog=dynamicLights.createCatalog(318);attached=sceneBatch.attachDynamicLights(brushPrepared,brushCatalog,lightCatalog)
  count=count+require(attached==1 and len(brushPrepared.dynamicGeometry.triangles)==1 and len(brushPrepared.batch.dlightBatch.triangles)==1 and brushPrepared.batch.dlightBatch.origins[0]==[4.0,0.0,0.0],"only inline BSP geometry enters the oriented R_DlightBmodel overlay")
  count=count+require(brushPrepared.dynamicGeometry.triangles[0].vertices==brushPrepared.geometry.triangles[0].vertices,"light pass shares current converted vertices")
  movedBrush=sourceTriangle(6.0,white,white,1);movedBrush.dynamicLight=true;movedBrush.dynamicLightOrigin=[6.0,0.0,0.0];movedBrush.dynamicLightAxis=identity;movedBrush.dynamicLightBounds=brushBounds;brushCatalog.triangles[0]=sceneMaterials.ResolvedTriangle(movedBrush,0);brushRefreshed=sceneBatch.refresh(brushPrepared,brushCatalog);if brushRefreshed is error then return brushRefreshed end if;attached=sceneBatch.attachDynamicLights(brushRefreshed,brushCatalog,lightCatalog)
  count=count+require(attached==1 and brushRefreshed.batch.dlightBatch.triangles[0].vertices[0].position[0]==6.0 and brushRefreshed.batch.dlightBatch.origins[0]==[6.0,0.0,0.0],"moving brush refreshes projected geometry and local-light orientation")
  count=count+require(brushRefreshed.dynamicGeometry.triangles[0].vertices==brushRefreshed.geometry.triangles[0].vertices,"light receiver sees the refreshed regular-pass vertices")
  projected=dynamicLights.update(brushRefreshed.batch.dlightBatch,lightCatalog,dynamicLights.Light([6.0,0.0,0.0],8.0,[1.0,0.5,0.25],false));count=count+require(projected==1 and brushRefreshed.batch.dlightBatch.commands.count==1,"retained brush geometry produces a projected dynamic-light draw")
  brushCatalog.triangles[0]=sceneMaterials.ResolvedTriangle(sourceTriangle(7.0,white,white,1),0)
  unlitBrush=sceneBatch.refresh(brushRefreshed,brushCatalog);if unlitBrush is error then return unlitBrush end if;attached=sceneBatch.attachDynamicLights(unlitBrush,brushCatalog,lightCatalog)
  count=count+require(attached==0 and unlitBrush.batch.dlightBatch==void and unlitBrush.batch.dlightCatalog==void,"a view without receiving brush geometry clears stale projected lights")
  movedReceiver=sourceTriangle(22.0,white,white,1);movedReceiver.dynamicLight=true;movedReceiver.dynamicLightOrigin=[22.0,0.0,0.0];movedReceiver.dynamicLightAxis=identity;movedReceiver.dynamicLightBounds=brushBounds
  receiverCatalog=catalogFor([brushTriangle,sourceTriangle(21.0,white,white,1)],[material]);receiverPrepared=sceneBatch.build(receiverCatalog);if receiverPrepared is error then return receiverPrepared end if
  receiverCatalog.triangles[0]=sceneMaterials.ResolvedTriangle(sourceTriangle(20.0,white,white,1),0);receiverCatalog.triangles[1]=sceneMaterials.ResolvedTriangle(movedReceiver,0)
  receiverRefreshed=sceneBatch.refresh(receiverPrepared,receiverCatalog);if receiverRefreshed is error then return receiverRefreshed end if
  receiverFresh=sceneBatch.build(receiverCatalog);if receiverFresh is error then return receiverFresh end if
  count=count+require(receiverRefreshed.dynamicGeometry.triangleCount==1 and receiverRefreshed.dynamicGeometry.triangles[0].vertices==receiverRefreshed.geometry.triangles[1].vertices and receiverRefreshed.dynamicGeometry.triangles[0].triangleIndex==0 and receiverRefreshed.geometry.triangles[1].triangleIndex==1 and receiverRefreshed.dynamicGeometry.triangles[0].vertices[0].position==[22.0,0.0,0.0] and receiverRefreshed.dynamicGeometry.triangles[0].vertices[0].position==receiverFresh.dynamicGeometry.triangles[0].vertices[0].position,"light receiver moving to another regular triangle does not retain stale vertex references")

  depthCatalog=catalogFor([sourceTriangle(10.0,white,white,0),sourceTriangleFx(11.0,white,white,0,8)],[]);depthPrepared=sceneBatch.build(depthCatalog);if depthPrepared is error then return depthPrepared end if
  count=count+require(depthPrepared.geometry.triangleCount==1 and depthPrepared.depthHackGeometry.triangleCount==1,"RF_DEPTHHACK geometry is isolated for the compressed viewmodel depth range")
  count=count+require(depthPrepared.geometry.triangles[0].vertices[0].position[0]==10.0 and depthPrepared.depthHackGeometry.triangles[0].vertices[0].position[0]==11.0,"normal and depth-hack batches retain their source geometry")
  depthCatalog.triangles[0]=sceneMaterials.ResolvedTriangle(sourceTriangleFx(12.0,red,white,0,8),-1);depthCatalog.triangles[1]=sceneMaterials.ResolvedTriangle(sourceTriangle(13.0,red,white,0),-1)
  depthRefreshed=sceneBatch.refresh(depthPrepared,depthCatalog);if depthRefreshed is error then return depthRefreshed end if
  count=count+require(depthRefreshed.geometry.triangles[0].vertices[0].position[0]==13.0 and depthRefreshed.depthHackGeometry.triangles[0].vertices[0].position[0]==12.0,"refresh follows renderfx changes without mixing depth ranges")

  // Changing weapon topology must leave the independently drawable world group reusable.
  retainedBase=depthRefreshed.batch.base;retainedVertex=depthRefreshed.geometry.triangles[0].vertices[0]
  extraWeapon=sourceTriangleFx(18.0,white,white,0,8);extraWeapon.vertexIds=[91,-1,93]
  grownCatalog=catalogFor([extraWeapon,sourceTriangle(17.0,white,white,0),sourceTriangleFx(16.0,red,white,0,8)],[])
  grown=sceneBatch.refresh(depthRefreshed,grownCatalog);if grown is error then return grown end if
  grownFresh=sceneBatch.build(grownCatalog);if grownFresh is error then return grownFresh end if
  count=count+require(retainedVertex.position[0]==17.0 and retainedBase.data==grownFresh.batch.base.data,"regular vertex and draw commands are updated in place when only weapon topology grows")
  count=count+require(grown.geometry.triangles[0].vertices[0].sourceIndex==94 and grown.depthHackGeometry.triangles[0].vertices[1].sourceIndex==95 and grown.depthHackBatch.base.data==grownFresh.depthHackBatch.base.data,"fresh and retained depth geometry use stable fallback IDs and identical commands")
  grownCatalog.triangles=[grownCatalog.triangles[2]]
  shrunk=sceneBatch.refresh(grown,grownCatalog);if shrunk is error then return shrunk end if
  shrunkFresh=sceneBatch.build(grownCatalog);if shrunkFresh is error then return shrunkFresh end if
  count=count+require(shrunk.batch.base.count==0 and shrunk.depthHackBatch.base.count==1 and shrunk.depthHackBatch.base.data==shrunkFresh.depthHackBatch.base.data,"removed geometry and stale commands disappear when regular and weapon groups shrink")
  movedBrush.dynamicLight=false;unlit=sceneBatch.refresh(brushPrepared,brushCatalog);if unlit is error then return unlit end if
  attached=sceneBatch.attachDynamicLights(unlit,brushCatalog,lightCatalog)
  count=count+require(attached==0 and unlit.dynamicGeometry.triangleCount==0 and unlit.batch.dlightBatch==void,"removing the last light receiver clears its oriented overlay")
  rejectedShadow=sourceTriangle(14.0,white,white,0);rejectedShadow.shaderName=sceneBatch.PROJECTION_SHADOW_SHADER;shadowPolicy=catalogFor([sourceTriangle(13.0,white,white,0),rejectedShadow],[]);shadowPrepared=sceneBatch.build(shadowPolicy);if shadowPrepared is error then return shadowPrepared end if
  count=count+require(shadowPrepared.geometry.triangleCount==1 and shadowPrepared.geometry.triangles[0].vertices[0].position[0]==13.0,"material-rejected projection shadow is omitted instead of rendered as fallback geometry")

  opaqueSource=sourceTriangle(15.0,white,white,1);opaqueSource.fogIndex= -1;shadowSide=sceneGeometry.ShadowTriangle([[15.0,0.0,0.0],[15.0,0.0,-512.0],[15.0,1.0,0.0]],0,0);shadowScene=sceneGeometry.Geometry([],0,1,0,0,0,0,3,3,[],0,[shadowSide],1,void)
  opaqueCatalog=catalogFor([opaqueSource],[material]);stencilPrepared=sceneBatch.buildWithGeometry(opaqueCatalog,shadowScene);if stencilPrepared is error then return stencilPrepared end if
  count=count+require(stencilPrepared.shadowCount==1 and stencilPrepared.shadowBatch.count==1,"opaque unfogged MD3 surfaces reach the retained stencil batch")
  opaqueCatalog.materials[0].sort=9.0;stencilRefreshed=sceneBatch.refreshWithGeometry(stencilPrepared,opaqueCatalog,shadowScene);if stencilRefreshed is error then return stencilRefreshed end if
  count=count+require(stencilRefreshed.shadowCount==0 and stencilRefreshed.shadowBatch==void,"blended MD3 surfaces reject stencil shadows like R_AddMD3Surfaces")
  foggedSource=sourceTriangle(16.0,white,white,1);foggedCatalog=catalogFor([foggedSource],[material]);foggedPrepared=sceneBatch.buildWithGeometry(foggedCatalog,shadowScene);if foggedPrepared is error then return foggedPrepared end if
  count=count+require(foggedPrepared.shadowCount==0,"fogged MD3 surfaces do not enter the stencil volume batch")
  material.sort=3.0;foggedSource.entityIndex=1
  mixedCatalog=catalogFor([opaqueSource,foggedSource],[material]);foggedSide=sceneGeometry.ShadowTriangle([[16.0,0.0,0.0],[16.0,0.0,-512.0],[16.0,1.0,0.0]],1,0)
  mixedScene=sceneGeometry.Geometry([],0,2,0,0,0,0,6,6,[],0,[shadowSide,foggedSide],2,void)
  mixedPrepared=sceneBatch.buildWithGeometry(mixedCatalog,mixedScene);if mixedPrepared is error then return mixedPrepared end if
  count=count+require(mixedPrepared.shadowCount==1 and mixedPrepared.shadowBatch.count==1,"shadow policy lookup keeps opaque and fogged entities with the same surface number distinct")

  larger=catalogFor([sourceTriangle(3.0,white,white,0),sourceTriangle(4.0,white,white,0)],[]);rebuilt=sceneBatch.refresh(refreshed,larger);if rebuilt is error then return rebuilt end if
  count=count+require(rebuilt.batch.base.capacity==2 and rebuilt.batch.base.count==2,"topology growth allocates a large enough draw buffer")
  print("PASS: "+str(count)+" QVM scene batch contracts");return 0
end function
