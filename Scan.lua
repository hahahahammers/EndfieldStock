-- ===== 截图导入。待核对结果与正式存档分离，整批确认后才写入。 =====
local scanStatus={
  boot='正在启动本地文字识别…',ready='可截图了，3 分钟内自动接收新图片',
  busy='正在识别生产统计…',rows='已识别，可继续截图或核对后同步',
  language='请先在 Windows 安装简体中文文字识别',
  empty='没有读到图片，请复制截图后重试',layout='未识别到统计行，请用原图或单行截图再试',
  fail='识别未完成，请重新打开截图导入',ended='已停止接收，仍可核对并同步',
  timeout='启动超时，请检查脚本运行权限'
}
-- 一次截图会话只写入一个地区，库存、价格、上限及历史按地区和物资名匹配。
-- 导入期间正式存档不变。每批建立一次索引，避免每次绘制逐条扫描全部库存。
local function scanIndex(region)
    local index={}
    for i,r in ipairs(rows) do
        if r.zone==region then
            index[r.name]=index[r.name] and -1 or i
        end
    end
    return index
end
-- 以截图时刻的库存预测为参照。绝对容差避免小库存或轻微延迟反复误报。
local function anomaly(r,old)
    if not old or old.demo or not r.qty or not r.prod or not r.use then return end
    local expected,net=estimate(old,r.start)
    local discrepancy=math.abs(expected-r.qty)
    if discrepancy>math.max(50,expected*0.25,math.abs(net)*2) then
        return '预计 '..fmt(expected)..'，读到 '..fmt(r.qty),'库存偏差较大'
    end
    for _,k in ipairs({'prod','use'}) do
        local a,b=old[k],r[k]
        if math.abs(a-b)>=10 and math.max(a,b)>=4*math.min(a,b) then
            local name=k=='prod' and '生产' or '消耗'
            return name..'原为 '..fmt(a)..'，读到 '..fmt(b),name..'变化较大'
        end
    end
end
local function usable(r)
    return validName(r.name) and not r.name:find('^待确认') and validNumber(r.qty) and validNumber(r.prod)
        and validNumber(r.use) and (not r.cap or r.qty<=r.cap) and r.zone==scan.zone and scan.index[r.name]~=-1
        and (not r.warning or r.checked)
end
local function reason(r)
    local idx=scan.index[r.name]
    if idx==-1 then return '同名多项，请改名' end
    if r.cap and r.qty and r.qty>r.cap then return '超仓限，点此核对' end
    if r.warning and not r.checked then return r.warnLabel..' · 核对' end
    if not usable(r) then return '缺字段，点此补全' end
    if r.flag=='digits' then return '请核对库存' end
    if r.flag=='rate' then return '请核对产消' end
    if r.flag=='guess' or r.flag=='unknown' then return '请核对名称' end
    return (idx and '更新  ' or '新增  ')..os.date('%H:%M:%S',r.start)
end
local function hideScan()
    group('Import',false);group('ScanEmpty',false)
    for i=1,6 do group('ImpRow'..i,false) end
end
local function at(i) return scan.items[(scan.page-1)*6+i] end
function DrawScan()
    if not scan or editing then return end
    local total=#scan.items
    group('Import',true);group('ScanEmpty',total==0)
    put('ImpTitle','导入 · '..regionNames[scan.zone])
    put('ImpStatus',scan.note or scanStatus[scan.state] or scanStatus.fail,scan.note and red or gold)
    put('ImpHint',total>0 and '点击左侧选取。瓶罐请点名称核对内容物。' or '截取完整统计行，保留物资名称、竖线和右侧两列数值。')
    put('Ipage',scan.page..' / '..math.max(1,math.ceil(total/6)))
    local count,complete,alerts=0,0,0
    for _,r in ipairs(scan.items) do
        if r.warning and not r.checked then alerts=alerts+1 end
        if usable(r) then
            if r.flag=='exact' or r.checked or r.selected then complete=complete+1 end
            if r.selected then count=count+1 end
        end
    end
    put('ToggleAll',count>0 and count==complete and '取消全选' or '选正常项')
    put('Apply','确认同步  '..count..' 项')
    put('ImpPrice',alerts>0 and (alerts..' 项需要核对，请点红字修改。全选会跳过这些项。') or '同名保留自定价格，新物资匹配据点单价。',alerts>0 and red or grey)
    put('ImpCount',total==0 and '只在此页接收截图，取消后不修改库存。' or
        ('已选 '..count..' / '..total..' 项   ·   请核对黄色提示。未选中的物资保持原样。'))
    for i=1,6 do
        local r=at(i)
        group('ImpRow'..i,r~=nil)
        if r then
            put('Mark'..i,r.selected and '√' or '＋',r.selected and mint or grey)
            put('IName'..i,r.name)
            opt('Modify'..i,'ToolTipText',r.warning or '点击核对名称、库存和产消')
            put('INote'..i,reason(r),usable(r) and ((r.flag=='exact' or r.flag=='fixed') and grey or gold) or red)
            put('IQty'..i,r.qty and number(r.qty) or '—')
            put('IProd'..i,r.prod and number(r.prod) or '—')
            put('IUse'..i,r.use and number(r.use) or '—')
        end
    end
end
function OpenScan(destination)
    if editing or scan or view or folded or readOnly then return end
    destination=destination or area
    if not shortNames[destination] then RegionMenu(true);return end
    scanSerial=scanSerial+1
    local id=tostring(os.time())..tostring(scanSerial)
    scan={id=id,zone=destination,index=scanIndex(destination),state='boot',page=1,items={},seen={},seq=0,request=0,opened=os.time()}
    homeVisible(false)
    SKIN:WriteTextFile('StockPreview.tmp','','UTF-8')
    SKIN:WriteTextFile('StockControl.tmp',id..'|0','UTF-8')
    SKIN:Bang('!SetVariable','ScanID',id)
    SKIN:Bang('!UpdateMeasure','ScanService')
    SKIN:Bang('!CommandMeasure','ScanService','Run')
    SKIN:Bang('!SetUpdate','500')
    DrawScan();repaint()
end
function PasteNow()
    if not scan then return end
    if scan.state=='ended' or scan.state=='timeout' then
        scan.note='已停止接收，请先完成本次导入。'
    else
        scan.request=scan.request+1
        SKIN:WriteTextFile('StockControl.tmp',scan.id..'|'..scan.request,'UTF-8')
        scan.note=nil
    end
    DrawScan();repaint()
end
-- 只接受当前会话完整的结果。连续截图时，未改变的项目保留人工勾选与修正。
function PollScan()
    local raw=SKIN:ReadTextFile('StockPreview.tmp') or ''
    local id,seq,state=raw:match('^(%d+)|(%d+)|(%a+)')
    local age=os.time()-scan.opened
    if id~=scan.id or not raw:match('END%s*$') or not scanStatus[state] or tonumber(seq)<=scan.seq then
        if age>14 and scan.state=='boot' then scan.state='timeout';DrawScan()
        elseif age>205 and scan.state~='ended' and scan.state~='timeout' then scan.state='ended';DrawScan() end
        return
    end
    scan.seq=tonumber(seq);scan.state=state;scan.note=nil
    local ordinal=0
    for line in raw:gmatch('[^\r\n]+') do
        local name,q,p,u,t,f=line:match('^([^|]+)|(%d*)|(%d*)|(%d*)|(%d+)|(%a+)$')
        if name and validName(name) and tonumber(t)<=os.time()+10 and tonumber(t)>=scan.opened-10 then
            ordinal=ordinal+1
            -- PowerShell 按插入顺序返回整批结果，容器使用行号保留同名多行。
            local key=f=='container' and ordinal or name
            local old=scan.seen[key]
            if not old or old.source~=line then
                local idx=scan.index[name];local prev=idx and rows[idx]
                local r={source=line,name=name,qty=tonumber(q),prod=tonumber(p),use=tonumber(u),
                    cap=prev and prev.cap,start=tonumber(t),flag=f,pin=prev and prev.pin or false}
                r.price,r.zone=priceFor(name,scan.zone)
                if prev then r.price,r.zone=prev.price,prev.zone end
                r.warning,r.warnLabel=anomaly(r,prev)
                if f=='container' then
                    r.warning,r.warnLabel='请选择对应的空瓶罐或灌装品','请核对内容物'
                end
                r.selected=f=='exact' and usable(r) and byName[name]~=nil or false
                if old then scan.items[old.index]=r;r.index=old.index
                else table.insert(scan.items,r);r.index=#scan.items end
                scan.seen[key]=r
            end
        end
    end
    DrawScan()
end
function FixScan(i)
    local r=at(i);if not r then return end
    fixing=r;hideScan();Edit(0)
end
function MarkScan(i)
    local r=at(i);if not r then return end
    if not usable(r) then FixScan(i);return end
    scan.note=nil;r.selected=not r.selected;DrawScan();repaint()
end
function SelectScan()
    -- 全选保留已逐条核对的选择，不替用户确认未检查的可疑读数。
    local choose=false
    for _,r in ipairs(scan.items) do
        if usable(r) and (r.flag=='exact' or r.checked) and not r.selected then choose=true end
    end
    for _,r in ipairs(scan.items) do
        r.selected=choose and usable(r) and (r.flag=='exact' or r.checked or r.selected) or false
    end
    scan.note=nil;DrawScan();repaint()
end
function LeaveScan()
    SKIN:WriteTextFile('StockControl.tmp','','UTF-8')
    SKIN:Bang('!CommandMeasure','ScanService','Kill')
    SKIN:WriteTextFile('StockPreview.tmp','','UTF-8')
    scan=nil;fixing=nil;hideScan();Cancel()
end
function ApplyScan()
    local out,seen,count={}, {},0
    for i,r in ipairs(rows) do out[i]=r end
    for _,r in ipairs(scan.items) do
        if r.selected then
            if seen[r.name] or not usable(r) then
                scan.note='有同名或无效项目，请修改或只选一项。';DrawScan();repaint();return
            end
            seen[r.name]=true
            local idx=scan.index[r.name]
            if idx and r.flag~='fixed' then r.cap=rows[idx].cap;r.pin=rows[idx].pin end
            local rec=shallow(r)
            addPoint(rec,idx and rows[idx],'ocr',anomaly(rec,idx and rows[idx])~=nil)
            out[idx or (#out+1)]=rec;count=count+1
        end
    end
    if count==0 then scan.note='没有选中物资，请先核对并选取。';DrawScan();repaint();return end
    local ordered={}
    for _,p in ipairs({true,false}) do for _,r in ipairs(out) do if (r.pin or false)==p then table.insert(ordered,r) end end end
    if not store(ordered) then scan.note='保存失败，请检查皮肤文件夹权限。';DrawScan();repaint();return end
    page=1;resetView();signal('已同步 '..count..' 项');LeaveScan()
end
