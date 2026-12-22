Config = {}

Config.OpenCommand = 'inventory'
Config.OpenKey = 'TAB' -- Apertura/cierre del inventario personalizado
Config.AdminPermission = 'inventory.admin'
Config.MaxSlots = 40
Config.MaxWeight = 30000 -- grams
Config.HotbarSlots = 3
-- false: con un arma en la mano, cualquier tecla 1-3 la guarda.
-- true: otra tecla cambia directamente al arma de ese hueco.
Config.HotbarSwitch = false
Config.DropDistance = 2.5
Config.TransferDistance = 3.0
Config.ShopDistance = 4.0
Config.CurrencySymbol = '$'
Config.StartCash = 500
Config.StartBank = 2500
Config.SaveNeeds = true
Config.MaxWeaponAmmo = 9999

-- Integración opcional con el HUD Hispania. El inventario es la fuente de verdad.
Config.HudIntegration = true
Config.HudResource = 'hispania-hud'
