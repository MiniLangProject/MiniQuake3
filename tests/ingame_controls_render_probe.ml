import mq3.tests.controls_render_app as controlsRenderApp
import mq3.engine.local_qvm_match as controlsRenderMatch
import mq3.format.pk3 as controlsRenderPk3
import mq3.format.bsp as controlsRenderBsp
function main(args)
 if len(args)!=10 and len(args)!=11 then print "usage: replay pak qvms mode frames map singleplayer fixed-step-ms bots width height [gc-frame-budget-us]";return 2 end if
 fixedStep=args[6];botCount=toNumber(args[7]);width=toNumber(args[8]);height=toNumber(args[9])
 gcBudget="-1";if len(args)==11 then gcBudget=args[10] end if
 if botCount<0 or botCount>3 then return 2 end if
 archive=controlsRenderPk3.open(args[0]);if archive is error then return archive end if
 mapName=args[4];gameType="0";if args[5]=="1" then gameType="2" end if
 map=controlsRenderBsp.load(controlsRenderPk3.read(archive,"maps/"+mapName+".bsp"));if map is error then return map end if
 botCommands=[];botNames=["Sarge","Bitterman","Major"]
 for botIndex=0 to botCount-1 botCommands=botCommands+["addbot "+botNames[botIndex]+" 3"] end for
 settings=controlsRenderMatch.UserSettings([["mq3_regression_replay",args[2],args[2],void,0],["mq3_regression_fixed_step",fixedStep,"0",void,0],["mq3_regression_width",str(width),"1280",void,0],["mq3_regression_height",str(height),"720",void,0],["mq3_regression_gc_budget_us",gcBudget,"-1",void,0],["g_gametype",gameType,"0",void,0]],array(256,void),array(controlsRenderMatch.MAX_CLIENTS,"\\name\\Sarge\\rate\\25000"),botCommands)
 return controlsRenderApp.runLimitedSettingsNamed(archive,map,mapName,args[1],toNumber(args[3]),settings)
end function
