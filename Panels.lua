-- 历史页面与区间修正页面共用主面板尺寸。退出时只恢复显示，不更改库存。
local function historyVisible(state)
    group('Timeline',state)
    if not state then
        for i=1,6 do group('Record'..i,false) end
    end
end
function BackHome()
    SKIN:Bang('!TextEdit:Dismiss')
    historyVisible(false);group('Adjust',false)
    view=nil;selectedPoint=nil
    homeVisible(true);draw(os.time());repaint()
end

-- 切换预览不改变页码、价格、库存基线或顶部的实时倒计时。
function Relative(i)
    if folded or view or scan or editing or not periods[i] then return end
    horizon=i;confirming=0;flashUntil=0
    draw(os.time());repaint()
end

-- 图中横轴按校准间隔分配，曲线和表格只显示同一页的真实库存记录。
local function chart(h,lo,hi)
    local min,max=math.huge,-math.huge
    for i=lo,hi do min=math.min(min,h[i].q);max=math.max(max,h[i].q) end
    local lines={'Rectangle 0,0,422,94,8 | Fill Color 30,48,49 | StrokeWidth 0'}
    local px,py
    for i=lo,hi do
        local x=hi==lo and 211 or 15+math.floor(392*(h[i].at-h[lo].at)/(h[hi].at-h[lo].at))
        local y=max==min and 38 or 62-math.floor(48*(h[i].q-min)/(max-min))
        if px then
            lines[#lines+1]=string.format('Line %d,%d,%d,%d | StrokeWidth 2 | Stroke Color %s',px,py,x,y,h[i].skip and 'FF8469' or '6ADED0')
        end
        lines[#lines+1]=string.format('Ellipse %d,%d,3,3 | Fill Color FFDA36 | StrokeWidth 0',x,y)
        px,py=x,y
    end
    for j=1,12 do
        opt('Plot',j==1 and 'Shape' or 'Shape'..j,lines[j] or 'Line 0,0,0,0 | StrokeWidth 0')
    end
    put('PlotFrom',hi>=lo and os.date('%m/%d %H:%M',h[lo].at) or '')
    put('PlotTo',hi>lo and os.date('%m/%d %H:%M',h[hi].at) or '')
    put('PlotRange',hi>=lo and ('库存 '..fmt(min)..' ～ '..fmt(max)) or '校准库存后生成曲线')
end
local function etaFor(r,rate)
    if not rate then return '暂无样本' end
    if rate==0 then return '持平' end
    if rate>0 and not r.cap then return '持续增加' end
    local _,_,seconds=estimate(r,os.time(),rate)
    return (rate<0 and '耗尽 ' or '满仓 ')..duration(seconds)
end
-- 一秒只更新与当前时钟有关的文字，避免编辑期间重画曲线或改写输入框。
function TickPanel()
    if view=='history' then
        local r=rows[chosen]
        put('TheoreticalTime',etaFor(r,tonumber(number(r.prod-r.use))))
        put('RealTime',etaFor(r,observed(r)))
    end
end
local function recordIndex(slot)
    return #(rows[chosen].hist or {})-(historyPage-1)*6-slot+1
end
local function historyCount()
    return math.max(1,math.ceil(#(rows[chosen].hist or {})/6))
end
local function drawHistory()
    local r=rows[chosen]
    local h=r.hist or {}
    local avg,elapsed=observed(r)
    local theoretical=tonumber(number(r.prod-r.use))
    local active=avg and r.prefer
    put('HistoryName',shortNames[r.zone]..' · '..r.name)
    put('Theoretical','理论  '..signed(theoretical)..' / 分',active and grey or gold)
    put('Real','实测  '..signed(avg)..' / 分',active and mint or white)
    put('TheoreticalTime',etaFor(r,theoretical))
    put('RealTime',etaFor(r,avg))
    put('HistMode',r.prefer and '优先实测' or '按理论值',r.prefer and mint or gold)
    put('HistInfo',avg and ('连续 '..fmt(elapsed/60)..' 分钟  ·  点记录可补记取货或入库') or
        (#h<2 and '请至少校准两次，间隔满 1 分钟后查看实测值。' or '有效区间不足 1 分钟，当前使用理论值。'),avg and grey or gold)
    put('HistPage',historyPage..' / '..historyCount())
    put('HistIndex','库存记录  ·  '..#h..' 次')
    local hi=#h-(historyPage-1)*6
    chart(h,math.max(1,hi-5),hi)
    for i=1,6 do
        local index=recordIndex(i);local v=h[index]
        group('Record'..i,v~=nil)
        if v then
            local amount,dt=interval(h,index)
            local speed=amount and 60*amount/dt
            local src=v.src=='ocr' and '截图' or v.src=='old' and '旧版' or '手动'
            put('Stamp'..i,os.date('%m/%d %H:%M',v.at)..'  '..src)
            put('Stock'..i,fmt(v.q))
            put('Flow'..i,fmt(v.p)..' / '..fmt(v.u))
            put('Slope'..i,(index>1 and v.skip) and '排除' or (v.delta~=0 and '*' or '')..signed(speed),
                v.skip and red or speed and (speed<0 and gold or mint) or grey)
        end
    end
    repaint()
end
function OpenHistory(slot)
    if view or editing or scan or folded or readOnly then return end
    local idx=visibleIndex(slot)
    if not rows[idx] then signal('请先添加物资');draw(os.time());repaint();return end
    chosen=idx;historyPage=1;view='history'
    homeVisible(false);historyVisible(true);drawHistory()
end
function HistoryPage(dir)
    historyPage=(historyPage-1+dir)%historyCount()+1;drawHistory()
end
function HistoryItem(dir)
    local list=visibleIndices()
    for pos,idx in ipairs(list) do
        if idx==chosen then
            chosen=list[(pos-1+dir)%#list+1];historyPage=1;drawHistory();return
        end
    end
end
local function saveChanges(r)
    local out=shallow(rows);out[chosen]=r
    return store(out)
end
function UseAverage()
    local r=shallow(rows[chosen])
    if r.demo then put('HistInfo','先用游戏内库存校准这条示例。',gold);repaint();return end
    r.prefer=not r.prefer
    if saveChanges(r) then drawHistory()
    else put('HistInfo','保存失败，请检查文件夹权限。',red);repaint() end
end
function AdjustOpen(slot)
    local r=rows[chosen]
    local idx=recordIndex(slot)
    if idx<=1 then put('HistInfo','第一条是起点，请点较新的那条记录修正该时段。',gold);repaint();return end
    selectedPoint=idx
    local a,b=r.hist[idx-1],r.hist[idx]
    historyVisible(false);view='adjust';group('Adjust',true)
    put('AdjustName',r.name)
    put('AdjustFrom',os.date('%m/%d %H:%M:%S',a.at)..'    库存 '..fmt(a.q))
    put('AdjustTo',os.date('%m/%d %H:%M:%S',b.at)..'    库存 '..fmt(b.q))
    fill('Taken',number(math.max(0,b.delta)));fill('Added',number(math.max(0,-b.delta)))
    put('AdjustNote',b.skip and '这段已排除。核对后可保存并重新计入。' or '已计入实测。只修改该时段的净产量。',gold)
    repaint()
end
function AdjustBack()
    SKIN:Bang('!TextEdit:Dismiss');group('Adjust',false)
    view='history';historyVisible(true);drawHistory()
end
function AdjustSave(skip)
    local r=shallow(rows[chosen]);r.hist=shallow(r.hist)
    local v=shallow(r.hist[selectedPoint])
    if not skip then
        local function field(k)
            local s=trim(SKIN:GetVariable(k,''))
            return s=='' and 0 or tonumber(s)
        end
        local taken,added=field('vTaken'),field('vAdded')
        if not validNumber(taken) or not validNumber(added) then
            put('AdjustNote','请填写非负数，空白按 0 计算。',red);repaint();return
        end
        v.delta=tonumber(number(taken-added))
    end
    v.skip=skip;r.hist[selectedPoint]=v
    if saveChanges(r) then AdjustBack()
    else put('AdjustNote','保存失败，请检查文件夹权限。',red);repaint() end
end
