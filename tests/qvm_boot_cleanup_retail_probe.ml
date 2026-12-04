// SPDX-License-Identifier: GPL-2.0-or-later
// Exercise the real QVM teardown and Win32 window handoff on failed starts.
import mq3.client.desktop_session as desktop
import mq3.client.qvm_preview_app as preview
import mq3.engine.local_qvm_match as match
import mq3.engine.user_files as files
import mq3.format.bsp as bsp
import mq3.format.pk3 as pk3
import mq3.platform.playable_window as window

function newMatch(archive,map,qvms,root)
  // Empty saved bindings/userinfo are valid for a fresh desktop session.
  settings=match.UserSettings([["g_log","games.log","games.log",void,0],["g_logSync","1","0",void,0]],[],[],[])
  return match.bootWithQvmsSettingsNamedRoot(archive,map,"q3dm1",1000,qvms,settings,root)
end function

function resources(state,session)
  return preview.LoadingResources(state,session,false,void,void,void,void,void,void,void,void,void,void)
end function

function main(args)
  if len(args)!=3 then print "usage: qvm_boot_cleanup_retail_probe <pak0.pk3> <qvms> <temporary-config-root>";return 2 end if
  archive=pk3.open(args[0]);if archive is error then return archive end if
  mapBytes=pk3.read(archive,"maps/q3dm1.bsp");if mapBytes is error then return mapBytes end if
  map=bsp.load(mapBytes);if map is error then return map end if
  opened=window.open(320,240);if opened is error or not opened then return error(9011,"could not open cleanup probe window") end if

  state=newMatch(archive,map,args[1],args[2]);if state is error then window.shutdown();return state end if
  log=files.readUser(files.create(void,args[2]),"games.log")
  if log is error or log==void or len(log)==0 then match.shutdown(state);window.shutdown();return error(9012,"GAME_INIT did not append to the configured root") end if
  failed=try(preview.abortBootMatch(state,error(9012,"forced QVM bootstrap error")))
  if not (failed is error) or state.game.active then window.shutdown();return error(9012,"bootstrap failure kept game VM active") end if

  state=newMatch(archive,map,args[1],args[2]);if state is error then window.shutdown();return state end if
  failed=try(preview.abortLoadingMatch(resources(state,desktop.create(args[2])),error(9013,"forced match loading error")))
  if not (failed is error) or state.game.active or not window.glAvailable() then window.shutdown();return error(9013,"desktop loading failure lost window or kept game VM active") end if

  state=newMatch(archive,map,args[1],args[2]);if state is error then window.shutdown();return state end if
  session=desktop.create(args[2]);stopped=preview.stopLoading(void,resources(state,session),false)
  if stopped!=0 or session.action!="quit" or state.game.active or not window.glAvailable() then window.shutdown();return error(9014,"loading cancellation did not retain desktop window") end if

  state=newMatch(archive,map,args[1],args[2]);if state is error then window.shutdown();return state end if
  failed=try(preview.abortLoadingMatch(resources(state,void),error(9015,"forced direct-launch loading error")))
  if not (failed is error) or state.game.active or window.glAvailable() then window.shutdown();return error(9015,"direct-launch failure did not close window and VM") end if
  print "PASS: bootstrap and loading errors release the game VM; desktop window survives and direct launch closes"
  return 0
end function
