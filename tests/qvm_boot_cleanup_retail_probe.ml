// SPDX-License-Identifier: GPL-2.0-or-later
// Exercise the real QVM teardown and Win32 window handoff on failed starts.
import mq3.client.desktop_session as desktop
import mq3.client.qvm_preview_app as preview
import mq3.compat.numeric as n
import mq3.engine.local_qvm_match as match
import mq3.engine.user_files as files
import mq3.format.bsp as bsp
import mq3.format.pk3 as pk3
import mq3.format.qfiles as qfiles
import mq3.platform.playable_window as window
import mq3.vm.abi as abi
import std.fs as fs
import std.string as strings

// A tiny game VM: GAME_INIT succeeds, GAME_RUN_FRAME faults, and GAME_SHUTDOWN
// appends one marker before returning a different error. This verifies both
// cleanup and preservation of the warmup error at the boot boundary.
function warmupFailureImage()
  instructions=[
    [abi.OP_ENTER,0],[abi.OP_LOCAL,8],[abi.OP_LOAD4,void],[abi.OP_CONST,8],[abi.OP_EQ,11],
    [abi.OP_LOCAL,8],[abi.OP_LOAD4,void],[abi.OP_CONST,1],[abi.OP_EQ,12],
    [abi.OP_CONST,0],[abi.OP_LEAVE,0],[abi.OP_POP,void],
    [abi.OP_CONST,4],[abi.OP_ARG,8],[abi.OP_CONST,32],[abi.OP_ARG,12],
    [abi.OP_CONST,3],[abi.OP_ARG,16],[abi.OP_CONST,-11],[abi.OP_CALL,void],[abi.OP_POP,void],
    [abi.OP_CONST,36],[abi.OP_ARG,8],[abi.OP_CONST,1],[abi.OP_ARG,12],
    [abi.OP_CONST,32],[abi.OP_LOAD4,void],[abi.OP_ARG,16],
    [abi.OP_CONST,-13],[abi.OP_CALL,void],[abi.OP_POP,void],
    [abi.OP_CONST,32],[abi.OP_LOAD4,void],[abi.OP_ARG,8],
    [abi.OP_CONST,-14],[abi.OP_CALL,void],[abi.OP_POP,void],
    [abi.OP_CONST,-10000],[abi.OP_CALL,void]
  ]
  codeLength=0
  for each instruction in instructions
    codeLength=codeLength+1
    if instruction[0]==abi.OP_ARG then codeLength=codeLength+1
    else if instruction[0]==abi.OP_ENTER or instruction[0]==abi.OP_LEAVE or instruction[0]==abi.OP_LOCAL or instruction[0]==abi.OP_CONST or instruction[0]==abi.OP_EQ then codeLength=codeLength+4 end if
  end for
  dataOffset=32+codeLength;image=bytes(dataOffset+64,0)
  n.writeU32(image,0,qfiles.VM_MAGIC);n.writeU32(image,4,len(instructions))
  n.writeU32(image,8,32);n.writeU32(image,12,codeLength)
  n.writeU32(image,16,dataOffset);n.writeU32(image,20,64);n.writeU32(image,24,0);n.writeU32(image,28,65536-64)
  at=32
  for each instruction in instructions
    image[at]=instruction[0];at=at+1
    if instruction[0]==abi.OP_ARG then image[at]=instruction[1];at=at+1
    else if instruction[0]==abi.OP_ENTER or instruction[0]==abi.OP_LEAVE or instruction[0]==abi.OP_LOCAL or instruction[0]==abi.OP_CONST or instruction[0]==abi.OP_EQ then n.writeU32(image,at,instruction[1]);at=at+4 end if
  end for
  name=bytes("boot-shutdown.log");copyBytes(image,dataOffset+4,name,0,len(name))
  image[dataOffset+36]=83
  return image
end function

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
  written=fs.writeAllBytes(args[2]+"/qagame.qvm",warmupFailureImage())
  if written is error then return written end if
  failed=try(newMatch(archive,map,args[2],args[2]))
  marker=files.readUser(files.create(void,args[2]),"boot-shutdown.log")
  failureMessage="no error";if failed is error then failureMessage=failed.message end if
  markerLength=-1;if not (marker is error) and marker!=void then markerLength=len(marker) end if
  if not (failed is error) or not strings.startsWith(failed.message,"QVM: native execution rejected state") or marker is error or marker==void or len(marker)!=1 or marker[0]!=83 then
    return error(9016,"warmup failure did not preserve its error and run GAME_SHUTDOWN exactly once: "+failureMessage+", marker bytes="+str(markerLength))
  end if
  print "PASS: bootstrap and loading errors release the game VM; desktop window survives and direct launch closes; warmup failure shuts down once"
  return 0
end function
