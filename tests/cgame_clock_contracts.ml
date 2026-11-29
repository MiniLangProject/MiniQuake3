// SPDX-License-Identifier: GPL-2.0-or-later
import mq3.client.cgame_clock as clock
import mq3.client.cgame_time as timing

function req(ok,label) if not ok then return error(7691,"cgame clock contract: "+label) end if;return 1 end function
function main(args)
  count=0
  count=count+req(try(clock.create(-1,0,0)) is error,"negative realtime rejected")
  count=count+req(try(clock.create(0,-1,0)) is error,"negative sequence rejected")
  count=count+req(try(clock.create(0,0,-1)) is error,"negative snapshot time rejected")
  value=clock.create(1000,7,1000);first=clock.frame(value,1000)
  count=count+req(first.draw and first.serverTime==1000,"primed first snapshot activates")
  count=count+req(value.state.connectionState==timing.CA_ACTIVE and value.state.serverTimeDelta==0,"first snapshot initializes delta")
  count=count+req(not clock.publishSnapshot(value,7,1000,0),"duplicate snapshot ignored")
  count=count+req(try(clock.publishSnapshot(value,7,1001,0)) is error,"duplicate mutation rejected")
  count=count+req(try(clock.publishSnapshot(value,6,1050,0)) is error,"sequence rollback rejected")
  count=count+req(clock.publishSnapshot(value,8,1050,0),"new snapshot published")
  second=clock.frame(value,1030)
  count=count+req(second.draw and second.serverTime>=1000 and second.serverTime<=1050,"new snapshot adjusts monotone clock")
  count=count+req(not value.state.newSnapshots,"new snapshot consumed")
  local=clock.create(1000,1,1000);started=clock.frameLocal(local,1000)
  count=count+req(started.draw and started.serverTime==1000,"local presentation stays at first snapshot during startup")
  clock.publishSnapshot(local,2,1050,0);interpolated=clock.frameLocal(local,1080)
  count=count+req(interpolated.draw and interpolated.serverTime>1000 and interpolated.serverTime<1050,"local presentation remains between available snapshots")
  count=count+req(interpolated.serverTime==1005,"local presentation retains margin before next worker snapshot")
  count=count+req(local.state.serverTime>interpolated.serverTime,"local input clock stays current while presentation is delayed")
  clock.setPaused(local,true,true,true);held=clock.frameLocal(local,1130)
  count=count+req(not held.draw and held.serverTime==interpolated.serverTime,"local presentation stays fixed while paused")
  regular=clock.create(1000,1,1000);regularLast=1000;regularSnapshot=1000;regularSequence=1;regularSteps=true
  for frameIndex=1 to 60
    now=1000+frameIndex*16
    while regularSnapshot+50<=now-16 regularSnapshot=regularSnapshot+50;regularSequence=regularSequence+1;clock.publishSnapshot(regular,regularSequence,regularSnapshot,0) end while
    current=clock.frameLocal(regular,now)
    if frameIndex>=6 and current.serverTime-regularLast!=16 then regularSteps=false end if
    regularLast=current.serverTime
  end for
  count=count+req(regularSteps,"local interpolation advances evenly across worker snapshot boundaries")
  irregular=clock.create(1000,1,1000);irregularNow=1000;irregularLast=1000;irregularSnapshot=1000;irregularSequence=1;irregularSteps=true
  for frameIndex=1 to 60
    step=8;if frameIndex%4==0 then step=24 end if
    next=irregularNow+step
    while irregularSnapshot+50<=irregularNow irregularSnapshot=irregularSnapshot+50;irregularSequence=irregularSequence+1;clock.publishSnapshot(irregular,irregularSequence,irregularSnapshot,0) end while
    current=clock.frameLocal(irregular,next)
    if frameIndex>=9 and current.serverTime-irregularLast!=step then irregularSteps=false end if
    irregularLast=current.serverTime;irregularNow=next
  end for
  count=count+req(irregularSteps,"local interpolation follows irregular 8/24-ms display frames")
  count=count+req(try(clock.publishSnapshot(value,9,1049,0)) is error,"server-time rollback rejected")
  value=clock.create(1000,1,1000);clock.frame(value,1000);clock.setTimeNudge(value,99);nudged=clock.frame(value,1050)
  count=count+req(nudged.serverTime==1020,"positive time nudge clamps at thirty")
  value=clock.create(1000,1,1000);clock.frame(value,1000);clock.setTimeNudge(value,-99);nudged=clock.frame(value,1050)
  count=count+req(nudged.serverTime==1080,"negative time nudge clamps at thirty")
  value=clock.create(1000,1,1000);clock.frame(value,1000);clock.setPaused(value,true,true,true);paused=clock.frame(value,1100)
  count=count+req(not paused.draw and paused.serverTime==1000,"local pause suppresses draw-time advance")
  clock.setPaused(value,false,false,true);resumed=clock.frame(value,1100)
  count=count+req(resumed.draw and resumed.serverTime>=1000,"resume advances monotonically")
  inactive=clock.create(1000,1,1000);inactive.state.snapFlags=timing.SNAPFLAG_NOT_ACTIVE
  waiting=clock.frame(inactive,1000);count=count+req(not waiting.draw and inactive.state.connectionState==timing.CA_PRIMED,"inactive snapshot remains primed")
  count=count+req(try(clock.frame(void,0)) is error,"missing clock rejected")
  count=count+req(try(clock.frame(value,-1)) is error,"negative frame time rejected")
  print "PASS: "+str(count)+" productive cgame-clock contracts";return 0
end function
