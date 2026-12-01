import mq3.renderer.cosmetic_poly_budget as budget
import mq3.renderer.scene_queue as scene

function req(value,label) if not value then return error(7689,"cosmetic poly budget: "+label) end if;return 1 end function
function vert(x,y,alpha) return scene.PolyVert([x,y,0.0],[x,y],[255,255,255,alpha]) end function
function poly(handle,x,alpha) return scene.Poly(handle,[vert(x,0.0,alpha),vert(x+1.0,0.0,alpha),vert(x,1.0,alpha)],0) end function

function main(args)
  names=["gfx/damage/bullet_mrk","gfx/damage/burn_med_mrk","gfx/damage/hole_lg_mrk","markShadow","smokePuff","gfx/damage/bullet_mrk"]
  kinds=["shader","shader","shaderNoMip","shader","shader","model"]
  count=0;state=budget.create(8,1)
  bullet=poly(1,1.0,255);burn=poly(2,5.0,255);shadow=poly(4,9.0,255);smoke=poly(5,12.0,255)
  count=count+req(budget.filterPolys(state,[bullet,burn],names,kinds)==[bullet,burn],"disabled before beginFrame passes through")
  budget.beginFrame(state)
  first=budget.filterPolys(state,[bullet,burn,shadow,smoke],names,kinds)
  count=count+req(first==[bullet,shadow,smoke],"new mark budget leaves nonmarks and one-shot effects immediate")
  secondView=budget.filterPolys(state,[bullet,burn],names,kinds)
  count=count+req(secondView==[bullet] and state.admittedThisFrame==1,"shared decision does not consume second view budget")
  count=count+req(state.residentCount==2,"duplicate view stores each mark once")
  budget.beginFrame(state)
  faded=poly(1,1.0,80);third=poly(3,15.0,255)
  follow=budget.filterPolys(state,[faded,burn,third],names,kinds)
  count=count+req(follow==[faded,burn] and state.admittedThisFrame==1,"fade color does not change mark identity; queued mark enters next frame")
  count=count+req(follow[0]==faded and follow[0].verts[0].modulate[3]==80,"current QVM fade bytes are retained")
  count=count+req(budget.filterPolys(state,[burn,third],names,kinds)==[burn],"second view shares pending decision")
  budget.beginFrame(state)
  count=count+req(budget.filterPolys(state,[faded,burn,third],names,kinds)==[faded,burn,third],"previously admitted marks pass immediately")

  deadline=budget.create(4,0);mark=poly(1,30.0,255)
  budget.beginFrame(deadline);count=count+req(len(budget.filterPolys(deadline,[mark],names,kinds))==0,"first deferred frame")
  budget.beginFrame(deadline);count=count+req(len(budget.filterPolys(deadline,[mark],names,kinds))==0,"second deferred frame")
  budget.beginFrame(deadline);count=count+req(budget.filterPolys(deadline,[mark],names,kinds)==[mark],"two-frame deadline overrides budget")
  budget.beginFrame(deadline);count=count+req(budget.filterPolys(deadline,[mark],names,kinds)==[mark],"admitted mark never re-delays")

  oneShot=budget.create(4,0);budget.beginFrame(oneShot)
  mistyped=poly(6,40.0,255)
  count=count+req(budget.filterPolys(oneShot,[shadow,smoke,mistyped],names,kinds)==[shadow,smoke,mistyped],"temporary shadow, particle and mistyped handle pass through")
  budget.beginFrame(oneShot);count=count+req(len(budget.filterPolys(oneShot,[],names,kinds))==0,"one-shot effect is not replayed")
  count=count+req(oneShot.residentCount==0,"nonmarks do not occupy mark state")

  full=budget.create(1,0);budget.beginFrame(full)
  count=count+req(len(budget.filterPolys(full,[bullet],names,kinds))==0,"bounded state initially defers")
  count=count+req(budget.filterPolys(full,[burn],names,kinds)==[burn] and full.bypass,"full state falls back to original rendering")
  budget.beginFrame(full);count=count+req(budget.filterPolys(full,[bullet,burn],names,kinds)==[bullet,burn],"overflow never leaves an admitted mark hidden")
  budget.reset(full);count=count+req(full.frame==-1 and full.residentCount==0 and not full.bypass,"reset clears match state")

  ttl=budget.create(2,0);budget.beginFrame(ttl);budget.filterPolys(ttl,[bullet],names,kinds)
  for index=0 to budget.ENTRY_TTL_FRAMES budget.beginFrame(ttl) end for
  count=count+req(ttl.residentCount==0,"old geometry expires after bounded TTL")
  fogged=poly(1,1.0,255);fogged.fogIndex=2
  count=count+req(len(budget.filterPolys(ttl,[bullet,fogged],names,kinds))==0 and ttl.residentCount==2,"fog index distinguishes otherwise identical fragments")
  count=count+req(try(budget.create(0,1)) is error and try(budget.create(1,-1)) is error,"invalid capacities rejected")
  print "PASS: "+str(count)+" cosmetic polygon budget contracts";return 0
end function
