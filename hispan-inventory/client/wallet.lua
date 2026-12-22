-- GTA VI no tiene "native de dinero": el efectivo es un objeto del inventario del juego.
local CURRENCY_CASH = 0x7C407083

-- Comprueba estos nombres en vimp.app/natives
local getInventario = _G['InventoryGetInventoryIdFromPed']
local contarObjeto = _G['InventoryGetInventoryItemCountWithItemid']

local function leerCartera()
    if not getInventario or not contarObjeto then return nil end
    local inv = getInventario(PlayerPedId())
    if not inv then return nil end
    return contarObjeto(inv, CURRENCY_CASH, false), inv
end

RegisterCommand('diagdinero', function()
    print('[cartera] natives:', getInventario ~= nil, contarObjeto ~= nil)
    print('[cartera] efectivo del juego:', leerCartera())
end, false)

CreateThread(function()
    if not getInventario or not contarObjeto then
        print('[cartera] Faltan las natives de inventario: revisa los nombres')
        return
    end
    Wait(15000) -- esperar a que cargue el personaje
    local enviado, invAnterior, candidato, veces = nil, nil, nil, 0
    while true do
        Wait(500)
        local actual, inv = leerCartera()
        if actual then
            if inv ~= invAnterior then invAnterior, enviado, veces = inv, nil, 0 end
            if actual == candidato then veces = veces + 1 else candidato, veces = actual, 1 end
            -- la primera lectura exige 6 iguales; después, 2
            if actual ~= enviado and veces >= (enviado and 2 or 6) then
                enviado = actual
                TriggerServerEvent('vimp_inventory:wallet', actual)
            end
        end
    end
end)
