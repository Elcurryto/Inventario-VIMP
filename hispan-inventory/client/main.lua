local isOpen = false
local inventoryItems = {}
local ownedWeaponHashes = {}
local lastAmmoSent = {}
local lastWeaponBuildAt = 0
local equipped = nil -- { slot, item }
local equipping = false
local given = {}     -- specs ya entregados al personaje

local function nativeExists(name)
    return type(_G[name]) == 'function'
end

local function openInventory(shop)
    if isOpen then return end
    isOpen = true
    -- Mantener el teclado de keymaps disponible y dejar solo el cursor en la NUI.
    if type(SetNuiFocusKeepInput) == 'function' then SetNuiFocusKeepInput(true) end
    SetNuiFocus(true, true)
    if type(SetGameKeyboardBlocked) == 'function' then SetGameKeyboardBlocked(true) end
    if type(SetGameMouseBlocked) == 'function' then SetGameMouseBlocked(true) end
    SendNUIMessage(shop and {type='shop', shop=shop} or {type='open'})
    TriggerServerEvent('vimp_inventory:request')
end

local function closeInventory()
    isOpen = false
    if type(SetGameKeyboardBlocked) == 'function' then SetGameKeyboardBlocked(false) end
    if type(SetGameMouseBlocked) == 'function' then SetGameMouseBlocked(false) end
    if type(SetNuiFocusKeepInput) == 'function' then SetNuiFocusKeepInput(false) end
    SetNuiFocus(false, false)
    SendNUIMessage({type='close'})
end

RegisterNetEvent('vimp_inventory:open', function() openInventory() end)
function HrpOpenShop(shop) if not isOpen then openInventory(shop) end end
function HrpUiOpen() return isOpen end
RegisterNetEvent('vimp_inventory:state', function(data)
    inventoryItems = data and data.items or {}
    if equipped then
        local found
        for _, it in ipairs(inventoryItems) do
            if it.name == equipped.item then
                found = it.slot
                if it.slot == equipped.slot then break end
            end
        end
        if found then equipped.slot = found
        else
            given[weaponSpecs[equipped.item]] = nil
            holster()
        end
    end
    -- No se llama GiveWeaponToPed al sincronizar el inventario: hacerlo aquí
    -- volvería a solicitar todas las armas en cada actualización del inventario.
    SendNUIMessage({type='state', data=data})
end)

RegisterNetEvent('vimp_inventory:notify', function(message, kind)
    SendNUIMessage({type='notify', message=message, kind=kind})
end)

-- Los IDs weapon_* del inventario son identificadores internos/legacy, no hashes válidos de GTA VI.
-- VI:MP espera nombres WEAPONSPEC_* del catálogo real de GTA VI.
local weaponSpecs = {
    weapon_duke_1922_pistol = 'WEAPONSPEC_PISTOL_SERVICE_DEFAULT',
    weapon_fairview_kalinga_50 = 'WEAPONSPEC_PISTOL_FIFTYCAL_DEFAULT',
    weapon_girardi_es9_pistol = 'WEAPONSPEC_PISTOL_MILITARY_DEFAULT',
    weapon_klose_k17_mcd_pistol = 'WEAPONSPEC_PISTOL_POLYMER_DEFAULT',
    weapon_klose_k17_pistol = 'WEAPONSPEC_PISTOL_POLYMER_DEFAULT',
    weapon_pistol = 'WEAPONSPEC_PISTOL_SERVICE_DEFAULT',
    weapon_schlamm_drx_pistol = 'WEAPONSPEC_PISTOL_TACTICAL_DEFAULT',
    weapon_scorpio_nipper_38 = 'WEAPONSPEC_PISTOL_CIVILIAN_DEFAULT',
    weapon_duke_mustang_357_revolver = 'WEAPONSPEC_REVOLVER_MAGNUM_DEFAULT',
    weapon_hawk_and_little_38 = 'WEAPONSPEC_REVOLVER_CIVILIAN_DEFAULT',
    weapon_hawk_and_little_morgan = 'WEAPONSPEC_REVOLVER_CIVILIAN_DEFAULT',
    weapon_scorpio_akulus_revolver = 'WEAPONSPEC_REVOLVER_COMPACT_DEFAULT',
    weapon_wortham_wcr1 = 'WEAPONSPEC_REVOLVER_COMPACT_DEFAULT',
    weapon_adb_pd_90 = 'WEAPONSPEC_SMG_MICRO_DEFAULT',
    weapon_bzi_vatra = 'WEAPONSPEC_SMG_HEAVY_DEFAULT',
    weapon_deever_tech_dsg_smg = 'WEAPONSPEC_SMG_TACTICAL_DEFAULT',
    weapon_schlamm_dw_9_smg = 'WEAPONSPEC_SMG_COMBATPDW_DEFAULT',
    weapon_vom_feuer_vf5 = 'WEAPONSPEC_SMG_COMPACT_DEFAULT',
    weapon_vom_feuer_vf5c = 'WEAPONSPEC_SMG_COMPACT_SHORT',
    weapon_wortham_w_10 = 'WEAPONSPEC_SMG_MICRO_DEFAULT',
    weapon_zhang_wu_type_9 = 'WEAPONSPEC_SMG_MACHINE_DEFAULT',
    weapon_fortune_and_son_gorse_425 = 'WEAPONSPEC_SHOTGUN_PUMPACTION_SHORT',
    weapon_fortune_and_son_moreland_850 = 'WEAPONSPEC_SHOTGUN_PUMPACTION_DEFAULT',
    weapon_girardi_az1200_shotgun = 'WEAPONSPEC_SHOTGUN_SEMIAUTO_DEFAULT',
    weapon_girardi_super400_shotgun = 'WEAPONSPEC_SHOTGUN_COMBAT_DEFAULT',
    weapon_girardi_verro_shotgun = 'WEAPONSPEC_SHOTGUN_SEMIAUTO_SHORT',
    weapon_goodwin_comshot_12 = 'WEAPONSPEC_SHOTGUN_PUMPACTION_DEFAULT',
    weapon_kozlov_kvga_12 = 'WEAPONSPEC_SHOTGUN_PUMPACTION_DEFAULT',
    weapon_mason_and_keen_longshot = 'WEAPONSPEC_SHOTGUN_DOUBLE_DEFAULT',
    weapon_mason_and_keen_shortstraw = 'WEAPONSPEC_SHOTGUN_DOUBLE_SHORT',
    weapon_shotgun = 'WEAPONSPEC_SHOTGUN_PUMPACTION_DEFAULT',
    weapon_shrewsbury_drifter_shotgun = 'WEAPONSPEC_SHOTGUN_SBS_DEFAULT',
    weapon_shrewsbury_hobo_shotgun = 'WEAPONSPEC_SHOTGUN_SBS_SHORT',
    weapon_adb_fra = 'WEAPONSPEC_AUTORIFLE_BATTLE_DEFAULT',
    weapon_assault_rifle = 'WEAPONSPEC_AUTORIFLE_ASSAULT_DEFAULT',
    weapon_duke_556_assault_rifle = 'WEAPONSPEC_AUTORIFLE_CARBINE_DEFAULT',
    weapon_hillinger_heathen = 'WEAPONSPEC_AUTORIFLE_ASSAULT_DEFAULT',
    weapon_kozlov_hind_assault_rifle = 'WEAPONSPEC_AUTORIFLE_ASSAULT_SHORT',
    weapon_kozlov_kz_59 = 'WEAPONSPEC_AUTORIFLE_ASSAULT_DEFAULT',
    weapon_vom_feuer_vf_g1 = 'WEAPONSPEC_AUTORIFLE_SPECIAL_DEFAULT',
    weapon_hawk_and_little_mediator = 'WEAPONSPEC_TACRIFLE_CARBINE_DEFAULT',
    weapon_hillinger_m306 = 'WEAPONSPEC_TACRIFLE_HUNTING_DEFAULT',
    weapon_hillinger_m306_tmr = 'WEAPONSPEC_TACRIFLE_HUNTING_DEFAULT',
    weapon_wortham_w_14 = 'WEAPONSPEC_TACRIFLE_HUNTING_DEFAULT',
    weapon_wortham_w_22 = 'WEAPONSPEC_TACRIFLE_SPORTING_DEFAULT',
    weapon_fairview_ff_50 = 'WEAPONSPEC_SNIPER_COUNTRY_DEFAULT',
    weapon_fairview_ff_sr = 'WEAPONSPEC_SNIPER_COUNTRY_DEFAULT',
    weapon_fortune_and_son_laird_350 = 'WEAPONSPEC_SNIPER_COUNTRY_DEFAULT',
    weapon_shrewsbury_sm_69 = 'WEAPONSPEC_SNIPER_HUNTER_DEFAULT',
    weapon_shrewsbury_sms_01 = 'WEAPONSPEC_SNIPER_HUNTER_DEFAULT',
    weapon_adb_m350 = 'WEAPONSPEC_HEAVY_COMBATMG_DEFAULT',
    weapon_goodwin_lmg_6 = 'WEAPONSPEC_HEAVY_GPMG_DEFAULT',
    weapon_frag_grenade = 'WEAPONSPEC_THROWN_GRENADE_DEFAULT',
    weapon_flash_grenade = 'WEAPONSPEC_THROWN_GRENADE_DEFAULT',
    weapon_sticky_bomb = 'WEAPONSPEC_THROWN_BOMB_DEFAULT',
    weapon_molotov = 'WEAPONSPEC_THROWN_MOLOTOV_DEFAULT',
    weapon_baseball_bat = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_bushcraft_knife = 'WEAPONSPEC_MELEE_KNIFE_FIXED',
    weapon_diving_knife = 'WEAPONSPEC_MELEE_KNIFE_DIVER',
    weapon_edc_knife = 'WEAPONSPEC_MELEE_KNIFE_EDC',
    weapon_hunting_knife = 'WEAPONSPEC_MELEE_KNIFE_DEFAULT',

    -- Cuchillos: usan el spec de cuchillo genérico cuando no existe uno propio.
    weapon_chef_s_knife = 'WEAPONSPEC_MELEE_KNIFE_DEFAULT',
    weapon_combat_knife = 'WEAPONSPEC_MELEE_KNIFE_DEFAULT',
    weapon_fillet_knife = 'WEAPONSPEC_MELEE_KNIFE_DEFAULT',
    weapon_survival_knife = 'WEAPONSPEC_MELEE_KNIFE_DEFAULT',
    weapon_switchblade = 'WEAPONSPEC_MELEE_KNIFE_DEFAULT',
    weapon_machete = 'WEAPONSPEC_MELEE_KNIFE_FIXED',
    weapon_cleaver = 'WEAPONSPEC_MELEE_KNIFE_FIXED',
    weapon_vegetable_knife = 'WEAPONSPEC_MELEE_KNIFE_DEFAULT',

    -- Herramientas contundentes: spec de bate como fallback compatible.
    weapon_aluminum_bat = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_baton = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_brass_knuckles = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_claw_hammer_1 = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_claw_hammer_2 = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_claw_hammer_3 = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_club_hammer = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_crowbar = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_mallet = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_pipe = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_pipe_wrench_1 = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_pipe_wrench_2 = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_pool_cue = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_shovel = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_shovel_1 = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_shovel_2 = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_sledgehammer = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_spade = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_torque_wrench = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
    weapon_wrench = 'WEAPONSPEC_MELEE_BAT_DEFAULT',
}

local function normalizeWeaponHash(value)
    local n = tonumber(value)
    if not n then return nil end
    return n % 4294967296
end

-- VI:MP / GTA VI: GiveWeaponToPed crea el objeto del inventario del juego.
-- SetCurrentPedWeapon es el native GTA VI con nombre PascalCase; no usamos
-- el hash de GTA V ni Citizen.InvokeNative para seleccionarlo.
local function readCurrentWeaponHash(ped)
    if type(GetCurrentPedWeapon) ~= 'function' then return nil end
    if type(Citizen) ~= 'table' or type(Citizen.PointerValueInt) ~= 'function' then
        return nil
    end

    local ok, hasWeapon, weaponHash = pcall(
        GetCurrentPedWeapon, ped, Citizen.PointerValueInt(), 0, false
    )
    if not ok then return nil, tostring(hasWeapon) end
    if not hasWeapon then return 0 end
    return tonumber(weaponHash) or 0
end

local function setCurrentWeapon(ped, weaponName)
    -- El parámetro Hash acepta el nombre y VI:MP lo convierte a JOAAT.
    -- La llamada dentro de la función también captura natives no expuestos.
    local ok, err = pcall(function()
        SetCurrentPedWeapon(ped, weaponName, true, 0, false, false, 0)
    end)
    if not ok then return false, tostring(err) end
    return true
end


local putting = false
local function holster()
    local ped = PlayerPedId()
    if putting or not ped or ped == 0 then return end
    putting = true
    local item = equipped and equipped.item
    local spec = item and weaponSpecs[item]
    equipped, given = nil, {}
    CreateThread(function()
        -- Se prueban todos los métodos sin fiarse de la lectura del arma actual.
        -- El resultado de cada uno sale en la consola F8.
        local function try(name, fn)
            local ok, err = pcall(fn)
            print(('[hispan-inventory] guardar %s: %s'):format(name, ok and 'ok' or tostring(err)))
        end
        local entity
        try('objeto en mano', function() entity = GetCurrentPedWeaponEntityIndex(ped) end)
        try('manos vacias', function() SetCurrentPedWeapon(ped, 'WEAPON_UNARMED', true, 0, false, false, 0) end)
        try('ocultar', function() HidePedWeapons(ped, 2, true) end)
        Wait(200)
        if spec then try('quitar arma', function() RemoveWeaponFromPed(ped, joaat(spec)) end) end
        try('quitar todas', function() RemoveAllPedWeapons(ped, true, true) end)
        Wait(200)
        if entity and entity ~= 0 then
            try('borrar objeto', function()
                if DoesEntityExist(entity) then
                    SetEntityAsMissionEntity(entity, true, true)
                    DeleteEntity(entity)
                end
            end)
        end
        if item then TriggerServerEvent('vimp_inventory:holstered', item) end
        putting = false
    end)
end

local lastToggle = 0
local function useSlot(slot, selectedHash)
    local now = GetGameTimer()
    if now - lastToggle < 600 then return end
    lastToggle = now
    if equipped and equipped.slot == tonumber(slot) then holster() return end
    TriggerServerEvent('vimp_inventory:use', slot, selectedHash)
end

RegisterNUICallback('holster', function(_, cb) holster(); cb({ok=true}) end)

RegisterNetEvent('vimp_inventory:weaponEquip', function(data)
    if equipping and GetGameTimer() - equipping < 10000 then return end
    if equipped and data and equipped.slot == data.slot then holster(); return end
    equipping = GetGameTimer()
    CreateThread(function()
        local function finish(ok, detail)
            equipping = false
            if ok then
                equipped = { slot = data.slot, item = data.item }
                given[weaponSpecs[data.item]] = true
            end
            TriggerServerEvent('vimp_inventory:weaponResult', data.slot, ok, detail)
        end
        -- No sacar el arma nueva hasta terminar de guardar la anterior.
        while putting do Wait(50) end
        data = data or {}
        local item = tostring(data.item or '')
        local spec = weaponSpecs[item]

        if not spec then
            finish(false, 'El arma no tiene un WEAPONSPEC de GTA VI asignado: '..item)
            return
        end

        equipped = { slot = data.slot, item = data.item }

        local ped = PlayerPedId()

        if not ped or ped == 0 then
            finish(false, 'No se pudo obtener el personaje del jugador')
            return
        end

        if type(GiveWeaponToPed) ~= 'function' then
            finish(false, 'GiveWeaponToPed no está disponible en esta build')
            return
        end

        -- Si ya se entregó antes, solo se saca (sin las esperas de crearla).
        if given[spec] and setCurrentWeapon(ped, spec) then
            Wait(150)
            local held = readCurrentWeaponHash(ped)
            if held == nil or (type(joaat) == 'function' and held == joaat(spec)) then
                finish(true)
                return
            end
        end

        -- Esperar entre solicitudes de creación de armas.
        local now = GetGameTimer()
        local elapsed = now - lastWeaponBuildAt

        if lastWeaponBuildAt > 0 and elapsed < 1500 then
            Wait(1500 - elapsed)
        end

        local giveOk, accepted, reason = pcall(
            GiveWeaponToPed, ped, spec, tonumber(data.ammo) or 0
        )

        lastWeaponBuildAt = GetGameTimer()

        if giveOk and accepted == true then
            Wait(1600)
        else
            Wait(500)
        end

        local selectedHash = nil
        local selectError = nil
        local expectedHash = type(joaat) == 'function' and joaat(spec) or nil

        for attempt = 1, 8 do
            local selectOk, selectReason = setCurrentWeapon(ped, spec)

            if not selectOk then
                selectError = selectReason
                break
            end

            Wait(300)

            local currentHash, readError = readCurrentWeaponHash(ped)

            if currentHash ~= nil then
                selectedHash = currentHash

                if expectedHash and selectedHash == expectedHash then
                    finish(true)
                    return
                end
            end

            -- Fin de la comprobación de esta iteración.
        end -- ESTE end faltaba: cierra el bucle for.

        if not selectError and (selectedHash == nil or expectedHash == nil) then
            finish(true)
            return
        end

        local giveDetail

        if not giveOk then
            giveDetail = 'error GiveWeaponToPed: '..tostring(accepted)
        elseif accepted == true then
            giveDetail = 'entrega aceptada'
        else
            giveDetail = 'entrega='..tostring(reason or accepted)
        end

        local detail = ('No se pudo seleccionar %s (hash=%s, seleccionado=%s, %s, selección=%s)'):format(
            spec,
            tostring(expectedHash),
            tostring(selectedHash),
            giveDetail,
            tostring(selectError)
        )

        finish(false, detail)
    end)
end)

-- El servidor solo elimina el arma del inventario SQLite si el cliente
-- confirma que el native pudo retirarla del inventario real de GTA VI.
RegisterNetEvent('vimp_inventory:removeDroppedWeapon', function(slot, item)
    CreateThread(function()
        local ped = PlayerPedId()
        if not ped or ped == 0 then
            TriggerServerEvent('vimp_inventory:weaponDropResult', slot, item, false, 'personaje no disponible')
            return
        end

        local spec = weaponSpecs[tostring(item or '')]
        if not spec then
            TriggerServerEvent('vimp_inventory:weaponDropResult', slot, item, false, 'arma sin WEAPONSPEC')
            return
        end

        if type(MakePedDropWeapon) ~= 'function' then
            TriggerServerEvent('vimp_inventory:weaponDropResult', slot, item, false,
                'MakePedDropWeapon no está disponible en esta build de VI:MP')
            return
        end

        -- Seleccionar exactamente el arma que se va a soltar y dejar que GTA VI
        -- cree el pickup sincronizado en el mundo (no solo ocultarla de la mano).
        local selectOk, selectErr = pcall(function()
            SetCurrentPedWeapon(ped, spec, true, 0, false, false, 0)
        end)
        if not selectOk then
            TriggerServerEvent('vimp_inventory:weaponDropResult', slot, item, false, tostring(selectErr))
            return
        end

        Wait(350)
        local dropOk, dropEntity = pcall(MakePedDropWeapon, ped, true, 0, true, true)
        if not dropOk then
            TriggerServerEvent('vimp_inventory:weaponDropResult', slot, item, false, tostring(dropEntity))
            return
        end
        if not dropEntity or tonumber(dropEntity) == 0 then
            TriggerServerEvent('vimp_inventory:weaponDropResult', slot, item, false,
                'GTA VI no pudo crear el objeto del arma en el suelo')
            return
        end

        given[spec] = nil
        if equipped and equipped.item == item then equipped = nil end
        Wait(250)
        TriggerServerEvent('vimp_inventory:weaponDropResult', slot, item, true)
    end)
end)

RegisterNetEvent('vimp_inventory:clearWeapons', function()
    equipped, given = nil, {}
    CreateThread(function()
        local ped = PlayerPedId()

        if ped == nil or ped == 0 then
            return
        end

        local ok, err = setCurrentWeapon(ped, 'WEAPON_UNARMED')

        if not ok then
            print('[vimp_inventory] Error al seleccionar manos vacias: ' .. tostring(err))
        end
    end)
end)
RegisterNetEvent('vimp_inventory:ammoApply', function(requestId, weaponHash, amount)
    -- No se usan AddAmmoToPed/SetPedAmmo: no están confirmados como wrappers
    -- compatibles en la referencia actual de VI:MP. No confirmar carga falsa.
    TriggerServerEvent('vimp_inventory:ammoResult', requestId, false,
        'La API de esta build no expone un native de recarga confirmado para este recurso')
end)

RegisterNetEvent('vimp_inventory:heal', function(amount)
    local ped = PlayerPedId()
    if ped and ped ~= 0 and nativeExists('GetEntityHealth') and nativeExists('SetEntityHealth') then
        local health = GetEntityHealth(ped)
        local maxHealth = nativeExists('GetEntityMaxHealth') and GetEntityMaxHealth(ped) or 200
        SetEntityHealth(ped, math.min(maxHealth, health + tonumber(amount or 0)))
    end
end)

RegisterNUICallback('close', function(_, cb) closeInventory(); cb({ok=true}) end)
RegisterNUICallback('move', function(data, cb)
    TriggerServerEvent('vimp_inventory:move', data.from, data.to, data.count or 1); cb({ok=true})
end)
RegisterNUICallback('use', function(data, cb)
    local selectedHash = 0
    local ped = PlayerPedId()
    if ped and ped ~= 0 then
        local value = readCurrentWeaponHash(ped)
        selectedHash = tonumber(value) or 0
    end
    -- 0 significa que el servidor puede elegir cualquier arma compatible.
    useSlot(data.slot, selectedHash); cb({ok=true})
end)
RegisterNUICallback('drop', function(data, cb)
    TriggerServerEvent('vimp_inventory:drop', data.slot, data.count or 1); cb({ok=true})
end)
RegisterNUICallback('give', function(data, cb)
    TriggerServerEvent('vimp_inventory:give', data.target, data.slot, data.count or 1); cb({ok=true})
end)
RegisterNUICallback('money', function(data, cb)
    TriggerServerEvent('vimp_inventory:money', data.action, data.amount); cb({ok=true})
end)
RegisterNUICallback('adminAdd', function(data, cb)
    TriggerServerEvent('vimp_inventory:adminAdd', data.target, data.item, data.count); cb({ok=true})
end)

RegisterCommand('inventory_close', function() if isOpen then closeInventory() end end, false)
RegisterKeyMapping('inventory_close', 'Cerrar inventario', 'keyboard', 'ESC')
RegisterCommand('inventory_open', function()
    if isOpen then closeInventory() else openInventory() end
end, false)

-- TAB (VK 0x09): evita F3, reservado por defecto para la lista de jugadores de VI:MP.
if type(RegisterRawKeymap) == 'function' then
    RegisterRawKeymap('vimp_inventory_toggle', function()
        if isOpen then closeInventory() else openInventory() end
    end, function() end, 0x09)
else
    -- Compatibilidad con builds antiguas: usar F2 como alternativa si no existe RawKeymap.
    RegisterKeyMapping('inventory_open', 'Abrir/cerrar inventario', 'keyboard', 'F2')
end

-- Teclas 1, 2 y 3: equipar / guardar.
local lastPress = 0
local function hotbar(slot)
    if isOpen or (equipping and GetGameTimer() - equipping < 10000) then return end
    local now = GetGameTimer()
    if now - lastPress < 400 then return end
    lastPress = now
    if equipped then
        local same = equipped.slot == slot
        holster()
        if same or not Config.HotbarSwitch then return end
    end
    TriggerServerEvent('vimp_inventory:use', slot, 0)
end

if type(RegisterRawKeymap) == 'function' then
    for slot = 1, 3 do
        RegisterRawKeymap('vimp_inventory_hotbar_'..slot, function() hotbar(slot) end, function() end, 0x30 + slot)
    end
end

-- Captura errores Lua y NUI del propio inventario y los manda al log del servidor.
local lastClientErrorAt = 0
AddEventHandler('onClientScriptError', function(e)
    if type(e) ~= 'table' or e.resource ~= GetCurrentResourceName() then return end
    local now = GetGameTimer and GetGameTimer() or 0
    if now - lastClientErrorAt < 1500 then return end
    lastClientErrorAt = now
    TriggerServerEvent('vimp_inventory:clientError', {
        resource = tostring(e.resource or ''), runtime = tostring(e.runtime or ''),
        message = tostring(e.message or ''), file = tostring(e.file or ''),
        line = tostring(e.line or ''), stack = tostring(e.stack or '')
    })
end)


AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then
        if type(SetGameKeyboardBlocked) == 'function' then SetGameKeyboardBlocked(false) end
        if type(SetGameMouseBlocked) == 'function' then SetGameMouseBlocked(false) end
        if type(SetNuiFocusKeepInput) == 'function' then SetNuiFocusKeepInput(false) end
        SetNuiFocus(false, false)
    end
end)

CreateThread(function()
    Wait(2500)
    TriggerServerEvent('vimp_inventory:request')
end)
