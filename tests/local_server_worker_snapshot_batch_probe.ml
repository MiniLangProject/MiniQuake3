// SPDX-License-Identifier: GPL-2.0-or-later
// A local catch-up job exposes one final snapshot to the original Cgame QVM.
import mq3.client.local_server_worker as worker
import mq3.engine.local_qvm_match as match
import mq3.format.pk3 as pk3
import mq3.format.bsp as bsp
import mq3.vm.syscall_qagame_world as qworld

function require(ok,message)
  if not ok then return error(7698,"local worker snapshot batch: "+message) end if
  return true
end function

function main(args)
  archive=pk3.open(args[0]);if archive is error then return archive end if
  map=bsp.load(pk3.read(archive,"maps/q3dm1.bsp"));if map is error then return map end if
  state=match.bootWithQvms(archive,map,1000,args[1]);if state is error then return state end if
  defer match.shutdown(state)
  connected=match.connectLocal(state,0);if connected is error then return connected end if
  initial=match.snapshotProductive(state,0);if initial is error then return initial end if
  for index=1 to 2
    now=1000+index*50
    advanced=match.runServerTick(state,now);if advanced is error then return advanced end if
    snapshot=match.snapshotProductive(state,0);if snapshot is error then return snapshot end if
  end for
  booted=match.bootCgame(state);if booted is error then return booted end if
  before=state.context.snapshotNumber
  localWorker=worker.create();if localWorker is error then return localWorker end if
  defer worker.close(localWorker)
  timed=worker.setTiming(localWorker,true);if timed is error then return timed end if
  queued=worker.submit(localWorker,state,1250,1100,3,false,false);if queued is error then return queued end if
  completed=worker.join(localWorker);if completed is error then return completed end if
  checked=require(completed.ticks==3 and completed.simulationTime==1250,"all three server ticks must execute");if checked is error then return checked end if
  checked=require(completed.snapshotNumber==before+1 and state.context.snapshotNumber==before+1,"only the final snapshot is published");if checked is error then return checked end if
  checked=require(completed.snapshotServerTime==1250 and state.context.latestSnapshot.serverTime==1250,"the published snapshot must reflect the final tick");if checked is error then return checked end if
  checked=require(completed.queuedAt>=0 and completed.startedAt>=completed.queuedAt and completed.finishedAt>=completed.startedAt and completed.joinedAt>=completed.finishedAt and completed.joinedAt>=completed.joinStartedAt,"optional worker timing must retain ordered phase timestamps");if checked is error then return checked end if
  checked=require(completed.botMs==0 and completed.serverTickMs>=0 and completed.snapshotMs>=0 and completed.clientThinkMs==0 and completed.serverTickMs+completed.snapshotMs<=completed.finishedAt-completed.startedAt,"three-tick timing must isolate server and snapshot phases");if checked is error then return checked end if
  old=match.snapshotBytesScratch(state.context,before)
  current=match.snapshotBytesScratch(state.context,before+1)
  checked=require(not old.found and current.found,"Cgame can read the final snapshot and cannot read superseded snapshots");if checked is error then return checked end if
  drawn=match.drawCgameProductive(state,1175);if drawn is error then return drawn end if
  checked=require(len(state.context.renderViews)>0,"original Cgame must draw across the catch-up interval");if checked is error then return checked end if
  timed=worker.setTiming(localWorker,false);if timed is error then return timed end if
  queued=worker.submit(localWorker,state,1250,1250,0,false,false);if queued is error then return queued end if
  untimed=worker.join(localWorker);if untimed is error then return untimed end if
  checked=require(untimed.queuedAt== -1 and untimed.startedAt== -1 and untimed.finishedAt== -1 and untimed.joinStartedAt== -1 and untimed.joinedAt== -1 and untimed.botMs==0 and untimed.serverTickMs==0 and untimed.snapshotMs==0 and untimed.clientThinkMs==0,"disabled timing must avoid clock sampling");if checked is error then return checked end if
  command=qworld.userCommand(1260,[0,0,0],0,2,0,0,0)
  recorded=match.recordLocalUsercmd(state.context,0,command);if recorded is error then return recorded end if
  timed=worker.setTiming(localWorker,true);if timed is error then return timed end if
  queued=worker.submit(localWorker,state,1260,1250,0,true,true);if queued is error then return queued end if
  botAndThink=worker.join(localWorker);if botAndThink is error then return botAndThink end if
  checked=require(botAndThink.botMs>=0 and botAndThink.clientThinkMs>=0 and botAndThink.serverTickMs==0 and botAndThink.snapshotMs==0 and botAndThink.botMs+botAndThink.clientThinkMs<=botAndThink.finishedAt-botAndThink.startedAt,"bot and ClientThink timing must exclude skipped tick and snapshot phases");if checked is error then return checked end if
  print "PASS: local worker 3-tick snapshot batch"
  return void
end function
