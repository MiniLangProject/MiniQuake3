// SPDX-License-Identifier: GPL-2.0-or-later
import std.fs as fs
import mq3.client.desktop_session as desktop
import mq3.client.original_ui_session as session
import mq3.client.cinematic_runtime as cinematics
import mq3.client.ui_vm as uiVm
import mq3.engine.local_qvm_match as match
import mq3.format.bsp as bsp
import mq3.format.pk3 as pk3
import mq3.qcommon.command_buffer as commands
import mq3.qcommon.cvar as cvar

function fail(message) return error(7688,"desktop session probe: "+message) end function

function failConfigWrite(host,name,contents) return false end function
function captureConfigDiagnostic(host,text) host.context.prints=host.context.prints+[text] end function

function main(args)
  if len(args)!=3 then print "usage: desktop_session_retail_probe <baseq3> <qvms> <empty-config-directory>";return 2 end if
  archive=pk3.openStandard(args[0]);qvms=args[1];dataRoot=args[2]
  original=desktop.create(dataRoot)
  original.transitionCommands="echo retained-transition\n"
  menu=match.bootUiShell(archive,void,1000,qvms)
  attached=desktop.attach(menu,original)
  if original.transitionCommands!="echo retained-transition\n" then return fail("menu attach consumed transition before execution") end if
  started=match.bootUi(menu)
  if started is error then return started end if
  uiVm.setActiveMenu(menu.ui,session.UIMENU_MAIN)
  match.executeClientConsole(menu,"bind F12 \"say ready; +scores\"")
  match.executeClientConsole(menu,"seta sensitivity 6.25")
  match.executeClientConsole(menu,"seta r_fullscreen 1")
  match.executeClientConsole(menu,"set volume_preset \"seta s_volume 0.25\"")
  match.consoleCommand(menu.context,commands.EXEC_APPEND,"vstr volume_preset; spmap q3dm0\n")
  commands.execute(menu.context.commandState)
  original.transitionCommands=""
  if original.action!="map" or original.mapName!="q3dm0" or not original.singlePlayer then return fail("single-player map request") end if
  if cvar.variableValue(menu.context.cvars,"s_volume")!=0.25 then return fail("vstr command service") end if
  desktop.capture(menu,original);match.shutdown(menu)
  if not fs.isFile(fs.joinPath(dataRoot,"q3config.cfg")) then return fail("startup settings were not persisted") end if

  original.action=""
  map=bsp.load(pk3.read(archive,"maps/q3dm0.bsp"))
  game=match.bootWithQvmsSettingsNamed(archive,map,"q3dm0",1000,qvms,original.settings)
  connected=match.connectLocal(game,0)
  attached=desktop.attach(game,original)
  game.context.soundCommands=[]
  match.executeClientConsole(game,"play sound/player/announce/sarge.wav")
  if len(game.context.soundCommands)!=1 or game.context.soundCommands[0].kind!="local" then return fail("play did not produce a local bot announcement") end if
  handle=game.context.soundCommands[0].handle
  if handle<=0 or game.context.assets[handle-1]!="sound/player/announce/sarge.wav" then return fail("bot announcement sound was not registered") end if
  pending=game.context.pendingClientCommands.len()
  match.executeClientConsole(game,"cmd say ready")
  if game.context.pendingClientCommands.len()!=pending+1 or game.context.pendingClientCommands.toArray()[pending]!="say ready" then return fail("cmd did not forward only its arguments") end if
  game.context.pendingClientCommands.clear()
  // A rendering failure may abort the match before capture. The disconnected
  // host must still have the last complete settings snapshot for recovery.
  if original.settings==void then return fail("match attach discarded the recoverable settings snapshot") end if
  recoveredMenu=match.bootUiShellSettings(archive,void,1000,qvms,original.settings)
  if recoveredMenu is error then return recoveredMenu end if
  if cvar.variableIntegerValue(recoveredMenu.context.cvars,"r_fullscreen")!=1 then return fail("video mode was lost during failed match recovery") end if
  match.shutdown(recoveredMenu)
  started=match.bootUi(game)
  if started is error then return started end if
  game.context.configstrings[0]="\\mapname\\q3dm0"
  match.executeClientConsole(game,"postgame 1 0 0 0 0 0 0 0 0 0 10")
  score=cvar.variableString(game.context.cvars,"g_spScores2")
  if score=="" then return fail("original ui.qvm did not store an arena placement") end if

  match.consoleCommand(game.context,commands.EXEC_APPEND,"map_restart 0\n")
  commands.execute(game.context.commandState)
  if original.action!="restart" then return fail("map_restart did not reach the desktop host") end if
  original.action="";match.consoleCommand(game.context,commands.EXEC_APPEND,"disconnect; levelselect\n")
  commands.execute(game.context.commandState)
  if original.action!="levelselect" then return fail("post-game disconnect did not carry the level selection") end if
  original.action="";cvar.set(game.context.cvars,"nextmap","levelselect")
  match.consoleCommand(game.context,commands.EXEC_APPEND,"disconnect; cinematic tier1.RoQ\n")
  commands.execute(game.context.commandState)
  if original.action!="cinematic" or original.target!="tier1.RoQ" or original.cinematicNext!="levelselect" then return fail("tier video command lost the pending level selection") end if
  movie=cinematics.create(archive);clip=cinematics.play(movie,original.target,0,0,640,480,cinematics.CIN_SYSTEM,1000)
  if clip is error or clip<0 then return fail("Retail tier1.RoQ did not load") end if
  if cinematics.run(movie,clip,1000)!=cinematics.FMV_PLAY or cinematics.draw(movie,clip)==void then return fail("Retail tier video produced no frame") end if
  if cinematics.run(movie,clip,14000)!=cinematics.FMV_EOF then return fail("Retail tier video did not finish") end if
  cinematics.closeAll(movie)
  desktop.capture(game,original)
  if desktop.finishCinematic(original)!="levelselect" then return fail("finished tier video did not open the level selection") end if
  postMovie=match.bootUiShellSettings(archive,void,1000,qvms,original.settings)
  if postMovie is error then return postMovie end if
  if cvar.variableString(postMovie.context.cvars,"nextmap")!="" then return fail("finished film retained stale nextmap in the next UI") end if
  match.shutdown(postMovie);match.shutdown(game)

  // Fresh registry, command buffer and VM. None of the previous session's
  // in-memory state can make these checks pass.
  reloaded=desktop.create(dataRoot)
  menu=match.bootUiShell(archive,void,1000,qvms)
  attached=desktop.attach(menu,reloaded)
  started=match.bootUi(menu);if started is error then return started end if
  if cvar.variableValue(menu.context.cvars,"sensitivity")!=6.25 or cvar.variableString(menu.context.cvars,"g_spScores2")!=score then return fail("settings or QVM score did not survive restart") end if
  if match.keyBinding(menu,156)!="say ready; +scores" then return fail("binding with a quoted semicolon did not survive restart") end if
  match.executeClientConsole(menu,"writeconfig profiles/named")
  if not fs.isFile(fs.joinPath(dataRoot,"profiles/named.cfg")) then return fail("writeconfig did not create the requested subdirectory") end if
  match.executeClientConsole(menu,"exec profiles/named")
  commands.execute(menu.context.commandState)
  settingsHost=reloaded.persistence.services
  settingsHost.writeFn=failConfigWrite
  settingsHost.printFn=captureConfigDiagnostic
  menu.context.prints=[]
  match.executeClientConsole(menu,"seta sensitivity 7.5")
  if desktop.save(menu,reloaded) or desktop.save(menu,reloaded) then return fail("blocked autosave should fail and stay pending") end if
  if len(menu.context.prints)!=1 or menu.context.prints[0]!="Couldn't write q3config.cfg.\n" then return fail("repeated autosave failures must produce one diagnostic") end if
  settingsHost.writeFn=desktop.writeConfig
  if not desktop.save(menu,reloaded) or reloaded.failedConfigRoot!=void then return fail("pending autosave did not recover") end if
  settingsHost.writeFn=failConfigWrite
  match.executeClientConsole(menu,"seta sensitivity 8.0")
  if desktop.save(menu,reloaded) or len(menu.context.prints)!=2 then return fail("a new autosave failure after recovery was not reported") end if
  match.executeClientConsole(menu,"vid_restart")
  if not reloaded.videoRestart then return fail("video action was not forwarded") end if
  match.shutdown(menu)
  print "PASS: Retail q3dm0 commands hand off menu/map/restart/tier video/levelselect, unmodified ui.qvm placement survives a fresh session, binding and config commands persist"
  return 0
end function
