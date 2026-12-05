// SPDX-License-Identifier: GPL-2.0-or-later
// First native 3D presentation of an unchanged retail cgame QVM frame.
package mq3.client.qvm_preview_app

import mq3.engine.local_qvm_match as match
import mq3.engine.local_qvm_ui as localQvmUi
import mq3.client.original_ui_session as uiSession
import mq3.client.desktop_session as desktopSession
import mq3.client.desktop_video as desktopVideo
import mq3.client.map_loading as mapLoading
import mq3.client.cinematic_runtime as cinematics
import mq3.client.cgame_clock as cgameClock
import mq3.client.local_server_worker as localServerWorker
import mq3.client.demo_playback as demos
import mq3.client.remote_play as remote
import mq3.client.qvm_frame_input as frameInput
import mq3.client.cgame_vm as cgameVm
import mq3.qcommon.command_buffer as inputCommands
import mq3.client.input_command_events as timestampedInput
import mq3.client.ui_input_latch as inputLatch
import mq3.client.console_input as consoleInput
import mq3.client.console_input_display as consoleDisplay
import mq3.client.cl_console as clientConsole
import mq3.client.baseq3_match_display as baseMatchDisplay
import mq3.client.baseq3_console_background as consoleBackground
import mq3.vm.syscall_qagame_world as qworld
import mq3.renderer.qvm_scene_geometry as sceneGeometry
import mq3.renderer.qvm_scene_materials as sceneMaterials
import mq3.renderer.qvm_scene_batch as sceneBatch
import mq3.renderer.cosmetic_poly_budget as cosmeticPolyBudget
import mq3.renderer.qvm_viewport as qvmViewport
import mq3.renderer.portal_render_pass as portalPass
import mq3.renderer.portal_clip as portalClip
import mq3.renderer.qvm_2d_batch as qvm2d
import mq3.renderer.qvm_video_materials as qvmVideo
import mq3.renderer.bsp_render_data as renderData
import mq3.renderer.world_surface_selection as worldSelection
import mq3.renderer.playable_light_grid as lightGrid
import mq3.renderer.playable_materials as materials
import mq3.renderer.playable_world_batch as worldBatch
import mq3.renderer.retained_world_batch as retainedWorld
import mq3.client.playable_sky as playableSky
import mq3.renderer.playable_fog as playableFog
import mq3.renderer.playable_dynamic_lights as dynamicLights
import mq3.renderer.playable_flares as flares
import mq3.client.playable_viewer as viewer
import mq3.client.playable_fps_title as fpsTitle
import mq3.platform.playable_window as window
import mq3.platform.playable_ambient as audioOutput
import mq3.platform.playable_multitexture as multitexture
import mq3.audio.qvm_sound_assets as qvmSoundAssets
import mq3.audio.qvm_playback as qvmPlayback
import mq3.compat.numeric as numeric
import mq3.shared.math as qmath
import mq3.qcommon.cvar as cvar
import std.ds.list as lists
import mq3.client.frame_timing as frameTiming
import std.time as time
import std.string as strings

/// Texture-cache slot or starting slot reserved for the world rendering resources.
const WORLD_TEXTURE_FIRST_SLOT=256
/// Texture-cache slot or starting slot reserved for the qvm rendering resources.
const QVM_TEXTURE_FIRST_SLOT=2048
/// Capacity limit for the qvm texture slots collection or bounded storage used by this client module.
const MAX_QVM_TEXTURE_SLOTS=1024
/// Texture-cache slot or starting slot reserved for the qvm 2 d rendering resources.
const QVM_2D_TEXTURE_FIRST_SLOT=3072
/// Capacity limit for the qvm 2 d texture slots collection or bounded storage used by this client
/// module.
const MAX_QVM_2D_TEXTURE_SLOTS=980
/// Texture-cache slot or starting slot reserved for the console background rendering resources.
const CONSOLE_BACKGROUND_TEXTURE_SLOT=4052
/// Texture-cache slot or starting slot reserved for the console font rendering resources.
const CONSOLE_FONT_TEXTURE_SLOT=4054
/// Texture-cache slot or starting slot reserved for the cinematic rendering resources.
const CINEMATIC_TEXTURE_FIRST_SLOT=4055
/// Nominal source-view width used when scaling QVM presentation into the preview target.
const SOURCE_WIDTH=1280
/// Nominal source-view height used when scaling QVM presentation into the preview target.
const SOURCE_HEIGHT=720
// Retention bound, not a scene/triangle budget: evicted poses are recomputed.
const MD3_FRAME_CACHE_ENTRIES=32

/// Stores QVM preview app prepared view record, including `source`, `geometry`, `batch`, `target`.
struct PreparedView
  /// When constructing this record, `prepareViews` supplies `view` for this member.
  source
  /// When constructing this record, `prepareViews` supplies `expanded` for this member. Used by
  /// `runMatchWithLoading` during subsequent processing.
  geometry
  /// When constructing this record, `prepareViews` supplies `batch` for this member.
  batch
  /// When constructing this record, `prepareViews` supplies `target` for this member.
  target
end struct
/// Stores QVM preview app prepared portal record, including `plan`, `world`, `batch`, `target`, `source`.
struct PreparedPortal
  /// When constructing this record, `preparePortal` supplies `plan` for this member.
  plan
  /// When constructing this record, `preparePortal` supplies `world` for this member. Used by
  /// `runMatchWithLoading` during subsequent processing.
  world
  /// When constructing this record, `preparePortal` supplies `batch` for this member.
  batch
  /// When constructing this record, `preparePortal` supplies `target` for this member.
  target
  /// When constructing this record, `preparePortal` supplies `source.source` for this member.
  source
end struct
/// Stores QVM preview app native input record, including `mouse`, `keys`.
struct NativeInput
  /// When constructing this record, `runMatchWithLoading` supplies `[0,0]` for this member.
  mouse
  /// When constructing this record, `runMatchWithLoading` supplies `keys` for this member.
  keys
end struct
/// Stores QVM preview app client input bridge record, including `frame`, `plan`, `ui`, `matchState`.
struct ClientInputBridge
  /// Client frame-input state retaining held controls, view angles, and command sequencing for event
  /// translation.
  frame
  /// When constructing this record, `runMatchWithLoading` supplies `initialPlan` for this member.
  plan
  /// When constructing this record, `runMatchWithLoading` supplies `ui` for this member.
  ui
  /// When constructing this record, `runMatchWithLoading` supplies `state` for this member.
  matchState
end struct
/// Resources acquired while the match still shows its loading screen. A
/// failed load must release its textures without closing a reused menu window.
struct LoadingResources
  state
  session
  attached
  videoManager
  qvmCatalog
  hudCatalog
  consoleBackgroundMedia
  consoleMedia
  worldCatalog
  skyCatalog
  fogCatalog
  dlightCatalog
  flareCatalog
end struct
/// Stores QVM preview app pipeline profile record, including `expansion`, `material`, `batch`.
struct PipelineProfile
  /// When constructing this record, `runMatchWithLoading` supplies `0` for this member.
  expansion
  /// When constructing this record, `runMatchWithLoading` supplies `0` for this member.
  material
  /// When constructing this record, `runMatchWithLoading` supplies `0` for this member.
  batch
end struct
/// Stores QVM preview app screen point record, including `x`, `y`, `depth`.
struct ScreenPoint
  /// Horizontal coordinate of a textured quad vertex in the QVM gameplay preview's output coordinates.
  x
  /// Vertical coordinate of a textured quad vertex in the QVM gameplay preview's output coordinates.
  y
  /// When constructing this record, `drawCinematics` supplies `depth` for this member.
  depth
end struct
/// Stores QVM preview app stream source record, including `transport`, `protocol`, `demo`, `name`, `systemInfo`.
struct StreamSource
  /// Transport state passed to the live-network pump or the timed demo-advancement path.
  transport
  /// Client protocol parser runtime shared with the live connection or demo playback source.
  protocol
  /// True when this source advances a recorded demo instead of pumping a live server connection.
  demo
  /// Virtual resource or definition name used to locate this entry in the client asset catalog.
  name
  /// Cached server system-info string used to detect changes that must be applied to the transport.
  systemInfo
end struct

/// Creates the QVM preview app error `7682` with diagnostic text `"QVM preview: "+message`.
/// @param message Argument 2 of `error`; passed as `"QVM preview: "+message`.
function fail(message) return error(7682,"QVM preview: "+message) end function
/// Adapts `mq3.client.frame_timing.percentile` to QVM preview app `framePercentile`, returning its result for `histogram, count, percent`.
/// @param histogram Argument 1 of `mq3.client.frame_timing.percentile`.
/// @param count Argument 2 of `mq3.client.frame_timing.percentile`.
/// @param percent Argument 3 of `mq3.client.frame_timing.percentile`.
function framePercentile(histogram,count,percent)
  return frameTiming.percentile(histogram,count,percent)
end function
/// Calls `std.string.toLowerAscii`, `std.string.replaceAll`, `std.string.split` and additional helpers from QVM preview app `requestedQuit`.
/// @param state Record read through `state.context`, `state.context.console`.
function requestedQuit(state)
  if state==void or state.context==void then return false end if
  for each entry in state.context.console
    text=strings.toLowerAscii(entry[1]);text=strings.replaceAll(text,"\r",";");text=strings.replaceAll(text,"\n",";")
    for each command in strings.split(text,";") fields=strings.split(strings.trim(command)," ");if len(fields)>0 and fields[0]=="quit" then return true end if end for
  end for
  return false
end function
/// Evaluates QVM preview app `largestView` and returns `void`, `result` according to its guard/selection conditions.
/// @param views Sequence read at `views[0]`.
function largestView(views)
  if views==void or len(views)==0 then return void end if
  result=views[0];area=result.refdef.width*result.refdef.height
  for each view in views nextArea=view.refdef.width*view.refdef.height;if nextArea>area then result=view;area=nextArea end if end for
  return result
end function
/// Calls `mq3.shared.math.vectoangles`, `mq3.client.playable_viewer.camera` from QVM preview app `selectionCamera`. The final path returns `viewer.camera(view.refdef.vieworg,angles[1],angles[0],0.0,0.0)`.
/// @param view Record read through `view.refdef.viewaxis`, `view.refdef.vieworg`.
function selectionCamera(view)
  angles=qmath.vectoangles(view.refdef.viewaxis[0]);return viewer.camera(view.refdef.vieworg,angles[1],angles[0],0.0,0.0)
end function
/// Calls `mq3.shared.math.vectoangles`, `mq3.client.playable_viewer.camera` from QVM preview app `refdefCamera`. The final path returns `viewer.camera(refdef.vieworg,angles[1],angles[0],0.0,0.0)`.
/// @param refdef Record read through `refdef.viewaxis`, `refdef.vieworg`.
function refdefCamera(refdef)
  angles=qmath.vectoangles(refdef.viewaxis[0]);return viewer.camera(refdef.vieworg,angles[1],angles[0],0.0,0.0)
end function
/// Updates `profile.expansion`, `profile.material`, `profile.batch` during QVM preview app `prepareViews`.
/// @param views Sequence whose length/content is inspected by `prepareViews`.
/// @param catalog Asset catalog used to resolve names to loaded resources.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param modelAssets Loaded model resources used by the rendering operation.
/// @param assetNames Value used by `refreshed=sceneMaterials.refresh(catalog,archive,expanded.triangles,assetNames,kinds,QVM_TEXTURE_FIRST_SLOT+MAX_QVM_TEXTURE_SLOTS)`.
/// @param kinds Value used by `expanded=sceneGeometry.buildRecordsWithFrameCacheReuseCulledShadowsFogLod(view.scene.entities,view.scene.polys,kinds,modelAssets,view.refdef,8...`.
/// @param frameCache Value used by `expanded=sceneGeometry.buildRecordsWithFrameCacheReuseCulledShadowsFogLod(view.scene.entities,view.scene.polys,kinds,modelAssets,view.refdef,8...`.
/// @param grid Value used by `if grid!=void then ignored=lightGrid.setDynamicLights(grid,view.scene.dlights) end if`.
/// @param videoManager Value used by `boundVideo=qvmVideo.bindCatalog(videoManager,catalog,view.refdef.time)`.
/// @param previousViews Sequence read at `previousViews[viewIndex]`.
/// @param profile Mutable QVM preview app record/storage; this routine assigns `profile.expansion`, `profile.material`, `profile.batch`.
/// @param fogCatalog Value used by `expanded=sceneGeometry.buildRecordsWithFrameCacheReuseCulledShadowsFogLod(view.scene.entities,view.scene.polys,kinds,modelAssets,view.refdef,8...`.
/// @param dlightCatalog Value used by `if len(view.scene.dlights)>0 then attached=sceneBatch.attachDynamicLights(batch,catalog,dlightCatalog)`.
/// @param shadowMode Value used by `expanded=sceneGeometry.buildRecordsWithFrameCacheReuseCulledShadowsFogLod(view.scene.entities,view.scene.polys,kinds,modelAssets,view.refdef,8...`.
/// @param lodScale Value used by `expanded=sceneGeometry.buildRecordsWithFrameCacheReuseCulledShadowsFogLod(view.scene.entities,view.scene.polys,kinds,modelAssets,view.refdef,8...`.
/// @param lodBias Value used by `expanded=sceneGeometry.buildRecordsWithFrameCacheReuseCulledShadowsFogLod(view.scene.entities,view.scene.polys,kinds,modelAssets,view.refdef,8...`.
/// @param mode Record read through `mode.width`, `mode.height`.
/// @param cosmeticBudget Shared frame admission state for persistent impact marks.
function prepareViews(views,catalog,archive,modelAssets,assetNames,kinds,frameCache,grid,videoManager,previousViews,profile,fogCatalog,dlightCatalog,shadowMode,lodScale,lodBias,mode,cosmeticBudget)
  result=lists.List.withCapacity(len(views));viewIndex=0
  for each view in views
    started=0;if profile!=void then started=window.milliseconds() end if
    if grid!=void then ignored=lightGrid.setDynamicLights(grid,view.scene.dlights) end if
    previousGeometry=void;if previousViews!=void and viewIndex<len(previousViews) then previousGeometry=previousViews[viewIndex].geometry end if
    selectedPolys=cosmeticPolyBudget.filterPolys(cosmeticBudget,view.scene.polys,assetNames,kinds);if selectedPolys is error then return selectedPolys end if
    expanded=sceneGeometry.buildRecordsWithFrameCacheReuseCulledShadowsFogLod(view.scene.entities,selectedPolys,kinds,modelAssets,view.refdef,8192,frameCache,grid,previousGeometry,shadowMode,fogCatalog,lodScale,lodBias);if expanded is error then return expanded end if
    afterExpansion=0;if profile!=void then afterExpansion=window.milliseconds();profile.expansion=profile.expansion+afterExpansion-started end if
    refreshed=sceneMaterials.refresh(catalog,archive,expanded.triangles,assetNames,kinds,QVM_TEXTURE_FIRST_SLOT+MAX_QVM_TEXTURE_SLOTS);if refreshed is error then return refreshed end if
    boundVideo=qvmVideo.bindCatalog(videoManager,catalog,view.refdef.time);if boundVideo is error then return boundVideo end if
    afterMaterial=0;if profile!=void then afterMaterial=window.milliseconds();profile.material=profile.material+afterMaterial-afterExpansion end if
    previous=void;if previousViews!=void and viewIndex<len(previousViews) then previous=previousViews[viewIndex].batch end if;batch=void
    if previous==void then batch=sceneBatch.buildWithGeometry(catalog,expanded) else batch=sceneBatch.refreshWithGeometry(previous,catalog,expanded) end if;if batch is error then return batch end if
    attached=sceneBatch.attachFog(batch,fogCatalog);if attached is error then return attached end if
    if len(view.scene.dlights)>0 then attached=sceneBatch.attachDynamicLights(batch,catalog,dlightCatalog);if attached is error then return attached end if end if
    if profile!=void then profile.batch=profile.batch+window.milliseconds()-afterMaterial end if
    target=qvmViewport.prepare(view.refdef,SOURCE_WIDTH,SOURCE_HEIGHT,mode.width,mode.height);if target is error then return target end if
    result.add(PreparedView(view,expanded,batch,target));viewIndex=viewIndex+1
  end for
  return result.toArray()
end function
/// Evaluates QVM preview app `movementAxis` and returns `127`, `-127`, `0` according to its guard/selection conditions.
/// @param positive Value used by `if positive and not negative then return 127 end if`.
/// @param negative Value used by `if positive and not negative then return 127 end if`.
function movementAxis(positive,negative)
  if positive and not negative then return 127 end if
  if negative and not positive then return -127 end if
  return 0
end function
/// Calls `mq3.client.ui_input_latch.keyDown`, `mq3.platform.playable_window.inputKeyDown` from QVM preview app `nativeKeyDown`. The final path returns `window.inputKeyDown(key)`.
/// @param input Record read through `input.keys`.
/// @param key Key or control identifier used to select the corresponding QVM preview app entry.
function nativeKeyDown(input,key)
  if input!=void and inputLatch.keyDown(input.keys,key) then return true end if
  return window.inputKeyDown(key)
end function
/// Reads `input.mouse` for QVM preview app `nativeMouseDelta`.
/// @param input Record read through `input.mouse`.
function nativeMouseDelta(input) return input.mouse end function
/// Calls `mq3.client.ui_input_latch.observe` from QVM preview app `observeNativeInputEvents`.
/// @param input Record read through `input.keys`.
/// @param events Value used by `for each event in events observed=inputLatch.observe(input.keys,event.type,event.value,event.value2)`.
function observeNativeInputEvents(input,events)
  for each event in events observed=inputLatch.observe(input.keys,event.type,event.value,event.value2);if observed is error then return observed end if end for
  return void
end function
/// Calls `mq3.client.qvm_frame_input.handlesAction`, `mq3.engine.local_qvm_match.queueInputCommand` from QVM preview app `queueExpandedInput`. The final path returns `expanded`.
/// @param matchState Value used by `for each command in expanded if not command.button or not frameInput.handlesAction(frameState,command.action) then match.queueInputCommand(mat...`.
/// @param frameState Value used by `for each command in expanded if not command.button or not frameInput.handlesAction(frameState,command.action) then match.queueInputCommand(mat...`.
/// @param expanded Value used by `if expanded is error then return expanded end if`.
function queueExpandedInput(matchState,frameState,expanded)
  if expanded is error then return expanded end if
  for each command in expanded if not command.button or not frameInput.handlesAction(frameState,command.action) then match.queueInputCommand(matchState,command.text) end if end for;return expanded
end function
/// Calls `mq3.engine.local_qvm_match.keyCatcher`, `mq3.engine.local_qvm_match.clientTextChar`, `bridge.ui.services.keyEventFn` and additional helpers from QVM preview app `applyInputEvent`. The final path returns `expanded`.
/// @param bridge Record read through `bridge.ui.services.keyEventFn`, `bridge.ui.services.context`, `bridge.ui.services.mouseEventFn`, `bridge.frame` and additional values.
/// @param matchState Record read through `matchState.cgame`, `matchState.context`.
/// @param event Record read through `event.type`, `event.value`, `event.value2`, `event.time`.
function applyInputEvent(bridge,matchState,event)
  catcher=match.keyCatcher(matchState)
  if event.type==window.INPUT_CHAR then
    if event.value==96 or event.value==126 then return [] end if
    if (catcher&consoleInput.KEYCATCH_CONSOLE)!=0 then match.clientTextChar(matchState,event.value)
    else if (catcher&2)!=0 then sent=bridge.ui.services.keyEventFn(bridge.ui.services.context,event.value|uiSession.K_CHAR_FLAG,true);if sent is error then return sent end if
    else if (catcher&consoleInput.KEYCATCH_MESSAGE)!=0 then match.clientTextChar(matchState,event.value) end if
    return []
  end if
  if event.type==window.INPUT_MOUSE then
    if (catcher&2)!=0 then sent=bridge.ui.services.mouseEventFn(bridge.ui.services.context,event.value,event.value2);if sent is error then return sent end if
    else if (catcher&8)!=0 and (catcher&1)==0 then sent=cgameVm.mouseEvent(matchState.cgame,event.value,event.value2);if sent is error then return sent end if end if
    return frameInput.applyBound(bridge.frame,bridge.plan,event.time,event.type,event.value,event.value2,"",catcher)
  end if
  if event.type!=window.INPUT_KEY then return [] end if
  key=event.value;down=event.value2!=0;match.setKeyDown(matchState,key,down)
  if key==96 or key==126 then if down then match.toggleClientConsole(matchState);released=releaseGameInput(bridge,event.time);if released is error then return released end if end if;return [] end if
  // CL_KeyEvent handles Escape immediately in event order, before a command.
  // A chat/cgame Escape cannot be polled again as a new UI opening event.
  if key==27 and down then
    if (catcher&consoleInput.KEYCATCH_MESSAGE)!=0 then match.clientMessageEscape(matchState);return [] end if
    if (catcher&8)!=0 then match.uiSetCatcher(matchState.context,catcher&(~8));sent=cgameVm.eventHandling(matchState.cgame,0);if sent is error then return sent end if;return [] end if
    if (catcher&2)!=0 then sent=bridge.ui.services.keyEventFn(bridge.ui.services.context,key,true);if sent is error then return sent end if
    else opened=uiSession.openIngame(bridge.ui);if opened is error then return opened end if;released=releaseGameInput(bridge,event.time);if released is error then return released end if end if;return []
  end if
  // CL_KeyEvent always releases +bindings before routing the catcher key-up.
  expanded=frameInput.applyBound(bridge.frame,bridge.plan,event.time,event.type,key,event.value2,match.keyBinding(matchState,key),catcher);queued=queueExpandedInput(matchState,bridge.frame,expanded);if queued is error then return queued end if
  if not down then
    if (catcher&2)!=0 then sent=bridge.ui.services.keyEventFn(bridge.ui.services.context,key,false);if sent is error then return sent end if
    else if (catcher&8)!=0 then sent=cgameVm.keyEvent(matchState.cgame,key,false);if sent is error then return sent end if end if;return expanded
  end if
  if (catcher&consoleInput.KEYCATCH_CONSOLE)!=0 then if down then match.clientTextKey(matchState,key,match.keyIsDown(matchState,consoleInput.K_SHIFT),match.keyIsDown(matchState,consoleInput.K_CTRL)) end if;return expanded end if
  if (catcher&2)!=0 then sent=bridge.ui.services.keyEventFn(bridge.ui.services.context,key,down);if sent is error then return sent end if
  else if (catcher&8)!=0 then sent=cgameVm.keyEvent(matchState.cgame,key,down);if sent is error then return sent end if
  else if (catcher&consoleInput.KEYCATCH_MESSAGE)!=0 and down then match.clientTextKey(matchState,key,match.keyIsDown(matchState,consoleInput.K_SHIFT),match.keyIsDown(matchState,consoleInput.K_CTRL)) end if
  return expanded
end function
/// Updates `ui.frameCount` during QVM preview app `refreshUiFrame`.
/// @param ui Mutable QVM preview app record/storage; this routine assigns `ui.frameCount`.
/// @param serverTime Authoritative server timestamp in milliseconds.
function refreshUiFrame(ui,serverTime)
  // Input has already been delivered once, in native-event order. Keep UI
  // refresh after beginRendererFrame/CG draw so its real commands survive.
  if uiSession.active(ui) then refreshed=ui.services.refreshFn(ui.services.context,serverTime);if refreshed is error then return refreshed end if;ui.frameCount=ui.frameCount+1 end if
  return true
end function
/// Calls `mq3.engine.local_qvm_match.keyIsDown`, `mq3.client.qvm_frame_input.applyBound`, `mq3.engine.local_qvm_match.keyBinding` and additional helpers from QVM preview app `releaseGameInput`. The final path returns `frameInput.releaseAll(bridge.frame,bridge.plan,time)`.
/// @param bridge Record read through `bridge.matchState`, `bridge.frame`, `bridge.plan`.
/// @param time Value used by `expanded=frameInput.applyBound(bridge.frame,bridge.plan,time,window.INPUT_KEY,key,0,match.keyBinding(bridge.matchState,key),match.keyCatcher(b...`.
function releaseGameInput(bridge,time)
  // Key_ClearStates must also release delegated +commands such as +zoom.
  // Use the current binding, just like CL_KeyEvent(false), before keys clear.
  for key=0 to 255
    if match.keyIsDown(bridge.matchState,key) then
      expanded=frameInput.applyBound(bridge.frame,bridge.plan,time,window.INPUT_KEY,key,0,match.keyBinding(bridge.matchState,key),match.keyCatcher(bridge.matchState));queued=queueExpandedInput(bridge.matchState,bridge.frame,expanded);if queued is error then return queued end if;match.setKeyDown(bridge.matchState,key,false)
    end if
  end for
  return frameInput.releaseAll(bridge.frame,bridge.plan,time)
end function
/// Adapts `mq3.client.qvm_preview_app.releaseGameInput` to QVM preview app `clearClientInput`, returning its result for `bridge, 0`.
/// @param bridge Argument 1 of `mq3.client.qvm_preview_app.releaseGameInput`.
function clearClientInput(bridge) return releaseGameInput(bridge,0) end function
/// Evaluates QVM preview app `consoleColor` and returns `[0,0,0]`, `[255,0,0]`, `[0,255,0]` and additional values according to its guard/selection conditions.
/// @param index Value tested by `index==0`, `index==1` and additional values before the calculation continues.
function consoleColor(index)
  if index==0 then return [0,0,0] end if;if index==1 then return [255,0,0] end if;if index==2 then return [0,255,0] end if;if index==3 then return [255,255,0] end if
  if index==4 then return [0,0,255] end if;if index==5 then return [0,255,255] end if;if index==6 then return [255,0,255] end if;return [255,255,255]
end function
/// Calls `mq3.client.qvm_preview_app.consoleColor`, `mq3.client.baseq3_match_display.appendGlyphCode` from QVM preview app `drawConsoleGlyph`.
/// @param media Value used by `return baseMatchDisplay.appendGlyphCode(media,glyph.ch,glyph.x,glyph.y,8,16,scaleX,scaleY,color[0],color[1],color[2])`.
/// @param glyph Record read through `glyph.color`, `glyph.ch`, `glyph.x`, `glyph.y`.
/// @param scaleX Value used by `return baseMatchDisplay.appendGlyphCode(media,glyph.ch,glyph.x,glyph.y,8,16,scaleX,scaleY,color[0],color[1],color[2])`.
/// @param scaleY Value used by `return baseMatchDisplay.appendGlyphCode(media,glyph.ch,glyph.x,glyph.y,8,16,scaleX,scaleY,color[0],color[1],color[2])`.
function drawConsoleGlyph(media,glyph,scaleX,scaleY)
  color=consoleColor(glyph.color);return baseMatchDisplay.appendGlyphCode(media,glyph.ch,glyph.x,glyph.y,8,16,scaleX,scaleY,color[0],color[1],color[2])
end function
/// Calls `mq3.client.baseq3_match_display.appendString` from QVM preview app `drawConsoleField`.
/// @param media Value used by `return baseMatchDisplay.appendString(media,field.text,field.x,field.y,8,16,scaleX,scaleY,255,255,255,false)`.
/// @param field Record read through `field.active`, `field.text`, `field.x`, `field.y`.
/// @param scaleX Value used by `return baseMatchDisplay.appendString(media,field.text,field.x,field.y,8,16,scaleX,scaleY,255,255,255,false)`.
/// @param scaleY Value used by `return baseMatchDisplay.appendString(media,field.text,field.x,field.y,8,16,scaleX,scaleY,255,255,255,false)`.
function drawConsoleField(media,field,scaleX,scaleY)
  if field==void or not field.active then return true end if;return baseMatchDisplay.appendString(media,field.text,field.x,field.y,8,16,scaleX,scaleY,255,255,255,false)
end function
/// Calls `mq3.engine.local_qvm_match.clientConsoleState`, `mq3.client.console_input_display.draw`, `mq3.engine.local_qvm_match.clientTextState` and additional helpers from QVM preview app `drawProductiveConsole`.
/// @param media Value used by `if runtime==void then return consoleDisplay.draw(media,match.clientTextState(matchState),width,height,now) end if`.
/// @param background Value used by `if bottom>=0 then painted=consoleBackground.draw(background,width,bottom+1,now)`.
/// @param matchState Value used by `runtime=match.clientConsoleState(matchState)`.
/// @param width Width in the coordinate space used by `drawProductiveConsole`.
/// @param height Height in the coordinate space used by `drawProductiveConsole`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function drawProductiveConsole(media,background,matchState,width,height,now)
  runtime=match.clientConsoleState(matchState);if runtime==void then return consoleDisplay.draw(media,match.clientTextState(matchState),width,height,now) end if
  view=match.clientConsoleView(matchState,now,16,"MiniQuake3");scaleX=width/640.0;scaleY=height/480.0
  if view.mode=="solid" then
    bottom=numeric.trunc32(view.solid.scanlines*scaleY)-1;if bottom>=0 then painted=consoleBackground.draw(background,width,bottom+1,now);if painted is error then return painted end if end if
    separator=bottom+1;if separator<height then window.drawLine(window.LoadingPoint(0,separator),window.LoadingPoint(width-1,separator),255,0,0);if separator+1<height then window.drawLine(window.LoadingPoint(0,separator+1),window.LoadingPoint(width-1,separator+1),255,0,0) end if end if
    begun=baseMatchDisplay.beginGlyphBatch(media);if begun is error then return begun end if
    for each glyph in view.solid.glyphs drawn=drawConsoleGlyph(media,glyph,scaleX,scaleY);if drawn is error then return drawn end if end for
    field=drawConsoleField(media,view.solid.input,scaleX,scaleY);if field is error then return field end if;return baseMatchDisplay.flushGlyphBatch(media)
  else if view.mode=="notify" then
    begun=baseMatchDisplay.beginGlyphBatch(media);if begun is error then return begun end if
    for each line in view.notify.lines
      isChat=false
      for each message in runtime.chatMessages
        if line.text==message.text and now-message.time>=0 and now-message.time<=clientConsole.CHAT_OVERLAY_MSEC then isChat=true;break end if
      end for
      if not isChat then for each glyph in line.glyphs drawn=drawConsoleGlyph(media,glyph,scaleX,scaleY);if drawn is error then return drawn end if end for end if
    end for
    chatRow=0
    for each message in runtime.chatMessages
      age=now-message.time
      if age>=0 and age<=clientConsole.CHAT_OVERLAY_MSEC then
        drawn=baseMatchDisplay.appendString(media,message.text,8,72+chatRow*16,8,16,scaleX,scaleY,255,255,255,true);if drawn is error then return drawn end if
        chatRow=chatRow+1
      end if
    end for
    field=drawConsoleField(media,view.notify.chat,scaleX,scaleY);if field is error then return field end if;return baseMatchDisplay.flushGlyphBatch(media)
  end if
  return true
end function
/// Calls `mq3.engine.local_qvm_match.keyBinding`, `mq3.engine.local_qvm_match.setKeyBinding` from QVM preview app `ensurePlayableBindings`.
/// @param state Shared QVM preview app state passed to the helper calls in `ensurePlayableBindings`.
function ensurePlayableBindings(state)
  for each pair in [[119,"+forward"],[115,"+back"],[100,"+moveright"],[97,"+moveleft"],[32,"+moveup"],[178,"+attack"]]
    if match.keyBinding(state,pair[0])=="" then match.setKeyBinding(state,pair[0],pair[1]) end if
  end for
  return void
end function
/// Calls `mq3.engine.local_qvm_match.runServerTick`, `mq3.engine.local_qvm_match.snapshotProductive`, `mq3.client.cgame_clock.publishSnapshot` from QVM preview app `advanceGameTick`. The final path returns `published`.
/// @param state Record read through `state.context.snapshotNumber`.
/// @param clientClock Value used by `published=cgameClock.publishSnapshot(clientClock,state.context.snapshotNumber,snapshot.serverTime,0)`.
/// @param serverTime Authoritative server timestamp in milliseconds.
function advanceGameTick(state,clientClock,serverTime)
  // Human ClientThink already runs exactly once when each fresh cmd arrives.
  advanced=match.runServerTick(state,serverTime);if advanced is error then return advanced end if
  snapshot=match.snapshotProductive(state,0);if snapshot is error then return snapshot end if
  published=cgameClock.publishSnapshot(clientClock,state.context.snapshotNumber,snapshot.serverTime,0);if published is error then return published end if
  return snapshot
end function
/// Calls `mq3.engine.local_qvm_match.beginRendererFrame`, `mq3.client.cgame_clock.frame`, `mq3.engine.local_qvm_match.drawCgameProductiveInFrame` from QVM preview app `drawFrame`.
/// @param state Record read through `state.serverPaused`, `state.connectionState`, `state.context.errors`.
/// @param clientClock Record read through `clientClock.state.serverPaused`, `clientClock.state.connectionState`.
/// @param realtime Current client real-time clock in milliseconds.
/// @param demoTime Value used by `drawTime=demoTime`.
/// @param localMatch True for an in-process match whose cgame presentation can use the preceding server tick.
function drawFrame(state,clientClock,realtime,demoTime,localMatch)
  begun=match.beginRendererFrame(state);if begun is error then return begun end if
  drawTime=demoTime
  if drawTime==void then
    frameTime=void;if localMatch then frameTime=cgameClock.frameLocal(clientClock,realtime) else frameTime=cgameClock.frame(clientClock,realtime) end if;if frameTime is error then return frameTime end if
    if not frameTime.draw and not (clientClock.state.serverPaused and clientClock.state.connectionState==8) then return false end if
    drawTime=frameTime.serverTime
  end if
  drawn=match.drawCgameProductiveInFrame(state,drawTime);if drawn is error then return drawn end if
  if len(state.context.errors)>0 then return fail(state.context.errors[0]) end if
  return drawn
end function
/// Calls `mq3.renderer.bsp_render_data.lightmapRgba`, `mq3.platform.playable_window.uploadTexture` from QVM preview app `uploadLightmaps`. The final path returns `count`.
/// @param map Record read through `map.counts`.
function uploadLightmaps(map)
  count=map.counts[14];if count>WORLD_TEXTURE_FIRST_SLOT then count=WORLD_TEXTURE_FIRST_SLOT end if
  if count>0 then for index=0 to count-1
    pixels=renderData.lightmapRgba(map,index);if pixels is error then return pixels end if
    if not window.uploadTexture(index,pixels,128,128) then return fail("could not upload BSP lightmap") end if
  end for end if
  return count
end function
/// Release the fixed texture slots used by BSP lightmaps, including a partial upload.
function releaseLightmaps(map)
  count=map.counts[14];if count>WORLD_TEXTURE_FIRST_SLOT then count=WORLD_TEXTURE_FIRST_SLOT end if
  if count>0 then for index=0 to count-1 window.releaseTexture(index) end for end if
  return void
end function
/// Calls `mq3.renderer.playable_world_batch.attachFog`, `mq3.renderer.playable_world_batch.attachDynamicLights` from QVM preview app `attachWorldEffects`. The final path returns `batch`.
/// @param batch Value used by `if fogCatalog!=void then attached=worldBatch.attachFog(batch,triangles,fogCatalog)`.
/// @param triangles Value used by `if fogCatalog!=void then attached=worldBatch.attachFog(batch,triangles,fogCatalog)`.
/// @param fogCatalog Value used by `if fogCatalog!=void then attached=worldBatch.attachFog(batch,triangles,fogCatalog)`.
/// @param dlightCatalog Value used by `if dlightCatalog!=void then attached=worldBatch.attachDynamicLights(batch,triangles,dlightReceiveFlags,dlightCatalog)`.
/// @param dlightReceiveFlags Value used by `if dlightCatalog!=void then attached=worldBatch.attachDynamicLights(batch,triangles,dlightReceiveFlags,dlightCatalog)`.
function attachWorldEffects(batch,triangles,fogCatalog,dlightCatalog,dlightReceiveFlags)
  if fogCatalog!=void then attached=worldBatch.attachFog(batch,triangles,fogCatalog);if attached is error then return attached end if end if
  if dlightCatalog!=void then attached=worldBatch.attachDynamicLights(batch,triangles,dlightReceiveFlags,dlightCatalog);if attached is error then return attached end if end if
  return batch
end function
/// Updates `portalCache.clippedFaces` during QVM preview app `preparePortal`.
/// @param source Record read through `source.geometry`, `source.source.refdef`, `source.source.scene.dlights`, `source.source.scene.entities` and additional values.
/// @param selectedWorld Value used by `plan=portalPass.prepare(selectedWorld,worldCatalog,source.geometry,source.source.refdef,false)`.
/// @param portalCache Mutable QVM preview app record/storage; this routine assigns `portalCache.clippedFaces`.
/// @param worldCatalog Value used by `plan=portalPass.prepare(selectedWorld,worldCatalog,source.geometry,source.source.refdef,false)`.
/// @param qvmCatalog Value used by `refreshed=sceneMaterials.refresh(qvmCatalog,archive,geometry.triangles,assetNames,kinds,QVM_TEXTURE_FIRST_SLOT+MAX_QVM_TEXTURE_SLOTS)`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param modelAssets Loaded model resources used by the rendering operation.
/// @param assetNames Value used by `refreshed=sceneMaterials.refresh(qvmCatalog,archive,geometry.triangles,assetNames,kinds,QVM_TEXTURE_FIRST_SLOT+MAX_QVM_TEXTURE_SLOTS)`.
/// @param kinds Value used by `geometry=sceneGeometry.buildPortalRecordsCulledShadowsFogLod(source.source.scene.entities,source.source.scene.polys,kinds,modelAssets,plan.ref...`.
/// @param frameCache Record read through `frameCache.normalTable`.
/// @param grid Value used by `if grid!=void then ignored=lightGrid.setDynamicLights(grid,source.source.scene.dlights) end if`.
/// @param videoManager Value used by `boundVideo=qvmVideo.bindCatalog(videoManager,qvmCatalog,plan.refdef.time)`.
/// @param worldCache Value used by `chosen=worldSelection.selectPortalCached(worldCache,refdefCamera(plan.refdef),plan.view.pvsOrigin,portalConfig)`.
/// @param worldConfig Record read through `worldConfig.width`, `worldConfig.height`.
/// @param skyFlags Value used by `world=worldBatch.buildMaterials(clippedWorld,worldCatalog,skyFlags)`.
/// @param fogCatalog Value used by `geometry=sceneGeometry.buildPortalRecordsCulledShadowsFogLod(source.source.scene.entities,source.source.scene.polys,kinds,modelAssets,plan.ref...`.
/// @param dlightCatalog Value used by `if len(source.source.scene.dlights)>0 then attached=sceneBatch.attachDynamicLights(batch,qvmCatalog,dlightCatalog)`.
/// @param dlightReceiveFlags Value used by `attached=attachWorldEffects(world,clippedWorld,fogCatalog,dlightCatalog,dlightReceiveFlags)`.
/// @param shadowMode Value used by `geometry=sceneGeometry.buildPortalRecordsCulledShadowsFogLod(source.source.scene.entities,source.source.scene.polys,kinds,modelAssets,plan.ref...`.
/// @param lodScale Value used by `geometry=sceneGeometry.buildPortalRecordsCulledShadowsFogLod(source.source.scene.entities,source.source.scene.polys,kinds,modelAssets,plan.ref...`.
/// @param lodBias Value used by `geometry=sceneGeometry.buildPortalRecordsCulledShadowsFogLod(source.source.scene.entities,source.source.scene.polys,kinds,modelAssets,plan.ref...`.
/// @param vertexLighting Whether ordinary portal-world surfaces use vertex colors instead of baked lightmaps.
/// @param cosmeticBudget Shared mark admission state from the main view.
function preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,kinds,frameCache,grid,videoManager,worldCache,worldConfig,skyFlags,fogCatalog,dlightCatalog,dlightReceiveFlags,shadowMode,lodScale,lodBias,vertexLighting,cosmeticBudget)
  plan=portalPass.prepare(selectedWorld,worldCatalog,source.geometry,source.source.refdef,false);if plan is error or plan==void then return plan end if
  if grid!=void then ignored=lightGrid.setDynamicLights(grid,source.source.scene.dlights) end if
  selectedPolys=cosmeticPolyBudget.filterPolys(cosmeticBudget,source.source.scene.polys,assetNames,kinds);if selectedPolys is error then return selectedPolys end if
  geometry=sceneGeometry.buildPortalRecordsCulledShadowsFogLod(source.source.scene.entities,selectedPolys,kinds,modelAssets,plan.refdef,8192,frameCache,frameCache.normalTable,grid,shadowMode,fogCatalog,lodScale,lodBias);if geometry is error then return geometry end if
  geometry=portalClip.clipScene(geometry,plan.view.planeNormal,plan.view.planeDist);if geometry is error then return geometry end if
  refreshed=sceneMaterials.refresh(qvmCatalog,archive,geometry.triangles,assetNames,kinds,QVM_TEXTURE_FIRST_SLOT+MAX_QVM_TEXTURE_SLOTS);if refreshed is error then return refreshed end if
  boundVideo=qvmVideo.bindCatalog(videoManager,qvmCatalog,plan.refdef.time);if boundVideo is error then return boundVideo end if
  batch=sceneBatch.buildWithGeometry(qvmCatalog,geometry);if batch is error then return batch end if
  attached=sceneBatch.attachFog(batch,fogCatalog);if attached is error then return attached end if
  if len(source.source.scene.dlights)>0 then attached=sceneBatch.attachDynamicLights(batch,qvmCatalog,dlightCatalog);if attached is error then return attached end if end if
  portalConfig=worldSelection.forView(worldConfig,plan.refdef);if portalConfig is error then return portalConfig end if
  chosen=worldSelection.selectPortalCached(worldCache,refdefCamera(plan.refdef),plan.view.pvsOrigin,portalConfig);if chosen is error then return chosen end if
  planeNormal=plan.view.planeNormal;planeDist=plan.view.planeDist
  world=portalPass.cachedWorldBatch(portalCache,chosen.faceIndexes,planeNormal,planeDist)
  if world==void then
    if portalCache.clippedFaces==void then portalCache.clippedFaces=portalClip.createFaceCache(worldCache) end if
    clippedWorld=portalClip.clipSelection(portalCache.clippedFaces,chosen,planeNormal,planeDist);if clippedWorld is error then return clippedWorld end if
    world=worldBatch.buildMaterialsWithLighting(clippedWorld,worldCatalog,skyFlags,vertexLighting);if world is error then return world end if
    attached=attachWorldEffects(world,clippedWorld,fogCatalog,dlightCatalog,dlightReceiveFlags);if attached is error then return attached end if
    portalPass.storeWorldBatch(portalCache,chosen.faceIndexes,planeNormal,planeDist,world)
  end if
  target=qvmViewport.prepare(plan.refdef,SOURCE_WIDTH,SOURCE_HEIGHT,worldConfig.width,worldConfig.height);if target is error then return target end if
  return PreparedPortal(plan,world,batch,target,source.source)
end function
/// Calls `std.ds.list.List.withCapacity`, `mq3.client.qvm_preview_app.preparePortal`, `result.add` and additional helpers from QVM preview app `preparePortals`. The final path returns `result.toArray()`.
/// @param preparedViews Sequence whose length/content is inspected by `preparePortals`.
/// @param selectedWorld Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param portalCache Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param worldCatalog Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param qvmCatalog Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param modelAssets Loaded model resources used by the rendering operation.
/// @param assetNames Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param kinds Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param frameCache Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param grid Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param videoManager Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param worldCache Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param worldConfig Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param skyFlags Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param fogCatalog Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param dlightCatalog Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param dlightReceiveFlags Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param shadowMode Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param lodScale Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param lodBias Value used by `for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,...`.
/// @param vertexLighting Whether ordinary portal-world surfaces use vertex colors instead of baked lightmaps.
/// @param cosmeticBudget Shared frame admission state for main and portal views.
function preparePortals(preparedViews,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,kinds,frameCache,grid,videoManager,worldCache,worldConfig,skyFlags,fogCatalog,dlightCatalog,dlightReceiveFlags,shadowMode,lodScale,lodBias,vertexLighting,cosmeticBudget)
  result=lists.List.withCapacity(len(preparedViews));for each source in preparedViews portal=preparePortal(source,selectedWorld,portalCache,worldCatalog,qvmCatalog,archive,modelAssets,assetNames,kinds,frameCache,grid,videoManager,worldCache,worldConfig,skyFlags,fogCatalog,dlightCatalog,dlightReceiveFlags,shadowMode,lodScale,lodBias,vertexLighting,cosmeticBudget);if portal is error then return portal end if;result.add(portal) end for;return result.toArray()
end function
/// Calls `mq3.client.cinematic_runtime.takeDraws`, `mq3.client.cinematic_runtime.presentation`, `mq3.platform.playable_window.uploadTextureNoMip` and additional helpers from QVM preview app `drawCinematics`. The final path returns `drawn`.
/// @param state Record read through `state.context.cinematics`.
/// @param mode Record read through `mode.width`, `mode.height`.
function drawCinematics(state,mode)
  draws=cinematics.takeDraws(state.context.cinematics);drawn=0
  for each draw in draws
    presentation=cinematics.presentation(draw,640,480,mode.width,mode.height);if presentation is error then return presentation end if
    slot=CINEMATIC_TEXTURE_FIRST_SLOT+draw.handle
    if presentation.dirty and not window.uploadTextureNoMip(slot,presentation.pixels,presentation.sourceWidth,presentation.sourceHeight) then return fail("could not upload cinematic frame") end if
    x=presentation.x;y=presentation.y;w=presentation.width;h=presentation.height;depth=0.001
    a=ScreenPoint(x,y,depth);b=ScreenPoint(x+w,y,depth);c=ScreenPoint(x+w,y+h,depth);d=ScreenPoint(x,y+h,depth)
    stateValue=multitexture.setState(multitexture.BLEND_OPAQUE,false,false);if stateValue is error then return stateValue end if
    stateValue=multitexture.setTextureClamp(true);if stateValue is error then return stateValue end if
    window.drawTriangle(slot,a,[0.0,0.0],1.0,b,[1.0,0.0],1.0,c,[1.0,1.0],1.0,255,255,255)
    window.drawTriangle(slot,c,[1.0,1.0],1.0,d,[0.0,1.0],1.0,a,[0.0,0.0],1.0,255,255,255);drawn=drawn+1
  end for
  multitexture.setTextureClamp(false);multitexture.setState(multitexture.BLEND_OPAQUE,false,true);return drawn
end function
/// Calls `mq3.client.cinematic_runtime.takeAudio`, `mq3.audio.qvm_playback.queueRaw` from QVM preview app `collectCinematicAudio`. The final path returns `count`.
/// @param state Record read through `state.context.cinematics`.
/// @param audio Value used by `for each chunk in chunks queued=qvmPlayback.queueRaw(audio,chunk,1.0)`.
function collectCinematicAudio(state,audio)
  count=0
  for handle=0 to cinematics.MAX_HANDLES-1
    chunks=cinematics.takeAudio(state.context.cinematics,handle)
    for each chunk in chunks queued=qvmPlayback.queueRaw(audio,chunk,1.0);if queued is error then return queued end if;count=count+queued end for
  end for
  return count
end function
/// Calls `mq3.platform.playable_window.releaseTexture` from QVM preview app `releaseCinematics`.
function releaseCinematics()
  for handle=0 to cinematics.MAX_HANDLES-1 window.releaseTexture(CINEMATIC_TEXTURE_FIRST_SLOT+handle) end for;return void
end function
/// Release a successfully created match after a bootstrap step fails.
function abortBootMatch(state,result)
  match.shutdown(state)
  return result
end function
/// Calls `mq3.engine.local_qvm_match.bootWithQvmsSettingsNamed`, `mq3.engine.local_qvm_match.connectLocal`, `mq3.vm.syscall_qagame_world.userCommand` and additional helpers from QVM preview app `bootFrameSettingsNamed`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param map map record passed to the QVM preview app helper calls.
/// @param mapName Map name used to select the level and its associated assets.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param settings Value used by `state=match.bootWithQvmsSettingsNamed(archive,map,mapName,1000,qvmRoot,settings)`.
function bootFrameSettingsNamedRoot(archive,map,mapName,qvmRoot,settings,dataRoot)
  state=match.bootWithQvmsSettingsNamedRoot(archive,map,mapName,1000,qvmRoot,settings,dataRoot);if state is error then return state end if
  joined=match.connectLocal(state,0);if joined is error then return abortBootMatch(state,joined) end if
  started=false
  // Two ticks are sufficient to publish the first snapshot, initialize
  // cgame and draw one post-init frame.  The former eight-tick warmup merely
  // repeated interpreted QVM work before the window became interactive.
  for frame=1 to 2
    // Bootstrap snapshots must not move the player before any user input.
    serverTime=1000+frame*50;command=qworld.userCommand(serverTime,[0,0,0],0,2,0,0,0)
    submitted=match.submitUsercmd(state,0,command);if submitted is error then return abortBootMatch(state,submitted) end if
    advanced=match.runServerFrame(state,serverTime);if advanced is error then return abortBootMatch(state,advanced) end if
    snapshot=match.snapshotProductive(state,0);if snapshot is error then return abortBootMatch(state,snapshot) end if
    if not started then client=match.bootCgame(state);if client is error then return abortBootMatch(state,client) end if;started=true end if
    state.context.soundCommands=[];drawn=match.drawCgameProductive(state,serverTime);if drawn is error then return abortBootMatch(state,drawn) end if
    if len(state.context.errors)>0 then return abortBootMatch(state,fail(state.context.errors[0])) end if
  end for
  return state
end function
/// Retain the standalone boot API; desktop matches pass their writable root
/// through bootFrameSettingsNamedRoot before the game VM starts.
function bootFrameSettingsNamed(archive,map,mapName,qvmRoot,settings)
  return bootFrameSettingsNamedRoot(archive,map,mapName,qvmRoot,settings,"")
end function
/// Adapts `mq3.client.qvm_preview_app.bootFrameSettingsNamed` to QVM preview app `bootFrameSettings`, returning its result for `archive, map, "q3dm1", qvmRoot, settings`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.bootFrameSettingsNamed`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.bootFrameSettingsNamed`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.bootFrameSettingsNamed`.
/// @param settings Argument 5 of `mq3.client.qvm_preview_app.bootFrameSettingsNamed`.
function bootFrameSettings(archive,map,qvmRoot,settings) return bootFrameSettingsNamed(archive,map,"q3dm1",qvmRoot,settings) end function
/// Adapts `mq3.client.qvm_preview_app.bootFrameSettings` to QVM preview app `bootFrame`, returning its result for `archive, map, qvmRoot, void`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.bootFrameSettings`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.bootFrameSettings`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.bootFrameSettings`.
function bootFrame(archive,map,qvmRoot) return bootFrameSettings(archive,map,qvmRoot,void) end function

/// Calls `mq3.client.qvm_preview_app.bootFrameSettingsNamed`, `mq3.engine.local_qvm_match.bootServerStream`, `mq3.engine.local_qvm_match.drawCgameProductive` and additional helpers from QVM preview app `bootMatch`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param map map record passed to the QVM preview app helper calls.
/// @param mapName Map name used to select the level and its associated assets.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param settings Value used by `if source==void then return bootFrameSettingsNamed(archive,map,mapName,qvmRoot,settings) end if`.
/// @param source Record read through `source.protocol`, `source.demo`, `source.name`.
/// @param session Desktop session carrying the writable user-data root.
function bootMatch(archive,map,mapName,qvmRoot,settings,source,session)
  if source==void then
    dataRoot="";if session!=void then dataRoot=session.dataRoot end if
    return bootFrameSettingsNamedRoot(archive,map,mapName,qvmRoot,settings,dataRoot)
  end if
  state=try(match.bootServerStream(archive,map,mapName,qvmRoot,settings,source.protocol,source.demo,source.name,1000))
  if state is error then return state end if
  drawn=try(match.drawCgameProductive(state,state.context.latestSnapshot.serverTime))
  if drawn is error then match.shutdown(state);return drawn end if
  if len(state.context.errors)>0 then
    reason=state.context.errors[0];match.shutdown(state);return fail(reason)
  end if
  state.context.now=1000
  return state
end function

/// Calls `mq3.client.demo_playback.advance`, `mq3.client.remote_play.pump`, `mq3.engine.local_qvm_match.refreshServerStream` and additional helpers from QVM preview app `updateStream`.
/// @param state Record read through `state.context.snapshotNumber`.
/// @param source Record read through `source.demo`, `source.transport`, `source.protocol.dispatcher.snapshotState.snap`.
/// @param clientClock Record read through `clientClock.snapshotNumber`.
/// @param serverTime Authoritative server timestamp in milliseconds.
/// @param demoTime Value used by `read=try(demos.advance(source.transport,demoTime,serverTime))`.
function updateStream(state,source,clientClock,serverTime,demoTime)
  if source.demo then
    read=try(demos.advance(source.transport,demoTime,serverTime));if read is error then return read end if
  else
    received=try(remote.pump(source.transport,serverTime,64));if received is error then return received end if
  end if
  synced=try(match.refreshServerStream(state,serverTime));if synced is error or not synced then return synced end if
  if not source.demo and state.context.snapshotNumber!=clientClock.snapshotNumber then
    snap=source.protocol.dispatcher.snapshotState.snap
    cgameClock.publishSnapshot(clientClock,snap.messageNum,snap.serverTime,snap.snapFlags)
  end if
  return true
end function

/// Updates `source.systemInfo` during QVM preview app `sendStreamFrame`.
/// @param state Record read through `state.context.configstrings`, `state.context.cvars`, `state.context`.
/// @param source Mutable QVM preview app record/storage; this routine assigns `source.systemInfo`.
/// @param created Value used by `if created==void then return false end if`.
/// @param now Current time used by this operation; it shares the clock domain of the compared timestamps.
function sendStreamFrame(state,source,created,now)
  systemInfo=state.context.configstrings[1]
  if systemInfo!=source.systemInfo then
    remote.updateServerSystemInfo(source.transport,systemInfo);source.systemInfo=systemInfo
  end if
  registry=state.context.cvars
  if (registry.modifiedFlags&cvar.USERINFO)!=0 then
    updated=try(remote.updateUserinfo(source.transport,cvar.infoString(registry,cvar.USERINFO)))
    if updated is error then return updated end if
    registry.modifiedFlags=registry.modifiedFlags&(~cvar.USERINFO)
  end if
  for each command in match.takeStreamCommands(state)
    queued=try(remote.queueReliable(source.transport,command));if queued is error then return queued end if
  end for
  if created==void then return false end if
  recorded=try(match.recordLocalUsercmd(state.context,0,created));if recorded is error then return recorded end if
  return remote.writeFrame(source.transport,created,now)
end function

/// Calls `mq3.platform.playable_window.open`, `mq3.client.map_loading.create`, `mq3.platform.playable_window.shutdown` and additional helpers from QVM preview app `runMatch`. The final path returns `loaded`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param map map record passed to the QVM preview app helper calls.
/// @param mapName Map name used to select the level and its associated assets.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param maxFrames Value used by `if archive==void or map==void or maxFrames==0 or maxFrames< -1 then return fail("invalid launch input") end if`.
/// @param settings Value forwarded to `runMatchWithLoading` for saved gameplay and video settings.
/// @param session session record passed to the QVM preview app helper calls.
/// @param source Record read through `source.name`.
function runMatch(archive,map,mapName,qvmRoot,maxFrames,settings,session,source)
  if archive==void or map==void or maxFrames==0 or maxFrames< -1 then return fail("invalid launch input") end if
  serverName="localhost";if source!=void then serverName=source.name end if
  screen=mapLoading.create(archive,mapName,serverName,source==void);if screen is error then if session==void then window.shutdown() end if;return screen end if
  loaded=try(runMatchWithLoading(archive,map,mapName,qvmRoot,maxFrames,settings,session,source,screen))
  mapLoading.release(screen);return loaded
end function

/// Release a partially loaded match while preserving an inherited menu window.
/// The desktop dispatcher will render its next menu in that same GL context.
function abortLoadingMatch(resources,result)
  state=resources.state
  if resources.attached then desktopSession.capture(state,resources.session) end if
  audioOutput.shutdown();qvmVideo.close(resources.videoManager);releaseCinematics()
  consoleBackground.release(resources.consoleBackgroundMedia);baseMatchDisplay.release(resources.consoleMedia)
  qvm2d.release(resources.hudCatalog);sceneBatch.release(resources.qvmCatalog)
  worldBatch.releaseMaterials(resources.worldCatalog)
  playableSky.release(resources.skyCatalog);playableFog.release(resources.fogCatalog)
  dynamicLights.release(resources.dlightCatalog);flares.release(resources.flareCatalog)
  releaseLightmaps(state.context.markMap)
  if resources.session==void then window.shutdown() end if
  match.shutdown(state)
  return result
end function

/// Updates `session.action` during QVM preview app `stopLoading`.
/// @param screen Value used by `mapLoading.release(screen)`.
/// @param resources Partially loaded match resources and optional desktop session.
/// @param result Value used by `if result is error then return result end if`.
function stopLoading(screen,resources,result)
  mapLoading.release(screen)
  if result is error then return abortLoadingMatch(resources,result) end if
  if resources.session!=void then resources.session.action="quit" end if
  return abortLoadingMatch(resources,0)
end function

/// Preserve the live cvars and release match resources before returning a
/// frame or renderer error to the desktop menu. The local server may still be
/// updating this state, so join it before taking the settings snapshot.
/// @param state Live match state whose settings must be captured before shutdown.
/// @param session Desktop session to retain across menu re-entry, or void for a smoke run.
/// @param serverWorker Local server worker to join before capture, if present.
/// @param videoManager Cinematic texture manager to close.
/// @param consoleBackgroundMedia Console background resource to release.
/// @param consoleMedia Console font resource to release.
/// @param hudCatalog QVM two-dimensional texture catalog to release.
/// @param qvmCatalog QVM scene material catalog to release.
/// @param worldCatalog BSP material catalog to release.
/// @param skyCatalog Sky catalog to release, if still active.
/// @param fogCatalog Fog catalog to release, if present.
/// @param dlightCatalog Dynamic-light catalog to release, if present.
/// @param flareCatalog Lens-flare catalog to release, if present.
/// @param result Original frame or renderer error returned to the caller.
function abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,result)
  if serverWorker!=void then localServerWorker.join(serverWorker) end if
  if session!=void then desktopSession.capture(state,session) end if
  audioOutput.shutdown();qvmVideo.close(videoManager);releaseCinematics()
  consoleBackground.release(consoleBackgroundMedia);baseMatchDisplay.release(consoleMedia)
  qvm2d.release(hudCatalog);sceneBatch.release(qvmCatalog);worldBatch.releaseMaterials(worldCatalog)
  playableSky.release(skyCatalog);playableFog.release(fogCatalog)
  dynamicLights.release(dlightCatalog);flares.release(flareCatalog)
  releaseLightmaps(state.context.markMap)
  if session==void then window.shutdown() end if
  match.shutdown(state)
  return result
end function

/// Updates `session.videoWidth`, `session.videoHeight`, `session.action`, `session.videoRestart` during QVM preview app `runMatchWithLoading`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param map Record read through `map.counts`.
/// @param mapName Map name used to select the level and its associated assets.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param maxFrames Value used by `interactiveInput=maxFrames<0`.
/// @param settings Saved match settings forwarded to `bootMatch`.
/// @param session Mutable QVM preview app record/storage; this routine assigns `session.videoWidth`, `session.videoHeight`, `session.action`, `session.videoRestart`.
/// @param source Record read through `source.demo`, `source.transport.completed`, `source.scene.dlights`, `source.refdef.flags` and additional values.
/// @param screen Record read through `screen.startedAt`, `screen.catalog`, `screen.scripts`, `screen.indexMillis`.
function runMatchWithLoading(archive,map,mapName,qvmRoot,maxFrames,settings,session,source,screen)
  startupAt=screen.startedAt
  // The menu's live fullscreen context can carry directly into the match.
  // Direct launches and changed video modes still open their configured mode.
  state=try(bootMatch(archive,map,mapName,qvmRoot,settings,source,session));if state is error then return state end if
  mode=void;if session!=void then mode=desktopVideo.reuseForMatch(state.context.cvars,session.videoWidth,session.videoHeight,session.videoFallback,session.videoMode) end if
  if mode==void then previousVideo=void;if session!=void then previousVideo=session.videoMode end if;mode=desktopVideo.open(state.context.cvars,previousVideo) end if
  if mode is error then window.shutdown();match.shutdown(state);return mode end if
  resources=LoadingResources(state,session,false,void,void,void,void,void,void,void,void,void,void)
  if session!=void then session.videoWidth=mode.width;session.videoHeight=mode.height;session.videoFallback=mode.fallback;session.videoMode=mode end if
  qvmBootAt=window.milliseconds();loading=mapLoading.show(screen,"maps/"+mapName+".bsp",mode.width,mode.height,state.context.configstrings,true);if loading is error or not loading then return stopLoading(screen,resources,loading) end if
  if session==void then ensurePlayableBindings(state) end if
  clientClock=cgameClock.create(state.context.now,state.context.snapshotNumber,state.context.latestSnapshot.serverTime);if clientClock is error then return abortLoadingMatch(resources,clientClock) end if
  bootedUi=match.bootUi(state);if bootedUi is error then return abortLoadingMatch(resources,bootedUi) end if
  if session!=void then attached=desktopSession.attach(state,session);if attached is error then return abortLoadingMatch(resources,attached) end if;resources.attached=true end if
  videoManager=qvmVideo.create(state.context.cinematics,CINEMATIC_TEXTURE_FIRST_SLOT,cinematics.MAX_HANDLES);if videoManager is error then return abortLoadingMatch(resources,videoManager) end if;resources.videoManager=videoManager
  frameCache=sceneGeometry.createFrameCache(void,MD3_FRAME_CACHE_ENTRIES);if frameCache is error then return abortLoadingMatch(resources,frameCache) end if
  // BaseQ3 keeps impact marks alive and resubmits them every frame. Admit a
  // bounded number of new fragments per frame; gameplay and one-shot effects
  // remain synchronous. Share decisions across every view and portal.
  cosmeticBudget=cosmeticPolyBudget.create(512,12);if cosmeticBudget is error then return abortLoadingMatch(resources,cosmeticBudget) end if
  cosmeticPolyBudget.beginFrame(cosmeticBudget)
  view=largestView(state.context.renderViews);if view==void then return abortLoadingMatch(resources,fail("cgame submitted no render view")) end if
  uiBootAt=window.milliseconds();loading=mapLoading.show(screen,"graphics",mode.width,mode.height,state.context.configstrings,false);if loading is error or not loading then return stopLoading(screen,resources,loading) end if
  scripts=screen.scripts
  scriptIndexAt=window.milliseconds();loading=mapLoading.show(screen,"game media",mode.width,mode.height,state.context.configstrings,false);if loading is error or not loading then return stopLoading(screen,resources,loading) end if
  qvmCatalog=sceneMaterials.buildIndexed(archive,[],state.context.assets,state.context.assetKinds,QVM_TEXTURE_FIRST_SLOT,MAX_QVM_TEXTURE_SLOTS,state.context.shaderRemaps,scripts);if qvmCatalog is error then return abortLoadingMatch(resources,qvmCatalog) end if;resources.qvmCatalog=qvmCatalog
  shadowVariable=cvar.get(state.context.cvars,"cg_shadows","1",cvar.ARCHIVE);lodScaleVariable=cvar.get(state.context.cvars,"r_lodscale","5",cvar.CHEAT);lodBiasVariable=cvar.get(state.context.cvars,"r_lodbias","0",cvar.ARCHIVE)
  finishVariable=cvar.get(state.context.cvars,"r_finish","0",cvar.ARCHIVE)
  vertexLightingVariable=cvar.get(state.context.cvars,"r_vertexLight","0",cvar.ARCHIVE);activeVertexLighting=vertexLightingVariable.integer!=0
  preparedViews=prepareViews(state.context.renderViews,qvmCatalog,archive,state.context.modelAssets,state.context.assets,state.context.assetKinds,frameCache,state.context.lightGrid,videoManager,void,void,void,void,shadowVariable.integer,lodScaleVariable.value,lodBiasVariable.integer,mode,cosmeticBudget);if preparedViews is error then return abortLoadingMatch(resources,preparedViews) end if
  hudCatalog=qvm2d.buildIndexed(archive,state.context.renderQueue.commands,state.context.assets,state.context.assetKinds,QVM_2D_TEXTURE_FIRST_SLOT,MAX_QVM_2D_TEXTURE_SLOTS,SOURCE_WIDTH,SOURCE_HEIGHT,mode.width,mode.height,state.context.shaderRemaps,scripts);if hudCatalog is error then return abortLoadingMatch(resources,hudCatalog) end if;resources.hudCatalog=hudCatalog
  consoleBackgroundMedia=consoleBackground.load(archive,CONSOLE_BACKGROUND_TEXTURE_SLOT);if consoleBackgroundMedia is error then return abortLoadingMatch(resources,consoleBackgroundMedia) end if;resources.consoleBackgroundMedia=consoleBackgroundMedia
  consoleMedia=baseMatchDisplay.load(archive,CONSOLE_FONT_TEXTURE_SLOT);if consoleMedia is error then return abortLoadingMatch(resources,consoleMedia) end if;resources.consoleMedia=consoleMedia
  boundVideo=qvmVideo.bindCatalog(videoManager,hudCatalog,state.context.now);if boundVideo is error then return abortLoadingMatch(resources,boundVideo) end if
  sceneAt=window.milliseconds();loading=mapLoading.show(screen,"sounds",mode.width,mode.height,state.context.configstrings,false);if loading is error or not loading then return stopLoading(screen,resources,loading) end if
  soundCatalog=qvmSoundAssets.load(archive,state.context.assets,state.context.assetKinds);if soundCatalog is error then return abortLoadingMatch(resources,soundCatalog) end if
  audio=qvmPlayback.create(soundCatalog,22050,qvmSoundAssets.CHUNK_FRAMES);if audio is error then return abortLoadingMatch(resources,audio) end if
  applied=qvmPlayback.apply(audio,state.context.soundCommands);if applied is error then return abortLoadingMatch(resources,applied) end if
  soundAt=window.milliseconds();loading=mapLoading.show(screen,"maps/"+mapName+".bsp",mode.width,mode.height,state.context.configstrings,false);if loading is error or not loading then return stopLoading(screen,resources,loading) end if
  worldCatalog=materials.loadIndexed(archive,map,QVM_TEXTURE_FIRST_SLOT-WORLD_TEXTURE_FIRST_SLOT-16,WORLD_TEXTURE_FIRST_SLOT,scripts[0],scripts[1]);if worldCatalog is error then return abortLoadingMatch(resources,worldCatalog) end if;resources.worldCatalog=worldCatalog
  materials.seedImageCacheFromCatalog(qvmCatalog.imageCache,worldCatalog)
  sceneMaterials.warmRegisteredPlayerSkins(qvmCatalog,archive,state.context.assets,state.context.assetKinds)
  sceneMaterials.warmRegisteredEffectImages(qvmCatalog,archive,state.context.assets,state.context.assetKinds)
  sceneMaterials.warmServerModelImages(qvmCatalog,archive,state.context.assets,state.context.assetKinds,state.context.modelAssets,state.context.configstrings)
  boundVideo=qvmVideo.bindCatalog(videoManager,worldCatalog,state.context.now);if boundVideo is error then return abortLoadingMatch(resources,boundVideo) end if
  nextWorldTextureSlot=WORLD_TEXTURE_FIRST_SLOT+worldCatalog.textureCount
  skyCatalog=void;availableWorldTextureSlots=QVM_TEXTURE_FIRST_SLOT-nextWorldTextureSlot
  if availableWorldTextureSlots>=playableSky.REQUIRED_TEXTURES then loadedSky=try(playableSky.loadMap(archive,map,scripts[0],nextWorldTextureSlot,availableWorldTextureSlots));if not (loadedSky is error) and loadedSky!=void then skyCatalog=loadedSky;nextWorldTextureSlot=skyCatalog.firstTextureSlot+skyCatalog.textureCount end if end if
  resources.skyCatalog=skyCatalog
  fogCatalog=void
  if map.counts[12]>0 and nextWorldTextureSlot<QVM_TEXTURE_FIRST_SLOT then loadedFog=try(playableFog.load(map,scripts[0]));if not (loadedFog is error) then assignedFog=playableFog.assignTexture(loadedFog,nextWorldTextureSlot);if not (assignedFog is error) then fogCatalog=loadedFog;nextWorldTextureSlot=nextWorldTextureSlot+1 end if end if end if
  resources.fogCatalog=fogCatalog
  dlightCatalog=void
  if nextWorldTextureSlot<QVM_TEXTURE_FIRST_SLOT then loadedDlights=try(dynamicLights.createCatalog(nextWorldTextureSlot));if not (loadedDlights is error) then dlightCatalog=loadedDlights;nextWorldTextureSlot=nextWorldTextureSlot+1 end if end if
  resources.dlightCatalog=dlightCatalog
  flareCatalog=void;flareVariable=cvar.get(state.context.cvars,"r_flares","0",cvar.ARCHIVE)
  if nextWorldTextureSlot<QVM_TEXTURE_FIRST_SLOT then loadedFlares=try(flares.load(archive,map,scripts[0],nextWorldTextureSlot,flareVariable.integer!=0));if not (loadedFlares is error) then flareCatalog=loadedFlares;if flareCatalog.image!=void then nextWorldTextureSlot=nextWorldTextureSlot+1 end if end if end if
  resources.flareCatalog=flareCatalog
  worldConfig=worldSelection.defaults(mode.width,mode.height);if worldConfig is error then return abortLoadingMatch(resources,worldConfig) end if
  subdivisionsVariable=cvar.get(state.context.cvars,"r_subdivisions","4",cvar.ARCHIVE)
  patchError=subdivisionsVariable.value;if patchError<1.0 then patchError=1.0 end if;if patchError>64.0 then patchError=64.0 end if
  patchError=numeric.f32(patchError)
  worldConfig.patchError=patchError
  lodCurveError=cvar.get(state.context.cvars,"r_lodCurveError","250",cvar.ARCHIVE|cvar.CHEAT)
  worldConfig.lodCurveError=lodCurveError.value
  worldSelection.setView(worldConfig,view.refdef)
  worldCache=worldSelection.buildCacheForPatches(map,worldConfig.patchError,true);if worldCache is error then return abortLoadingMatch(resources,worldCache) end if
  // Visible world surfaces are occluders, not an expendable performance
  // budget. Keep every selected surface even on maps larger than q3dm1.
  worldConfig.triangleBudget=worldCache.totalTriangleCount
  configured=worldSelection.setIndexedCulling(worldCache,scripts[0]);if configured is error then return abortLoadingMatch(resources,configured) end if
  selected=worldSelection.prepareCached(worldCache,selectionCamera(view),worldConfig);if selected is error then return abortLoadingMatch(resources,selected) end if
  skyFlags=array(map.counts[1],false);dlightReceiveFlags=array(map.counts[1],false)
  if map.counts[1]>0 then
    for textureIndex=0 to map.counts[1]-1
      mapShader=materials.shaderName(map,textureIndex);if mapShader is error then return abortLoadingMatch(resources,mapShader) end if
      surfaceFlags=materials.shaderSurfaceFlags(map,textureIndex);if surfaceFlags is error then return abortLoadingMatch(resources,surfaceFlags) end if
      contentFlags=materials.shaderContentFlags(map,textureIndex);if contentFlags is error then return abortLoadingMatch(resources,contentFlags) end if
      // Fog brushes define a volume, not opaque world geometry. Their visible
      // BSP boundary must be skipped while ordinary faces inside still receive
      // the fog overlay.
      skyFlags[textureIndex]=playableSky.isSkyShaderIndexed(scripts[0],mapShader) or (contentFlags&64)!=0
      dlightReceiveFlags[textureIndex]=not skyFlags[textureIndex] and (surfaceFlags&0x20000)==0
    end for
  end if
  for each material in worldCatalog.materials if material.textureIndex>=0 and material.textureIndex<len(dlightReceiveFlags) and material.sort>3.0 then dlightReceiveFlags[material.textureIndex]=false end if end for
  retainedWorldCache=retainedWorld.createWithLighting(worldCache,worldCatalog,skyFlags,fogCatalog,dlightCatalog,dlightReceiveFlags,activeVertexLighting);if retainedWorldCache is error then return abortLoadingMatch(resources,retainedWorldCache) end if
  worldPrepared=retainedWorld.select(retainedWorldCache,selected);if worldPrepared is error then return abortLoadingMatch(resources,worldPrepared) end if;selectedFaces=selected.selection.faceIndexes
  loadClient=0;if source!=void then loadClient=state.context.serverStream.protocol.gamestateState.clientNum end if
  mapLoading.collectIcons(screen,state.context.configstrings,state.context.assets,state.context.assetKinds,loadClient)
  worldAt=window.milliseconds();loading=mapLoading.show(screen,"clients",mode.width,mode.height,state.context.configstrings,false);if loading is error or not loading then return stopLoading(screen,resources,loading) end if
  mapLoading.release(screen)
  keys=inputLatch.create(256);if keys is error then return abortLoadingMatch(resources,keys) end if;nativeInput=NativeInput([0,0],keys);ui=localQvmUi.attach(state,nativeInput,nativeKeyDown,nativeMouseDelta);if ui is error then return abortLoadingMatch(resources,ui) end if
  uploaded=worldBatch.uploadMaterials(worldCatalog);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if
  uploaded=sceneBatch.upload(qvmCatalog);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if
  uploaded=qvm2d.upload(hudCatalog);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if
  uploaded=consoleBackground.upload(consoleBackgroundMedia);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if
  uploaded=baseMatchDisplay.upload(consoleMedia);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if
  if skyCatalog!=void then uploaded=playableSky.upload(skyCatalog);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if end if
  if fogCatalog!=void then uploaded=playableFog.upload(fogCatalog);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if end if
  if dlightCatalog!=void then uploaded=dynamicLights.upload(dlightCatalog);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if end if
  if flareCatalog!=void then uploaded=flares.upload(flareCatalog);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if end if
  uploaded=uploadLightmaps(map);if uploaded is error then return abortLoadingMatch(resources,uploaded) end if
  audioStarted=try(audioOutput.init(22050));if audioStarted is error then print "Warning: audio output unavailable; continuing without sound." end if
  readyAt=window.milliseconds();print "QVM startup profile: boot="+str(qvmBootAt-startupAt-screen.indexMillis)+"ms ui="+str(uiBootAt-qvmBootAt)+"ms shaders="+str(screen.indexMillis+scriptIndexAt-uiBootAt)+"ms scene="+str(sceneAt-scriptIndexAt)+"ms sounds="+str(soundAt-sceneAt)+"ms world="+str(worldAt-soundAt)+"ms upload="+str(readyAt-worldAt)+"ms total="+str(readyAt-startupAt)+"ms"
  print "QVM retained world: enabled="+str(retainedWorldCache.enabled)+" staticPrimes="+str(retainedWorldCache.staticPrimes)+" (worldRebuild timing includes selected effects)"
  rendererName="software";if window.hardwareRenderer() then rendererName="hardware OpenGL" end if;print "QVM renderer: "+rendererName+" / "+str(window.glInfo(1))
  titleState=fpsTitle.create("Original QVM "+mapName,window.milliseconds());window.setTitle(fpsTitle.initialTitle(titleState))
  frames=0;hudMs=0;videoBindMs=0;soundApplyMs=0;textureUploadMs=0
  // Discard key/mouse messages accumulated while the QVMs and retail assets
  // were loading.  Rebasing those old native timestamps onto the game clock
  // made them negative after a slow cold start and crashed the input bridge.
  window.inputClear();discardedEvents=window.inputEvents(256);if discardedEvents is error then return abortLoadingMatch(resources,discardedEvents) end if
  state.context.console=[];quitRequested=false;uploadedSceneSlot=qvmCatalog.nextTextureSlot;uploadedHudTextures=len(hudCatalog.textures);soundAssetCount=len(state.context.assets);simulationMs=0;gameMs=0;cgameMs=0;uiMs=0;geometryMs=0;batchMs=0;renderMs=0;draw3dMs=0;worldDrawMs=0;sceneDrawMs=0;workerWaitMs=0;overlayMs=0;audioMs=0;totalMs=0;pipelineProfile=PipelineProfile(0,0,0);simulationTicks=0;simulationTime=state.context.now;simulationStart=simulationTime;realStart=window.milliseconds()
  previousWall=realStart;hostTime=simulationStart;wasPaused=false;lastSave=realStart
  demoPlaying=source!=void and source.demo
  initialDemoTime=state.context.latestSnapshot.serverTime
  streamFailure=void
  pauseRequest=cvar.get(state.context.cvars,"cl_paused","0",0)
  if source!=void then simulationStart=realStart;hostTime=simulationStart end if
  frameState=frameInput.create(state.context.latestSnapshot.playerState.viewangles,state.context.latestSnapshot.playerState.delta_angles,simulationStart,state.context.latestSnapshot.serverTime);if frameState is error then return abortLoadingMatch(resources,frameState) end if
  frameInput.bindConfig(frameState,state.context.cvars)
  initialPlan=frameInput.prepare(frameState,simulationStart,state.context.commandNumber,clientClock.state.connectionState,true,false,false);inputBridge=ClientInputBridge(frameState,initialPlan,ui,state);match.attachInputClear(state,inputBridge,clearClientInput)
  // The BSP, world catalog and static effect layout are fixed for this match.
  // Refdef time, camera and current lights still drive every portal draw.
  portalCache=portalPass.worldBatchCache()
  worldSelectMs=0;worldRebuildMs=0;worldEffectsMs=0;portalPrepareMs=0;worldRebuildCount=0
  frameHistogram=frameTiming.histogram();maximumFrameMs=0;interactiveInput=maxFrames<0
  serverWorker=void;if source==void then serverWorker=localServerWorker.create();if serverWorker is error then return abortLoadingMatch(resources,serverWorker) end if end if
  defer localServerWorker.close(serverWorker)
  pendingGameSounds=[]
  while not window.shouldClose() and not quitRequested and (maxFrames<0 or frames<maxFrames)
    startedAt=window.milliseconds();uiTime=simulationStart+frameTiming.elapsed(realStart,startedAt);steps=0;state.context.soundCommands=pendingGameSounds;pendingGameSounds=[]
    // Com_ModifyMsec caps a local server frame at 200 ms. Discard excess
    // wall time so a single stall cannot trigger more stalls while catching up.
    frameMsec=frameTiming.elapsed(previousWall,startedAt);if frameMsec>200 then frameMsec=200 end if;previousWall=startedAt
    serverTime=hostTime;if not wasPaused then serverTime=serverTime+frameMsec end if
    if source!=void then serverTime=startedAt end if
    demoTime=void
    if demoPlaying then demoTime=initialDemoTime+frameTiming.elapsed(realStart,startedAt) end if
    begun=inputLatch.beginFrame(nativeInput.keys);if begun is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,begun) end if;window.poll()
    state.context.now=serverTime
    plan=frameInput.prepare(frameState,serverTime,state.context.commandNumber,clientClock.state.connectionState,true,wasPaused,wasPaused);if plan is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,plan) end if;inputBridge.plan=plan
    // Bounded smoke/performance runs must not depend on physical desktop
    // activity. Continue pumping Win32 lifecycle/close messages, but keep the
    // game commands and the UI's key/mouse callbacks neutral in this mode.
    if interactiveInput then
      nativeInput.mouse=window.mouseDelta();nativeEvents=window.inputEvents(256);if nativeEvents is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,nativeEvents) end if;observed=observeNativeInputEvents(nativeInput,nativeEvents);if observed is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,observed) end if
      eventNow=window.milliseconds()
      for each event in nativeEvents
        if demoPlaying and event.type==window.INPUT_KEY and event.value2!=0 and match.keyCatcher(state)==0 and ((event.value<128 and event.value!=96 and event.value!=126) or event.value==178) then
          session.action="menu";break
        end if
        event.time=serverTime-frameTiming.elapsed(event.time,eventNow)
        if event.time<frameState.oldFrameTime then event.time=frameState.oldFrameTime end if
        applied=applyInputEvent(inputBridge,state,event);if applied is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,applied) end if
      end for
    else
      window.inputClear()
    end if
    inputCommands.execute(state.context.commandState)
    if session!=void and session.action!="" then break end if
    toggleFullscreen=window.takeVideoRestart()
    if toggleFullscreen or (session!=void and session.videoRestart) then
      if session!=void then session.videoRestart=false end if
      changedMode=try(desktopVideo.apply(state.context.cvars,toggleFullscreen,mode))
      if changedMode is error then
        return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,changedMode)
      else
        // The GL context already changed. Preserve its dimensions and actual
        // fallback state even if a subsequent texture reupload aborts this match.
        if session!=void then session.videoWidth=changedMode.width;session.videoHeight=changedMode.height;session.videoFallback=changedMode.fallback;session.videoMode=changedMode end if
        // apply creates a new GL context; every static texture slot must be
        // restored even if the picmip value did not change.
        uploaded=worldBatch.uploadMaterials(worldCatalog);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if
        uploaded=sceneBatch.upload(qvmCatalog);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if
        uploaded=qvm2d.upload(hudCatalog);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if
        uploaded=consoleBackground.upload(consoleBackgroundMedia);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if
        uploaded=baseMatchDisplay.upload(consoleMedia);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if
        if skyCatalog!=void then uploaded=playableSky.upload(skyCatalog);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if end if
        if fogCatalog!=void then uploaded=playableFog.upload(fogCatalog);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if end if
        if dlightCatalog!=void then uploaded=dynamicLights.upload(dlightCatalog);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if end if
        if flareCatalog!=void then uploaded=flares.upload(flareCatalog);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if end if
        uploaded=uploadLightmaps(map);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if
        window.setTitle(fpsTitle.initialTitle(titleState))
        mode=changedMode;worldConfig.width=mode.width;worldConfig.height=mode.height
        patchError=subdivisionsVariable.value;if patchError<1.0 then patchError=1.0 end if;if patchError>64.0 then patchError=64.0 end if
        patchError=numeric.f32(patchError)
        nextVertexLighting=vertexLightingVariable.integer!=0
        if patchError!=worldConfig.patchError or nextVertexLighting!=activeVertexLighting then
          rebuiltCache=worldCache
          if patchError!=worldConfig.patchError then
            rebuiltCache=worldSelection.buildCacheForPatches(map,patchError,true);if rebuiltCache is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,rebuiltCache) end if
            configured=worldSelection.setIndexedCulling(rebuiltCache,scripts[0]);if configured is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,configured) end if
          end if
          worldConfig.patchError=patchError;worldConfig.triangleBudget=rebuiltCache.totalTriangleCount
          worldSelection.setView(worldConfig,view.refdef)
          rebuiltSelected=worldSelection.prepareCached(rebuiltCache,selectionCamera(view),worldConfig);if rebuiltSelected is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,rebuiltSelected) end if
          rebuiltRetained=retainedWorld.createWithLighting(rebuiltCache,worldCatalog,skyFlags,fogCatalog,dlightCatalog,dlightReceiveFlags,nextVertexLighting);if rebuiltRetained is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,rebuiltRetained) end if
          worldCache=rebuiltCache;selected=rebuiltSelected;retainedWorldCache=rebuiltRetained;activeVertexLighting=nextVertexLighting;portalCache=portalPass.worldBatchCache()
          worldPrepared=retainedWorld.select(retainedWorldCache,selected);if worldPrepared is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,worldPrepared) end if
          selectedFaces=selected.selection.faceIndexes
          print "QVM graphics rebuild: subdivisions="+str(patchError)+" vertexLighting="+str(activeVertexLighting)
        end if
      end if
    end if
    if session!=void and frameTiming.elapsed(lastSave,startedAt)>=1000 then desktopSession.save(state,session);lastSave=startedAt end if
    paused=source==void and pauseRequest.integer!=0
    if paused!=wasPaused then
      if paused then serverTime=hostTime end if
      plan=frameInput.prepare(frameState,serverTime,state.context.commandNumber,clientClock.state.connectionState,true,paused,paused);if plan is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,plan) end if;inputBridge.plan=plan
      cgameClock.setPaused(clientClock,paused,paused,true)
    end if
    wasPaused=paused;hostTime=serverTime
    if source==void then
      nextSimulationTime=simulationTime
      while not paused and nextSimulationTime+50<=serverTime and steps<4 nextSimulationTime=nextSimulationTime+50;steps=steps+1 end while
    else
      synced=try(updateStream(state,source,clientClock,serverTime,demoTime))
      if synced is error then streamFailure=synced;break end if
      if not synced then session.action="stream-reload";break end if
      if demoPlaying and source.transport.completed and demoTime>state.context.latestSnapshot.serverTime then session.action="menu";break end if
    end if
    state.context.now=serverTime
    // Local commands use this frame's host time for immediate prediction.
    // The game VM consumes them after Cgame has prepared the render packet.
    cmdTime=serverTime
    if source!=void then cmdTime=frameInput.commandTime(frameState,clientClock.state.serverTime,clientClock.state.connectionState==8) end if
    created=frameInput.finish(frameState,plan,cmdTime,match.cgameUserCmdValue(state),match.cgameSensitivity(state),match.keyCatcher(state),match.anyKeyDown(state));if created is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,created) end if
    if source==void then
      // Prediction sees this command now; the game VM consumes it in the
      // worker after Cgame has finished preparing this frame's render data.
      if created!=void then recorded=match.recordLocalUsercmd(state.context,0,created);if recorded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,recorded) end if end if
    else if not demoPlaying then
      sent=try(sendStreamFrame(state,source,created,serverTime));if sent is error then streamFailure=sent;break end if
    end if
    // Remote CL_SendCmd still precedes CL_SetCGameTime and uses the previous
    // Cgame server time; local commands use the current host time above.
    afterGame=window.milliseconds();gameMs=gameMs+afterGame-startedAt
    // Original SCR_DrawScreenField suppresses the game beneath fullscreen UI
    // (Setup/Controls), but keeps it behind the translucent ingame menu.
    uiFullscreen=false
    if uiSession.active(ui) then uiFullscreen=localQvmUi.fullscreen(state);if uiFullscreen is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uiFullscreen) end if end if
    if uiFullscreen then
      reset=match.beginRendererFrame(state);if reset is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,reset) end if
    else
      drawnFrame=drawFrame(state,clientClock,serverTime,demoTime,source==void);if drawnFrame is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawnFrame) end if
      gameView=largestView(state.context.renderViews);if gameView!=void then view=gameView end if
    end if
    afterCgame=window.milliseconds();cgameMs=cgameMs+afterCgame-afterGame
    uiFrame=refreshUiFrame(ui,uiTime);if uiFrame is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uiFrame) end if
    quitRequested=requestedQuit(state);state.context.console=[];if quitRequested then break end if
    cinematicSamples=collectCinematicAudio(state,audio);if cinematicSamples is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,cinematicSamples) end if
    afterSimulation=window.milliseconds();uiMs=uiMs+afterSimulation-afterCgame;simulationMs=simulationMs+afterSimulation-startedAt
    cosmeticPolyBudget.beginFrame(cosmeticBudget)
    preparedViews=prepareViews(state.context.renderViews,qvmCatalog,archive,state.context.modelAssets,state.context.assets,state.context.assetKinds,frameCache,state.context.lightGrid,videoManager,preparedViews,pipelineProfile,fogCatalog,dlightCatalog,shadowVariable.integer,lodScaleVariable.value,lodBiasVariable.integer,mode,cosmeticBudget);if preparedViews is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,preparedViews) end if
    preparedPortals=void
    if not uiFullscreen then
      worldStartedAt=window.milliseconds();worldSelection.setView(worldConfig,view.refdef)
      worldConfig.lodCurveError=lodCurveError.value
      nextWorld=worldSelection.prepareCachedRetained(worldCache,selectionCamera(view),worldConfig,selected);if nextWorld is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,nextWorld) end if
      worldSelectMs=worldSelectMs+window.milliseconds()-worldStartedAt
      if not worldSelection.sameFaces(selectedFaces,nextWorld.selection.faceIndexes) then
        rebuildStartedAt=window.milliseconds();worldPrepared=retainedWorld.select(retainedWorldCache,nextWorld);if worldPrepared is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,worldPrepared) end if
        worldRebuildMs=worldRebuildMs+window.milliseconds()-rebuildStartedAt;worldRebuildCount=worldRebuildCount+1
        selectedFaces=nextWorld.selection.faceIndexes
      end if
      selected=nextWorld;portalsStartedAt=window.milliseconds()
      preparedPortals=preparePortals(preparedViews,selected.renderData,portalCache,worldCatalog,qvmCatalog,archive,state.context.modelAssets,state.context.assets,state.context.assetKinds,frameCache,state.context.lightGrid,videoManager,worldCache,worldConfig,skyFlags,fogCatalog,dlightCatalog,dlightReceiveFlags,shadowVariable.integer,lodScaleVariable.value,lodBiasVariable.integer,activeVertexLighting,cosmeticBudget);if preparedPortals is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,preparedPortals) end if
      portalPrepareMs=portalPrepareMs+window.milliseconds()-portalsStartedAt
    end if
    afterGeometry=window.milliseconds();geometryMs=geometryMs+afterGeometry-afterSimulation
    refreshedHud=qvm2d.refresh(hudCatalog,state.context.renderQueue.commands,state.context.assets,state.context.assetKinds,SOURCE_WIDTH,SOURCE_HEIGHT,mode.width,mode.height);if refreshedHud is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,refreshedHud) end if
    if len(hudCatalog.textures)>uploadedHudTextures then uploaded=qvm2d.uploadFrom(hudCatalog,uploadedHudTextures);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if;uploadedHudTextures=uploaded end if
    afterHud=window.milliseconds();hudMs=hudMs+afterHud-afterGeometry
    boundVideo=qvmVideo.bindCatalog(videoManager,hudCatalog,uiTime);if boundVideo is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,boundVideo) end if
    afterVideoBind=window.milliseconds();videoBindMs=videoBindMs+afterVideoBind-afterHud
    if len(state.context.assets)!=soundAssetCount then synced=qvmSoundAssets.sync(soundCatalog,state.context.assets,state.context.assetKinds);if synced is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,synced) end if;soundAssetCount=len(state.context.assets) end if
    applied=qvmPlayback.apply(audio,state.context.soundCommands);if applied is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,applied) end if
    appliedSoundCount=len(state.context.soundCommands)
    afterSoundApply=window.milliseconds();soundApplyMs=soundApplyMs+afterSoundApply-afterVideoBind
    if qvmCatalog.nextTextureSlot>uploadedSceneSlot then uploaded=worldBatch.uploadMaterialsFrom(qvmCatalog,uploadedSceneSlot);if uploaded is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,uploaded) end if;uploadedSceneSlot=qvmCatalog.nextTextureSlot end if
    videoUploads=qvmVideo.update(videoManager,uiTime);if videoUploads is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,videoUploads) end if
    for each videoUpload in videoUploads if not window.uploadTextureNoMip(videoUpload.slot,videoUpload.pixels,videoUpload.width,videoUpload.height) then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,fail("could not upload shader cinematic frame")) end if end for
    afterBatch=window.milliseconds();textureUploadMs=textureUploadMs+afterBatch-afterSoundApply;batchMs=batchMs+afterBatch-afterGeometry
    if serverWorker!=void and (steps>0 or created!=void or not paused and state.game.botEnable!=0) then
      queued=localServerWorker.submit(serverWorker,state,serverTime,simulationTime,steps,created!=void,not paused)
      if queued is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,queued) end if
    end if
    window.beginFrame(0,0,0)
    // Retail RB_BeginDrawingView applies r_finish once before drawing the view.
    // The cvar record stays live when ui.qvm changes the option at runtime.
    if finishVariable.integer==1 and not window.finishGpu() then
      if serverWorker!=void then localServerWorker.join(serverWorker) end if
      return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,fail("could not finish OpenGL frame"))
    end if
    preparedViewIndex=0
    for each preparedView in preparedViews
      window.clearDepth(0.0)
      preparedPortal=void;if preparedPortals!=void then preparedPortal=preparedPortals[preparedViewIndex] end if
      if preparedPortal!=void then
        if (preparedPortal.plan.refdef.flags&1)==0 then
          if skyCatalog!=void then drawn=playableSky.drawViewport(skyCatalog,preparedPortal.plan.refdef.viewaxis,preparedPortal.target.area,preparedPortal.plan.refdef.time);if drawn is error then print "MiniQuake3: sky rendering disabled for this match: "+drawn.message;playableSky.release(skyCatalog);skyCatalog=void end if end if
          worldStartedAt=window.milliseconds();drawn=worldBatch.drawMaterialsLitViewport(preparedPortal.world,preparedPortal.target.projection,preparedPortal.plan.refdef.time,preparedPortal.source.scene.dlights,preparedPortal.target.area);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if;worldDrawMs=worldDrawMs+window.milliseconds()-worldStartedAt
        end if
        sceneStartedAt=window.milliseconds();drawn=sceneBatch.drawLitViewportShadows(preparedPortal.batch,preparedPortal.target.projection,preparedPortal.target.area,preparedPortal.plan.refdef.time,preparedPortal.source.scene.dlights,preparedPortal.plan.view.mirror);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if;sceneDrawMs=sceneDrawMs+window.milliseconds()-sceneStartedAt
        drawn=flares.drawViewport(flareCatalog,fogCatalog,preparedPortal.source.scene.dlights,preparedPortal.target.projection,preparedPortal.target.area,preparedPortal.plan.refdef.time,preparedViewIndex*2);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if
        // Match RB_BeginDrawingView: retain portal color, reset depth, then
        // let the main portal surface mask the recursive image.
        window.clearDepth(0.0)
      end if
      if (preparedView.source.refdef.flags&1)==0 then
        // A fullscreen software sky would erase the retained recursive color.
        // With a portal, draw it at far depth after the portal/main world so
        // the depth-writing portal surface masks it like the original sky.
        if preparedPortal==void and skyCatalog!=void then drawn=playableSky.drawViewport(skyCatalog,preparedView.source.refdef.viewaxis,preparedView.target.area,preparedView.source.refdef.time);if drawn is error then print "MiniQuake3: sky rendering disabled for this match: "+drawn.message;playableSky.release(skyCatalog);skyCatalog=void end if end if
        worldStartedAt=window.milliseconds();drawn=worldBatch.drawMaterialsLitViewport(worldPrepared,preparedView.target.projection,preparedView.source.refdef.time,preparedView.source.scene.dlights,preparedView.target.area);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if;worldDrawMs=worldDrawMs+window.milliseconds()-worldStartedAt
        if preparedPortal!=void and skyCatalog!=void then drawn=playableSky.drawViewport(skyCatalog,preparedView.source.refdef.viewaxis,preparedView.target.area,preparedView.source.refdef.time);if drawn is error then print "MiniQuake3: sky rendering disabled for this match: "+drawn.message;playableSky.release(skyCatalog);skyCatalog=void end if end if
      end if
      sceneStartedAt=window.milliseconds();drawn=sceneBatch.drawLitViewportShadows(preparedView.batch,preparedView.target.projection,preparedView.target.area,preparedView.source.refdef.time,preparedView.source.scene.dlights,false);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if;sceneDrawMs=sceneDrawMs+window.milliseconds()-sceneStartedAt
      drawn=flares.drawViewport(flareCatalog,fogCatalog,preparedView.source.scene.dlights,preparedView.target.projection,preparedView.target.area,preparedView.source.refdef.time,preparedViewIndex*2+1);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if
      preparedViewIndex=preparedViewIndex+1
    end for
    draw3dMs=draw3dMs+window.milliseconds()-afterBatch
    if serverWorker!=void then
      waitStartedAt=window.milliseconds()
      completed=localServerWorker.join(serverWorker);if completed is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,completed) end if
      workerWaitMs=workerWaitMs+window.milliseconds()-waitStartedAt
      if completed!=void then
        simulationTime=completed.simulationTime;simulationTicks=simulationTicks+completed.ticks
        if completed.snapshotNumber>=0 then
          published=cgameClock.publishSnapshot(clientClock,completed.snapshotNumber,completed.snapshotServerTime,0)
          if published is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,published) end if
        end if
        if appliedSoundCount<len(state.context.soundCommands) then
          for index=appliedSoundCount to len(state.context.soundCommands)-1 pendingGameSounds=pendingGameSounds+[state.context.soundCommands[index]] end for
        end if
      end if
    end if
    overlayStartedAt=window.milliseconds()
    if not uiFullscreen then cinematicDraws=drawCinematics(state,mode);if cinematicDraws is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,cinematicDraws) end if end if
    hudTime=view.refdef.time;if uiSession.active(ui) then hudTime=uiTime end if
    drawn=qvm2d.draw(hudCatalog,hudTime);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if
    drawn=drawProductiveConsole(consoleMedia,consoleBackgroundMedia,state,mode.width,mode.height,uiTime);if drawn is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,drawn) end if
    overlayMs=overlayMs+window.milliseconds()-overlayStartedAt
    window.present();renderMs=renderMs+window.milliseconds()-afterBatch;frames=frames+1
    audioStartedAt=window.milliseconds();audioChunks=0
    while audioChunks<3 and audioOutput.canSubmit()
      chunk=qvmPlayback.renderFast(audio);if chunk is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,chunk) end if;samples=chunk.samples
      accepted=audioOutput.submit(samples);if accepted is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,accepted) end if;if not accepted then break end if;audioChunks=audioChunks+1
    end while
    audioMs=audioMs+window.milliseconds()-audioStartedAt;elapsedFrameMs=window.milliseconds()-startedAt;totalMs=totalMs+elapsedFrameMs
    if elapsedFrameMs>maximumFrameMs then maximumFrameMs=elapsedFrameMs end if
    frameTiming.record(frameHistogram,elapsedFrameMs)
    nextTitle=fpsTitle.frame(titleState,window.milliseconds());if nextTitle is error then return abortActiveMatch(state,session,serverWorker,videoManager,consoleBackgroundMedia,consoleMedia,hudCatalog,qvmCatalog,worldCatalog,skyCatalog,fogCatalog,dlightCatalog,flareCatalog,nextTitle) end if;if nextTitle!=void then window.setTitle(nextTitle) end if
    // The uncapped original frame loop has a 1 ms minimum, not an extra
    // millisecond after every completed frame. Yield only if work was faster.
    if elapsedFrameMs<1 then time.sleep(1-elapsedFrameMs) end if
  end while
  loopElapsedMs=frameTiming.elapsed(realStart,window.milliseconds())
  print "QVM retained world selections="+str(retainedWorldCache.selections)+" fallbacks="+str(retainedWorldCache.fallbacks)
  saved=void;if session!=void then saved=desktopSession.capture(state,session) end if
  audioOutput.shutdown();qvmVideo.close(videoManager);releaseCinematics();consoleBackground.release(consoleBackgroundMedia);baseMatchDisplay.release(consoleMedia);qvm2d.release(hudCatalog);sceneBatch.release(qvmCatalog);worldBatch.releaseMaterials(worldCatalog);playableSky.release(skyCatalog);playableFog.release(fogCatalog);dynamicLights.release(dlightCatalog);flares.release(flareCatalog);releaseLightmaps(map);if session==void then window.shutdown() end if;match.shutdown(state)
  if streamFailure is error then return streamFailure end if
  if saved is error then return saved end if
  modelCount=0;triangleCount=0;for each preparedView in preparedViews modelCount=modelCount+preparedView.geometry.modelEntities;triangleCount=triangleCount+len(preparedView.geometry.triangles) end for
  worldEffects=0;if skyCatalog!=void then worldEffects=worldEffects+1 end if;if fogCatalog!=void then worldEffects=worldEffects+1 end if;if dlightCatalog!=void then worldEffects=worldEffects+1 end if;if flareCatalog!=void and flareCatalog.enabled then worldEffects=worldEffects+1 end if
  print "QVM preview: views="+str(len(state.context.renderViews))+" selected="+str(view.refdef.width)+"x"+str(view.refdef.height)+" models="+str(modelCount)+" triangles="+str(triangleCount)+" textures="+str(len(qvmCatalog.textures))+" hudQuads="+str(hudCatalog.sourceQuads)+" sounds="+str(len(soundCatalog.clips))+" frames="+str(frames)+" worldEffects="+str(worldEffects)
  if frames>0 then print "QVM frame profile: simulation="+str(simulationMs/frames)+"ms (game="+str(gameMs/frames)+" cgame="+str(cgameMs/frames)+" ui="+str(uiMs/frames)+") geometry="+str(geometryMs/frames)+"ms (expand="+str(pipelineProfile.expansion/frames)+" material="+str(pipelineProfile.material/frames)+" sceneBatch="+str(pipelineProfile.batch/frames)+") batch="+str(batchMs/frames)+"ms render="+str(renderMs/frames)+"ms audio="+str(audioMs/frames)+"ms total="+str(totalMs/frames)+"ms ticks="+str(simulationTicks) end if
  if frames>0 then print "QVM render profile: draw3d="+str(draw3dMs/frames)+"ms (world="+str(worldDrawMs/frames)+" scene="+str(sceneDrawMs/frames)+") workerWait="+str(workerWaitMs/frames)+"ms overlay="+str(overlayMs/frames)+"ms" end if
  if frames>0 then print "QVM batch profile: hud="+str(hudMs/frames)+"ms videoBindings="+str(videoBindMs/frames)+"ms soundApply="+str(soundApplyMs/frames)+"ms textureUploads="+str(textureUploadMs/frames)+"ms" end if
  if frames>0 then print "QVM world profile: select="+str(worldSelectMs/frames)+"ms rebuild="+str(worldRebuildMs/frames)+"ms effects="+str(worldEffectsMs/frames)+"ms portals="+str(portalPrepareMs/frames)+"ms rebuilds="+str(worldRebuildCount)+" portalBatchBuilds="+str(portalCache.builds)+" portalBatchHits="+str(portalCache.hits) end if
  if frames>0 and loopElapsedMs>0 then print "QVM loop profile: elapsed="+str(loopElapsedMs)+"ms fps="+str(frames*1000.0/loopElapsedMs)+" workP50="+str(framePercentile(frameHistogram,frames,50))+"ms workP95="+str(framePercentile(frameHistogram,frames,95))+"ms workP99="+str(framePercentile(frameHistogram,frames,99))+"ms workMax="+str(maximumFrameMs)+"ms" end if
  return 0
end function
/// Adapts `mq3.client.qvm_preview_app.runMatch` to QVM preview app `runDesktopMatch`, returning its result for `archive, map, mapName, qvmRoot, -1, settings, session, void`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runMatch`.
/// @param mapName Map name used to select the level and its associated assets. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param settings Argument 6 of `mq3.client.qvm_preview_app.runMatch`.
/// @param session Argument 7 of `mq3.client.qvm_preview_app.runMatch`.
function runDesktopMatch(archive,map,mapName,qvmRoot,settings,session) return runMatch(archive,map,mapName,qvmRoot,-1,settings,session,void) end function
/// Adapts `mq3.client.qvm_preview_app.runMatch` to QVM preview app `runDesktopStream`, returning its result for `archive, map, mapName, qvmRoot, -1, settings, session, source`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runMatch`.
/// @param mapName Map name used to select the level and its associated assets. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param settings Argument 6 of `mq3.client.qvm_preview_app.runMatch`.
/// @param session Argument 7 of `mq3.client.qvm_preview_app.runMatch`.
/// @param source Argument 8 of `mq3.client.qvm_preview_app.runMatch`.
function runDesktopStream(archive,map,mapName,qvmRoot,settings,session,source)
  return runMatch(archive,map,mapName,qvmRoot,-1,settings,session,source)
end function
/// Adapts `mq3.client.qvm_preview_app.runMatch` to QVM preview app `runLimitedSettingsNamed`, returning its result for `archive, map, mapName, qvmRoot, maxFrames, settings, void, void`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runMatch`.
/// @param mapName Map name used to select the level and its associated assets. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runMatch`.
/// @param maxFrames Argument 5 of `mq3.client.qvm_preview_app.runMatch`.
/// @param settings Argument 6 of `mq3.client.qvm_preview_app.runMatch`.
function runLimitedSettingsNamed(archive,map,mapName,qvmRoot,maxFrames,settings) return runMatch(archive,map,mapName,qvmRoot,maxFrames,settings,void,void) end function
/// Adapts `mq3.client.qvm_preview_app.runLimitedSettingsNamed` to QVM preview app `runLimitedSettings`, returning its result for `archive, map, "q3dm1", qvmRoot, maxFrames, settings`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param maxFrames Argument 5 of `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param settings Argument 6 of `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
function runLimitedSettings(archive,map,qvmRoot,maxFrames,settings) return runLimitedSettingsNamed(archive,map,"q3dm1",qvmRoot,maxFrames,settings) end function
/// Adapts `mq3.client.qvm_preview_app.runLimitedSettings` to QVM preview app `runLimited`, returning its result for `archive, map, qvmRoot, maxFrames, void`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettings`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runLimitedSettings`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettings`.
/// @param maxFrames Argument 4 of `mq3.client.qvm_preview_app.runLimitedSettings`.
function runLimited(archive,map,qvmRoot,maxFrames) return runLimitedSettings(archive,map,qvmRoot,maxFrames,void) end function
/// Adapts `mq3.client.qvm_preview_app.runLimitedSettings` to QVM preview app `runWithSettings`, returning its result for `archive, map, qvmRoot, -1, settings`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettings`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runLimitedSettings`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettings`.
/// @param settings Argument 5 of `mq3.client.qvm_preview_app.runLimitedSettings`.
function runWithSettings(archive,map,qvmRoot,settings) return runLimitedSettings(archive,map,qvmRoot,-1,settings) end function
/// Adapts `mq3.client.qvm_preview_app.runLimitedSettingsNamed` to QVM preview app `runWithSettingsNamed`, returning its result for `archive, map, mapName, qvmRoot, -1, settings`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param mapName Map name used to select the level and its associated assets. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
/// @param settings Argument 6 of `mq3.client.qvm_preview_app.runLimitedSettingsNamed`.
function runWithSettingsNamed(archive,map,mapName,qvmRoot,settings) return runLimitedSettingsNamed(archive,map,mapName,qvmRoot,-1,settings) end function
/// Adapts `mq3.client.qvm_preview_app.runLimited` to QVM preview app `run`, returning its result for `archive, map, qvmRoot, -1`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Forwarded to `mq3.client.qvm_preview_app.runLimited`.
/// @param map Argument 2 of `mq3.client.qvm_preview_app.runLimited`.
/// @param qvmRoot Directory containing the retail QVM bytecode files. Forwarded to `mq3.client.qvm_preview_app.runLimited`.
function run(archive,map,qvmRoot) return runLimited(archive,map,qvmRoot,-1) end function
