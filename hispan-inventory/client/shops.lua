local shops, blips, near = {}, {}, nil

local function clearBlips()
    for _, handle in ipairs(blips) do
        pcall(function() RemoveBlip(Citizen.PointerValueIntInitialized(handle)) end)
    end
    blips = {}
end

RegisterNetEvent('vimp_inventory:shops', function(list)
    shops = list or {}
    clearBlips()
    if type(BlipAddForCoords) ~= 'function' then return print('[tiendas] Blips no disponibles') end
    for _, s in ipairs(shops) do
        local kind = Config.ShopTypes[s.type]
        if kind then
            local ok, handle = pcall(BlipAddForCoords, Config.BlipStyle, s.x, s.y, s.z)
            if ok and handle and handle ~= 0 then
                blips[#blips+1] = handle
                if kind.sprite then pcall(SetBlipSprite, handle, kind.sprite, true) end
            end
        end
    end
end)

CreateThread(function()
    Wait(3000)
    TriggerServerEvent('vimp_inventory:getShops')
    while true do
        Wait(400)
        local ped, found = PlayerPedId(), nil
        if ped and ped ~= 0 and not HrpUiOpen() then
            local p = GetEntityCoords(ped)
            for _, s in ipairs(shops) do
                if Config.ShopTypes[s.type] and (p.x-s.x)^2 + (p.y-s.y)^2 + (p.z-s.z)^2 < Config.ShopDistance^2 then found = s; break end
            end
        end
        if (found and found.id) ~= (near and near.id) then
            SendNUIMessage({ type = 'prompt', text = found and ('E · ' .. Config.ShopTypes[found.type].label) or nil })
        end
        near = found
    end
end)

if type(RegisterRawKeymap) == 'function' then
    RegisterRawKeymap('vimp_inventory_shop', function()
        if not near or HrpUiOpen() then return end
        local kind, items = Config.ShopTypes[near.type], {}
        for _, e in ipairs(kind.items) do
            if Items[e[1]] then items[#items+1] = { name = e[1], price = e[2], label = Items[e[1]].label } end
        end
        SendNUIMessage({ type = 'prompt' })
        HrpOpenShop({ id = near.id, label = kind.label, items = items })
        near = nil
    end, function() end, 0x45)
end

RegisterNUICallback('buy', function(data, cb)
    TriggerServerEvent('vimp_inventory:buy', data.shop, data.item, data.count, data.method); cb({ ok = true })
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clearBlips() end
end)
