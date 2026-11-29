// SPDX-License-Identifier: GPL-2.0-or-later
// The local game VM owns the server phase; Cgame and UI run only after join.
package mq3.client.local_server_worker

import std.concurrent.thread_pool as threads
import mq3.engine.local_qvm_match as match
import mq3.server.game_vm as gameVm

/// Work submitted after Cgame has prepared the current frame's render packet.
struct Task
  state
  hostTime
  simulationTime
  ticks
  hasUsercmd
  runBots
end struct

/// Published only after the worker has completed its entire server phase.
struct Result
  simulationTime
  ticks
  snapshotNumber
  snapshotServerTime
end struct

/// A single native worker and its one outstanding game-phase job.
struct Worker
  pool
  job
end struct

/// Execute bot AI, fixed server ticks, snapshot generation and local ClientThink.
function run(task)
  state=task.state
  if task.runBots then
    advanced=match.runBotFrame(state,task.hostTime);if advanced is error then return advanced end if
  end if
  simulationTime=task.simulationTime;snapshotNumber=-1;snapshotServerTime=-1
  if task.ticks>0 then
    for index=0 to task.ticks-1
      simulationTime=simulationTime+50
      advanced=match.runServerTick(state,simulationTime);if advanced is error then return advanced end if
      snapshot=match.snapshotProductive(state,0);if snapshot is error then return snapshot end if
      snapshotNumber=state.context.snapshotNumber;snapshotServerTime=snapshot.serverTime
    end for
  end if
  if task.hasUsercmd then
    state.context.now=task.hostTime
    thought=gameVm.clientThink(state.game,0);if thought is error then return thought end if
  end if
  return Result(simulationTime,task.ticks,snapshotNumber,snapshotServerTime)
end function

/// Start one bounded worker; the render thread never submits a second job before joining.
function create()
  pool=threads.ThreadPool.withQueueCapacity(1,1);if pool is error then return pool end if
  return Worker(pool,void)
end function

/// Queue a server phase after the current frame's VM and render data are complete.
function submit(worker,state,hostTime,simulationTime,ticks,hasUsercmd,runBots)
  if worker==void or worker.job!=void or ticks<0 or ticks>4 then return error(7697,"invalid local server worker submission") end if
  job=worker.pool.submit(run,Task(state,hostTime,simulationTime,ticks,hasUsercmd,runBots))
  if job==void then return error(7697,"local server worker rejected job") end if
  worker.job=job;return true
end function

/// Wait for the server phase before any Cgame/UI access to shared VM state.
function join(worker)
  if worker==void or worker.job==void then return void end if
  job=worker.job
  if not job.wait() then return error(7697,"local server worker wait failed") end if
  result=job.getResult();job.close();worker.job=void
  return result
end function

/// Drain the outstanding phase and release the native worker before game shutdown.
function close(worker)
  if worker==void then return void end if
  result=join(worker)
  closed=worker.pool.close()
  if result is error then return result end if
  if not closed then return error(7697,"local server worker shutdown failed") end if
  return void
end function
