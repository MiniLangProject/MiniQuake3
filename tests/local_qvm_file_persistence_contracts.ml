// SPDX-License-Identifier: GPL-2.0-or-later
// Run in a temporary user root. Separate process phases prove an unclosed
// FS_WRITE cannot erase an earlier score file.
import mq3.engine.local_qvm_match as match
import mq3.engine.user_files as files
extern function SetFileAttributesW(path as wstr,attributes as u32) from "kernel32.dll" returns bool

struct Root root end struct
struct CacheHost context end struct
struct Context archive serverStream uiLanCacheHost files nextFile prints clientTextInput now end struct

function require(ok,label) if not ok then return error(7795,label) end if;return void end function
function stored(root,name) return files.readUser(files.create(void,root),name) end function
// Match boot starts with one reserved null handle; exercise that exact shape.
function context(root) return Context(void,void,CacheHost(Root(root)),[void],1,[],void,0) end function

function main(args)
  if len(args)!=2 then return error(7795,"isolated root and phase required") end if
  root=args[0];phase=args[1];state=context(root)
  if phase=="interrupt" then
    checked=require(files.atomicWrite(files.create(void,root),"games/q3dm1_0.game",bytes("old")),"seed score");if checked is error then return checked end if
    opened=match.openFile(state,"games/q3dm1_0.game",1)
    checked=require(opened.handle>0 and match.writeFile(state,opened.handle,bytes("partial"))==7,"stage partial score");if checked is error then return checked end if
    checked=require(decode(stored(root,"games/q3dm1_0.game"))=="old","open write leaves old score intact");if checked is error then return checked end if
    log=match.openFile(state,"logs/interrupted.log",2)
    checked=require(log.handle>0 and match.writeFile(state,log.handle,bytes("survived\n"))==9,"append log before interruption");if checked is error then return checked end if
    checked=require(len(state.files[log.handle].data)==0,"normal log append has no history buffer");if checked is error then return checked end if
    print("PASS: staged score remains private");return 0
  end if
  if phase=="reopen" then
    checked=require(decode(stored(root,"games/q3dm1_0.game"))=="old","crashed writer preserved old score");if checked is error then return checked end if
    checked=require(decode(stored(root,"logs/interrupted.log"))=="survived\n","unclosed normal log append survived process exit");if checked is error then return checked end if
    print("PASS: unclosed write preserved score across processes");return 0
  end if
  if phase!="complete" then return error(7795,"unknown phase") end if
  opened=match.openFile(state,"nested/level/new.game",1)
  checked=require(opened.handle>0,"open under missing parent");if checked is error then return checked end if
  checked=require(match.writeFile(state,opened.handle,bytes("new"))==3,"write new file");if checked is error then return checked end if
  match.closeFile(state,opened.handle)
  checked=require(decode(stored(root,"nested/level/new.game"))=="new","atomic writer created parents");if checked is error then return checked end if
  gap=match.openFile(state,"nested/level/gap.game",1)
  checked=require(gap.handle>0 and match.writeFile(state,gap.handle,bytes("x"))==1,"open seekable writer");if checked is error then return checked end if
  checked=require(match.qagameSeek(state,gap.handle,4,2)==0,"seek beyond logical end");if checked is error then return checked end if
  checked=require(match.writeFile(state,gap.handle,bytes("y"))==1,"write after gap");if checked is error then return checked end if
  match.closeFile(state,gap.handle)
  gapData=stored(root,"nested/level/gap.game")
  checked=require(len(gapData)==5 and gapData[0]==120 and gapData[1]==0 and gapData[3]==0 and gapData[4]==121,"seek gap is zero filled");if checked is error then return checked end if
  opened=match.openFile(state,"games/q3dm1_0.game",1)
  checked=require(opened.handle>0,"reopen score for replacement");if checked is error then return checked end if
  duplicate=match.openFile(state,"GAMES/Q3DM1_0.GAME",1)
  checked=require(duplicate.handle==0,"duplicate writer rejected before replacement");if checked is error then return checked end if
  checked=require(match.writeFile(state,opened.handle,bytes("new"))==3,"write score header");if checked is error then return checked end if
  checked=require(match.writeFile(state,opened.handle,bytes("score"))==5,"write score payload");if checked is error then return checked end if
  checked=require(decode(stored(root,"games/q3dm1_0.game"))=="old","old score survives until close");if checked is error then return checked end if
  match.closeFile(state,opened.handle)
  checked=require(decode(stored(root,"games/q3dm1_0.game"))=="newscore","close publishes complete score");if checked is error then return checked end if
  append=match.openFile(state,"games/q3dm1_0.game",2)
  checked=require(append.handle>0 and match.writeFile(state,append.handle,bytes("+"))==1,"buffered append");if checked is error then return checked end if
  checked=require(len(state.files[append.handle].data)>state.files[append.handle].size,"append reserves spare capacity");if checked is error then return checked end if
  checked=require(match.qagameSeek(state,append.handle,0,1)==0 and state.files[append.handle].offset==9,"seek end uses logical size");if checked is error then return checked end if
  checked=require(match.qagameSeek(state,append.handle,0,2)==0,"seek start on append");if checked is error then return checked end if
  checked=require(match.writeFile(state,append.handle,bytes("a"))==1 and match.writeFile(state,append.handle,bytes("b"))==1,"multiple appends ignore seek");if checked is error then return checked end if
  checked=require(decode(stored(root,"games/q3dm1_0.game"))=="newscore","buffered append remains private");if checked is error then return checked end if
  match.closeFile(state,append.handle)
  checked=require(decode(stored(root,"games/q3dm1_0.game"))=="newscore+ab","close publishes all append pieces");if checked is error then return checked end if
  sync=match.openFile(state,"games/q3dm1_0.game",3)
  checked=require(sync.handle>0 and match.writeFile(state,sync.handle,bytes("!"))==1,"synchronous append");if checked is error then return checked end if
  checked=require(decode(stored(root,"games/q3dm1_0.game"))=="newscore+ab!","sync append publishes immediately");if checked is error then return checked end if
  match.closeFile(state,sync.handle)
  log=match.openFile(state,"logs/buffered.log",2)
  checked=require(log.handle>0 and state.files[log.handle].size==0 and len(state.files[log.handle].data)==0,"open new normal log without buffer");if checked is error then return checked end if
  checked=require(decode(stored(root,"logs/buffered.log"))=="","normal append creates empty log");if checked is error then return checked end if
  checked=require(match.writeFile(state,log.handle,bytes("first\n"))==6,"first normal log append");if checked is error then return checked end if
  checked=require(decode(stored(root,"logs/buffered.log"))=="first\n","normal log line visible before close");if checked is error then return checked end if
  checked=require(match.qagameSeek(state,log.handle,0,2)==0,"seek start on normal log append");if checked is error then return checked end if
  checked=require(match.writeFile(state,log.handle,bytes("second\n"))==7,"normal log append ignores seek");if checked is error then return checked end if
  checked=require(decode(stored(root,"logs/buffered.log"))=="first\nsecond\n","normal append extends existing log");if checked is error then return checked end if
  checked=require(len(state.files[log.handle].data)==0 and state.files[log.handle].size==13 and state.files[log.handle].offset==13,"normal log tracks size without buffering history");if checked is error then return checked end if
  match.closeFile(state,log.handle)
  log=match.openFile(state,"logs/buffered.log",2)
  checked=require(log.handle>0 and state.files[log.handle].size==13 and len(state.files[log.handle].data)==0,"reopen existing normal log without reading it");if checked is error then return checked end if
  state.files[log.handle].root="relative"
  checked=require(match.writeFile(state,log.handle,bytes("lost\n"))==0,"failed normal log append reports zero");if checked is error then return checked end if
  state.files[log.handle].root=root
  checked=require(match.writeFile(state,log.handle,bytes("lost\n"))==0,"failed normal log writer rejects retry");if checked is error then return checked end if
  match.closeFile(state,log.handle)
  checked=require(decode(stored(root,"logs/buffered.log"))=="first\nsecond\n","failed normal append never publishes on close");if checked is error then return checked end if
  limit=match.openFile(state,"logs/limit.log",2)
  checked=require(limit.handle>0,"open normal log for size limit");if checked is error then return checked end if
  state.files[limit.handle].size=67108864
  checked=require(match.writeFile(state,limit.handle,bytes("x"))==0,"normal log refuses write past 64 MiB");if checked is error then return checked end if
  match.closeFile(state,limit.handle)
  checked=require(decode(stored(root,"logs/limit.log"))=="","limit failure preserves log");if checked is error then return checked end if
  log=match.openFile(state,"logs/games.log",3)
  checked=require(log.handle>0 and state.files[log.handle].size==0,"open new sync log");if checked is error then return checked end if
  checked=require(match.writeFile(state,log.handle,bytes("first\n"))==6,"first direct sync log append");if checked is error then return checked end if
  checked=require(decode(stored(root,"logs/games.log"))=="first\n","first log line visible immediately");if checked is error then return checked end if
  checked=require(match.writeFile(state,log.handle,bytes("second\n"))==7,"second direct sync log append");if checked is error then return checked end if
  checked=require(decode(stored(root,"logs/games.log"))=="first\nsecond\n","second log line visible immediately");if checked is error then return checked end if
  checked=require(len(state.files[log.handle].data)==0 and state.files[log.handle].size==13,"sync log does not buffer its history");if checked is error then return checked end if
  match.closeFile(state,log.handle)
  log=match.openFile(state,"logs/games.log",3)
  checked=require(log.handle>0 and state.files[log.handle].size==13,"reopen sync log at existing end");if checked is error then return checked end if
  state.files[log.handle].root="relative"
  checked=require(match.writeFile(state,log.handle,bytes("lost\n"))==0,"failed direct sync append");if checked is error then return checked end if
  state.files[log.handle].root=root
  match.closeFile(state,log.handle)
  checked=require(decode(stored(root,"logs/games.log"))=="first\nsecond\n","failed sync append does not publish on close");if checked is error then return checked end if
  failing=match.openFile(state,"games/q3dm1_0.game",3)
  checked=require(failing.handle>0,"open append-sync for failure recovery");if checked is error then return checked end if
  // Make the native root invalid only during the attempted flush. Restore it
  // before close so a later retry would be observable as a wrong publication.
  state.files[failing.handle].root="relative"
  checked=require(match.writeFile(state,failing.handle,bytes("?"))==0,"failed sync write reports zero");if checked is error then return checked end if
  state.files[failing.handle].root=root
  checked=require(match.writeFile(state,failing.handle,bytes("?"))==0,"failed sync writer rejects retry");if checked is error then return checked end if
  match.closeFile(state,failing.handle)
  checked=require(decode(stored(root,"games/q3dm1_0.game"))=="newscore+ab!","failed sync append never publishes on close");if checked is error then return checked end if
  scorePath=root+"/games/q3dm1_0.game"
  checked=require(SetFileAttributesW(scorePath,1),"make existing score read-only");if checked is error then return checked end if
  denied=match.openFile(state,"games/q3dm1_0.game",1)
  restored=SetFileAttributesW(scorePath,128)
  checked=require(restored and denied.handle==0,"read-only score rejected at open");if checked is error then return checked end if
  checked=require(decode(stored(root,"games/q3dm1_0.game"))=="newscore+ab!","read-only preflight preserved score");if checked is error then return checked end if
  checked=require(files.atomicWrite(files.create(void,root),"blocked-root",bytes("x")),"make blocking root file");if checked is error then return checked end if
  state.uiLanCacheHost.context.root=root+"/blocked-root"
  denied=match.openFile(state,"score.game",1)
  state.uiLanCacheHost.context.root=root
  checked=require(denied.handle==0,"unwritable root rejected at open");if checked is error then return checked end if
  checked=require(match.openFile(state,"games/CON.game",1).handle==0,"device name rejected");if checked is error then return checked end if
  print("PASS: QVM file persistence contracts");return 0
end function
