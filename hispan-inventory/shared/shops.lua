-- TIENDAS: aquí se configuran los productos y precios de cada tipo.
-- Los nombres de "item" deben existir en shared/items.lua
Config.BlipStyle = 0x811F9939 -- marcador genérico
Config.ShopTypes = {
    licoreria = {
        label = 'Licorería', sprite = nil, -- hash de sprite opcional
        items = { {'beer', 5}, {'wine', 12}, {'rum', 18}, {'whisky', 25}, {'chips', 3} }
    },
    tienda = {
        label = 'Tienda 24/7', sprite = nil,
        items = { {'water', 3}, {'cola', 4}, {'sandwich', 8}, {'chips', 3}, {'chocolate', 2}, {'bandage', 25}, {'phone', 250} }
    },
    gasolinera = {
        label = 'Gasolinera', sprite = nil,
        items = { {'water', 4}, {'energy', 6}, {'sandwich', 10}, {'chocolate', 3}, {'lockpick', 75} }
    },
}

-- Ubicaciones fijas (opcional). Lo más fácil es ir al sitio y usar /addtienda tipo
Config.ShopLocations = {
    -- { type = 'tienda', x = 0.0, y = 0.0, z = 0.0 },
}
