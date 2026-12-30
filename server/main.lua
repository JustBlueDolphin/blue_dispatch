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
        runtime_state TEXT NULL,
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

-- Inspect installed columns and indexes before building ALTER statements. This works on
-- MySQL and MariaDB and leaves up-to-date installations alone, even without ALTER rights.
local UPGRADES <const> = {
    blue_dispatch_calls = {
        columns = {
            'reports INT UNSIGNED NOT NULL DEFAULT 1', 'radius DOUBLE NULL',
            'primary_unit VARCHAR(50) NULL', 'backup VARCHAR(8) NULL',
            'outcome VARCHAR(16) NULL', 'outcome_note VARCHAR(500) NULL',
            'closed_by VARCHAR(100) NULL', 'handover TEXT NULL',
            'anonymous TINYINT(1) NOT NULL DEFAULT 0', 'incident_key VARCHAR(160) NULL',
            'runtime_state TEXT NULL', 'reminders TINYINT UNSIGNED NOT NULL DEFAULT 0',
        },
        indexes = { 'dispatch_caller (caller, id)', 'dispatch_history (status, closed_at)' },
    },
    blue_dispatch_units = {
        columns = { 'arrived_at DATETIME NULL', 'left_at DATETIME NULL', 'assigned_by VARCHAR(100) NULL' },
    },
}

local function upgrade(name, schema)
    local changes = {}
    local function missing(definitions, query, field, kind)
        local existing = {}
        for _, row in ipairs(assert(MySQL.query.await(query .. name))) do
            existing[row[field]:lower()] = true
        end
        for _, definition in ipairs(definitions) do
            if not existing[definition:match('^%S+')] then
                changes[#changes + 1] = 'ADD ' .. kind .. ' ' .. definition
            end
        end
    end
    missing(schema.columns, 'SHOW COLUMNS FROM ', 'Field', 'COLUMN')
    if schema.indexes then missing(schema.indexes, 'SHOW INDEX FROM ', 'Key_name', 'INDEX') end
    if #changes > 0 then
        MySQL.query.await('ALTER TABLE ' .. name .. ' ' .. table.concat(changes, ', '))
    end
end

local ready = false
exports('GetMdtFeatures', function()
    if not ready then return { enabled = false } end
    return require('server.mdtOptions').localFeatures()
end)
exports('DownReady', function() return ready end)
exports('UnitsOnMap', function() return ready and require('server.settings').get().unitsOnMap end)

MySQL.ready(function()
    while true do
        local step = 'creating tables'
        local ok, err = pcall(function()
            for _, query in ipairs(TABLES) do MySQL.query.await(query) end
            for name, schema in pairs(UPGRADES) do
                step = 'upgrading ' .. name
                upgrade(name, schema)
            end
            step = 'recovering pending dispatch changes'
            require('server.store').recover()
            step = 'loading settings'
            require('server.settings').load()
            step = 'loading incidents'
            require('server.calls').load()
        end)
        if ok then break end
        lib.print.error(('Dispatch failed while %s (%s). Retrying in 10 seconds.'):format(step, tostring(err)))
        Wait(10000)
    end

    -- Exports, events, commands and the board loop start once the data is loaded.
    require 'server.sources'
    require 'server.detect'
    require 'server.reader'
    require 'server.board'
    require 'server.mdtBridge'
    require 'server.actions'
    ready = true
    lib.print.info('ready')
end)
