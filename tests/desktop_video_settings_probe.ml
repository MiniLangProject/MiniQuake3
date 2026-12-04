// SPDX-License-Identifier: GPL-2.0-or-later
import mq3.client.desktop_video as video
import mq3.platform.playable_window as window
import mq3.qcommon.cvar as cvar

function require(ok,message) if not ok then return error(7481,"desktop video: "+message) end if;return true end function

function main(args)
  registry=cvar.create()
  cvar.set2(registry,"r_mode","-1",true)
  cvar.set2(registry,"r_customwidth","640",true)
  cvar.set2(registry,"r_customheight","480",true)
  cvar.set2(registry,"r_fullscreen","0",true)
  cvar.set2(registry,"r_glDriver","3dfxvgl",true)
  cvar.set2(registry,"r_colorbits","16",true)
  cvar.set2(registry,"r_depthbits","16",true)
  cvar.set2(registry,"r_stencilbits","0",true)
  first=video.open(registry);if first is error then return first end if
  result=require(first.width==640 and first.height==480 and first.requestedWidth==640 and first.requestedHeight==480 and window.glAvailable() and not first.fallback,"configured window did not preserve requested and active dimensions");if result is error then return result end if
  result=require(window.glDriverFallback() and cvar.variableString(registry,"r_glDriver")=="opengl32","missing legacy driver did not fall back to system OpenGL");if result is error then window.shutdown();return result end if
  firstConfig=window.glConfiguration()
  result=require(cvar.variableIntegerValue(registry,"r_colorbits")==firstConfig[1] and cvar.variableIntegerValue(registry,"r_depthbits")==firstConfig[2],"negotiated pixel format was not reflected in cvars");if result is error then window.shutdown();return result end if
  reused=video.reuseForMatch(registry,first.width,first.height,false)
  result=require(reused!=void and reused.width==640 and reused.height==480 and not reused.fullscreen,"matching match mode should keep the menu context");if result is error then window.shutdown();return result end if
  // The same cvar/GL state can be a new user request or a known fallback.
  // Only the latter may reuse the window instead of attempting fullscreen.
  cvar.set2(registry,"r_fullscreen","1",true)
  newRequest=video.reuseForMatch(registry,first.width,first.height,false)
  activeConfig=window.glConfiguration()
  result=require(newRequest==void and not activeConfig[5] and cvar.variableIntegerValue(registry,"r_fullscreen")==1,"new fullscreen request must trigger a video restart");if result is error then window.shutdown();return result end if
  fallbackReused=video.reuseForMatch(registry,first.width,first.height,true)
  result=require(fallbackReused!=void and not fallbackReused.fullscreen and fallbackReused.fallback and cvar.variableIntegerValue(registry,"r_fullscreen")==1,"known windowed fallback preserves fullscreen preference and live context");if result is error then window.shutdown();return result end if
  retry=video.requestedMode(registry,true)
  result=require(retry.fullscreen and cvar.variableIntegerValue(registry,"r_fullscreen")==1,"Alt+Enter retries fullscreen from an active windowed fallback");if result is error then window.shutdown();return result end if
  cvar.set2(registry,"r_fullscreen","0",true)
  recovered=video.reuseForMatch(registry,first.width,first.height,true)
  result=require(recovered!=void and not recovered.fallback,"matching windowed preference clears the fallback marker");if result is error then window.shutdown();return result end if
  rejected=video.reuseForMatch(registry,800,first.height,false)
  result=require(rejected==void,"different match size requires a restart");if result is error then window.shutdown();return result end if
  mismatchBits="32";if firstConfig[1]==32 then mismatchBits="16" end if
  cvar.set2(registry,"r_colorbits",mismatchBits,true)
  rejected=video.reuseForMatch(registry,first.width,first.height,false)
  result=require(rejected==void,"different pixel format requires a restart");if result is error then window.shutdown();return result end if
  cvar.set2(registry,"r_colorbits","32",true)
  cvar.set2(registry,"r_depthbits","24",true)
  cvar.set2(registry,"r_stencilbits","8",true)
  cvar.set2(registry,"r_allowExtensions","0",true)
  cvar.set2(registry,"r_texturebits","16",true)
  second=video.apply(registry,false);if second is error then window.shutdown();return second end if
  secondConfig=window.glConfiguration()
  result=require(second.width==640 and second.height==480 and window.glAvailable(),"video restart did not recreate OpenGL");if result is error then window.shutdown();return result end if
  // Both fault cases destroy the old native GL context before recovering it.
  // A rejected fullscreen wish must be rolled back to the active window.
  cvar.set2(registry,"r_fullscreen","1",true)
  recoveredOpen=video.applyWithFault(registry,false,second,1)
  result=require(not (recoveredOpen is error) and recoveredOpen.recovered and recoveredOpen.width==second.width and recoveredOpen.height==second.height and not recoveredOpen.fullscreen and window.glAvailable(),"failed primary and fallback opens did not restore the previous GL window");if result is error then window.shutdown();return result end if
  result=require(cvar.variableIntegerValue(registry,"r_fullscreen")==0 and cvar.variableIntegerValue(registry,"r_customwidth")==recoveredOpen.width and cvar.variableIntegerValue(registry,"r_customheight")==recoveredOpen.height,"failed fullscreen request remained archived after recovery");if result is error then window.shutdown();return result end if
  window.beginFrame(0,0,0);window.present()
  recoveredMode=video.applyWithFault(registry,false,recoveredOpen,2)
  result=require(not (recoveredMode is error) and recoveredMode.recovered and recoveredMode.width==recoveredOpen.width and recoveredMode.height==recoveredOpen.height and window.glAvailable(),"failed setMode did not restore a presentable GL window");if result is error then window.shutdown();return result end if
  recoveredConfig=window.glConfiguration()
  result=require(cvar.variableIntegerValue(registry,"r_colorbits")==recoveredConfig[1] and cvar.variableIntegerValue(registry,"r_depthbits")==recoveredConfig[2] and cvar.variableIntegerValue(registry,"r_stencilbits")==recoveredConfig[3],"recovered pixel format disagrees with graphics cvars");if result is error then window.shutdown();return result end if
  window.beginFrame(0,0,0);window.present()
  // Model a 5K desktop fallback without changing the test machine's display.
  // The actual surface may exceed the native setMode request limit of 4096.
  wide=video.ActiveMode(5120,2880,recoveredMode.requestedWidth,recoveredMode.requestedHeight,recoveredMode.fullscreen,recoveredMode.picmip,recoveredMode.fallback,false)
  recoveredWide=video.applyWithFault(registry,false,wide,1)
  result=require(not (recoveredWide is error) and recoveredWide.recovered and recoveredWide.requestedWidth==640 and recoveredWide.requestedHeight==480 and cvar.variableIntegerValue(registry,"r_customwidth")==640 and cvar.variableIntegerValue(registry,"r_customheight")==480 and window.glAvailable(),"wide desktop fallback used its invalid surface dimensions for restore");if result is error then window.shutdown();return result end if
  window.beginFrame(0,0,0);window.present()
  print "VIDEO first color/depth/stencil="+str(firstConfig[1])+"/"+str(firstConfig[2])+"/"+str(firstConfig[3])+" second="+str(secondConfig[1])+"/"+str(secondConfig[2])+"/"+str(secondConfig[3])
  window.shutdown()
  print "PASS: legacy GL fallback and live graphics restart"
  return 0
end function
