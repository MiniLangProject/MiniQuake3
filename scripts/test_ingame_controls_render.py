"""Replay original ingame Controls through the complete productive WGL game loop.

The ignored module differs only by its package name, deterministic input events
and diagnostics. All simulation, asset preparation, upload and native rendering
statements come directly from qvm_preview_app.ml; no copied engine is checked in.
"""
from __future__ import annotations
import argparse
from bisect import bisect_left
from contextlib import nullcontext
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

from build import build_file_lock, build_native, native_build_lock, minilang_inputs, valid_minilang_cache
from build_release import PLAYABLE_RUNTIME_FLAGS, TEST_RUNTIME_FLAGS, prepare_compiler
from inventory import sha
from toolchain import ROOT, msvc_env, run

REPLAY_INPUT = """    // Test-only native replay: exact productive routing and render loop.
    replayMode=cvar.variableString(state.context.cvars,"mq3_regression_replay")
    replayEvents=[]
    if replayMode=="controls" then
      if frames==5 then replayEvents=[window.InputEvent(serverTime,window.INPUT_KEY,27,1),window.InputEvent(serverTime,window.INPUT_KEY,27,0)] end if
      if frames==6 then replayPausedTime=simulationTime end if
      if frames==10 or frames==15 then
        replayY=202;if frames==15 then replayY=170 end if
        replayEvents=[window.InputEvent(serverTime,window.INPUT_MOUSE,-10000,-10000),window.InputEvent(serverTime,window.INPUT_MOUSE,320,replayY),window.InputEvent(serverTime,window.INPUT_KEY,178,1),window.InputEvent(serverTime,window.INPUT_KEY,178,0)]
      end if
    else if replayMode=="moving" then
      if frames==0 then
        match.setKeyBinding(state,119,"+forward");match.setKeyBinding(state,178,"+attack");match.setKeyBinding(state,32,"+moveup")
        for replayWeaponIndex=1 to 9 match.setKeyBinding(state,48+replayWeaponIndex,"weapon "+str(replayWeaponIndex)) end for
      end if
      replayDx=3;if numeric.trunc32(frames/300)%2>=1 then replayDx=-3 end if
      replayEvents=[window.InputEvent(serverTime,window.INPUT_MOUSE,replayDx,0)]
      if frames%300==0 then replayEvents=replayEvents+[window.InputEvent(serverTime,window.INPUT_KEY,119,1),window.InputEvent(serverTime,window.INPUT_KEY,178,1)] end if
      if frames%300==150 then replayEvents=replayEvents+[window.InputEvent(serverTime,window.INPUT_KEY,119,0),window.InputEvent(serverTime,window.INPUT_KEY,178,0)] end if
      if frames%200==0 then replayEvents=replayEvents+[window.InputEvent(serverTime,window.INPUT_KEY,32,1)] end if
      if frames%200==10 then replayEvents=replayEvents+[window.InputEvent(serverTime,window.INPUT_KEY,32,0)] end if
      if frames%1000==0 then replayWeapon=49+(numeric.trunc32(frames/1000)%9);replayEvents=replayEvents+[window.InputEvent(serverTime,window.INPUT_KEY,replayWeapon,1),window.InputEvent(serverTime,window.INPUT_KEY,replayWeapon,0)] end if
    else if replayMode=="fog" then
      if frames==0 then cvar.set2(state.context.cvars,"sv_cheats","1",true) end if
      if frames==30 then match.executeClientConsole(state,"setviewpos -192 -896 -232 90") end if
    end if
    if len(replayEvents)>0 and replayMode=="controls" then print "REPLAY input frame="+str(frames)+" catcher="+str(match.keyCatcher(state)) end if
    for each replayEvent in replayEvents replayApplied=applyInputEvent(inputBridge,state,replayEvent);if replayApplied is error then return replayApplied end if end for
"""
REPLAY_PRESENT = """    if created!=void and (created.buttons&1)!=0 then replayAttackCommands=replayAttackCommands+1 end if
    replayPosition=state.context.latestSnapshot.playerState.origin
    if replayPosition!=replayLastPosition then replayPositionChanges=replayPositionChanges+1;replayLastPosition=[replayPosition[0],replayPosition[1],replayPosition[2]] end if
    replayMainView=largestView(state.context.renderViews)
    if replayMainView!=void then
      replayCamera=replayMainView.refdef.vieworg;if replayLastCamera==void or replayCamera!=replayLastCamera then replayCameraChanges=replayCameraChanges+1;replayLastCamera=[replayCamera[0],replayCamera[1],replayCamera[2]] end if
      replayLag=replayRenderedSnapshotTime-replayMainView.refdef.time
      // Local Cgame now keeps a 75 ms presentation reserve. Count bounded
      // snapshot history rather than assuming the newest 50 ms pair only.
      if replayLag>=0 and replayLag<=75 then replayInterpolatedFrames=replayInterpolatedFrames+1 end if
      if replayLag<replayLagMinimum then replayLagMinimum=replayLag end if
      if replayLag>replayLagMaximum then replayLagMaximum=replayLag end if
      if frames==16 or frames==100 or frames==500 then print "REPLAY clock frame="+str(frames)+" host="+str(serverTime)+" snapshot="+str(replayRenderedSnapshotTime)+" cgame="+str(replayMainView.refdef.time)+" lag="+str(replayLag) end if
    end if
    replayAmmo=state.context.latestSnapshot.playerState.ammo[2];if replayAmmo<replayLastAmmo then replayAmmoDecreases=replayAmmoDecreases+1 end if;replayLastAmmo=replayAmmo
    if frames==16 or frames%500==0 then print "REPLAY presented frame="+str(frames)+" mode="+replayMode+" views="+str(len(preparedViews))+" textures="+str(len(qvmCatalog.textures))+" hudTextures="+str(len(hudCatalog.textures))+" heap_used="+str(heap_bytes_used())+" heap_committed="+str(heap_bytes_committed())+" gc_cycles="+str(gc_stat(0))+" gc_live="+str(gc_stat(1))+" gc_reclaimed="+str(gc_stat(2))+" gc_background="+str(gc_stat(16))+" simulation_ms="+str(simulationMs)+" geometry_ms="+str(geometryMs)+" render_ms="+str(renderMs) end if
    if replayMode=="controls" and frames==16 then
      if not uiFullscreen or len(preparedViews)<1 then return fail("Controls replay did not submit its original fullscreen 3D preview") end if
      if not paused or simulationTime!=replayPausedTime then return fail("the local match advanced while the UI requested pause") end if
      replayControl=preparedViews[len(preparedViews)-1];replayControlRect=replayControl.source.refdef
      if replayControl.geometry.modelEntities<1 or replayControlRect.y>=0 then return fail("Controls replay did not render original offscreen player preview") end if
      print "REPLAY Controls3D x="+str(replayControlRect.x)+" y="+str(replayControlRect.y)+" width="+str(replayControlRect.width)+" height="+str(replayControlRect.height)+" models="+str(replayControl.geometry.modelEntities)
    end if
"""

REPLAY_SLOW = """    if elapsedFrameMs>100 then
      print "REPLAY_SLOW frame="+str(frames)+" work="+str(elapsedFrameMs)+" game="+str(afterGame-startedAt)+" cg="+str(afterCgame-afterGame)+" ui="+str(afterSimulation-afterCgame)+" geometry="+str(afterGeometry-afterSimulation)+" hud="+str(afterHud-afterGeometry)+" upload="+str(afterBatch-afterHud)+" draw="+str(audioStartedAt-afterBatch)+" audio="+str(elapsedFrameMs-(audioStartedAt-startedAt))+" textures="+str(len(qvmCatalog.textures))+" hudTextures="+str(len(hudCatalog.textures))+" assets="+str(len(state.context.assets))+" gc_cycles="+str(gc_stat(0))+" gc_live="+str(gc_stat(1))
    end if
"""


CPU_STAGES = (
    ("game", "    afterGame=window.milliseconds();"),
    ("cgame", "    afterCgame=window.milliseconds();"),
    ("ui", "    afterSimulation=window.milliseconds();"),
    ("geometry", "    afterGeometry=window.milliseconds();"),
    ("batch", "    afterBatch=window.milliseconds();"),
    ("submit", "    window.present();"),
    ("present", "    audioStartedAt=window.milliseconds();"),
    ("audio", "    if elapsedFrameMs>maximumFrameMs"),
)

CPU_HELPERS = """extern function replayCurrentThread() from "kernel32.dll" symbol "GetCurrentThread" returns ptr
extern function replayThreadCycleTime(thread as ptr,output as bytes) from "kernel32.dll" symbol "QueryThreadCycleTime" returns bool

function replayCycles(thread,buffer)
  if not replayThreadCycleTime(thread,buffer) then return error(7696,"could not sample replay thread") end if
  return (numeric.readU32(buffer,4)<<32)|numeric.readU32(buffer,0)
end function

function replayMark(counters,index,thread,buffer,previous)
  current=replayCycles(thread,buffer)
  counters[index]=current-previous
  return current
end function

"""

CPU_START = """    replayCpuPrevious=replayCycles(replayThread,replayCycleBuffer)
    replayGcBefore=gc_stat(0);replayBackgroundBefore=gc_stat(16);replayGcPauseBefore=gc_stat(18)
    replayExpandBefore=pipelineProfile.expansion
    replayMaterialBefore=pipelineProfile.material
    replayBatchBefore=pipelineProfile.batch
    replayPortalBefore=portalPrepareMs
    replayRebuildBefore=worldRebuildMs
    replayTexturesBefore=len(qvmCatalog.textures)
    replaySceneDecodesBefore=qvmCatalog.imageCache.misses
    replayWorldDrawBefore=worldDrawMs;replaySceneDrawBefore=sceneDrawMs
    replayWorkerWaitBefore=workerWaitMs;replayOverlayBefore=overlayMs
    replayDraw3dBefore=draw3dMs
"""

CPU_FINISH = """    replayCpuFrame=0
    for replayStage=0 to len(replayCpuDeltas)-1
      replayCpuTotals[replayStage]=replayCpuTotals[replayStage]+replayCpuDeltas[replayStage]
      replayCpuFrame=replayCpuFrame+replayCpuDeltas[replayStage]
    end for
    replayPresentTotal=replayPresentTotal+audioStartedAt-replayPresentAt
    if elapsedFrameMs>=PROFILE_MIN_MS then print "CPU_FRAME frame="+str(frames)+" wall_ms="+str(elapsedFrameMs)+" game="+str(afterGame-startedAt)+" cgame="+str(afterCgame-afterGame)+" expand="+str(pipelineProfile.expansion-replayExpandBefore)+" materials="+str(pipelineProfile.material-replayMaterialBefore)+" scene_batch="+str(pipelineProfile.batch-replayBatchBefore)+" portals="+str(portalPrepareMs-replayPortalBefore)+" world_rebuild="+str(worldRebuildMs-replayRebuildBefore)+" draw="+str(replayPresentAt-afterBatch)+" world_draw="+str(worldDrawMs-replayWorldDrawBefore)+" scene_draw="+str(sceneDrawMs-replaySceneDrawBefore)+" worker_wait="+str(workerWaitMs-replayWorkerWaitBefore)+" overlay="+str(overlayMs-replayOverlayBefore)+" views="+str(len(preparedViews))+" present="+str(audioStartedAt-replayPresentAt)+" new_scene_textures="+str(len(qvmCatalog.textures)-replayTexturesBefore)+" gc_delta="+str(gc_stat(0)-replayGcBefore)+" background_gc_delta="+str(gc_stat(16)-replayBackgroundBefore)+" gc_pause_ticks="+str(gc_stat(18)-replayGcPauseBefore)+" cycles="+str(replayCpuFrame)+" geometry_cycles="+str(replayCpuDeltas[3])+" present_cycles="+str(replayCpuDeltas[6])+" scene_image_decodes="+str(qvmCatalog.imageCache.misses-replaySceneDecodesBefore) end if
    if elapsedFrameMs>=PROFILE_MIN_MS then print "CPU_STAGE frame="+str(frames)+" ui="+str(afterSimulation-afterCgame)+" geometry="+str(afterGeometry-afterSimulation)+" hud="+str(afterHud-afterGeometry)+" video="+str(afterVideoBind-afterHud)+" sound_apply="+str(afterSoundApply-afterVideoBind)+" texture_upload="+str(afterBatch-afterSoundApply)+" draw3d="+str(draw3dMs-replayDraw3dBefore)+" audio="+str(elapsedFrameMs-(audioStartedAt-startedAt)) end if
    if elapsedFrameMs>=PROFILE_MIN_MS then
      for each replayView in pipelineProfile.viewRecords
        print "CPU_VIEW frame="+str(frames)+" view="+str(replayView[0])+" entities="+str(replayView[1])+" polys="+str(replayView[2])+" triangles="+str(replayView[3])+" models="+str(replayView[4])+" sprites="+str(replayView[5])+" expand="+str(replayView[6])+" material="+str(replayView[7])+" batch="+str(replayView[8])+" frame_misses="+str(replayView[9])+" transform_misses="+str(replayView[10])+" central_requested_bytes="+str(replayView[11])+" gc_pause_ticks="+str(replayView[12])
      end for
    end if
    if elapsedFrameMs>=PROFILE_MIN_MS then
      replayTextureIndex=replayTexturesBefore
      while replayTextureIndex<len(qvmCatalog.textures)
        print "CPU_SCENE_TEXTURE frame="+str(frames)+" image="+qvmCatalog.textures[replayTextureIndex].imageName
        replayTextureIndex=replayTextureIndex+1
      end while
    end if
"""

PRESENT_HELPERS = """extern function replayCounter(output as bytes) from "kernel32.dll" symbol "QueryPerformanceCounter" returns i32
extern function replayFrequency(output as bytes) from "kernel32.dll" symbol "QueryPerformanceFrequency" returns i32

function replayQpc(buffer)
  if replayCounter(buffer)==0 then return error(7696,"could not sample presentation counter") end if
  return numeric.readU32(buffer,0)+numeric.readU32(buffer,4)*4294967296
end function

function replayMicroseconds(ticks,frequency) return numeric.trunc32(ticks*1000000.0/frequency) end function

"""

PRESENT_INIT = """  replayQpcBuffer=bytes(8,0);replayQpcFrequencyBuffer=bytes(8,0)
  if replayFrequency(replayQpcFrequencyBuffer)==0 then return fail("could not read presentation counter frequency") end if
  replayQpcRate=numeric.readU32(replayQpcFrequencyBuffer,0)+numeric.readU32(replayQpcFrequencyBuffer,4)*4294967296
  replayLastPresentTick=0;replayLastGcPause=gc_stat(18)
  replayPresentIntervals=array(maxFrames,0);replayPresentCalls=array(maxFrames,0)
  replayPresentPre=array(maxFrames,0);replayPresentTail=array(maxFrames,0)
  replayPresentGc=array(maxFrames,0);replayPresentWorker=array(maxFrames,0)
  replayPresentUpload=array(maxFrames,0);replayPresentDraw=array(maxFrames,0)
  replayPresentWork=array(maxFrames,0)
"""

PRESENT_LOOP = """    replayLoopStartedTick=replayQpc(replayQpcBuffer)
    replayPresentWorkerBefore=workerWaitMs;replayPresentUploadBefore=textureUploadMs;replayPresentDrawBefore=draw3dMs
"""

PRESENT_BEFORE = """    replayPresentAtTick=replayQpc(replayQpcBuffer)
    if replayLastPresentTick!=0 then
      replayPresentIntervals[frames]=replayMicroseconds(replayPresentAtTick-replayLastPresentTick,replayQpcRate)
      replayPresentTail[frames]=replayMicroseconds(replayLoopStartedTick-replayLastPresentTick,replayQpcRate)
    end if
    replayPresentPre[frames]=replayMicroseconds(replayPresentAtTick-replayLoopStartedTick,replayQpcRate)
    replayLastPresentTick=replayPresentAtTick
    replayGcNow=gc_stat(18);replayPresentGc[frames]=replayGcNow-replayLastGcPause;replayLastGcPause=replayGcNow
    replayPresentWorker[frames]=workerWaitMs-replayPresentWorkerBefore
    replayPresentUpload[frames]=textureUploadMs-replayPresentUploadBefore
    replayPresentDraw[frames]=draw3dMs-replayPresentDrawBefore
"""

PRESENT_AFTER = """    replayPresentAfterTick=replayQpc(replayQpcBuffer)
    replayPresentCalls[frames]=replayMicroseconds(replayPresentAfterTick-replayPresentAtTick,replayQpcRate)
"""

PRESENT_REPORT = """  print "PRESENT_FREQUENCY ticks_per_second="+str(replayQpcRate)
  for replayPresentIndex=1 to frames-1
    print "PRESENT_FRAME frame="+str(replayPresentIndex+1)+" interval_us="+str(replayPresentIntervals[replayPresentIndex])+" call_us="+str(replayPresentCalls[replayPresentIndex])+" pre_us="+str(replayPresentPre[replayPresentIndex])+" prior_tail_us="+str(replayPresentTail[replayPresentIndex])+" work_ms="+str(replayPresentWork[replayPresentIndex])+" gc_pause_ticks="+str(replayPresentGc[replayPresentIndex])+" worker_wait_ms="+str(replayPresentWorker[replayPresentIndex])+" texture_upload_ms="+str(replayPresentUpload[replayPresentIndex])+" draw3d_ms="+str(replayPresentDraw[replayPresentIndex])
  end for
"""

GC_LOCK_INIT = "  replayLockStats=array(191,0)\n  replayPresentTicks=array(maxFrames,0)\n"
GC_LOCK_CAPTURE = """  // Let an in-flight background collection finish after the measured loop.
  time.sleep(100)
  for replayLockIndex=0 to 190 replayLockStats[replayLockIndex]=gc_lock_stat(replayLockIndex) end for
"""
GC_LOCK_REPORT = """  print "GC_LOCK_FREQUENCY qpc_hz="+str(replayLockStats[0])
  replayLockNames=["tlab_refill","direct_alloc","free_snapshot","bitmap_clear","completion_hold"]
  for replayLockCategory=0 to 4
    replayLockBase=1+replayLockCategory*6
    print "GC_LOCK_CATEGORY name="+replayLockNames[replayLockCategory]+" count="+str(replayLockStats[replayLockBase])+" total_ticks="+str(replayLockStats[replayLockBase+1])+" max_ticks="+str(replayLockStats[replayLockBase+2])+" max_end_qpc="+str(replayLockStats[replayLockBase+3])+" slow_count="+str(replayLockStats[replayLockBase+4])+" latest_slow_end_qpc="+str(replayLockStats[replayLockBase+5])
    for replayLockSlot=0 to 15
      replayLockEvent=31+replayLockCategory*32+replayLockSlot*2
      if replayLockStats[replayLockEvent]>0 then print "GC_LOCK_EVENT name="+replayLockNames[replayLockCategory]+" slot="+str(replayLockSlot)+" duration_ticks="+str(replayLockStats[replayLockEvent])+" end_qpc="+str(replayLockStats[replayLockEvent+1]) end if
    end for
  end for
"""
GC_LOCK_PHASE_INIT = GC_LOCK_INIT.replace("array(191,0)", "array(305,0)")
GC_LOCK_PHASE_CAPTURE = GC_LOCK_CAPTURE.replace("to 190", "to 304")
GC_LOCK_PHASE_REPORT = (GC_LOCK_REPORT
    .replace('["tlab_refill","direct_alloc","free_snapshot","bitmap_clear","completion_hold"]',
             '["tlab_refill","direct_alloc","free_snapshot","bitmap_clear","completion_hold","snapshot_setup","snapshot_protect","snapshot_coalesce"]')
    .replace("for replayLockCategory=0 to 4", "for replayLockCategory=0 to 7")
    .replace("replayLockBase=1+replayLockCategory*6",
             "replayLockBase=1+replayLockCategory*6;if replayLockCategory>=5 then replayLockBase=191+(replayLockCategory-5)*6 end if")
    .replace("replayLockEvent=31+replayLockCategory*32+replayLockSlot*2",
             "replayLockEvent=31+replayLockCategory*32+replayLockSlot*2;if replayLockCategory>=5 then replayLockEvent=209+(replayLockCategory-5)*32+replayLockSlot*2 end if"))


def replace_boundary(text: str, anchor: str, replacement: str) -> str:
    if text.count(anchor) != 1:
        raise RuntimeError("Replay must find one productive boundary: " + anchor)
    return text.replace(anchor, replacement)


def add_cpu_profile(text: str, loop: str, finish: str, slow: str, profile_min_ms: int) -> str:
    text = replace_boundary(text, "  batch\nend struct\n/// Stores QVM preview app screen point",
                            "  batch\n  viewRecords\nend struct\n/// Stores QVM preview app screen point")
    text = replace_boundary(text, "PipelineProfile(0,0,0)", "PipelineProfile(0,0,0,[])")
    text = replace_boundary(text, "  result=lists.List.withCapacity(len(views));viewIndex=0\n",
                            "  result=lists.List.withCapacity(len(views));viewIndex=0\n  if profile!=void then profile.viewRecords=[] end if\n")
    text = replace_boundary(text, "    started=0;if profile!=void then started=window.milliseconds() end if\n",
                            "    started=0;viewFrameMisses=0;viewTransformMisses=0;viewCentralBytes=0;viewGcPause=0;if profile!=void then started=window.milliseconds();viewFrameMisses=frameCache.misses;viewTransformMisses=frameCache.transformMisses;viewCentralBytes=gc_stat(12);viewGcPause=gc_stat(18) end if\n")
    text = replace_boundary(text, "    if profile!=void then profile.batch=profile.batch+window.milliseconds()-afterMaterial end if\n",
                            "    if profile!=void then viewFinishedAt=window.milliseconds();profile.batch=profile.batch+viewFinishedAt-afterMaterial;profile.viewRecords=profile.viewRecords+[[viewIndex,len(view.scene.entities),len(view.scene.polys),expanded.triangleCount,expanded.modelEntities,expanded.spriteEntities,afterExpansion-started,afterMaterial-afterExpansion,viewFinishedAt-afterMaterial,frameCache.misses-viewFrameMisses,frameCache.transformMisses-viewTransformMisses,gc_stat(12)-viewCentralBytes,gc_stat(18)-viewGcPause]] end if\n")
    text = replace_boundary(text, "function fail(message)", CPU_HELPERS + "function fail(message)")
    initialization = """  replayThread=replayCurrentThread();replayCycleBuffer=bytes(8,0)
  replayCpuTotals=array(8,0);replayCpuDeltas=array(8,0);replayPresentTotal=0
"""
    text = replace_boundary(text, loop, initialization + loop)
    text = replace_boundary(text, loop, loop + CPU_START)
    for index, (name, anchor) in enumerate(CPU_STAGES):
        if name == "audio":
            anchor = REPLAY_SLOW + slow
        mark = f"    replayCpuPrevious=replayMark(replayCpuDeltas,{index},replayThread,replayCycleBuffer,replayCpuPrevious)\n"
        if name == "submit":
            mark += "    replayPresentAt=window.milliseconds()\n"
        if name == "audio":
            mark += CPU_FINISH.replace("PROFILE_MIN_MS", str(profile_min_ms))
        text = replace_boundary(text, anchor, mark + anchor)
    fields = "".join(f'+" {name}="+str(replayCpuTotals[{i}]/frames)' for i, (name, _) in enumerate(CPU_STAGES))
    result = '  if frames>0 then print "CPU_MEAN cycles_per_frame"' + fields + '+" present_wall_ms="+str(replayPresentTotal/frames) end if\n'
    return replace_boundary(text, finish, finish + result)


def add_present_profile(text: str, loop: str, finish: str, gc_lock_profile: bool = False,
                        snapshot_phases: bool = False) -> str:
    """Record QPC intervals at the productive SwapBuffers call without per-frame logging."""
    text = replace_boundary(text, "function fail(message)", PRESENT_HELPERS + "function fail(message)")
    init = PRESENT_INIT + ((GC_LOCK_PHASE_INIT if snapshot_phases else GC_LOCK_INIT) if gc_lock_profile else "")
    before = PRESENT_BEFORE
    report = PRESENT_REPORT
    if gc_lock_profile:
        before = before.replace("    replayPresentAtTick=replayQpc(replayQpcBuffer)\n",
                                "    replayPresentAtTick=replayQpc(replayQpcBuffer)\n    replayPresentTicks[frames]=replayPresentAtTick\n")
        report = report.replace('+" interval_us="+',
                                '+" qpc_tick="+str(replayPresentTicks[replayPresentIndex])+" interval_us="+')
    text = replace_boundary(text, loop, init + loop)
    text = replace_boundary(text, loop, loop + PRESENT_LOOP)
    normal_present = "    window.present();renderMs=renderMs+window.milliseconds()-afterBatch;frames=frames+1\n"
    paced_present = "    window.present()\n"
    if normal_present in text:
        text = replace_boundary(text, normal_present,
                                before + "    window.present()\n" + PRESENT_AFTER +
                                "    renderMs=renderMs+window.milliseconds()-afterBatch;frames=frames+1\n")
    else:
        text = replace_boundary(text, paced_present,
                                before + paced_present + PRESENT_AFTER)
    completed = "audioMs=audioMs+window.milliseconds()-audioStartedAt;elapsedFrameMs=window.milliseconds()-startedAt;totalMs=totalMs+elapsedFrameMs"
    text = replace_boundary(text, completed, completed + ";replayPresentWork[frames-1]=elapsedFrameMs")
    return replace_boundary(text, finish,
                            finish + ((GC_LOCK_PHASE_CAPTURE if snapshot_phases else GC_LOCK_CAPTURE) if gc_lock_profile else "") + report +
                            ((GC_LOCK_PHASE_REPORT if snapshot_phases else GC_LOCK_REPORT) if gc_lock_profile else ""))


def add_cache_profile(text: str, loop: str, frame: int) -> str:
    """Inspect one combat burst without enabling telemetry in the shipped game."""
    text = replace_boundary(text, "import mq3.engine.local_qvm_match as match\n",
                            "import mq3.engine.local_qvm_match as match\n"
                            "import mq3.vm.cgame_collision_cache as replayCache\n"
                            "import mq3.renderer.mark_fragments as replayMarks\n")
    text = replace_boundary(text, loop,
                            "  replayCache.enableTelemetry(state.context.cgameQueryMemo)\n"
                            "  replayMarks.enableTelemetry(state.context.markGeometry)\n" + loop)
    text = replace_boundary(text,
                            "    if uiFullscreen then\n      reset=match.beginRendererFrame(state);",
                            "    replayCache.beginFrame(state.context.cgameQueryMemo)\n"
                            "    replayMarks.beginFrame(state.context.markGeometry)\n"
                            "    if uiFullscreen then\n      reset=match.beginRendererFrame(state);")
    anchor = "    afterCgame=window.milliseconds();cgameMs=cgameMs+afterCgame-afterGame\n"
    report = ("    if frames+1>=" + str(max(1, frame - 5)) + " and frames+1<=" +
              str(frame + 5) + " then\n"
              "      replayCacheFrame=replayCache.frameStats(state.context.cgameQueryMemo)\n"
              "      replayMarkFrame=replayMarks.frameStats(state.context.markGeometry)\n"
              "      print \"CG_CACHE frame=\"+str(frames+1)+\" trace_hits=\"+str(replayCacheFrame.traceHits)+\" trace_misses=\"+str(replayCacheFrame.traceMisses)+\" trace_evictions=\"+str(replayCacheFrame.traceEvictions)+\" trace_bypass_model=\"+str(replayCacheFrame.traceBypassModel)+\" trace_bypass_alias=\"+str(replayCacheFrame.traceBypassAlias)+\" trace_bypass_world=\"+str(replayCacheFrame.traceBypassWorld)+\" mark_hits=\"+str(replayCacheFrame.markHits)+\" mark_misses=\"+str(replayCacheFrame.markMisses)+\" mark_evictions=\"+str(replayCacheFrame.markEvictions)+\" mark_bypass_invalid=\"+str(replayCacheFrame.markBypassInvalid)+\" mark_bypass_alias=\"+str(replayCacheFrame.markBypassAlias)+\" mark_bypass_world=\"+str(replayCacheFrame.markBypassWorld)+\" mark_too_large=\"+str(replayCacheFrame.markTooLarge)+\" invalidations=\"+str(replayCacheFrame.invalidations)\n"
              "      print \"CG_MARK frame=\"+str(frames+1)+\" projections=\"+str(replayMarkFrame.projections)+\" candidate_surfaces=\"+str(replayMarkFrame.candidateSurfaces)+\" triangle_candidates=\"+str(replayMarkFrame.triangleCandidates)+\" tested_triangles=\"+str(replayMarkFrame.testedTriangles)+\" geometry_hits=\"+str(replayMarkFrame.geometryHits)+\" geometry_misses=\"+str(replayMarkFrame.geometryMisses)+\" batch_hits=\"+str(replayMarkFrame.batchHits)+\" face_hits=\"+str(replayMarkFrame.faceHits)+\" face_misses=\"+str(replayMarkFrame.faceMisses)\n"
              "    end if\n")
    return replace_boundary(text, anchor, anchor + report)


def add_worker_profile(text: str, finish: str) -> str:
    """Record queue, execution and join timing for the local server worker."""
    setup = """  if serverWorker!=void then replayWorkerTiming=localServerWorker.setTiming(serverWorker,true);if replayWorkerTiming is error then return replayWorkerTiming end if end if
  replayWorkerQueue=array(maxFrames,0);replayWorkerRun=array(maxFrames,0)
  replayWorkerJoin=array(maxFrames,0);replayWorkerRemaining=array(maxFrames,0)
  replayWorkerTicks=array(maxFrames,0)
  replayWorkerBots=array(maxFrames,0);replayWorkerServer=array(maxFrames,0)
  replayWorkerSnapshot=array(maxFrames,0);replayWorkerThink=array(maxFrames,0)
"""
    text = replace_boundary(text, "  defer localServerWorker.close(serverWorker)\n",
                            "  defer localServerWorker.close(serverWorker)\n" + setup)
    after = "      workerWaitMs=workerWaitMs+window.milliseconds()-waitStartedAt\n"
    sample = """      if completed!=void then
        replayWorkerQueue[frames]=completed.startedAt-completed.queuedAt
        replayWorkerRun[frames]=completed.finishedAt-completed.startedAt
        replayWorkerJoin[frames]=completed.joinedAt-completed.joinStartedAt
        replayWorkerRemaining[frames]=completed.finishedAt-completed.joinStartedAt
        replayWorkerTicks[frames]=completed.ticks
        replayWorkerBots[frames]=completed.botMs
        replayWorkerServer[frames]=completed.serverTickMs
        replayWorkerSnapshot[frames]=completed.snapshotMs
        replayWorkerThink[frames]=completed.clientThinkMs
      end if
"""
    text = replace_boundary(text, after, after + sample)
    report = """  for replayWorkerIndex=0 to frames-1
    print "WORKER_FRAME frame="+str(replayWorkerIndex+1)+" queue_ms="+str(replayWorkerQueue[replayWorkerIndex])+" run_ms="+str(replayWorkerRun[replayWorkerIndex])+" join_ms="+str(replayWorkerJoin[replayWorkerIndex])+" remaining_ms="+str(replayWorkerRemaining[replayWorkerIndex])+" ticks="+str(replayWorkerTicks[replayWorkerIndex])+" bots_ms="+str(replayWorkerBots[replayWorkerIndex])+" server_ms="+str(replayWorkerServer[replayWorkerIndex])+" snapshot_ms="+str(replayWorkerSnapshot[replayWorkerIndex])+" think_ms="+str(replayWorkerThink[replayWorkerIndex])
  end for
"""
    return replace_boundary(text, finish, report + finish)


def add_qvm_profile(text: str, loop: str, finish: str, slow: str, profile_frame: int, profile_min_ms: int) -> str:
    declaration = ('extern function replayQvmProfileFrame(frame as i32,workMs as i32,minimumWorkMs as i32) '
                   'from "miniquake3_qvm.dll" symbol "mq3_qvm_profile_frame" returns i32\n\n')
    text = replace_boundary(text, "function fail(message)", declaration + "function fail(message)")
    text = replace_boundary(text, loop, "  replayProfiled=replayQvmProfileFrame(0,0,0)\n" + loop)
    threshold = f"    replayProfileMinimum={profile_min_ms};if frames=={profile_frame} then replayProfileMinimum=0 end if\n"
    frame = "    replayProfiled=replayQvmProfileFrame(frames,elapsedFrameMs,replayProfileMinimum)\n"
    text = replace_boundary(text, slow, threshold + frame + slow)
    return replace_boundary(text, finish, finish + "  replayProfiled=replayQvmProfileFrame(-1,0,0)\n")


def generate_worker_profile(out: Path, source: Path) -> Path:
    """Profile the game VM on its actual worker thread in diagnostic builds."""
    text = source.read_text(encoding="utf-8")
    text = replace_boundary(text, "import mq3.platform.playable_window as window\n",
                            'import mq3.platform.playable_window as window\n'
                            'extern function replayQvmProfileFrame(frame as i32,workMs as i32,minimumWorkMs as i32) '
                            'from "miniquake3_qvm.dll" symbol "mq3_qvm_profile_frame" returns i32\n')
    text = replace_boundary(text, "  runBots\n  queuedAt\nend struct\n",
                            "  runBots\n  queuedAt\n  profileFrame\nend struct\n")
    text = replace_boundary(text, "function run(task)\n",
                            "function run(task)\n  replayProfiled=replayQvmProfileFrame(0,0,0);profileStarted=window.milliseconds()\n")
    text = replace_boundary(text,
                            "  return Result(simulationTime,task.ticks,snapshotNumber,snapshotServerTime,task.queuedAt,startedAt,finishedAt,-1,-1,botMs,serverTickMs,snapshotMs,clientThinkMs)\n",
                            "  replayProfiled=replayQvmProfileFrame(task.profileFrame,window.milliseconds()-profileStarted,12)\n"
                            "  return Result(simulationTime,task.ticks,snapshotNumber,snapshotServerTime,task.queuedAt,startedAt,finishedAt,-1,-1,botMs,serverTickMs,snapshotMs,clientThinkMs)\n")
    text = replace_boundary(text, "function submit(worker,state,hostTime,simulationTime,ticks,hasUsercmd,runBots)\n",
                            "function submit(worker,state,hostTime,simulationTime,ticks,hasUsercmd,runBots,profileFrame)\n")
    text = replace_boundary(text, "Task(state,hostTime,simulationTime,ticks,hasUsercmd,runBots,queuedAt)",
                            "Task(state,hostTime,simulationTime,ticks,hasUsercmd,runBots,queuedAt,profileFrame)")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(text, encoding="utf-8")
    return out


def generate(out: Path, app: Path, trace_cpu: bool, trace_qvm: bool, profile_frame: int,
             profile_min_ms: int = 50, gc_frame_step: bool = False,
             present_profile: bool = False, swap_override: bool = False,
             no_gc_stats: bool = False, cache_profile_frame: int = 0,
             worker_profile: bool = False, gc_lock_profile: bool = False,
             snapshot_phases: bool = False) -> Path:
    source = app.read_text(encoding="utf-8")
    if no_gc_stats and re.search(r"\bgc_stat\s*\(", source):
        raise RuntimeError("--no-gc-stats cannot replace gc_stat calls in the product source")
    video = "  if mode==void then mode=desktopVideo.open(state.context.cvars) end if"
    override = '''  replayWidth=cvar.variableIntegerValue(state.context.cvars,"mq3_regression_width")
  replayHeight=cvar.variableIntegerValue(state.context.cvars,"mq3_regression_height")
  if replayWidth>=160 and replayHeight>=120 then
    cvar.set2(state.context.cvars,"r_mode","-1",true)
    cvar.set2(state.context.cvars,"r_customwidth",str(replayWidth),true)
    cvar.set2(state.context.cvars,"r_customheight",str(replayHeight),true)
  end if
'''
    if swap_override:
        override += '''  replaySwapSetting=replayProcess.environment("MQ3_REPLAY_SWAP_INTERVAL")
  if replaySwapSetting!=void then cvar.set2(state.context.cvars,"r_swapInterval",replaySwapSetting,true) end if
'''
    source = replace_boundary(source, video, override + video)
    before = "    inputCommands.execute(state.context.commandState)\n"
    after = "    window.present();renderMs=renderMs+window.milliseconds()-afterBatch;frames=frames+1\n"
    if source.count(before) != 1 or source.count(after) != 1:
        raise RuntimeError("Productive input/present boundaries changed; review replay insertion")
    text = source.replace("package mq3.client.qvm_preview_app", "package mq3.tests.controls_render_app")
    if swap_override:
        text = replace_boundary(text, "package mq3.tests.controls_render_app\n",
                                "package mq3.tests.controls_render_app\nimport std.process as replayProcess\n")
    text = text.replace(before, REPLAY_INPUT + before).replace(after, after + REPLAY_PRESENT)
    if gc_frame_step:
        gc_frame = '''    window.present()
    if replayGcBudget>=0 then replayGcPaced=gc_frame_step(replayGcBudget);if not replayGcPaced then return fail("frame-paced GC unavailable") end if end if
    renderMs=renderMs+window.milliseconds()-afterBatch;frames=frames+1
'''
        text = replace_boundary(text, after, gc_frame)
    batch_done = "    afterBatch=window.milliseconds();textureUploadMs=textureUploadMs+afterBatch-afterSoundApply;batchMs=batchMs+afterBatch-afterGeometry\n"
    text = replace_boundary(text, batch_done, batch_done + "    replayRenderedSnapshotTime=state.context.latestSnapshot.serverTime\n")
    slow = "    if elapsedFrameMs>maximumFrameMs then maximumFrameMs=elapsedFrameMs end if\n"
    if text.count(slow) != 1:
        raise RuntimeError("Productive work-time boundary changed; review slow-frame diagnostics")
    text = text.replace(slow, REPLAY_SLOW + slow)
    loop = "  while not window.shouldClose() and not quitRequested and (maxFrames<0 or frames<maxFrames)\n"
    assert text.count(loop) == 1
    text = text.replace(loop, "  replayPausedTime=-1;replayPositionChanges=0;replayCameraChanges=0;replayInterpolatedFrames=0;replayLagMinimum=999999;replayLagMaximum=-999999;replayLastCamera=void;replayAttackCommands=0;replayAmmoDecreases=0;replayLastPosition=state.context.latestSnapshot.playerState.origin;replayLastAmmo=state.context.latestSnapshot.playerState.ammo[2]\n" + loop)
    if gc_frame_step:
        text = replace_boundary(text, loop, '  replayGcBudget=cvar.variableIntegerValue(state.context.cvars,"mq3_regression_gc_budget_us")\n' + loop)
    finish = "  loopElapsedMs=frameTiming.elapsed(realStart,window.milliseconds())\n"
    assert text.count(finish) == 1
    text = text.replace(finish, '  print "REPLAY movement positions="+str(replayPositionChanges)+" attacks="+str(replayAttackCommands)+" ammoDecreases="+str(replayAmmoDecreases)+" cameraChanges="+str(replayCameraChanges)+" interpolationFrames="+str(replayInterpolatedFrames)+" lagMin="+str(replayLagMinimum)+" lagMax="+str(replayLagMaximum)+" bots="+str(state.context.botAllocations)+" routeBuilds="+str(state.context.aasRouteCache.weightedBuilds)+" routeFallbacks="+str(state.context.aasRouteCache.weightedFallbacks)\n' + finish)
    if gc_frame_step:
        text = replace_boundary(text, finish, '  if replayGcBudget>=0 then replayGcPaced=gc_frame_step(0) end if\n' + finish)
    gc_stats = '    if frames==16 or frames%500==0 then print "REPLAY_GC frame="+str(frames)+" started="+str(gc_stat(0))+" completed="+str(gc_stat(16))+" phase="+str(gc_stat(17))+" pause_ticks="+str(gc_stat(18))+" max_pause_ticks="+str(gc_stat(19))+" heap_used="+str(heap_bytes_used())+" heap_committed="+str(heap_bytes_committed()) end if\n'
    text = replace_boundary(text, REPLAY_PRESENT, REPLAY_PRESENT + gc_stats)
    step = "    serverTime=hostTime;if not wasPaused then serverTime=serverTime+frameMsec end if\n"
    text = replace_boundary(text, loop, '  replayFixedStep=cvar.variableIntegerValue(state.context.cvars,"mq3_regression_fixed_step")\n' + loop)
    text = replace_boundary(text, step, "    if replayFixedStep>0 then frameMsec=replayFixedStep end if\n" + step)
    if trace_cpu:
        text = add_cpu_profile(text, loop, finish, slow, profile_min_ms)
    if trace_qvm:
        text = add_qvm_profile(text, loop, finish, slow, profile_frame, profile_min_ms)
        text = replace_boundary(text,
                                "localServerWorker.submit(serverWorker,state,serverTime,simulationTime,steps,created!=void,not paused)",
                                "localServerWorker.submit(serverWorker,state,serverTime,simulationTime,steps,created!=void,not paused,frames+1)")
    if cache_profile_frame:
        text = add_cache_profile(text, loop, cache_profile_frame)
    if worker_profile:
        text = add_worker_profile(text, finish)
    if present_profile:
        text = add_present_profile(text, loop, finish, gc_lock_profile, snapshot_phases)
    if no_gc_stats:
        # A/B isolation: any gc_stat reference enables compiler-side GC
        # diagnostics, including a full free-bin scan at cycle completion.
        text = re.sub(r"\bgc_stat\(\s*\d+\s*\)", "0", text)
        if re.search(r"\bgc_stat\s*\(", text):
            raise RuntimeError("--no-gc-stats left an unhandled gc_stat call")
    target = out / "modules/mq3/tests/controls_render_app.ml"
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text, encoding="utf-8", newline="\n")
    return target


def archive_path(data_root: Path) -> Path:
    for relative in ("baseq3/pak0.pk3", "pak0.pk3", "Quake3/baseq3/pak0.pk3"):
        path = data_root / relative
        if path.is_file():
            return path.resolve()
    raise RuntimeError("Retail pak0.pk3 missing: " + str(data_root))


def present_summary(log: str, spike_ms: float) -> tuple[dict, list[str]]:
    frequency = re.search(r"^PRESENT_FREQUENCY ticks_per_second=(\d+)$", log, re.MULTILINE)
    lines = [line for line in log.splitlines() if line.startswith("PRESENT_FRAME ")]
    rows = [{key: int(value) for key, value in
             (field.split("=", 1) for field in line.split()[1:])} for line in lines]
    if not frequency or not rows:
        return {}, lines
    ordered = sorted(row["interval_us"] for row in rows)

    def percentile(percent: int) -> float:
        index = max(0, (len(ordered) * percent + 99) // 100 - 1)
        return ordered[index] / 1000.0

    threshold_us = int(spike_ms * 1000)
    spikes = [row for row in rows if row["interval_us"] >= threshold_us]
    rate = int(frequency.group(1))
    summary = {
        "count": len(rows), "qpc_hz": rate, "p50_ms": percentile(50),
        "p95_ms": percentile(95), "p99_ms": percentile(99),
        "max_ms": ordered[-1] / 1000.0, "spike_threshold_ms": spike_ms,
        "spike_count": len(spikes),
        "top_spikes": [dict(row, gc_pause_ms=round(row["gc_pause_ticks"] * 1000.0 / rate, 3))
                       for row in sorted(spikes, key=lambda row: row["interval_us"], reverse=True)[:12]],
    }
    return summary, lines


def gc_lock_summary(log: str) -> dict:
    """Align the compiler's bounded QPC outlier rings with presentation intervals."""
    frequency = re.search(r"^GC_LOCK_FREQUENCY qpc_hz=(\d+)$", log, re.MULTILINE)
    if not frequency or int(frequency[1]) <= 0:
        return {}
    hz = int(frequency[1])
    presents = [{key: int(value) for key, value in
                 (field.split("=", 1) for field in line.split()[1:])
                 if key in ("frame", "qpc_tick", "interval_us")}
                for line in log.splitlines() if line.startswith("PRESENT_FRAME ")]
    presents = [row for row in presents if "qpc_tick" in row]
    ticks = [row["qpc_tick"] for row in presents]

    def frame_for(end_tick: int) -> dict | None:
        slot = bisect_left(ticks, end_tick)
        if 0 < slot < len(ticks) and end_tick > ticks[slot - 1]:
            row = presents[slot]
            return {"frame": row["frame"], "present_interval_ms": row["interval_us"] / 1000.0}
        return None

    categories = {}
    for line in log.splitlines():
        if not line.startswith("GC_LOCK_CATEGORY "):
            continue
        fields = dict(field.split("=", 1) for field in line.split()[1:])
        name = fields.pop("name")
        row = {key: int(value) for key, value in fields.items()}
        row["total_ms"] = row["total_ticks"] * 1000.0 / hz
        row["max_ms"] = row["max_ticks"] * 1000.0 / hz
        row["max_present"] = frame_for(row["max_end_qpc"])
        categories[name] = row
    events = []
    for line in log.splitlines():
        if not line.startswith("GC_LOCK_EVENT "):
            continue
        fields = dict(field.split("=", 1) for field in line.split()[1:])
        row = {"name": fields["name"], "slot": int(fields["slot"]),
               "duration_ticks": int(fields["duration_ticks"]),
               "end_qpc": int(fields["end_qpc"])}
        row["duration_ms"] = row["duration_ticks"] * 1000.0 / hz
        row["present"] = frame_for(row["end_qpc"])
        events.append(row)
    if len(categories) not in (5, 8) or len(presents) < 1:
        return {}
    return {"qpc_hz": hz, "categories": categories, "slow_events": events}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data-root", type=Path, required=True)
    parser.add_argument("--mode", choices=("controls", "moving", "fog"), default="controls")
    parser.add_argument("--frames", type=int, default=120)
    parser.add_argument("--map", choices=("q3dm0", "q3dm1", "q3dm4"), default="q3dm1")
    parser.add_argument("--singleplayer", action="store_true", help="Spawn the original arena bot")
    parser.add_argument("--bots", type=int, choices=(0, 1, 2, 3), default=0,
                        help="Spawn this many named bots through the original addbot command")
    parser.add_argument("--width", type=int, default=1280)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--max-work-ms", type=float, help="Optional latency acceptance for a moving replay")
    parser.add_argument("--published-compiler", action="store_true", help="Use the verified published compiler package")
    parser.add_argument("--compiler-root", type=Path,
                        help="Use an unpacked compiler package root with mlc.exe and std/")
    parser.add_argument("--gc-frame-step", action="store_true",
                        help="Insert the optional gc_frame_step call after present (requires MiniLang 1.3.15+)")
    parser.add_argument("--gc-frame-budget-us", type=int, default=-1,
                        help="Runtime collector grant per frame; -1 skips the call")
    parser.add_argument("--fixed-step-ms", type=int, default=0,
                        help="Use a fixed simulation step for reproducible movement/combat")
    parser.add_argument("--cpu-profile", action="store_true",
                        help="Sample main-thread cycles by phase and print slow-frame breakdowns")
    parser.add_argument("--no-gc-stats", action="store_true",
                        help="Omit all gc_stat calls from replay; gc_stat-derived log fields become zero placeholders")
    parser.add_argument("--gc-lock-profile", action="store_true",
                        help="Opt-in 1.3.18 QPC lock profile without gc_stat; requires --present-profile and --no-gc-stats")
    parser.add_argument("--gc-snapshot-phases", action="store_true",
                        help="Read the 1.3.19+ snapshot phase counters from a published or explicit compiler")
    parser.add_argument("--gc-limit", choices=("128m", "256m", "384m", "512m"),
                        help="Diagnostic compiler GC limit override (default: published playable setting)")
    parser.add_argument("--present-profile", action="store_true",
                        help="Record QPC intervals between productive SwapBuffers calls and aligned phase counters")
    parser.add_argument("--present-spike-ms", type=float, default=25.0,
                        help="Threshold for reporting long presentation intervals (default: 25 ms)")
    parser.add_argument("--swap-interval", type=int, choices=(0, 1),
                        help="Override r_swapInterval through a test-only environment variable")
    parser.add_argument("--qvm-profile", action="store_true",
                        help="Measure each VM entry and trap during the playable loop")
    parser.add_argument("--profile-min-ms", type=int, default=50,
                        help="Minimum frame time for detailed CPU and QVM diagnostics (default: 50 ms)")
    parser.add_argument("--profile-frame", type=int, default=0,
                        help="Also capture this frame in --qvm-profile regardless of its duration")
    parser.add_argument("--cache-profile-frame", type=int, default=0,
                        help="Log CGame collision cache hit, miss and bypass counts within five frames of this frame")
    parser.add_argument("--worker-profile", action="store_true",
                        help="Record queue, run and join times of the local server worker")
    parser.add_argument("--source-root", type=Path, default=ROOT / "src",
                        help="Use a frozen MiniLang source tree for an A/B baseline")
    parser.add_argument("--native-dir", type=Path, help="Use a frozen directory of the Windows DLLs for an A/B baseline")
    parser.add_argument("--label", help="Keep build and logs separate under this label")
    args = parser.parse_args()
    if not 0 <= args.fixed_step_ms <= 50:
        parser.error("--fixed-step-ms must be between 0 and 50")
    if args.label and not re.fullmatch(r"[a-zA-Z0-9_-]+", args.label):
        parser.error("--label must contain only letters, digits, hyphens or underscores")
    if args.profile_min_ms < 1:
        parser.error("--profile-min-ms must be positive")
    if args.present_spike_ms <= 0:
        parser.error("--present-spike-ms must be positive")
    if args.profile_frame and (not args.qvm_profile or not 1 <= args.profile_frame <= args.frames):
        parser.error("--profile-frame requires --qvm-profile and a frame within the replay")
    if args.cache_profile_frame and not 1 <= args.cache_profile_frame <= args.frames:
        parser.error("--cache-profile-frame must be within the replay")
    if args.gc_frame_budget_us < -1 or args.gc_frame_budget_us > 1000000:
        parser.error("--gc-frame-budget-us must be between -1 and 1000000")
    if args.gc_frame_budget_us >= 0 and not args.gc_frame_step:
        parser.error("--gc-frame-budget-us requires --gc-frame-step")
    if args.gc_frame_step and not args.compiler_root:
        parser.error("--gc-frame-step requires an explicit 1.3.15+ compiler root")
    if args.gc_lock_profile and (not args.present_profile or not args.no_gc_stats or
                                 not (args.published_compiler or args.compiler_root)):
        parser.error("--gc-lock-profile requires --present-profile, --no-gc-stats and a published or explicit 1.3.18+ compiler")
    if args.gc_snapshot_phases and (not args.gc_lock_profile or
                                    not (args.published_compiler or args.compiler_root)):
        parser.error("--gc-snapshot-phases requires --gc-lock-profile and a published or explicit 1.3.19+ compiler")
    if args.frames < 20:
        raise RuntimeError("Replay needs at least 20 frames")
    out = ROOT / "build/reference/controls_render_replay"
    if args.label:
        out /= args.label
    out.mkdir(parents=True, exist_ok=True)
    source_root = args.source_root.resolve()
    stale_worker_overlay = out / "modules/mq3/client/local_server_worker.ml"
    stale_worker_overlay.unlink(missing_ok=True)
    if args.qvm_profile:
        # The compiler rejects duplicate package paths across -I roots. Keep
        # the worker instrumentation in a complete, isolated source copy.
        profiled_root = out / (args.label or "qvm_profile") / "profile_src"
        shutil.copytree(source_root, profiled_root, dirs_exist_ok=True)
        source_root = profiled_root.resolve()
        generate_worker_profile(source_root / "mq3/client/local_server_worker.ml",
                                source_root / "mq3/client/local_server_worker.ml")
    app = source_root / "mq3/client/qvm_preview_app.ml"
    generated = generate(out, app, args.cpu_profile, args.qvm_profile, args.profile_frame,
                         args.profile_min_ms, args.gc_frame_step,
                         args.present_profile, args.swap_interval is not None,
                         args.no_gc_stats, args.cache_profile_frame,
                         args.worker_profile, args.gc_lock_profile, args.gc_snapshot_phases)
    worker_profile = source_root / "mq3/client/local_server_worker.ml"
    app_hash = sha(app)
    qvms = ROOT / "build/reference/qvms"
    if not all((qvms / name).is_file() for name in ("ui.qvm", "qagame.qvm", "cgame.qvm")):
        raise RuntimeError("Build unchanged original QVMs first")
    native_dir = args.native_dir.resolve() if args.native_dir else ROOT / "build"
    if not args.native_dir:
        with native_build_lock(native_dir):
            build_native(native_dir, msvc_env("x64"))
    published_compiler = args.published_compiler or args.compiler_root is not None or os.environ.get("MQ3_BUILD_TOOLCHAIN") == "release"
    runtime_flags = PLAYABLE_RUNTIME_FLAGS if published_compiler else TEST_RUNTIME_FLAGS
    if args.gc_limit:
        runtime_flags = list(runtime_flags)
        runtime_flags[runtime_flags.index("--gc-limit") + 1] = args.gc_limit
        runtime_flags = tuple(runtime_flags)
    if args.gc_lock_profile:
        runtime_flags = (*runtime_flags, "--gc-lock-profile")
    exe = native_dir / ("controls_render_replay" + ("_" + args.label if args.label else "") + ".exe")
    stamp = exe.with_suffix(".inputs.json")
    compiler_lock = build_file_lock(ROOT / "build/release-build.lock") if published_compiler and not args.compiler_root else nullcontext()
    with compiler_lock, build_file_lock(exe.with_suffix(".build.lock")):
        library_root = ROOT / "artifacts/toolchain"
        compiler = library_root / "build/mlc_win64.exe"
        if args.compiler_root:
            library_root = args.compiler_root.resolve()
            compilers = [path for path in library_root.iterdir() if path.name in ("mlc.exe", "mlc_win64.exe")]
            if len(compilers) != 1 or not (library_root / "std/fs.ml").is_file():
                raise RuntimeError("Compiler root must contain exactly one compiler and std/fs.ml")
            compiler = compilers[0]
        elif published_compiler:
            compiler, library_root = prepare_compiler()

        def build_inputs():
            inputs = minilang_inputs(ROOT / "tests/ingame_controls_render_probe.ml", compiler)
            if source_root != ROOT / "src":
                entry = ROOT / "tests/ingame_controls_render_probe.ml"
                inputs["sources"] = {f"src/{path.relative_to(source_root).as_posix()}": sha(path)
                                     for path in source_root.rglob("*.ml")}
                inputs["sources"][entry.relative_to(ROOT).as_posix()] = sha(entry)
            inputs["generated_app"] = sha(generated)
            inputs["generated_worker_profile"] = sha(worker_profile) if args.qvm_profile else None
            inputs["replay_generator"] = sha(Path(__file__))
            inputs["library_root"] = str(library_root)
            inputs["extra_include"] = (out / "modules").relative_to(ROOT).as_posix()
            inputs["runtime_flags"] = list(runtime_flags)
            return inputs

        inputs = build_inputs()
        if not valid_minilang_cache(exe, stamp, inputs):
            run([compiler, ROOT / "tests/ingame_controls_render_probe.ml", exe,
                 "-I", out / "modules", "-I", source_root, "-I", library_root,
                 *runtime_flags],
                ROOT / "build", log=out / "compile.log", timeout=900)
            if build_inputs() != inputs:
                raise RuntimeError("Replay compiler sources changed during build; rerun on frozen source")
            stamp.write_text(json.dumps({"inputs": inputs, "binary": sha(exe)}, indent=2) + "\n", encoding="utf-8")
    if sha(app) != app_hash:
        raise RuntimeError("Productive app changed during replay build; rerun on frozen source")
    archive = archive_path(args.data_root.resolve())
    env = os.environ.copy()
    env["MQ3_RENDERER"] = "hardware"
    if args.swap_interval is not None:
        env["MQ3_REPLAY_SWAP_INTERVAL"] = str(args.swap_interval)
    report_suffix = f"_vsync{args.swap_interval}" if args.present_profile and args.swap_interval is not None else ""
    log_path = out / (args.mode + report_suffix + ".log")
    qvm_path = out / (args.mode + ".qvm-profile.log")
    if args.qvm_profile:
        qvm_path.unlink(missing_ok=True)
        env["MQ3_QVM_PROFILE"] = "frame"
        env["MQ3_QVM_PROFILE_FILE"] = str(qvm_path)
    with log_path.open("w", encoding="utf-8") as trace:
        result = subprocess.run([str(exe), str(archive), str(qvms), args.mode, str(args.frames), args.map, str(int(args.singleplayer)), str(args.fixed_step_ms), str(args.bots), str(args.width), str(args.height), str(args.gc_frame_budget_us)],
                                cwd=native_dir, env=env, stdout=trace, stderr=subprocess.STDOUT, timeout=900)
    log = log_path.read_text(encoding="utf-8", errors="replace")
    presentation, present_lines = present_summary(log, args.present_spike_ms) if args.present_profile else ({}, [])
    gc_lock = gc_lock_summary(log) if args.gc_lock_profile else {}
    passed = (result.returncode == 0 and "REPLAY presented frame=16" in log and
              re.search(r"QVM preview: .*frames=" + str(args.frames) + r"(?: |$)", log, re.MULTILINE) is not None
              and "Error occured:" not in log)
    timing = re.search(r"QVM loop profile: elapsed=(\S+)ms fps=(\S+)"
                       r" workP50=(\S+)ms workP95=(\S+)ms workP99=(\S+)ms workMax=(\S+)ms", log)
    timing_names = ("elapsed_ms", "fps", "p50_ms", "p95_ms", "p99_ms", "max_ms")
    metrics = {name: value if value.startswith(">=") else float(value)
               for name, value in zip(timing_names, timing.groups())} if timing else {}
    work_max_ms = metrics.get("max_ms")
    cpu_line = re.search(r"^CPU_MEAN cycles_per_frame (.+)$", log, re.MULTILINE)
    cpu_means = dict(item.split("=") for item in cpu_line[1].split()) if cpu_line else {}
    if args.cpu_profile:
        passed = passed and bool(cpu_means)
    if args.present_profile:
        passed = passed and presentation.get("count") == args.frames - 1
    if args.gc_lock_profile:
        passed = passed and gc_lock.get("qpc_hz") == presentation.get("qpc_hz")
        passed = passed and len(gc_lock.get("categories", {})) == (8 if args.gc_snapshot_phases else 5)
    if args.cache_profile_frame:
        passed = (passed and f"CG_CACHE frame={args.cache_profile_frame} " in log
                  and f"CG_MARK frame={args.cache_profile_frame} " in log)
    if args.worker_profile:
        passed = passed and f"WORKER_FRAME frame={args.frames} " in log
    if args.qvm_profile:
        qvm_trace = qvm_path.read_text(encoding="utf-8") if qvm_path.is_file() else ""
        passed = passed and "[qvm-entry] frame=-1 " in qvm_trace
        if args.profile_frame:
            passed = passed and f"[qvm-entry] frame={args.profile_frame} " in qvm_trace
    latency_passed = args.max_work_ms is None or (work_max_ms is not None and work_max_ms <= args.max_work_ms)
    passed = passed and latency_passed
    if args.mode == "controls":
        passed = passed and "REPLAY Controls3D " in log
    if args.mode == "moving":
        movement = re.search(r"REPLAY movement positions=(\d+) attacks=(\d+) ammoDecreases=(\d+)", log)
        passed = passed and movement is not None and all(int(value) > 0 for value in movement.groups()[:2]) and (args.map == "q3dm4" or int(movement.group(3)) > 0)
    report = {"passed": passed, "mode": args.mode, "map": args.map, "singleplayer": args.singleplayer, "bots": args.bots, "width": args.width, "height": args.height, "frames": args.frames,
              "fixed_step_ms": args.fixed_step_ms, "cpu_profile": args.cpu_profile,
              "no_gc_stats": args.no_gc_stats,
              "gc_stats_fields": "zero_placeholders" if args.no_gc_stats else "measured",
              "present_profile": args.present_profile, "present_intervals": presentation,
              "swap_interval": args.swap_interval,
              "gc_frame_step": args.gc_frame_step, "gc_frame_budget_us": args.gc_frame_budget_us,
              "gc_lock_profile": args.gc_lock_profile, "gc_lock": gc_lock,
              "gc_limit": args.gc_limit or runtime_flags[runtime_flags.index("--gc-limit") + 1],
              "qvm_profile": args.qvm_profile, "profile_frame": args.profile_frame, "profile_min_ms": args.profile_min_ms,
              "cache_profile_frame": args.cache_profile_frame,
              "worker_profile": args.worker_profile,
              "qvm_log_sha256": sha(qvm_path) if args.qvm_profile and qvm_path.is_file() else None,
              "frame_timing": metrics, "main_thread_cycles": {key: float(value) for key, value in cpu_means.items() if key != "present_wall_ms"},
              "present_wall_ms": float(cpu_means["present_wall_ms"]) if cpu_means else None,
              "scope": "Exact productive game loop with test-only original event replay, real Retail original UI/Cgame/qagame, geometry/material preparation, native texture upload and hardware rendering.",
              "sources": {"src/mq3/client/qvm_preview_app.ml": app_hash,
                          "generated_app": sha(generated), "test_entry": sha(ROOT / "tests/ingame_controls_render_probe.ml"),
                          "executable": sha(exe),
                          **{name: sha(native_dir / name) for name in ("playable_window.dll", "miniquake3_qvm.dll", "miniquake3_abi.dll")},
                          **{name: sha(qvms / name) for name in ("ui.qvm", "qagame.qvm", "cgame.qvm")},
                          "compile_inputs": sha(stamp),
                          "pak0.pk3": sha(archive)},
              "returncode": result.returncode, "log_sha256": sha(log_path),
              "latency_limit_ms": args.max_work_ms, "measured_work_max_ms": work_max_ms,
              "latency_passed": latency_passed}
    (out / (args.mode + report_suffix + ".json")).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    if args.present_profile:
        print("\n".join(line for line in log.splitlines() if not line.startswith("PRESENT_FRAME ")))
        print("PRESENT_SUMMARY " + json.dumps(presentation, sort_keys=True))
    else:
        print(log)
    if not passed:
        raise RuntimeError("Productive native replay failed; see " + str(log_path))
    print("PASS: " + args.mode + " productive native render replay frames=" + str(args.frames))


if __name__ == "__main__":
    main()
