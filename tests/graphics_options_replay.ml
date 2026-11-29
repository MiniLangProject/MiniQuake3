// SPDX-License-Identifier: GPL-2.0-or-later
import mq3.client.qvm_preview_app as app
import mq3.client.desktop_session as desktop
import mq3.engine.local_qvm_match as match
import mq3.format.pk3 as pk3
import mq3.format.bsp as bsp
import mq3.platform.playable_window as window

function main(args)
  if len(args)!=2 and len(args)!=3 then print "usage: graphics_options_replay <pak0.pk3> <qvm-dir> [restart]";return 2 end if
  archive=pk3.open(args[0]);if archive is error then return archive end if
  map=bsp.load(pk3.read(archive,"maps/q3dm1.bsp"));if map is error then return map end if
  pending=[]
  if len(args)==3 and args[2]=="restart" then pending=["wait 30","set r_vertexLight 0","set r_subdivisions 4","vid_restart"] end if
  settings=match.UserSettings([
    ["r_mode","-1","-1",void,0],["r_customwidth","640","640",void,0],["r_customheight","480","480",void,0],
    ["r_fullscreen","0","0",void,0],["r_glDriver","3dfxvgl","opengl32",void,0],
    ["r_allowExtensions","0","1",void,0],["r_colorbits","16","0",void,0],
    ["r_depthbits","16","0",void,0],["r_stencilbits","0","8",void,0],
    ["r_vertexLight","1","0",void,0],["r_subdivisions","20","4",void,0],
    ["r_texturebits","16","0",void,0],["r_picmip","2","1",void,0],
    ["r_textureMode","GL_LINEAR_MIPMAP_LINEAR","GL_LINEAR_MIPMAP_NEAREST",void,0]
  ],array(256,void),array(match.MAX_CLIENTS,"\\name\\Sarge\\rate\\25000"),pending)
  if len(args)==3 and args[2]=="restart" then
    session=desktop.create("build/reference/graphics_options_restart/baseq3")
    result=app.runMatch(archive,map,"q3dm1",args[1],120,settings,session,void)
    if not (result is error) and (session.videoWidth!=640 or session.videoHeight!=480) then result=error(7481,"graphics restart lost the configured display size") end if
    window.shutdown()
    return result
  end if
  return app.runLimitedSettingsNamed(archive,map,"q3dm1",args[1],120,settings)
end function
