-- Tiki Bar for CC:Tweaked. Keep the computer and admin monitor private.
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
-- The customer screens have their own palette. The admin palette stays standard.
local inks = '0123456789abcdef'
local night = {
  0xfff4d8, 0xff9a32, 0xff579b, 0x7adfff, 0xffdc57, 0xbaf054, 0xffb7ad, 0x1b2a46,
  0x99bcd3, 0x36ebce, 0xc592ff, 0x235397, 0x98304b, 0x138279, 0xff5458, 0x090f25,
}
local colorInk={}
for i=1,#night do colorInk[2^(i-1)]=inks:sub(i,i) end
for i,side in ipairs(cfg.sides) do
  assert(type(side.monitor)=='string' and type(side.drive)=='string' and type(side.output)=='string', 'Configure monitor, drive and output for side '..i)
  assert(side.monitor~=side.drive and side.monitor~=side.output and side.drive~=side.output and not used[side.monitor] and not used[side.drive] and not used[side.output], 'Every monitor, drive and output must be unique')
  used[side.monitor],used[side.drive],used[side.output]=true,true,true
  local mon=assert(peripheral.wrap(side.monitor), 'Monitor missing: '..side.monitor)
  mon.setTextScale(0.5)
  local w,h=mon.getSize()
  assert(w>=39 and h>=6, 'Shop monitor needs at least 39 x 6 characters: '..side.monitor)
  if mon.setPaletteColor then
    for j,rgb in ipairs(night) do mon.setPaletteColor(2^(j-1),rgb) end
  end
  monitors[i]={device=mon,w=w,h=h,lines={}}; drives[side.drive]=i
  assert(peripheral.wrap(side.drive), 'Disk drive missing: '..side.drive)
  local out=assert(peripheral.wrap(side.output), 'Output inventory missing: '..side.output)
  assert(type(out.list)=='function' and type(out.size)=='function', 'Output inventory API missing: '..side.output)
  outputs[i]=out
end
local active,output
local function selectSide(i)
  active=i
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
local status, astatus = '', 'Tap an item to set its price'
local selected, digits, cartPage, adminMode = nil, '', 1, 'price'
local lastTouch, pending, poisoned = os.clock(), nil, false
local animFrame=0
local priceRevision, confirmRevision, confirmTotal = 0, nil, nil
local function refresh() catalog, byKey = scan() end
local function reset(message)
  account, cardLabel, pin, balance = nil,nil,'',nil
  cart, current, page, cartPage = {},'welcome',1,1
  status=message or ''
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
-- Customer art is drawn at 2 x 3 pixels per cell. A dot in a sprite is
-- transparent. The little details (foam, ice, reflections) move separately.
local drinks={
  { -- Ruby wine
    '...00000000...',
    '...3......3...',
    '..30......03..',
    '..3rrrrrrrr3..',
    '..3eeeeeeec3..',
    '..30eeee22c3..',
    '..36eee22cc3..',
    '...36e22cc3...',
    '....330033....',
    '......03......',
    '......03......',
    '......03......',
    '.....3003.....',
    '...30000003...',
  },
  { -- Striped soda cup and bent straw
    '.........2222.',
    '........22....',
    '.......22.....',
    '..3333303333..',
    '.000000000000.',
    '..3eeeeeeee3..',
    '..30ee00ee03..',
    '..30ee00ee03..',
    '...0ee00ee0...',
    '...0ee00ee0...',
    '...3ee00ee3...',
    '...3ee00ee3...',
    '....300003....',
    '....333333....',
  },
  { -- Pineapple cooler
    '....5...5.....',
    '..5.55.d5..5..',
    '..d5.555.55d..',
    '...d5d5d55....',
    '....dddddd....',
    '...14444441...',
    '..144444441c..',
    '..144444441c..',
    '..144444441c..',
    '..144444441c..',
    '..144444441c..',
    '..144444441c..',
    '...111111cc...',
    '....cccccc....',
  },
  { -- Beer stein
    '....000.......',
    '..00000000....',
    '.0000000000...',
    '.300300003333.',
    '.340444443..03',
    '.341111113..03',
    '.341111113..03',
    '.341111113..03',
    '.341111113..03',
    '.341111113.303',
    '.341111113333.',
    '.341111113....',
    '.300000003....',
    '..3333333.....',
  },
  { -- Lagoon cocktail with lime
    '..2......555..',
    '...2....50505.',
    '....2...55055.',
    '00000000000000',
    '.3..2....5d53.',
    '..3999999993..',
    '...3099ddd3...',
    '....339dd3....',
    '.....3003.....',
    '......03......',
    '......03......',
    '......03......',
    '.....3003.....',
    '...30000003...',
  },
  { -- Coconut, paper umbrella and straw
    '....2......44.',
    '..22266...44..',
    '.e22e266.44...',
    '....1....4....',
    '....1...4.....',
    '...00000000...',
    '..0611111160..',
    '.c0000000000c.',
    '.c6cccccc11cc.',
    '.c1cccccccccc.',
    '.c11ccccccccc.',
    '..c11ccccccc..',
    '...c1cccccc...',
    '....cccccc....',
  },
}
-- A small sign with heavy strokes, drawn directly in the sky.
local letters={
  T={'111111','111111','..11..','..11..','..11..','..11..','..11..'},
  I={'1111','.11.','.11.','.11.','.11.','.11.','1111'},
  K={'11..11','11.11.','1111..','111...','1111..','11.11.','11..11'},
  B={'11111.','11..11','11..11','11111.','11..11','11..11','11111.'},
  A={'.1111.','11..11','11..11','111111','11..11','11..11','11..11'},
  R={'11111.','11..11','11..11','11111.','1111..','11.11.','11..11'},
}
local function neonSign(put,cx,y,t)
  local x=cx-23
  local glint=t%72
  for i=1,7 do
    local glyph=letters[('TIKIBAR'):sub(i,i)]
    if i==5 then x=x+3 end
    for row,line in ipairs(glyph) do
      for col=1,#line do
        if line:sub(col,col)=='1' then
          local px=x+col-1
          local ink=i<=4 and (row<4 and '4' or '1') or (row<4 and '6' or 'e')
          if px-cx+24+math.floor(row/2)==glint then ink='0' end
          put(px,y+row-1,ink)
        end
      end
    end
    x=x+#glyph[1]+1
  end
end

-- CC's sixth pixel always has the background color. Flip each mask as
-- necessary. For cells with more than two inks, preserve high contrast
-- details by choosing the pair with the least total color error.
local distance={}
for i,a in ipairs(night) do
  local d={}
  for j,b in ipairs(night) do
    local red=math.floor(a/65536)-math.floor(b/65536)
    local green=math.floor(a/256)%256-math.floor(b/256)%256
    local blue=a%256-b%256
    d[inks:sub(j,j)]=red*red+green*green+blue*blue
  end
  distance[inks:sub(i,i)]=d
end
local function packCell(p,choices)
  local fg,bg=choices[1],choices[2]
  if not bg then return ' ',fg,fg end
  if #choices>2 then
    local best=math.huge
    for i=1,#choices-1 do
      for j=i+1,#choices do
        local a,b=distance[choices[i]],distance[choices[j]]
        local score=0
        for k=1,6 do score=score+math.min(a[p[k]],b[p[k]]) end
        if score<best then best=score; fg,bg=choices[i],choices[j] end
      end
    end
  end
  if distance[fg][p[6]]<distance[bg][p[6]] then fg,bg=bg,fg end
  local mask=0
  for k=1,5 do
    if distance[fg][p[k]]<distance[bg][p[k]] then mask=mask+2^(k-1) end
  end
  return string.char(128+mask),fg,bg
end
local function encode(pixels,w,h)
  local rows={}
  for y=1,h do
    local chars,front,back={},{},{}
    for x=1,w do
      local p,seen,choices={},{},{}
      for dy=0,2 do
        local line=pixels[y*3-2+dy]
        for dx=0,1 do
          local ink=line[x*2-1+dx] or 'f'
          p[#p+1]=ink
          if not seen[ink] then
            choices[#choices+1]=ink; seen[ink]=true
          end
        end
      end
      chars[x],front[x],back[x]=packCell(p,choices)
    end
    rows[y]={table.concat(chars),table.concat(front),table.concat(back)}
  end
  return rows
end

-- Slide the drinks through two independent windows. The right side
-- changes halfway through the left side's turn.
local function pour(put,kind,x,y,size,t)
  local sprite=drinks[kind]
  local rise=t%8
  local cycle=math.floor(size/2)
  local function bubble(u,v,offset,delay)
    return u==math.floor(size*offset) and v==math.floor(size*0.8)-math.floor(((t+delay)%16)*cycle/16)
  end
  for v=0,size-1 do
    local j=math.floor((v+0.5)*14/size)+1
    local row=sprite[j]
    for u=0,size-1 do
      local i=math.floor((u+0.5)*14/size)+1
      local ink=row:sub(i,i)
      if kind==1 then
        if ink=='r' then
          local surface=math.floor(size*0.23+math.sin(t*math.pi/8+u*0.36))
          ink=v<surface and '.' or '2'
        end
        if i==4 and j>=3 and j<=6 then ink='6' end
        if u==math.floor(size*0.28) and j==3+math.floor(rise/3) then ink='0' end
      elseif kind==2 then
        if j==1 and i==13 and rise<4 then ink='6' end
        if j>=6 and j<=12 and u==math.floor(size*0.3) and (v+t)%11<4 then ink='6' end
      elseif kind==3 then
        if ink=='4' then
          local step=size>=21 and 7 or 4
          if (u+v)%step==0 or (u-v)%step==0 then ink='1'
          elseif (u+v+t)%17==0 then ink='0' end
        end
        if j==1 and rise<3 and i==9 then ink='d' end
      elseif kind==4 then
        if ink=='1' then
          if bubble(u,v,0.34,0) or bubble(u,v,0.55,7) or bubble(u,v,0.46,11) then ink='0'
          elseif size>=20 and u==math.floor(size*0.59) then ink='4' end
        end
        if j==1 and i==9 and rise<4 then ink='0' end
        if (j==4 and i==5) or (j==5 and i==4 and rise>=4) then ink='0' end
        if j==3 and size>=20 and v%2==0 and (u+t)%5==0 then ink='4' end
      elseif kind==5 then
        if ink=='9' and (u+t)%cycle==0 then ink='0' end
        if j==2 and i==11 and rise<3 then ink='0' end
      elseif kind==6 then
        if j==2 and i==4 and rise<4 then ink='0' end
        if j==7 and i==4+rise then ink='0' end
        if j>8 and ink=='c' and (u*5+v*3)%17==0 then ink='1' end
      end
      if ink~='.' then put(x+u,y+v,ink) end
    end
  end
  -- Tiny glints are always one hardware subpixel, even on a taller screen.
  local phase=(t+kind*3)%24
  if phase<5 then
    local gx=x+math.floor(size*0.22)
    local gy=y+math.floor(size*(kind==6 and 0.56 or 0.29))
    put(gx,gy,'0')
    if phase>=1 and phase<=3 then
      put(gx-1,gy,'0'); put(gx+1,gy,'0'); put(gx,gy-1,'0'); put(gx,gy+1,'0')
    end
  end
end
local function drinkWindow(put,x,width,height,t)
  local size=math.min(height-1,width,28)
  local top=math.floor((height-1-size)/2)
  local first=x+math.floor((width-size)/2)
  local index=math.floor(t/24)%#drinks
  local progress=math.max(0,(t%24-18)/6)
  local slide=math.floor(width*progress*progress*(3-2*progress)+0.5)
  local function clipped(px,py,c)
    if px>=x and px<x+width then put(px,py,c) end
  end
  pour(clipped,index+1,first-slide,top,size,t)
  if slide>0 then pour(clipped,(index+1)%#drinks+1,first-slide+width,top,size,t) end
end
local function canvas(w,h)
  local width,height=w*2,h*3
  local pixels={}
  for y=1,height do pixels[y]={} end
  local function put(x,y,ink)
    if x>=0 and x<width and y>=0 and y<height then pixels[y+1][x+1]=ink end
  end
  return pixels,put
end
local function tropicalScene(w,h,t)
  local width,height=w*2,h*3
  local pixels,put=canvas(w,h)
  local function star(x,y,shift)
    local step=(t+shift)%16
    if step<10 then put(x,y,step<4 and '0' or '3') end
    if step==1 or step==2 then
      put(x-1,y,'3'); put(x+1,y,'3'); put(x,y-1,'3'); put(x,y+1,'3')
    end
  end
  -- Distant lights and the two overhanging palm fronds.
  local side=w-25
  for i=0,1 do
    local edge=i==0 and 0 or width-1
    local dir=i==0 and 1 or -1
    if side>=20 then star(edge+dir*(side-3),2,i*4) end
    star(edge+dir*2,height-6,9+i*3)
    if height>=24 then star(edge+dir*math.floor(side/2),1,6+i*5) end
    local sway=math.floor((t+i*4)%16/8)
    for j=0,math.min(9,math.floor(side/4)) do
      put(edge+dir*j,0,'d')
      if j%3==0 then
        for n=1,math.floor((side>21 and 6 or 3)-j/2) do
          local x=edge+dir*(j+math.floor(n/2)+sway)
          put(x,n-1,'d'); put(x+dir,n-1,'9')
        end
      end
    end
  end
  local prompt=math.floor((h-4)/2)+4
  local signY=(prompt-4)*3
  neonSign(put,w,signY+1,t)
  if signY>=3 then
    for _,i in ipairs({-2,-1,1,2}) do star(w+i*9,math.floor(signY/2)+(i%2),i*3) end
  end
  if signY>=6 then
    local radius=math.min(5,math.floor(signY/2)-1)
    for j=-radius,radius do
      for i=-radius,radius do
        if i*i+j*j<=radius^2 and (i-2)^2+(j+1)^2>radius^2 then
          put(w+i,math.floor(signY/2)+j,'4')
        end
      end
    end
  end
  -- The lagoon has thin, offset ripples with a slow moving reflection.
  local sea=prompt*3
  for y=sea,height-1 do
    local wave=y-sea
    for x=0,width-1 do put(x,y,wave<3 and '7' or 'f') end
    if wave%2==0 then
      local drift=math.floor(3*math.sin(t*math.pi/12+wave))
      for x=0,width-1 do
        local ripple=(x+wave*9+drift)%23
        if ripple<10 then put(x,y,wave==0 and 'd' or 'b') end
        if ripple<3 then put(x,y,wave==0 and '9' or 'd') end
      end
      local span=math.min(8,3+math.floor(wave/2))
      for x=-span,span do
        if (x+wave+drift)%11>1 then put(w+x+drift,y,wave%4==0 and '4' or '1') end
      end
    end
  end
  drinkWindow(put,0,side,height,t)
  drinkWindow(put,width-side,side,height,t+84)
  return encode(pixels,w,h),prompt
end

-- Build complete rows in memory before sending changes to the wired monitors.
-- The four stations share a single render of each size's current animation.
local shopHits={}
local scenes={}
local function screen(mon)
  local w,h=mon.w,mon.h
  local blank={(' '):rep(w),('0'):rep(w),('f'):rep(w)}
  local lines={}
  for y=1,h do lines[y]=blank end
  local ui={w=w,h=h}
  function ui.scene()
    local key=w..'x'..h
    local scene=scenes[key]
    if not scene or scene.t~=animFrame then
      local art,prompt=tropicalScene(w,h-1,animFrame)
      scene={t=animFrame,art=art,prompt=prompt}
      scenes[key]=scene
    end
    for y,row in ipairs(scene.art) do lines[y]=row end
    return scene.prompt
  end
  -- Only fill unused margins. Item names and prices keep their full width.
  function ui.drinks(y,count,textWidth)
    local edge=math.min(14,math.floor((w-textWidth)/2)-2)
    if count<4 or edge<7 then return end
    local pixels,put=canvas(w,count)
    drinkWindow(put,2,edge*2,count*3,animFrame)
    drinkWindow(put,(w-edge-1)*2,edge*2,count*3,animFrame+84)
    for i,row in ipairs(encode(pixels,w,count)) do lines[y+i-1]=row end
  end
  function ui.write(x,y,s,fg,bg)
    s=s:sub(1,w-x+1)
    local row=lines[y]
    local function replace(line,piece)
      return line:sub(1,x-1)..piece..line:sub(x+#s)
    end
    lines[y]={replace(row[1],s),replace(row[2],(fg or '0'):rep(#s)),replace(row[3],(bg or 'f'):rep(#s))}
  end
  function ui.center(y,s,fg,bg)
    s=s:sub(1,w)
    ui.write(math.floor((w-#s)/2)+1,y,s,fg,bg)
  end
  function ui.button(x,y,bw,bh,label,bg,action,value)
    local fg=(bg=='7' or bg=='b' or bg=='c') and '0' or 'f'
    local space=(' '):rep(bw)
    local pad=math.floor((bw-#label)/2)
    for line=0,bh-1 do
      local text=line==math.floor((bh-1)/2) and space:sub(1,pad)..label..space:sub(pad+#label+1) or space
      ui.write(x,y+line,text,fg,bg)
    end
    if mon==monitors[active] then
      shopHits[#shopHits+1]={x=x,y=y,w=bw,h=bh,action=action,value=value}
    end
  end
  function ui.footer()
    local left,right='DISK INSIDE','ITEM COLLECT'
    local tip=animFrame%12<6 and '0' or '8'
    local arrow=string.char(137,152,129)
    ui.write(1,h,arrow,tip)
    ui.write(4,h,left,'9')
    ui.write(w-#right-2,h,right,'4')
    ui.write(w-2,h,arrow,tip)
  end
  function ui.middleButton(label,bg,action)
    local bw=math.min(w-31,15)
    ui.button(math.floor((w-bw)/2)+1,h,bw,1,label,bg,action)
  end
  function ui.show()
    for y,row in ipairs(lines) do
      local old=mon.lines[y]
      if not old or old[1]~=row[1] or old[2]~=row[2] or old[3]~=row[3] then
        mon.device.setCursorPos(1,y)
        mon.device.blit(row[1],row[2],row[3])
        mon.lines[y]=row
      end
    end
  end
  return ui
end

local function welcome(ui,state,message)
  local row=ui.scene()
  local caption,ink='INSERT BANK DISK','0'
  if state=='busy' then
    caption='PLEASE WAIT'
    ui.center(ui.h,'IN USE','8')
  elseif state=='success' then
    caption,ink='TAKE YOUR ITEMS','4'
    ui.middleButton('DONE','4','cancel')
  elseif state=='wait_card' then
    if status~='Please insert your bank disk' then caption,ink=status,'6' end
    ui.middleButton('CANCEL','6','cancel')
  else
    ui.middleButton('START','9','start')
  end
  if message and message~='' then
    caption,ink=message,'6'
  end
  ui.center(row,caption,ink)
end
local function pinScreen(ui)
  local w,h=ui.w,ui.h
  local dots=('*'):rep(#pin)..('-'):rep(5-#pin)
  ui.write(2,1,status:sub(1,w-13),'0')
  ui.write(w-10,1,'PIN  '..dots,'4')
  local keys={'1','2','3','4','5','6','7','8','9','C','0','OK'}
  local bw=math.floor((w-4)/3)
  local start=math.floor((w-(3*bw+2))/2)+1
  for i,key in ipairs(keys) do
    local col=(i-1)%3; local row=math.floor((i-1)/3)
    local y=2+math.floor(row*(h-2)/4)
    local bottom=2+math.floor((row+1)*(h-2)/4)
    local bg=key=='OK' and '9' or key=='C' and '6' or (row+col)%2==0 and '7' or 'b'
    ui.button(start+col*(bw+1),y,bw,bottom-y,key,bg,'pin',key)
  end
  ui.middleButton('CANCEL','6','cancel')
end
local function checkoutScreen(ui)
  local w,h=ui.w,ui.h
  local bw=math.floor((w-3)/2)
  local bh=math.max(1,math.floor((h-2)/3))
  local pickup='Pick up on the right'
  local amount='TOTAL  $'..cash(total())
  ui.drinks(2,h-bh-2,math.max(#amount,#pickup))
  ui.center(1,status,'0')
  ui.center(math.floor((h-bh)/2),amount,'4')
  ui.center(math.floor((h-bh)/2)+1,pickup,'3')
  ui.button(2,h-bh,bw,bh,'BUY','9','purchase')
  ui.button(w-bw,h-bh,bw,bh,'BACK','7','back')
end
local function pageSize() return 1 end
local function catalogScreen(ui)
  local w,h=ui.w,ui.h
  local inCart=current=='cart'
  local rows=inCart and cartRows() or offered()
  local pages=math.max(1,#rows)
  local p=math.min(inCart and cartPage or page,pages)
  if inCart then cartPage=p else page=p end
  local heading=(inCart and 'CART' or 'MENU')..'  '..p..'/'..pages
  if status~='' then
    ui.center(1,status,'6')
  else
    local money='Balance $'..cash(balance)
    ui.write(2,1,heading,'9')
    ui.write(w-#money,1,money,'8')
  end
  local r=rows[p]
  local bh=math.max(1,math.floor((h-2)/4))
  local y=h-2*bh
  local mid=math.floor(y/2)
  if r then
    local width=w-2
    local offset=#r.label>width and math.floor(animFrame/3)%(#r.label-width+1) or 0
    local info='$'..cash(prices[r.key])..'   x'..(cart[r.key] or 0)..'   Stock '..r.count
    ui.drinks(2,y-2,math.max(#r.label,#info))
    ui.center(mid,r.label:sub(offset+1,offset+width),colorInk[itemColors[r.key]] or '0')
    ui.center(mid+1,info,'4')
    local bw=math.floor((w-6)/6)
    ui.button(2,y,bw,bh,'<','7','prev')
    ui.button(3+bw,y,bw,bh,'>','7','next')
    ui.button(4+2*bw,y,bw,bh,'-','6','remove',r.key)
    ui.button(5+3*bw,y,bw,bh,'+','3','add',r.key)
  else ui.center(mid,inCart and 'Cart is empty' or 'No items available','8') end
  local split=6+4*math.floor((w-6)/6)
  ui.button(split,y,w-split,bh,'CHECKOUT','9','checkout')
  ui.button(2,y+bh,8,bh,inCart and 'OFFERS' or 'CART','b','toggle')
  ui.button(w-8,y+bh,8,bh,'EXIT','c','end')
  ui.center(y+bh+math.floor((bh-1)/2),'$'..cash(total()),'9')
end
local function renderShop()
  shopHits={}
  local busy=pending or account or (current~='welcome' and current~='success')
  local blocked=locked() and not pending
  for i,mon in ipairs(monitors) do
    local ui=screen(mon)
    if i~=active then
      welcome(ui,busy and 'busy' or 'welcome')
    elseif current=='welcome' or current=='wait_card' or current=='success' then
      welcome(ui,current,current=='welcome' and status or nil)
    elseif current=='pin' then pinScreen(ui)
    elseif current=='confirm' then checkoutScreen(ui)
    else catalogScreen(ui) end
    if blocked then
      ui.center(1,' ORDER LOCKED - CONTACT ADMIN ','0','c')
    end
    ui.footer()
    ui.show()
  end
end
local function itemColor(k)
  return colorRanks[itemColors[k]] and itemColors[k] or colors.white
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
        if ok and account==loginAccount and tonumber(result) then balance=tonumber(result); lb.balance(account,cardLabel,balance); current='catalog'; page=1; refresh(); status=''; tone(16)
        else pin=''; status=ok==nil and 'Bank timed out; restart required' or 'Sign in failed'; tone(2) end
      end)
    elseif k and k~='OK' then
      if #pin<5 then pin=pin..k else status='Maximum 5 digits' end
    end
  elseif action=='purchase' then purchase()
  elseif action=='back' then current='cart'; status=''
  elseif action=='item' or action=='add' or action=='remove' then
    local r=byKey[value]
    if r then
      status=''
      local remove=action=='remove' or (action=='item' and current=='cart')
      if remove then cart[value]=math.max(0,(cart[value] or 0)-1)
      elseif (cart[value] or 0)<r.count and total()+(prices[value] or 0)<=MAX then cart[value]=(cart[value] or 0)+1 end
    end
  elseif action=='prev' then
    status=''
    if current=='cart' then cartPage=math.max(1,cartPage-1) else page=math.max(1,page-1) end
  elseif action=='next' then
    status=''
    if current=='cart' then cartPage=math.min(math.max(1,math.ceil(#cartRows()/pageSize())),cartPage+1)
    else page=math.min(math.max(1,math.ceil(#offered()/pageSize())),page+1) end
  elseif action=='toggle' then current=current=='cart' and 'catalog' or 'cart'; status=''
  elseif action=='checkout' then
    if total()>0 then confirmRevision=priceRevision; confirmTotal=total(); current='confirm'; status='CONFIRM PURCHASE' else status='Cart is empty' end
  elseif action=='end' then
    reset('Signed out')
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
  refresh(); local tick=os.startTimer(0.15)
  local animationOnly=false
  for i,side in ipairs(cfg.sides) do
    local ok,id=pcall(disk.getID,side.drive)
    if ok and type(id)=='number' then
      if not account then selectSide(i); acceptCard() else pcall(disk.eject,side.drive) end
    end
  end
  while true do
    renderShop()
    if not animationOnly then
      renderAdmin()
      renderTerminal()
    end
    local ev,a,b,c=os.pullEventRaw()
    animationOnly=false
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
      animFrame=(animFrame+1)%576
      tick=os.startTimer(0.15)
      animationOnly=true
      if not pending and current~='welcome' and os.clock()-lastTouch>=cfg.idleSeconds then reset('Session expired') end
      if adminUnlocked and os.clock()-adminLastTouch>=(cfg.adminIdleSeconds or 120) then
        adminUnlocked=false; selected=nil; adminInput=''; adminMode='price'; astatus='Automatically locked'
        animationOnly=false
      end
      if poisoned then status='Uncertain bank response: restart computer'; if current~='welcome' then reset(status) end end
    end
    if poisoned then pending=nil end
  end
end
parallel.waitForAny(main,lb.worker)
