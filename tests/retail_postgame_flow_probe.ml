// SPDX-License-Identifier: GPL-2.0-or-later
import mq3.client.desktop_session as desktop
import mq3.client.original_ui_session as uiSession
import mq3.client.ui_vm as uiVm
import mq3.engine.local_qvm_match as match
import mq3.format.bsp as bsp
import mq3.format.pk3 as pk3
import mq3.qcommon.command_buffer as commands

function fail(message) return error(7697,"retail postgame flow: "+message) end function

function main(args)
  if len(args)!=3 then print "usage: retail_postgame_flow_probe <pak0.pk3> <qvm-dir> <config-root>";return 2 end if
  archive=pk3.open(args[0]);map=bsp.load(pk3.read(archive,"maps/q3dm2.bsp"))
  game=match.bootWithQvmsSettingsNamed(archive,map,"q3dm2",1000,args[1],void)
  if game is error then return game end if
  connected=match.connectLocal(game,0);if connected is error then return connected end if
  session=desktop.create(args[2]);attached=desktop.attach(game,session)
  started=match.bootUi(game);if started is error then return started end if
  snapshot=match.snapshotProductive(game,0);if snapshot is error then return snapshot end if
  client=match.bootCgame(game);if client is error then return client end if
  match.sendServerCommand(game.context,0,"chat \"Phobos: server chat check\"")
  drawn=match.drawCgameProductive(game,1040);if drawn is error then return drawn end if
  serverNotify=match.clientConsoleView(game,1040,16,"MiniQuake3")
  if len(game.context.clientTextInput.consoleRuntime.chatMessages)!=1 or game.context.clientTextInput.consoleRuntime.chatMessages[0].text!="Phobos: server chat check" then return fail("retail server chat did not reach the overlay") end if
  foundChat=false;for each line in serverNotify.notify.lines if line.text=="Phobos: server chat check" then foundChat=true end if end for
  if not foundChat then return fail("retail server chat did not reach console notify") end if
  match.emitPrint(game.context,"Phobos: chat check\n")
  notify=match.clientConsoleView(game,1050,16,"MiniQuake3")
  if notify.mode!="notify" or len(notify.notify.lines)==0 then return fail("active console notify is absent") end if
  handled=match.executeClientConsole(game,"postgame 2 0 0 0 0 0 0 0 0 0 10 1 1 5")
  if match.keyCatcher(game)!=uiSession.KEYCATCH_UI then return fail("postgame did not capture UI input") end if
  firstDrawCount=0;finalDrawCount=0
  for frame=0 to 3
    time=1000+frame*5000
    begun=match.beginRendererFrame(game);if begun is error then return begun end if
    refreshed=match.refreshUi(game,time);if refreshed is error then return refreshed end if
    commands.execute(game.context.commandState)
    if frame==0 then firstDrawCount=len(game.context.renderQueue.commands) end if
    if frame==3 then finalDrawCount=len(game.context.renderQueue.commands) end if
  end for
  if finalDrawCount<=firstDrawCount then return fail("NEXT controls did not appear after awards") end if
  pressed=uiVm.keyEvent(game.ui,uiSession.K_DOWNARROW,true);if pressed is error then return pressed end if
  pressed=uiVm.keyEvent(game.ui,uiSession.K_DOWNARROW,true);if pressed is error then return pressed end if
  pressed=uiVm.keyEvent(game.ui,13,true);if pressed is error then return pressed end if
  if game.context.commandState.buffer!="spmap q3dm3\n" then return fail("NEXT queued the wrong arena") end if
  commands.execute(game.context.commandState)
  if session.action!="map" or session.mapName!="q3dm3" then return fail("NEXT did not start the arena after Phobos") end if
  match.shutdown(game)
  print "PASS: Retail Phobos postgame NEXT starts q3dm3 and server chat enters the overlay"
  return 0
end function
