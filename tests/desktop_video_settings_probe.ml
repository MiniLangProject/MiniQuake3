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
  result=require(first.width==640 and first.height==480 and window.glAvailable(),"configured window did not open");if result is error then return result end if
  result=require(window.glDriverFallback() and cvar.variableString(registry,"r_glDriver")=="opengl32","missing legacy driver did not fall back to system OpenGL");if result is error then window.shutdown();return result end if
  firstConfig=window.glConfiguration()
  result=require(cvar.variableIntegerValue(registry,"r_colorbits")==firstConfig[1] and cvar.variableIntegerValue(registry,"r_depthbits")==firstConfig[2],"negotiated pixel format was not reflected in cvars");if result is error then window.shutdown();return result end if
  reused=video.reuseForMatch(registry,first.width,first.height)
  result=require(reused!=void and reused.width==640 and reused.height==480 and not reused.fullscreen,"matching match mode should keep the menu context");if result is error then window.shutdown();return result end if
  rejected=video.reuseForMatch(registry,800,first.height)
  result=require(rejected==void,"different match size requires a restart");if result is error then window.shutdown();return result end if
  mismatchBits="32";if firstConfig[1]==32 then mismatchBits="16" end if
  cvar.set2(registry,"r_colorbits",mismatchBits,true)
  rejected=video.reuseForMatch(registry,first.width,first.height)
  result=require(rejected==void,"different pixel format requires a restart");if result is error then window.shutdown();return result end if
  cvar.set2(registry,"r_colorbits","32",true)
  cvar.set2(registry,"r_depthbits","24",true)
  cvar.set2(registry,"r_stencilbits","8",true)
  cvar.set2(registry,"r_allowExtensions","0",true)
  cvar.set2(registry,"r_texturebits","16",true)
  second=video.apply(registry,false);if second is error then window.shutdown();return second end if
  secondConfig=window.glConfiguration()
  result=require(second.width==640 and second.height==480 and window.glAvailable(),"video restart did not recreate OpenGL");if result is error then window.shutdown();return result end if
  print "VIDEO first color/depth/stencil="+str(firstConfig[1])+"/"+str(firstConfig[2])+"/"+str(firstConfig[3])+" second="+str(secondConfig[1])+"/"+str(secondConfig[2])+"/"+str(secondConfig[3])
  window.shutdown()
  print "PASS: legacy GL fallback and live graphics restart"
  return 0
end function
