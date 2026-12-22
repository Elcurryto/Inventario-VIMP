fx_version 'cerulean'
game 'gta5'
name 'hispan-inventory'
author 'OpenAI'
description 'Standalone VI:MP inventory and economy inspired by ox_inventory'
version '1.1.7'

ui_page 'web/index.html'

shared_scripts {
    'shared/config.lua',
    'shared/items.lua',
    'shared/weapons.lua',
    'shared/shops.lua'
}

client_scripts {
    'client/main.lua',
    'client/wallet.lua',
    'client/clothing.lua',
    'client/shops.lua'
}

server_scripts {
    'server/logs_config.lua',
    'server/logs.lua',
    'server/main.lua'
}

files {
    'web/**/*'
}
