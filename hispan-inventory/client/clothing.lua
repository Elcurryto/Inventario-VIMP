-- Quitar / volver a poner ropa a través de hispania_appearance.
local RES = 'hispania_appearance'
local groups = {
    head  = { '9925C067', '119F1244' },
    face  = { '7505EF42', 'B8F8D0AE', '7A4CDFC3', 'D49A5421', 'AA762282' },
    jacket= { 'B82D0DBA', 'E06D30CE', '70D4BE6A', '690FFEE0', '485EE834', 'AC641C9A' },
    shirt = { '1B3E549C', 'B7174333', '3F50F104' },
    legs  = { '1D4C528A', '917311A8', 'A0E3AB7F', '4E347DC1' },
    shoes = { 'D7C6BADD', '777EC6EF' },
    gloves= { 'EABE0032' },
    bag   = { 'A0D27180' },
    extra = { '284F1925', '7FE84E9E', 'E42FA6F7', '7939AA29', 'BCC9A791' },
    outfit= { 'E067789F', '908852AF', '1FA32872', 'AC82AD6B', '596DBAB8' },
}
local removed, pending, count = {}, nil, 0

local function say(text, kind) SendNUIMessage({ type = 'notify', message = text, kind = kind }) end
local function sendState(citizen)
    local off = {}
    for name in pairs(groups) do off[name] = removed[citizen .. name] ~= nil end
    SendNUIMessage({ type = 'clothing', off = off })
end

RegisterNUICallback('clothing', function(data, cb)
    cb({ ok = true })
    local name = tostring(data.group or '')
    if not groups[name] then return end
    if pending and GetGameTimer() - pending.at < 35000 then return say('Espera un momento', 'error') end
    if GetResourceState(RES) ~= 'started' then return say('Falta ' .. RES, 'error') end
    local set = exports[RES]:GetEquippedSet()
    if not set or not set.ok then return say('No se puede leer la ropa: ' .. tostring(set and set.error), 'error') end
    local key, rows, taking = set.citizenId .. name, removed[set.citizenId .. name], false
    if not rows then
        taking, rows = true, {}
        local wanted = {}
        for _, slot in ipairs(groups[name]) do wanted[slot] = true end
        for _, p in ipairs(set.pieces) do
            if wanted[p.slot] and not p.locked then
                rows[#rows + 1] = { slot = p.slot, hash = p.hash, variant = p.variant, remove = true }
            end
        end
        if #rows == 0 then return say('No llevas nada de eso', 'error') end
    end
    local send = {}
    for i, r in ipairs(rows) do send[i] = { slot = r.slot, hash = r.hash, variant = r.variant, remove = taking } end
    count = count + 1
    local request = 'ropa' .. count
    pending = { request = request, key = key, rows = rows, taking = taking, at = GetGameTimer() }
    local ok, why = exports[RES]:ApplyEquippedSet(set.citizenId, send, request)
    if not ok then pending = nil; say('No se pudo: ' .. tostring(why), 'error') end
end)

AddEventHandler(RES .. ':equipmentResult', function(request, citizen, ok, reason)
    if not pending or pending.request ~= request then return end
    local job = pending
    pending = nil
    if not ok then return say('No se pudo cambiar la ropa: ' .. tostring(reason), 'error') end
    removed[job.key] = job.taking and job.rows or nil
    say(job.taking and 'Prenda quitada' or 'Prenda puesta')
    TriggerServerEvent('vimp_inventory:clothingLog', job.taking)
    sendState(citizen)
end)
