-- 每个物资的校准值与历史一并写进轮换存档，避免 OCR 取消或写入失败产生假记录。
local view, chosen, historyPage, selectedPoint = nil,1,1,nil
local function shallow(t)
    local out={}
    for k,v in pairs(t) do out[k]=v end
    return out
end
local function point(r,source)
    return {at=r.start,q=r.qty,p=r.prod,u=r.use,src=source,delta=0,skip=false}
end
local function historyStr(r)
    if r.demo then return '-' end
    local out={}
    for i,v in ipairs(r.hist or {}) do
        out[i]=table.concat({tostring(v.at),number(v.q),number(v.p),number(v.u),v.src,number(v.delta),v.skip and '1' or '0'},',')
    end
    return #out>0 and table.concat(out,';') or '-'
end
local function unpackHistory(r,s)
    r.hist={}
    if not s or s=='-' then
        if not r.demo then r.hist[1]=point(r,'old') end
        return true
    end
    local last=0
    for segment in s:gmatch('[^;]+') do
        local a,b,c,d,e,f,g=segment:match('^(%d+),([%d.]+),([%d.]+),([%d.]+),(%a+),([%d.%-]+),([01])$')
        local v={at=tonumber(a),q=tonumber(b),p=tonumber(c),u=tonumber(d),src=e,delta=tonumber(f),skip=g=='1'}
        if not v.at or v.at<last or not validNumber(v.q) or not validNumber(v.p) or not validNumber(v.u)
            or not v.delta or math.abs(v.delta)>999999999 or #r.hist>=60 then return false end
        last=v.at;r.hist[#r.hist+1]=v
    end
    return #r.hist>0 and last==r.start
end
-- 正的 delta 表示已取走或出售，负数表示外部补入。异常区间默认不参与。
local function interval(h,i)
    local a,b=h[i-1],h[i]
    if not a or not b then return nil end
    local dt=b.at-a.at
    if dt<=0 or b.skip then return nil end
    return b.q-a.q+b.delta,dt
end
local function observed(r)
    local h=r.hist or {}
    local net,elapsed=0,0
    -- 以最近一次校准为终点，取最近约三小时的完整连续区间。
    -- 遇到手工排除的区间就从此断开，不用旧产线的趋势填补空缺。
    for i=#h,2,-1 do
        local amount,dt=interval(h,i)
        if not amount then break end
        net=net+amount;elapsed=elapsed+dt
        if elapsed>=10800 then break end
    end
    if elapsed<60 then return nil,elapsed end
    return tonumber(number(60*net/elapsed)),elapsed
end
local function rateOf(r)
    if r.prefer then
        local avg=observed(r)
        if avg then return avg,true end
    end
    return tonumber(number(r.prod-r.use)),false
end
local function addPoint(r,prior,source,exclude)
    local same=prior and not prior.demo and prior.name==r.name
    r.hist={};r.prefer=same and prior.prefer or false
    if same then
        for _,v in ipairs(prior.hist or {point(prior,'old')}) do
            if v.at<r.start then r.hist[#r.hist+1]=v end
        end
    end
    local v=point(r,source)
    local prev=r.hist[#r.hist]
    -- 满仓和耗尽时无法从仓储差额推断持续生产的速度。
    v.skip=prev and (exclude or r.qty==0 or (r.cap and r.qty>=r.cap)) or false
    r.hist[#r.hist+1]=v
    if #r.hist>60 then table.remove(r.hist,1) end
end
local function signed(v)
    if not v then return '—' end
    return (v>0 and '+' or '')..fmt(v)
end
-- 滚动预测只使用当前时间和点击的时长，不写入历史。
local function windowTime(now)
    return now+periods[horizon]*3600
end
local function resetView()
    horizon=1
end
