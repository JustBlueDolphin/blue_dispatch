local TABLES <const> = {
    [[CREATE TABLE IF NOT EXISTS blue_dispatch_calls (
        id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
        service VARCHAR(8) NOT NULL, shared TINYINT(1) NOT NULL DEFAULT 0,
        code VARCHAR(12) NOT NULL, title VARCHAR(80) NOT NULL, description VARCHAR(500) NOT NULL DEFAULT '',
        priority TINYINT NOT NULL DEFAULT 2, status VARCHAR(8) NOT NULL DEFAULT 'open',
        x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL, origin VARCHAR(80) NOT NULL,
        caller VARCHAR(50) NULL, caller_number VARCHAR(20) NULL, vehicle TEXT NULL, bed TEXT NULL,
        tracker TINYINT(1) NOT NULL DEFAULT 0,
        reports INT UNSIGNED NOT NULL DEFAULT 1,
        radius DOUBLE NULL,
        primary_unit VARCHAR(50) NULL,
        backup VARCHAR(8) NULL,
        outcome VARCHAR(16) NULL,
        outcome_note VARCHAR(500) NULL,
        closed_by VARCHAR(100) NULL,
        handover TEXT NULL,
        anonymous TINYINT(1) NOT NULL DEFAULT 0,
        incident_key VARCHAR(160) NULL,
        reminders TINYINT UNSIGNED NOT NULL DEFAULT 0,
        created_at DATETIME NOT NULL, updated_at DATETIME NOT NULL, closed_at DATETIME NULL,
        INDEX (status), INDEX (created_at),
        INDEX dispatch_caller (caller, id),
        INDEX dispatch_history (status, closed_at)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]],
    [[CREATE TABLE IF NOT EXISTS blue_dispatch_units (
        call_id INT UNSIGNED NOT NULL, citizenid VARCHAR(50) NOT NULL, name VARCHAR(80) NOT NULL,
        callsign VARCHAR(16) NULL, service VARCHAR(8) NOT NULL,
        attached_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        arrived_at DATETIME NULL,
        left_at DATETIME NULL,
        assigned_by VARCHAR(100) NULL,
        PRIMARY KEY (call_id, citizenid), INDEX (citizenid)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]],
    [[CREATE TABLE IF NOT EXISTS blue_dispatch_settings (
        id TINYINT UNSIGNED NOT NULL PRIMARY KEY, payload LONGTEXT NOT NULL
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]],
    [[CREATE TABLE IF NOT EXISTS blue_dispatch_log (
        call_id INT UNSIGNED NOT NULL, seq INT UNSIGNED NOT NULL, at DATETIME NOT NULL,
        kind VARCHAR(16) NOT NULL, who VARCHAR(100) NULL, text VARCHAR(600) NOT NULL,
        PRIMARY KEY (call_id, seq)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]],
}

-- Safe in-place upgrades for older MariaDB installations. Fresh installs already have all columns above.
local UPGRADES <const> = {
    [[ALTER TABLE blue_dispatch_calls
        ADD COLUMN IF NOT EXISTS reports INT UNSIGNED NOT NULL DEFAULT 1,
        ADD COLUMN IF NOT EXISTS radius DOUBLE NULL,
        ADD COLUMN IF NOT EXISTS primary_unit VARCHAR(50) NULL,
        ADD COLUMN IF NOT EXISTS backup VARCHAR(8) NULL,
        ADD COLUMN IF NOT EXISTS outcome VARCHAR(16) NULL,
        ADD COLUMN IF NOT EXISTS outcome_note VARCHAR(500) NULL,
        ADD COLUMN IF NOT EXISTS closed_by VARCHAR(100) NULL,
        ADD COLUMN IF NOT EXISTS handover TEXT NULL,
        ADD COLUMN IF NOT EXISTS anonymous TINYINT(1) NOT NULL DEFAULT 0,
        ADD COLUMN IF NOT EXISTS incident_key VARCHAR(160) NULL,
        ADD COLUMN IF NOT EXISTS reminders TINYINT UNSIGNED NOT NULL DEFAULT 0,
        ADD INDEX IF NOT EXISTS dispatch_caller (caller, id),
        ADD INDEX IF NOT EXISTS dispatch_history (status, closed_at)]],
    [[ALTER TABLE blue_dispatch_units
        ADD COLUMN IF NOT EXISTS arrived_at DATETIME NULL,
        ADD COLUMN IF NOT EXISTS left_at DATETIME NULL,
        ADD COLUMN IF NOT EXISTS assigned_by VARCHAR(100) NULL]],
}

local ready = false
exports('DownReady', function() return ready end)
exports('UnitsOnMap', function() return ready and require('server.settings').get().unitsOnMap end)

MySQL.ready(function()
    while true do
        local ok = pcall(function()
            for _, query in ipairs(TABLES) do MySQL.query.await(query) end
            for _, query in ipairs(UPGRADES) do pcall(MySQL.query.await, query) end
            require('server.settings').load()
            require('server.calls').load()
        end)
        if ok then break end
        lib.print.error('Dispatch database unavailable, retrying in 10 seconds')
        Wait(10000)
    end

    -- Exports, events, commands and the board loop start once the data is loaded.
    require 'server.sources'
    ready = true
    require 'server.detect'
    require 'server.reader'
    require 'server.board'
    require 'server.actions'

    lib.print.info('ready')
end)
