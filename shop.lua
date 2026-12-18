-- Payout shop for CC:Tweaked. Keep the computer and admin monitor private.
local cfg = dofile('shop_config.lua')
local lb = dofile('leaderboard_client.lua')
local pricesPath, colorsPath, namesPath, journalPath = '/shop_prices', '/shop_colors', '/shop_names', '/shop_open_purchase'
local MAX = 9000000000000
local function load(path, fallback)
  if not fs.exists(path) and fs.exists(path..'.bak') then fs.move(path..'.bak',path) end
  if not fs.exists(path) then return fallback end
  local f = assert(fs.open(path, 'r')); local s = f.readAll(); f.close()
  local ok, value = pcall(textutils.unserialize, s)
  assert(ok and type(value) == 'table', 'Damaged file: '..path)
  return value
end
local function save(path, value)
  -- Serialize before creating the temporary file, so a serialization error
  -- cannot leave an empty file that looks like an unfinished purchase.
  local serialized = textutils.serialize(value)
  local f = assert(fs.open(path..'.new', 'w')); f.write(serialized); f.close()
  if fs.exists(path..'.bak') then fs.delete(path..'.bak') end
  if fs.exists(path) then fs.move(path, path..'.bak') end
  fs.move(path..'.new', path)
end
local function clearJournal()
  if fs.exists(journalPath..'.bak') then fs.delete(journalPath..'.bak') end
  if fs.exists(journalPath..'.new') then fs.delete(journalPath..'.new') end
  if fs.exists(journalPath) then fs.delete(journalPath) end
end
local prices = load(pricesPath, {})
local itemColors = load(colorsPath, {})
local itemNames = load(namesPath, {})
-- Lower numbers appear first. Missing or unknown colours use the white rank.
local palette={
  {name='PURPLE',value=colors.purple}, {name='PINK',value=colors.magenta},
  {name='RED',value=colors.red}, {name='ORANGE',value=colors.orange},
  {name='YELLOW',value=colors.yellow}, {name='GREEN',value=colors.lime},
  {name='BLUE',value=colors.lightBlue}, {name='WHITE',value=colors.white},
}
local colorRanks={}
for i,c in ipairs(palette) do colorRanks[c.value]=i end
local function itemLess(a,b)
  local ar=colorRanks[itemColors[a.key]] or #palette
  local br=colorRanks[itemColors[b.key]] or #palette
  if ar~=br then return ar<br end
  if a.label~=b.label then return a.label<b.label end
  return a.key<b.key
end
local function locked()
  return fs.exists(journalPath) or fs.exists(journalPath..'.bak') or fs.exists(journalPath..'.new')
end
local admin = assert(peripheral.wrap(cfg.adminMonitor), 'Admin monitor missing')
admin.setTextScale(0.5)
local aw, ah = admin.getSize()
assert(aw >= 30 and ah >= 14, 'Admin monitor needs at least 30 x 14 characters')
assert(type(cfg.sides)=='table' and #cfg.sides==4, 'Configure four sides in shop_config.lua')
local monitors, drives, outputs, used = {}, {}, {}, {[cfg.adminMonitor]=true}
for i,side in ipairs(cfg.sides) do
  assert(type(side.monitor)=='string' and type(side.drive)=='string' and type(side.output)=='string', 'Configure monitor, drive and output for side '..i)
  assert(side.monitor~=side.drive and side.monitor~=side.output and side.drive~=side.output and not used[side.monitor] and not used[side.drive] and not used[side.output], 'Every monitor, drive and output must be unique')
  used[side.monitor],used[side.drive],used[side.output]=true,true,true
  local mon=assert(peripheral.wrap(side.monitor), 'Monitor missing: '..side.monitor)
  mon.setTextScale(0.5)
  local w,h=mon.getSize()
  assert(w>=39 and h>=6, 'Shop monitor needs at least 39 x 6 characters: '..side.monitor)
  monitors[i]={device=mon,w=w,h=h}; drives[side.drive]=i
  assert(peripheral.wrap(side.drive), 'Disk drive missing: '..side.drive)
  local out=assert(peripheral.wrap(side.output), 'Output inventory missing: '..side.output)
  assert(type(out.list)=='function' and type(out.size)=='function', 'Output inventory API missing: '..side.output)
  outputs[i]=out
end
local active,shop,sw,sh,output
local function selectSide(i)
  active=i; shop=monitors[i].device; sw,sh=monitors[i].w,monitors[i].h
  cfg.drive,cfg.output=cfg.sides[i].drive,cfg.sides[i].output; output=outputs[i]
end
selectSide(1)
local stockNames={}
for _,name in ipairs(cfg.stocks) do
  local p = assert(peripheral.wrap(name), 'Stock inventory missing: '..name)
  assert(not stockNames[name], 'Duplicate stock inventory: '..name); stockNames[name]=true
  assert(not used[name] and type(p.list)=='function' and (type(p.getItemDetail)=='function' or type(p.getItemMeta)=='function') and type(p.pushItems)=='function', 'Stock inventory API missing or conflicts with another device: '..name)
end
rednet.open(cfg.modem)
local speakers={}
for _,name in ipairs(cfg.speakers or (cfg.speaker and {cfg.speaker} or {})) do
  local device=peripheral.wrap(name)
  if device and type(device.playNote)=='function' then speakers[#speakers+1]=device end
end
local function play(instrument,volume,pitch)
  for _,speaker in ipairs(speakers) do pcall(speaker.playNote,instrument,volume,pitch) end
end
local function tone(i)
  play('harp', 0.6, math.max(0, math.min(24, i or 8)))
end
local thresholds={1,10,100,1000,10000,50000,100000,250000,500000,1000000,2500000,5000000,10000000,25000000,50000000,100000000,250000000,500000000,1000000000,10000000000}
local function celebrate(total)
  local level=1
  for i,v in ipairs(thresholds) do if total>=v then level=i end end
  if #speakers>0 then
    play(level>=15 and 'pling' or 'bell', 1, math.min(24,level+3))
    sleep(0.15)
    play(level>=10 and 'bell' or 'harp', 1, math.min(24,level+5))
    if level>=15 then sleep(0.15); play('pling', 1, 24) end
  end
end
local function cash(n) return string.format('%.0f', n or 0):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,','') end
local function key(item, detail, legacy)
  if legacy then
    -- Plethora 1.12 supplies damage and nbtHash, while modern CC uses nbt.
    local damage=detail.damage
    if damage==nil then damage=item.metadata end
    assert(damage~=nil, 'Plethora did not provide item metadata for '..tostring(item.name))
    return item.name..'|plethora:'..tostring(damage)..':'..tostring(detail.nbtHash or '')
  end
  return item.name..'|'..(item.nbt or '')
end
local function scan()
  local map={}
  for _,name in ipairs(cfg.stocks) do
    local inv=peripheral.wrap(name)
    for slot,item in pairs(inv.list()) do
      local legacy=type(inv.getItemDetail)~='function'
      -- Plethora's list already contains damage and nbtHash, so only fetch
      -- expensive display details once per distinct variant, not per slot.
      local k=key(item,item,legacy); local row=map[k]
      if not row then
        local detail=(legacy and inv.getItemMeta(slot) or inv.getItemDetail(slot))
        assert(type(detail)=='table', 'Item details missing in '..name..' slot '..slot)
        if legacy then assert(key(item,detail,true)==k, 'Item changed during scan') end
        row={key=k, name=item.name, nbt=item.nbt, label=itemNames[k] or detail.displayName or item.name, count=0, max=detail.maxCount or 64, slots={}}
        map[k]=row
      end
      row.count=row.count+item.count
      row.slots[#row.slots+1]={inv=name, slot=slot, count=item.count}
    end
  end
  local rows={} for _,r in pairs(map) do rows[#rows+1]=r end
  table.sort(rows,itemLess)
  return rows, map
end
local catalog, byKey = {}, {}
local cart, current, page, apage = {}, 'welcome', 1, 1
local account, cardLabel, pin, balance = nil, nil, '', nil
local status, astatus = 'Insert disk or press START', 'Tap an item to set its price'
local selected, digits, cartPage, adminMode = nil, '', 1, 'price'
local lastTouch, frame, pending, poisoned = os.clock(), false, nil, false
local animFrame=0
local priceRevision, confirmRevision, confirmTotal = 0, nil, nil
local function refresh() catalog, byKey = scan() end
local function reset(message)
  account, cardLabel, pin, balance = nil,nil,'',nil
  cart, current, page, cartPage = {},'welcome',1,1
  status=message or 'Insert disk or press START'
end
local function card()
  local ok, id=pcall(disk.getID,cfg.drive)
  if ok and type(id)=='number' then return id end
end
local function label()
  local ok,s=pcall(disk.getLabel,cfg.drive)
  return ok and type(s)=='string' and s~='' and s or 'Card'
end
local function acceptCard()
  local id,name=card(),label()
  local ok=pcall(disk.eject,cfg.drive)
  if not ok then status='Failed to eject disk'; return end
  if pending or account then status='Session active: please wait'; return end
  if not id then status='Invalid bank disk'; return end
  account,cardLabel,pin=id,name,''
  current='pin'; lastTouch=os.clock(); status='Enter PIN'
end
local function offered()
  local t={} for _,r in ipairs(catalog) do if type(prices[r.key])=='number' and prices[r.key]>0 then t[#t+1]=r end end return t
end
local function cartRows()
  local t={} for k,n in pairs(cart) do if n>0 and byKey[k] then t[#t+1]=byKey[k] end end
  table.sort(t,itemLess); return t
end
local function total()
  local n=0 for k,q in pairs(cart) do n=n+(prices[k] or 0)*q end return n
end
local function drawText(m,x,y,s,fg,bg)
  local w,h=m.getSize(); if y<1 or y>h or x>w then return end
  m.setTextColor(fg or colors.white); m.setBackgroundColor(bg or colors.black); m.setCursorPos(x,y); m.write(tostring(s):sub(1,w-x+1))
end
local function bar(m,y,s,bg,fg)
  local w=m.getSize(); m.setBackgroundColor(bg); m.setTextColor(fg or colors.white); m.setCursorPos(1,y)
  m.write((s..string.rep(' ',w)):sub(1,w))
end
-- All customer touch areas are registered as they are drawn, so the layout
-- remains usable on different monitor sizes and on both rows of a button.
local shopHits={}
local function hit(x,y,w,h,action,value)
  shopHits[#shopHits+1]={x=x,y=y,w=w,h=h,action=action,value=value}
end
local function centered(y,s,fg,bg)
  s=tostring(s):sub(1,sw)
  drawText(shop,math.floor((sw-#s)/2)+1,y,s,fg,bg)
end
local function shopButton(x,y,w,h,label,bg,action,value)
  for line=y,y+h-1 do drawText(shop,x,line,string.rep(' ',w),colors.white,bg) end
  label=tostring(label):sub(1,w)
  drawText(shop,x+math.floor((w-#label)/2),y+math.floor((h-1)/2),label,colors.white,bg)
  hit(x,y,w,h,action,value)
end
local function displayHeader(m,w,title)
  bar(m,1,'',colors.brown)
  local left,right='DISK INSIDE','ITEM COLLECT'
  local accent=frame and colors.yellow or colors.white
  drawText(m,1,1,left,accent,colors.brown)
  drawText(m,w-#right+1,1,right,accent,colors.brown)
  local room=w-#left-#right-2
  title=tostring(title or ''):sub(1,room)
  drawText(m,math.floor((w-#title)/2)+1,1,title,colors.lime,colors.brown)
end
-- Advanced monitors use 2 x 3 subpixels per character. Each cell has two
-- colours, so map any extra shades to the nearer of its two main colours.
local artRGB={['0']={240,240,240},['1']={242,178,51},['4']={222,222,108},
  ['6']={242,178,204},['7']={76,76,76},['8']={153,153,153},
  ['c']={127,102,76},['e']={204,76,76},['f']={17,17,17}}
local function artDistance(a,b)
  local x,y=artRGB[a],artRGB[b]
  return (x[1]-y[1])^2+(x[2]-y[2])^2+(x[3]-y[3])^2
end
local function paintFine(m,x,y,w,h,sample)
  for row=0,h-1 do
    local chars,front,back={},{},{}
    for col=0,w-1 do
      local pixels,counts,order={},{},{}
      for dy=0,2 do for dx=0,1 do
        local color=sample(col*2+dx,row*3+dy,w*2,h*3)
        pixels[#pixels+1]=color
        if not counts[color] then counts[color]=0; order[#order+1]=color end
        counts[color]=counts[color]+1
      end end
      table.sort(order,function(a,b) if counts[a]==counts[b] then return a<b end return counts[a]>counts[b] end)
      local bg=order[1]; local fg=order[2] or bg
      for i=1,6 do
        if pixels[i]~=bg and pixels[i]~=fg then pixels[i]=artDistance(pixels[i],bg)<=artDistance(pixels[i],fg) and bg or fg end
      end
      if pixels[6]==fg and fg~=bg then fg,bg=bg,fg end
      local mask=0
      for i=1,5 do if pixels[i]==fg and fg~=bg then mask=mask+2^(i-1) end end
      chars[#chars+1]=fg==bg and ' ' or string.char(128+mask)
      front[#front+1]=fg; back[#back+1]=bg
    end
    m.setCursorPos(x,y+row); m.blit(table.concat(chars),table.concat(front),table.concat(back))
  end
end
local function sparkle(x,y,w,h,phase)
  return ((x*7+y*11+phase*3)%53==0) and (y<3 or x<2 or x>w-3)
end
local function winePixel(x,y,w,h)
  local cx=math.floor(w/2); local phase=animFrame%16
  local dx=math.abs(x-cx)
  if sparkle(x,y,w,h,phase) then return '4' end
  if y==1 and dx<=math.floor(w*0.32) then return '0' end
  if y>=2 and y<=6 then
    local edge=math.max(2,math.floor(w*0.32)-(y-2))
    if dx==edge then return '0' end
    if dx<edge and y>=3 then
      if dx==edge-1 and (y+phase)%5<2 then return '6' end
      return 'e'
    end
  end
  if y==7 and dx<=2 then return '0' end
  if y>=8 and y<=9 and dx==0 then return '0' end
  if y==10 and dx<=4 then return '8' end
  return 'f'
end
local function beerPixel(x,y,w,h)
  local phase=animFrame%16
  local l,r=2,w-6
  if sparkle(x,y,w,h,phase) then return '4' end
  if y>=3 and y<=9 and (x==l or x==r) then return '0' end
  if y==10 and x>=l and x<=r then return '8' end
  if x>l and x<r and y>=4 and y<=9 then
    if x==l+1 or (x*5+y*3+phase)%29==0 then return '4' end
    return '1'
  end
  if y>=1 and y<=3 and x>=l and x<=r then
    if y==1 and (x+phase)%5==0 then return '8' end
    return '0'
  end
  if (x==r+1 and (y==4 or y==8)) or (x==r+2 and y>=4 and y<=8) then return '8' end
  return 'f'
end
local function renderWelcome(m,w,busy,success,message,interactive)
  m.setBackgroundColor(colors.black); m.clear(); displayHeader(m,w,'TIKI BAR')
  local artWidth=math.max(8,math.min(12,math.floor((w-19)/2)))
  paintFine(m,1,2,artWidth,4,winePixel)
  paintFine(m,w-artWidth+1,2,artWidth,4,beerPixel)
  local function middle(y,text,fg)
    local width=w-2*artWidth
    text=text:sub(1,width)
    drawText(m,math.floor((w-#text)/2)+1,y,text,fg or colors.white,colors.black)
  end
  middle(2,'~ TIKI BAR ~',frame and colors.yellow or colors.lime)
  middle(3,busy and 'PLEASE WAIT' or (success and 'COLLECT YOUR ITEMS' or 'INSERT BANK DISK'),colors.white)
  middle(4,busy and 'BAR IN USE' or (success and 'THANK YOU!' or 'FRESH DRINKS'),colors.lightBlue)
  if not busy then
    local bw=math.min(16,w-2*artWidth); local bx=math.floor((w-bw)/2)+1
    if interactive then shopButton(bx,5,bw,1,success and 'DONE' or 'START',colors.green,success and 'cancel' or 'start')
    else drawText(m,bx,5,(success and '      DONE      ' or '     START      '):sub(1,bw),colors.white,colors.green) end
  end
  bar(m,6,' '..(message or ''),colors.gray,colors.white)
end
local function itemColor(k)
  for _,c in ipairs(palette) do if c.value==itemColors[k] then return c.value end end
  return colors.white
end
local function pageSize() return 1 end
local function renderShop()
  shopHits={}
  if current=='welcome' or current=='wait_card' or current=='success' then
    renderWelcome(shop,sw,false,current=='success',locked() and 'ORDER LOCKED - CONTACT ADMIN' or status,true)
    return
  end
  shop.setBackgroundColor(colors.black); shop.clear()
  displayHeader(shop,sw,current=='pin' and ('PIN: '..string.rep('*',#pin)) or (current=='catalog' and 'OFFERS' or current=='cart' and 'CART' or 'TIKI BAR'))
  bar(shop,2,' '..(locked() and 'ORDER LOCKED - CONTACT ADMIN' or status),colors.gray,colors.white)
  if current=='pin' then
    shopButton(sw-10,2,10,1,'CANCEL',colors.red,'cancel')
    local numbers={'1','2','3','4','5','6','7','8','9','C','0','OK'}
    local w=math.floor((sw-4)/3)
    local start=math.floor((sw-(3*w+2))/2)+1
    for i,k in ipairs(numbers) do
      local col=(i-1)%3; local row=math.floor((i-1)/3)
      shopButton(start+col*(w+1),3+row,w,1,k,k=='OK' and colors.green or (k=='C' and colors.red or colors.blue),'pin',k)
    end
  elseif current=='confirm' then
    centered(3,'TOTAL: $'..cash(total()),colors.yellow)
    centered(4,'Items will be sent to the output',colors.white)
    shopButton(2,5,18,1,'BUY',colors.green,'purchase')
    shopButton(22,5,14,1,'BACK',colors.red,'back')
  else
    local rows=current=='cart' and cartRows() or offered()
    local p=current=='cart' and cartPage or page
    local pages=math.max(1,#rows); p=math.min(p,pages)
    if current=='cart' then cartPage=p else page=p end
    local r=rows[p]
    if r then
      local name=r.label
      local width=sw-8
      local offset=#name>width and animFrame%(#name-width+1) or 0
      drawText(shop,2,3,name:sub(offset+1,offset+width),itemColor(r.key),colors.black)
      local info='$'..cash(prices[r.key])..'  x'..(cart[r.key] or 0)..'  Stock:'..r.count..'  '..p..'/'..pages
      drawText(shop,2,4,info,colors.yellow,colors.black)
      shopButton(2,5,5,1,'<',colors.blue,'prev')
      shopButton(8,5,5,1,'>',colors.blue,'next')
      shopButton(14,5,5,1,'-',colors.red,'remove',r.key)
      shopButton(20,5,5,1,'+',colors.green,'add',r.key)
    else centered(3,current=='cart' and 'Cart is empty' or 'No items available',colors.lightGray) end
    shopButton(27,5,12,1,'CHECKOUT',colors.green,'checkout')
    shopButton(2,6,14,1,current=='cart' and 'OFFERS' or 'CART',colors.purple,'toggle')
    shopButton(17,6,12,1,'EXIT',colors.red,'end')
    drawText(shop,30,6,'$'..cash(total()),colors.lime,colors.black)
  end
end

local adminHits={}
local adminUnlocked, adminInput, adminLastTouch = false, '', os.clock()
local adminPasswordInput = ''
local function renderTerminal()
  term.setBackgroundColor(colors.black); term.setTextColor(colors.white)
  term.clear(); term.setCursorPos(1,1)
  term.write('TIKI BAR - ADMIN')
  term.setCursorPos(1,3)
  if adminUnlocked and adminMode=='name' and selected then
    term.write('Enter item name:')
    term.setCursorPos(1,4); term.write(adminInput:sub(-term.getSize()))
    term.setCursorPos(1,6); term.write('Enter = save  |  Esc = cancel')
    term.setCursorPos(1,7); term.write('Empty name restores the original.')
  elseif adminUnlocked then
    term.write('Admin signed in.')
    term.setCursorPos(1,4); term.write('Use the admin monitor to change settings.')
  else
    term.write('Enter password and press Enter:')
    term.setCursorPos(1,4); term.write(string.rep('*',#adminPasswordInput))
    term.setCursorPos(1,6); term.write(astatus:sub(1,term.getSize()))
  end
end
local function adminHit(x,y,w,h,action,value)
  adminHits[#adminHits+1]={x=x,y=y,w=w,h=h,action=action,value=value}
end
local function adminButton(x,y,w,h,label,bg,action,value,fg)
  for line=y,y+h-1 do drawText(admin,x,line,string.rep(' ',w),colors.white,bg) end
  label=tostring(label):sub(1,w)
  drawText(admin,x+math.floor((w-#label)/2),y+math.floor((h-1)/2),label,fg or colors.white,bg)
  adminHit(x,y,w,h,action,value)
end
local function adminPageSize() return math.floor((ah-7)/2) end
local function adminKeyLayout()
  local width=math.floor((aw-4)/3)
  return math.floor((aw-(width*3+2))/2)+1,3,width
end
local function adminColorLayout()
  local width=math.floor((aw-3)/2)
  return math.floor((aw-(width*2+1))/2)+1,3,width
end
local function renderAdmin()
  adminHits={}
  admin.setBackgroundColor(colors.black); admin.clear()
  if not adminUnlocked then
    bar(admin,1,' ADMIN LOGIN',colors.black,colors.yellow)
    bar(admin,3,' Enter password on the computer',colors.gray,colors.white)
    bar(admin,5,' Then press Enter',colors.gray,colors.white)
  elseif selected and adminMode=='name' then
    bar(admin,1,' ITEM NAME',colors.black,colors.yellow)
    bar(admin,2,' '..adminInput:sub(-aw+2),colors.gray,colors.white)
    bar(admin,4,' Type on the computer',colors.black,colors.white)
    bar(admin,6,' Enter = save | Esc = cancel',colors.black,colors.white)
    bar(admin,8,' Empty name restores original',colors.black,colors.lightGray)
    adminButton(2,ah-3,math.min(16,aw-2),3,'CANCEL',colors.red,'text_cancel')
  elseif selected then
    local r=byKey[selected]
    bar(admin,1,' '..(r and r.label or 'ITEM'),colors.black,colors.yellow)
    if adminMode=='color' then
      bar(admin,2,' SHOP COLOR',colors.gray,colors.yellow)
      local x,y,w=adminColorLayout()
      for i,c in ipairs(palette) do
        local col=(i-1)%2; local row=math.floor((i-1)/2)
        local label=(itemColors[selected]==c.value and '*' or '')..i..' '..c.name
        local fg=(c.value==colors.white or c.value==colors.yellow or c.value==colors.lime) and colors.black or colors.white
        adminButton(x+col*(w+1),y+row*2,w,2,label,c.value,'color',c.value,fg)
      end
      local bw=math.min(aw-2,17)
      adminButton(math.floor((aw-bw)/2)+1,ah-3,bw,3,'BACK',colors.blue,'color_back')
    else
      bar(admin,2,' PRICE $'..(digits=='' and '0' or cash(tonumber(digits))),colors.gray,colors.yellow)
      local x,y,w=adminKeyLayout()
      local keys={'1','2','3','4','5','6','7','8','9','C','0','OK'}
      for i,k in ipairs(keys) do
        local col=(i-1)%3; local row=math.floor((i-1)/3)
        adminButton(x+col*(w+1),y+row*2,w,2,k,k=='OK' and colors.green or (k=='C' and colors.red or colors.blue),'key',k)
      end
      local bw=math.floor((aw-4)/3)
      adminButton(2,ah-3,bw,3,'COLOR',colors.purple,'choose_color')
      adminButton(3+bw,ah-3,bw,3,'NAME',colors.blue,'choose_name')
      adminButton(4+2*bw,ah-3,bw,3,'BACK',colors.gray,'close')
    end
  else
    bar(admin,1,'  ADMIN / STOCK',colors.black,colors.yellow)
    local perPage=adminPageSize()
    local pages=math.max(1,math.ceil(#catalog/perPage)); apage=math.min(apage,pages)
    bar(admin,2,' TAP AN ITEM',colors.gray,colors.yellow)
    drawText(admin,2,3,'PAGE '..apage..' / '..pages,colors.lightBlue)
    for i=1,perPage do
      local r=catalog[(apage-1)*perPage+i]
      if r then
        local y=4+(i-1)*2; local bg=i%2==0 and colors.gray or colors.black
        for line=y,y+1 do drawText(admin,2,line,string.rep(' ',aw-2),colors.white,bg) end
        drawText(admin,2,y,('[*] '..r.label):sub(1,aw-2),itemColor(r.key),bg)
        drawText(admin,2,y+1,('$'..cash(prices[r.key] or 0)..' ['..r.count..']'):sub(1,aw-2),colors.yellow,bg)
        adminHit(2,y,aw-2,2,'select',r.key)
      end
    end
    local bw=math.floor((aw-5)/4); local x=math.floor((aw-(4*bw+3))/2)+1
    adminButton(x,ah-3,bw,3,'<',colors.blue,'prev')
    adminButton(x+bw+1,ah-3,bw,3,'>',colors.blue,'next')
    adminButton(x+2*(bw+1),ah-3,bw,3,'SCAN',colors.green,'refresh')
    adminButton(x+3*(bw+1),ah-3,bw,3,'LOCK',colors.red,'lock')
  end
  bar(admin,ah,locked() and ' CHECK OPEN ORDER' or (' '..astatus),locked() and colors.red or colors.gray)
end
local function bank(kind, amount, callback)
  if poisoned then callback(nil,'Restart required'); return end
  if pending then return end
  local msg=kind=='bal' and {'bal',account,cfg.atm,pin} or {'wit',account,amount,cfg.atm,pin}
  pending={kind=kind, callback=callback, timer=os.startTimer(6)}
  if not rednet.send(cfg.bank,msg,'banking') then local p=pending; pending=nil; poisoned=true; p.callback(nil,'Send failed') end
end
local function purchase()
  if locked() then status='Open order: contact admin'; return end
  if not account then reset('Please sign in again'); return end
  refresh()
  local rows=cartRows(); local amount=total()
  if confirmRevision~=priceRevision or confirmTotal~=amount then current='cart'; status='Price changed: please review'; return end
  for k,q in pairs(cart) do
    if q>0 and (not byKey[k] or not prices[k]) then current='cart'; status='Item is no longer available'; return end
  end
  if #rows==0 or amount<=0 or amount>MAX then status='Invalid cart or total'; return end
  if next(output.list()) then status='Please empty the output chest first'; return end
  local plan, outslot={},1
  for _,r in ipairs(rows) do
    local q=cart[r.key]
    if not prices[r.key] or q>r.count then status='Stock or price has changed'; return end
    local left=q
    while left>0 do
      if outslot>output.size() then status='Output chest is too small'; return end
      local limit=math.min(r.max,output.getItemLimit and output.getItemLimit(outslot) or 64); if limit<1 then status='Invalid output chest'; return end
      local n=math.min(left,limit); plan[#plan+1]={key=r.key, name=r.label, count=n, output=outslot}; left=left-n; outslot=outslot+1
    end
  end
  -- Plethora resolves transfer names relative to the source inventory. A
  -- side like "top" on the computer is not automatically a valid target.
  local checked={}
  for _,r in ipairs(rows) do
    for _,source in ipairs(r.slots) do
      if not checked[source.inv] then
        local inv=peripheral.wrap(source.inv)
        if type(inv.getItemMeta)=='function' and type(inv.getItemDetail)~='function' then
          if type(inv.getTransferLocations)~='function' then
            status='Cannot verify output: contact admin'; astatus='No getTransferLocations: '..source.inv; return
          end
          local ok,locations=pcall(inv.getTransferLocations)
          local found=false
          if ok and type(locations)=='table' then
            for _,location in pairs(locations) do if location==cfg.output then found=true; break end end
          end
          if not found then
            status='Output unreachable: contact admin'; astatus='Output '..cfg.output..' not a target for '..source.inv; return
          end
        end
        checked[source.inv]=true
      end
    end
  end
  if balance and amount>balance then status='Insufficient balance'; return end
  local j={state='waiting_bank', account=account, name=cardLabel, amount=amount, plan=plan, side=active, output=cfg.output, time=os.epoch('utc')}
  save(journalPath,j)
  status='Processing bank payment ...'
  bank('wit',amount,function(ok,result)
    if ok==nil then status='Uncertain bank response: contact admin'; tone(2); return end
    if not ok then clearJournal(); status='Bank declined payment: '..tostring(result); tone(2); return end
    j.state='paid'; j.balance=tonumber(result); save(journalPath,j)
    if j.balance then lb.balance(j.account,j.name,j.balance) end
    balance=j.balance
    -- One fresh scan for the whole order: large modded chests may have hundreds of slots.
    local _, available=scan()
    for _,step in ipairs(j.plan) do
      local r=available[step.key]; local left=step.count
      if not r then status='Item missing: contact admin'; return end
      for _,source in ipairs(r.slots) do
        if left>0 and source.count>0 then
          -- CC's serializer rejects shared table references. Keep a separate
          -- copy instead of pointing current at the same table as plan[].
          j.state='delivering'; j.current={key=step.key,name=step.name,count=step.count,output=step.output}; j.remaining=left; save(journalPath,j)
          local inv=peripheral.wrap(source.inv)
          local moved=inv.pushItems(cfg.output,source.slot,math.min(left,source.count),step.output)
          moved=moved or 0; source.count=source.count-moved
          left=left-moved; j.remaining=left; save(journalPath,j)
        end
      end
      if left>0 then status='Incomplete delivery: contact admin'; return end
      j.current=nil; j.remaining=nil; step.delivered=true; save(journalPath,j)
    end
    j.state='complete'; save(journalPath,j); clearJournal()
    reset('Thank you! Collect items from output.'); current='success'
    refresh(); celebrate(amount)
  end)
end
local function shopTouch(x,y)
  if pending then return end
  local action,value
  for _,area in ipairs(shopHits) do
    if x>=area.x and x<area.x+area.w and y>=area.y and y<area.y+area.h then
      action,value=area.action,area.value; break
    end
  end
  if action=='start' then
    if card() then acceptCard() else current='wait_card'; status='Please insert your bank disk' end
  elseif action=='cancel' then
    reset()
  elseif action=='pin' then
    local k=value
    if k=='C' then pin=pin:sub(1,-2)
    elseif k=='OK' and #pin>0 then
      if not account then reset('Please sign in again'); return end
      local loginAccount=account
      status='Contacting bank ...'
      bank('bal',nil,function(ok,result)
        if ok and account==loginAccount and tonumber(result) then balance=tonumber(result); lb.balance(account,cardLabel,balance); current='catalog'; page=1; refresh(); status='Use + and - to select items'; tone(16)
        else pin=''; status=ok==nil and 'Bank timed out; restart required' or 'Sign in failed'; tone(2) end
      end)
    elseif k and k~='OK' then
      if #pin<5 then pin=pin..k else status='Maximum 5 digits' end
    end
  elseif action=='purchase' then purchase()
  elseif action=='back' then current='cart'
  elseif action=='item' or action=='add' or action=='remove' then
    local r=byKey[value]
    if r then
      local remove=action=='remove' or (action=='item' and current=='cart')
      if remove then cart[value]=math.max(0,(cart[value] or 0)-1)
      elseif (cart[value] or 0)<r.count and total()+(prices[value] or 0)<=MAX then cart[value]=(cart[value] or 0)+1 end
    end
  elseif action=='prev' then
    if current=='cart' then cartPage=math.max(1,cartPage-1) else page=math.max(1,page-1) end
  elseif action=='next' then
    if current=='cart' then cartPage=math.min(math.max(1,math.ceil(#cartRows()/pageSize())),cartPage+1)
    else page=math.min(math.max(1,math.ceil(#offered()/pageSize())),page+1) end
  elseif action=='toggle' then current=current=='cart' and 'catalog' or 'cart'
  elseif action=='checkout' then
    if total()>0 then confirmRevision=priceRevision; confirmTotal=total(); current='confirm' else status='Cart is empty' end
  elseif action=='end' then
    reset('Signed out. Insert a disk to shop again.')
  end
end
local function saveItemName()
  if not adminUnlocked or adminMode~='name' or not selected then return end
  local name=adminInput:match('^%s*(.-)%s*$')
  itemNames[selected]=name~='' and name or nil
  save(namesPath,itemNames); refresh(); adminMode='price'; astatus='Name saved'; tone(16)
  adminInput=''
end
local function adminTouch(x,y)
  if not adminUnlocked then return end
  local action,value
  for _,area in ipairs(adminHits) do
    if x>=area.x and x<area.x+area.w and y>=area.y and y<area.y+area.h then
      action,value=area.action,area.value; break
    end
  end
  if action=='text_cancel' then
    adminInput=''; adminMode='price'
  elseif action=='lock' then adminUnlocked=false; selected=nil; adminInput=''; adminMode='price'; astatus='Locked'
  elseif action=='choose_name' then adminMode='name'; adminInput=''; astatus='Type the name on the computer'
  elseif action=='select' then
    selected=value; digits=tostring(prices[value] or ''); adminMode='price'; astatus='Enter price'
  elseif action=='key' then
    local k=value
    if k=='C' then digits=digits:sub(1,-2)
    elseif k=='OK' then
      local n=tonumber(digits) or 0
      if n<=MAX then prices[selected]=n>0 and n or nil; save(pricesPath,prices); priceRevision=priceRevision+1; astatus='Price saved' end
    elseif k and #digits<13 then digits=digits..k end
  elseif action=='choose_color' then adminMode='color'
  elseif action=='color_back' then adminMode='price'
  elseif action=='color' then
    itemColors[selected]=value; save(colorsPath,itemColors); table.sort(catalog,itemLess); adminMode='price'; astatus='Color saved'
  elseif action=='close' then selected=nil; digits=''; adminMode='price'; astatus='Tap an item'
  elseif action=='prev' then apage=math.max(1,apage-1)
  elseif action=='next' then apage=math.min(math.max(1,math.ceil(#catalog/adminPageSize())),apage+1)
  elseif action=='refresh' then refresh(); astatus='Stock refreshed'
  end
end
local function main()
  refresh(); local tick=os.startTimer(0.35)
  for i,side in ipairs(cfg.sides) do
    local ok,id=pcall(disk.getID,side.drive)
    if ok and type(id)=='number' then
      if not account then selectSide(i); acceptCard() else pcall(disk.eject,side.drive) end
    end
  end
  while true do
    renderShop()
    for i,mon in ipairs(monitors) do
      if i~=active then
        local busy=pending or account or (current~='welcome' and current~='success')
        renderWelcome(mon.device,mon.w,busy,false,busy and 'ANOTHER CUSTOMER IS SHOPPING' or 'INSERT YOUR DISK OR PRESS START',false)
      end
    end
    renderAdmin()
    renderTerminal()
    local ev,a,b,c=os.pullEventRaw()
    if ev=='terminate' then return
    elseif (ev=='char' or ev=='paste') and not adminUnlocked then
      if type(a)=='string' then adminPasswordInput=(adminPasswordInput..a:gsub('%c','')):sub(1,40) end
    elseif (ev=='char' or ev=='paste') and adminUnlocked and adminMode=='name' and selected then
      if type(a)=='string' then adminInput=(adminInput..a:gsub('%c','')):sub(1,40); adminLastTouch=os.clock() end
    elseif ev=='key' and not adminUnlocked then
      if a==keys.backspace then adminPasswordInput=adminPasswordInput:sub(1,-2)
      elseif a==keys.enter or a==keys.numPadEnter then
        if adminPasswordInput==(cfg.adminPassword or 'Filipp') then
          adminUnlocked=true; adminLastTouch=os.clock(); astatus='Signed in'; tone(16)
        else astatus='Incorrect password'; tone(2) end
        adminPasswordInput=''
      end
    elseif ev=='key' and adminUnlocked and adminMode=='name' and selected then
      adminLastTouch=os.clock()
      if a==keys.backspace then adminInput=adminInput:sub(1,-2)
      elseif a==keys.enter or a==keys.numPadEnter then saveItemName()
      elseif a==keys.escape then adminInput=''; adminMode='price'; astatus='Name edit cancelled' end
    elseif ev=='monitor_touch' then
      if a==cfg.adminMonitor then adminLastTouch=os.clock(); tone(8); adminTouch(b,c)
      else
        for i,side in ipairs(cfg.sides) do
          if a==side.monitor then
            local busy=pending or account or (current~='welcome' and current~='success')
            if i==active or not busy then
              if i~=active then selectSide(i); reset(); renderShop() end
              lastTouch=os.clock(); tone(8); shopTouch(b,c)
            else tone(2) end
            break
          end
        end
      end
    elseif ev=='disk' and drives[a] then
      local i=drives[a]
      local busy=pending or account or (current~='welcome' and current~='wait_card' and current~='success')
      if i~=active and busy then pcall(disk.eject,a); tone(2)
      else
        if i~=active then selectSide(i); reset() end
        acceptCard(); tone(12)
      end
    elseif ev=='rednet_message' and pending and a==cfg.bank and c=='banking' and type(b)=='table' and b[1]==pending.kind..'R' and type(b[2])=='boolean' then
      local p=pending; pending=nil; p.callback(b[2],b[3])
    elseif ev=='timer' and pending and a==pending.timer then
      local p=pending; pending=nil; poisoned=true; p.callback(nil,'timeout')
    elseif ev=='timer' and a==tick then
      animFrame=(animFrame+1)%3600; frame=math.floor(animFrame/2)%2==1
      tick=os.startTimer(current=='welcome' and 0.35 or 1)
      if not pending and current~='welcome' and os.clock()-lastTouch>=cfg.idleSeconds then reset('Session expired') end
      if adminUnlocked and os.clock()-adminLastTouch>=(cfg.adminIdleSeconds or 120) then
        adminUnlocked=false; selected=nil; adminInput=''; adminMode='price'; astatus='Automatically locked'
      end
      if poisoned then status='Uncertain bank response: restart computer'; if current~='welcome' then reset(status) end end
    end
    if poisoned then pending=nil end
  end
end
parallel.waitForAny(main,lb.worker)
