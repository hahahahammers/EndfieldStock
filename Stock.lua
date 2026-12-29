-- 终末地库存监控。库存、速率与校准时间是数据源，页面仅显示推算结果。
local rows, book, byName, hits = {}, {}, {}, {}
local page, resultPage, horizon, revision = 1, 1, 1, 0
local periods = {0, 1, 8, 12, 24}
local started, editing, deleting, confirming = false, nil, false, 0
local lastQuery, pinned, lastSecond, flash, flashUntil = '', false, -1, '', 0
local cache, groups = {}, {}
local folded = false
local scan, fixing, scanSerial = nil, nil, 0
local prices, priceName, zone, showValue = {}, '', 'W', false
-- 地区只筛选显示的行。存档、置顶、校准和历史始终使用原表下标。
local area, editArea = 'A', nil
local regions = {[0]='A','V','W'}
local regionNames = {A='全部地区',V='四号谷地',W='武陵'}
local shortNames = {V='谷地',W='武陵'}
local function inArea(r) return area=='A' or area==r.zone end
local function visibleIndices()
    local list={}
    for index,r in ipairs(rows) do
        if inArea(r) then list[#list+1]=index end
    end
    return list
end
local function visibleIndex(slot)
    return visibleIndices()[(page-1)*6+slot]
end
-- 派驻词条按每张调度券 20% 的额外掉落期望计算。基础单价、产量和校准值保持原样。
local bonus={W=true,V=true}
local function payout(zoneCode,base)
    return bonus[zoneCode] and base*1.2 or base
end
local function loadBonus()
    local w,v=(SKIN:ReadTextFile('StockBonus.txt') or ''):match('^([01])([01])%s*$')
    if w then bonus.W=w=='1';bonus.V=v=='1' end
end
local function basePrice(name)
    local p=prices[name]
    if p then return p.value,p.zone end
    return 0,'W'
end
-- 价格表只提供该地区可用的参考价，跨区同名物资允许手动定价。
local function priceFor(name,destination)
    local amount,origin=basePrice(name)
    if destination and destination~='A' and destination~=origin then return 0,destination end
    return amount,origin
end
local white, grey, mint, gold, red, blue = 'EFF2F5','A4AFBA','6ADED0','FFDA36','FF8469','79C9FF'
local function opt(m,k,v)
    v=tostring(v)
    if cache[m..':'..k]~=v then
        SKIN:Bang('!SetOption',m,k,v)
        cache[m..':'..k]=v
    end
end
local function put(m,v,color)
    opt(m,'Text',v)
    if color then opt(m,'FontColor',color) end
end
local function group(g,show)
    if groups[g]~=show then
        SKIN:Bang(show and '!ShowMeterGroup' or '!HideMeterGroup',g)
        groups[g]=show
    end
end
-- 编辑、截图、历史与通知共用同一套主页显隐规则。
local function homeVisible(visible)
    group('Main',visible)
    if not visible then
        group('EmptyGroup',false)
        for i=1,6 do group('Row'..i,false) end
        confirming=0
    end
end
local function repaint()
    SKIN:Bang('!UpdateMeter','*')
    SKIN:Bang('!Redraw')
end
local function trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
local function number(n)
    return (string.format('%.6f',n):gsub('0+$',''):gsub('%.$',''))
end
local function fmt(n)
    local v=math.abs(n)
    if v>=1000000 then return string.format('%.1f万',n/10000) end
    if v>=10000 then return tostring(math.floor(n+0.000001)) end
    return (string.format('%.2f',n):gsub('0+$',''):gsub('%.$',''))
end
local function duration(s)
    s=math.max(0,math.ceil(s-0.000001))
    if s>=86400000 then return '999天以上' end
    if s>=86400 then return string.format('%d天%02d时',math.floor(s/86400),math.floor(s/3600)%24) end
    return string.format('%02d:%02d:%02d',math.floor(s/3600),math.floor(s/60)%60,s%60)
end
local function validName(s)
    return #s>0 and #s<=180 and not s:find('[%c%[%]#";|\\]') and not s:find('[!$]')
end
local function validNumber(n)
    return n and n>=0 and n<=999999999 and n==n
end
local function pic(m,name)
    local entry=byName[name]
    opt(m,'ImageName',SKIN:GetVariable('@')..'Items\\'..(entry and (entry.id..'.webp') or '0.png'))
end
-- INCLUDE_RECORDS
-- 双份交替保存，只有保存输入时写盘。文件尾用于检测中断的写入。
local readOnly,activeSlot=false,nil
local slots={'StateA.tsv','StateB.tsv'}
local function encode(data,seq)
    local lines={'EF3\t'..seq}
    for _,r in ipairs(data) do
        lines[#lines+1]=table.concat({r.name,number(r.qty),number(r.prod),number(r.use),r.cap and number(r.cap) or '-',
            tostring(r.start),r.demo and '1' or '0',r.pin and '1' or '0',number(r.price or 0),r.zone or 'W',
            r.prefer and '1' or '0',historyStr(r)},'\t')
    end
    lines[#lines+1]='END\t'..#data
    return table.concat(lines,'\n')
end
local function decode(text)
    if not text or not text:match('[\r\n]END\t%d+%s*$') then return end
    local data,seq,version={},nil,nil
    for line in text:gmatch('[^\r\n]+') do
        if not seq then
            version,seq=line:match('^EF([123])\t(%d+)$')
            seq=tonumber(seq)
            if not seq or seq<1 or seq>999999999999 then return end
        elseif line:match('^END\t%d+$') then
            if tonumber(line:match('%d+$'))==#data then return seq,data end
            return
        else
            local f={}
            for v in line:gmatch('[^\t]+') do f[#f+1]=v end
            if #f~=6+2*tonumber(version) or not validName(f[1]) then return end
            local r={name=f[1],qty=tonumber(f[2]),prod=tonumber(f[3]),use=tonumber(f[4]),
                cap=tonumber(f[5]),start=tonumber(f[6]),demo=f[7]=='1',pin=f[8]=='1'}
            if not validNumber(r.qty) or not validNumber(r.prod) or not validNumber(r.use) or
               (f[5]~='-' and (not validNumber(r.cap) or r.cap<r.qty)) or not r.start or
               not f[6]:match('^%d+$') or r.start>32503680000 then return end
            if #f==8 then r.price,r.zone=basePrice(r.name)
            else r.price=tonumber(f[9]);r.zone=f[10] end
            if not validNumber(r.price) or (r.zone~='W' and r.zone~='V') then return end
            r.prefer=f[11]=='1'
            if not unpackHistory(r,f[12]) then return end
            data[#data+1]=r
        end
    end
end
local function store(data)
    if readOnly then return false end
    local seq=revision+1
    -- 按实际读取成功的文件选另一个槽，兼容用户手动还原过的备份。
    local nextSlot=activeSlot==1 and 2 or 1
    local file=slots[nextSlot]
    local content=encode(data,seq)
    if decode(content)~=seq then return false end
    local ok=SKIN:WriteTextFile(file,content,'UTF-8')
    if not ok or decode(SKIN:ReadTextFile(file))~=seq then return false end
    rows,revision,activeSlot=data,seq,nextSlot
    return true
end
local function loadData()
    -- 旧存档没有价格，读取时按名称补全，保留原有库存、起算时间与置顶。
    local list=SKIN:ReadTextFile('@Resources\\Prices.tsv') or ''
    for name,area,value in list:gmatch('([^\t\r\n]+)\t([WV])\t(%d+)') do
        prices[name]={value=tonumber(value),zone=area}
    end
    local data=SKIN:ReadTextFile('@Resources\\Items.tsv') or ''
    for line in data:gmatch('[^\r\n]+') do
        local name,cat,py,short,alias=line:match('^([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t(.+)$')
        if name then
            local e={name=name,cat=cat,py=py,short=short,alias=alias,id=#book+1}
            book[e.id]=e
            byName[name]=e
        end
    end
    local found=false
    for slot,file in ipairs(slots) do
        local raw=SKIN:ReadTextFile(file)
        if raw~=nil then
            found=true
            local version=tonumber(raw:match('^EF(%d+)'))
            if version and version>3 then readOnly=true end
        end
        local seq,data=decode(raw)
        if seq and seq>revision then rows,revision,activeSlot=data,seq,slot end
    end
    -- 空文件、残缺存档和未来版本均不能当成首次安装。
    if found and revision==0 then readOnly=true end
    if readOnly then return end
    if revision==0 then
        -- 仅首次安装使用演示数字，不在发行包内附带个人校准记录。
        for _,v in ipairs({{'赤铜块',24000,600,700},{'息壤',12000,420,360},{'重息壤',1200,12,10},
          {'分离芯',900,66,60},{'衡息壤',36000,0,60},{'衡铜',18000,0,60}}) do
            rows[#rows+1]={name=v[1],qty=v[2],prod=v[3],use=v[4],start=os.time(),demo=true,pin=false}
            rows[#rows].price,rows[#rows].zone=basePrice(v[1])
        end
        store(rows)
    end
end
-- 按本机时间直接计算，休眠或关机也不需要逐分钟补循环。
-- 库存按完整分钟变化；耗尽 / 满仓在精确的那一秒切换状态。
local function estimate(r,now,override)
    local dt=math.max(0,now-r.start)
    local rate=override or rateOf(r)
    local qty=r.qty+rate*math.floor(dt/60)
    local sec=math.huge
    if rate<0 then
        sec=math.max(0,r.qty*60/(-rate)-dt)
        if sec<=0.000001 then qty=0;sec=0 end
    elseif rate>0 and r.cap then
        sec=math.max(0,(r.cap-r.qty)*60/rate-dt)
        if sec<=0.000001 then qty=r.cap;sec=0 end
    end
    return math.min(r.cap or math.huge,math.max(0,qty)),rate,sec
end
local function signal(s) flash=s;flashUntil=os.time()+4 end
local function pageCount(list) return math.max(1,math.ceil(#(list or visibleIndices())/6)) end
-- 两个地区独立计价。小时、日收入假定持续出售净产量，不把期初库存算作收入。
local function cash(v)
    if v>=10000000000 then return string.format('%.2f亿',v/100000000) end
    local s=string.format('%.0f',v):reverse():gsub('(%d%d%d)','%1,'):reverse()
    return (s:gsub('^,',''))
end
local function bills(now,when)
    local income={W=0,V=0}
    local stock={W=0,V=0}
    for _,r in ipairs(rows) do
        if inArea(r) and not r.demo and r.price and r.price>0 then
            local q,n=estimate(r,when)
            income[r.zone]=income[r.zone]+math.max(n,0)*r.price
            stock[r.zone]=stock[r.zone]+math.floor(q+0.000001)*r.price
        end
    end
    put('BillTitle',showValue and '库存估值 · 点击返回' or '预估收入 · 净产全售')
    put('HourLabel',showValue and '每分钟' or '每小时')
    put('DayLabel',showValue and (when>now and '届时货值' or '当前货值') or '每天')
    for _,z in ipairs({'W','V'}) do
        -- 先汇总基础金额再加成，显示时才取整，避免逐件取整累积误差。
        local active=area=='A' or area==z
        opt(z..'Region','FontColor',active and white or grey)
        put(z..'Hour',active and cash(payout(z,income[z]*(showValue and 1 or 60))) or '—',active and white or grey)
        put(z..'Day',active and cash(payout(z,showValue and stock[z] or income[z]*1440)) or '—',active and mint or grey)
        put(z..'Buff',active and (bonus[z] and '+20%' or '未开') or '',active and bonus[z] and gold or grey)
        opt(z..'Buff','SolidColor',active and (bonus[z] and '52492B' or '343A40') or '1E3031')
        opt(z..'Buff','ToolTipText',active and (regionNames[z]..'交易加成 · 点击'..(bonus[z] and '关闭' or '开启')..'。每张调度券有 20% 概率额外获得 1 张，按期望值估算。') or '点击左上角可切换地区')
    end
    opt('BillTap','ToolTipText','点击切换收入与库存货值。金色 +20% 表示已计入派驻交易加成的期望值，未扣据点额度。')
end
local function draw(now)
    local when=windowTime(now)
    local list=visibleIndices()
    if not folded then bills(now,when) end
    local first,seconds,hasSample,drained=nil,math.huge,false,0
    for _,idx in ipairs(list) do
        local r=rows[idx]
        local qty,net,sec=estimate(r,now)
        if net<0 then
            if sec==0 then drained=drained+1
            elseif sec<seconds then first,seconds=r,sec end
        end
        if r.demo then hasSample=true end
    end
    -- 迷你栏始终看当前时刻，切换前的预览和分页留待展开时恢复。
    if folded then
        local title=first and first.name or (#list==0 and '暂无物资' or (drained>0 and '请校准库存' or '库存稳定'))
        local hint=drained>0 and ('已耗尽 '..drained..' 项'..(first and ' · 下一项倒计时' or '')) or (first and '最先耗尽 · 剩余时间' or '暂无预计断料')
        if hasSample then hint='含示例 · '..hint end
        put('MiniName',title)
        put('MiniHint',(area=='A' and first and shortNames[first.zone] or regionNames[area])..' · '..hint,drained>0 and red or grey)
        put('MiniTime',first and duration(seconds) or '--:--:--',first and (seconds<=7200 and red or gold) or (drained>0 and red or mint))
        return
    end
    local status=when==now and '按分钟估算' or '未来库存预览'
    if readOnly then status='存档异常 · 只读'
    elseif revision==0 then status='未保存 · 检查权限'
    elseif now<flashUntil then status=flash
    elseif hasSample then status=when==now and '含示例 · 估算' or '含示例 · 预览' end
    put('Title',regionNames[area]..'  ▼')
    put('Live',status,readOnly and red or hasSample and gold or grey)
    local alert=drained>0 and ('已耗尽 '..drained..' 项'..(first and ' / 下一项' or '')) or '最先耗尽'
    if first and area=='A' then alert=alert..' · '..shortNames[first.zone]
    elseif drained==0 then alert=alert..' / 从现在起' end
    put('SoonTitle',alert,drained>0 and red or grey)
    if first then
        put('SoonName',first.name)
        put('SoonTime',duration(seconds),seconds<=7200 and red or gold)
        put('SoonWhen',seconds<86400000 and ('预计 '..os.date('%m/%d  %H:%M',now+math.ceil(seconds))..' 耗尽') or '按当前速率估算')
    else
        put('SoonName',#list==0 and '暂无物资' or (drained==#list and '库存已耗尽' or (drained>0 and '其余库存稳定' or '库存稳定')))
        put('SoonTime','--:--:--',mint)
        put('SoonWhen',drained>0 and '请校准缺料项' or '没有预计断料项')
    end
    put('QtyHead',when==now and '预计库存' or (periods[horizon]..'h 后库存'),when==now and grey or gold)
    for i=1,#periods do
        opt('Span'..i,'SolidColor',i==horizon and gold or '343A40')
        opt('Span'..i,'FontColor',i==horizon and '191D21' or white)
    end
    put('EtaHead',when==now and '剩余 / 历史' or '届时剩余')
    page=math.min(page,pageCount(list))
    put('Pageno',page..' / '..pageCount(list))
    group('EmptyGroup',#list==0)
    if #list==0 then put('Empty',readOnly and '请备份并检查 StateA.tsv 和 StateB.tsv 后刷新' or regionNames[area]..' · 点击右上角新增或截图导入') end
    put('Clean',confirming>now and '确认移除' or hasSample and '移除示例' or '回到首页')
    for i=1,6 do
        local r=rows[list[(page-1)*6+i]]
        group('Row'..i,r~=nil)
        if r then
            local q,n,s=estimate(r,when)
            local _,measured=rateOf(r)
            local tint=n<0 and (s<=7200 and red or gold) or (n>0 and mint or grey)
            local eta=n<0 and (s==0 and '已耗尽' or duration(s)) or
                (n==0 and '持平' or not r.cap and '持续增加' or s==0 and '已满仓' or duration(s))
            pic('Pic'..i,r.name)
            put('Item'..i,r.name)
            local prefix=(r.pin and '★ ' or '')..(area=='A' and shortNames[r.zone]..' ' or '')..(r.demo and '示例 ' or measured and '实测 ' or '')
            put('Hint'..i,prefix..os.date(area=='A' and '%H:%M' or '%m/%d %H:%M',r.start),measured and mint or grey)
            put('Qty'..i,fmt(q))
            put('Net'..i,(n>0 and '+' or '')..fmt(n),tint)
            put('Time'..i,eta,n>0 and r.cap and blue or tint)
            local sale=r.price>0 and ('   基础单价 '..number(r.price)..(r.zone=='W' and ' 武陵券' or ' 谷地券')..(bonus[r.zone] and '  +20%' or '')..'   每小时约 '..cash(payout(r.zone,math.max(n,0)*60*r.price))) or '   不计收入'
            opt('Tap'..i,'ToolTipText',regionNames[r.zone]..' · '..r.name..os.date('   %m/%d %H:%M',r.start)..'   生产 '..number(r.prod)..' / 分   消耗 '..number(r.use)..' / 分'..(r.cap and ('   上限 '..number(r.cap)) or '')..(r.demo and '   示例不计收入' or sale)..'   点击校准')
        end
    end
end
-- 全部地区下先选导入目的地。取消导入不会改变地区偏好或库存。
local function selectArea(code)
    area=code;page=1;confirming=0;flashUntil=0
    if not SKIN:WriteTextFile('StockRegion.txt',code,'UTF-8') then signal('地区未保存') end
end
function RegionMenu(importing)
    if folded or editing or scan or view then return end
    view=importing and 'destination' or 'regions'
    local counts={A=#rows,V=0,W=0}
    for _,r in ipairs(rows) do counts[r.zone]=counts[r.zone]+1 end
    put('RegionPrompt',importing and '选择截图所属地区' or '切换地区')
    for i=0,2 do
        local code=regions[i]
        local label=regionNames[code]..'   ·   '..counts[code]..' 项'
        put('Pick'..i,importing and i==0 and '取消' or label,not importing and code==area and gold or white)
    end
    group('RegionMenu',true);repaint()
end
function CloseRegions()
    if view~='regions' and view~='destination' then return end
    view=nil;group('RegionMenu',false);draw(os.time());repaint()
end
function PickRegion(i)
    if not regions[i] or (view~='regions' and view~='destination') then return end
    local importing=view=='destination'
    if not importing then selectArea(regions[i]) end
    CloseRegions()
    if importing and i~=0 then OpenScan(regions[i]) end
end
-- 折叠偏好和库存独立保存，切换视图不会重置任何物资的校准时间。
local function setFold(value)
    -- Rainmeter 的隐藏控件仍占用 Y 坐标。收起时同时移回顶部，避免透明区域挡住桌面。
    if value~=folded then
        for y in SKIN:GetVariable('PanelLevels',''):gmatch('%d+') do
            SKIN:Bang('!SetOptionGroup','Level'..y,'Y',value and '0' or y)
        end
    end
    folded=value
    group('FullFrame',not folded)
    homeVisible(not folded)
    group('Compact',folded)
    draw(os.time());repaint()
end
function ToggleFold()
    if editing or scan or view then return end
    setFold(not folded)
    SKIN:WriteTextFile('StockView.txt',folded and 'mini' or 'full','UTF-8')
end
function ToggleValue()
    showValue=not showValue;draw(os.time());repaint()
end
function ToggleBonus(i)
    local z=i==1 and 'W' or 'V'
    if area~='A' and area~=z then ToggleValue();return end
    bonus[z]=not bonus[z]
    local pref=(bonus.W and '1' or '0')..(bonus.V and '1' or '0')
    if not SKIN:WriteTextFile('StockBonus.txt',pref,'UTF-8') then signal('加成设置未保存') end
    draw(os.time());repaint()
end
-- 搜索结果按精确匹配、前缀、包含、拼音和别名排序。
local function find(query)
    local q=trim(query):lower():gsub('%s+','')
    local function has(str) return str:find(q,1,true) end
    local buckets={{},{},{},{}}
    for _,e in ipairs(book) do
        local rank
        if q=='' or e.name:lower()==q or e.py==q or e.short==q then rank=1
        elseif has(e.name:lower())==1 then rank=2
        elseif has(e.name:lower()) or has(e.py)==1 or has(e.short)==1 then rank=3
        elseif has(e.py) or has(e.short) or has(e.alias) or has(e.cat) then rank=4 end
        if rank then local b=buckets[rank];b[#b+1]=e end
    end
    hits={}
    for _,bucket in ipairs(buckets) do for _,e in ipairs(bucket) do hits[#hits+1]=e end end
    resultPage=1;lastQuery=query
end
local function showHits()
    put('Matches','生产物资   /   '..#hits..' 项')
    put('NoMatch',#hits>0 and '' or '没有匹配项，可直接保存自定义名称')
    put('ResultPage',resultPage..'/'..math.max(1,math.ceil(#hits/4)))
    for i=1,4 do
        local e=hits[(resultPage-1)*4+i]
        group('Match'..i,e~=nil)
        if e then
            put('Option'..i,e.name)
            local p=prices[e.name]
            local label=e.cat
            if p then label=shortNames[p.zone]..' · '..number(p.value) end
            put('Kind'..i,label)
            pic('Icon'..i,e.name)
        end
    end
end
local function fill(field,t)
    SKIN:Bang('!SetVariable','v'..field,t)
    if t=='' then SKIN:Bang('!TextEdit:Clear',field)
    else SKIN:Bang('!TextEdit:SetText',field,t) end
end
local function message(s) put('Message',s);repaint() end
local function setPrice(name,r)
    priceName=name
    -- OCR 更正物资名时，沿用目标物资的自定义设置，不能把空瓶的设置带到灌装品上。
    if fixing and not r then
        r=name==fixing.name and fixing or rows[scan.index[name]]
        pinned=r and r.pin or false
        put('Pin',pinned and '取消置顶' or '置顶')
        fill('Cap',r and r.cap and number(r.cap) or '')
    end
    local amount,region=priceFor(name,editArea)
    if r and r.price then amount,region=r.price,r.zone end
    zone=region
    put('Zone',regionNames[zone])
    fill('Price',number(amount))
end
function SwitchZone()
    if fixing then message('本批截图属于'..regionNames[scan.zone]..'，请按地区分批导入。');return end
    editArea=zone=='W' and 'V' or 'W'
    setPrice(trim(SKIN:GetVariable('vName','')))
    message('保存到'..regionNames[zone]..' · 已切换参考价，可自行修改')
end
function ResetPrice()
    setPrice(trim(SKIN:GetVariable('vName','')));message('已恢复参考单价，填 0 可排除收入。')
end
function SearchNow()
    if not editing then return end
    find(SKIN:GetVariable('vName',''));showHits();repaint()
end
function Choose(i)
    local e=hits[(resultPage-1)*4+i]
    if not editing or not e then return end
    fill('Name',e.name);find(e.name);showHits()
    if e.name~=priceName then setPrice(e.name) end
    SKIN:Bang('!TextEdit:Focus','Qty');repaint()
end
function Page(dir)
    if folded then return end
    if view then if view=='history' then HistoryPage(dir) end;return end
    if editing then
        local total=math.max(1,math.ceil(#hits/4))
        resultPage=(resultPage-1+dir)%total+1;showHits()
    elseif scan then
        scan.page=(scan.page-1+dir)%math.max(1,math.ceil(#scan.items/6))+1
        DrawScan()
    else
        page=(page-1+dir)%pageCount()+1;draw(os.time())
    end
    repaint()
end
local editorQty
function Edit(slot)
    if editing or view or folded or readOnly then return end
    editing=slot==0 and 0 or visibleIndex(slot)
    if not editing then return end
    local r=fixing or rows[editing]
    editArea=r and r.zone or area
    deleting=false;confirming=0;pinned=r and r.pin or false
    homeVisible(false)
    group('Editor',true)
    put('EditTitle',r and '校准库存' or '新增物资')
    put('Delete',r and '移除该项' or '清空输入')
    put('Pin',pinned and '取消置顶' or '置顶')
    local name=r and r.name or ''
    setPrice(name,r)
    editorQty=not fixing and r and tonumber(number(estimate(r,os.time()))) or nil
    fill('Name',name);fill('Qty',editorQty and number(editorQty) or '')
    fill('Prod',r and r.prod and number(r.prod) or '');fill('Use',r and r.use and number(r.use) or '')
    fill('Cap',r and r.cap and number(r.cap) or '')
    find(name);showHits()
    put('Message',r and ('上次记录 '..os.date('%m/%d %H:%M',r.start)..'  ·  单价填 0 不计收入') or '产消留空按 0 计算，单价填 0 不计收入')
    if fixing then
        put('EditTitle','核对识别结果')
        put('Save','确认这一行')
        put('Delete','清空输入')
        put('Message','请核对名称、库存与速率，填好再确认。')
        if fixing.warning then put('Message',fixing.warning..' · 核实后确认这一行',red) end
        fill('Qty',r.qty and number(r.qty) or '')
    else put('Save','保存并从现在开始推算') end
    SKIN:Bang('!SetUpdate','250')
    repaint()
end
function Cancel()
    SKIN:Bang('!TextEdit:Dismiss')
    editing=nil;deleting=false
    group('Editor',false)
    for i=1,4 do group('Match'..i,false) end
    if scan then
        fixing=nil;SKIN:Bang('!SetUpdate','500');DrawScan();repaint();return
    end
    homeVisible(true)
    SKIN:Bang('!SetUpdate','1000')
    draw(os.time());repaint()
end
function TogglePin()
    pinned=not pinned;put('Pin',pinned and '取消置顶' or '置顶');repaint()
end
local function removeAt(index)
    local out={}
    for i,r in ipairs(rows) do if index~=i then out[#out+1]=r end end
    return out
end
function DeleteItem()
    if not editing then return end
    if editing==0 then
        for _,k in ipairs({'Name','Qty','Prod','Use','Cap'}) do fill(k,'') end
        setPrice('');find('');showHits();message('已清空输入');return
    end
    if not deleting or os.time()>deleting then
        deleting=os.time()+5;put('Delete','确认移除');message('5 秒内再点一次移除该项');return
    end
    if store(removeAt(editing)) then signal('已移除');Cancel() else message('保存失败，请检查文件夹写入权限') end
end
function Clean()
    local out={}
    for _,r in ipairs(rows) do if not r.demo or not inArea(r) then out[#out+1]=r end end
    if #out==#rows then horizon=1;page=1
    elseif confirming>os.time() then
        if store(out) then signal('已保留手动校准项') else signal('写入失败') end
        confirming=0
    else confirming=os.time()+5;signal('再次点击确认') end
    draw(os.time());repaint()
end
function Commit()
    if not editing then return end
    local function get(k) return trim(SKIN:GetVariable('v'..k,'')) end
    local function read(k)
        local v=get(k)
        if v=='' then return 0 end
        if v:find('%.%d%d%d%d%d%d%d') then return nil end
        return tonumber(v)
    end
    local name=get('Name')
    if fixing and (name:find('^待确认') or get('Qty')=='' or get('Prod')=='' or get('Use')=='') then
        message('请补全名称及三个数值，零也要填。');return
    end
    if not validName(name) then message('请填写物资名称，避免特殊符号');return end
    local r={name=name,qty=read('Qty'),prod=read('Prod'),use=read('Use'),start=os.time(),pin=pinned}
    if name~=priceName then r.price,r.zone=priceFor(name,editArea)
    else r.price=read('Price');r.zone=zone end
    if not validNumber(r.price) then message('单价须为非负数，填 0 不计收入');return end
    if not validNumber(r.qty) or not validNumber(r.prod) or not validNumber(r.use) then
        message('数量和速率须为非负数，最多 6 位小数');return
    end
    if get('Cap')~='' then
        r.cap=read('Cap')
        if not validNumber(r.cap) or r.cap<r.qty then message('仓库上限不能小于库存，留空表示不限');return end
    end
    if fixing then
        r.start=fixing.start
        for _,key in ipairs({'name','qty','prod','use','pin','cap','start','price','zone'}) do fixing[key]=r[key] end
        fixing.flag='fixed';fixing.selected=true;fixing.checked=true;Cancel();return
    end
    local prior=rows[editing]
    -- 同名可以跨区共存。旧版已有重复行时仍允许逐行校准、改名或移除。
    if not prior or r.name~=prior.name or r.zone~=prior.zone then
        for i,other in ipairs(rows) do
            if i~=editing and other.name==r.name and other.zone==r.zone then
                message(regionNames[r.zone]..'已有同名物资，请直接校准原记录。');return
            end
        end
    end
    -- 改价格、置顶或改上限时不要把自动填入的预测库存当成新的实测数据。
    if prior and not prior.demo and r.name==prior.name and r.qty==editorQty and r.prod==prior.prod and r.use==prior.use and
       (r.price~=prior.price or r.zone~=prior.zone or r.cap~=prior.cap or r.pin~=prior.pin) and (not r.cap or prior.qty<=r.cap) then
        r.start=prior.start;r.qty=prior.qty;r.hist=prior.hist;r.prefer=prior.prefer
    else addPoint(r,prior,'manual',false) end
    local out=removeAt(editing)
    local dest=#out+1
    if editing>0 and rows[editing].pin==pinned then dest=editing
    elseif pinned then dest=1 end
    table.insert(out,dest,r)
    if not store(out) then message('未保存，请检查文件夹写入权限');return end
    if not inArea(r) then selectArea(r.zone) end
    for pos,idx in ipairs(visibleIndices()) do
        if idx==dest then page=math.ceil(pos/6);break end
    end
    resetView();signal('已保存 '..os.date('%H:%M'));Cancel()
end
-- INCLUDE_NOTIFICATIONS
-- 独立记录是否确认过说明。只有点击按钮才写入，不更改库存或原有折叠偏好。
local function resumeHome()
    setFold(not readOnly and (SKIN:ReadTextFile('StockView.txt') or ''):match('^mini')~=nil)
end
function AcceptWelcome()
    if view~='welcome' then return end
    if not SKIN:WriteTextFile('StockWelcome.txt','1','UTF-8') then signal('设置未保存') end
    view=nil;group('Welcome',false);resumeHome()
end
function Start()
    if started then return end
    area=(SKIN:ReadTextFile('StockRegion.txt') or ''):match('^([AWV])%s*$') or 'A'
    loadBonus();loadData();loadNotices();started=true
    if (SKIN:ReadTextFile('StockWelcome.txt') or ''):match('^1%s*$') then resumeHome()
    else
        view='welcome';homeVisible(false);group('Welcome',true);repaint()
    end
end
function Update()
    if not started then return 0 end
    if view=='welcome' then return #rows end
    local now=os.time()
    if not readOnly then tickNotices(now) end
    if view then TickPanel();return #rows end
    if editing then
        -- TextEdit 的提交操作只传入变量，不把用户文本作为 Lua 代码执行。
        SKIN:Bang('!TextEdit:Submit','Name')
        local q=SKIN:GetVariable('vName','')
        if trim(q)~=priceName then setPrice(trim(q)) end
        if q~=lastQuery then find(q);showHits() end
        if deleting and now>deleting then deleting=false;put('Delete','移除该项');put('Message','已取消移除') end
    elseif scan then PollScan()
    elseif lastSecond~=now then draw(now);lastSecond=now end
    return #rows
end
