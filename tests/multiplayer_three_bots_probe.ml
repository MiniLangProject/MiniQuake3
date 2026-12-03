// Retail UI-to-match handoff with three bots and post-CG_INIT player media.
import mq3.client.desktop_session as desktop
import mq3.engine.local_qvm_match as match
import mq3.format.bsp as bsp
import mq3.format.pk3 as pk3
import mq3.qcommon.command_buffer as commands
import mq3.qcommon.cvar as cvar
import mq3.vm.syscall_qagame_world as qworld
import std.string as strings

function main(args)
  if len(args)!=4 then return error(7901,"usage: pak qvms empty-config map") end if
  mapName=args[3]
  archive=pk3.openStandard(args[0]);if archive is error then return archive end if
  session=desktop.create(args[2]);menu=match.bootUiShell(archive,void,1000,args[1]);if menu is error then return menu end if
  attached=desktop.attach(menu,session);if attached is error then return attached end if
  started=match.bootUi(menu);if started is error then return started end if
  cvar.set(menu.context.cvars,"sv_maxclients","4")
  // Load distinct player models immediately so this probe catches missing cs
  // notifications instead of accepting a deferred placeholder model.
  cvar.set(menu.context.cvars,"cg_deferPlayers","0")
  commands.addText(menu.context.commandState,"wait ; wait ; map "+mapName+"\nwait 3\naddbot sarge 3\naddbot visor 3\naddbot major 3\n")
  for i=0 to 4 commands.execute(menu.context.commandState);if session.action!="" then break end if end for
  if session.action!="map" or not strings.contains(menu.context.commandState.buffer,"addbot major 3") then return error(7901,"menu lost multiplayer bot commands") end if
  desktop.capture(menu,session);match.shutdown(menu)
  map=bsp.load(pk3.read(archive,"maps/"+mapName+".bsp"));if map is error then return map end if
  game=match.bootWithQvmsSettingsNamed(archive,map,mapName,1000,args[1],session.settings);if game is error then return game end if
  if game.context.aas==void or not game.context.aas.initialized or game.game.botEnable!=1 or len(game.context.clientStates)!=4 then return error(7901,"multiplayer bot runtime was not initialized") end if
  joined=match.connectLocal(game,0);if joined is error then return joined end if
  attached=desktop.attach(game,session);if attached is error then return attached end if
  for frame=1 to 12
    commands.execute(game.context.commandState)
    t=1000+frame*50;submitted=match.submitUsercmd(game,0,qworld.userCommand(t,[0,0,0],0,2,0,0,0));if submitted is error then return submitted end if
    advanced=match.runServerFrame(game,t);if advanced is error then return advanced end if
    snapshot=match.snapshotProductive(game,0);if snapshot is error then return snapshot end if
    if frame==1 then client=match.bootCgame(game);if client is error then return client end if end if
    drawn=match.drawCgameProductive(game,t);if drawn is error then return drawn end if
  end for
  if game.context.botAllocations!=3 or game.context.botFrees!=0 then return error(7901,"three bots did not stay connected") end if
  for i=1 to 3
    if game.context.clientStates[i]!=2 or game.context.configstrings[544+i]=="" then return error(7901,"bot slot or player configstring missing") end if
  end for
  if game.context.cgameServerCommands.commandSequence==0 or game.context.cgameServerCommands.lastExecuted!=game.context.cgameServerCommands.commandSequence then return error(7901,"CGame did not consume the bot configstrings") end if
  visor=false;major=false
  for each name in game.context.assets
    if name=="models/players/visor/lower.md3" then visor=true end if
    if name=="models/players/major/lower.md3" then major=true end if
  end for
  if not visor or not major then return error(7901,"CGame did not register the distinct bot models") end if
  match.sendClientCommand(game.context,"score")
  advanced=match.runServerFrame(game,1650);if advanced is error then return advanced end if
  snapshot=match.snapshotProductive(game,0);if snapshot is error then return snapshot end if
  drawn=match.drawCgameProductive(game,1650);if drawn is error then return drawn end if
  scored=false;for each line in game.context.console if strings.contains(line[1],"scores 4 ") then scored=true end if end for
  if not scored or game.context.nativeServerCmds.numScores!=4 then return error(7901,"scoreboard did not include human and three bots") end if
  print "PASS: three multiplayer bots, player models and four-player scoreboard on "+mapName
  match.shutdown(game)
  return 0
end function
