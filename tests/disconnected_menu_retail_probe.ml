// SPDX-License-Identifier: GPL-2.0-or-later
import mq3.client.desktop_session as desktop
import mq3.client.original_ui_session as uiSession
import mq3.client.qvm_menu_app as menuApp
import mq3.client.ui_vm as uiVm
import mq3.engine.local_qvm_match as match
import mq3.engine.local_qvm_ui as localQvmUi
import mq3.format.pk3 as pk3

function require(ok,message) if not ok then return error(7688,"disconnected menu: "+message) end if;return true end function
function probeKeyDown(context,key) return false end function
function probeMouseDelta(context) return [0,0] end function

function main(args)
  if len(args)!=3 then print "usage: disconnected_menu_retail_probe <baseq3> <qvms> <empty-config-directory>";return 2 end if
  archive=pk3.openStandard(args[0]);if archive is error then return archive end if
  state=match.bootUiShell(archive,void,1000,args[1]);if state is error then return state end if
  session=desktop.create(args[2]);attached=desktop.attach(state,session);if attached is error then return attached end if
  booted=match.bootUi(state);if booted is error then return booted end if
  ui=localQvmUi.attach(state,void,probeKeyDown,probeMouseDelta);if ui is error then return ui end if
  opened=uiSession.openMain(ui);if opened is error then return opened end if
  selected=match.executeClientConsole(state,"levelselect");if selected is error then return selected end if
  check=require(uiSession.active(ui),"level selection did not capture input");if check is error then return check end if
  escaped=uiVm.keyEvent(state.ui,27,true);if escaped is error then return escaped end if
  check=require(not uiSession.active(ui),"Back did not pop the level selection");if check is error then return check end if
  reset=localQvmUi.resetFrameCommands(state);if reset is error then return reset end if
  restored=menuApp.restoreDisconnectedMenu(ui,1500);if restored is error then return restored end if
  check=require(restored and uiSession.active(ui) and localQvmUi.commandCount(state)>0,"disconnected fallback did not draw the main menu");if check is error then return check end if
  idle=menuApp.restoreDisconnectedMenu(ui,1516);if idle is error then return idle end if
  check=require(not idle,"active UI was reopened again");if check is error then return check end if
  match.shutdown(state)
  print "PASS: Retail level selection Back restores the disconnected main menu"
  return 0
end function
