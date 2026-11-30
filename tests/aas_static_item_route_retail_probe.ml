import mq3.botlib.aas_routing as routing
import mq3.botlib.aas_routing_cache as cache
import mq3.botlib.aas_runtime as runtime
import mq3.format.aas as aas
import mq3.format.pk3 as pk3

function require(ok,label) if not ok then return error(7539,"q3dm4 item routes: "+label) end if;return 1 end function

function main(args)
  if len(args)!=1 then return 2 end if
  archive=pk3.open(args[0]);map=aas.load(pk3.read(archive,"maps/q3dm4.aas"))
  state=runtime.create(map);router=routing.create(state);store=cache.create(router,64);checks=0
  complete=require(store.staticTables.truncatedSources==0,"complete static reachability table")
  if complete is error then return complete end if;checks=checks+complete
  for index=1 to 12
    areaNum=1+(index*193)%(len(router.settings)-1)
    origin=aas.area(map,areaNum).center;origin[0]=origin[0]+index*0.125
    for each flags in [routing.TFL_DEFAULT,routing.TFL_WALK|routing.TFL_AIR]
      expected=routing.travelTimesFromArea(router,areaNum,origin,flags)
      actual=routing.travelTimesFromAreaWithTables(router,areaNum,origin,flags,store.staticTables)
      if len(expected)!=len(actual) then return require(false,"source "+str(areaNum)+" flags "+str(flags)+" size") end if
      for goal=0 to len(expected)-1
        if expected[goal]!=actual[goal] then return require(false,"source "+str(areaNum)+" flags "+str(flags)+" goal "+str(goal)+" expected "+str(expected[goal])+" actual "+str(actual[goal])) end if
      end for
      checked=require(true,"source "+str(areaNum)+" flags "+str(flags))
      if checked is error then return checked end if
      checks=checks+checked
    end for
  end for
  print("PASS: "+str(checks)+" q3dm4 item-route parity checks");return 0
end function
