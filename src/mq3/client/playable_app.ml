// SPDX-License-Identifier: GPL-2.0-or-later
// Interactive MiniQuake3 vertical slice with textured BSP and retail MD3 assets.
package mq3.client.playable_app

import mq3.client.playable_viewer as viewer
import mq3.client.playable_menu as menu
import mq3.client.playable_hud as hud
import mq3.client.playable_movement as playableMovement
import mq3.client.playable_items as playableItems
import mq3.client.playable_weapon as playableWeapon
import mq3.client.playable_weapon_inventory as weaponInventory
import mq3.client.playable_shotgun as playableShotgun
import mq3.client.playable_effects as effects
import mq3.client.playable_targets as playableTargets
import mq3.client.playable_target_render as targetRender
import mq3.client.playable_combat_view as combatView
import mq3.client.playable_player as playablePlayer
import mq3.client.playable_enemy_ai as enemyAi
import mq3.client.playable_enemy_events as enemyEvents
import mq3.client.playable_enemy_movement as enemyMovement
import mq3.client.playable_enemy_hitscan as enemyHitscan
import mq3.client.playable_player_projectiles as playerProjectiles
import mq3.client.playable_projectile_view as projectileView
import mq3.client.playable_projectile_models as projectileModels
import mq3.client.playable_projectile_fx as projectileFx
import mq3.client.playable_marks as playableMarks
import mq3.client.playable_player_shadows as playerShadows
import mq3.client.playable_explosions as playableExplosions
import mq3.client.playable_sky as playableSky
import mq3.client.playable_muzzle_flash as muzzleFlash
import mq3.client.playable_weapon_barrel as weaponBarrel
import mq3.client.playable_match as playableMatch
import mq3.client.playable_weapon_sounds as weaponSounds
import mq3.client.playable_ambient_sounds as ambientSounds
import mq3.client.playable_spatial_ambient as spatialAmbient
import mq3.client.playable_item_models as itemModels
import mq3.client.playable_viewmodel as viewmodel
import mq3.client.playable_fps_title as fpsTitle
import mq3.client.baseq3_hud as baseHud
import mq3.client.baseq3_match_display as baseMatchDisplay
import mq3.client.cgame_info as cgameInfo
import mq3.platform.playable_window as window
import mq3.platform.playable_audio as audio
import mq3.platform.playable_multitexture as multitexture
import mq3.renderer.bsp_preview as preview
import mq3.renderer.bsp_render_data as renderData
import mq3.renderer.world_surface_selection as worldSelection
import mq3.renderer.playable_fog as playableFog
import mq3.renderer.playable_dynamic_lights as dynamicLights
import mq3.renderer.playable_light_grid as playableLightGrid
import mq3.renderer.playable_world_batch as playableWorldBatch
import mq3.renderer.playable_materials as materials
import mq3.renderer.player_model_assembly as playerAssembly
import mq3.renderer.player_skins as playerSkins
import mq3.renderer.player_render_cache as playerCache
import mq3.format.bsp as bsp
import mq3.format.pk3 as pk3
import mq3.format.md3 as md3
import mq3.format.player_animation as playerAnimation
import mq3.audio.wav as wav
import mq3.collision.world as collision
import mq3.compat.numeric as numeric
import mq3.compat.textnumbers as textnumbers
import mq3.shared.math as qmath
import std.time as time

// Baseq3's virtual screen and default cg_fov are 640x480 and 90 degrees.
// Using them directly avoids HUD/aspect distortion and lowers software fill cost.
const WIDTH=640
/// Default render-target height used by the native playable preview.
const HEIGHT=480
/// Horizontal preview-camera field of view in degrees.
const HORIZONTAL_FOV=90.0
/// Capacity limit for the lines collection or bounded storage used by this client module.
const MAX_LINES=0
/// Number of rendered frames between periodic world-selection updates.
// Re-evaluate visibility each frame; prepareCachedRetained reuses the already
// flattened geometry while the selected face order stays unchanged.
const WORLD_SELECTION_INTERVAL=1
/// Number of texture slots reserved for the world's BSP lightmaps.
const LIGHTMAP_SLOTS=playableWorldBatch.MAX_BSP_LIGHTMAPS
/// Texture-cache slot or starting slot reserved for the player rendering resources.
const PLAYER_TEXTURE_FIRST_SLOT=LIGHTMAP_SLOTS+272
/// Maximum triangle budget allocated to one animated player-model surface.
const PLAYER_TRIANGLES_PER_SURFACE=8192
/// Capacity limit for the detailed player models collection or bounded storage used by this client
/// module.
const MAX_DETAILED_PLAYER_MODELS=5
/// Capacity limit for the target weapon triangles collection or bounded storage used by this client
/// module.
const MAX_TARGET_WEAPON_TRIANGLES=512
/// Capacity limit for the native texture slots collection or bounded storage used by this client
/// module.
const MAX_NATIVE_TEXTURE_SLOTS=PLAYER_TEXTURE_FIRST_SLOT+176
/// Capacity limit for the item models collection or bounded storage used by this client module.
const MAX_ITEM_MODELS=48
/// Capacity limit for the item textures collection or bounded storage used by this client module.
const MAX_ITEM_TEXTURES=64
/// Capacity limit for the visible items collection or bounded storage used by this client module.
const MAX_VISIBLE_ITEMS=24
/// Capacity limit for the item triangles collection or bounded storage used by this client module.
const MAX_ITEM_TRIANGLES=5000
/// Capacity limit for the triangles per item collection or bounded storage used by this client module.
const MAX_TRIANGLES_PER_ITEM=512
/// Capacity limit for the viewmodel triangles collection or bounded storage used by this client module.
const MAX_VIEWMODEL_TRIANGLES=2048
// The optimized indexed-MD3 path keeps stock bob/spin transforms affordable
// at render cadence instead of visibly stepping the pickup animation.
const ITEM_POSE_INTERVAL=1
/// Capacity limit for the projectile textures collection or bounded storage used by this client module.
const MAX_PROJECTILE_TEXTURES=8
/// Capacity limit for the projectile triangles collection or bounded storage used by this client
/// module.
const MAX_PROJECTILE_TRIANGLES=1024
/// Capacity limit for the triangles per projectile collection or bounded storage used by this client
/// module.
const MAX_TRIANGLES_PER_PROJECTILE=256

/// Stores playable app player texture record, including `part`, `surface`, `imageName`, `image`, `slot`.
struct PlayerTexture
  /// When constructing this record, `appendSkinTextures` supplies `part` for this member.
  part
  /// When constructing this record, `appendSkinTextures` supplies `binding.surface` for this member.
  surface
  /// Virtual image path associated with a loaded player-model texture slot.
  imageName
  /// When constructing this record, `appendSkinTextures` supplies `binding.image` for this member.
  image
  /// Texture or media-cache slot assigned to this asset for renderer submission.
  slot
end struct
/// Stores playable app player skin set record, including `lower`, `upper`, `head`.
struct PlayerSkinSet
  /// When constructing this record, `archivePlayerAssets` supplies `lowerSkin` for this member.
  lower
  /// When constructing this record, `archivePlayerAssets` supplies `upperSkin` for this member.
  upper
  /// When constructing this record, `archivePlayerAssets` supplies `headSkin` for this member.
  head
end struct
/// Stores playable app player model assets record, including `models`, `animation`, `textures`, `cache`, `barrelStates`.
struct PlayerModelAssets
  /// When constructing this record, `archivePlayerAssets` supplies `modelSet` for this member.
  models
  /// Animation description supplying frame ranges and playback timing.
  animation
  /// When constructing this record, `archivePlayerAssets` supplies `textures` for this member.
  textures
  /// When constructing this record, `archivePlayerAssets` supplies `cache` for this member.
  cache
  /// When constructing this record, `archivePlayerAssets` supplies `barrelStates` for this member.
  barrelStates
end struct
/// Stores playable app render runtime record, including `lightGrid`, `collisionWorld`, `shadowCatalog`.
struct RenderRuntime
  /// When constructing this record, `runLimited` supplies `lightGrid` for this member.
  lightGrid
  /// When constructing this record, `runLimited` supplies `world` for this member.
  collisionWorld
  /// When constructing this record, `runLimited` supplies an absent (`void`) value for this member.
  shadowCatalog
end struct

/// Evaluates playable app `captureEnemyPositions` and returns `result` according to its guard/selection conditions.
/// @param targetState Record read through `targetState.targets`.
function captureEnemyPositions(targetState)
  result=[]
  for each target in targetState.targets result=result+[[[target.origin[0],target.origin[1],target.origin[2]],target.alive]] end for
  return result
end function

/// Evaluates playable app `restoreEnemyPositions` and returns `void` according to its guard/selection conditions.
/// @param targetState Record read through `targetState.targets`.
/// @param previous Sequence read at `previous[index]`.
function restoreEnemyPositions(targetState,previous)
  for index=0 to len(targetState.targets)-1
    target=targetState.targets[index]
    if previous[index][1] then target.origin=previous[index][0]
    else if target.alive then target.origin=[target.spawnOrigin[0],target.spawnOrigin[1],target.spawnOrigin[2]] end if
  end for
  return void
end function

/// Calls `mq3.client.playable_enemy_movement.moveTarget` from playable app `collideEnemyPositions`.
/// @param world world record passed to the playable app helper calls.
/// @param targetState Record read through `targetState.targets`.
/// @param previous Sequence read at `previous[index]`.
function collideEnemyPositions(world,targetState,previous)
  for index=0 to len(targetState.targets)-1
    target=targetState.targets[index]
    if target.alive then
      origin=previous[index][0]
      if not previous[index][1] then origin=[target.spawnOrigin[0],target.spawnOrigin[1],target.spawnOrigin[2]] end if
      desired=[target.origin[0]-origin[0],target.origin[1]-origin[1],target.origin[2]-origin[2]]
      target.origin=[origin[0],origin[1],origin[2]]
      moved=enemyMovement.moveTarget(world,target,desired);if moved is error then return moved end if
    end if
  end for
  return void
end function

/// Evaluates playable app `field` and returns `pair[1]`, `""` according to its guard/selection conditions.
/// @param fields Value used by `for each pair in fields`.
/// @param key Key or control identifier used to select the corresponding playable app entry.
function field(fields,key)
  for each pair in fields
    if pair[0]==key then return pair[1] end if
  end for
  return ""
end function

/// Calls `mq3.format.bsp.entities`, `mq3.client.playable_app.field`, `mq3.compat.textnumbers.vector` and additional helpers from playable app `startPose`. The final path returns `[[0.0,0.0,64.0],0.0]`.
/// @param map map record passed to the playable app helper calls.
function startPose(map)
  entities=bsp.entities(map);if entities is error then return entities end if
  for each entity in entities
    classname=field(entity,"classname")
    if classname=="info_player_deathmatch" or classname=="info_player_start" then
      parsed=textnumbers.vector(field(entity,"origin"),[0.0,0.0,64.0])
      if parsed[0]==3 then
        origin=parsed[1];origin[2]=origin[2]+48.0
        angle=field(entity,"angle");yaw=0.0;if angle!="" then yaw=toNumber(angle) end if
        return [origin,yaw]
      end if
    end if
  end for
  return [[0.0,0.0,64.0],0.0]
end function

/// Computes `(vertex.color[0]+vertex.color[1]+vertex.color[2])/(255.0*3.0)` for playable app `vertexLight`.
/// @param vertex Record read through `vertex.color`.
function vertexLight(vertex)
  return (vertex.color[0]+vertex.color[1]+vertex.color[2])/(255.0*3.0)
end function

/// Calls `mq3.format.pk3.read`, `mq3.audio.wav.decode` from playable app `archiveSound`. The final path returns `sound`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param name Name used to select or register the corresponding playable app resource.
function archiveSound(archive,name)
  if archive==void then return void end if
  data=try(pk3.read(archive,name));if data is error then return void end if
  sound=try(wav.decode(data));if sound is error then return void end if
  return sound
end function

/// Evaluates playable app `trailFor` and returns `trail`, `void` according to its guard/selection conditions.
/// @param trails Value used by `for each trail in trails if trail.projectileId==projectileId then return trail end if end for`.
/// @param projectileId Value used by `for each trail in trails if trail.projectileId==projectileId then return trail end if end for`.
function trailFor(trails,projectileId)
  for each trail in trails if trail.projectileId==projectileId then return trail end if end for
  return void
end function

/// Calls `mq3.client.playable_projectile_view.alive`, `mq3.client.playable_projectile_view.flying`, `mq3.client.playable_app.trailFor` and additional helpers from playable app `projectileSnapshots`. The final path returns `result`.
/// @param previous Value used by `for each value in previous`.
/// @param state Record read through `state.trails`, `state.projectiles`, `state.impacts`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function projectileSnapshots(previous,state,now)
  result=[]
  for each value in previous
    if value.entityId<1000000 and value.state==projectileView.STATE_IMPACT and projectileView.alive(value,now) then result=result+[value] end if
  end for
  for each trail in state.trails
    result=result+[projectileView.flying(trail.projectileId,projectileView.STYLE_PLASMA,trail.start,trail.endPoint,trail.toTime)]
  end for
  for each projectile in state.projectiles
    if trailFor(state.trails,projectile.id)==void then
      result=result+[projectileView.flying(projectile.id,projectileView.STYLE_PLASMA,projectile.origin,projectile.origin,now)]
    end if
  end for
  for each impact in state.impacts
    if impact.kind!="expired" then result=result+[projectileView.retailImpact(impact.projectileId,projectileView.STYLE_PLASMA,impact.point,impact.normal,impact.at)] end if
  end for
  return result
end function

/// Calls `mq3.client.playable_projectile_view.alive`, `mq3.client.playable_projectile_view.flying`, `mq3.client.playable_app.trailFor` and additional helpers from playable app `playerProjectileSnapshots`. The final path returns `result`.
/// @param previous Value used by `for each value in previous`.
/// @param state Record read through `state.trails`, `state.projectiles`, `state.impacts`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function playerProjectileSnapshots(previous,state,now)
  result=[]
  for each value in previous
    if value.entityId>=1000000 and value.state==projectileView.STATE_IMPACT and projectileView.alive(value,now) then result=result+[value] end if
  end for
  for each trail in state.trails
    result=result+[projectileView.flying(1000000+trail.projectileId,trail.style,trail.start,trail.endPoint,trail.toTime)]
  end for
  for each projectile in state.projectiles
    if trailFor(state.trails,projectile.id)==void then
      result=result+[projectileView.flying(1000000+projectile.id,projectile.profile.style,projectile.origin,projectile.origin,now)]
    end if
  end for
  for each impact in state.impacts
    if impact.kind!="expired" then result=result+[projectileView.retailImpact(1000000+impact.projectileId,impact.style,impact.point,impact.normal,impact.at)] end if
  end for
  return result
end function

/// Computes `classname=="weapon_rocketlauncher" or classname=="weapon_plasmagun" or classname=="weapon_grenadelauncher" or classname=="weapon_bfg"` for playable app `isPlayerProjectile`.
/// @param classname Value used by `return classname=="weapon_rocketlauncher" or classname=="weapon_plasmagun" or classname=="weapon_grenadelauncher" or classname=="weapon_bfg"`.
function isPlayerProjectile(classname)
  return classname=="weapon_rocketlauncher" or classname=="weapon_plasmagun" or classname=="weapon_grenadelauncher" or classname=="weapon_bfg"
end function

/// Calls `mq3.format.pk3.read`, `mq3.format.md3.load`, `mq3.format.md3.renderTriangles` from playable app `archiveModel`. The final path returns `result`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param name Name used to select or register the corresponding playable app resource.
/// @param maxTriangles Upper bound on emitted render triangles.
function archiveModel(archive,name,maxTriangles)
  if archive==void then return [] end if
  data=try(pk3.read(archive,name));if data is error then return [] end if
  model=try(md3.load(data));if model is error then return [] end if
  result=try(md3.renderTriangles(model,0,0,0,0.0,maxTriangles));if result is error then return [] end if
  return result
end function

/// Calls `mq3.format.pk3.read` from playable app `archiveBytes`. The final path returns `data`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param name Name used to select or register the corresponding playable app resource.
function archiveBytes(archive,name)
  if archive==void then return void end if
  data=try(pk3.read(archive,name));if data is error then return void end if
  return data
end function

/// Calls `stringEqualsIgnoreCaseAscii` from playable app `textureSlotForName`. The final path returns `-1`.
/// @param textures Value used by `for each texture in textures if stringEqualsIgnoreCaseAscii(texture.imageName,name) then return texture.slot end if end for`.
/// @param name Name used to select or register the corresponding playable app resource.
function textureSlotForName(textures,name)
  for each texture in textures if stringEqualsIgnoreCaseAscii(texture.imageName,name) then return texture.slot end if end for
  return -1
end function

/// Evaluates playable app `nextPlayerTextureSlot` and returns `slot` according to its guard/selection conditions.
/// @param textures Value used by `for each texture in textures if texture.slot>=slot then slot=texture.slot+1 end if end for`.
function nextPlayerTextureSlot(textures)
  slot=PLAYER_TEXTURE_FIRST_SLOT
  for each texture in textures if texture.slot>=slot then slot=texture.slot+1 end if end for
  return slot
end function

/// Calls `mq3.client.playable_weapon_barrel.classnames`, `stringEqualsIgnoreCaseAscii`, `mq3.client.playable_muzzle_flash.classnames` from playable app `itemClassnames`. The final path returns `result`.
/// @param items Value used by `for each value in items`.
function itemClassnames(items)
  // The machinegun also supplies the first-person view model, even on maps
  // which do not place a machinegun pickup.
  result=["weapon_gauntlet","weapon_machinegun"]
  // Attachment models are required by the first-person path and must remain
  // ahead of optional map assets when a catalog budget is reached.
  for each name in weaponBarrel.classnames()
    found=false;for each existing in result if stringEqualsIgnoreCaseAscii(existing,name) then found=true end if end for
    if not found then result=result+[name] end if
  end for
  for each value in items
    found=false;for each name in result if stringEqualsIgnoreCaseAscii(name,value.classname) then found=true end if end for
    if not found then result=result+[value.classname] end if
  end for
  for each name in muzzleFlash.classnames()
    found=false;for each existing in result if stringEqualsIgnoreCaseAscii(existing,name) then found=true end if end for
    if not found then result=result+[name] end if
  end for
  return result
end function

/// Evaluates playable app `firstFreeModelTexture` and returns `slot` according to its guard/selection conditions.
/// @param modelAssets Loaded model resources used by the rendering operation. Record read through `modelAssets.textures`.
function firstFreeModelTexture(modelAssets)
  slot=PLAYER_TEXTURE_FIRST_SLOT
  if modelAssets!=void then for each texture in modelAssets.textures if texture.slot>=slot then slot=texture.slot+1 end if end for end if
  return slot
end function

/// Calls `mq3.client.playable_app.firstFreeModelTexture` from playable app `firstFreeHudTexture`. The final path returns `slot`.
/// @param modelAssets Loaded model resources used by the rendering operation.
/// @param itemCatalog Item definitions and associated render resources. Record read through `itemCatalog.textures`.
function firstFreeHudTexture(modelAssets,itemCatalog)
  slot=firstFreeModelTexture(modelAssets)
  if itemCatalog!=void then for each texture in itemCatalog.textures if texture.slot>=slot then slot=texture.slot+1 end if end for end if
  return slot
end function

/// Calls `mq3.client.playable_app.firstFreeHudTexture` from playable app `firstFreeMenuTexture`. The final path returns `slot`.
/// @param modelAssets Loaded model resources used by the rendering operation.
/// @param itemCatalog Item definitions and associated render resources.
/// @param baseHudCatalog Record read through `baseHudCatalog.firstTextureSlot`, `baseHudCatalog.textureCount`.
function firstFreeMenuTexture(modelAssets,itemCatalog,baseHudCatalog)
  slot=firstFreeHudTexture(modelAssets,itemCatalog)
  if baseHudCatalog!=void and baseHudCatalog.firstTextureSlot+baseHudCatalog.textureCount>slot then slot=baseHudCatalog.firstTextureSlot+baseHudCatalog.textureCount end if
  return slot
end function

/// Evaluates playable app `pickupName` and returns `"5 HEALTH"`, `"25 HEALTH"`, `"50 HEALTH"` and additional values according to its guard/selection conditions.
/// @param classname Value used by `if classname=="item_health_small" then return "5 HEALTH" end if`.
function pickupName(classname)
  if classname=="item_health_small" then return "5 HEALTH" end if
  if classname=="item_health" then return "25 HEALTH" end if
  if classname=="item_health_large" then return "50 HEALTH" end if
  if classname=="item_health_mega" then return "MEGA HEALTH" end if
  if classname=="item_armor_shard" then return "ARMOR SHARD" end if
  if classname=="item_armor_combat" then return "YELLOW ARMOR" end if
  if classname=="item_armor_body" then return "RED ARMOR" end if
  if classname=="weapon_gauntlet" then return "GAUNTLET" end if
  if classname=="weapon_machinegun" then return "MACHINEGUN" end if
  if classname=="weapon_shotgun" then return "SHOTGUN" end if
  if classname=="weapon_rocketlauncher" then return "ROCKET LAUNCHER" end if
  if classname=="weapon_lightning" then return "LIGHTNING GUN" end if
  if classname=="weapon_plasmagun" then return "PLASMA GUN" end if
  if classname=="weapon_railgun" then return "RAILGUN" end if
  return classname
end function

/// Calls `mq3.platform.playable_window.keyDown` from playable app `digitWeaponDown`. The final path returns `0`.
function digitWeaponDown()
  if window.keyDown(window.VK_1) then return 1 end if
  if window.keyDown(window.VK_2) then return 2 end if
  if window.keyDown(window.VK_3) then return 3 end if
  if window.keyDown(window.VK_4) then return 4 end if
  if window.keyDown(window.VK_5) then return 5 end if
  if window.keyDown(window.VK_6) then return 6 end if
  if window.keyDown(window.VK_7) then return 7 end if
  if window.keyDown(window.VK_8) then return 8 end if
  if window.keyDown(window.VK_9) then return 9 end if
  return 0
end function

/// Updates `weaponState.ammo`, `playerState.weapon`, `playerState.ammo`, `itemState.stats.weapon` and additional values during playable app `applySelectedWeapon`.
/// @param inventoryState Record read through `inventoryState.selectedWeapon`.
/// @param weaponState Mutable playable app record/storage; this routine assigns `weaponState.ammo`.
/// @param playerState Mutable playable app record/storage; this routine assigns `playerState.weapon`, `playerState.ammo`.
/// @param itemState Mutable playable app record/storage; this routine assigns `itemState.stats.weapon`, `itemState.stats.ammo`.
/// @param combatState Mutable playable app record/storage; this routine assigns `combatState.weaponName`.
function applySelectedWeapon(inventoryState,weaponState,playerState,itemState,combatState)
  selectedDef=weaponInventory.weaponDefinition(inventoryState.selectedWeapon)
  if selectedDef==void then return error(749,"selected weapon definition missing") end if
  configured=playableWeapon.configure(weaponState,selectedDef.classname);if configured is error then return configured end if
  selectedAmmo=weaponInventory.ammoFor(inventoryState,inventoryState.selectedWeapon);if selectedAmmo is error then return selectedAmmo end if
  weaponState.ammo=selectedAmmo
  playerState.weapon=selectedDef.classname;playerState.ammo=selectedAmmo
  itemState.stats.weapon=selectedDef.classname;itemState.stats.ammo=selectedAmmo
  combatState.weaponName=pickupName(selectedDef.classname)
  return true
end function

/// Calls `mq3.client.playable_weapon_inventory.owns`, `mq3.client.playable_weapon_inventory.weaponDefinition`, `mq3.client.playable_weapon_inventory.ammoFor` and additional helpers from playable app `syncHudWeaponSelection`. The final path returns `baseHud.selectWeapons(hudState,weapons,ammo,selected.classname,now)`.
/// @param hudState Value used by `return baseHud.selectWeapons(hudState,weapons,ammo,selected.classname,now)`.
/// @param inventoryState Record read through `inventoryState.selectedWeapon`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function syncHudWeaponSelection(hudState,inventoryState,now)
  weapons=[];ammo=[]
  for weapon=weaponInventory.WP_GAUNTLET to weaponInventory.WP_BFG
    if weaponInventory.owns(inventoryState,weapon) then
      def=weaponInventory.weaponDefinition(weapon);if def==void then return error(749,"HUD weapon definition missing") end if
      amount=weaponInventory.ammoFor(inventoryState,weapon);if amount is error then return amount end if
      weapons=weapons+[def.classname];ammo=ammo+[amount]
    end if
  end for
  selected=weaponInventory.weaponDefinition(inventoryState.selectedWeapon);if selected==void then return error(749,"HUD selected weapon missing") end if
  return baseHud.selectWeapons(hudState,weapons,ammo,selected.classname,now)
end function

/// Calls `mq3.client.playable_weapon.muzzlePoint`, `mq3.client.playable_viewer.cameraBasis`, `mq3.client.playable_weapon.shootRay` and additional helpers from playable app `gauntletHasTarget`.
/// @param weaponState Value used by `probe=playableWeapon.shootRay(weaponState,muzzle,basis[0])`.
/// @param camera Camera state used to transform/project the scene.
/// @param targetState Record read through `targetState.targets`, `targetState.radius`, `targetState.minZ`, `targetState.maxZ`.
function gauntletHasTarget(weaponState,camera,targetState)
  muzzle=playableWeapon.muzzlePoint(camera);if muzzle is error then return muzzle end if
  basis=viewer.cameraBasis(camera)
  probe=playableWeapon.shootRay(weaponState,muzzle,basis[0]);if probe is error then return probe end if
  for each target in targetState.targets
    if target.alive and playableTargets.segmentFraction(probe.start,probe.endPoint,target,targetState.radius,targetState.minZ,targetState.maxZ)>=0.0 then return true end if
  end for
  return false
end function

/// Calls `mq3.shared.math.VectorNormalize`, `mq3.shared.math.DotProduct` from playable app `fallbackModelLight`. The final path returns `value`.
/// @param normal Surface-normal vector used to orient or offset the effect.
function fallbackModelLight(normal)
  // Keep MD3 shape readable for asset-free BSP fixtures without a light grid.
  direction=[0.35,-0.25,0.90];qmath.VectorNormalize(direction)
  dot=qmath.DotProduct(normal,direction);if dot<0.0 then dot=0.0 end if
  value=0.42+dot*0.58;if value>1.0 then value=1.0 end if
  return value
end function

/// Calls `mq3.renderer.playable_light_grid.vertexColor`, `mq3.compat.numeric.trunc32`, `mq3.client.playable_app.fallbackModelLight` from playable app `modelColor`. The final path returns `[component,component,component,255]`.
/// @param sampled Record read through `sampled.totalFactor`.
/// @param normal Surface-normal vector used to orient or offset the effect.
function modelColor(sampled,normal)
  if sampled!=void and sampled.totalFactor>0.0 then return playableLightGrid.vertexColor(sampled,normal) end if
  component=numeric.trunc32(fallbackModelLight(normal)*255.0);return [component,component,component,255]
end function

/// Calls `mq3.client.playable_viewer.preparedViewPoint`, `mq3.client.playable_app.modelColor`, `mq3.client.playable_viewer.clipNearPolygon` and additional helpers from playable app `drawModelTriangle`. The final path returns `drawn`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates. Record read through `projection.nearDistance`.
/// @param triangle Record read through `triangle.positions`, `triangle.normals`, `triangle.texCoords`, `triangle.textureSlot`.
/// @param red Red color component.
/// @param green Green color component.
/// @param blue Blue color component.
/// @param lit Value used by `if lit then color=modelColor(sampled,triangle.normals[corner]) end if`.
/// @param sampled Value used by `if lit then color=modelColor(sampled,triangle.normals[corner]) end if`.
function drawModelTriangle(projection,triangle,red,green,blue,lit,sampled)
  vertices=[]
  for corner=0 to 2
    point=viewer.preparedViewPoint(projection,triangle.positions[corner]);if point is error then return point end if
    color=[255,255,255,255];if lit then color=modelColor(sampled,triangle.normals[corner]) end if
    vertices=vertices+[[point[0],point[1],point[2],triangle.texCoords[corner][0],triangle.texCoords[corner][1],color[0],color[1],color[2],color[3]]]
  end for
  clipped=viewer.clipNearPolygon(vertices,projection.nearDistance);if clipped is error then return clipped end if
  drawn=0
  if len(clipped)>=3 then
    for index=1 to len(clipped)-2
      va=clipped[0];vb=clipped[index];vc=clipped[index+1]
      a=viewer.projectPreparedView(projection,[va[0],va[1],va[2]]);b=viewer.projectPreparedView(projection,[vb[0],vb[1],vb[2]]);c=viewer.projectPreparedView(projection,[vc[0],vc[1],vc[2]])
      if a!=void and b!=void and c!=void then
        window.drawTriangleColored(triangle.textureSlot,a,[va[3],va[4]],[va[5],va[6],va[7],va[8]],b,[vb[3],vb[4]],[vb[5],vb[6],vb[7],vb[8]],c,[vc[3],vc[4]],[vc[5],vc[6],vc[7],vc[8]],red,green,blue);drawn=drawn+1
      end if
    end for
  end if
  return drawn
end function

/// Calls `mq3.client.playable_viewer.projectPrepared`, `mq3.renderer.playable_light_grid.entitySample`, `mq3.platform.playable_window.drawTriangleColored` and additional helpers from playable app `drawItemTriangles`. The final path returns `len(triangles)`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates.
/// @param triangles Sequence whose length/content is inspected by `drawItemTriangles`.
/// @param lightGrid Value used by `if lightGrid!=void and (sampleOrigin==void or sampleOrigin!=triangle.lightOrigin) then sampleOrigin=triangle.lightOrigin`.
function drawItemTriangles(projection,triangles,lightGrid)
  sampled=void;sampleOrigin=void
  for each triangle in triangles
    a=viewer.projectPrepared(projection,triangle.positions[0]);b=viewer.projectPrepared(projection,triangle.positions[1]);c=viewer.projectPrepared(projection,triangle.positions[2])
    if a!=void and b!=void and c!=void then
      if lightGrid!=void and (sampleOrigin==void or sampleOrigin!=triangle.lightOrigin) then sampleOrigin=triangle.lightOrigin;sampled=playableLightGrid.entitySample(lightGrid,sampleOrigin) end if
      window.drawTriangleColored(triangle.textureSlot,a,triangle.texCoords[0],modelColor(sampled,triangle.normals[0]),b,triangle.texCoords[1],modelColor(sampled,triangle.normals[1]),c,triangle.texCoords[2],modelColor(sampled,triangle.normals[2]),255,255,255)
    end if
  end for
  return len(triangles)
end function

/// Calls `mq3.renderer.playable_light_grid.entitySample`, `mq3.client.playable_app.drawModelTriangle` from playable app `drawClippedItemTriangles`. The final path returns `drawn`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates.
/// @param triangles Value used by `for each triangle in triangles`.
/// @param lightGrid Value used by `if lightGrid!=void and (sampleOrigin==void or sampleOrigin!=triangle.lightOrigin) then sampleOrigin=triangle.lightOrigin`.
function drawClippedItemTriangles(projection,triangles,lightGrid)
  drawn=0;sampled=void;sampleOrigin=void
  for each triangle in triangles
    if lightGrid!=void and (sampleOrigin==void or sampleOrigin!=triangle.lightOrigin) then sampleOrigin=triangle.lightOrigin;sampled=playableLightGrid.entitySample(lightGrid,sampleOrigin) end if
    count=drawModelTriangle(projection,triangle,255,255,255,true,sampled);if count is error then return count end if;drawn=drawn+count
  end for
  return drawn
end function

/// Calls `mq3.client.playable_viewer.projectPrepared`, `mq3.renderer.playable_light_grid.entitySample`, `mq3.client.playable_app.modelColor` and additional helpers from playable app `drawProjectileTriangles`. The final path returns `len(triangles)`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates.
/// @param triangles Sequence whose length/content is inspected by `drawProjectileTriangles`.
/// @param lightGrid Value used by `if lightGrid!=void and (sampleOrigin==void or sampleOrigin!=triangle.lightOrigin) then sampleOrigin=triangle.lightOrigin`.
function drawProjectileTriangles(projection,triangles,lightGrid)
  sampled=void;sampleOrigin=void
  for each triangle in triangles
    a=viewer.projectPrepared(projection,triangle.positions[0]);b=viewer.projectPrepared(projection,triangle.positions[1]);c=viewer.projectPrepared(projection,triangle.positions[2])
    if a!=void and b!=void and c!=void then
      ca=[255,255,255,255];cb=ca;cc=ca
      if triangle.style!=projectileView.STYLE_PLASMA and triangle.style!=projectileView.STYLE_BFG then
        if lightGrid!=void and (sampleOrigin==void or sampleOrigin!=triangle.lightOrigin) then sampleOrigin=triangle.lightOrigin;sampled=playableLightGrid.entitySample(lightGrid,sampleOrigin) end if
        ca=modelColor(sampled,triangle.normals[0]);cb=modelColor(sampled,triangle.normals[1]);cc=modelColor(sampled,triangle.normals[2])
      end if
      window.drawTriangleColored(triangle.textureSlot,a,triangle.texCoords[0],ca,b,triangle.texCoords[1],cb,c,triangle.texCoords[2],cc,255,255,255)
    end if
  end for
  return len(triangles)
end function

/// Calls `mq3.client.playable_viewer.projectPoint`, `mq3.client.playable_item_models.find`, `mq3.client.playable_item_models.renderItem` from playable app `pickupModelTriangles`. The final path returns `triangles`.
/// @param camera Camera state used to transform/project the scene.
/// @param catalog Asset catalog used to resolve names to loaded resources.
/// @param items Sequence read at `items[index]`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function pickupModelTriangles(camera,catalog,items,now)
  if catalog==void then return [] end if
  triangles=[];drawn=0
  for index=0 to len(items)-1
    value=items[index]
    if value.active and drawn<MAX_VISIBLE_ITEMS and len(triangles)<MAX_ITEM_TRIANGLES then
      center=viewer.projectPoint(camera,[value.origin[0],value.origin[1],value.origin[2]+8.0],WIDTH,HEIGHT,HORIZONTAL_FOV,1.0)
      if center!=void and center.depth<1800.0 and center.x>-96.0 and center.x<WIDTH+96.0 and center.y>-96.0 and center.y<HEIGHT+96.0 then
        asset=itemModels.find(catalog,value.classname)
        if asset!=void then
          budget=MAX_TRIANGLES_PER_ITEM;remaining=MAX_ITEM_TRIANGLES-len(triangles);if budget>remaining then budget=remaining end if
          output=itemModels.renderItem(asset,value.origin,index,now,budget);if output is error then return output end if
          triangles=triangles+output;drawn=drawn+1
        end if
      end if
    end if
  end for
  return triangles
end function

/// Calls `mq3.client.playable_app.drawModelTriangle` from playable app `drawTintedItemTriangles`. The final path returns `drawn`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates.
/// @param triangles Value used by `for each triangle in triangles`.
/// @param red Red color component.
/// @param green Green color component.
/// @param blue Blue color component.
function drawTintedItemTriangles(projection,triangles,red,green,blue)
  drawn=0
  for each triangle in triangles
    count=drawModelTriangle(projection,triangle,red,green,blue,false,void);if count is error then return count end if;drawn=drawn+count
  end for
  return drawn
end function

/// Calls `mq3.client.playable_item_models.find`, `mq3.client.playable_item_models.renderAsset`, `mq3.platform.playable_multitexture.setState` and additional helpers from playable app `renderViewModel`. The final path returns `drawn+barrelDrawn+flashDrawn`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates. Record read through `projection.nearDistance`.
/// @param catalog Asset catalog used to resolve names to loaded resources.
/// @param weaponState Record read through `weaponState.triggerHeld`.
/// @param combatState Record read through `combatState.lastFire`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
/// @param transform Value used by `if transform==void then return 0 end if`.
/// @param weaponClass Value used by `asset=itemModels.find(catalog,weaponClass)`.
/// @param barrelAngle Value used by `barrelTriangles=weaponBarrel.render(catalog,weaponClass,transform,barrelAngle,MAX_VIEWMODEL_TRIANGLES)`.
/// @param showFlash Value used by `if showFlash then`.
/// @param lightGrid Value used by `drawn=drawClippedItemTriangles(projection,triangles,lightGrid)`.
function renderViewModel(projection,catalog,weaponState,combatState,now,transform,weaponClass,barrelAngle,showFlash,lightGrid)
  if catalog==void then return 0 end if
  asset=itemModels.find(catalog,weaponClass)
  if asset==void then asset=itemModels.find(catalog,"weapon_machinegun") end if
  if asset==void then return 0 end if
  if transform==void then return 0 end if
  triangles=itemModels.renderAsset(asset,transform,MAX_VIEWMODEL_TRIANGLES);if triangles is error then return triangles end if
  viewState=multitexture.setState(multitexture.BLEND_OPAQUE,false,true);if viewState is error then return viewState end if
  if not window.setDepthRange(0.3,projection.nearDistance) then return error(7490,"could not enable viewmodel depth range") end if
  drawn=drawClippedItemTriangles(projection,triangles,lightGrid);if drawn is error then return drawn end if
  barrelTriangles=weaponBarrel.render(catalog,weaponClass,transform,barrelAngle,MAX_VIEWMODEL_TRIANGLES);if barrelTriangles is error then return barrelTriangles end if
  barrelDrawn=drawClippedItemTriangles(projection,barrelTriangles,lightGrid);if barrelDrawn is error then return barrelDrawn end if
  flashDrawn=0
  if showFlash then
    flash=muzzleFlash.render(catalog,weaponClass,transform,combatState.lastFire,now,weaponState.triggerHeld,MAX_VIEWMODEL_TRIANGLES);if flash is error then return flash end if
    flashState=multitexture.setState(multitexture.BLEND_ADD,false,false);if flashState is error then return flashState end if
    flashDrawn=drawTintedItemTriangles(projection,flash.triangles,flash.red,flash.green,flash.blue);if flashDrawn is error then return flashDrawn end if
  end if
  if not window.setDepthRange(1.0,projection.nearDistance) then return error(7490,"could not restore world depth range") end if
  restoreState=multitexture.setState(multitexture.BLEND_OPAQUE,false,true);if restoreState is error then return restoreState end if
  return drawn+barrelDrawn+flashDrawn
end function

/// Calls `mq3.client.playable_app.textureSlotForName`, `mq3.client.playable_app.nextPlayerTextureSlot`, `mq3.client.playable_app.PlayerTexture` from playable app `appendSkinTextures`. The final path returns `textures`.
/// @param textures Value used by `slot=textureSlotForName(textures,binding.imageName)`.
/// @param skin Record read through `skin.bindings`.
/// @param part Value used by `textures=textures+[PlayerTexture(part,binding.surface,binding.imageName,binding.image,slot)]`.
function appendSkinTextures(textures,skin,part)
  for each binding in skin.bindings
    slot=textureSlotForName(textures,binding.imageName)
    if slot<0 then slot=nextPlayerTextureSlot(textures) end if
    textures=textures+[PlayerTexture(part,binding.surface,binding.imageName,binding.image,slot)]
  end for
  return textures
end function

/// Calls `mq3.client.playable_app.archiveBytes`, `mq3.renderer.player_model_assembly.load`, `mq3.format.player_animation.parse` and additional helpers from playable app `archivePlayerAssets`. The final path returns `PlayerModelAssets(modelSet,animation,textures,cache,barrelStates)`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param shaderScripts Value used by `lowerSkin=try(playerSkins.loadResolved(archive,playerSkins.SARGE_LOWER,shaderScripts))`.
function archivePlayerAssets(archive,shaderScripts)
  lower=archiveBytes(archive,"models/players/sarge/lower.md3")
  upper=archiveBytes(archive,"models/players/sarge/upper.md3")
  head=archiveBytes(archive,"models/players/sarge/head.md3")
  configData=archiveBytes(archive,"models/players/sarge/animation.cfg")
  if lower==void or upper==void or head==void or configData==void then return void end if
  modelSet=try(playerAssembly.load(lower,upper,head));if modelSet is error then return void end if
  animation=try(playerAnimation.parse(decode(configData)));if animation is error then return void end if
  lowerSkin=try(playerSkins.loadResolved(archive,playerSkins.SARGE_LOWER,shaderScripts));if lowerSkin is error then return void end if
  upperSkin=try(playerSkins.loadResolved(archive,playerSkins.SARGE_UPPER,shaderScripts));if upperSkin is error then return void end if
  headSkin=try(playerSkins.loadResolved(archive,playerSkins.SARGE_HEAD,shaderScripts));if headSkin is error then return void end if
  textures=appendSkinTextures([],lowerSkin,playerAssembly.LOWER_PART)
  textures=appendSkinTextures(textures,upperSkin,playerAssembly.UPPER_PART)
  textures=appendSkinTextures(textures,headSkin,playerAssembly.HEAD_PART)
  policy=try(playerCache.lodPolicy(320.0,850.0,1800.0,2,4));if policy is error then return void end if
  light=try(playerCache.lighting([0.35,-0.25,0.90],0.42,0.58));if light is error then return void end if
  skinSet=PlayerSkinSet(lowerSkin,upperSkin,headSkin)
  cache=try(playerCache.createDetailed(modelSet,skinSet,4,48,MAX_DETAILED_PLAYER_MODELS,policy,light));if cache is error then return void end if
  barrelStates=[];for index=0 to MAX_DETAILED_PLAYER_MODELS-1 barrelStates=barrelStates+[weaponBarrel.state()] end for
  return PlayerModelAssets(modelSet,animation,textures,cache,barrelStates)
end function

/// Calls `stringEqualsIgnoreCaseAscii` from playable app `playerTextureSlot`. The final path returns `texture.slot`.
/// @param assets Record read through `assets.models.lower`, `assets.models.upper`, `assets.models.head`, `assets.textures`.
/// @param triangle Record read through `triangle.part`, `triangle.surfaceIndex`.
function playerTextureSlot(assets,triangle)
  model=assets.models.lower
  if triangle.part==playerAssembly.UPPER_PART then model=assets.models.upper else if triangle.part==playerAssembly.HEAD_PART then model=assets.models.head end if
  if triangle.surfaceIndex<0 or triangle.surfaceIndex>=len(model.surfaces) then return -1 end if
  surface=model.surfaces[triangle.surfaceIndex].name
  for each texture in assets.textures
    if texture.part==triangle.part and stringEqualsIgnoreCaseAscii(texture.surface,surface) then return texture.slot end if
  end for
  return -1
end function

/// Calls `stringEqualsIgnoreCaseAscii` from playable app `detailedPlayerTextureSlot`. The final path returns `-1`.
/// @param assets Record read through `assets.textures`.
/// @param triangle Record read through `triangle.imageName`.
function detailedPlayerTextureSlot(assets,triangle)
  for each texture in assets.textures if stringEqualsIgnoreCaseAscii(texture.imageName,triangle.imageName) then return texture.slot end if end for
  return -1
end function

/// Calls `mq3.shared.math.VectorNormalize`, `mq3.renderer.player_model_assembly.identityTransform` from playable app `targetTransform`. The final path returns `root`.
/// @param target Record read through `target.origin`.
/// @param camera Camera state used to transform/project the scene. Record read through `camera.position`.
function targetTransform(target,camera)
  forward=[camera.position[0]-target.origin[0],camera.position[1]-target.origin[1],0.0]
  if qmath.VectorNormalize(forward)==0.0 then forward=[1.0,0.0,0.0] end if
  left=[0.0-forward[1],forward[0],0.0]
  root=playerAssembly.identityTransform();root.origin=[target.origin[0],target.origin[1],target.origin[2]+24.0];root.axis=[forward,left,[0.0,0.0,1.0]]
  return root
end function

/// Calls `mq3.format.player_animation.samplePlayer`, `mq3.renderer.player_model_assembly.animation`, `mq3.renderer.player_model_assembly.assemble` and additional helpers from playable app `animatedPlayerTriangles`. The final path returns `triangles`.
/// @param assets Record read through `assets.animation`, `assets.models`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function animatedPlayerTriangles(assets,now)
  if assets==void then return [] end if
  sample=try(playerAnimation.samplePlayer(assets.animation,15,11,now));if sample is error then return [] end if
  lower=playerAssembly.animation(sample.lower.frame,sample.lower.oldFrame,sample.lower.backlerp)
  upper=playerAssembly.animation(sample.upper.frame,sample.upper.oldFrame,sample.upper.backlerp)
  head=playerAssembly.animation(0,0,0.0)
  assembled=try(playerAssembly.assemble(assets.models,lower,upper,head,playerAssembly.identityTransform()));if assembled is error then return [] end if
  triangles=try(playerAssembly.render(assembled,PLAYER_TRIANGLES_PER_SURFACE));if triangles is error then return [] end if
  return triangles
end function

/// Calls `mq3.renderer.player_render_cache.keyFor`, `mq3.renderer.player_model_assembly.animation`, `mq3.renderer.player_render_cache.phaseBacklerp` and additional helpers from playable app `targetWeaponTransform`. The final path returns `itemModels.transform(attached.origin,attached.axis,1.0)`.
/// @param modelAssets Loaded model resources used by the rendering operation. Record read through `modelAssets.cache`, `modelAssets.models`.
/// @param lowerSample Value used by `key=playerCache.keyFor(modelAssets.cache,lowerSample,upperSample)`.
/// @param upperSample Value used by `key=playerCache.keyFor(modelAssets.cache,lowerSample,upperSample)`.
/// @param root Value used by `assembled=playerAssembly.assemble(modelAssets.models,lower,upper,playerAssembly.animation(0,0,0.0),root)`.
function targetWeaponTransform(modelAssets,lowerSample,upperSample,root)
  key=playerCache.keyFor(modelAssets.cache,lowerSample,upperSample);if key is error then return key end if
  lower=playerAssembly.animation(key.lowerFrame,key.lowerOldFrame,playerCache.phaseBacklerp(modelAssets.cache,key.lowerPhase))
  upper=playerAssembly.animation(key.upperFrame,key.upperOldFrame,playerCache.phaseBacklerp(modelAssets.cache,key.upperPhase))
  assembled=playerAssembly.assemble(modelAssets.models,lower,upper,playerAssembly.animation(0,0,0.0),root);if assembled is error then return assembled end if
  attached=playerAssembly.upperAttachment(assembled,"tag_weapon");if attached is error then return attached end if
  return itemModels.transform(attached.origin,attached.axis,1.0)
end function

/// Updates `modelAssets.barrelStates` during playable app `drawTargetWeapon`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates.
/// @param itemCatalog Item definitions and associated render resources.
/// @param modelAssets Mutable playable app record/storage; this routine assigns `modelAssets.barrelStates`.
/// @param index Value used by `while index>=len(modelAssets.barrelStates) modelAssets.barrelStates=modelAssets.barrelStates+[weaponBarrel.state()] end while`.
/// @param input Record read through `input.action`, `input.elapsedMilliseconds`.
/// @param lower Value used by `transform=targetWeaponTransform(modelAssets,lower,upper,root)`.
/// @param upper Value used by `transform=targetWeaponTransform(modelAssets,lower,upper,root)`.
/// @param root Value used by `transform=targetWeaponTransform(modelAssets,lower,upper,root)`.
/// @param show Value used by `if not show or itemCatalog==void then return 0 end if`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
/// @param lightGrid Value used by `drawn=drawItemTriangles(projection,triangles+barrel,lightGrid)`.
function drawTargetWeapon(projection,itemCatalog,modelAssets,index,input,lower,upper,root,show,now,lightGrid)
  if not show or itemCatalog==void then return 0 end if
  asset=itemModels.find(itemCatalog,"weapon_machinegun");if asset==void then return 0 end if
  transform=targetWeaponTransform(modelAssets,lower,upper,root);if transform is error then return transform end if
  triangles=itemModels.renderAsset(asset,transform,MAX_TARGET_WEAPON_TRIANGLES);if triangles is error then return triangles end if
  while index>=len(modelAssets.barrelStates) modelAssets.barrelStates=modelAssets.barrelStates+[weaponBarrel.state()] end while
  barrelAngle=weaponBarrel.advance(modelAssets.barrelStates[index],now,input.action=="attack");if barrelAngle is error then return barrelAngle end if
  barrel=weaponBarrel.render(itemCatalog,"weapon_machinegun",transform,barrelAngle,MAX_TARGET_WEAPON_TRIANGLES);if barrel is error then return barrel end if
  drawn=drawItemTriangles(projection,triangles+barrel,lightGrid)
  if input.action=="attack" then
    lastFire=now-input.elapsedMilliseconds;flash=muzzleFlash.render(itemCatalog,"weapon_machinegun",transform,lastFire,now,false,MAX_TARGET_WEAPON_TRIANGLES);if flash is error then return flash end if
    if len(flash.triangles)>0 then flashState=multitexture.setState(multitexture.BLEND_ADD,false,false);if flashState is error then return flashState end if;flashDrawn=drawTintedItemTriangles(projection,flash.triangles,flash.red,flash.green,flash.blue);if flashDrawn is error then return flashDrawn end if;drawn=drawn+flashDrawn;restore=multitexture.setState(multitexture.BLEND_OPAQUE,false,true);if restore is error then return restore end if end if
  end if
  return drawn
end function

/// Calls `mq3.client.playable_enemy_events.input`, `mq3.format.player_animation.sampleAnimation`, `mq3.client.playable_app.targetWeaponTransform` and additional helpers from playable app `targetMuzzleLights`. The final path returns `light`.
/// @param camera Camera state used to transform/project the scene.
/// @param renderTargets Sequence read at `renderTargets[index]`.
/// @param modelAssets Loaded model resources used by the rendering operation. Record read through `modelAssets.animation`.
/// @param itemCatalog Item definitions and associated render resources.
/// @param eventState Value used by `if modelAssets==void or itemCatalog==void or eventState==void or enemyState==void then return result end if`.
/// @param enemyState Record read through `enemyState.brains`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function targetMuzzleLights(camera,renderTargets,modelAssets,itemCatalog,eventState,enemyState,now)
  result=[];if modelAssets==void or itemCatalog==void or eventState==void or enemyState==void then return result end if
  for index=0 to len(renderTargets)-1
    input=enemyEvents.input(eventState,index);if input is error then return input end if
    if input.action=="attack" and input.elapsedMilliseconds<=muzzleFlash.MUZZLE_FLASH_TIME and enemyState.brains[index].visible then
      lower=playerAnimation.sampleAnimation(modelAssets.animation,input.lowerAnimation,input.elapsedMilliseconds);upper=playerAnimation.sampleAnimation(modelAssets.animation,input.upperAnimation,input.elapsedMilliseconds)
      if not (lower is error) and not (upper is error) then
        transform=targetWeaponTransform(modelAssets,lower,upper,targetTransform(renderTargets[index],camera));if transform is error then return transform end if
        light=muzzleFlash.dynamicLight(itemCatalog,"weapon_machinegun",transform,now-input.elapsedMilliseconds,now,false);if light is error then return light end if;if light!=void then result=result+[light] end if
      end if
    end if
  end for
  return result
end function

/// Calls `mq3.format.player_animation.sampleAnimation`, `mq3.client.playable_app.targetWeaponTransform`, `mq3.client.playable_app.targetTransform` and additional helpers from playable app `enemyAttackMuzzles`. The final path returns `muzzle`.
/// @param camera Camera state used to transform/project the scene.
/// @param targetState Record read through `targetState.targets`.
/// @param modelAssets Loaded model resources used by the rendering operation. Record read through `modelAssets.animation`.
/// @param itemCatalog Item definitions and associated render resources.
/// @param enemyState Record read through `enemyState.events`.
function enemyAttackMuzzles(camera,targetState,modelAssets,itemCatalog,enemyState)
  result=array(len(targetState.targets),void);if modelAssets==void or itemCatalog==void then return result end if
  lower=playerAnimation.sampleAnimation(modelAssets.animation,enemyEvents.LEGS_IDLE,0);if lower is error then return lower end if
  upper=playerAnimation.sampleAnimation(modelAssets.animation,enemyEvents.TORSO_ATTACK,0);if upper is error then return upper end if
  for each attack in enemyState.events
    if attack.attacker<0 or attack.attacker>=len(targetState.targets) then return error(749,"enemy muzzle attacker outside targets") end if
    gun=targetWeaponTransform(modelAssets,lower,upper,targetTransform(targetState.targets[attack.attacker],camera));if gun is error then return gun end if
    muzzle=muzzleFlash.muzzleTransform(itemCatalog,"weapon_machinegun",gun);if muzzle is error then return muzzle end if
    if muzzle!=void then result[attack.attacker]=muzzle.origin end if
  end for
  return result
end function

/// Calls `mq3.renderer.player_render_cache.beginFrame`, `mq3.client.playable_enemy_events.input`, `mq3.format.player_animation.sampleAnimation` and additional helpers from playable app `renderTargetModels`. The final path returns `weaponDraw`.
/// @param camera Camera state used to transform/project the scene. Record read through `camera.position`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates.
/// @param renderTargets Sequence read at `renderTargets[index]`.
/// @param modelAssets Loaded model resources used by the rendering operation. Record read through `modelAssets.cache`, `modelAssets.cache.frameTargets`, `modelAssets.animation`.
/// @param itemCatalog Item definitions and associated render resources.
/// @param eventState Value used by `if modelAssets==void or eventState==void then return void end if`.
/// @param enemyState Record read through `enemyState.brains`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
/// @param lightGrid Value used by `if lightGrid!=void then targetLight=playableLightGrid.entitySample(lightGrid,target.origin) end if`.
function renderTargetModels(camera,projection,renderTargets,modelAssets,itemCatalog,eventState,enemyState,now,lightGrid)
  if modelAssets==void or eventState==void then return void end if
  reset=playerCache.beginFrame(modelAssets.cache);if reset is error then return reset end if
  for index=0 to len(renderTargets)-1
    target=renderTargets[index];input=enemyEvents.input(eventState,index)
    if input is error then return input end if
    show=enemyState.brains[index].visible
    if input.action=="death" and input.elapsedMilliseconds<1200 then show=true end if
    if modelAssets.cache.frameTargets<MAX_DETAILED_PLAYER_MODELS then
      lower=playerAnimation.sampleAnimation(modelAssets.animation,input.lowerAnimation,input.elapsedMilliseconds)
      upper=playerAnimation.sampleAnimation(modelAssets.animation,input.upperAnimation,input.elapsedMilliseconds)
      if not (lower is error) and not (upper is error) then
        root=targetTransform(target,camera)
        modelTriangles=playerCache.renderTargetDetailed(modelAssets.cache,lower,upper,root,camera.position,show)
        if not (modelTriangles is error) and len(modelTriangles)>0 then
          targetLight=void;if lightGrid!=void then targetLight=playableLightGrid.entitySample(lightGrid,target.origin) end if
          for each triangle in modelTriangles
            a=viewer.projectPrepared(projection,triangle.positions[0])
            b=viewer.projectPrepared(projection,triangle.positions[1])
            c=viewer.projectPrepared(projection,triangle.positions[2])
            if a!=void and b!=void and c!=void then
              slot=detailedPlayerTextureSlot(modelAssets,triangle)
              ca=modelColor(targetLight,triangle.normals[0]);cb=modelColor(targetLight,triangle.normals[1]);cc=modelColor(targetLight,triangle.normals[2])
              window.drawTriangleColored(slot,a,triangle.texCoords[0],ca,b,triangle.texCoords[1],cb,c,triangle.texCoords[2],cc,255,255,255)
            end if
          end for
          weaponDraw=drawTargetWeapon(projection,itemCatalog,modelAssets,index,input,lower,upper,root,show,now,lightGrid);if weaponDraw is error then return weaponDraw end if
        end if
      end if
    end if
  end for
  return void
end function

/// Calls `mq3.client.playable_target_render.target` from playable app `createRenderTargets`. The final path returns `result`.
/// @param targetState Record read through `targetState.targets`.
function createRenderTargets(targetState)
  result=[]
  for each target in targetState.targets result=result+[targetRender.target(target.origin,target.health,target.maxHealth)] end for
  return result
end function

/// Updates `renderTargets[combatHit.targetIndex].hitFlashUntil` during playable app `syncRenderTargets`.
/// @param targetState Record read through `targetState.targets`.
/// @param renderTargets Mutable sequence; this routine writes `renderTargets[combatHit.targetIndex].hitFlashUntil`.
/// @param combatHit Record read through `combatHit.targetIndex`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function syncRenderTargets(targetState,renderTargets,combatHit,now)
  for index=0 to len(targetState.targets)-1
    source=targetState.targets[index];view=renderTargets[index]
    view.origin=source.origin;view.health=source.health;view.maxHealth=source.maxHealth
    view.alive=source.alive;view.respawnAt=source.respawnAt
  end for
  if combatHit!=void then renderTargets[combatHit.targetIndex].hitFlashUntil=now+120 end if
  return void
end function

/// Evaluates playable app `visibleTargetViews` and returns `result` according to its guard/selection conditions.
/// @param enemyState Record read through `enemyState.brains`.
/// @param renderTargets Sequence read at `renderTargets[index]`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function visibleTargetViews(enemyState,renderTargets,now)
  result=[]
  for index=0 to len(renderTargets)-1
    view=renderTargets[index]
    if enemyState.brains[index].visible or (not view.alive and view.respawnAt>now) then result=result+[view] end if
  end for
  return result
end function

/// Evaluates playable app `reservePlayerSpawn` and returns `void` according to its guard/selection conditions.
/// @param targetState Record read through `targetState.targets`.
/// @param playerState Record read through `playerState.spawns`.
/// @param spawnIndex Value used by `previous=spawnIndex-1`.
function reservePlayerSpawn(targetState,playerState,spawnIndex)
  previous=spawnIndex-1;if previous<0 then previous=len(playerState.spawns)-1 end if
  for each target in targetState.targets
    if target.spawnIndex==spawnIndex then
      spawn=playerState.spawns[previous];target.spawnIndex=previous
      target.spawnOrigin=[spawn.origin[0],spawn.origin[1],spawn.origin[2]-48.0]
      target.origin=[target.spawnOrigin[0],target.spawnOrigin[1],target.spawnOrigin[2]]
      return void
    end if
  end for
  return void
end function

/// Calls `mq3.client.playable_enemy_events.input`, `mq3.client.playable_player_shadows.trace`, `mq3.client.playable_player_shadows.draw` from playable app `renderTargetShadows`. The final path returns `playerShadows.draw(values,runtime.shadowCatalog,projection)`.
/// @param projection Projection parameters used to convert camera-space geometry to screen coordinates.
/// @param targets Sequence read at `targets[index]`.
/// @param eventState Value used by `input=enemyEvents.input(eventState,index)`.
/// @param enemyState Record read through `enemyState.brains`.
/// @param now Accepted for compatibility with `renderTargetShadows`; the current implementation does not read it.
/// @param runtime Record read through `runtime.shadowCatalog`, `runtime.collisionWorld`.
function renderTargetShadows(projection,targets,eventState,enemyState,now,runtime)
  if runtime==void or runtime.shadowCatalog==void or runtime.collisionWorld==void then return 0 end if
  values=[]
  for index=0 to len(targets)-1 target=targets[index];input=enemyEvents.input(eventState,index);if input is error then return input end if;show=enemyState.brains[index].visible;if input.action=="death" and input.elapsedMilliseconds<1200 then show=true end if;if show then shadow=playerShadows.trace(runtime.collisionWorld,target.origin,0.0);if shadow is error then return shadow end if;if shadow!=void then values=values+[shadow] end if end if end for
  return playerShadows.draw(values,runtime.shadowCatalog,projection)
end function

/// Calls `mq3.platform.playable_window.beginFrame`, `mq3.client.playable_menu.drawRetailState`, `mq3.client.playable_hud.drawText` and additional helpers from playable app `render`. The final path returns `resetUiState`.
/// @param camera Camera state used to transform/project the scene.
/// @param geometry Record read through `geometry.lines`.
/// @param worldBatchState Value used by `if materialCatalog!=void then worldDrawn=playableWorldBatch.drawMaterialsLit(worldBatchState,projection,now,sceneLights)`.
/// @param materialCatalog Value used by `if materialCatalog!=void then worldDrawn=playableWorldBatch.drawMaterialsLit(worldBatchState,projection,now,sceneLights)`.
/// @param skyCatalog Value used by `if skyCatalog!=void then skyDraw=playableSky.draw(skyCatalog,camera,WIDTH,HEIGHT,now)`.
/// @param itemCatalog Item definitions and associated render resources.
/// @param projectileCatalog Value used by `if projectileCatalog!=void then`.
/// @param projectileFxState Value used by `trailCommands=projectileFx.frameCommands(projectileFxState,camera,projectileEffects,now,WIDTH,HEIGHT,HORIZONTAL_FOV,1.0)`.
/// @param markState Value used by `if markCatalog!=void then markDrawn=playableMarks.draw(markState,markCatalog,projection,now)`.
/// @param markCatalog Value used by `if markCatalog!=void then markDrawn=playableMarks.draw(markState,markCatalog,projection,now)`.
/// @param explosionCatalog Value used by `if explosionCatalog!=void then explosionDrawn=playableExplosions.draw(explosionCatalog,projectileEffects,camera,projection,now)`.
/// @param runtime Record read through `runtime.lightGrid`.
/// @param pickupTriangles Value used by `itemDraw=drawItemTriangles(projection,pickupTriangles,lightGrid)`.
/// @param hudState Value used by `hud.draw(hudState,WIDTH,HEIGHT)`.
/// @param baseHudCatalog Value used by `if baseHudCatalog!=void then`.
/// @param baseHudState Value used by `drawnHud=baseHud.draw(baseHudCatalog,baseHudState,WIDTH,HEIGHT,now)`.
/// @param menuCatalog Value used by `menuDraw=menu.drawRetailState(menuCatalog,menuState,WIDTH,HEIGHT,now)`.
/// @param menuState Value used by `menuDraw=menu.drawRetailState(menuCatalog,menuState,WIDTH,HEIGHT,now)`.
/// @param matchMedia Value used by `if matchMedia!=void and matchView!=void then`.
/// @param itemState Accepted for compatibility with `render`; the current implementation does not read it.
/// @param playerState Accepted for compatibility with `render`; the current implementation does not read it.
/// @param shotEffects Accepted for compatibility with `render`; the current implementation does not read it.
/// @param projectileEffects Value used by `sceneLights=projectileFx.worldLights(projectileEffects,now)`.
/// @param renderTargets Value used by `enemyLights=targetMuzzleLights(camera,renderTargets,modelAssets,itemCatalog,eventState,enemyState,now)`.
/// @param visibleTargets Accepted for compatibility with `render`; the current implementation does not read it.
/// @param modelAssets Loaded model resources used by the rendering operation.
/// @param eventState Value used by `enemyLights=targetMuzzleLights(camera,renderTargets,modelAssets,itemCatalog,eventState,enemyState,now)`.
/// @param enemyState Value used by `enemyLights=targetMuzzleLights(camera,renderTargets,modelAssets,itemCatalog,eventState,enemyState,now)`.
/// @param weaponState Record read through `weaponState.triggerHeld`.
/// @param combatState Record read through `combatState.lastFire`, `combatState.score`, `combatState.deaths`.
/// @param matchState Record read through `matchState.phase`, `matchState.matchStart`.
/// @param matchView Record read through `matchView.clock`, `matchView.message`.
/// @param matchCenter Value used by `matchDraw=baseMatchDisplay.draw(matchMedia,WIDTH,HEIGHT,matchState.matchStart,now,showTimer,"FREE FOR ALL",warmupEnd,matchCenter)`.
/// @param viewmodelTransform Value used by `if not viewmodelSwitching then muzzleLight=muzzleFlash.dynamicLight(itemCatalog,viewmodelClassname,viewmodelTransform,combatState.lastFire,now...`.
/// @param viewmodelClassname Value used by `if not viewmodelSwitching then muzzleLight=muzzleFlash.dynamicLight(itemCatalog,viewmodelClassname,viewmodelTransform,combatState.lastFire,now...`.
/// @param viewmodelBarrelAngle Value used by `viewDraw=renderViewModel(projection,itemCatalog,weaponState,combatState,now,viewmodelTransform,viewmodelClassname,viewmodelBarrelAngle,not vie...`.
/// @param viewmodelSwitching Value used by `if not viewmodelSwitching then muzzleLight=muzzleFlash.dynamicLight(itemCatalog,viewmodelClassname,viewmodelTransform,combatState.lastFire,now...`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
/// @param menuOpen Value used by `if menuOpen then`.
function render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatalog,explosionCatalog,runtime,pickupTriangles,hudState,baseHudCatalog,baseHudState,menuCatalog,menuState,matchMedia,itemState,playerState,shotEffects,projectileEffects,renderTargets,visibleTargets,modelAssets,eventState,enemyState,weaponState,combatState,matchState,matchView,matchCenter,viewmodelTransform,viewmodelClassname,viewmodelBarrelAngle,viewmodelSwitching,now,menuOpen)
  lightGrid=runtime.lightGrid
  window.beginFrame(7,10,16)
  if menuOpen then
    menuDraw=menu.drawRetailState(menuCatalog,menuState,WIDTH,HEIGHT,now);if menuDraw is error then return menuDraw end if
    if menuCatalog==void then hud.drawText("SPACE JUMP  MOUSE1 FIRE",WIDTH/2-138,HEIGHT/2+112,2,150,205,215) end if
    window.present();return void
  end if
  if skyCatalog!=void then skyDraw=playableSky.draw(skyCatalog,camera,WIDTH,HEIGHT,now);if skyDraw is error then return skyDraw end if end if
  projection=viewer.prepareProjection(camera,WIDTH,HEIGHT,HORIZONTAL_FOV,1.0);if projection is error then return projection end if
  sceneLights=projectileFx.worldLights(projectileEffects,now)
  enemyLights=targetMuzzleLights(camera,renderTargets,modelAssets,itemCatalog,eventState,enemyState,now);if enemyLights is error then return enemyLights end if;sceneLights=sceneLights+enemyLights
  if not viewmodelSwitching then muzzleLight=muzzleFlash.dynamicLight(itemCatalog,viewmodelClassname,viewmodelTransform,combatState.lastFire,now,weaponState.triggerHeld);if muzzleLight is error then return muzzleLight end if;if muzzleLight!=void then sceneLights=sceneLights+[muzzleLight] end if end if
  playableLightGrid.setDynamicLights(lightGrid,sceneLights)
  worldDrawn=0
  if materialCatalog!=void then worldDrawn=playableWorldBatch.drawMaterialsLit(worldBatchState,projection,now,sceneLights)
  else worldDrawn=playableWorldBatch.draw(worldBatchState,projection) end if
  if worldDrawn is error then return worldDrawn end if
  if markCatalog!=void then markDrawn=playableMarks.draw(markState,markCatalog,projection,now);if markDrawn is error then return markDrawn end if end if
  if explosionCatalog!=void then explosionDrawn=playableExplosions.draw(explosionCatalog,projectileEffects,camera,projection,now);if explosionDrawn is error then return explosionDrawn end if end if
  for each edge in geometry.lines
    projected=viewer.projectLine(camera,edge.a,edge.b,WIDTH,HEIGHT,HORIZONTAL_FOV,1.0)
    if projected.visible then window.drawLine(projected.a,projected.b,28,80,90) end if
  end for
  if menuOpen then
    menu.drawRetail(menuCatalog,WIDTH,HEIGHT,now)
    if menuCatalog==void then hud.drawText("SPACE JUMP  MOUSE1 FIRE",WIDTH/2-138,HEIGHT/2+112,2,150,205,215) end if
  else
    itemDraw=drawItemTriangles(projection,pickupTriangles,lightGrid);if itemDraw is error then return itemDraw end if
    shadowDraw=renderTargetShadows(projection,renderTargets,eventState,enemyState,now,runtime);if shadowDraw is error then return shadowDraw end if
    targetDraw=renderTargetModels(camera,projection,renderTargets,modelAssets,itemCatalog,eventState,enemyState,now,lightGrid);if targetDraw is error then return targetDraw end if
    trailCommands=projectileFx.frameCommands(projectileFxState,camera,projectileEffects,now,WIDTH,HEIGHT,HORIZONTAL_FOV,1.0)
    projectileFx.drawPuffs(trailCommands)
    fallbackProjectiles=projectileEffects
    if projectileCatalog!=void then
      projectileBatch=projectileModels.renderSnapshots(projectileCatalog,projectileEffects,camera,now,MAX_TRIANGLES_PER_PROJECTILE,MAX_PROJECTILE_TRIANGLES);if projectileBatch is error then return projectileBatch end if
      projectileDraw=drawProjectileTriangles(projection,projectileBatch.triangles,lightGrid);if projectileDraw is error then return projectileDraw end if
      fallbackProjectiles=projectileBatch.fallbackSnapshots
    end if
    if explosionCatalog!=void then flyingFallback=[];for each fallback in fallbackProjectiles if fallback.state==projectileView.STATE_FLYING then flyingFallback=flyingFallback+[fallback] end if end for;fallbackProjectiles=flyingFallback end if
    projectileCommands=projectileView.frameCommands(camera,fallbackProjectiles,now,WIDTH,HEIGHT,HORIZONTAL_FOV,1.0)
    projectileView.draw(projectileCommands)
    viewDraw=renderViewModel(projection,itemCatalog,weaponState,combatState,now,viewmodelTransform,viewmodelClassname,viewmodelBarrelAngle,not viewmodelSwitching,lightGrid);if viewDraw is error then return viewDraw end if
    uiState=multitexture.setState(multitexture.BLEND_ALPHA,false,false);if uiState is error then return uiState end if
    if baseHudCatalog!=void then
      drawnHud=baseHud.draw(baseHudCatalog,baseHudState,WIDTH,HEIGHT,now);if drawnHud is error then return drawnHud end if
      combatView.drawTransientFeedback(combatState,WIDTH,HEIGHT,now)
    else
      hud.draw(hudState,WIDTH,HEIGHT);combatView.drawFeedback(combatState,WIDTH,HEIGHT,now)
    end if
    if matchMedia!=void and matchView!=void then
      warmupEnd=0;if matchState.phase==playableMatch.PHASE_WARMUP then warmupEnd=matchState.matchStart end if
      showTimer=matchState.phase==playableMatch.PHASE_ACTIVE or matchState.phase==playableMatch.PHASE_INTERMISSION
      matchDraw=baseMatchDisplay.draw(matchMedia,WIDTH,HEIGHT,matchState.matchStart,now,showTimer,"FREE FOR ALL",warmupEnd,matchCenter);if matchDraw is error then return matchDraw end if
      if matchState.phase==playableMatch.PHASE_INTERMISSION then scoreDraw=baseMatchDisplay.drawScoreboard(matchMedia,WIDTH,HEIGHT,combatState.score,combatState.deaths,combatState.deaths);if scoreDraw is error then return scoreDraw end if end if
    else if matchView!=void then
      hud.drawText(matchView.clock,WIDTH/2-hud.textWidth(matchView.clock,2)/2,16,2,255,255,255)
      if len(matchView.message)>0 then hud.drawText(matchView.message,WIDTH/2-hud.textWidth(matchView.message,4)/2,HEIGHT/2-56,4,255,220,96) end if
    end if
    resetUiState=multitexture.setState(multitexture.BLEND_OPAQUE,false,true);if resetUiState is error then return resetUiState end if
  end if
  window.present()
  return void
end function

/// Updates `controller.motion.origin`, `controller.motion.velocity`, `camera.position`, `camera.yaw` and additional values during playable app `frameLoop`.
/// @param camera Mutable playable app record/storage; this routine assigns `camera.position`, `camera.yaw`, `camera.pitch`.
/// @param geometry Value used by `rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatal...`.
/// @param triangles Value used by `triangles=prepared.renderData`.
/// @param worldBatchState Value used by `worldBatchState=void`.
/// @param materialCatalog Value used by `if materialCatalog!=void then worldBatchState=playableWorldBatch.buildMaterials(triangles,materialCatalog,skyTextureFlags)`.
/// @param fogCatalog Value used by `if materialCatalog!=void and fogCatalog!=void then fogged=playableWorldBatch.attachFog(worldBatchState,triangles,fogCatalog)`.
/// @param dlightCatalog Value used by `if materialCatalog!=void and dlightCatalog!=void then lit=playableWorldBatch.attachDynamicLights(worldBatchState,triangles,dlightReceiveFlags,...`.
/// @param markCatalog Value used by `rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatal...`.
/// @param markState Value used by `markCount=playableMarks.update(markState,projectileEffects,shotEffects,current)`.
/// @param explosionCatalog Value used by `rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatal...`.
/// @param worldCache Value used by `prepared=worldSelection.prepareCachedRetained(worldCache,camera,worldConfig,preparedWorld)`.
/// @param worldConfig Visibility configuration; its runtime field is reserved for camera axes.
/// @param renderRuntime Rendering resources kept separate from visibility camera axes.
/// @param preparedWorld Previous visibility selection and retained triangle stream.
/// @param materialSlots Value used by `else worldBatchState=playableWorldBatch.build(triangles,materialSlots,skyTextureFlags) end if`.
/// @param skyTextureFlags Value used by `if materialCatalog!=void then worldBatchState=playableWorldBatch.buildMaterials(triangles,materialCatalog,skyTextureFlags)`.
/// @param dlightReceiveFlags Value used by `if materialCatalog!=void and dlightCatalog!=void then lit=playableWorldBatch.attachDynamicLights(worldBatchState,triangles,dlightReceiveFlags,...`.
/// @param skyCatalog Value used by `rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatal...`.
/// @param itemCatalog Item definitions and associated render resources.
/// @param projectileCatalog Value used by `rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatal...`.
/// @param projectileFxState Value used by `trailCount=projectileFx.update(projectileFxState,projectileEffects,current)`.
/// @param hudState Value used by `hud.setValues(hudState,itemState.stats.health,itemState.stats.armor,weaponState.ammo)`.
/// @param baseHudCatalog Value used by `if baseHudCatalog!=void then for each pickup in pickups baseHud.pickup(baseHudState,pickup.classname,pickupName(pickup.classname),current) end...`.
/// @param baseHudState Mutable playable app record/storage; this routine assigns `baseHudState.health`, `baseHudState.armor`, `baseHudState.ammo`, `baseHudState.weapon` and additional values.
/// @param menuCatalog Value used by `rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatal...`.
/// @param menuState Value used by `if menuOpen then menuAction=menu.step(menuState,window.keyDown(window.VK_UP),window.keyDown(window.VK_DOWN),enterDown)`.
/// @param matchMedia Value used by `rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatal...`.
/// @param itemState Mutable playable app record/storage; this routine assigns `itemState.stats.health`, `itemState.stats.armor`, `itemState.stats.ammo`, `itemState.stats.weapon`.
/// @param inventoryState Mutable playable app record/storage; this routine assigns `inventoryState.ammo[inventoryState.selectedWeapon]`.
/// @param weaponState Mutable playable app record/storage; this routine assigns `weaponState.cooldownRemaining`, `weaponState.triggerHeld`, `weaponState.ammo`.
/// @param targetState Record read through `targetState.score`.
/// @param renderTargets Value used by `syncRenderTargets(targetState,renderTargets,pelletHit,current)`.
/// @param modelAssets Loaded model resources used by the rendering operation.
/// @param combatState Mutable playable app record/storage; this routine assigns `combatState.weaponName`.
/// @param matchState Record read through `matchState.phase`.
/// @param playerState Mutable playable app record/storage; this routine assigns `playerState.weapon`, `playerState.ammo`, `playerState.position`, `playerState.yaw` and additional values.
/// @param enemyState Mutable playable app record/storage; this routine assigns `enemyState.events`.
/// @param eventState Value used by `enemyInputs=enemyEvents.update(eventState,targetState,enemyState,current)`.
/// @param playerProjectileState Record read through `playerProjectileState.impacts`.
/// @param controller Mutable playable app record/storage; this routine assigns `controller.motion.origin`, `controller.motion.velocity`.
/// @param fpsState Value used by `caption=fpsTitle.frame(fpsState,window.milliseconds64())`.
/// @param viewmodelTracker Value used by `bob=viewmodel.advance(viewmodelTracker,controller.motion.velocity,playableMovement.isGrounded(controller),current)`.
/// @param viewmodelSettings Value used by `if attachment!=void then viewmodelTransform=viewmodel.frameWeaponTransform(camera,bob,current,-1000,0.0,recoil,viewmodelSettings,attachment,we...`.
/// @param viewmodelCatalog Value used by `attachment=viewmodel.findAttachment(viewmodelCatalog,viewmodelClassname)`.
/// @param viewmodelAnimation Value used by `weaponFrame=viewmodel.sampleWeaponAnimation(viewmodelAnimation,weaponState.classname,current,combatState.lastFire)`.
/// @param barrelState Value used by `viewmodelBarrelAngle=weaponBarrel.advance(barrelState,current,weaponState.triggerHeld and not viewmodelSwitching)`.
/// @param spatialRuntime Value used by `if spatialRuntime!=void then`.
/// @param maxFrames Value used by `menuOpen=maxFrames<0`.
/// @param matchSounds Sequence read at `matchSounds[cue]`.
/// @param fireSound Value used by `selectedFireSound=fireSound`.
/// @param weaponSoundCatalog Value used by `if weaponSoundCatalog!=void then candidate=weaponSounds.pickupSound(weaponSoundCatalog,pickups[len(pickups)-1].classname)`.
/// @param enemyFireSound Value used by `if len(enemyShots)>0 and enemyFireSound!=void then ignored=try(audio.play(enemyFireSound)) end if`.
/// @param enemyImpactSound Value used by `if enemyShot.worldHit and enemyImpactSound!=void then ignored=try(audio.play(enemyImpactSound)) end if`.
/// @param pickupSound Value used by `selectedPickupSound=pickupSound`.
/// @param jumpSound Value used by `if jumped and jumpSound!=void then ignored=try(audio.play(jumpSound)) end if`.
/// @param painSound Value used by `else if painSound!=void then ignored=try(audio.play(painSound)) end if`.
/// @param deathSound Value used by `if deathSound!=void then ignored=try(audio.play(deathSound)) end if`.
function frameLoop(camera,geometry,triangles,worldBatchState,materialCatalog,fogCatalog,dlightCatalog,markCatalog,markState,explosionCatalog,worldCache,worldConfig,renderRuntime,preparedWorld,materialSlots,skyTextureFlags,dlightReceiveFlags,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,hudState,baseHudCatalog,baseHudState,menuCatalog,menuState,matchMedia,itemState,inventoryState,weaponState,targetState,renderTargets,modelAssets,combatState,matchState,playerState,enemyState,eventState,playerProjectileState,controller,fpsState,viewmodelTracker,viewmodelSettings,viewmodelCatalog,viewmodelAnimation,barrelState,spatialRuntime,maxFrames,matchSounds,fireSound,weaponSoundCatalog,enemyFireSound,enemyImpactSound,pickupSound,jumpSound,painSound,deathSound)
  previous=window.milliseconds64();frames=0;menuOpen=maxFrames<0;lastEnter=false;lastEscape=false;lastPreviousWeapon=false;lastNextWeapon=false;lastDigitWeapon=0;shotEffects=[];projectileEffects=[];pickupTriangles=[];updateMilliseconds=0;renderMilliseconds=0;matchView=void;lastMatchMessage="";matchCenter=void
  if maxFrames>=0 then started=playableMatch.start(matchState,previous);if started is error then return started end if;hudSelection=syncHudWeaponSelection(baseHudState,inventoryState,previous);if hudSelection is error then return hudSelection end if end if
  while not window.shouldClose() and (maxFrames<0 or frames<maxFrames)
    window.poll()
    enterDown=window.keyDown(window.VK_RETURN);escapeDown=window.keyDown(window.VK_ESCAPE)
    if menuOpen and escapeDown and not lastEscape then break end if
    menuAction=menu.ACTION_NONE
    if menuOpen then menuAction=menu.step(menuState,window.keyDown(window.VK_UP),window.keyDown(window.VK_DOWN),enterDown);if menuAction is error then return menuAction end if end if
    if menuOpen and menuAction==menu.ACTION_EXIT then break end if
    if menuOpen and menuAction==menu.ACTION_SINGLE_PLAYER then
      menuOpen=false
      if matchState.phase==playableMatch.PHASE_WAITING then started=playableMatch.start(matchState,window.milliseconds64());if started is error then return started end if end if
      hudSelection=syncHudWeaponSelection(baseHudState,inventoryState,window.milliseconds64());if hudSelection is error then return hudSelection end if
    end if
    if not menuOpen and escapeDown and not lastEscape then menuOpen=true end if
    current=window.milliseconds64();elapsed=current-previous;previous=current
    mouse=window.mouseDelta()
    if not menuOpen then
      matchView=playableMatch.update(matchState,current,combatState.score,combatState.deaths);if matchView is error then return matchView end if
      if matchView.message!=lastMatchMessage then
        cue=playableMatch.announcerCue(matchView.message)
        if cue>playableMatch.ANNOUNCER_NONE and matchSounds!=void and cue<len(matchSounds) and matchSounds[cue]!=void then ignored=try(audio.play(matchSounds[cue])) end if
        lastMatchMessage=matchView.message
        if matchView.message=="FIGHT!" or matchView.phase==playableMatch.PHASE_INTERMISSION then
          centerDuration=3000;if matchView.phase==playableMatch.PHASE_INTERMISSION then centerDuration=600000 end if
          matchCenter=baseMatchDisplay.centerPrint(matchView.message,current,144,16,centerDuration);if matchCenter is error then return matchCenter end if
        end if
      end if
      viewer.applyMouse(camera,mouse[0],mouse[1])
      previousTargets=captureEnemyPositions(targetState)
      targetCount=playableTargets.update(targetState,current);if targetCount is error then return targetCount end if
      restoreEnemyPositions(targetState,previousTargets)
      respawn=playablePlayer.pollRespawn(playerState,current);if respawn is error then return respawn end if
      if respawn.respawned then
        reservePlayerSpawn(targetState,playerState,respawn.spawnIndex)
        controller.motion.origin=[respawn.position[0],respawn.position[1],respawn.position[2]];controller.motion.velocity=[0.0,0.0,0.0]
        camera.position=controller.motion.origin;camera.yaw=respawn.yaw;camera.pitch=0.0
        resetInventory=weaponInventory.respawn(inventoryState,false);if resetInventory is error then return resetInventory end if
        respawnWeapon=weaponInventory.weaponDefinition(inventoryState.selectedWeapon);if respawnWeapon==void then return error(749,"respawn weapon definition missing") end if
        configured=playableWeapon.configure(weaponState,respawnWeapon.classname);if configured is error then return configured end if
        weaponState.cooldownRemaining=0;weaponState.triggerHeld=false;weaponState.ammo=weaponInventory.ammoFor(inventoryState,inventoryState.selectedWeapon)
        playerState.weapon=respawnWeapon.classname;playerState.ammo=weaponState.ammo
        itemState.stats.health=playerState.health;itemState.stats.armor=playerState.armor;itemState.stats.ammo=playerState.ammo;itemState.stats.weapon=playerState.weapon
        combatState.weaponName=pickupName(playerState.weapon)
        hudSelection=syncHudWeaponSelection(baseHudState,inventoryState,current);if hudSelection is error then return hudSelection end if
      end if
      shot=void;enemyShots=[];enemyState.events=[]
      if playerState.alive and matchView.phase!=playableMatch.PHASE_INTERMISSION then
        forward=0;if window.keyDown(window.VK_W) then forward=forward+1 end if;if window.keyDown(window.VK_S) then forward=forward-1 end if
        right=0;if window.keyDown(window.VK_D) then right=right+1 end if;if window.keyDown(window.VK_A) then right=right-1 end if
        jumped=playableMovement.step(controller,camera.yaw,forward,right,window.keyDown(window.VK_SPACE),elapsed)
        if jumped is error then return jumped end if
        camera.position=playableMovement.position(controller);playerState.position=camera.position;playerState.yaw=camera.yaw
        if jumped and jumpSound!=void then ignored=try(audio.play(jumpSound)) end if
        pickups=playableItems.updateInventory(itemState,camera.position,current,inventoryState,false);if pickups is error then return pickups end if
        if len(pickups)>0 then
          previousWeapon=playerState.weapon
          playerState.health=itemState.stats.health;playerState.armor=itemState.stats.armor;playerState.ammo=itemState.stats.ammo;playerState.weapon=itemState.stats.weapon
          combatState.weaponName=pickupName(playerState.weapon)
          weaponState.ammo=playerState.ammo
          if playerState.weapon!=previousWeapon then configured=playableWeapon.configure(weaponState,playerState.weapon);if configured is error then return configured end if;hudSelection=syncHudWeaponSelection(baseHudState,inventoryState,current);if hudSelection is error then return hudSelection end if end if
          selectedPickupSound=pickupSound
          if weaponSoundCatalog!=void then candidate=weaponSounds.pickupSound(weaponSoundCatalog,pickups[len(pickups)-1].classname);if candidate!=void then selectedPickupSound=candidate end if end if
          if selectedPickupSound!=void then ignored=try(audio.play(selectedPickupSound)) end if
          if baseHudCatalog!=void then for each pickup in pickups baseHud.pickup(baseHudState,pickup.classname,pickupName(pickup.classname),current) end for end if
        end if
        previousWeaponDown=window.keyDown(window.VK_Q);nextWeaponDown=window.keyDown(window.VK_E);digitWeapon=digitWeaponDown()
        if (previousWeaponDown and not lastPreviousWeapon) or (nextWeaponDown and not lastNextWeapon) or (digitWeapon!=0 and digitWeapon!=lastDigitWeapon) then
          inventoryState.ammo[inventoryState.selectedWeapon]=weaponState.ammo
          selectedWeapon=inventoryState.selectedWeapon
          if previousWeaponDown and not lastPreviousWeapon then selectedWeapon=weaponInventory.previousWeapon(inventoryState)
          else if nextWeaponDown and not lastNextWeapon then selectedWeapon=weaponInventory.nextWeapon(inventoryState)
          else if weaponInventory.selectDigit(inventoryState,digitWeapon) then selectedWeapon=inventoryState.selectedWeapon end if
          if selectedWeapon is error then return selectedWeapon end if
          selectedDef=weaponInventory.weaponDefinition(selectedWeapon)
          if selectedDef!=void and selectedDef.classname!=playerState.weapon then changed=applySelectedWeapon(inventoryState,weaponState,playerState,itemState,combatState);if changed is error then return changed end if;hudSelection=syncHudWeaponSelection(baseHudState,inventoryState,current);if hudSelection is error then return hudSelection end if end if
        end if
        attacks=enemyAi.step(controller.motion.context,enemyState,targetState,camera.position,current,elapsed);if attacks is error then return attacks end if
        collided=collideEnemyPositions(controller.motion.context,targetState,previousTargets);if collided is error then return collided end if
        enemyMuzzles=enemyAttackMuzzles(camera,targetState,modelAssets,itemCatalog,enemyState);if enemyMuzzles is error then return enemyMuzzles end if
        enemyShots=enemyHitscan.fire(controller.motion.context,enemyState,targetState,camera.position,enemyMuzzles,current);if enemyShots is error then return enemyShots end if
        if len(enemyShots)>0 and enemyFireSound!=void then ignored=try(audio.play(enemyFireSound)) end if
        attackDown=window.keyDown(window.VK_LBUTTON)
        if attackDown and weaponState.classname=="weapon_gauntlet" then attackDown=gauntletHasTarget(weaponState,camera,targetState);if attackDown is error then return attackDown end if end if
        shot=playableWeapon.step(weaponState,camera,attackDown,elapsed)
        if shot is error then return shot end if
        if weaponState.noAmmoEvent then
          selectedWeapon=weaponInventory.outOfAmmoChange(inventoryState);if selectedWeapon is error then return selectedWeapon end if
          changed=applySelectedWeapon(inventoryState,weaponState,playerState,itemState,combatState);if changed is error then return changed end if
          hudSelection=syncHudWeaponSelection(baseHudState,inventoryState,current);if hudSelection is error then return hudSelection end if
        end if
        if shot!=void then
          inventoryState.ammo[inventoryState.selectedWeapon]=weaponState.ammo;itemState.stats.ammo=weaponState.ammo;playerState.ammo=weaponState.ammo
          combatView.fire(combatState,current)
          if weaponState.classname=="weapon_shotgun" then
            basis=viewer.cameraBasis(camera)
            blast=playableShotgun.fire(controller.motion.context,targetState,shot.start,basis[0],weaponState.shotsFired&255,current);if blast is error then return blast end if
            hitCursor=0;pelletNumber=0
            for each pellet in blast.pellets
              pelletImpact=pellet.endPoint
              if pellet.targetIndex>=0 then
                pelletHit=blast.hits[hitCursor];hitCursor=hitCursor+1;pelletImpact=pelletHit.point
                syncRenderTargets(targetState,renderTargets,pelletHit,current)
              end if
              if pellet.targetIndex<0 and pellet.hit then shotEffects=shotEffects+[effects.weaponShot(weaponState.shotsFired*32+pelletNumber,"weapon_shotgun",pellet.start,pelletImpact,pellet.normal,true,current)]
              else shotEffects=shotEffects+[effects.defaultShot(pellet.start,pelletImpact,current)] end if
              pelletNumber=pelletNumber+1
            end for
            if blast.accuracyHit then combatView.registerHit(combatState,current) end if
            if blast.kills>0 then
              for killIndex=1 to blast.kills combatView.registerKill(combatState,current,targetState.score);if baseHudCatalog!=void then baseHud.frag(baseHudState,current) end if end for
            end if
          else if isPlayerProjectile(weaponState.classname) then
            basis=viewer.cameraBasis(camera)
            spawnedPlayerProjectile=playerProjectiles.spawn(playerProjectileState,weaponState.classname,shot.start,basis[0],current)
            if spawnedPlayerProjectile is error then return spawnedPlayerProjectile end if
          else
            combatHit=playableTargets.applyShot(targetState,shot,weaponState.damage,current);if combatHit is error then return combatHit end if
            impact=shot.endPoint
            if combatHit!=void then
              impact=combatHit.point;combatView.registerHit(combatState,current)
              if combatHit.killed then combatView.registerKill(combatState,current,targetState.score);if baseHudCatalog!=void then baseHud.frag(baseHudState,current) end if end if
            end if
            syncRenderTargets(targetState,renderTargets,combatHit,current)
            if weaponState.classname!="weapon_gauntlet" or combatHit!=void then
              if combatHit==void and shot.hit then shotEffects=shotEffects+[effects.weaponShot(weaponState.shotsFired,weaponState.classname,shot.start,impact,shot.normal,true,current)]
              else shotEffects=shotEffects+[effects.defaultShot(shot.start,impact,current)] end if
            end if
          end if
          selectedFireSound=fireSound
          if weaponSoundCatalog!=void then candidate=weaponSounds.fireSound(weaponSoundCatalog,weaponState.classname,weaponState.shotsFired-1);if candidate!=void then selectedFireSound=candidate end if end if
          if selectedFireSound!=void then ignored=try(audio.play(selectedFireSound)) end if
        end if
      end if
      if shot==void then syncRenderTargets(targetState,renderTargets,void,current) end if
      for each enemyShot in enemyShots
        if enemyShot.worldHit then shotEffects=shotEffects+[effects.weaponShot(current*8+enemyShot.attacker,"weapon_machinegun",enemyShot.start,enemyShot.endPoint,enemyShot.normal,true,current)]
        else shotEffects=shotEffects+[effects.defaultShot(enemyShot.start,enemyShot.endPoint,current)] end if
        if enemyShot.playerHit and playerState.alive then
          damage=playablePlayer.applyNormalDamage(playerState,enemyShot.damage,current);if damage is error then return damage end if
          if not damage.ignored and damage.taken>0 then
            combatView.takeDamage(combatState,current,damage.taken,enemyShot.side)
            if damage.killed then
              combatView.registerDeath(combatState)
              if deathSound!=void then ignored=try(audio.play(deathSound)) end if
            else if painSound!=void then ignored=try(audio.play(painSound)) end if
          end if
        end if
        if enemyShot.worldHit and enemyImpactSound!=void then ignored=try(audio.play(enemyImpactSound)) end if
      end for
      playerProjectileDamage=playerProjectiles.update(controller.motion.context,playerProjectileState,targetState,current);if playerProjectileDamage is error then return playerProjectileDamage end if
      for each playerImpact in playerProjectileState.impacts
        for each dealt in playerImpact.damages
          if dealt.amount>0 then combatView.registerHit(combatState,current);syncRenderTargets(targetState,renderTargets,dealt,current) end if
          if dealt.killed then combatView.registerKill(combatState,current,targetState.score);if baseHudCatalog!=void then baseHud.frag(baseHudState,current) end if end if
        end for
        if playerImpact.kind!="expired" and weaponSoundCatalog!=void then
          selectedImpactSound=weaponSounds.impactSound(weaponSoundCatalog,playerImpact.classname,playerImpact.id)
          if selectedImpactSound!=void then ignored=try(audio.play(selectedImpactSound)) end if
        end if
      end for
      projectileEffects=playerProjectileSnapshots(projectileEffects,playerProjectileState,current)
      trailCount=projectileFx.update(projectileFxState,projectileEffects,current);if trailCount is error then return trailCount end if
      markCount=playableMarks.update(markState,projectileEffects,shotEffects,current);if markCount is error then return markCount end if
      itemState.stats.health=playerState.health;itemState.stats.armor=playerState.armor
      enemyInputs=enemyEvents.update(eventState,targetState,enemyState,current);if enemyInputs is error then return enemyInputs end if
      shotEffects=effects.liveEffects(shotEffects,current)
      hud.setValues(hudState,itemState.stats.health,itemState.stats.armor,weaponState.ammo)
      if baseHudCatalog!=void then
        baseHudState.health=itemState.stats.health;baseHudState.armor=itemState.stats.armor;baseHudState.ammo=weaponState.ammo;baseHudState.weapon=playerState.weapon
        baseHudState.score=combatState.score;baseHudState.kills=combatState.kills;baseHudState.deaths=combatState.deaths
      end if
      if frames%ITEM_POSE_INTERVAL==0 then pickupTriangles=pickupModelTriangles(camera,itemCatalog,itemState.items,current) end if
      if frames>0 and frames%WORLD_SELECTION_INTERVAL==0 then
        prepared=worldSelection.prepareCachedRetained(worldCache,camera,worldConfig,preparedWorld);if prepared is error then return prepared end if
        if not worldSelection.sameFaces(preparedWorld.selection.faceIndexes,prepared.selection.faceIndexes) then
          triangles=prepared.renderData
          refreshed=void
          if materialCatalog!=void and worldBatchState!=void then refreshed=playableWorldBatch.refreshMaterials(worldBatchState,triangles,materialCatalog,skyTextureFlags);if refreshed is error then return refreshed end if end if
          if refreshed!=void and refreshed!=false then worldBatchState=refreshed
          else if materialCatalog!=void then worldBatchState=playableWorldBatch.buildMaterials(triangles,materialCatalog,skyTextureFlags)
          else worldBatchState=playableWorldBatch.build(triangles,materialSlots,skyTextureFlags) end if
          if worldBatchState is error then return worldBatchState end if
          if materialCatalog!=void and fogCatalog!=void then fogged=playableWorldBatch.attachFog(worldBatchState,triangles,fogCatalog);if fogged is error then return fogged end if end if
          if materialCatalog!=void and dlightCatalog!=void then lit=playableWorldBatch.attachDynamicLights(worldBatchState,triangles,dlightReceiveFlags,dlightCatalog);if lit is error then return lit end if end if
        end if
        preparedWorld=prepared
      end if
    end if
    viewmodelTransform=void;viewmodelClassname=weaponState.classname;viewmodelBarrelAngle=0.0;viewmodelSwitching=false
    if not menuOpen then
      bob=viewmodel.advance(viewmodelTracker,controller.motion.velocity,playableMovement.isGrounded(controller),current);if bob is error then return bob end if
      recoil=combatView.pulse(combatState,current).recoil
      weaponFrame=viewmodel.sampleWeaponAnimation(viewmodelAnimation,weaponState.classname,current,combatState.lastFire);if weaponFrame is error then return weaponFrame end if
      viewmodelClassname=weaponFrame.classname;viewmodelSwitching=weaponFrame.switching;attachment=viewmodel.findAttachment(viewmodelCatalog,viewmodelClassname)
      viewmodelBarrelAngle=weaponBarrel.advance(barrelState,current,weaponState.triggerHeld and not viewmodelSwitching);if viewmodelBarrelAngle is error then return viewmodelBarrelAngle end if
      if attachment!=void then viewmodelTransform=viewmodel.frameWeaponTransform(camera,bob,current,-1000,0.0,recoil,viewmodelSettings,attachment,weaponFrame.oldFrame,weaponFrame.frame,weaponFrame.backlerp);if viewmodelTransform is error then return viewmodelTransform end if end if
      if spatialRuntime!=void then
        listenerAxes=viewer.cameraBasis(camera)
        for ambientChunk=0 to 2
          ambientSubmitted=spatialAmbient.pump(spatialRuntime,camera.position,listenerAxes[1]);if ambientSubmitted is error then return ambientSubmitted end if
          if not ambientSubmitted then break end if
        end for
      end if
    end if
    visibleTargets=renderTargets
    if not menuOpen then visibleTargets=visibleTargetViews(enemyState,renderTargets,current) end if
    renderStarted=window.milliseconds64();updateMilliseconds=updateMilliseconds+(renderStarted-current)
    rendered=render(camera,geometry,worldBatchState,materialCatalog,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,markState,markCatalog,explosionCatalog,renderRuntime,pickupTriangles,hudState,baseHudCatalog,baseHudState,menuCatalog,menuState,matchMedia,itemState,playerState,shotEffects,projectileEffects,renderTargets,visibleTargets,modelAssets,eventState,enemyState,weaponState,combatState,matchState,matchView,matchCenter,viewmodelTransform,viewmodelClassname,viewmodelBarrelAngle,viewmodelSwitching,current,menuOpen);if rendered is error then return rendered end if;renderMilliseconds=renderMilliseconds+(window.milliseconds64()-renderStarted);frames=frames+1
    caption=fpsTitle.frame(fpsState,window.milliseconds64());if caption is error then return caption end if
    if caption!=void and not window.setTitle(caption) then return error(7489,"could not update preview window title") end if
    lastEnter=enterDown;lastEscape=escapeDown;lastPreviousWeapon=window.keyDown(window.VK_Q);lastNextWeapon=window.keyDown(window.VK_E);lastDigitWeapon=digitWeaponDown()
    if window.milliseconds64()-current<1 then time.sleep(1) end if
  end while
  if frames>0 then print "Frame profile: update "+str(updateMilliseconds/frames)+" ms, render "+str(renderMilliseconds/frames)+" ms" end if
  return frames
end function

/// Calls `mq3.client.cgame_info.loadingString`, `mq3.platform.playable_window.showLoading` from playable app `showNativeLoading`. The final path returns `window.showLoading(progress,state.infoScreenText)`.
/// @param state Record read through `state.infoScreenText`.
/// @param progress Value used by `return window.showLoading(progress,state.infoScreenText)`.
/// @param text Text consumed or emitted by `showNativeLoading` in the playable app path.
function showNativeLoading(state,progress,text)
  cgameInfo.loadingString(state,text);return window.showLoading(progress,state.infoScreenText)
end function

/// Calls `mq3.platform.playable_window.open`, `mq3.client.cgame_info.create`, `mq3.client.playable_app.showNativeLoading` and additional helpers from playable app `runLimited`. The final path returns `result`.
/// @param map Record read through `map.data`, `map.counts`.
/// @param maxFrames Value used by `result=try(frameLoop(camera,geometry,triangles,worldBatchState,catalog,fogCatalog,dlightCatalog,markCatalog,markState,explosionCatalog,worldCa...`.
/// @param sound Sound handle or asset name passed to the audio action.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
function runLimited(map,maxFrames,sound,archive)
  opened=window.open(WIDTH,HEIGHT);if opened is error then return opened end if
  nativeLoading=cgameInfo.create()
  loading=showNativeLoading(nativeLoading,15,"Preparing map");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  geometry=preview.wireframe(map,[],MAX_LINES);if geometry is error then window.shutdown();return geometry end if
  world=collision.load(map.data);if world is error then window.shutdown();return world end if
  loading=showNativeLoading(nativeLoading,16,"Loading collision and lighting");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  lightGrid=playableLightGrid.load(map);if lightGrid is error then window.shutdown();return lightGrid end if
  playerState=playablePlayer.load(map);if playerState is error then window.shutdown();return playerState end if
  camera=viewer.camera(playerState.position,playerState.yaw,0.0,320.0,0.12);if camera is error then window.shutdown();return camera end if
  worldConfig=worldSelection.defaults(WIDTH,HEIGHT);if worldConfig is error then window.shutdown();return worldConfig end if
  // SelectionConfig.runtime accepts camera axes, while draw needs resources.
  // Keeping the two separate lets native PVS filtering use cameraBasis(camera).
  renderRuntime=RenderRuntime(lightGrid,world,void)
  worldConfig.horizontalFov=HORIZONTAL_FOV
  worldConfig.triangleBudget=20000
  worldCache=worldSelection.buildCache(map,worldConfig.patchError);if worldCache is error then window.shutdown();return worldCache end if
  loading=showNativeLoading(nativeLoading,17,"Building visibility cache");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  preparedWorld=worldSelection.prepareCached(worldCache,camera,worldConfig);if preparedWorld is error then window.shutdown();return preparedWorld end if
  triangles=preparedWorld.renderData
  controller=playableMovement.create(world,camera.position);if controller is error then window.shutdown();return controller end if
  itemState=playableItems.load(map);if itemState is error then window.shutdown();return itemState end if
  inventoryState=weaponInventory.create(false);if inventoryState is error then window.shutdown();return inventoryState end if
  weaponState=playableWeapon.create(world);if weaponState is error then window.shutdown();return weaponState end if
  weaponState.capacity=200;weaponState.ammo=weaponInventory.ammoFor(inventoryState,inventoryState.selectedWeapon)
  playerState.ammo=weaponState.ammo;playerState.weapon="weapon_machinegun"
  targetState=playableTargets.load(map,playerState.spawnIndex);if targetState is error then window.shutdown();return targetState end if
  enemyState=enemyAi.state(targetState,0);if enemyState is error then window.shutdown();return enemyState end if
  eventState=enemyEvents.state(targetState,0);if eventState is error then window.shutdown();return eventState end if
  playerProjectileState=playerProjectiles.create(0);if playerProjectileState is error then window.shutdown();return playerProjectileState end if
  projectileFxState=projectileFx.create()
  markState=playableMarks.create()
  renderTargets=createRenderTargets(targetState)
  combatState=combatView.state(pickupName(playerState.weapon))
  matchState=playableMatch.create(10,5,3000);if matchState is error then window.shutdown();return matchState end if
  loading=showNativeLoading(nativeLoading,18,"Preparing arena");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  shaderScripts=void
  if archive!=void then loadedScripts=try(materials.buildScriptIndex(archive));if not (loadedScripts is error) then shaderScripts=loadedScripts end if end if
  loading=showNativeLoading(nativeLoading,27,"Indexing shaders");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  fogCatalog=void
  if shaderScripts!=void and map.counts[12]>0 then loadedFog=try(playableFog.load(map,shaderScripts[0]));if not (loadedFog is error) then fogCatalog=loadedFog end if end if
  catalog=void
  if archive!=void and shaderScripts!=void then
    loadedCatalog=try(materials.loadIndexed(archive,map,256,LIGHTMAP_SLOTS,shaderScripts[0],shaderScripts[1]))
    if not (loadedCatalog is error) then catalog=loadedCatalog end if
  end if
  loading=showNativeLoading(nativeLoading,42,"Loading world textures");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  if catalog!=void then
    configuredCache=worldSelection.setIndexedCulling(worldCache,shaderScripts[0]);if configuredCache is error then window.shutdown();return configuredCache end if
    preparedWorld=worldSelection.prepareCached(worldCache,camera,worldConfig);if preparedWorld is error then window.shutdown();return preparedWorld end if;triangles=preparedWorld.renderData
  end if
  projectileCatalog=void
  if archive!=void then
    projectileFirst=LIGHTMAP_SLOTS;if catalog!=void then projectileFirst=LIGHTMAP_SLOTS+catalog.textureCount end if
    availableProjectileSlots=PLAYER_TEXTURE_FIRST_SLOT-projectileFirst
    if availableProjectileSlots>MAX_PROJECTILE_TEXTURES then availableProjectileSlots=MAX_PROJECTILE_TEXTURES end if
    if availableProjectileSlots>0 then
      loadedProjectiles=try(projectileModels.loadCatalog(archive,projectileFirst,availableProjectileSlots))
      if not (loadedProjectiles is error) then projectileCatalog=loadedProjectiles end if
    end if
  end if
  loading=showNativeLoading(nativeLoading,54,"Loading effects and sky");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  skyCatalog=void
  if archive!=void then
    skyFirst=LIGHTMAP_SLOTS;if catalog!=void then skyFirst=LIGHTMAP_SLOTS+catalog.textureCount end if
    if projectileCatalog!=void then skyFirst=projectileCatalog.firstTextureSlot+len(projectileCatalog.textures) end if
    skySlots=PLAYER_TEXTURE_FIRST_SLOT-skyFirst
    if skySlots>=playableSky.REQUIRED_TEXTURES and shaderScripts!=void then
      loadedSky=try(playableSky.loadMap(archive,map,shaderScripts[0],skyFirst,skySlots));if not (loadedSky is error) then skyCatalog=loadedSky end if
    end if
  end if
  if fogCatalog!=void then
    fogTextureSlot=LIGHTMAP_SLOTS;if catalog!=void then fogTextureSlot=LIGHTMAP_SLOTS+catalog.textureCount end if
    if projectileCatalog!=void then fogTextureSlot=projectileCatalog.firstTextureSlot+len(projectileCatalog.textures) end if
    if skyCatalog!=void then fogTextureSlot=skyCatalog.firstTextureSlot+skyCatalog.textureCount end if
    if fogTextureSlot<PLAYER_TEXTURE_FIRST_SLOT then assignedFog=playableFog.assignTexture(fogCatalog,fogTextureSlot);if assignedFog is error then fogCatalog=void end if else fogCatalog=void end if
  end if
  dlightCatalog=void
  if catalog!=void then
    dlightTextureSlot=LIGHTMAP_SLOTS+catalog.textureCount;if projectileCatalog!=void then dlightTextureSlot=projectileCatalog.firstTextureSlot+len(projectileCatalog.textures) end if;if skyCatalog!=void then dlightTextureSlot=skyCatalog.firstTextureSlot+skyCatalog.textureCount end if;if fogCatalog!=void then dlightTextureSlot=fogCatalog.textureSlot+1 end if
    if dlightTextureSlot<PLAYER_TEXTURE_FIRST_SLOT then createdDlights=try(dynamicLights.createCatalog(dlightTextureSlot));if not (createdDlights is error) then dlightCatalog=createdDlights end if end if
  end if
  markCatalog=void
  if archive!=void then
    markTextureSlot=LIGHTMAP_SLOTS;if catalog!=void then markTextureSlot=LIGHTMAP_SLOTS+catalog.textureCount end if;if projectileCatalog!=void then markTextureSlot=projectileCatalog.firstTextureSlot+len(projectileCatalog.textures) end if;if skyCatalog!=void then markTextureSlot=skyCatalog.firstTextureSlot+skyCatalog.textureCount end if;if fogCatalog!=void then markTextureSlot=fogCatalog.textureSlot+1 end if;if dlightCatalog!=void then markTextureSlot=dlightCatalog.textureSlot+1 end if
    if markTextureSlot+4<=PLAYER_TEXTURE_FIRST_SLOT then loadedMarks=try(playableMarks.load(archive,markTextureSlot,4));if not (loadedMarks is error) then markCatalog=loadedMarks end if end if
  end if
  shadowCatalog=void
  if archive!=void then
    shadowTextureSlot=LIGHTMAP_SLOTS;if catalog!=void then shadowTextureSlot=LIGHTMAP_SLOTS+catalog.textureCount end if;if projectileCatalog!=void then shadowTextureSlot=projectileCatalog.firstTextureSlot+len(projectileCatalog.textures) end if;if skyCatalog!=void then shadowTextureSlot=skyCatalog.firstTextureSlot+skyCatalog.textureCount end if;if fogCatalog!=void then shadowTextureSlot=fogCatalog.textureSlot+1 end if;if dlightCatalog!=void then shadowTextureSlot=dlightCatalog.textureSlot+1 end if;if markCatalog!=void then shadowTextureSlot=markCatalog.firstTextureSlot+markCatalog.textureCount end if
    if shadowTextureSlot<PLAYER_TEXTURE_FIRST_SLOT then loadedShadow=try(playerShadows.load(archive,shadowTextureSlot));if not (loadedShadow is error) then shadowCatalog=loadedShadow end if end if
  end if
  renderRuntime.shadowCatalog=shadowCatalog
  explosionCatalog=void
  if archive!=void then
    explosionTextureSlot=LIGHTMAP_SLOTS;if catalog!=void then explosionTextureSlot=LIGHTMAP_SLOTS+catalog.textureCount end if;if projectileCatalog!=void then explosionTextureSlot=projectileCatalog.firstTextureSlot+len(projectileCatalog.textures) end if;if skyCatalog!=void then explosionTextureSlot=skyCatalog.firstTextureSlot+skyCatalog.textureCount end if;if fogCatalog!=void then explosionTextureSlot=fogCatalog.textureSlot+1 end if;if dlightCatalog!=void then explosionTextureSlot=dlightCatalog.textureSlot+1 end if;if markCatalog!=void then explosionTextureSlot=markCatalog.firstTextureSlot+markCatalog.textureCount end if;if shadowCatalog!=void then explosionTextureSlot=shadowCatalog.textureSlot+1 end if
    if explosionTextureSlot+playableExplosions.MAX_TEXTURES<=PLAYER_TEXTURE_FIRST_SLOT then loadedExplosions=try(playableExplosions.load(archive,explosionTextureSlot,playableExplosions.MAX_TEXTURES));if not (loadedExplosions is error) then explosionCatalog=loadedExplosions end if end if
  end if
  modelAssets=void;if shaderScripts!=void then modelAssets=archivePlayerAssets(archive,shaderScripts[0]) end if
  loading=showNativeLoading(nativeLoading,65,"Loading player and item models");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  itemCatalog=void
  viewmodelCatalog=void
  if archive!=void then
    loadedViewmodels=try(viewmodel.loadCatalog(archive,itemClassnames(itemState.items)));if not (loadedViewmodels is error) then viewmodelCatalog=loadedViewmodels end if
    itemTextureFirst=firstFreeModelTexture(modelAssets);itemTextureCount=MAX_NATIVE_TEXTURE_SLOTS-itemTextureFirst
    if itemTextureCount>MAX_ITEM_TEXTURES then itemTextureCount=MAX_ITEM_TEXTURES end if
    if itemTextureCount>0 then
      loadedItems=try(itemModels.loadCatalog(archive,itemClassnames(itemState.items),itemTextureFirst,itemTextureCount,MAX_ITEM_MODELS))
      if not (loadedItems is error) then itemCatalog=loadedItems end if
    end if
  end if
  loading=showNativeLoading(nativeLoading,76,"Loading HUD and menus");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  playableItems.setStats(itemState,playerState.health,playerState.armor,playerState.ammo,playerState.weapon)
  hudState=hud.state(playerState.health,playerState.armor,playerState.ammo,"READY","WASD MOVE  MOUSE1 FIRE  SPACE JUMP")
  baseHudCatalog=void;baseHudState=baseHud.state(playerState.health,playerState.armor,playerState.ammo,playerState.weapon,0,0,0)
  if archive!=void then
    hudTextureFirst=LIGHTMAP_SLOTS;if catalog!=void then hudTextureFirst=LIGHTMAP_SLOTS+catalog.textureCount end if
    if projectileCatalog!=void then hudTextureFirst=projectileCatalog.firstTextureSlot+len(projectileCatalog.textures) end if
    if skyCatalog!=void then hudTextureFirst=skyCatalog.firstTextureSlot+skyCatalog.textureCount end if
    if fogCatalog!=void then hudTextureFirst=fogCatalog.textureSlot+1 end if
    if dlightCatalog!=void then hudTextureFirst=dlightCatalog.textureSlot+1 end if
    if markCatalog!=void then hudTextureFirst=markCatalog.firstTextureSlot+markCatalog.textureCount end if
    if shadowCatalog!=void then hudTextureFirst=shadowCatalog.textureSlot+1 end if
    if explosionCatalog!=void then hudTextureFirst=explosionCatalog.firstTextureSlot+explosionCatalog.textureCount end if
    hudTextureCount=PLAYER_TEXTURE_FIRST_SLOT-hudTextureFirst
    loadedHud=try(baseHud.load(archive,hudTextureFirst,hudTextureCount));if not (loadedHud is error) then baseHudCatalog=loadedHud end if
  end if
  menuCatalog=void
  menuState=menu.state()
  if archive!=void then
    menuTextureFirst=firstFreeMenuTexture(modelAssets,itemCatalog,baseHudCatalog);menuTextureCount=MAX_NATIVE_TEXTURE_SLOTS-menuTextureFirst
    loadedMenu=try(menu.load(archive,menuTextureFirst,menuTextureCount));if not (loadedMenu is error) then menuCatalog=loadedMenu end if
  end if
  matchMedia=void
  if archive!=void then
    matchTextureSlot=firstFreeMenuTexture(modelAssets,itemCatalog,baseHudCatalog)
    if menuCatalog!=void then matchTextureSlot=menuCatalog.firstTextureSlot+menuCatalog.textureCount end if
    if matchTextureSlot<MAX_NATIVE_TEXTURE_SLOTS then loadedMatch=try(baseMatchDisplay.load(archive,matchTextureSlot));if not (loadedMatch is error) then matchMedia=loadedMatch end if end if
  end if
  ambientCatalog=void
  if archive!=void then loadedAmbient=try(ambientSounds.load(map,archive));if not (loadedAmbient is error) then ambientCatalog=loadedAmbient end if end if
  spatialRuntime=void
  if ambientCatalog!=void then loadedSpatial=try(spatialAmbient.create(ambientCatalog));if not (loadedSpatial is error) then spatialRuntime=loadedSpatial end if end if
  loading=showNativeLoading(nativeLoading,86,"Starting audio");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  audioReady=try(audio.init())
  if spatialRuntime!=void then spatialStarted=try(spatialAmbient.start(spatialRuntime));if spatialStarted is error then spatialRuntime=void end if end if
  weaponSoundCatalog=void
  if archive!=void then loadedWeaponSounds=try(weaponSounds.load(archive));if not (loadedWeaponSounds is error) then weaponSoundCatalog=loadedWeaponSounds end if end if
  fireSound=archiveSound(archive,"sound/weapons/machinegun/machgf1b.wav")
  enemyFireSound=archiveSound(archive,"sound/weapons/machinegun/machgf1b.wav")
  enemyImpactSound=archiveSound(archive,"sound/weapons/machinegun/ric1.wav")
  pickupSound=archiveSound(archive,"sound/misc/w_pkup.wav")
  jumpSound=archiveSound(archive,"sound/player/sarge/jump1.wav")
  painSound=archiveSound(archive,"sound/player/sarge/pain100_1.wav")
  deathSound=archiveSound(archive,"sound/player/sarge/death1.wav")
  threeSound=archiveSound(archive,"sound/feedback/three.wav")
  twoSound=archiveSound(archive,"sound/feedback/two.wav")
  oneSound=archiveSound(archive,"sound/feedback/one.wav")
  if audioReady is error then sound=void;fireSound=void;weaponSoundCatalog=void;enemyFireSound=void;enemyImpactSound=void;pickupSound=void;jumpSound=void;painSound=void;deathSound=void;threeSound=void;twoSound=void;oneSound=void end if
  matchSounds=[void,threeSound,twoSound,oneSound,sound]
  soundCount=0
  if sound!=void then soundCount=soundCount+1 end if
  if fireSound!=void then soundCount=soundCount+1 end if
  if enemyFireSound!=void then soundCount=soundCount+1 end if
  if enemyImpactSound!=void then soundCount=soundCount+1 end if
  if pickupSound!=void then soundCount=soundCount+1 end if
  if jumpSound!=void then soundCount=soundCount+1 end if
  if painSound!=void then soundCount=soundCount+1 end if
  if deathSound!=void then soundCount=soundCount+1 end if
  if threeSound!=void then soundCount=soundCount+1 end if
  if twoSound!=void then soundCount=soundCount+1 end if
  if oneSound!=void then soundCount=soundCount+1 end if
  if weaponSoundCatalog!=void then soundCount=soundCount+len(weaponSoundCatalog.clips) end if
  ambientSoundCount=0;if spatialRuntime!=void then ambientSoundCount=len(spatialRuntime.mix.sources) end if;soundCount=soundCount+ambientSoundCount
  if archive!=void then
    if catalog!=void then
      uploadedMaterials=playableWorldBatch.uploadMaterials(catalog);if uploadedMaterials is error then window.shutdown();return uploadedMaterials end if
    end if
    if projectileCatalog!=void then for each texture in projectileCatalog.textures if not window.uploadTexture(texture.slot,texture.image.pixels,texture.image.width,texture.image.height) then window.shutdown();return error(7488,"could not upload projectile texture") end if end for end if
    if skyCatalog!=void then uploadedSky=playableSky.upload(skyCatalog);if uploadedSky is error then window.shutdown();return uploadedSky end if end if
    if fogCatalog!=void then uploadedFog=playableFog.upload(fogCatalog);if uploadedFog is error then window.shutdown();return uploadedFog end if end if
    if dlightCatalog!=void then uploadedDlights=dynamicLights.upload(dlightCatalog);if uploadedDlights is error then window.shutdown();return uploadedDlights end if end if
    if markCatalog!=void then uploadedMarks=playableMarks.upload(markCatalog);if uploadedMarks is error then window.shutdown();return uploadedMarks end if end if
    if shadowCatalog!=void then uploadedShadow=playerShadows.upload(shadowCatalog);if not uploadedShadow then window.shutdown();return error(7488,"could not upload player-shadow texture") end if end if
    if explosionCatalog!=void then uploadedExplosions=playableExplosions.upload(explosionCatalog);if uploadedExplosions is error then window.shutdown();return uploadedExplosions end if end if
    if modelAssets!=void then
      uploaded=[]
      for each texture in modelAssets.textures
        window.poll()
        seen=false;for each slot in uploaded if slot==texture.slot then seen=true end if end for
        if not seen then
          if not window.uploadTexture(texture.slot,texture.image.pixels,texture.image.width,texture.image.height) then window.shutdown();return error(7488,"could not upload player texture") end if
          uploaded=uploaded+[texture.slot]
        end if
      end for
    end if
    if itemCatalog!=void then
      for each texture in itemCatalog.textures
        window.poll()
        if not window.uploadTexture(texture.slot,texture.image.pixels,texture.image.width,texture.image.height) then window.shutdown();return error(7488,"could not upload item texture") end if
      end for
    end if
    if baseHudCatalog!=void then uploadedHud=baseHud.upload(baseHudCatalog);if uploadedHud is error then window.shutdown();return uploadedHud end if end if
    if menuCatalog!=void then uploadedMenu=menu.upload(menuCatalog);if uploadedMenu is error then window.shutdown();return uploadedMenu end if end if
    if matchMedia!=void then uploadedMatch=baseMatchDisplay.upload(matchMedia);if uploadedMatch is error then window.shutdown();return uploadedMatch end if end if
  end if
  loading=showNativeLoading(nativeLoading,94,"Uploading renderer assets");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  materialSlots=array(map.counts[1],-1)
  skyTextureFlags=array(map.counts[1],false)
  dlightReceiveFlags=array(map.counts[1],false)
  for textureIndex=0 to map.counts[1]-1
    mapShader=materials.shaderName(map,textureIndex);if mapShader is error then window.shutdown();return mapShader end if
    if shaderScripts!=void then skyTextureFlags[textureIndex]=playableSky.isSkyShaderIndexed(shaderScripts[0],mapShader) else skyTextureFlags[textureIndex]=playableSky.isSkyShader(mapShader) end if
    surfaceFlags=materials.shaderSurfaceFlags(map,textureIndex);if surfaceFlags is error then window.shutdown();return surfaceFlags end if;dlightReceiveFlags[textureIndex]=not skyTextureFlags[textureIndex] and (surfaceFlags & 0x20000)==0
  end for
  if catalog!=void then for each material in catalog.materials materialSlots[material.textureIndex]=material.slot;if material.sort>3.0 then dlightReceiveFlags[material.textureIndex]=false end if end for end if
  worldBatchState=void
  if catalog!=void then worldBatchState=playableWorldBatch.buildMaterials(triangles,catalog,skyTextureFlags)
  else worldBatchState=playableWorldBatch.build(triangles,materialSlots,skyTextureFlags) end if
  if worldBatchState is error then window.shutdown();return worldBatchState end if
  if catalog!=void and fogCatalog!=void then fogged=playableWorldBatch.attachFog(worldBatchState,triangles,fogCatalog);if fogged is error then window.shutdown();return fogged end if end if
  if catalog!=void and dlightCatalog!=void then lit=playableWorldBatch.attachDynamicLights(worldBatchState,triangles,dlightReceiveFlags,dlightCatalog);if lit is error then window.shutdown();return lit end if end if
  loading=showNativeLoading(nativeLoading,97,"Building world geometry");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  lightmapCount=map.counts[14]
  if lightmapCount>LIGHTMAP_SLOTS then
    print "Warning: map has "+str(lightmapCount)+" lightmaps, but only "+str(LIGHTMAP_SLOTS)+" texture slots are available."
    lightmapCount=LIGHTMAP_SLOTS
  end if
  for index=0 to lightmapCount-1
    window.poll()
    pixels=renderData.lightmapRgba(map,index);if pixels is error then window.shutdown();return pixels end if
    if not window.uploadTexture(index,pixels,128,128) then window.shutdown();return error(7484,"could not upload BSP lightmap") end if
  end for
  loading=showNativeLoading(nativeLoading,100,"Entering arena");if loading is error then window.shutdown();return loading end if;if not loading then window.shutdown();return 0 end if
  fpsState=fpsTitle.create("q3dm1",window.milliseconds64());if fpsState is error then window.shutdown();return fpsState end if
  if not window.setTitle(fpsTitle.initialTitle(fpsState)) then window.shutdown();return error(7489,"could not set preview window title") end if
  print "MiniQuake3 playable preview"
  print "Enter: play, WASD: move, mouse: look/fire, Space: jump, Escape: menu"
  print "Gameplay items: "+str(len(itemState.items))+" ammo: "+str(weaponState.ammo)
  print "Gameplay targets: "+str(len(targetState.targets))
  modelTriangleCount=len(animatedPlayerTriangles(modelAssets,0))
  playerTextureCount=0
  if modelAssets!=void then
    playerSlots=[]
    for each texture in modelAssets.textures
      seen=false;for each slot in playerSlots if slot==texture.slot then seen=true end if end for
      if not seen then playerSlots=playerSlots+[texture.slot] end if
    end for
    playerTextureCount=len(playerSlots)
  end if
  print "MD3 target triangles: "+str(modelTriangleCount)+" player textures: "+str(playerTextureCount)
  itemModelCount=0;itemTextureCount=0
  if itemCatalog!=void then itemModelCount=len(itemCatalog.assets);itemTextureCount=len(itemCatalog.textures) end if
  print "MD3 item models: "+str(itemModelCount)+" item textures: "+str(itemTextureCount)
  barrelModelCount=0
  if itemCatalog!=void then for each name in weaponBarrel.classnames() if itemModels.find(itemCatalog,name)!=void then barrelModelCount=barrelModelCount+1 end if end for end if
  print "Retail weapon barrels: "+str(barrelModelCount)
  hudTextureCount=0;if baseHudCatalog!=void then hudTextureCount=baseHudCatalog.textureCount end if
  print "Baseq3 HUD textures: "+str(hudTextureCount)
  menuTextureCount=0;if menuCatalog!=void then menuTextureCount=menuCatalog.textureCount end if
  print "Baseq3 menu textures: "+str(menuTextureCount)
  matchFontCount=0;if matchMedia!=void then matchFontCount=1 end if
  print "Baseq3 match font: "+str(matchFontCount)
  projectileAssetCount=0;projectileTextureCount=0
  if projectileCatalog!=void then projectileAssetCount=len(projectileCatalog.assets);projectileTextureCount=len(projectileCatalog.textures) end if
  print "Retail projectile assets: "+str(projectileAssetCount)+" textures: "+str(projectileTextureCount)
  skyTextureCount=0;if skyCatalog!=void then skyTextureCount=skyCatalog.textureCount end if
  skyShader="none";if skyCatalog!=void then skyShader=skyCatalog.shaderName end if
  print "Retail sky shader: "+skyShader+" textures: "+str(skyTextureCount)
  print "Gameplay sounds loaded: "+str(soundCount)
  print "Spatial map ambience: "+str(ambientSoundCount)
  materialCount=0;if catalog!=void then materialCount=len(catalog.materials) end if
  print "Render triangles: "+str(len(triangles.triangles))+" base textures: "+str(materialCount)+" lightmaps: "+str(lightmapCount)
  print "World cache: "+str(worldCache.totalTriangleCount)+" triangles; visible surfaces: "+str(preparedWorld.selection.selectedSurfaceCount)
  fogVolumeCount=0;if fogCatalog!=void then fogVolumeCount=len(fogCatalog.fogs)-1 end if;fogTriangleCount=0;if catalog!=void and worldBatchState.fogBatch!=void then fogTriangleCount=worldBatchState.fogBatch.commands.count end if;print "Retail fog volumes: "+str(fogVolumeCount)+" visible triangles: "+str(fogTriangleCount)
  dlightReceiverCount=0;if catalog!=void and worldBatchState.dlightBatch!=void then dlightReceiverCount=len(worldBatchState.dlightBatch.triangles) end if;print "Projected dlight receivers: "+str(dlightReceiverCount)
  markTextureCount=0;if markCatalog!=void then markTextureCount=markCatalog.textureCount end if;print "Retail impact-mark textures: "+str(markTextureCount)
  shadowTextureCount=0;if shadowCatalog!=void then shadowTextureCount=1 end if;print "Retail player-shadow textures: "+str(shadowTextureCount)
  explosionTextureCount=0;if explosionCatalog!=void then explosionTextureCount=explosionCatalog.textureCount end if;print "Retail explosion textures: "+str(explosionTextureCount)
  lightGridPoints=0;if lightGrid.valid then lightGridPoints=lightGrid.bounds[0]*lightGrid.bounds[1]*lightGrid.bounds[2] end if;print "BSP light-grid points: "+str(lightGridPoints)
  viewmodelTracker=viewmodel.tracker();viewmodelSettings=viewmodel.softwareRendererSettings();viewmodelAnimation=viewmodel.weaponAnimation(weaponState.classname);barrelState=weaponBarrel.state()
  result=try(frameLoop(camera,geometry,triangles,worldBatchState,catalog,fogCatalog,dlightCatalog,markCatalog,markState,explosionCatalog,worldCache,worldConfig,renderRuntime,preparedWorld,materialSlots,skyTextureFlags,dlightReceiveFlags,skyCatalog,itemCatalog,projectileCatalog,projectileFxState,hudState,baseHudCatalog,baseHudState,menuCatalog,menuState,matchMedia,itemState,inventoryState,weaponState,targetState,renderTargets,modelAssets,combatState,matchState,playerState,enemyState,eventState,playerProjectileState,controller,fpsState,viewmodelTracker,viewmodelSettings,viewmodelCatalog,viewmodelAnimation,barrelState,spatialRuntime,maxFrames,matchSounds,fireSound,weaponSoundCatalog,enemyFireSound,enemyImpactSound,pickupSound,jumpSound,painSound,deathSound))
  for index=0 to lightmapCount-1 window.releaseTexture(index) end for
  if catalog!=void then playableWorldBatch.releaseMaterials(catalog) end if
  if modelAssets!=void then for each texture in modelAssets.textures window.releaseTexture(texture.slot) end for end if
  if itemCatalog!=void then for each texture in itemCatalog.textures window.releaseTexture(texture.slot) end for end if
  if projectileCatalog!=void then for each texture in projectileCatalog.textures window.releaseTexture(texture.slot) end for end if
  if skyCatalog!=void then playableSky.release(skyCatalog) end if
  if fogCatalog!=void then playableFog.release(fogCatalog) end if
  if dlightCatalog!=void then dynamicLights.release(dlightCatalog) end if
  if markCatalog!=void then playableMarks.release(markCatalog) end if
  if shadowCatalog!=void then playerShadows.release(shadowCatalog) end if
  if explosionCatalog!=void then playableExplosions.release(explosionCatalog) end if
  if baseHudCatalog!=void then baseHud.release(baseHudCatalog) end if
  if menuCatalog!=void then menu.release(menuCatalog) end if
  if matchMedia!=void then baseMatchDisplay.release(matchMedia) end if
  if spatialRuntime!=void then spatialAmbient.shutdown(spatialRuntime) end if
  window.shutdown()
  if not (audioReady is error) then audio.shutdown() end if
  if result is error then return result end if
  print "Preview frames: "+str(result)
  print "Enemy weapon: Machinegun hitscan"
  print "Player projectiles spawned: "+str(playerProjectileState.nextProjectileId)
  return 0
end function

/// Adapts `mq3.client.playable_app.runLimited` to playable app `run`, returning its result for `map, -1, sound, archive`.
/// @param map Argument 1 of `mq3.client.playable_app.runLimited`.
/// @param sound Argument 3 of `mq3.client.playable_app.runLimited`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.playable_app.runLimited`.
function run(map,sound,archive) return runLimited(map,-1,sound,archive) end function
/// Calls `mq3.client.playable_app.runLimited` from playable app `smoke`. The final path returns `runLimited(map,frames,void,void)`.
/// @param map map record passed to the playable app helper calls.
/// @param frames Value used by `if frames<1 or frames>600 then return error(7482,"preview smoke frame count outside range") end if`.
function smoke(map,frames)
  if frames<1 or frames>600 then return error(7482,"preview smoke frame count outside range") end if
  return runLimited(map,frames,void,void)
end function
/// Calls `mq3.client.playable_app.runLimited` from playable app `smokeAssets`. The final path returns `runLimited(map,frames,void,archive)`.
/// @param map map record passed to the playable app helper calls.
/// @param frames Value used by `if frames<1 or frames>600 then return error(7482,"preview smoke frame count outside range") end if`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
function smokeAssets(map,frames,archive)
  if frames<1 or frames>600 then return error(7482,"preview smoke frame count outside range") end if
  return runLimited(map,frames,void,archive)
end function
