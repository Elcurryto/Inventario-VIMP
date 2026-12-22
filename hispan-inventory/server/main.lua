local RESOURCE = GetCurrentResourceName()
local DEBUG_FILE = 'inventory-debug.log'
local DEBUG_MAX_BYTES = 450000
local function log(s) print(('[%s] %s'):format(RESOURCE, s)) end

-- Registro persistente para que el propietario pueda enviarnos el fallo.
-- SaveResourceFile/LoadResourceFile están documentados por VI:MP.
local function debugLog(level, message)
    local line = ('[%s] [%s] %s\n'):format(os.date('!%Y-%m-%d %H:%M:%S UTC'), tostring(level or 'INFO'), tostring(message):gsub('[%z\1-\31]', ' '):sub(1, 1800))
    log(line:gsub('%s+$', ''))
    level = tostring(level)
    if level:find('ERROR') or level:find('EXCEPTION') or level:find('FAIL') or level:find('REJECTED') then
        DiscordLog('errores', level, 0, message)
    elseif level:find('DENIED') then
        DiscordLog('admin', level, 0, message)
    end
    if type(SaveResourceFile) ~= 'function' then return end
    local previous = ''
    if type(LoadResourceFile) == 'function' then
        local ok, content = pcall(LoadResourceFile, RESOURCE, DEBUG_FILE)
        if ok and type(content) == 'string' then previous = content end
    end
    local combined = previous .. line
    if #combined > DEBUG_MAX_BYTES then combined = combined:sub(#combined - DEBUG_MAX_BYTES + 1) end
    local ok, saved = pcall(SaveResourceFile, RESOURCE, DEBUG_FILE, combined, #combined)
    if not ok or saved == false then log('No se pudo escribir '..DEBUG_FILE..': '..tostring(saved)) end
end

local function sql(q, p)
    local ok, result, columns = pcall(VimpDbQuery, q, p or {})
    if not ok then
        debugLog('SQL_ERROR', tostring(result)..' | query='..tostring(q):sub(1, 500))
        error(result, 0)
    end
    return result, columns
end
local function safeJson(v) return json.encode(v or {}) end
local function parseJson(v)
    if type(v) ~= 'string' or v == '' then return {} end
    local ok, r = pcall(json.decode, v)
    return ok and type(r) == 'table' and r or {}
end
local function clean(s, n)
    if type(s) ~= 'string' then return '' end
    return s:gsub('[%z\1-\31]', ''):sub(1, n or 64)
end
local function ident(src)
    return GetPlayerIdentifierByType(src, 'license') or GetPlayerIdentifierByType(src, 'license2')
        or GetPlayerIdentifierByType(src, 'vimp')
end
local function playerName(src) return GetPlayerName(src) or ('Jugador '..tostring(src)) end
local function notify(src, msg, kind) TriggerClientEvent('vimp_inventory:notify', src, msg, kind or 'info') end
local function isAdmin(src)
    if tonumber(src) == 0 then return true end
    local permission = Config.AdminPermission or 'inventory.admin'
    local principalAllowed, playerAllowed = false, false

    -- No detenerse en el primer método: algunas builds exponen ambas funciones,
    -- pero solo IsPlayerAceAllowed resuelve correctamente los principals del jugador.
    if type(IsPrincipalAceAllowed) == 'function' then
        local ok, result = pcall(IsPrincipalAceAllowed, 'player.'..tostring(src), permission)
        principalAllowed = ok and result == true
    end
    if type(IsPlayerAceAllowed) == 'function' then
        local ok, result = pcall(IsPlayerAceAllowed, src, permission)
        playerAllowed = ok and result == true
    end

    debugLog('ACE_CHECK', ('src=%s permission=%s principal=%s player=%s'):format(
        tostring(src), permission, tostring(principalAllowed), tostring(playerAllowed)))
    if not (principalAllowed or playerAllowed) then DiscordLog('admin', 'Comando de staff sin permiso', src, permission) end
    return principalAllowed or playerAllowed
end

local function init()
    local schema = {
        [[CREATE TABLE IF NOT EXISTS vi_inventories (
            owner TEXT NOT NULL, inv_type TEXT NOT NULL DEFAULT 'player',
            slot INTEGER NOT NULL, item TEXT NOT NULL, count INTEGER NOT NULL,
            metadata TEXT NOT NULL DEFAULT '{}',
            PRIMARY KEY(owner, inv_type, slot)
        )]],
        [[CREATE TABLE IF NOT EXISTS vi_accounts (
            owner TEXT PRIMARY KEY, cash INTEGER NOT NULL DEFAULT 0,
            bank INTEGER NOT NULL DEFAULT 0, hunger INTEGER NOT NULL DEFAULT 100,
            thirst INTEGER NOT NULL DEFAULT 100
        )]],
        [[CREATE TABLE IF NOT EXISTS vi_drops (
            id INTEGER PRIMARY KEY AUTOINCREMENT, owner TEXT NOT NULL,
            x REAL NOT NULL, y REAL NOT NULL, z REAL NOT NULL,
            created_at TEXT NOT NULL
        )]],
        [[CREATE TABLE IF NOT EXISTS vi_audit (
            id INTEGER PRIMARY KEY AUTOINCREMENT, actor TEXT NOT NULL,
            action TEXT NOT NULL, details TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL
        )]]
    }
    for _, q in ipairs(schema) do sql(q) end
    debugLog('START', 'SQLite inicializada; items='..tostring((function() local n=0 for _ in pairs(Items) do n=n+1 end return n end)())..'; VimpDbQuery='..tostring(type(VimpDbQuery))..'; SaveResourceFile='..tostring(type(SaveResourceFile)))
end

local function audit(src, action, details)
    DiscordLog(categoryOf(action), action, src, details)
    sql('INSERT INTO vi_audit (actor, action, details, created_at) VALUES (?, ?, ?, ?)',
        {src == 0 and 'Console' or playerName(src), action, clean(details, 200), os.date('!%Y-%m-%d %H:%M:%S')})
end

local function categoryOf(action)
    if action:find('^admin') then return 'admin' end
    if action:find('weapon') then return 'armas' end
    if action == 'deposit' or action == 'withdraw' or action == 'shop_buy' then return 'dinero' end
    return 'objetos'
end

local function ensurePlayer(src)
    local owner = ident(src)
    if not owner then return nil end
    sql('INSERT OR IGNORE INTO vi_accounts (owner, cash, bank) VALUES (?, ?, ?)',
        {owner, Config.StartCash, Config.StartBank})
    return owner
end

local function rows(owner, invType)
    return sql('SELECT slot, item, count, metadata FROM vi_inventories WHERE owner=? AND inv_type=? ORDER BY slot',
        {owner, invType or 'player'}) or {}
end

local function weightOf(list)
    local total = 0
    for _, row in ipairs(list) do
        local def = Items[row.item]
        if def then total = total + (tonumber(def.weight) or 0) * (tonumber(row.count) or 0) end
    end
    return total
end

local function firstFreeSlot(list, maxSlots)
    local used = {}
    for _, row in ipairs(list) do used[tonumber(row.slot)] = true end
    for i = 1, maxSlots do if not used[i] then return i end end
end

local function canCarry(owner, item, count, invType)
    local def = Items[item]
    if not def or count < 1 then return false, 'Objeto o cantidad inválida' end
    local list = rows(owner, invType)
    if weightOf(list) + (tonumber(def.weight) or 0) * count > Config.MaxWeight then return false, 'No tienes suficiente capacidad de peso' end
    if def.stack then
        local hasStack = false
        for _, r in ipairs(list) do if r.item == item then hasStack = true; break end end
        if not hasStack and not firstFreeSlot(list, Config.MaxSlots) then return false, 'No hay espacios libres' end
    else
        local free = 0
        for i = 1, Config.MaxSlots do
            local occupied = false
            for _, r in ipairs(list) do if tonumber(r.slot) == i then occupied = true; break end end
            if not occupied then free = free + 1 end
        end
        if free < count then return false, 'No hay suficientes espacios libres para esos objetos' end
    end
    return true
end

local function addItem(owner, item, count, metadata, invType)
    count = math.floor(tonumber(count) or 0)
    local ok, reason = canCarry(owner, item, count, invType)
    if not ok then return false, reason end
    local list = rows(owner, invType)
    local def = Items[item]
    if def.stack then
        for _, r in ipairs(list) do
            if r.item == item and (r.metadata or '{}') == safeJson(metadata) then
                sql('UPDATE vi_inventories SET count=count+? WHERE owner=? AND inv_type=? AND slot=?',
                    {count, owner, invType or 'player', r.slot})
                return true
            end
        end
        local slot = firstFreeSlot(list, Config.MaxSlots)
        if not slot then return false, 'No hay espacios libres' end
        sql('INSERT INTO vi_inventories (owner, inv_type, slot, item, count, metadata) VALUES (?, ?, ?, ?, ?, ?)',
            {owner, invType or 'player', slot, item, count, safeJson(metadata)})
        return true
    end

    -- Armas y objetos no apilables ocupan un slot por unidad.
    for _ = 1, count do
        local slot = firstFreeSlot(list, Config.MaxSlots)
        if not slot then return false, 'No hay espacios libres' end
        sql('INSERT INTO vi_inventories (owner, inv_type, slot, item, count, metadata) VALUES (?, ?, ?, ?, 1, ?)',
            {owner, invType or 'player', slot, item, safeJson(metadata)})
        list[#list + 1] = { slot = slot, item = item, count = 1, metadata = safeJson(metadata) }
    end
    return true
end


-- Efectivo: el objeto cash es la fuente de verdad. vi_accounts.cash se conserva
-- como espejo de compatibilidad para recursos antiguos que lean esa columna.
local function getCash(owner)
    local found = sql("SELECT COALESCE(SUM(count), 0) AS total FROM vi_inventories WHERE owner=? AND inv_type='player' AND item='cash'", {owner}) or {}
    return math.max(0, math.floor(tonumber(found[1] and found[1].total) or 0))
end

local function setCash(owner, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount < 0 or amount > 100000000 then return false, 'Cantidad de efectivo inválida' end

    local found = sql("SELECT slot FROM vi_inventories WHERE owner=? AND inv_type='player' AND item='cash' ORDER BY slot LIMIT 1", {owner}) or {}
    if amount == 0 then
        sql("DELETE FROM vi_inventories WHERE owner=? AND inv_type='player' AND item='cash'", {owner})
    elseif found[1] then
        sql("UPDATE vi_inventories SET count=? WHERE owner=? AND inv_type='player' AND slot=?", {amount, owner, found[1].slot})
        sql("DELETE FROM vi_inventories WHERE owner=? AND inv_type='player' AND item='cash' AND slot<>?", {owner, found[1].slot})
    else
        local ok, err = addItem(owner, 'cash', amount, {}, 'player')
        if not ok then return false, err end
    end

    sql('UPDATE vi_accounts SET cash=? WHERE owner=?', {amount, owner})
    return true
end

local function ensureCashItem(owner)
    local current = getCash(owner)
    local acc = sql('SELECT cash FROM vi_accounts WHERE owner=?', {owner}) or {}
    local legacyCash = math.max(0, math.floor(tonumber(acc[1] and acc[1].cash) or 0))

    -- Migración única y segura: solo importa el saldo antiguo si todavía no hay
    -- ninguna pila cash. Tras migrar, la columna antigua queda como espejo.
    if current == 0 and legacyCash > 0 then
        local ok, err = setCash(owner, legacyCash)
        if not ok then log('Cash migration failed: '..tostring(err)) end
        current = getCash(owner)
    else
        sql('UPDATE vi_accounts SET cash=? WHERE owner=?', {current, owner})
    end
    return current
end

-- El efectivo es un reflejo de la cartera nativa de GTA VI (client/wallet.lua).
local cartera = {}
local AVISO_CASH = 'El efectivo es el del juego: no se puede mover desde el servidor.'

local function removeItem(owner, item, count, slot, invType)
    count = math.floor(tonumber(count) or 0)
    if count < 1 then return false, 'Cantidad inválida' end
    local q, params
    if slot then
        q = 'SELECT * FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=? AND item=?'
        params = {owner, invType or 'player', tonumber(slot), item}
    else
        q = 'SELECT * FROM vi_inventories WHERE owner=? AND inv_type=? AND item=? ORDER BY slot'
        params = {owner, invType or 'player', item}
    end
    local found = sql(q, params) or {}
    local total = 0
    for _, r in ipairs(found) do total = total + tonumber(r.count) end
    if total < count then return false, 'No tienes suficientes objetos' end
    local left = count
    for _, r in ipairs(found) do
        if left <= 0 then break end
        local have = tonumber(r.count)
        local take = math.min(have, left)
        if take == have then
            sql('DELETE FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?',
                {owner, invType or 'player', r.slot})
        else
            sql('UPDATE vi_inventories SET count=count-? WHERE owner=? AND inv_type=? AND slot=?',
                {take, owner, invType or 'player', r.slot})
        end
        left = left - take
    end
    if item == 'cash' and (invType or 'player') == 'player' then
        sql('UPDATE vi_accounts SET cash=? WHERE owner=?', {getCash(owner), owner})
    end
    return true
end

local function inventoryPayload(src)
    local owner = ensurePlayer(src)
    if not owner then return nil end
    local cash = ensureCashItem(owner)
    local acc = sql('SELECT bank, hunger, thirst FROM vi_accounts WHERE owner=?', {owner}) or {}
    local list = rows(owner, 'player')
    local out = {}
    for _, r in ipairs(list) do
        local def = Items[r.item]
        if def then
            out[#out+1] = {
                slot = tonumber(r.slot), name = r.item, count = tonumber(r.count),
                metadata = parseJson(r.metadata), label = def.label, description = def.description,
                weight = def.weight, type = def.type, image = def.image, weaponHash = def.weaponHash, ammoType = def.ammoType, ammoItem = def.ammoItem
            }
        end
    end
    return {
        player = { name = playerName(src), id = src },
        items = out, slots = Config.MaxSlots, maxWeight = Config.MaxWeight,
        weight = weightOf(list), hotbar = Config.HotbarSlots,
        account = {
            cash = cash,
            bank = tonumber(acc[1] and acc[1].bank) or 0,
            hunger = tonumber(acc[1] and acc[1].hunger) or 100,
            thirst = tonumber(acc[1] and acc[1].thirst) or 100
        },
        itemDefs = Items
    }
end

local function syncHud(src, account)
    if not Config.HudIntegration or type(account) ~= 'table' then return end
    local resource = Config.HudResource or 'hispania-hud'
    if GetResourceState(resource) ~= 'started' then return end

    -- El inventario es la fuente de verdad. El HUD solo refleja los valores persistidos.
    local ok, err = pcall(function()
        exports[resource]:setCash(src, tonumber(account.cash) or 0)
        exports[resource]:setBank(src, tonumber(account.bank) or 0)
        exports[resource]:setFood(src, tonumber(account.hunger) or 100)
        exports[resource]:setThirst(src, tonumber(account.thirst) or 100)
    end)
    if not ok then
        log(('No se pudo sincronizar con %s: %s'):format(resource, tostring(err)))
    end
end

local function sendInventory(src)
    local payload = inventoryPayload(src)
    if payload then
        syncHud(src, payload.account)
        TriggerClientEvent('vimp_inventory:state', src, payload)
    end
end

RegisterNetEvent('vimp_inventory:request', function()
    local src = source
    if not ensurePlayer(src) then return end
    sendInventory(src)
end)

RegisterNetEvent('vimp_inventory:move', function(fromSlot, toSlot, amount)
    local src, owner = source, ensurePlayer(source)
    fromSlot, toSlot = tonumber(fromSlot), tonumber(toSlot)
    amount = math.floor(tonumber(amount) or 0)
    if not owner or not fromSlot or not toSlot or fromSlot == toSlot or amount < 1 then return end
    local inv = rows(owner, 'player')
    local a, b
    for _, r in ipairs(inv) do
        if tonumber(r.slot) == fromSlot then a = r end
        if tonumber(r.slot) == toSlot then b = r end
    end
    if not a or tonumber(a.count) < amount then notify(src, 'Movimiento inválido', 'error'); return end
    if b and b.item ~= a.item then
        if amount ~= tonumber(a.count) then notify(src, 'Para intercambiar, mueve la pila completa', 'error'); return end
        sql('UPDATE vi_inventories SET slot=-1 WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',fromSlot})
        sql('UPDATE vi_inventories SET slot=? WHERE owner=? AND inv_type=? AND slot=?', {fromSlot,owner,'player',toSlot})
        sql('UPDATE vi_inventories SET slot=? WHERE owner=? AND inv_type=? AND slot=-1', {toSlot,owner,'player'})
    elseif b then
        local def = Items[a.item]
        if not def or not def.stack or (a.metadata or '{}') ~= (b.metadata or '{}') then
            notify(src, 'No se pueden combinar estos objetos', 'error'); return
        end
        sql('UPDATE vi_inventories SET count=count+? WHERE owner=? AND inv_type=? AND slot=?', {amount,owner,'player',toSlot})
        if tonumber(a.count) == amount then
            sql('DELETE FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',fromSlot})
        else
            sql('UPDATE vi_inventories SET count=count-? WHERE owner=? AND inv_type=? AND slot=?', {amount,owner,'player',fromSlot})
        end
    else
        if amount == tonumber(a.count) then
            sql('UPDATE vi_inventories SET slot=? WHERE owner=? AND inv_type=? AND slot=?', {toSlot,owner,'player',fromSlot})
        else
            local ok = addItem(owner, a.item, amount, parseJson(a.metadata), 'player')
            if not ok then notify(src, 'No se pudo dividir la pila', 'error'); return end
            sql('UPDATE vi_inventories SET count=count-? WHERE owner=? AND inv_type=? AND slot=?', {amount,owner,'player',fromSlot})
            local newest = sql('SELECT MAX(slot) AS s FROM vi_inventories WHERE owner=? AND inv_type=?', {owner,'player'})
            local newSlot = newest[1] and tonumber(newest[1].s)
            if newSlot and newSlot ~= toSlot then
                sql('UPDATE vi_inventories SET slot=-1 WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',newSlot})
                sql('UPDATE vi_inventories SET slot=? WHERE owner=? AND inv_type=? AND slot=-1', {toSlot,owner,'player'})
            end
        end
    end
    DiscordLog('objetos', 'Mover objeto', src, ('%s x%d: hueco %d -> %d'):format(a.item, amount, fromSlot, toSlot))
    sendInventory(src)
end)

local pendingAmmo = {}
local ammoRequestId = 0

RegisterNetEvent('vimp_inventory:use', function(slot, selectedWeaponHash)
    local src, owner = source, ensurePlayer(source)
    slot = tonumber(slot)
    if not owner or not slot then return end
    local found = sql('SELECT * FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',slot}) or {}
    local r = found[1]
    if not r then return end
    local def = Items[r.item]
    if not def or def.type == 'currency' then return end

    if def.type == 'weapon' then
        local metadata = parseJson(r.metadata)
        TriggerClientEvent('vimp_inventory:weaponEquip', src, {
            slot = slot, item = r.item, hash = def.weaponHash,
            ammo = math.max(0, math.floor(tonumber(metadata.ammo) or def.defaultAmmo or 0)),
            label = def.label
        })
        return
    end

    if def.type == 'ammo' then
        local weaponRows = rows(owner, 'player')
        local selected = tonumber(selectedWeaponHash)
        local target
        for _, weaponRow in ipairs(weaponRows) do
            local weaponDef = Items[weaponRow.item]
            if weaponDef and weaponDef.type == 'weapon' and weaponDef.ammoItem == r.item
                and (not selected or selected == 0 or tonumber(weaponDef.weaponHash) == selected) then
                target = weaponRow
                break
            end
        end
        if not target then
            notify(src, 'No tienes equipada una arma compatible con esta munición.', 'error')
            return
        end
        local weaponMetadata = parseJson(target.metadata)
        local currentAmmo = math.max(0, tonumber(weaponMetadata.ammo) or 0)
        local room = math.max(0, (Config.MaxWeaponAmmo or 9999) - currentAmmo)
        local loadCount = math.min(tonumber(r.count) or 0, room)
        if loadCount < 1 then notify(src, 'El arma ya tiene la munición máxima configurada.', 'error'); return end
        ammoRequestId = ammoRequestId + 1
        pendingAmmo[src] = pendingAmmo[src] or {}
        pendingAmmo[src][ammoRequestId] = { ammoSlot = slot, weaponSlot = tonumber(target.slot), ammoItem = r.item, count = loadCount, hash = tonumber(Items[target.item].weaponHash), item = target.item }
        TriggerClientEvent('vimp_inventory:ammoApply', src, ammoRequestId, tonumber(Items[target.item].weaponHash), loadCount)
        return
    end

    if def.consume and def.consume > 0 then
        local ok, err = removeItem(owner, r.item, def.consume, slot, 'player')
        if not ok then notify(src, err, 'error'); return end
    end
    if def.hunger or def.thirst then
        sql('UPDATE vi_accounts SET hunger=MIN(100,hunger+?), thirst=MIN(100,thirst+?) WHERE owner=?',
            {def.hunger or 0, def.thirst or 0, owner})
    end
    if def.heal then TriggerClientEvent('vimp_inventory:heal', src, def.heal) end
    audit(src, 'use_item', r.item)
    notify(src, 'Has usado: '..def.label, 'success')
    sendInventory(src)
end)

RegisterNetEvent('vimp_inventory:weaponResult', function(slot, success, reason)
    local src, owner = source, ensurePlayer(source)
    slot = tonumber(slot)
    if not owner or not slot then return end
    local found = sql('SELECT item FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',slot}) or {}
    local def = found[1] and Items[found[1].item]
    if not def or def.type ~= 'weapon' then return end
    if success then
        notify(src, 'Arma equipada: '..def.label, 'success')
        audit(src, 'equip_weapon', found[1].item)
    else
        notify(src, 'No se pudo equipar el arma: '..clean(tostring(reason or 'native no disponible'), 120), 'error')
    end
end)

RegisterNetEvent('vimp_inventory:ammoResult', function(requestId, success, reason)
    local src, owner = source, ensurePlayer(source)
    requestId = tonumber(requestId)
    local request = pendingAmmo[src] and pendingAmmo[src][requestId]
    if not owner or not request then return end
    pendingAmmo[src][requestId] = nil
    if not success then
        notify(src, 'No se pudo cargar la munición: '..clean(tostring(reason or 'native no disponible'), 120), 'error')
        return
    end
    local ammoRows = sql('SELECT count FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=? AND item=?', {owner,'player',request.ammoSlot,request.ammoItem}) or {}
    local weaponRows = sql('SELECT metadata FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=? AND item=?', {owner,'player',request.weaponSlot,request.item}) or {}
    if not ammoRows[1] or tonumber(ammoRows[1].count) < request.count or not weaponRows[1] then
        notify(src, 'La munición o el arma han cambiado; no se ha descontado el objeto.', 'error')
        return
    end
    local metadata = parseJson(weaponRows[1].metadata)
    metadata.ammo = math.min(Config.MaxWeaponAmmo or 9999, math.max(0, tonumber(metadata.ammo) or 0) + request.count)
    sql('UPDATE vi_inventories SET metadata=? WHERE owner=? AND inv_type=? AND slot=?', {safeJson(metadata),owner,'player',request.weaponSlot})
    removeItem(owner, request.ammoItem, request.count, request.ammoSlot, 'player')
    notify(src, 'Munición cargada: +'..request.count, 'success')
    audit(src, 'reload_weapon', request.item..' +'..request.count)
    sendInventory(src)
end)

RegisterNetEvent('vimp_inventory:syncWeaponAmmo', function(slot, ammo)
    local src, owner = source, ensurePlayer(source)
    slot, ammo = tonumber(slot), math.floor(tonumber(ammo) or -1)
    if not owner or not slot or ammo < 0 or ammo > (Config.MaxWeaponAmmo or 9999) then return end
    local found = sql('SELECT item, metadata FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',slot}) or {}
    local row = found[1]
    local def = row and Items[row.item]
    if not def or def.type ~= 'weapon' then return end
    local metadata = parseJson(row.metadata)
    if tonumber(metadata.ammo) ~= ammo then
        metadata.ammo = ammo
        sql('UPDATE vi_inventories SET metadata=? WHERE owner=? AND inv_type=? AND slot=?', {safeJson(metadata),owner,'player',slot})
    end
end)

local pendingWeaponDrops = {}

local function saveDroppedItem(src, owner, row, slot, count)
    local ped = GetPlayerPed(src)
    local pos = GetEntityCoords(ped)
    local dropOwner = 'drop:'..tostring(os.time())..':'..tostring(math.random(100000,999999))
    local ok = removeItem(owner, row.item, count, slot, 'player')
    if not ok then return false end
    sql('INSERT INTO vi_drops (owner,x,y,z,created_at) VALUES (?,?,?,?,?)',
        {dropOwner, pos.x, pos.y, pos.z, os.date('!%Y-%m-%d %H:%M:%S')})
    local added, err = addItem(dropOwner, row.item, count, parseJson(row.metadata), 'drop')
    if not added then
        -- Evitar perder el objeto si falla la escritura del drop.
        addItem(owner, row.item, count, parseJson(row.metadata), 'player')
        sql('DELETE FROM vi_drops WHERE owner=?', {dropOwner})
        notify(src, 'No se pudo crear el objeto en el suelo: '..tostring(err), 'error')
        return false
    end
    audit(src, 'drop_item', row.item..' x'..count)
    sendInventory(src)
    notify(src, 'Has soltado: '..(Items[row.item] and Items[row.item].label or row.item), 'success')
    return true
end

RegisterNetEvent('vimp_inventory:drop', function(slot, count)
    local src, owner = source, ensurePlayer(source)
    slot, count = tonumber(slot), math.floor(tonumber(count) or 0)
    if not owner or not slot or count < 1 then return end
    local found = sql('SELECT * FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',slot}) or {}
    local r = found[1]
    if not r or tonumber(r.count) < count then return end

    if r.item == 'cash' then notify(src, AVISO_CASH, 'error'); return end

    local def = Items[r.item]
    if def and def.type == 'weapon' then
        if count ~= 1 then notify(src, 'Las armas se sueltan de una en una.', 'error'); return end
        pendingWeaponDrops[src] = {slot = slot, item = r.item, count = 1}
        TriggerClientEvent('vimp_inventory:removeDroppedWeapon', src, slot, r.item)
        return
    end

    saveDroppedItem(src, owner, r, slot, count)
end)

RegisterNetEvent('vimp_inventory:weaponDropResult', function(slot, item, success, reason)
    local src = source
    local pending = pendingWeaponDrops[src]
    slot = tonumber(slot)
    if not pending or pending.slot ~= slot or pending.item ~= tostring(item or '') then return end
    if not success then
        pendingWeaponDrops[src] = nil
        notify(src, 'No se pudo soltar el arma: '..clean(tostring(reason or 'no se pudo retirar del personaje'), 140), 'error')
        return
    end
    pending.confirmed = true
    if pending.worldDropSeen then
        pendingWeaponDrops[src] = nil
    else
        CreateThread(function()
            Wait(5000)
            if pendingWeaponDrops[src] == pending then pendingWeaponDrops[src] = nil end
        end)
    end

    local owner = ensurePlayer(src)
    if not owner then return end
    -- Si weaponDropped ya retiró el objeto, no lo descontamos por segunda vez.
    if not pending.removed then
        local found = sql('SELECT * FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',slot}) or {}
        local row = found[1]
        if not row or row.item ~= pending.item then
            notify(src, 'El arma cambió de espacio; no se ha modificado el inventario.', 'error')
            return
        end
        local ok = removeItem(owner, row.item, 1, slot, 'player')
        if not ok then
            notify(src, 'El arma se soltó en el mundo, pero no se pudo actualizar el inventario. Avisa a un administrador.', 'error')
            return
        end
        audit(src, 'drop_weapon', row.item)
        sendInventory(src)
    end
    notify(src, 'Has soltado el arma en el suelo.', 'success')
end)

RegisterNetEvent('vimp_inventory:give', function(target, slot, count)
    local src, owner = source, ensurePlayer(source)
    target, slot, count = tonumber(target), tonumber(slot), math.floor(tonumber(count) or 0)
    if not owner or not target or target == src or not DoesPlayerExist(target) or not slot or count < 1 then return end
    local a, b = GetEntityCoords(GetPlayerPed(src)), GetEntityCoords(GetPlayerPed(target))
    if #(a-b) > Config.TransferDistance then notify(src, 'El jugador está demasiado lejos', 'error'); return end
    local found = sql('SELECT * FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?', {owner,'player',slot}) or {}
    local r = found[1]
    if not r or tonumber(r.count) < count then return end
    if r.item == 'cash' then notify(src, AVISO_CASH, 'error'); return end
    local targetOwner = ensurePlayer(target)
    local ok, err = canCarry(targetOwner, r.item, count, 'player')
    if not ok then notify(src, err, 'error'); return end
    if not removeItem(owner, r.item, count, slot, 'player') then return end
    local added, why = addItem(targetOwner, r.item, count, parseJson(r.metadata), 'player')
    if not added then
        addItem(owner, r.item, count, parseJson(r.metadata), 'player')
        notify(src, why, 'error'); return
    end
    notify(src, 'Objeto entregado a '..playerName(target), 'success')
    notify(target, 'Has recibido '..Items[r.item].label..' x'..count, 'success')
    sendInventory(src); sendInventory(target)
    audit(src, 'give_item', r.item..' -> '..playerName(target))
end)

RegisterNetEvent('vimp_inventory:money', function()
    notify(source, 'Ingresar y retirar está desactivado: el efectivo es el del juego.', 'error')
end)

RegisterNetEvent('vimp_inventory:adminAdd', function(target, item, count)
    local src = source
    if not isAdmin(src) then notify(src, 'Sin permiso de administración.', 'error'); return end
    target, item, count = tonumber(target), clean(item, 48):lower():gsub('_+', '_'), math.floor(tonumber(count) or 0)
    if not target or not DoesPlayerExist(target) then notify(src, 'Jugador no válido.', 'error'); return end
    if not Items[item] then notify(src, 'Objeto no registrado: '..tostring(item), 'error'); return end
    if item == 'cash' then notify(src, AVISO_CASH, 'error'); return end
    if count < 1 or count > 10000 then notify(src, 'Cantidad inválida.', 'error'); return end
    local owner = ensurePlayer(target)
    if not owner then notify(src, 'No se pudo identificar al jugador.', 'error'); return end
    local ok, err = addItem(owner, item, count, {}, 'player')
    if not ok then notify(src, err or 'No se pudo añadir el objeto.', 'error'); return end
    notify(src, 'Objeto entregado', 'success'); sendInventory(target)
    audit(src, 'admin_add_item', item..' x'..count..' -> '..playerName(target))
end)

local function adminReply(src, message, kind)
    if src == 0 then
        log(message)
    else
        notify(src, message, kind or 'info')
    end
end

local function adminGiveItem(src, target, item, count)
    debugLog('GIVEITEM_ATTEMPT', ('src=%s target=%s item=%s count=%s'):format(tostring(src), tostring(target), tostring(item), tostring(count)))
    if not isAdmin(src) then debugLog('GIVEITEM_DENIED', 'src='..tostring(src)..' sin permiso ACE'); adminReply(src, 'No tienes permiso para usar este comando.', 'error'); return end
    target, item, count = tonumber(target), clean(item, 48):lower():gsub('_+', '_'), math.floor(tonumber(count) or 0)
    if not target or not DoesPlayerExist(target) then debugLog('GIVEITEM_FAIL', 'target inválido/desconectado: '..tostring(target)); adminReply(src, 'Jugador no válido o desconectado.', 'error'); return end
    if not Items[item] then debugLog('GIVEITEM_FAIL', 'item no registrado: '..tostring(item)); adminReply(src, 'El objeto no existe en shared/items.lua: '..tostring(item), 'error'); return end
    if count < 1 or count > 100000000 then debugLog('GIVEITEM_FAIL', 'cantidad inválida: '..tostring(count)); adminReply(src, 'Cantidad inválida.', 'error'); return end

    local owner = ensurePlayer(target)
    if not owner then debugLog('GIVEITEM_FAIL', 'no se pudo identificar target='..tostring(target)); adminReply(src, 'No se pudo identificar al jugador (license/vimp).', 'error'); return end
    local ok, err
    if item == 'cash' then
        ok, err = false, AVISO_CASH
    else
        ok, err = addItem(owner, item, count, {}, 'player')
    end
    if not ok then debugLog('GIVEITEM_FAIL', ('addItem rechazó item=%s count=%s motivo=%s'):format(item, count, tostring(err))); adminReply(src, err or 'No se pudo entregar el objeto.', 'error'); return end
    debugLog('GIVEITEM_OK', ('item=%s count=%s target=%s owner_identificado=true'):format(item, count, target))
    sendInventory(target)
    adminReply(src, ('Entregado %s x%s a %s (ID %s).'):format(item, count, playerName(target), target), 'success')
    notify(target, ('Has recibido %s x%s.'):format(Items[item].label, count), 'success')
    audit(src, 'admin_give_item', item..' x'..count..' -> '..playerName(target))
end

RegisterCommand('giveitem', function(src, args)
    local ok, err = pcall(adminGiveItem, src, args[1], args[2], args[3])
    if not ok then
        debugLog('GIVEITEM_EXCEPTION', tostring(err))
        adminReply(src, 'Error interno en /giveitem. Revisa la consola del servidor.', 'error')
    end
end, false)

local function adminGiveMoney(src, target, amount)
    if not isAdmin(src) then adminReply(src, 'Sin permiso ACE: '..tostring(Config.AdminPermission or 'inventory.admin'), 'error'); return end
    target, amount = tonumber(target), math.floor(tonumber(amount) or 0)
    if not target or not DoesPlayerExist(target) then adminReply(src, 'Uso: /givemoney [id] [cantidad]. El ID debe estar conectado.', 'error'); return end
    if amount < 1 or amount > 100000000 then adminReply(src, 'Cantidad inválida (1–100000000).', 'error'); return end
    local owner = ensurePlayer(target)
    if not owner then adminReply(src, 'No se pudo identificar al jugador (license/vimp).', 'error'); return end
    sql('UPDATE vi_accounts SET bank=bank+? WHERE owner=?', {amount, owner})
    sendInventory(target)
    notify(target, ('Has recibido $%s en el banco.'):format(amount), 'success')
    adminReply(src, ('Entregados $%s en el banco a %s (ID %s).'):format(amount, playerName(target), target), 'success')
    audit(src, 'admin_give_money', amount..' -> '..playerName(target))
end

RegisterCommand('givemoney', function(src, args)
    local ok, err = pcall(adminGiveMoney, src, args[1], args[2])
    if not ok then
        log('givemoney error: '..tostring(err))
        adminReply(src, 'Error interno en /givemoney. Revisa la consola del servidor.', 'error')
    end
end, false)

RegisterCommand('givecash', function(src, args)
    local ok, err = pcall(adminGiveMoney, src, args[1], args[2])
    if not ok then
        log('givecash error: '..tostring(err))
        adminReply(src, 'Error interno en /givecash. Revisa la consola del servidor.', 'error')
    end
end, false)

local function clearPlayerInventory(src, args)
    if not isAdmin(src) then adminReply(src, 'No tienes permiso para usar este comando.', 'error'); return end
    local target = tonumber(args[1])
    if not target or not DoesPlayerExist(target) then
        adminReply(src, 'Uso: /clearinventory [id] — jugador no válido.', 'error')
        return
    end
    local owner = ensurePlayer(target)
    if not owner then adminReply(src, 'No se pudo identificar al jugador.', 'error'); return end

    sql("DELETE FROM vi_inventories WHERE owner=? AND inv_type='player'", {owner})
    sql('UPDATE vi_accounts SET cash=0 WHERE owner=?', {owner})
    TriggerClientEvent('vimp_inventory:clearWeapons', target)
    sendInventory(target)
    notify(target, 'Inventario personalizado vaciado. El personaje queda desarmado; el arsenal persistente de GTA VI no se borra.', 'error')
    adminReply(src, ('Inventario personalizado de %s (ID %s) vaciado. El saldo bancario se ha conservado.'):format(playerName(target), target), 'success')
    audit(src, 'admin_clear_inventory_and_weapons', playerName(target))
end
-- Integración con hispania-deathcam: vacía los objetos persistentes y el efectivo
-- registrado en la cuenta. El banco se conserva. El cliente recibe la orden de
-- retirar armas del personaje y se sincroniza el inventario.
exports('ClearOnDeath', function(playerId)
    playerId = tonumber(playerId)
    if not playerId or not DoesPlayerExist(playerId) then return false end

    local owner = ensurePlayer(playerId)
    if not owner then return false end

    sql("DELETE FROM vi_inventories WHERE owner=? AND inv_type='player'", {owner})
    sql('UPDATE vi_accounts SET cash=0 WHERE owner=?', {owner})
    TriggerClientEvent('vimp_inventory:clearWeapons', playerId)
    sendInventory(playerId)
    notify(playerId, 'Has perdido tus pertenencias al morir. Tu dinero del banco se conserva.', 'error')
    audit(0, 'death_clear_inventory', playerName(playerId))
    return true
end)

RegisterCommand('clearinventory', clearPlayerInventory, false)
RegisterCommand('deleteinventory', clearPlayerInventory, false) -- Alias compatible con el comando anterior.

RegisterCommand('clearweapons', function(src, args)
    if not isAdmin(src) then adminReply(src, 'No tienes permiso para usar este comando.', 'error'); return end
    local target = tonumber(args[1])
    if not target or not DoesPlayerExist(target) then
        adminReply(src, 'Uso: /clearweapons [id] — jugador no válido.', 'error')
        return
    end
    TriggerClientEvent('vimp_inventory:clearWeapons', target)
    notify(target, 'Administración ha retirado todas las armas del personaje.', 'error')
    adminReply(src, ('Personaje de %s (ID %s) desarmado. El arsenal persistente de GTA VI no se ha borrado.'):format(playerName(target), target), 'success')
    audit(src, 'admin_clear_weapons', playerName(target))
end, false)

RegisterCommand('inventorycheck', function(src, args)
    if not isAdmin(src) then adminReply(src, 'Sin permiso de administración.', 'error'); return end
    local target = tonumber(args[1]) or (src > 0 and src or nil)
    if not target or not DoesPlayerExist(target) then
        adminReply(src, 'Uso: /inventorycheck [id]. Desde consola debes indicar un ID conectado.', 'error')
        return
    end
    local owner = ensurePlayer(target)
    local account = owner and (sql('SELECT cash, bank FROM vi_accounts WHERE owner=?', {owner}) or {}) or {}
    local inv = owner and rows(owner, 'player') or {}
    local cashItem = owner and getCash(owner) or 0
    adminReply(src, ('Inventario OK | jugador=%s | items_registrados=%s | filas=%s | cash_item=$%s | bank=$%s | DB=%s'):format(
        playerName(target), tostring((function() local n=0 for _ in pairs(Items) do n=n+1 end return n end)()),
        tostring(#inv), tostring(cashItem), tostring(account[1] and account[1].bank or 0),
        tostring(type(VimpDbQuery) == 'function')), 'success')
end, false)

-- Errores Lua/NUI del cliente se reenvían para incluirlos en el mismo log.
local clientErrorLast = {}
RegisterNetEvent('vimp_inventory:clientError', function(e)
    local src = source
    if type(e) ~= 'table' then return end
    local now = os.time()
    if clientErrorLast[src] and now - clientErrorLast[src] < 2 then return end
    clientErrorLast[src] = now
    local function short(v, n) return tostring(v or ''):gsub('[%z\1-\31]', ' '):sub(1, n) end
    debugLog('CLIENT_ERROR', ('player=%s id=%s resource=%s runtime=%s message=%s file=%s line=%s stack=%s'):format(
        short(playerName(src), 48), src, short(e.resource, 80), short(e.runtime, 12), short(e.message, 500),
        short(e.file, 160), short(e.line, 12), short(e.stack, 900)))
end)

RegisterCommand('inventorylog', function(src)
    if not isAdmin(src) then adminReply(src, 'Sin permiso de administración.', 'error'); return end
    debugLog('MANUAL_MARK', 'El administrador solicitó revisar el log; player='..tostring(src))
    adminReply(src, 'Log actualizado: '..DEBUG_FILE..' (dentro de la carpeta del recurso vimp_inventory). Reinicia el recurso solo si el archivo no aparece.', 'success')
end, false)

RegisterCommand('inventoryhelp', function(src)
    adminReply(src, 'Comandos: /giveitem [id] [item] [cantidad] | /givemoney [id] [cantidad] | /clearinventory [id] | /clearweapons [id] | /deleteinventory [id] | /inventorycheck [id].', 'info')
end, false)

RegisterCommand(Config.OpenCommand, function(src)
    if src > 0 then TriggerClientEvent('vimp_inventory:open', src) end
end, false)

-- Public server exports for Job Manager, shops, crafting and other resources.
exports('AddItem', function(playerId, item, count, metadata)
    if item == 'cash' then return false end
    if not DoesPlayerExist(playerId) then return false, 'Jugador no conectado' end
    local owner = ensurePlayer(playerId)
    local ok, err = addItem(owner, item, count, metadata or {}, 'player')
    if ok then DiscordLog('objetos', 'AddItem (otro recurso)', playerId, tostring(item)..' x'..tostring(count)..' · '..tostring(GetInvokingResource and GetInvokingResource() or '?')); sendInventory(playerId) end
    return ok, err
end)
exports('RemoveItem', function(playerId, item, count, slot)
    if item == 'cash' then return false end
    if not DoesPlayerExist(playerId) then return false end
    local owner = ensurePlayer(playerId)
    local ok, err = removeItem(owner, item, count, slot, 'player')
    if ok then DiscordLog('objetos', 'RemoveItem (otro recurso)', playerId, tostring(item)..' x'..tostring(count)..' · '..tostring(GetInvokingResource and GetInvokingResource() or '?')); sendInventory(playerId) end
    return ok, err
end)
exports('GetItemCount', function(playerId, item)
    if not DoesPlayerExist(playerId) then return 0 end
    local owner = ensurePlayer(playerId)
    local found = sql('SELECT COALESCE(SUM(count),0) AS total FROM vi_inventories WHERE owner=? AND inv_type=? AND item=?',
        {owner,'player',item}) or {}
    return tonumber(found[1] and found[1].total) or 0
end)
exports('CanCarryItem', function(playerId, item, count)
    if not DoesPlayerExist(playerId) then return false end
    return canCarry(ensurePlayer(playerId), item, count or 1, 'player')
end)
exports('GetAccount', function(playerId)
    if not DoesPlayerExist(playerId) then return nil end
    local owner = ensurePlayer(playerId)
    local found = sql('SELECT bank FROM vi_accounts WHERE owner=?', {owner}) or {}
    return { cash = ensureCashItem(owner), bank = tonumber(found[1] and found[1].bank) or 0 }
end)
exports('AddMoney', function(playerId, account, amount)
    if not DoesPlayerExist(playerId) then return false end
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 or amount > 100000000 or (account ~= 'cash' and account ~= 'bank') then return false end
    local owner = ensurePlayer(playerId)
    if account == 'cash' then
        return false
    else
        sql('UPDATE vi_accounts SET bank=bank+? WHERE owner=?', {amount, owner})
    end
    DiscordLog('dinero', 'AddMoney (otro recurso)', playerId, tostring(account)..' +'..tostring(amount)..' · '..tostring(GetInvokingResource and GetInvokingResource() or '?')); sendInventory(playerId)
    return true
end)
exports('RemoveMoney', function(playerId, account, amount)
    if not DoesPlayerExist(playerId) then return false end
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 or amount > 100000000 or (account ~= 'cash' and account ~= 'bank') then return false end
    local owner = ensurePlayer(playerId)
    if account == 'cash' then
        return false
    else
        local acc = sql('SELECT bank AS balance FROM vi_accounts WHERE owner=?', {owner}) or {}
        if not acc[1] or tonumber(acc[1].balance) < amount then return false end
        sql('UPDATE vi_accounts SET bank=bank-? WHERE owner=?', {amount, owner})
    end
    DiscordLog('dinero', 'RemoveMoney (otro recurso)', playerId, tostring(account)..' -'..tostring(amount)..' · '..tostring(GetInvokingResource and GetInvokingResource() or '?')); sendInventory(playerId)
    return true
end)

-- Captura armas que el jugador obtiene fuera del inventario (mundo/rueda del juego).
-- playerWeaponChanged está documentado por VI:MP y comunica el hash del arma en mano.
local function normalizeWeaponHash(value)
    local n = tonumber(value)
    if not n and type(value) == 'string' then
        n = tonumber(value:gsub('^0[xX]', ''), 16)
    end
    if not n then return nil end
    return math.floor(n) & 0xFFFFFFFF
end

local function findWeaponItemByHash(hash)
    hash = normalizeWeaponHash(hash)
    if not hash or hash == 0 then return nil end
    for name, def in pairs(Items) do
        if def.type == 'weapon' and normalizeWeaponHash(def.weaponHash) == hash then
            return name, def
        end
    end
    return nil
end

local function registerPickedWeapon(playerId, weaponHash, ammo, origin)
    local src = tonumber(playerId)
    local hash = normalizeWeaponHash(weaponHash)
    if not src or src <= 0 or not DoesPlayerExist(src) or not hash or hash == 0 then return false end
    local owner = ensurePlayer(src)
    if not owner then return false end

    local item, def = findWeaponItemByHash(hash)
    if not item then
        debugLog('WEAPON_NOT_IN_CATALOG', ('src=%s hash=0x%08X origin=%s'):format(src, hash, tostring(origin)))
        TriggerClientEvent('vimp_inventory:weaponRemove', src, hash, 'arma fuera del catálogo del inventario')
        notify(src, 'Esta arma no está permitida en el inventario.', 'error')
        return false
    end

    local existing = sql("SELECT slot FROM vi_inventories WHERE owner=? AND inv_type='player' AND item=? LIMIT 1", {owner, item}) or {}
    if existing[1] then
        debugLog('WEAPON_ALREADY_REGISTERED', ('src=%s item=%s origin=%s'):format(src, item, tostring(origin)))
        return true
    end

    local ok, err = addItem(owner, item, 1, {ammo = math.max(0, math.floor(tonumber(ammo) or 0))}, 'player')
    if not ok then
        debugLog('WEAPON_PICKUP_REJECTED', ('src=%s item=%s reason=%s origin=%s'):format(src, item, tostring(err), tostring(origin)))
        TriggerClientEvent('vimp_inventory:weaponRemove', src, hash, err or 'sin espacio en inventario')
        notify(src, 'No puedes recoger '..def.label..': '..tostring(err), 'error')
        return false
    end

    debugLog('WEAPON_AUTO_REGISTER', ('src=%s item=%s hash=0x%08X ammo=%s origin=%s'):format(src, item, hash, tostring(ammo or 0), tostring(origin)))
    audit(src, 'weapon_pickup', item..' ('..tostring(origin)..')')
    notify(src, 'Arma guardada en el inventario: '..def.label, 'success')
    sendInventory(src)
    return true
end

-- Cuando se cambia al arma recogida, se registra automáticamente. Esto cubre
-- armas del mundo que no generan un weaponPickedUp de los drops sincronizados.
AddEventHandler('playerWeaponChanged', function(playerId, weaponHex)
    registerPickedWeapon(playerId or source, weaponHex, 0, 'playerWeaponChanged')
end)

local pendingWorldWeaponDrops = {}
AddEventHandler('weaponDropped', function(dropId, playerId, weaponHex, ammo)
    -- Si el drop procede del botón del inventario, conservamos el ID del item
    -- original aunque varios objetos melee compartan un WEAPONSPEC genérico.
    local pending = pendingWeaponDrops[tonumber(playerId)]
    local item = pending and pending.item or findWeaponItemByHash(weaponHex)
    if not item then return end
    pendingWorldWeaponDrops[tostring(dropId)] = {item = item, ammo = math.max(0, math.floor(tonumber(ammo) or 0))}
    if pending then
        pending.worldDropSeen = true
        -- Retirar el item del inventario en cuanto el servidor ve el pickup
        -- físico. Así no se pierde si otro jugador lo recoge inmediatamente.
        if not pending.confirmed and not pending.removed then
            local owner = ensurePlayer(tonumber(playerId))
            if owner then
                local found = sql('SELECT item FROM vi_inventories WHERE owner=? AND inv_type=? AND slot=?',
                    {owner,'player',pending.slot}) or {}
                if found[1] and found[1].item == pending.item then
                    local removed = removeItem(owner, pending.item, 1, pending.slot, 'player')
                    if removed then
                        pending.removed = true
                        audit(tonumber(playerId), 'drop_weapon', pending.item)
                        sendInventory(tonumber(playerId))
                    end
                end
            end
        end
        if pending.confirmed then pendingWeaponDrops[tonumber(playerId)] = nil end
    end
    debugLog('WEAPON_DROP_SEEN', ('drop=%s player=%s item=%s ammo=%s'):format(tostring(dropId), tostring(playerId), item, tostring(ammo)))
end)

AddEventHandler('weaponPickedUp', function(dropId, playerId)
    local key = tostring(dropId)
    local drop = pendingWorldWeaponDrops[key]
    pendingWorldWeaponDrops[key] = nil
    if not drop then
        debugLog('WEAPON_PICKUP_EVENT', ('drop=%s player=%s sin datos previos; se espera playerWeaponChanged'):format(key, tostring(playerId)))
        return
    end
    registerPickedWeapon(playerId or source, Items[drop.item] and Items[drop.item].weaponHash, drop.ammo, 'weaponPickedUp')
end)

AddEventHandler('weaponDropGone', function(dropId)
    pendingWorldWeaponDrops[tostring(dropId)] = nil
end)

RegisterNetEvent('vimp_inventory:wallet', function(amount)
    local src = source
    amount = math.tointeger(tonumber(amount))
    if not amount or amount < 0 or amount > 100000000 then return end
    local owner = ensurePlayer(src)
    if not owner then return end
    local antes = cartera[owner]
    cartera[owner] = amount
    if getCash(owner) ~= amount then
        local ok, err = setCash(owner, amount)
        if not ok then log('No se pudo reflejar la cartera: '..tostring(err)); return end
        sendInventory(src)
    end
    if antes and antes ~= amount then audit(src, 'shop_buy', ('cartera del juego $%d -> $%d'):format(antes, amount)) end
end)

AddEventHandler('playerDropped', function(reason)
    local owner = ident(source)
    if owner then cartera[owner] = nil end
    DiscordLog('general', 'Jugador desconectado', source, tostring(reason or ''))
    pendingAmmo[source] = nil
    pendingWeaponDrops[source] = nil
    clientErrorLast[source] = nil
    -- Inventories and accounts are persistent by license.
end)

CreateThread(function()
    Wait(300)
    local ok, err = pcall(init)
    if not ok then debugLog('INIT_EXCEPTION', tostring(err)) end
end)

AddEventHandler('playerJoining', function()
    DiscordLog('general', 'Jugador conectado', source, '')
end)

RegisterNetEvent('vimp_inventory:holstered', function(item)
    local src = source
    if not Items[tostring(item)] then return end
    DiscordLog('armas', 'Arma guardada', src, tostring(item))
end)

RegisterNetEvent('vimp_inventory:clothingLog', function(taking)
    DiscordLog('objetos', taking and 'Se ha quitado ropa' or 'Se ha puesto ropa', source, '')
end)

-- ===== Tiendas =====
local savedShops = parseJson(GetResourceKvpString('hrp_shops'))

local function allShops()
    local out = {}
    for i, s in ipairs(Config.ShopLocations) do out[#out+1] = { id = 'c'..i, type = s.type, x = s.x, y = s.y, z = s.z } end
    for _, s in ipairs(savedShops) do out[#out+1] = s end
    return out
end

local function distanceTo(src, s)
    local p = GetEntityCoords(GetPlayerPed(src))
    return math.sqrt((p.x - s.x)^2 + (p.y - s.y)^2 + (p.z - s.z)^2)
end

local function saveShops()
    SetResourceKvp('hrp_shops', safeJson(savedShops))
    TriggerClientEvent('vimp_inventory:shops', -1, allShops())
end

RegisterNetEvent('vimp_inventory:getShops', function()
    TriggerClientEvent('vimp_inventory:shops', source, allShops())
end)

RegisterCommand('addtienda', function(src, args)
    if src == 0 then return log('/addtienda se usa dentro del juego') end
    if not isAdmin(src) then return notify(src, 'Sin permiso.', 'error') end
    local kind = tostring(args[1] or '')
    if not Config.ShopTypes[kind] then return notify(src, 'Uso: /addtienda licoreria | tienda | gasolinera', 'error') end
    local p = GetEntityCoords(GetPlayerPed(src))
    savedShops[#savedShops+1] = { id = 's'..os.time()..math.random(1000, 9999), type = kind, x = p.x, y = p.y, z = p.z }
    saveShops()
    notify(src, 'Tienda creada: '..Config.ShopTypes[kind].label, 'success')
    audit(src, 'admin_add_shop', ('%s %.1f, %.1f, %.1f'):format(kind, p.x, p.y, p.z))
end, false)

RegisterCommand('deltienda', function(src)
    if src == 0 or not isAdmin(src) then return end
    for i, s in ipairs(savedShops) do
        if distanceTo(src, s) < 5.0 then
            table.remove(savedShops, i)
            saveShops()
            audit(src, 'admin_del_shop', s.type)
            return notify(src, 'Tienda eliminada', 'success')
        end
    end
    notify(src, 'No hay ninguna tienda creada en el juego a menos de 5 m', 'error')
end, false)

RegisterNetEvent('vimp_inventory:buy', function(shopId, item, count, method)
    local src = source
    local owner = ensurePlayer(src)
    count = math.floor(tonumber(count) or 0)
    if not owner or count < 1 or count > 50 then return end
    local shop
    for _, s in ipairs(allShops()) do if s.id == shopId then shop = s; break end end
    local kind = shop and Config.ShopTypes[shop.type]
    if not kind or distanceTo(src, shop) > Config.ShopDistance + 1.0 then return notify(src, 'Estás lejos de la tienda', 'error') end
    local price
    for _, entry in ipairs(kind.items) do if entry[1] == item then price = entry[2] end end
    if not price or not Items[item] then return end
    local total = price * count
    local fits, why = canCarry(owner, item, count, 'player')
    if not fits then return notify(src, why, 'error') end
    if method ~= 'bank' then return notify(src, 'En esta tienda solo se paga con banco.', 'error') end
    local bank = true
    local funds = bank and (sql('SELECT bank FROM vi_accounts WHERE owner=?', {owner})[1] or {}).bank or ensureCashItem(owner)
    if (tonumber(funds) or 0) < total then return notify(src, 'No tienes suficiente dinero', 'error') end
    local ok, err = addItem(owner, item, count, {}, 'player')
    if not ok then return notify(src, err, 'error') end
    if bank then sql('UPDATE vi_accounts SET bank=bank-? WHERE owner=?', {total, owner})
    else setCash(owner, ensureCashItem(owner) - total) end
    notify(src, ('Has comprado %s x%d por $%d'):format(Items[item].label, count, total), 'success')
    audit(src, 'shop_buy', ('%s x%d = $%d (%s, %s)'):format(item, count, total, kind.label, bank and 'banco' or 'efectivo'))
    sendInventory(src)
end)
