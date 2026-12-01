// SPDX-License-Identifier: GPL-2.0-or-later
// Presentation-only frame budget for persistent BaseQ3 impact marks. The QVM
// still builds every mark and receives every syscall result in the same frame.
package mq3.renderer.cosmetic_poly_budget

import std.ds.list as lists
import mq3.renderer.md3_cache_index as cacheIndex

// Original cg_marks.c retains these marks and submits them on every frame.
// Its temporary player shadow uses a different shader and passes through.
const MAX_DELAY_FRAMES=2
const ENTRY_TTL_FRAMES=8

struct Entry
  hash
  poly
  firstFrame
  lastSeenFrame
  admitted
  decisionFrame
  drawThisFrame
end struct

struct State
  entries
  index
  maxEntries
  newPolysPerFrame
  residentCount
  nextSlot
  frame
  admittedThisFrame
  bypass
end struct

/// A full cache disables staging for this match rather than hiding or flickering marks.
function create(maxEntries,newPolysPerFrame)
  if maxEntries<1 or newPolysPerFrame<0 then return error(7677,"invalid cosmetic polygon budget") end if
  return State(array(maxEntries,void),cacheIndex.create(maxEntries),maxEntries,newPolysPerFrame,0,0,-1,0,false)
end function

function reset(state)
  for slot=0 to state.maxEntries-1 state.entries[slot]=void end for
  state.index=cacheIndex.create(state.maxEntries)
  state.residentCount=0;state.nextSlot=0;state.frame=-1;state.admittedThisFrame=0;state.bypass=false
  return void
end function

/// Call exactly once per displayed QVM frame, before filtering any views.
function beginFrame(state)
  state.frame=state.frame+1;state.admittedThisFrame=0
  for slot=0 to state.maxEntries-1
    entry=state.entries[slot]
    if entry!=void and state.frame-entry.lastSeenFrame>ENTRY_TTL_FRAMES then
      state.entries[slot]=void;state.residentCount=state.residentCount-1
    end if
  end for
  return state.frame
end function

function decorativeShader(poly,assetNames,kinds)
  handle=poly.hShader
  if handle<=0 or handle>len(assetNames) or handle>len(kinds) then return false end if
  kind=kinds[handle-1]
  if kind!="shader" and kind!="shaderNoMip" then return false end if
  name=assetNames[handle-1]
  return name=="gfx/damage/bullet_mrk" or name=="gfx/damage/burn_med_mrk" or name=="gfx/damage/hole_lg_mrk"
end function

// Fingerprint only stable geometry. CG_AddMarks changes modulate bytes while
// fading a mark, but preserves vertex positions and texture coordinates.
// A complete geometry comparison below resolves any hash collision.
function polyHash(poly)
  verts=poly.verts;count=len(verts)
  hash=cacheIndex.mix(2166136261,poly.hShader);hash=cacheIndex.mix(hash,poly.fogIndex);hash=cacheIndex.mix(hash,count)
  if count==0 then return hash end if
  first=verts[0];last=verts[count-1]
  for component=0 to 2
    hash=cacheIndex.mix(hash,cacheIndex.floatKey(first.xyz[component]))
    hash=cacheIndex.mix(hash,cacheIndex.floatKey(last.xyz[component]))
  end for
  hash=cacheIndex.mix(hash,cacheIndex.floatKey(first.st[0]))
  return cacheIndex.mix(hash,cacheIndex.floatKey(first.st[1]))
end function

function sameGeometry(left,right)
  if left.hShader!=right.hShader or left.fogIndex!=right.fogIndex or len(left.verts)!=len(right.verts) then return false end if
  for vertex=0 to len(left.verts)-1
    a=left.verts[vertex];b=right.verts[vertex]
    for component=0 to 2 if a.xyz[component]!=b.xyz[component] then return false end if end for
    for component=0 to 1 if a.st[component]!=b.st[component] then return false end if end for
  end for
  return true
end function

function findEntry(state,poly,hash)
  slot=cacheIndex.first(state.index,hash)
  while slot>=0
    entry=state.entries[slot]
    if entry!=void and entry.hash==hash and sameGeometry(entry.poly,poly) then return entry end if
    slot=cacheIndex.next(state.index,slot)
  end while
  return void
end function

function freeSlot(state)
  if state.residentCount>=state.maxEntries then return -1 end if
  for offset=0 to state.maxEntries-1
    slot=(state.nextSlot+offset)%state.maxEntries
    if state.entries[slot]==void then state.nextSlot=(slot+1)%state.maxEntries;return slot end if
  end for
  return -1
end function

function admit(state,entry)
  if entry.admitted then return true end if
  if entry.decisionFrame==state.frame then return entry.drawThisFrame end if
  draw=state.admittedThisFrame<state.newPolysPerFrame or state.frame-entry.firstFrame>=MAX_DELAY_FRAMES
  entry.decisionFrame=state.frame;entry.drawThisFrame=draw
  if draw then entry.admitted=true;state.admittedThisFrame=state.admittedThisFrame+1 end if
  return draw
end function

/// Return original polygon records in original order, except new whitelisted
/// mark fragments that await their budget. One decision is shared by all views.
/// Existing admitted marks and all other effects always pass through.
function filterPolys(state,polys,assetNames,kinds)
  if state.frame<0 or state.bypass or len(polys)==0 then return polys end if
  filtered=void
  for polyIndex=0 to len(polys)-1
    poly=polys[polyIndex];draw=true
    if decorativeShader(poly,assetNames,kinds) then
      hash=polyHash(poly);entry=findEntry(state,poly,hash)
      if entry==void then
        slot=freeSlot(state)
        if slot<0 then state.bypass=true;return polys
        else
          entry=Entry(hash,poly,state.frame,state.frame,false,-1,false)
          state.entries[slot]=entry;cacheIndex.store(state.index,slot,hash);state.residentCount=state.residentCount+1
        end if
      end if
      if entry!=void then entry.lastSeenFrame=state.frame;draw=admit(state,entry) end if
    end if
    if not draw and filtered==void then
      filtered=lists.List.withCapacity(len(polys))
      if polyIndex>0 then for preceding=0 to polyIndex-1 filtered.add(polys[preceding]) end for end if
    else if draw and filtered!=void then filtered.add(poly) end if
  end for
  if filtered==void then return polys end if
  return filtered.toArray()
end function
