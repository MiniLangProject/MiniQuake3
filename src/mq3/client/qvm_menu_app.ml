// SPDX-License-Identifier: GPL-2.0-or-later
// Disconnected original ui.qvm front end.  qagame/cgame and map resources are
// intentionally deferred until the UI emits its original "map <name>" command.
package mq3.client.qvm_menu_app

import mq3.engine.local_qvm_match as match
import mq3.engine.local_qvm_ui as localQvmUi
import mq3.client.original_ui_session as uiSession
import mq3.client.qvm_preview_app as gameApp
import mq3.client.map_loading as mapLoading
import mq3.client.desktop_session as desktopSession
import mq3.client.desktop_video as desktopVideo
import mq3.client.demo_playback as demos
import mq3.client.remote_play as remote
import mq3.client.cinematic_runtime as cinematics
import mq3.format.mod_stack as mods
import mq3.format.pk3 as pk3
import mq3.format.bsp as bsp
import mq3.renderer.qvm_2d_batch as qvm2d
import mq3.renderer.shader_index as shaderIndex
import mq3.renderer.playable_materials as materials
import mq3.platform.playable_multitexture as multitexture
import mq3.audio.qvm_sound_assets as qvmSoundAssets
import mq3.audio.qvm_playback as qvmPlayback
import mq3.platform.playable_window as window
import mq3.platform.playable_ambient as audioOutput
import mq3.qcommon.command_buffer as commands
import mq3.qcommon.cvar as cvar
import mq3.client.frame_timing as frameTiming
import std.time as time
import std.string as strings

/// Nominal source-view width used when scaling QVM presentation into the preview target.
const SOURCE_WIDTH=1280
/// Nominal source-view height used when scaling QVM presentation into the preview target.
const SOURCE_HEIGHT=720
/// Texture-cache slot or starting slot reserved for the first rendering resources.
const FIRST_TEXTURE_SLOT=1
/// Capacity limit for the texture slots collection or bounded storage used by this client module.
const MAX_TEXTURE_SLOTS=300
/// Reserved video texture outside the disconnected UI's image slots.
const SYSTEM_CINEMATIC_TEXTURE_SLOT=4055

/// Creates the QVM menu app error `7688` with diagnostic text `"QVM menu: "+message`.
/// @param message Argument 2 of `error`; passed as `"QVM menu: "+message`.
function fail(message) return error(7688,"QVM menu: "+message) end function

/// Mirror CL_Frame's disconnected-client fallback: when the last UI menu is
/// popped, show the main menu and render it before presenting the next frame.
/// @param ui Original QVM UI session with the disconnected client's catcher.
/// @param now Current UI clock time in milliseconds.
function restoreDisconnectedMenu(ui,now)
  if uiSession.active(ui) then return false end if
  reopened=uiSession.openMain(ui);if reopened is error then return reopened end if
  refreshed=uiSession.frameQueued(ui,now,[]);if refreshed is error then return refreshed end if
  return true
end function

/// Capture live menu changes before an error tears down the QVM and window.
/// @param state Live menu match state.
/// @param session Desktop session that owns persisted cvars and bindings.
/// @param catalog Optional uploaded menu texture catalog.
/// @param result Error returned to the desktop dispatcher.
function abortMenu(state,session,catalog,result)
  desktopSession.capture(state,session)
  audioOutput.shutdown()
  if catalog!=void and not (catalog is error) then qvm2d.release(catalog) end if
  window.shutdown();match.shutdown(state)
  return result
end function

/// Updates `session.videoWidth`, `session.videoHeight`, `session.videoRestart` during QVM menu app `runMenu`.
/// @param archive Opened game archive supplying maps, models, textures or other assets. Record read through `archive.modArchive`.
/// @param bootstrapMap Value used by `state=match.bootUiShellSettings(archive,bootstrapMap,1000,qvmRoot,session.settings)`.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param session Mutable QVM menu app record/storage; this routine assigns `session.videoWidth`, `session.videoHeight`, `session.videoRestart`.
/// @param openLevelSelect Value used by `if openLevelSelect then match.executeClientConsole(state,"levelselect") end if`.
function runMenu(archive,bootstrapMap,qvmRoot,session,openLevelSelect)
  state=match.bootUiShellSettings(archive,bootstrapMap,1000,qvmRoot,session.settings);if state is error then return state end if
  attached=desktopSession.attach(state,session);if attached is error then match.shutdown(state);return attached end if
  catalog=void
  // Returning from a match can keep its live fullscreen GL context. Reuse it
  // when the requested mode still matches, avoiding a desktop mode reset.
  mode=desktopVideo.reuseForMatch(state.context.cvars,session.videoWidth,session.videoHeight,session.videoFallback,session.videoMode)
  if mode==void then mode=desktopVideo.open(state.context.cvars,session.videoMode) end if
  if mode is error then return abortMenu(state,session,catalog,mode) end if
  session.videoWidth=mode.width;session.videoHeight=mode.height;session.videoFallback=mode.fallback;session.videoMode=mode
  window.setTitle("MiniQuake3 | Main Menu")
  loading=window.showLoading(10,"Starting original Quake III menu");if loading is error then return abortMenu(state,session,catalog,loading) end if
  if not loading then return abortMenu(state,session,catalog,0) end if
  booted=match.bootUi(state);if booted is error then return abortMenu(state,session,catalog,booted) end if
  finishVariable=cvar.get(state.context.cvars,"r_finish","0",cvar.ARCHIVE)
  ui=localQvmUi.attachNative(state);if ui is error then return abortMenu(state,session,catalog,ui) end if
  window.inputClear()
  openedMenu=uiSession.openMain(ui);if openedMenu is error then return abortMenu(state,session,catalog,openedMenu) end if
  if openLevelSelect then match.executeClientConsole(state,"levelselect") end if
  reset=localQvmUi.resetFrameCommands(state);if reset is error then return abortMenu(state,session,catalog,reset) end if
  renderCommands=uiSession.frameQueued(ui,1000,[]);if renderCommands is error then return abortMenu(state,session,catalog,renderCommands) end if
  // Baseq3's actual menuback/menubacknologo definitions live in gfx.shader;
  // menu.shader on the retail CD is only an empty comment shell.  Index the
  // real source so the fullscreen menu uses logo512 instead of $defaultimage.
  menuScripts=void
  if archive.modArchive!=void then
    menuScripts=try(materials.buildScriptIndex(archive))
  else
    menuShader=try(pk3.read(archive,"scripts/gfx.shader"));if menuShader is error then return abortMenu(state,session,catalog,menuShader) end if
    menuIndex=try(shaderIndex.build(decode(menuShader)));if menuIndex is error then return abortMenu(state,session,catalog,menuIndex) end if
    menuScripts=[menuIndex,1]
  end if
  if menuScripts is error then return abortMenu(state,session,catalog,menuScripts) end if
  catalog=qvm2d.buildIndexed(archive,state.context.renderQueue.commands,state.context.assets,state.context.assetKinds,FIRST_TEXTURE_SLOT,MAX_TEXTURE_SLOTS,SOURCE_WIDTH,SOURCE_HEIGHT,mode.width,mode.height,state.context.shaderRemaps,menuScripts);if catalog is error then return abortMenu(state,session,catalog,catalog) end if
  uploaded=qvm2d.upload(catalog);if uploaded is error then return abortMenu(state,session,catalog,uploaded) end if
  sounds=qvmSoundAssets.load(archive,state.context.assets,state.context.assetKinds);if sounds is error then return abortMenu(state,session,catalog,sounds) end if
  audio=qvmPlayback.create(sounds,22050,qvmSoundAssets.CHUNK_FRAMES);if audio is error then return abortMenu(state,session,catalog,audio) end if
  applied=qvmPlayback.consume(audio,state.context.soundCommands);if applied is error then return abortMenu(state,session,catalog,applied) end if
  // The UI syscall array is a transient producer/consumer queue. Retaining
  // commands after the playback cursor consumed them made menu sessions grow
  // quadratically because every later append copied the full history.
  state.context.soundCommands=[];audio.commandCursor=0
  audioStarted=try(audioOutput.init(22050));if audioStarted is error then print "Warning: audio output unavailable; continuing without sound." end if
  window.setTitle("MiniQuake3 | Quake III Arena Main Menu")
  window.inputClear();state.context.console=[];uploadedTextures=len(catalog.textures);soundAssetCount=len(state.context.assets);now=1000;menuClockStart=window.milliseconds();lastSave=menuClockStart
  while not window.shouldClose() and session.action==""
    menuFrameStart=window.milliseconds();now=1000+frameTiming.elapsed(menuClockStart,menuFrameStart)
    window.poll();window.mouseDelta()
    nativeEvents=window.inputEvents(256);if nativeEvents is error then return abortMenu(state,session,catalog,nativeEvents) end if
    toggleFullscreen=window.takeVideoRestart()
    if session.videoRestart or toggleFullscreen then
      session.videoRestart=false;updatedMode=try(desktopVideo.apply(state.context.cvars,toggleFullscreen,mode))
      if not (updatedMode is error) then
        mode=updatedMode;session.videoWidth=mode.width;session.videoHeight=mode.height;session.videoFallback=mode.fallback;session.videoMode=mode
        // apply creates a fresh GL context, so the old texture names no longer
        // refer to the decoded menu images even when the mode is unchanged.
        uploaded=qvm2d.upload(catalog);if uploaded is error then return abortMenu(state,session,catalog,uploaded) end if
        window.setTitle("MiniQuake3 | Quake III Arena Main Menu")
      else return abortMenu(state,session,catalog,updatedMode) end if
    end if
    reset=localQvmUi.resetFrameCommands(state);if reset is error then return abortMenu(state,session,catalog,reset) end if
    frame=uiSession.frameQueued(ui,now,nativeEvents);if frame is error then return abortMenu(state,session,catalog,frame) end if
    commands.execute(state.context.commandState);session.transitionCommands="";state.context.console=[]
    if session.action!="" then break end if
    reopened=restoreDisconnectedMenu(ui,now);if reopened is error then return abortMenu(state,session,catalog,reopened) end if
    if frameTiming.elapsed(lastSave,menuFrameStart)>=1000 then desktopSession.save(state,session);lastSave=menuFrameStart end if
    refreshed=qvm2d.refresh(catalog,state.context.renderQueue.commands,state.context.assets,state.context.assetKinds,SOURCE_WIDTH,SOURCE_HEIGHT,mode.width,mode.height);if refreshed is error then return abortMenu(state,session,catalog,refreshed) end if
    if len(catalog.textures)>uploadedTextures then uploaded=qvm2d.uploadFrom(catalog,uploadedTextures);if uploaded is error then return abortMenu(state,session,catalog,uploaded) end if;uploadedTextures=len(catalog.textures) end if
    if len(state.context.assets)!=soundAssetCount then synced=qvmSoundAssets.sync(sounds,state.context.assets,state.context.assetKinds);if synced is error then return abortMenu(state,session,catalog,synced) end if;soundAssetCount=len(state.context.assets) end if
    applied=qvmPlayback.consume(audio,state.context.soundCommands);if applied is error then return abortMenu(state,session,catalog,applied) end if
    state.context.soundCommands=[];audio.commandCursor=0
    window.beginFrame(0,0,0);drawn=qvm2d.draw(catalog,now);if drawn is error then return abortMenu(state,session,catalog,drawn) end if
    // The disconnected ui.qvm has no 3D view; the original renderer applies
    // its optional r_finish barrier at SwapBuffers instead.
    if finishVariable.integer==1 and not window.finishGpu() then return abortMenu(state,session,catalog,fail("could not finish OpenGL menu frame")) end if
    window.present()
    if audioOutput.canSubmit() then chunk=qvmPlayback.renderFast(audio);if chunk is error then return abortMenu(state,session,catalog,chunk) end if;accepted=audioOutput.submit(chunk.samples);if accepted is error then return abortMenu(state,session,catalog,accepted) end if end if
    // Keep the disconnected UI at the original renderer's practical refresh
    // cadence instead of burning a CPU core and presenting partial frames.
    sleepMs=frameTiming.remaining(menuFrameStart,window.milliseconds(),16)
    if sleepMs>0 then time.sleep(sleepMs) end if
  end while
  desktopSession.capture(state,session)
  audioOutput.shutdown();qvm2d.release(catalog);match.shutdown(state)
  return 0
end function

// CL_PlayCinematic_f takes ownership of the disconnected screen. When the
// system RoQ ends, CL_HandleCinEnd queues the saved nextmap command.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param session Desktop session containing the requested clip and its post-playback action.
/// @param measurePixels Verify complete playback and count pixels read from the presented front buffer.
function runCinematic(archive,session,measurePixels)
  movie=cinematics.create(archive);if movie is error then return movie end if
  name=strings.toLowerAscii(session.target)
  bits=cinematics.CIN_SYSTEM
  if name=="end.roq" or name=="demoend.roq" then bits=bits|cinematics.CIN_HOLD end if
  startedAt=window.milliseconds()
  handle=cinematics.play(movie,session.target,0,0,640,480,bits,startedAt)
  if handle is error then cinematics.closeAll(movie);return handle end if
  if handle<0 then cinematics.closeAll(movie);desktopSession.finishCinematic(session);return 0 end if
  catalog=qvmSoundAssets.load(archive,[],[]);if catalog is error then cinematics.closeAll(movie);return catalog end if
  audio=qvmPlayback.create(catalog,22050,qvmSoundAssets.CHUNK_FRAMES);if audio is error then cinematics.closeAll(movie);return audio end if
  soundReady=not (audioOutput.init(22050) is error)
  window.setTitle("MiniQuake3 | "+session.target)
  window.inputClear();window.inputEvents(256);brightest=0;presentedFrames=0;failure=void
  width=session.videoWidth;height=session.videoHeight;depth=0.001
  videoA=gameApp.ScreenPoint(0,0,depth);videoB=gameApp.ScreenPoint(width,0,depth)
  videoC=gameApp.ScreenPoint(width,height,depth);videoD=gameApp.ScreenPoint(0,height,depth)
  while not window.shouldClose()
    frameAt=window.milliseconds();window.poll()
    events=window.inputEvents(256);if events is error then failure=events;break end if
    skip=false;for each event in events if event.type==window.INPUT_KEY and event.value2!=0 then skip=true;break end if end for
    if skip and (not measurePixels or (bits&cinematics.CIN_HOLD)!=0) then break end if
    status=cinematics.run(movie,handle,frameAt)
    if status==cinematics.FMV_EOF then break end if
    draw=cinematics.draw(movie,handle)
    // This frame is presented directly; retaining the QVM draw command would
    // keep every decoded RGBA frame alive until the whole film had finished.
    cinematics.discardDraws(movie)
    if draw!=void and draw.dirty then
      image=draw.frame
      if not window.uploadTextureNoMip(SYSTEM_CINEMATIC_TEXTURE_SLOT,image.pixels,image.width,image.height) then failure=fail("could not upload cinematic frame");break end if
      // Draw the decoded frame through the same backbuffer/SwapBuffers path as
      // the menu and game. A separate GDI child surface is hidden by some
      // exclusive-fullscreen OpenGL drivers even when StretchDIBits succeeds.
      window.beginFrame(0,0,0)
      raster=multitexture.setState(multitexture.BLEND_OPAQUE,false,false);if raster is error then failure=raster;break end if
      raster=multitexture.setTextureClamp(true);if raster is error then failure=raster;break end if
      window.drawTriangle(SYSTEM_CINEMATIC_TEXTURE_SLOT,videoA,[0.0,0.0],1.0,videoB,[1.0,0.0],1.0,videoC,[1.0,1.0],1.0,255,255,255)
      window.drawTriangle(SYSTEM_CINEMATIC_TEXTURE_SLOT,videoC,[1.0,1.0],1.0,videoD,[0.0,1.0],1.0,videoA,[0.0,0.0],1.0,255,255,255)
      raster=multitexture.setTextureClamp(false);if raster is error then failure=raster;break end if
      raster=multitexture.setState(multitexture.BLEND_OPAQUE,false,true);if raster is error then failure=raster;break end if
      window.present()
      if measurePixels then
        presentedFrames=presentedFrames+1
        // A single visible front-buffer sample proves presentation without
        // forcing a full GPU readback on every frame of the Retail movie.
        if brightest<=100 then lit=window.presentedNonBlack();if lit>brightest then brightest=lit end if end if
      end if
    end if
    chunks=cinematics.takeAudio(movie,handle)
    if soundReady then
      for each chunk in chunks queued=qvmPlayback.queueRaw(audio,chunk,1.0);if queued is error then failure=queued;break end if end for
      if failure is error then break end if
      submitted=0;while submitted<3 and audioOutput.canSubmit()
        rendered=qvmPlayback.renderFast(audio);if rendered is error then failure=rendered;break end if
        accepted=audioOutput.submit(rendered.samples);if accepted is error then failure=accepted;break end if;if not accepted then break end if;submitted=submitted+1
      end while
      if failure is error then break end if
    end if
    sleepMs=frameTiming.remaining(frameAt,window.milliseconds(),4);if sleepMs>0 then time.sleep(sleepMs) end if
  end while
  clip=movie.handles[handle];decodedFrames=clip.decoder.frameCount;expectedFrames=clip.movie.videoFrames
  audioOutput.shutdown();cinematics.closeAll(movie);window.releaseTexture(SYSTEM_CINEMATIC_TEXTURE_SLOT);window.endCinematic()
  if failure is error then return failure end if
  if measurePixels and (bits&cinematics.CIN_HOLD)==0 then
    if decodedFrames!=expectedFrames or presentedFrames*10<expectedFrames*9 then
      return fail("incomplete cinematic playback: decoded "+str(decodedFrames)+" / "+str(expectedFrames)+", presented "+str(presentedFrames))
    end if
  end if
  desktopSession.finishCinematic(session)
  return brightest
end function

/// Calls `mq3.engine.local_qvm_match.desktopFilePath`, `std.string.indexOf`, `mq3.format.pk3.read` and additional helpers from QVM menu app `loadMap`. The final path returns `bsp.load(mapData)`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param dataRoot Value used by `if name=="" or match.desktopFilePath(dataRoot,relative)=="" then return fail("invalid map name") end if`.
/// @param name Name used to select or register the corresponding QVM menu app resource.
function loadMap(archive,dataRoot,name)
  relative="maps/"+name+".bsp"
  if name=="" or match.desktopFilePath(dataRoot,relative)=="" then return fail("invalid map name") end if
  if strings.indexOf(name,"/",0)>=0 or strings.indexOf(name,"\\",0)>=0 then return fail("invalid map name") end if
  mapData=try(pk3.read(archive,relative));if mapData is error then return mapData end if
  return bsp.load(mapData)
end function

/// Updates `session.action` during QVM menu app `loadLocalMatch`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param session Mutable QVM menu app record/storage; this routine assigns `session.action`.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
function loadLocalMatch(archive,session,qvmRoot)
  screen=mapLoading.create(archive,session.mapName,"localhost",true);if screen is error then return screen end if
  selectedMap=try(loadMap(archive,session.dataRoot,session.mapName))
  if selectedMap is error then mapLoading.release(screen);return selectedMap end if
  result=try(gameApp.runMatchWithLoading(archive,selectedMap,session.mapName,qvmRoot,-1,session.settings,session,void,screen))
  mapLoading.release(screen);return result
end function

/// Updates `session.activeGame`, `session.dataRoot`, `session.settings`, `session.configLoaded` and additional values during QVM menu app `switchGame`.
/// @param session Mutable QVM menu app record/storage; this routine assigns `session.activeGame`, `session.dataRoot`, `session.settings`, `session.configLoaded` and additional values.
/// @param mounted Record read through `mounted.game`, `mounted.dataRoot`.
function switchGame(session,mounted)
  changed=not stringEqualsIgnoreCaseAscii(session.activeGame,mounted.game)
  session.activeGame=mounted.game;session.dataRoot=mounted.dataRoot
  if changed then
    session.settings=void;session.configLoaded=false;session.restartCommands=[]
  end if
  return void
end function

/// Calls `mq3.platform.playable_window.shouldClose`, `mq3.platform.playable_window.milliseconds`, `mq3.client.remote_play.pump` and additional helpers from QVM menu app `waitForServer`.
/// @param live Value used by `ready=try(remote.pump(live,now,64))`.
function waitForServer(live)
  while not window.shouldClose()
    now=window.milliseconds()
    ready=try(remote.pump(live,now,64));if ready is error or ready then return ready end if
    loading=try(window.showLoading(15,remote.status(live)));if loading is error or not loading then return loading end if
    events=try(window.inputEvents(256));if events is error then return events end if
    for each event in events
      if event.type==window.INPUT_KEY and event.value==27 and event.value2!=0 then return false end if
    end for
    time.sleep(10)
  end while
  return false
end function

/// Updates `session.action` during QVM menu app `renderStream`.
/// @param baseArchive Value used by `mounted=try(mods.mount(baseArchive,installRoot,game))`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param installRoot Value used by `mounted=try(mods.mount(baseArchive,installRoot,game))`.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param session Mutable QVM menu app record/storage; this routine assigns `session.action`.
/// @param source Record read through `source.demo`, `source.transport.mapName`, `source.transport`.
function renderStream(baseArchive,archive,installRoot,qvmRoot,session,source)
  while not window.shouldClose()
    name=""
    if source.demo then name=source.transport.mapName end if
    mountedArchive=archive;activeArchive=archive;activeQvmRoot=qvmRoot
    if not source.demo then
      ready=try(waitForServer(source.transport));if ready is error or not ready then return ready end if
      name=remote.mapName(source.transport)
      game=remote.gameDirectory(source.transport)
      if not stringEqualsIgnoreCaseAscii(game,session.activeGame) then
        mounted=try(mods.mount(baseArchive,installRoot,game));if mounted is error then return mounted end if
        switchGame(session,mounted);mountedArchive=mounted.archive;activeArchive=mounted.archive
      end if
      approved=remote.approvedArchive(source.transport)
      if approved!=void then activeArchive=approved;activeQvmRoot="" end if
    end if
    selectedMap=try(loadMap(activeArchive,session.dataRoot,name));if selectedMap is error then return selectedMap end if
    result=try(gameApp.runDesktopStream(activeArchive,selectedMap,name,activeQvmRoot,session.settings,session,source));if result is error then return result end if
    if session.action!="stream-reload" then return result end if
    session.action=""
    archive=mountedArchive
  end while
  return false
end function

/// Updates `session.activeGame`, `session.dataRoot`, `session.settings`, `session.configLoaded` during QVM menu app `runStream`.
/// @param baseArchive Value used by `result=try(renderStream(baseArchive,archive,installRoot,qvmRoot,session,source))`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param installRoot EXE directory used to find installed mods.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param session Mutable QVM menu app record/storage; this routine assigns `session.activeGame`, `session.dataRoot`, `session.settings`, `session.configLoaded`.
/// @param demoPlaying Value used by `if demoPlaying then`.
/// @param basePackageDirectory Directory containing the mounted retail PK3s for remote pure verification.
function runStream(baseArchive,archive,installRoot,qvmRoot,session,demoPlaying,basePackageDirectory)
  now=window.milliseconds();name=session.target;transport=void
  previousGame=session.activeGame;previousRoot=session.dataRoot;previousSettings=session.settings;previousConfig=session.configLoaded
  if demoPlaying then
    transport=try(demos.open(session.dataRoot,archive,name,now))
  else
    userinfo="";if session.settings!=void then userinfo=session.settings.userinfos[0] end if
    transport=try(remote.create(name,userinfo,now))
  end if
  if transport is error then return transport end if
  if not demoPlaying then remote.setBasePackages(transport,basePackageDirectory) end if
  source=gameApp.StreamSource(transport,transport.protocol,demoPlaying,name,"")
  result=try(renderStream(baseArchive,archive,installRoot,qvmRoot,session,source))
  if demoPlaying then demos.close(transport) else try(remote.close(transport,window.milliseconds())) end if
  if not stringEqualsIgnoreCaseAscii(previousGame,session.activeGame) then
    session.activeGame=previousGame;session.dataRoot=previousRoot;session.settings=previousSettings;session.configLoaded=previousConfig
  end if
  return result
end function

/// Calls `mq3.platform.playable_window.executableDirectory`, `mq3.client.desktop_session.create`, `mq3.client.qvm_menu_app.loadLocalMatch` and additional helpers from QVM menu app `run`. The final path returns `0`.
/// @param archive Opened game archive supplying maps, models, textures or other assets.
/// @param bootstrapMap Value used by `result=try(runMenu(activeArchive,bootstrapMap,qvmRoot,session,request=="levelselect"))`.
/// @param qvmRoot Directory containing the retail QVM bytecode files.
/// @param basePackageDirectory Directory containing the mounted retail PK3s. Defaults to baseq3 beside the executable.
function run(archive,bootstrapMap,qvmRoot,basePackageDirectory="")
  if archive==void then return fail("archive is required") end if
  installRoot=window.executableDirectory()
  if basePackageDirectory=="" then basePackageDirectory=installRoot+"/baseq3" end if
  session=desktopSession.create(installRoot+"/baseq3")
  activeArchive=archive
  request="menu"
  while request!="" and request!="quit"
    session.action=""
    result=0
    if request=="map" or request=="restart" then
      result=try(loadLocalMatch(activeArchive,session,qvmRoot))
      if result is error then
        session.notice=result.message
        print "MiniQuake3: "+session.notice
        request="menu";continue
      end if
    else if request=="cinematic" then
      result=try(runCinematic(activeArchive,session,false))
      if result is error then session.notice=result.message;desktopSession.finishCinematic(session) end if
    else if request=="connect" or request=="demo" then
      result=try(runStream(archive,activeArchive,installRoot,qvmRoot,session,request=="demo",basePackageDirectory))
      if result is error then
        session.notice=result.message
        print "MiniQuake3: "+session.notice
        window.shutdown();request="menu";continue
      end if
      if session.action=="" then session.action="menu" end if
    else if request=="mod" then
      mounted=try(mods.mount(archive,installRoot,session.requestedGame))
      if mounted is error then session.notice=mounted.message
      else switchGame(session,mounted);activeArchive=mounted.archive end if
      request="menu";continue
    else
      result=try(runMenu(activeArchive,bootstrapMap,qvmRoot,session,request=="levelselect"))
      if result is error then
        if session.activeGame=="" then window.shutdown();return result end if
        session.activeGame="";session.dataRoot=installRoot+"/baseq3";session.configLoaded=false;session.settings=void
        activeArchive=archive;session.notice=result.message
        request="menu";continue
      end if
    end if
    if window.shouldClose() then break end if
    request=session.action
  end while
  window.shutdown()
  return 0
end function
