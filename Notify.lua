-- 桌面通知与页面筛选、滚动预览彼此独立。只读取此刻的真实校准推算。
local leads={0,15,30,60,120}
local quietModes={{0,0},{23,7},{0,8},{2,10}}
local notice={low=true,full=true,lead=3,quiet=1}
local sent,waiting={},nil
local nextCheck,nextSend,serial=0,0,0
local lastDelivery='设置自动保存 · 测试按钮会立即发送一条通知'
local function saveNotices()
    local lines={table.concat({notice.low and 1 or 0,notice.full and 1 or 0,notice.lead,notice.quiet},' ')}
    for key in pairs(sent) do lines[#lines+1]=key end
    if not SKIN:WriteTextFile('StockNoticeState.tsv',table.concat(lines,'\n'),'UTF-8') then
        lastDelivery='通知设置写入失败，请检查皮肤目录权限'
    end
end
local function loadNotices()
    local data=SKIN:ReadTextFile('StockNoticeState.tsv') or ''
    local low,full,lead,quiet=data:match('^([01]) ([01]) (%d+) (%d+)')
    if leads[tonumber(lead)] and quietModes[tonumber(quiet)] then
        notice={low=low=='1',full=full=='1',lead=tonumber(lead),quiet=tonumber(quiet)}
        for key in data:gmatch('[^\r\n]+') do
            if key:match('^[WV]|[LF]|.+$') then sent[key]=true end
        end
    end
    -- 给刚加载的小组件留出校准和调整偏好的时间。
    nextCheck=os.time()+10
end
local function quietAt(hour)
    local q=quietModes[notice.quiet]
    if q[1]>q[2] then return hour>=q[1] or hour<q[2] end
    return hour>=q[1] and hour<q[2]
end
local function drawNotices()
    local function mark(id,on)
        opt(id,'SolidColor',on and gold or '343A40')
        opt(id,'FontColor',on and '191D21' or white)
    end
    put('NoticeLow',notice.low and '断料提醒 · 已开启' or '断料提醒 · 已关闭')
    put('NoticeFull',notice.full and '满仓提醒 · 已开启' or '满仓提醒 · 已关闭')
    mark('NoticeLow',notice.low);mark('NoticeFull',notice.full)
    for i=1,#leads do mark('Lead'..i,notice.lead==i) end
    for i=1,#quietModes do mark('Quiet'..i,notice.quiet==i) end
    put('NoticeStatus',lastDelivery,waiting and gold or grey)
end
function ShowNotices()
    if view or editing or scan or folded then return end
    view='notifications';confirming=0
    homeVisible(false)
    group('Notifications',true);drawNotices();repaint()
end
function CloseNotices()
    if view~='notifications' then return end
    group('Notifications',false);view=nil
    homeVisible(true);draw(os.time());repaint()
end
function ChangeNotice(kind,i)
    if view~='notifications' then return end
    if kind==1 then notice.low=not notice.low
    elseif kind==2 then notice.full=not notice.full
    elseif kind==3 and leads[i] then notice.lead=i
    elseif kind==4 and quietModes[i] then notice.quiet=i
    else return end
    lastDelivery='已保存 · 两个地区同时生效'
    nextCheck=os.time()+5
    saveNotices();drawNotices();repaint()
end

-- 同一物资、地区、方向在一次连续预警中只发一次。回到安全范围才允许再次触发。
local function dueNotices(now)
    local active,due={},{}
    for _,r in ipairs(rows) do
        if not r.demo then
            local _,rate,seconds=estimate(r,now)
            if seconds<=leads[notice.lead]*60 then
                local low=rate<0
                local key=r.zone..'|'..(low and 'L' or 'F')..'|'..r.name
                if not active[key] and not sent[key] and ((low and notice.low) or (not low and notice.full)) then
                    local event=low and '耗尽' or '满仓'
                    local eta=seconds<=0 and ('预计已'..event) or ('约 '..math.ceil(seconds/60)..' 分钟后'..event)
                    due[#due+1]={key=key,seconds=seconds,text=regionNames[r.zone]..' · '..r.name..'  '..eta}
                end
                active[key]=true
            end
        end
    end
    local changed=false
    for key in pairs(sent) do
        if not active[key] then sent[key]=nil;changed=true end
    end
    if changed then saveNotices() end
    table.sort(due,function(a,b) return a.seconds<b.seconds end)
    return due
end
local function launchNotice(now,due)
    serial=serial+1
    local id=tostring(now)..'-'..serial
    local title='终末地 · 通知测试'
    local a,b='Windows 桌面通知已连接','这是一条测试消息，不会修改库存。'
    if due then
        title='终末地 · '..#due..' 项库存提醒'
        a=due[1].text
        b=#due>2 and ('另有 '..(#due-1)..' 项，请查看库存面板') or (due[2] and due[2].text or '根据上次校准推算，请以游戏内库存为准。')
    end
    if not SKIN:WriteTextFile('StockNotice.tmp',table.concat({id,title,a,b},'\n'),'UTF-8') then
        lastDelivery='写入失败，请检查皮肤目录权限';nextSend=now+300;return
    end
    waiting={id=id,items=due,at=now}
    lastDelivery='正在发送通知…'
    SKIN:Bang('!CommandMeasure','NoticeService','Run')
end
function TestNotice()
    if view~='notifications' then return end
    local now=os.time()
    if waiting or now<nextSend and nextSend-now<=12 then lastDelivery='请稍候再测试'
    else launchNotice(now,nil) end
    drawNotices();repaint()
end
-- 只有系统接口接受请求才将物资标记为已提醒。失败时限频重试。
local function tickNotices(now)
    if waiting then
        local id,result=(SKIN:ReadTextFile('StockNoticeResult.tmp') or ''):match('^(%d+%-%d+)|(%a+)')
        if id~=waiting.id then
            if now-waiting.at<25 then return end
            result='timeout'
        end
        local ok=result=='sent' or result=='tray'
        if ok and waiting.items then
            for _,item in ipairs(waiting.items) do sent[item.key]=true end
            saveNotices()
        end
        local labels={sent='已提交通知 · 若未弹出，请检查 Windows 免打扰',
            tray='已提交系统托盘通知 · 请检查 Windows 通知设置',
            disabled='系统通知已关闭，请检查 Windows 通知设置',
            timeout='发送超时，请检查 Windows PowerShell 脚本权限'}
        lastDelivery=labels[result] or '通知发送失败，请检查 Windows 通知设置'
        nextSend=now+(ok and (result=='tray' and 12 or 3) or 300)
        waiting=nil
        if view=='notifications' then drawNotices();repaint() end
    end
    if now<nextCheck then return end
    nextCheck=now+10
    local due=dueNotices(now)
    if #due>0 and now>=nextSend and not quietAt(tonumber(os.date('%H',now))) then
        launchNotice(now,due)
        if view=='notifications' then drawNotices();repaint() end
    end
end

