local queues, warned = {}, false
local colors = { objetos=15843072, armas=11146523, dinero=3066993, admin=10181046, errores=15158332, general=9807270 }

local function cut(v, n) return (tostring(v or ''):gsub('[%z\1-\31`]', ' '):sub(1, n)) end

function DiscordLog(category, title, src, details)
    local url = LogConfig.webhooks[category]
    if not url or url == '' then url = LogConfig.webhooks.general end
    if not url or url == '' then return end
    local who = 'Consola / servidor'
    src = tonumber(src)
    if src and src > 0 then
        who = ('%s (ID %d)\n%s'):format(cut(GetPlayerName(src), 48), src,
            cut(GetPlayerIdentifierByType(src, 'license') or GetPlayerIdentifierByType(src, 'vimp') or 'sin identificador', 90))
    end
    local q = queues[url] or {}
    queues[url] = q
    if #q >= 200 then table.remove(q, 1) end
    q[#q+1] = { title = cut(title, 200), color = colors[category] or colors.general,
        timestamp = os.date('!%Y-%m-%dT%H:%M:%SZ'),
        fields = { { name = 'Jugador', value = who }, { name = 'Detalle', value = cut(details ~= '' and details or '-', 900) } } }
end

-- Se agrupan para no superar el límite de peticiones de Discord.
CreateThread(function()
    while true do
        Wait(2500)
        for url, q in pairs(queues) do
            if #q > 0 then
                if type(PerformHttpRequest) ~= 'function' then
                    if not warned then print('[logs] Tu versión de VI:MP no tiene PerformHttpRequest; actualízala.'); warned = true end
                else
                    local batch = {}
                    for _ = 1, math.min(5, #q) do batch[#batch+1] = table.remove(q, 1) end
                    PerformHttpRequest(url, function(status)
                        if status < 200 or status >= 300 then print('[logs] Discord respondió '..tostring(status)) end
                    end, 'POST', json.encode({ username = LogConfig.name, embeds = batch, allowed_mentions = { parse = {} } }),
                    { ['Content-Type'] = 'application/json' })
                end
            end
        end
    end
end)
