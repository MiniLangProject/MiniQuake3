// SPDX-License-Identifier: GPL-2.0-or-later
package mq3.client.desktop_video

import mq3.platform.playable_window as window
import mq3.qcommon.cvar as cvar
import mq3.renderer.tr_init as renderer

/// Stores desktop video active mode record, including `width`, `height`, `fullscreen`, `picmip`.
struct ActiveMode
  /// Horizontal pixel resolution of the active desktop video mode.
  width
  /// Vertical pixel resolution of the active desktop video mode.
  height
  /// Whether the active native display mode uses a fullscreen window.
  fullscreen
  /// Texture mip-level reduction setting; larger values select lower-resolution texture data.
  picmip
end struct

/// Calls `mq3.qcommon.cvar.get`, `mq3.qcommon.cvar.set2`, `mq3.renderer.tr_init.getModeInfo` and additional helpers from desktop video `requestedMode`. The final path returns `window.DisplayMode(dimensions[0],dimensions[1],fullscreen)`.
/// @param registry Value used by `mode=cvar.get(registry,"r_mode","-1",cvar.ARCHIVE).integer`.
/// @param toggleFullscreen Value used by `if toggleFullscreen then`.
function requestedMode(registry,toggleFullscreen)
  mode=cvar.get(registry,"r_mode","-1",cvar.ARCHIVE).integer
  width=cvar.get(registry,"r_customwidth","1280",cvar.ARCHIVE).integer
  height=cvar.get(registry,"r_customheight","720",cvar.ARCHIVE).integer
  fullscreen=cvar.get(registry,"r_fullscreen","0",cvar.ARCHIVE).integer!=0
  if toggleFullscreen then
    fullscreen=not fullscreen
    value="0";if fullscreen then value="1" end if
    cvar.set2(registry,"r_fullscreen",value,true)
  end if
  dimensions=renderer.getModeInfo(mode,width,height,1.0)
  if dimensions==void or dimensions[0]<160 or dimensions[0]>4096 or dimensions[1]<120 or dimensions[1]>4096 then dimensions=[1280,720,1.0] end if
  return window.DisplayMode(dimensions[0],dimensions[1],fullscreen)
end function

/// Recreates the OpenGL context so driver, pixel format, and extension changes from the retail graphics menu take effect on `vid_restart`.
/// @param registry Value used by `mode=requestedMode(registry,toggleFullscreen)`.
/// @param toggleFullscreen Value used by `mode=requestedMode(registry,toggleFullscreen)`.
function apply(registry,toggleFullscreen)
  mode=requestedMode(registry,toggleFullscreen)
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
  opened=window.openConfigured(mode.width,mode.height,driverName,colorBits,depthBits,stencilBits,false,mode.fullscreen,frequency,interval)
  if opened is error then
    window.resetVideo();window.setAllowExtensions(true)
    opened=window.openConfigured(mode.width,mode.height,"opengl32.dll",24,24,8,false,false,0,0)
    if opened is error then return opened end if
    cvar.set2(registry,"r_glDriver","opengl32",true)
    cvar.set2(registry,"r_colorbits","0",true)
    cvar.set2(registry,"r_depthbits","0",true)
    cvar.set2(registry,"r_stencilbits","8",true)
    cvar.set2(registry,"r_allowExtensions","1",true)
    cvar.set2(registry,"r_fullscreen","0",true)
    frequency=0;interval=0;colorBits=0;depthBits=0;stencilBits=8
    mode=window.DisplayMode(mode.width,mode.height,false)
  end if
  if window.glDriverFallback() then cvar.set2(registry,"r_glDriver","opengl32",true) end if
  active=window.setMode(mode.width,mode.height,mode.fullscreen,frequency)
  if active is error then return active end if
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
  return ActiveMode(active.width,active.height,active.fullscreen,picmip)
end function

/// Opens the configured display; a temporary loading window is restarted without losing its decoded textures.
/// @param registry Value used by `mode=requestedMode(registry,false)`.
function open(registry)
  return apply(registry,false)
end function

/// Reuses the menu's live OpenGL window for a match when its active mode and
/// pixel format still match. An unsupported exclusive resolution may have
/// fallen back to desktop dimensions, so compare actual surface dimensions.
/// Returns void when a full video restart is needed.
/// @param activeWidth Actual surface width last applied by the menu.
/// @param activeHeight Actual surface height last applied by the menu.
function reuseForMatch(registry,activeWidth,activeHeight)
  if not window.glAvailable() then return void end if
  mode=requestedMode(registry,false)
  actual=window.glConfiguration()
  if actual[5]!=mode.fullscreen or actual[4] then return void end if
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
  return ActiveMode(active.width,active.height,active.fullscreen,picmip)
end function
