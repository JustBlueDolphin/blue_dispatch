fx_version 'cerulean'
game 'gta5'
lua54 'yes'
use_experimental_fxv2_oal 'yes'

name 'blue_dispatch'
author 'JustBlueDolphin'
description 'Police, EMS and hospital dispatch: 4-panel HUD, full CAD console, patrol unit groups, ALPR plate scanner, radio channels, bed board and 911/311'
version '2.1.0'
repository 'https://github.com/JustBlueDolphin/blue_dispatch'

shared_script '@ox_lib/init.lua'

client_scripts {
    'client/main.lua',
    'client/detect.lua',
    'client/reader.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

ui_page 'web/build/index.html'

files {
    'shared/*.lua',
    'client/*.lua',
    'web/build/map/*',
    'web/build/index.html',
    'web/build/phone.html',
    'web/build/assets/*',
}

-- Optional integrations (blue_mdt, blue_vin, blue_mechanic, mm_radio, pma-voice, qbx_phone,
-- qbx_ambulancejob, qbx_police, qbx_medical, xt-prison) are detected automatically via GetResourceState.
dependencies {
    '/onesync',
    'ox_lib',
    'oxmysql',
    'qbx_core',
}
