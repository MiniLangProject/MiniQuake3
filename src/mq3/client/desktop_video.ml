// SPDX-License-Identifier: GPL-2.0-or-later
package mq3.client.desktop_video

import mq3.platform.playable_window as window
import mq3.qcommon.cvar as cvar
import mq3.renderer.tr_init as renderer

/// Stores the active desktop video mode and whether fullscreen failed over to a window.
struct ActiveMode
  /// Horizontal pixel resolution of the active desktop video mode.
  width
  /// Vertical pixel resolution of the active desktop video mode.
  height
  /// Width of the accepted mode request; a fullscreen desktop fallback may be wider.
  requestedWidth
  /// Height of the accepted mode request; a fullscreen desktop fallback may be taller.
  requestedHeight
  /// Whether the active native display mode uses a fullscreen window.
  fullscreen
  /// Texture mip-level reduction setting; larger values select lower-resolution texture data.
  picmip
  /// True only when a requested fullscreen open failed and the windowed retry succeeded.
  fallback
  /// True when a failed restart restored a usable previous display context.
  recovered
  /// Cvars and native settings applied by the last successful open or reuse.
  preferences
end struct

/// Saved graphics preferences and the effective native settings for a live GL context.
struct VideoPreferences
  /// Archived graphics values before a later video restart changes them.
  cvars
  /// OpenGL DLL used for the live context.
  driverName
  /// Whether optional OpenGL extensions were enabled for the live context.
  allowExtensions
  /// Refresh-rate request used for the live display mode.
  frequency
  /// Swap interval requested for the live GL context.
  swapInterval
  /// Texture filter applied to the live GL context.
  textureMode
  /// Texture bit depth applied to the live GL context.
  textureBits
  /// Anisotropic filter level applied to the live GL context.
  anisotropy
end struct

/// Snapshot the last applied graphics values separately from later menu cvar writes.
/// Reuse keeps pixel-format, driver and extension preferences from its existing
/// context because it does not recreate those parts of the GL context.
function capturePreferences(registry,driverName,allowExtensions,frequency,swapInterval,textureMode,textureBits,anisotropy,previous=void)
  names=["r_mode","r_customwidth","r_customheight","r_fullscreen","r_glDriver","r_colorbits","r_depthbits","r_stencilbits","r_allowExtensions","r_displayRefresh","r_swapInterval","r_picmip","r_textureMode","r_texturebits","r_anisotropy"]
  saved=[]
  for each name in names
    value=cvar.variableString(registry,name)
    if previous!=void and (name=="r_glDriver" or name=="r_colorbits" or name=="r_depthbits" or name=="r_stencilbits" or name=="r_allowExtensions") then
      for each pair in previous.cvars if pair[0]==name then value=pair[1] end if end for
    end if
    saved=saved+[[name,value]]
  end for
  return VideoPreferences(saved,driverName,allowExtensions,frequency,swapInterval,textureMode,textureBits,anisotropy)
end function

/// Calls `mq3.qcommon.cvar.get`, `mq3.qcommon.cvar.set2`, `mq3.renderer.tr_init.getModeInfo` and additional helpers from desktop video `requestedMode`. The final path returns `window.DisplayMode(dimensions[0],dimensions[1],fullscreen)`.
/// @param registry Value used by `mode=cvar.get(registry,"r_mode","-1",cvar.ARCHIVE).integer`.
/// @param toggleFullscreen Value used by `if toggleFullscreen then`.
function requestedMode(registry,toggleFullscreen)
  mode=cvar.get(registry,"r_mode","-1",cvar.ARCHIVE).integer
  width=cvar.get(registry,"r_customwidth","1280",cvar.ARCHIVE).integer
  height=cvar.get(registry,"r_customheight","720",cvar.ARCHIVE).integer
  fullscreen=cvar.get(registry,"r_fullscreen","0",cvar.ARCHIVE).integer!=0
  if toggleFullscreen then
    // Alt+Enter toggles the active window. After a failed fullscreen restart,
    // the saved preference can still be on while the fallback is windowed.
    activeFullscreen=fullscreen
    if window.glAvailable() then active=window.glConfiguration();activeFullscreen=active[5] end if
    fullscreen=not activeFullscreen
    value="0";if fullscreen then value="1" end if
    cvar.set2(registry,"r_fullscreen",value,true)
  end if
  dimensions=renderer.getModeInfo(mode,width,height,1.0)
  if dimensions==void or dimensions[0]<160 or dimensions[0]>4096 or dimensions[1]<120 or dimensions[1]>4096 then dimensions=[1280,720,1.0] end if
  return window.DisplayMode(dimensions[0],dimensions[1],fullscreen)
end function

/// Reopen the previous active display after a failed video restart. First try
/// its accepted dimensions, fullscreen state, pixel format and applied driver,
/// extension, refresh and swap settings. Only a failed restore tries the safe
/// system-GL window. The actual surface can exceed the 4096-pixel request
/// limit after an exclusive fullscreen desktop fallback. A successful restore
/// is reported as an active mode so callers reupload GL textures.
function restorePrevious(registry,previousMode,previousConfig,cause,fault=0)
  if previousMode==void or previousConfig==void or previousMode.preferences==void then return cause end if
  previous=previousMode.preferences
  for attempt=0 to 1
    window.resetVideo()
    fullscreen=previousMode.fullscreen;colorBits=previousConfig[1];depthBits=previousConfig[2];stencilBits=previousConfig[3]
    driverName=previous.driverName;allowExtensions=previous.allowExtensions;frequency=previous.frequency;interval=previous.swapInterval
    if attempt==1 then fullscreen=false;colorBits=24;depthBits=24;stencilBits=8;driverName="opengl32.dll";allowExtensions=true;frequency=0;interval=0 end if
    window.setAllowExtensions(allowExtensions)
    opened=error(7481,"injected previous video restore failure")
    if attempt!=0 or fault!=3 then opened=window.openConfigured(previousMode.requestedWidth,previousMode.requestedHeight,driverName,colorBits,depthBits,stencilBits,false,fullscreen,frequency,interval) end if
    if not (opened is error) then
      active=window.setMode(previousMode.requestedWidth,previousMode.requestedHeight,fullscreen,frequency)
      if not (active is error) then
        actual=window.glConfiguration()
        // Undo the rejected request only after a working context exists.
        for each pair in previous.cvars cvar.set2(registry,pair[0],pair[1],true) end for
        if attempt==1 then
          cvar.set2(registry,"r_mode","-1",true)
          cvar.set2(registry,"r_customwidth",str(previousMode.requestedWidth),true);cvar.set2(registry,"r_customheight",str(previousMode.requestedHeight),true)
          cvar.set2(registry,"r_fullscreen","0",true);cvar.set2(registry,"r_glDriver","opengl32",true)
          cvar.set2(registry,"r_colorbits",str(actual[1]),true);cvar.set2(registry,"r_depthbits",str(actual[2]),true)
          cvar.set2(registry,"r_stencilbits",str(actual[3]),true);cvar.set2(registry,"r_allowExtensions","1",true)
          cvar.set2(registry,"r_displayRefresh","0",true);cvar.set2(registry,"r_swapInterval","0",true)
        else
          if window.glDriverFallback() then driverName="opengl32.dll";cvar.set2(registry,"r_glDriver","opengl32",true) end if
          if actual[1]!=previousConfig[1] then cvar.set2(registry,"r_colorbits",str(actual[1]),true) end if
          if actual[2]!=previousConfig[2] then cvar.set2(registry,"r_depthbits",str(actual[2]),true) end if
          if actual[3]!=previousConfig[3] then cvar.set2(registry,"r_stencilbits",str(actual[3]),true) end if
          if active.fullscreen!=previousMode.fullscreen and not previousMode.fallback then value="0";if active.fullscreen then value="1" end if;cvar.set2(registry,"r_fullscreen",value,true) end if
        end if
        window.glSetSwapInterval(interval)
        window.setTextureSettings(previousMode.picmip,previous.textureMode)
        window.setTextureBits(previous.textureBits)
        window.setAnisotropy(previous.anisotropy)
        restored=capturePreferences(registry,driverName,allowExtensions,frequency,interval,previous.textureMode,previous.textureBits,previous.anisotropy)
        print "MiniQuake3: video restart failed; previous display restored: "+cause.message
        return ActiveMode(active.width,active.height,previousMode.requestedWidth,previousMode.requestedHeight,active.fullscreen,previousMode.picmip,attempt==0 and previousMode.fallback,true,restored)
      end if
    end if
  end for
  window.resetVideo()
  return error(7480,"video restart failed and previous display could not be restored: "+cause.message)
end function

/// Recreates the OpenGL context so driver, pixel format, and extension changes from the retail graphics menu take effect on `vid_restart`.
/// @param registry Graphics cvars; a failed restart restores the prior applied values when its context can be reopened.
/// @param toggleFullscreen Whether Alt+Enter should toggle the currently active display.
/// @param previousMode Last successfully applied active mode, or void for initial startup.
/// @param fault Test-only fault: 1 rejects both new opens, 2 rejects the new setMode, 3 rejects new opens and the first restore.
function applyWithFault(registry,toggleFullscreen,previousMode,fault)
  previousConfig=void;if previousMode!=void and window.glAvailable() then previousConfig=window.glConfiguration() end if
  mode=requestedMode(registry,toggleFullscreen)
  fallback=false
  frequency=cvar.get(registry,"r_displayRefresh","0",cvar.ARCHIVE).integer
  if frequency<0 then frequency=0 end if;if frequency>65535 then frequency=0 end if
  interval=cvar.get(registry,"r_swapInterval","0",cvar.ARCHIVE).integer
  driver=cvar.get(registry,"r_glDriver","opengl32",cvar.ARCHIVE).string
  driverName="opengl32.dll";if driver=="3dfxvgl" or driver=="3dfxvgl.dll" then driverName="3dfxvgl.dll" end if
  colorBits=cvar.get(registry,"r_colorbits","0",cvar.ARCHIVE).integer
  depthBits=cvar.get(registry,"r_depthbits","0",cvar.ARCHIVE).integer
  stencilBits=cvar.get(registry,"r_stencilbits","8",cvar.ARCHIVE).integer
  if colorBits!=16 and colorBits!=24 and colorBits!=32 then colorBits=0 end if
  if depthBits!=16 and depthBits!=24 and depthBits!=32 then depthBits=0 end if
  if stencilBits!=0 and stencilBits!=8 then stencilBits=8 end if
  if colorBits==0 and stencilBits==0 then stencilBits=8 end if
  allowExtensions=cvar.get(registry,"r_allowExtensions","1",cvar.ARCHIVE).integer!=0
  window.resetVideo()
  window.setAllowExtensions(allowExtensions)
  opened=error(7481,"injected video open failure")
  if fault!=1 and fault!=3 then opened=window.openConfigured(mode.width,mode.height,driverName,colorBits,depthBits,stencilBits,false,mode.fullscreen,frequency,interval) end if
  if opened is error then
    window.resetVideo();window.setAllowExtensions(true)
    if fault!=1 and fault!=3 then opened=window.openConfigured(mode.width,mode.height,"opengl32.dll",24,24,8,false,false,0,0) end if
    if opened is error then return restorePrevious(registry,previousMode,previousConfig,opened,fault) end if
    cvar.set2(registry,"r_glDriver","opengl32",true)
    cvar.set2(registry,"r_colorbits","0",true)
    cvar.set2(registry,"r_depthbits","0",true)
    cvar.set2(registry,"r_stencilbits","8",true)
    cvar.set2(registry,"r_allowExtensions","1",true)
    // r_fullscreen remains the requested mode. The fallback is windowed only
    // for this context; an explicit vid_restart can retry fullscreen later.
    frequency=0;interval=0;colorBits=0;depthBits=0;stencilBits=8
    driverName="opengl32.dll";allowExtensions=true
    fallback=mode.fullscreen
    mode=window.DisplayMode(mode.width,mode.height,false)
  end if
  if window.glDriverFallback() then driverName="opengl32.dll";cvar.set2(registry,"r_glDriver","opengl32",true) end if
  active=error(7480,"injected video setMode failure")
  if fault!=2 then active=window.setMode(mode.width,mode.height,mode.fullscreen,frequency) end if
  if active is error then return restorePrevious(registry,previousMode,previousConfig,active,fault) end if
  actual=window.glConfiguration()
  if colorBits!=0 and actual[1]!=colorBits then cvar.set2(registry,"r_colorbits",str(actual[1]),true) end if
  if depthBits!=0 and actual[2]!=depthBits then cvar.set2(registry,"r_depthbits",str(actual[2]),true) end if
  if actual[3]!=stencilBits then cvar.set2(registry,"r_stencilbits",str(actual[3]),true) end if
  window.glSetSwapInterval(interval)
  picmip=cvar.get(registry,"r_picmip","1",cvar.ARCHIVE).integer
  if picmip<0 then picmip=0 end if;if picmip>16 then picmip=16 end if
  textureMode=cvar.get(registry,"r_textureMode","GL_LINEAR_MIPMAP_NEAREST",cvar.ARCHIVE).string
  window.setTextureSettings(picmip,textureMode)
  textureBits=cvar.get(registry,"r_texturebits","0",cvar.ARCHIVE).integer
  if textureBits!=16 and textureBits!=32 then textureBits=0 end if
  window.setTextureBits(textureBits)
  anisotropy=cvar.get(registry,"r_anisotropy","4",cvar.ARCHIVE).integer
  if anisotropy<1 then anisotropy=1 end if;if anisotropy>16 then anisotropy=16 end if
  window.setAnisotropy(anisotropy)
  preferences=capturePreferences(registry,driverName,allowExtensions,frequency,interval,textureMode,textureBits,anisotropy)
  return ActiveMode(active.width,active.height,mode.width,mode.height,active.fullscreen,picmip,fallback,false,preferences)
end function

/// Apply video settings, restoring a live previous mode if the restart fails.
function apply(registry,toggleFullscreen,previousMode=void)
  return applyWithFault(registry,toggleFullscreen,previousMode,0)
end function

/// Opens the configured display; a temporary loading window is restarted without losing its decoded textures.
/// @param registry Value used by `mode=requestedMode(registry,false)`.
function open(registry,previousMode=void)
  return apply(registry,false,previousMode)
end function

/// Reuses the live OpenGL window when its active mode and pixel format match.
/// A windowed context may satisfy a fullscreen request only when the caller
/// records that this context came from a successful windowed fallback.
/// An unsupported exclusive resolution may have fallen back to desktop
/// dimensions, so compare actual surface dimensions.
/// Returns void when a full video restart is needed.
/// @param activeWidth Actual surface width last applied by the menu.
/// @param activeHeight Actual surface height last applied by the menu.
/// @param knownFallback Whether the current window was opened as a fullscreen fallback.
/// @param previousMode Last successfully applied mode, used to retain context-only preferences.
function reuseForMatch(registry,activeWidth,activeHeight,knownFallback,previousMode=void)
  if not window.glAvailable() then return void end if
  mode=requestedMode(registry,false)
  actual=window.glConfiguration()
  // Reuse a windowed fallback even when the saved fullscreen wish is still
  // on. ActiveMode reports the real mode; the graphics UI shows the requested
  // cvar until the user retries vid_restart or changes the setting.
  windowedFallback=knownFallback and mode.fullscreen and not actual[5]
  if (actual[5]!=mode.fullscreen and not windowedFallback) or actual[4] then return void end if
  if windowedFallback then mode=window.DisplayMode(mode.width,mode.height,false) end if
  colorBits=cvar.get(registry,"r_colorbits","0",cvar.ARCHIVE).integer
  depthBits=cvar.get(registry,"r_depthbits","0",cvar.ARCHIVE).integer
  stencilBits=cvar.get(registry,"r_stencilbits","8",cvar.ARCHIVE).integer
  if colorBits!=16 and colorBits!=24 and colorBits!=32 then colorBits=0 end if
  if depthBits!=16 and depthBits!=24 and depthBits!=32 then depthBits=0 end if
  if stencilBits!=0 and stencilBits!=8 then stencilBits=8 end if
  if colorBits==0 and stencilBits==0 then stencilBits=8 end if
  if colorBits!=0 and colorBits!=actual[1] then return void end if
  if depthBits!=0 and depthBits!=actual[2] then return void end if
  if stencilBits!=actual[3] then return void end if
  frequency=cvar.get(registry,"r_displayRefresh","0",cvar.ARCHIVE).integer
  if frequency<0 then frequency=0 end if;if frequency>65535 then frequency=0 end if
  if windowedFallback then frequency=0 end if
  active=window.setMode(mode.width,mode.height,mode.fullscreen,frequency)
  if active is error then return void end if
  if active.width!=activeWidth or active.height!=activeHeight then return void end if
  interval=cvar.get(registry,"r_swapInterval","0",cvar.ARCHIVE).integer
  window.glSetSwapInterval(interval)
  picmip=cvar.get(registry,"r_picmip","1",cvar.ARCHIVE).integer
  if picmip<0 then picmip=0 end if;if picmip>16 then picmip=16 end if
  textureMode=cvar.get(registry,"r_textureMode","GL_LINEAR_MIPMAP_NEAREST",cvar.ARCHIVE).string
  window.setTextureSettings(picmip,textureMode)
  textureBits=cvar.get(registry,"r_texturebits","0",cvar.ARCHIVE).integer
  if textureBits!=16 and textureBits!=32 then textureBits=0 end if
  window.setTextureBits(textureBits)
  anisotropy=cvar.get(registry,"r_anisotropy","4",cvar.ARCHIVE).integer
  if anisotropy<1 then anisotropy=1 end if;if anisotropy>16 then anisotropy=16 end if
  window.setAnisotropy(anisotropy)
  previousPreferences=void;if previousMode!=void then previousPreferences=previousMode.preferences end if
  driverName="opengl32.dll";if cvar.variableString(registry,"r_glDriver")=="3dfxvgl" or cvar.variableString(registry,"r_glDriver")=="3dfxvgl.dll" then driverName="3dfxvgl.dll" end if
  allowExtensions=cvar.get(registry,"r_allowExtensions","1",cvar.ARCHIVE).integer!=0
  if previousPreferences!=void then driverName=previousPreferences.driverName;allowExtensions=previousPreferences.allowExtensions end if
  preferences=capturePreferences(registry,driverName,allowExtensions,frequency,interval,textureMode,textureBits,anisotropy,previousPreferences)
  return ActiveMode(active.width,active.height,mode.width,mode.height,active.fullscreen,picmip,windowedFallback,false,preferences)
end function
