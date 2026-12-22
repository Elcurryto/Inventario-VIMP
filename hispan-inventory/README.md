# Hispania Inventory para VI:MP — v1.1.1

Inventario independiente inspirado en ox_inventory. Recurso Lua + NUI para VI:MP, con SQLite nativo del servidor.

## Instalación

1. Copia `vimp_inventory` en `resources/`.
2. En `server.cfg`:

```cfg
ensure vimp_inventory
add_ace group.admin inventory.admin allow
# Asigna tu licencia al grupo admin (sustituye el identificador):
add_principal identifier.license:TU_LICENSE group.admin
```

3. Reinicia el servidor.
4. Abre con `/inventory` o F2.

Requiere una versión de VI:MP con CfxLua, NUI/WebView2 y `VimpDbQuery`.

## Incluido

- Inventario personal de 40 slots y capacidad base 30 kg.
- Hotbar de 5 espacios.
- Apilar, dividir y mover objetos con drag & drop.
- Usar objetos consumibles; hambre/sed persistentes y curación básica.
- Soltar objetos (persistencia de los registros de drop en DB).
- Dar objetos a jugadores cercanos con comprobación de distancia y capacidad.
- Efectivo como objeto apilable `cash` dentro del inventario; banco como cuenta independiente con depósitos/retiros.
- Catálogo editable de objetos.
- Catálogo de 117 armas basado en el `weapons.lua` proporcionado.
- Armas como objetos no apilables; al equiparlas el cliente usa el wrapper VI:MP `GiveWeaponToPed`.
- Munición separada por familia (`ammo_pistol`, `ammo_rifle`, etc.), vinculada a armas compatibles.
- Campo reservado de munición en metadata; la recarga real queda pendiente de native confirmado.
- ACE para administración y evento de entrega de objetos.
- Exports para integrar trabajos, crafting y tiendas:
  - `exports.vimp_inventory:AddItem(playerId, item, count, metadata)`
  - `exports.vimp_inventory:RemoveItem(playerId, item, count, slot)`
  - `exports.vimp_inventory:GetItemCount(playerId, item)`
  - `exports.vimp_inventory:CanCarryItem(playerId, item, count)`
  - `exports.vimp_inventory:GetAccount(playerId)`
  - `exports.vimp_inventory:AddMoney(playerId, 'cash'|'bank', amount)` (cash se acredita como item `cash`)
  - `exports.vimp_inventory:RemoveMoney(playerId, 'cash'|'bank', amount)` (cash se descuenta del item `cash`)

## Crear objetos

Edita `shared/items.lua`. Cada objeto define:
- `label`, `description`
- `weight` en gramos
- `stack` (boolean)
- `type` (`item` o `weapon`)
- `consume` (unidades que se consumen al usar)
- `hunger`, `thirst`, `heal` (efectos sencillos)

Ejemplo:

```lua
radio = {
    label = 'Radio',
    description = 'Comunicación de corto alcance.',
    weight = 450,
    stack = false,
    close = true,
    type = 'item',
    image = 'radio.png'
}
```

## Comandos de administración

Los siguientes comandos requieren ACE `inventory.admin` (o ejecutarse desde la consola del servidor). IMPORTANTE: `add_ace` solo concede el permiso al grupo; también debes añadir tu licencia con `add_principal`:

```text
/giveitem [id] [item] [cantidad]
/givemoney [id] [cantidad]
/deleteinventory [id]
/inventorycheck [id]
/inventoryhelp
```

Ejemplos:

```text
/giveitem 12 water 5
/giveitem 12 phone 1
/givemoney 12 2500
/deleteinventory 12
```

`deleteinventory` elimina los objetos y el efectivo del jugador, pero conserva su saldo bancario y sus valores de hambre/sed. El efectivo se identifica con el item `cash` y su cantidad equivale al saldo en dólares. El item tiene peso 0 para no penalizar la capacidad del inventario.

## Conectar con Job Manager

En server-side Lua:

```lua
local ok, err = exports.vimp_inventory:AddItem(playerId, 'water', 2)
local count = exports.vimp_inventory:GetItemCount(playerId, 'water')
local paid = exports.vimp_inventory:RemoveMoney(playerId, 'cash', 100)
```

Para salarios:

```lua
exports.vimp_inventory:AddMoney(playerId, 'bank', salary)
```

Asegúrate de que `vimp_inventory` arranque antes que el Job Manager:

```cfg
ensure vimp_inventory
ensure vimp_jobmanager
```

## Límites conocidos de esta entrega

Esta es una base funcional inicial, no una réplica completa de ox_inventory:
- El almacenamiento de drops se registra en SQLite, pero la búsqueda/recogida visual de drops del mundo y su expiración aún deben añadirse.
- Los cofres, guanteras, maleteros y stash compartidos requieren definir IDs persistentes y permisos por propiedad/vehículo; el esquema ya separa `inv_type`.
- Las tiendas y el crafting están preparados para integrarse mediante exports, pero sus menús y recetas no están implementados todavía.
- El botón de arma llama al wrapper documentado `GiveWeaponToPed(ped, weapon, ammo)`. VI:MP indica que acepta el nombre `WEAPONSPEC_*` o su hash JOAAT y que se debe esperar al menos 1,5 segundos entre solicitudes. Este wrapper añade el arma al inventario de armas del juego; la API documentada no promete seleccionar el arma en la mano.
- La recarga queda desactivada hasta integrar un native de munición que esté confirmado para la build del servidor. No se invocan aliases de GTA V no verificados.
- El intercambio de objetos está validado en servidor; para un servidor público conviene mover operaciones multi-tabla críticas a `VimpDbTransaction` y añadir límites de frecuencia por acción.
- El campo de hambre/sed se guarda y los consumibles lo modifican, pero no hay todavía degradación por tiempo ni HUD permanente.
- Los iconos son emojis de respaldo; puedes añadir PNG propios y cambiar el renderer.

## Seguridad

Los cambios de inventario se solicitan por eventos de red pero se validan en servidor. El cliente no decide pesos, cantidades existentes, definiciones de objetos, balances ni permisos. Las consultas SQL usan parámetros `?`. No expongas eventos de administración ni la base de datos a un panel web público.

## Referencias

- https://vimp.app/docs — NUI, Lua, eventos y SQLite (`VimpDbQuery`).
- https://github.com/VI-MP/VI-MP — código y releases oficiales.


## Integración con Hispania HUD

Activa en `shared/config.lua`:

```lua
Config.HudIntegration = true
Config.HudResource = 'hispania-hud'
```

Arranca los recursos en este orden:

```cfg
ensure hispania-hud
ensure vimp_inventory
```

Al iniciar, al abrir el inventario y tras cada operación que modifica las cuentas, el inventario sincroniza:
- `cash` → `hispania-hud:setCash`
- `bank` → `hispania-hud:setBank`
- `hunger` → `hispania-hud:setFood`
- `thirst` → `hispania-hud:setThirst`

El inventario es la fuente persistente de esos cuatro valores. La concentración y la vida siguen bajo el control del HUD/juego.


## Armas y munición

El catálogo `shared/weapons.lua` se generó desde el `weapons.lua` adjuntado. Los IDs de inventario siguen el formato `weapon_pistol`, `weapon_duke_1922_pistol`, etc. Cada arma es única (`stack=false`).

Ejemplos de administración:

```text
/giveitem 12 weapon_pistol 1
/giveitem 12 ammo_pistol 60
/giveitem 12 weapon_assault_rifle 1
/giveitem 12 ammo_rifle 120
```

Selecciona el arma en el inventario y pulsa **Equipar**. Para recargar, selecciona el objeto de munición compatible mientras tienes seleccionada en el juego el arma correspondiente y pulsa **Cargar**. En esta entrega la munición se puede entregar y guardar como objeto, pero la recarga está desactivada de forma segura: la documentación actual de VI:MP no confirma un native compatible de recarga para este recurso. No se descuentan balas si no se puede recargar.

Los nombres de munición son familias de inventario configurables, no etiquetas oficiales del juego. El sistema asigna pistolas, revólveres, SMG, escopetas, rifles, francotiradores, ametralladoras y lanzadores a sus respectivas familias.


## Reparación 1.1.1

- Corregido el fallo crítico de `/giveitem`: se pasaba una variable inexistente (`it`) en lugar del identificador `item`, lo que impedía entregar los objetos.
- Los permisos administrativos usan `IsPrincipalAceAllowed('player.<id>', 'inventory.admin')`, API ACE documentada por VI:MP.
- Normalización de IDs: `weapon__pistol` se corrige a `weapon_pistol`.
- Añadidos `/givecash`, `/inventoryhelp` y `/inventorycheck [id]`.
- Los errores de comandos quedan registrados en consola y se devuelve un mensaje al administrador.
- El cliente ya no vuelve a pedir todas las armas al juego cada vez que se actualiza el inventario.
- Quitados los intentos de recarga mediante `AddAmmoToPed` y `SetPedAmmo`, que no estaban confirmados como API compatible en la documentación consultada.

## Ocultar la interfaz integrada de VI:MP / GTA

Añade a `server.cfg` si quieres sustituir el HUD integrado por el de tu servidor:

```cfg
setr vimp_builtin_ui off
setr vimp_game_hud off
setr vimp_ui_drops off
```

`vimp_builtin_ui off` apaga todos los elementos de HUD integrados de VI:MP. `vimp_game_hud off` oculta los elementos HUD del juego (vida, dinero, arma, munición, etc.). `vimp_ui_drops off` oculta las etiquetas de drops de armas.

**Límite importante:** la documentación pública actual no ofrece una convar ni un native documentado para desactivar por completo el inventario/selector de armas nativo de GTA VI. Estos ajustes ocultan HUD y elementos de VI:MP/GTA, pero no convierten el inventario nativo del juego en el inventario NUI ni bloquean su menú. No se añade un supuesto native inventado para hacerlo.

## Permisos ACE: ejemplo correcto

```cfg
add_ace group.admin inventory.admin allow
add_principal identifier.license:TU_LICENSE group.admin
```

Sustituye `TU_LICENSE` por tu identificador real. Si no añades `add_principal`, el permiso puede estar concedido al grupo pero tu jugador no pertenecer a él.


## Registro de fallos (v1.1.2)

El recurso crea automáticamente `inventory-debug.log` en la carpeta raíz de `vimp_inventory`. Registra intentos y fallos de `/giveitem`, errores SQL y errores Lua/NUI del cliente que correspondan a este inventario. El archivo se limita aproximadamente a 450 KB para que no crezca sin control.

Después de reproducir el problema, envía `resources/vimp_inventory/inventory-debug.log` (la ruta puede variar según la carpeta donde tengas los recursos). También puedes ejecutar `/inventorylog` como administrador para añadir una marca al registro. No hacen falta imágenes de los objetos para diagnosticar si el comando llega a insertar el item en la base de datos.


## Armas (1.1.4)
- Al usar un arma del inventario, GiveWeaponToPed añade el WEAPONSPEC y SetCurrentPedWeapon la selecciona en la mano.
- Las armas que se cambian a equipar mediante playerWeaponChanged se registran automáticamente en el inventario si están en shared/items.lua.
- Los eventos weaponDropped/weaponPickedUp de VI:MP también se capturan cuando el drop tiene un hash conocido.
- Si el inventario está lleno o el arma no existe en el catálogo, se intenta retirar del personaje.
- La tecla predeterminada pasa de TAB a F2 para evitar conflicto con la rueda de armas; se puede cambiar en shared/config.lua.
- No se ejecuta RemoveAllPedWeapons al iniciar: evita borrar armas válidas sin una reconciliación fiable.


## Compatibilidad de equipamiento VI:MP 0.3.6-beta.3 (1.1.5)
El recurso selecciona armas mediante el native GTA VI `SetCurrentPedWeapon`
expuesto directamente por VI:MP. No utiliza el identificador de `Citizen.InvokeNative`
ni `GetHashKey` para equipar. La lectura del arma actual con `GetCurrentPedWeapon`
es opcional; si no está disponible, el recurso no bloquea la orden de equipar.


## Actualización 1.1.7 — armas, hotbar y soltar

- El botón Soltar para armas solicita al cliente crear un pickup físico sincronizado con `MakePedDropWeapon`; el inventario del servidor solo descuenta el arma cuando se confirma el proceso.
- Al recoger el pickup, el evento `weaponPickedUp` vuelve a registrar el arma en el inventario personalizado.
- Se añadieron WEAPONSPEC compatibles de respaldo para los 33 objetos de categoría Melee del catálogo. Los cuchillos usan el spec de cuchillo y las herramientas contundentes usan el spec de bate como modelo genérico; no todos conservan su modelo visual individual.
- Las teclas 1–5 usan los espacios 1–5 de la barra superior cuando la interfaz está cerrada.
- Requiere una build de VI:MP que exponga `MakePedDropWeapon` y los WEAPONSPEC indicados. Si el native no está disponible, el arma no se elimina de la base de datos y se muestra un error.

Instalación: haz copia de seguridad de la carpeta `vimp_inventory`, sustituye la carpeta completa por la de este ZIP y reinicia el recurso. No borres la base de datos SQLite.
