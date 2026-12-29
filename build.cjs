// 只依赖 Node.js 内置模块。分享包和自用包使用相同的物资表与图标。
const fs=require('fs'),base=__dirname+'/',version='1.0';
const target=base+'package/',root=target+'Skins/EndfieldStock/',res=root+'@Resources/';
fs.mkdirSync(res,{recursive:true});
const read=file=>fs.readFileSync(base+file,'utf8').replace(/^\uFEFF/,'').replace(/\r\n/g,'\n');
const text=(file,s,wide=false)=>fs.writeFileSync(file,'\ufeff'+s.replace(/\r?\n/g,'\r\n'),wide?'utf16le':'utf8');
// TSV 是搜索、图标索引与 OCR 共用的唯一物资表，禁止重名和缺列。
const book=read('Items.tsv').trim().split('\n').map(line=>line.split('\t'));
const names=new Set(book.map(row=>row[0]));
if(!names.size||names.size!==book.length||book.some(row=>row.length!==5||row.some(s=>!s)))throw Error('Invalid Items.tsv');
const prices=new Set();
for(const line of read('Prices.tsv').trim().split('\n')){
 const [name,region,value]=line.split('\t');
 if(prices.has(name)||!names.has(name)||!['W','V'].includes(region)||!/^\d+$/.test(value))throw Error('Invalid price: '+line);
 prices.add(name);
}
{
 fs.mkdirSync(res+'Items',{recursive:true});
 for(let i=0;i<=book.length;i++){
  const file=i+(i?'.webp':'.png');
  fs.copyFileSync(base+'art/'+file,res+'Items/'+file);
 }
}
console.log(version,book.length,'items',prices.size,'prices');
const lua=f=>fs.readFileSync(base+f+'.lua','utf8');
text(res+'Stock.lua',lua('Stock').replace('-- INCLUDE_RECORDS',()=>lua('Records')).replace('-- INCLUDE_NOTIFICATIONS',()=>lua('Notify'))+'\n'+lua('Scan')+'\n'+lua('Panels'));
for(const file of ['Items.tsv','Clipboard.ps1','Notify.ps1','RowScan.cs','Prices.tsv','NOTICE.txt']) text(res+file,read(file));
text(res+'使用说明.txt',fs.readFileSync(base+'guide.txt','utf8'));
text(target+'RMSKIN.ini','[rmskin]\nName=Endfield Stock\nAuthor=EndfieldStock\nVersion='+version+'\nMinimumRainmeter=5.0.3\nMinimumWindows=10.0\nLoadType=Skin\nLoad=EndfieldStock\\Stock.ini\nMergeSkins=1\n',true);
let ini=`[Rainmeter]
Update=1000
AccurateText=1
DynamicWindowSize=1
SkinWidth=454
BackgroundMode=2
SolidColor=0,0,0,1
OnRefreshAction=[!CommandMeasure Core "Start()"]
MouseScrollUpAction=[!CommandMeasure Core "Page(-1)"]
MouseScrollDownAction=[!CommandMeasure Core "Page(1)"]

[Metadata]
Name=终末地 · 库存监控
Author=EndfieldStock
Information=手动校准 | 本地库存推算 | 点击物资行编辑，滚轮翻页 | 需要 Rainmeter 5.0.3 或更高版本
Version=${version}

[Variables]
vName=
vQty=
vProd=
vUse=
vCap=
vPrice=
vTaken=
vAdded=

[Core]
Measure=Script
ScriptFile=#@#Stock.lua

[BaseStyle]
FontFace=Microsoft YaHei UI
FontSize=10
FontColor=237,240,242
AntiAlias=1
ClipString=1

[Base]
Meter=Shape
Group=FullFrame
W=454
H=600
Shape=Rectangle 0,0,454,600,14 | Fill Color 23,27,31,248 | StrokeWidth 0
Shape2=Rectangle 18,19,7,20,2 | Fill Color 255,219,48 | StrokeWidth 0
Shape3=Rectangle 16,57,422,78,8 | Fill Color 37,42,48 | StrokeWidth 0
Shape4=Line 16,541,438,541 | Stroke Color 62,68,74 | StrokeWidth 1
`;
const fg='EEF2F5',sub='A4AFBA',gold='FFDA36',deep='191D21';
let group='Main',hidden=false;
const levels=new Set();
function meter(n,type,x,y,w,h,rest=''){
 const stack=group!=='Compact' && y>50;
 if(stack)levels.add(y);
 ini+='\n['+n+']\nMeter='+type+'\nGroup='+group+(stack?'|Level'+y:'')+'\nHidden='+(hidden?1:0)+'\nX='+x+'\nY='+y+'\nW='+w+'\nH='+h+'\n'+rest+'\n'
}
function string(n,x,y,w,h,t,size=10,col=fg,bold=false,align='Left',rest=''){
 meter(n,'String',x,y,w,h,'MeterStyle=BaseStyle\nText='+t+'\nFontSize='+size+'\nFontColor='+col+'\nStringStyle='+(bold?'Bold':'Normal')+'\nStringAlign='+align+'Center\n'+rest)
}
function act(command){return '[!CommandMeasure Core "'+command+'"]'}
function button(n,x,y,w,t,cmd,primary=false,pre=''){
 const color=primary?gold:'343A40';
 string(n,x+w/2,y,w,30,t,10,primary?deep:fg,true,'Center','SolidColor='+color+'\nLeftMouseUpAction='+pre+act(cmd)+'\nMouseOverAction=[!SetOption '+n+' SolidColor '+(primary?'FFE56D':'49515B')+'][!UpdateMeter '+n+'][!Redraw]\nMouseLeaveAction=[!SetOption '+n+' SolidColor '+color+'][!UpdateMeter '+n+'][!Redraw]')
}
function img(n,x,y,size){
 meter(n,'Image',x,y,size,size,'ImageName=#@#Items\\1.webp\nPreserveAspectRatio=1')
}
function overlay(n,x,y,w,h,cmd){
 meter(n,'Image',x,y,w,h,'SolidColor=255,255,255,1\nLeftMouseUpAction='+act(cmd)+'\nMouseOverAction=[!SetOption '+n+' SolidColor 255,255,255,13][!UpdateMeter '+n+'][!Redraw]\nMouseLeaveAction=[!SetOption '+n+' SolidColor 255,255,255,1][!UpdateMeter '+n+'][!Redraw]')
}
button('Title',32,29,98,'全部地区  ▼','RegionMenu()');
ini+='ToolTipText=切换地区，查看各地库存与收入\n';
string('Live',241,29,109,25,'本地估算',9,sub,false,'Right');
button('Capture',248,29,74,'截图导入','OpenScan()');
button('Add',329,29,68,'＋ 新增','Edit(0)',true);
button('Fold',404,29,34,'−','ToggleFold()');
ini+='ToolTipText=收起到迷你栏\n';
// 折叠时只绘制 58 像素高的状态栏，展开按钮保持原位置。
group='Compact';hidden=true;
meter('MiniBase','Shape',0,0,454,58,'Shape=Rectangle 0,0,454,58,12 | Fill Color 23,27,31,248 | StrokeWidth 0\nShape2=Rectangle 16,17,5,24,2 | Fill Color 255,219,48 | StrokeWidth 0');
string('MiniName',32,19,205,27,'库存监控',12,fg,true);
string('MiniHint',32,41,208,20,'',9,sub);
string('MiniTime',388,29,155,38,'--:--:--',17,gold,true,'Right','FontFace=Consolas');
button('Unfold',404,29,34,'＋','ToggleFold()',true);
ini+='ToolTipText=展开库存面板\n';
group='Main';hidden=false;
string('SoonTitle',30,78,202,25,'最先耗尽',10,sub);
string('SoonName',30,109,210,33,'—',15,fg,true);
string('SoonTime',424,87,207,39,'--:--:--',21,gold,true,'Right','FontFace=Consolas');
string('SoonWhen',424,116,203,21,'',9,sub,false,'Right');
meter('BillBg','Shape',16,142,422,70,'Shape=Rectangle 0,0,422,70,8 | Fill Color 30,48,49 | StrokeWidth 0');
string('BillTitle',28,155,165,21,'预估收入 · 净产全售',9,'88D7C9',true);
string('HourLabel',277,155,112,21,'每小时',9,sub,false,'Right');
string('DayLabel',424,155,136,21,'每天',9,sub,false,'Right');
for(const [zone,label,y] of [['W','武陵调度券',177],['V','谷地调度券',199]]){
 string(zone+'Region',28,y,78,22,label,10,fg);
 string(zone+'Hour',277,y,114,22,'0',10,fg,true,'Right');
 string(zone+'Day',424,y,145,22,'0',10,'6ADED0',true,'Right');
}
overlay('BillTap',16,142,422,70,'ToggleValue()');
// 两个地区的开关在切换货值的热区上层，单独响应点击。
for(const [zone,y,i] of [['W',177,1],['V',199,2]]){
 string(zone+'Buff',134,y,48,19,'+20%',9,gold,true,'Center',
   'SolidColor=52492B\nLeftMouseUpAction='+act('ToggleBonus('+i+')'))
}
// 固定一排滚动预览按钮。选中颜色由 Lua 控制，不因鼠标离开而丢失。
[0,1,8,12,24].forEach((hours,i)=>{
 const n='Span'+(i+1), label=hours?'+'+hours+' 小时':'当前';
 string(n,55+i*86,234,78,30,label,10,fg,true,'Center',
   'SolidColor=343A40\nLeftMouseUpAction='+act('Relative('+(i+1)+')')+
   '\nToolTipText='+(hours?'从现在起 '+hours+' 小时后的预计库存':'查看当前库存'));
});
string('NameHead',21,265,103,23,'物资 / 校准',9,sub);
string('QtyHead',233,265,92,23,'预计库存',9,sub,false,'Right');
string('RateHead',316,265,82,23,'净增 / 分',9,sub,false,'Right');
string('EtaHead',430,265,110,23,'耗尽 / 满仓',9,sub,false,'Right');
hidden=true;
for(let i=1;i<=6;i++){
 group='Row'+i;
 const y=282+42*(i-1);
 meter('Divider'+i,'Image',19,y,416,1,'SolidColor=52,58,63');
 img('Pic'+i,19,y+4,34);
 string('Item'+i,61,y+13,100,22,'',10,fg,true);
 string('Hint'+i,61,y+32,106,17,'',8,sub);
 string('Qty'+i,233,y+21,78,28,'',11,fg,true,'Right');
 string('Net'+i,316,y+21,80,28,'',10,fg,true,'Right');
 string('Time'+i,430,y+21,113,27,'',10,fg,true,'Right');
 overlay('Tap'+i,16,y+1,304,40,'Edit('+i+')')
 overlay('Inspect'+i,320,y+1,118,40,'OpenHistory('+i+')')
 ini+='ToolTipText=查看库存曲线与实测净产量\n'
}
group='EmptyGroup';string('Empty',227,380,414,42,'点击右上角「＋ 新增」开始监控',11,sub,false,'Center');
group='Main';hidden=false;
button('Prev',16,570,35,'‹','Page(-1)');
string('Pageno',86,570,68,26,'1 / 1',9,sub,false,'Center');
button('Next',121,570,35,'›','Page(1)');
button('History',166,570,86,'库存历史','OpenHistory(1)');
button('Notify',262,570,70,'通知','ShowNotices()');
button('Clean',342,570,96,'移除示例','Clean()');
// 仅有提醒或主动测试时运行 Windows PowerShell，不额外常驻后台服务。
ini+='\n[NoticeService]\nMeasure=RunCommand\nProgram=%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\powershell.exe\nParameter=-NoProfile -STA -NonInteractive -WindowStyle Hidden -File "#@#Notify.ps1"\nState=Hide\nTimeOut=24000\n';
group='Notifications';hidden=true;
string('NoticeTitle',34,29,290,32,'Windows 桌面通知',14,fg,true);
button('NoticeClose',364,29,74,'返回','CloseNotices()');
string('NoticeScope',28,79,396,24,'同时监控四号谷地和武陵，收起后仍会提醒。',10,fg,true);
string('NoticeScope2',28,111,396,21,'按当前库存推算，忽略示例和未来预览。',9,sub);
// 开关的底色只由 drawNotices 按实际状态设置，避免普通按钮的移出事件覆盖黄底。
for(const [id,x,label,kind] of [['NoticeLow',16,'断料提醒',1],['NoticeFull',233,'满仓提醒',2]]){
 string(id,x+102.5,170,205,30,label,10,fg,true,'Center',
   'SolidColor=343A40\nLeftMouseUpAction='+act('ChangeNotice('+kind+')'));
}
string('NoticeCap',20,207,414,22,'满仓提醒需要先在物资编辑页填写仓库上限。',9,sub);
string('LeadLabel',20,250,414,22,'提前多久提醒',11,fg,true);
['到点','15 分钟','30 分钟','1 小时','2 小时'].forEach((label,i)=>{
 string('Lead'+(i+1),55+i*86,292,78,31,label,10,fg,true,'Center','SolidColor=343A40\nLeftMouseUpAction='+act('ChangeNotice(3,'+(i+1)+')'));
});
string('QuietLabel',20,347,414,22,'免打扰时段  /  本机时间',11,fg,true);
['关闭','23 至 7 时','0 至 8 时','2 至 10 时'].forEach((label,i)=>{
 string('Quiet'+(i+1),65+i*108,389,98,31,label,10,fg,true,'Center','SolidColor=343A40\nLeftMouseUpAction='+act('ChangeNotice(4,'+(i+1)+')'));
});
string('NoticeRule',20,440,414,22,'免打扰结束后，只补发仍需处理的提醒。',10,sub);
string('NoticeRule2',20,470,414,22,'同一物资连续预警只发一次，恢复安全后可再次提醒。',9,sub);
string('NoticeStatus',20,514,414,24,'',9,gold);
button('NoticeTest',16,570,186,'发送测试通知','TestNotice()');
button('NoticeDone',214,570,224,'完成','CloseNotices()',true);
group='Editor';hidden=true;
string('EditTitle',34,29,210,32,'校准库存',14,fg,true);
button('Close',367,29,71,'取消','Cancel()');
string('SearchLabel',26,74,404,22,'名称  /  支持中文、拼音、首字母或自定义',9,sub);
function input(n,x,y,w,ph,name=false){
 meter(n,'TextEdit',x,y,w-16,24,'FontFace=Microsoft YaHei UI\nFontSize=11\nFontColor=F2F5F7\nAntiAlias=1\nSolidColor=151A20\nSelectionColor=285771\nFocusBorderColor=FFDA36\nFocusBorderWidth=1\nPadding=8,5,8,5\nPlaceholderText='+ph+'\nPlaceholderFontColor=8794A0\nMaxLength='+(name?42:12)+'\n'+(name?'InputFilter=RegExp\nInputRegExp=[a-zA-Z0-9一-龥（）()· _+.,、/“”ⅠⅡⅢⅣⅤ-]*':'InputFilter=Decimal')+'\nOnFocusAction=[!TextEdit:SelectAll]\nOnSubmitAction=[!SetVariable v'+n+' "[$Input]"]\nOnDismissAction=[!SetVariable v'+n+' "[$Input]"]')
}
input('Name',26,92,312,'例如  赤铜块  /  ctk',true);
button('Search',347,109,79,'搜索','SearchNow()',false,'[!TextEdit:Submit Name]');
string('Matches',20,155,255,26,'',9,sub);
string('NoMatch',227,246,412,28,'',10,sub,false,'Center');
button('Mprev',301,155,38,'‹','Page(-1)');
string('ResultPage',369,155,57,24,'',9,sub,false,'Center');
button('Mnext',400,155,38,'›','Page(1)');
for(let i=1;i<=4;i++){
 group='Match'+i;
 const y=176+(i-1)*38;
 img('Icon'+i,21,y+2,33);
 string('Option'+i,62,y+19,262,25,'',10,fg,true);
 string('Kind'+i,426,y+19,100,25,'',9,sub,false,'Right');
 overlay('Choose'+i,16,y,422,38,'Choose('+i+')')
}
group='Editor';
for(const [n,x,y,label,ph] of [['Qty',18,356,'当前库存','0'],['Cap',232,356,'仓库上限','留空不限'],['Prod',18,421,'每分钟生产','0'],['Use',232,421,'每分钟消耗','0']]){
 string(n+'Label',x,y-14,202,22,label,9,sub);
 input(n,x,y,202,ph)
}
string('PriceLabel',18,483,78,24,'基础单价',10,sub);
input('Price',96,466,129,'0 不计收入');
button('Zone',235,483,94,'武陵','SwitchZone()');
ini+='ToolTipText=切换库存所属地区及交易券种\n';
button('ResetPrice',339,483,97,'恢复单价','ResetPrice()');
string('Message',19,519,417,26,'',9,gold);
button('Delete',16,570,102,'移除该项','DeleteItem()');
button('Pin',130,570,94,'置顶','TogglePin()');
button('Save',236,570,202,'保存并从现在开始推算','Commit()',true,['Name','Qty','Cap','Prod','Use','Price'].map(n=>'[!TextEdit:Submit '+n+']').join(''));
// 识别使用系统组件，隐藏的脚本随皮肤卸载而结束。
ini+='\n[ScanService]\nMeasure=RunCommand\nProgram=%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\powershell.exe\nParameter=-NoProfile -STA -NonInteractive -WindowStyle Hidden -File "#@#Clipboard.ps1" -Session #ScanID#\nState=Hide\nDynamicVariables=1\nTimeOut=205000\n';
group='Import';hidden=true;
string('ImpTitle',34,29,180,33,'截图导入',14,fg,true);
button('Paste',226,29,128,'读剪贴板','PasteNow()');
button('Done',362,29,76,'取消','LeaveScan()');
string('ImpStatus',28,80,397,28,'正在准备',11,gold,true);
string('ImpHint',28,111,397,26,'请截全一行，从物资名称到右侧的每分钟数值',9,sub);
string('ImpH1',23,156,150,24,'选取   物资 / 点击修改',9,sub);
string('ImpH2',261,156,90,24,'库存',9,sub,false,'Right');
string('ImpH3',346,156,83,24,'生产 / 分',9,sub,false,'Right');
string('ImpH4',431,156,83,24,'消耗 / 分',9,sub,false,'Right');
string('ImpCount',20,485,414,24,'',9,gold);
string('ImpPrice',20,517,414,24,'同名保留自定价格，新物资匹配据点单价。',9,sub);
button('Ileft',16,570,35,'‹','Page(-1)');
string('Ipage',86,570,68,26,'1 / 1',9,sub,false,'Center');
button('Iright',121,570,35,'›','Page(1)');
button('ToggleAll',166,570,109,'选择可用项','SelectScan()');
button('Apply',285,570,153,'确认同步','ApplyScan()',true);
group='ScanEmpty';
string('First1',227,263,408,40,'Win + Shift + S   /   微信   /   QQ',13,fg,true,'Center');
string('First2',227,304,404,27,'截图后选「复制」或「完成」，无需按 Ctrl + V',10,sub,false,'Center');
string('First3',227,337,408,27,'已经截好？点击上方「读剪贴板」',10,sub,false,'Center');
for(let i=1;i<=6;i++){
 group='ImpRow'+i;
 const y=173+(i-1)*48;
 meter('ILine'+i,'Image',19,y,416,1,'SolidColor=52,58,63');
 button('Mark'+i,18,y+24,30,'＋','MarkScan('+i+')');
 string('IName'+i,59,y+14,130,23,'',10,fg,true);
 string('INote'+i,59,y+34,135,18,'',8,sub);
 string('IQty'+i,261,y+24,75,29,'',10,fg,true,'Right');
 string('IProd'+i,346,y+24,82,29,'',10,'79C9FF',true,'Right');
 string('IUse'+i,431,y+24,82,29,'',10,gold,true,'Right');
 overlay('Modify'+i,52,y+1,384,46,'FixScan('+i+')')
}
// 历史视图。表格和折线图使用相同的六条观测。
group='Timeline';
string('HistoryName',34,29,224,32,'库存历史',13,fg,true);
button('OlderItem',262,29,40,'‹','HistoryItem(-1)');
button('NewerItem',310,29,40,'›','HistoryItem(1)');
button('HistoryClose',358,29,80,'返回','BackHome()');
string('Theoretical',29,81,205,26,'',11,gold,true);
string('Real',238,81,192,26,'',11,'6ADED0',true);
string('TheoreticalTime',29,112,203,24,'',10,fg);
string('RealTime',238,112,192,24,'',10,fg);
string('HistIndex',19,155,385,23,'',9,sub);
meter('Plot','Shape',16,173,422,94,'Shape=Rectangle 0,0,422,94,8 | Fill Color 30,48,49 | StrokeWidth 0');
string('PlotFrom',28,251,105,22,'',8,sub);
string('PlotRange',227,251,198,22,'',9,'6ADED0',false,'Center');
string('PlotTo',425,251,108,22,'',8,sub,false,'Right');
string('HistTimeHead',20,289,129,22,'时间 / 来源',9,sub);
string('HistQHead',233,289,74,22,'库存',9,sub,false,'Right');
string('HistRateHead',339,289,101,22,'生产 / 消耗',9,sub,false,'Right');
string('HistNetHead',432,289,88,22,'实测 / 分',9,sub,false,'Right');
string('HistInfo',18,519,418,26,'',9,sub);
button('HistoryBack',16,570,36,'‹','HistoryPage(-1)');
string('HistPage',89,570,70,23,'',9,sub,false,'Center');
button('HistoryNext',126,570,36,'›','HistoryPage(1)');
string('HistChoice',267,570,100,22,'推算方式',9,sub,false,'Right');
button('HistMode',279,570,159,'按理论值','UseAverage()');
ini+='ToolTipText=点击切换。优先实测在样本不足时自动使用理论值。\n';
for(let i=1;i<=6;i++){
 group='Record'+i;
 const y=305+(i-1)*33;
 meter('RecordLine'+i,'Image',18,y,418,1,'SolidColor=52,58,63');
 string('Stamp'+i,20,y+16,145,25,'',9,fg);
 string('Stock'+i,233,y+16,76,25,'',10,fg,true,'Right');
 string('Flow'+i,339,y+16,103,25,'',9,sub,false,'Right');
 string('Slope'+i,432,y+16,90,25,'',10,fg,true,'Right');
 overlay('Point'+i,16,y+1,422,31,'AdjustOpen('+i+')');
}
group='Adjust';
string('AdjustName',34,29,294,32,'区间校正',13,fg,true);
button('AdjustClose',356,29,82,'取消','AdjustBack()');
string('AdjustFrom',29,81,391,24,'',10,sub);
string('AdjustTo',29,111,391,27,'',11,fg,true);
string('AdjustHeading',20,166,399,28,'这两次校准之间，手动移动了多少库存？',11,fg,true);
string('AdjustDesc',20,200,414,23,'填本段合计。两个数会抵消，重新打开时只显示净额。',9,sub);
string('TakenTitle',20,249,202,25,'卖出或取走',10,gold);
string('AddedTitle',234,249,202,25,'额外入库',10,'6ADED0');
input('Taken',18,266,202,'0');input('Added',232,266,202,'0');
string('AdjustTip1',20,340,412,26,'实测产量 = 库存变化 + 取走量 − 入库量',10,fg,true);
string('AdjustTip2',20,376,413,23,'只修正统计，不会再次扣除库存。',10,sub);
string('AdjustTip3',20,410,416,23,'不确定交易量或产线停过，可以排除本段。',10,sub);
string('AdjustTip4',20,443,412,23,'排除后，实测从该段结束时重新累计。',10,sub);
string('AdjustNote',20,512,413,30,'',10,gold);
button('Exclude',16,570,148,'排除本段','AdjustSave(true)');
button('SaveAdjust',176,570,262,'保存并计入实测','AdjustSave(false)',true,'[!TextEdit:Submit Taken][!TextEdit:Submit Added]');

// 菜单最后绘制。整张面板上的遮罩接住菜单外的点击，防止误触被遮住的库存项。
group='RegionMenu';hidden=true;
meter('RegionCancel','Image',0,0,454,600,'SolidColor=0,0,0,96\nLeftMouseUpAction='+act('CloseRegions()'));
meter('RegionBox','Shape',16,49,210,154,'Shape=Rectangle 1,1,208,152,8 | Fill Color 35,40,46 | Stroke Color 76,85,93 | StrokeWidth 1');
string('RegionPrompt',30,69,182,22,'切换地区',10,sub,true);
['全部地区','四号谷地','武陵'].forEach((label,i)=>{
 button('Pick'+i,28,98+i*37,186,label,'PickRegion('+i+')');
});
// 说明单独成组，确认后隐藏，不阻塞原有折叠视图的恢复。
group='Welcome';hidden=true;
string('WelcomeTitle',34,29,360,32,'使用说明与免责声明',14,fg,true);
string('WelcomeLead',30,81,396,29,'数据仅供估算，请以游戏内实际产线为准',12,gold,true);
string('WelcomeSub',30,112,396,21,'本工具由玩家制作，与游戏官方无关。',10,sub);
const notes=[
 ['01   库存和断料时间','组件按上次校准的库存和产消速率推算。','无法实时检测停产、改线、取货或入库。','发生变化后，请用新截图或手动校准。'],
 ['02   货值和收入','收入按净产量、参考单价和加成估算。','实际成交还受据点额度、需求和交易奖励影响。'],
 ['03   截图与提醒','仅在截图导入期间读取剪贴板图片，在本机识别。','同步前请核对名称和数字，尤其是同名瓶罐。','桌面提醒可能延迟或被系统拦截。']
];
notes.forEach(([title,...lines],i)=>{
 const y=[166,303,415][i];
 string('WelcomeHead'+i,26,y,402,25,title,11,'89E5D3',true);
 lines.forEach((s,j)=>string('WelcomeLine'+i+'_'+j,26,y+30+j*26,402,23,s,10,fg));
});
button('WelcomeOK',16,570,422,'我知道了','AcceptWelcome()',true);
ini=ini.replace('[Variables]','[Variables]\nScanID=0');
ini=ini.replace('[Variables]','[Variables]\nPanelLevels='+[...levels].join(','));
text(root+'Stock.ini',ini,true);







