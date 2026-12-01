// Measure the steady-state cost of checking 250 retained mark fragments per frame.
import mq3.renderer.cosmetic_poly_budget as budget
import mq3.renderer.scene_queue as scene
import std.time as time

function main(args)
  names=["gfx/damage/bullet_mrk"];kinds=["shader"]
  polys=array(250,void)
  for index=0 to 249
    x=index*2.0
    color=[255,255,255,255]
    polys[index]=scene.Poly(1,[scene.PolyVert([x,0.0,0.0],[0.0,0.0],color),scene.PolyVert([x+1.0,0.0,0.0],[1.0,0.0],color),scene.PolyVert([x,1.0,0.0],[0.0,1.0],color)],0)
  end for
  state=budget.create(512,12)
  for frame=0 to 2 budget.beginFrame(state);ignored=budget.filterPolys(state,polys,names,kinds) end for
  started=time.ticks();count=0
  for frame=0 to 9999 budget.beginFrame(state);count=count+len(budget.filterPolys(state,polys,names,kinds)) end for
  filteredMs=time.ticks()-started
  empty=budget.create(512,12);started=time.ticks()
  for frame=0 to 9999 budget.beginFrame(empty);count=count+len(polys) end for
  emptyMs=time.ticks()-started
  print "cosmetic bench filtered_ms="+str(filteredMs)+" empty_ms="+str(emptyMs)+" polygons_per_frame=250 frames=10000 count="+str(count)
  return 0
end function
