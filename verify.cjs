// 在独立 Rainmeter 配置中运行，避免接触实际库存和剪贴板。先运行 node build.cjs。
const fs=require('fs'),path=require('path'),{execFileSync}=require('child_process');
const test=fs.mkdtempSync(path.join(__dirname,'EndfieldStock-'));
const base=path.join(__dirname,'package','Skins','EndfieldStock');
const skin=path.join(test,'Skins','EndfieldStock');
const file=name=>path.join(skin,name);
fs.cpSync(base,skin,{recursive:true});
const ini=fs.readFileSync(file('Stock.ini'),'utf16le');
const lua=fs.readFileSync(file('@Resources/Stock.lua'),'utf8');
const save=(name,text)=>fs.writeFileSync(file(name),'\ufeff'+text);
for(const name of ['@Resources/Clipboard.ps1','@Resources/Notify.ps1'])save(name,'Start-Sleep -Seconds 2');
const config=path.join(test,'Rainmeter.ini');
fs.writeFileSync(config,'\ufeff[Rainmeter]\r\nSkinPath='+test+'\\Skins\\\r\nLogging=1\r\nDisableVersionCheck=1\r\nDisableAutoUpdate=1\r\n[EndfieldStock]\r\nActive=1\r\nWindowX=0\r\nWindowY=0\r\nAlphaValue=1\r\n','utf16le');
const start=String.raw`$p=Start-Process -FilePath "$env:ProgramFiles\Rainmeter\Rainmeter.exe" -ArgumentList ('"'+$env:EF_TEST_CONFIG+'"') -WindowStyle Hidden -PassThru
if(!$p.WaitForExit(5000)){throw 'Test process timeout'}`;
const action=s=>'[!CommandMeasure Core "'+s+'"]';
const click=n=>ini.split('\n['+n+']')[1].match(/LeftMouseUpAction=(.*)/)[1];
const check=(name,s,extra='')=>{
 const seq=action('Test()')+extra;
 save('trace.txt','not run');
 fs.writeFileSync(file('Stock.ini'),ini.replace('OnRefreshAction=','OnRefreshAction=[!Hide]').replace('"Start()"]','"Start()"][!Delay 250]'+seq+'[!Delay 180][!Quit]'),'utf16le');
 fs.writeFileSync(file('@Resources/Stock.lua'),lua+'\r\nfunction Test()\nlocal ok,err=pcall(function()\n'+s+'\nend)\nSKIN:WriteTextFile("trace.txt",ok and "pass" or tostring(err),"UTF-8")\nend\n');
 execFileSync('powershell.exe',['-NoProfile','-NonInteractive','-Command',start],{env:{...process.env,EF_TEST_CONFIG:config},windowsHide:true});
 const result=fs.readFileSync(file('trace.txt'),'utf8').trim();
 if(result!=='pass')throw Error(name+' '+result+' '+test);
 console.log('PASS',name);
};
check('first launch',`assert(view=='welcome' and groups.Welcome and not groups.Main and #rows==6)
assert(#book==281 and #dueNotices(os.time()+86400)==0)
assert(not byName['息壤桥梁货组'] and byName['菜籽油'] and byName['双效饱食饲料'])`,click('WelcomeOK')+'[!Delay 200]'+click('Fold'));
check('reload and forecast',`assert(not view and folded and groups.Compact)
ToggleFold();assert(groups.Main)
local r={qty=1200,prod=10,use=20,start=os.time()}
local q,n,left=estimate(r,r.start+3600)
assert(q==600 and n==-10 and left==3600)
local q2,_,left2=estimate(r,r.start+7200);assert(q2==0 and left2==0)
r.cap=1500;r.prod=25
local q3,_,left3=estimate(r,r.start+3600);assert(q3==1500 and left3==0)
find('ctk');assert(hits[1].name=='赤铜块')
for _,entry in ipairs(book) do find(entry.name);assert(hits[1].name==entry.name,entry.name) end`);
check('separate text-only container rows',String.raw`local t=os.time()
scan={id='811',index={},opened=t,seq=0,state='boot',zone='W',seen={},items={},page=1}
SKIN:WriteTextFile('StockPreview.tmp','811|1|rows\n赤铜瓶|7|1|3|'..t..'|container\n赤铜瓶|6|4|2|'..t..'|container\n赤铜块|500|60|8|'..t..'|exact\nEND','UTF-8')
PollScan();assert(#scan.items==3 and scan.items[1].qty==7 and scan.items[2].qty==6)
assert(not scan.items[1].selected and not scan.items[2].selected and scan.items[3].selected)
FixScan(2);find('赤铜瓶（清水）');Choose(1)
assert(priceName=='赤铜瓶（清水）')
Cancel();scan=nil`);
const old='\ufeffEF2\t20\n源矿\t50\t10\t5\t-\t'+Math.floor(Date.now()/1000)+'\t0\t0\t0\tV\nEND\t1';
const raw=n=>fs.readFileSync(file(n),'utf8');
fs.writeFileSync(file('StateA.tsv'),old);
save('StateB.tsv','EF3\t21\ntruncated');
check('fallback to good copy',`assert(not readOnly and revision==20 and #rows==1 and rows[1].name=='源矿');assert(store(rows) and revision==21)`);
if(raw('StateA.tsv')!==old)throw Error('Recovery overwrote the valid copy');
for(const [name,a,b] of [['bad saves','EF3\t22\nbad','EF3\t21\nbad'],['new format','EF4\t22\nEND\t0','EF3\t21\nEND\t0']]){
 save('StateA.tsv',a);save('StateB.tsv',b);
 check(name,'assert(readOnly and not store({}) and cache["Live:Text"]=="存档异常 · 只读")');
 if(raw('StateA.tsv')!=='\ufeff'+a||raw('StateB.tsv')!=='\ufeff'+b)throw Error('Changed invalid files');
}
const log=fs.readFileSync(path.join(test,'Rainmeter.log'),'utf16le');
if(/ERRO|WARN/.test(log))throw Error(log.slice(-600));
console.log('Test profile:',test);


