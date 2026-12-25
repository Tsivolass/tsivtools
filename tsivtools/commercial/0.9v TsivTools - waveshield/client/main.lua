local permissions = nil
local root = nil

local function can(key)
    return permissions ~= nil and permissions.granted[key] == true
end

local function section(parent, label, description, builder, icon)
    local menu = tsivtools.Menu.Create(label)
    builder(menu)
    if #menu.items > 0 then
        parent:Attach(label, description, menu).icon = icon
    end
    return menu
end

local function group(menu, label, build)
    local heading = #menu.items + 1
    menu:Label(label)
    build()
    if #menu.items == heading then table.remove(menu.items) end
end

local function ask(title, submit, field, tone)
    field.id = 'value'
    field.type = 'text'
    local answer = tsivtools.Form({ title = title, submit = submit, tone = tone, fields = { field } })
    return answer and answer.value
end

local function stillOpen(page)
    Wait(500)
    return tsivtools.Menu.Current() == page
end

local function describe(player)
    return ('%s (ID %s)'):format(player.name, player.id)
end

local function findPlayer(id)
    local page = tsivtools.Menu.Current()
    local players = tsivtools.Request('player.list')
    if not players or not page or tsivtools.Menu.Current() ~= page then return nil end
    for _, player in ipairs(players) do
        if player.id == id then return player end
    end
    tsivtools.Notify(('Nobody is online with ID %s !'):format(id), 'error')
    return nil
end

local function enterId(onPick)
    local id = tsivtools.InputNumber('Player ID', '', 6)
    if not id then return end
    local player = findPlayer(id)
    if player then onPick(player) end
end

local function isDown(player)
    return player.health < 100
end

local function listPlayers(menu, players, onPick)
    for _, player in ipairs(players) do
        menu:Button(player.name, isDown(player) and 'Dead or still loading in' or '', function() onPick(player) end):Set({
            plate = player.id,
            right = ('%d ms'):format(player.ping),
            badge = player.rankLabel,
            keywords = player.id,
        })
    end
end

local function choosePlayer(title, onPick)
    if not can('player.list') then
        CreateThread(function()
            local id = tsivtools.InputNumber(title or 'Player ID', '', 6)
            if id then onPick({ id = math.floor(id), name = 'Player' }) end
        end)
        return
    end

    local picker = tsivtools.Menu.Create(title or 'Choose a player')
    picker.searchable = 'Search by name or ID'

    local function pick(player)
        tsivtools.Menu.Back()
        onPick(player)
    end

    picker.onOpen = function()
        picker:Load('player.list', nil, function(_, players)
            picker.subtitle = ('%d online'):format(#players)
            picker:Button('Enter an ID', 'If you already know it', function() enterId(pick) end)
            listPlayers(picker, players, pick)
        end)
    end
    tsivtools.Menu.Push(picker)
end

local function withTarget(fn)
    choosePlayer(nil, function(player) fn(player.id) end)
end

local function radiusList(menu, label, description, onPick)
    local values = {}
    for _, radius in ipairs(Config.arearadiusoptions) do
        values[#values + 1] = { label = radius .. 'm', value = radius }
    end
    return menu:List(label, description, values, function(value)
        onPick(value)
    end)
end

local noclipSpeeds = {
    { label = 'slow',   value = 0.5 },
    { label = 'normal', value = 1.0 },
    { label = 'fast',   value = 2.5 },
    { label = 'silly',  value = 6.0 },
}
local noclipSpeed = 2

local function buildSelf(menu)
    group(menu, 'Powers', function()
        if can('self.godmode') then
            menu:Checkbox('God mode', 'You take no damage', function() return tsivtools.State.god end, function(state)
                tsivtools.ToggleGod(state)
            end)
        end

        if can('self.invisible') then
            menu:Checkbox('Invisible', 'Nobody can see you', function() return tsivtools.State.invisible end, function(state)
                tsivtools.ToggleInvisible(state)
            end)
        end

        if can('self.noclip') then
            menu:Checkbox('Noclip', 'Fly through everything', function() return tsivtools.State.noclip end, function(state)
                tsivtools.ToggleNoclip(state)
            end)

            local speeds = menu:List('Noclip speed', 'How fast you move with noclip', noclipSpeeds, function(value, index)
                noclipSpeed = index
                tsivtools.SetNoclipSpeed(value)
                tsivtools.Notify(('Noclip speed set to %s'):format(noclipSpeeds[index].label), 'info')
            end, function(value, index)
                noclipSpeed = index
                tsivtools.SetNoclipSpeed(value)
            end)
            speeds.selected = noclipSpeed
        end
    end)

    group(menu, 'Health', function()
        if can('self.heal') then
            menu:Button('Heal yourself', 'Back to full health', function()
                local ped = PlayerPedId()
                SetEntityHealth(ped, GetEntityMaxHealth(ped))
                ClearPedBloodDamage(ped)
                tsivtools.Notify('Healed', 'success')
            end)
        end

        if can('self.armour') then
            menu:Button('Full armour', 'Gives you 100 armour', function()
                SetPedArmour(PlayerPedId(), 100)
                tsivtools.Notify('Armour restored', 'success')
            end)
        end
    end)

    group(menu, 'Teleport', function()
        if can('self.tpmarker') then
            menu:Button('To your waypoint', 'Set a waypoint on the map first', function()
                tsivtools.TeleportToMarker()
            end)
        end

        if can('self.tpsaved') and #Config.teleports > 0 then
            local teleports = menu:Submenu('To a saved location', 'The places set in the config')
            for index, entry in ipairs(Config.teleports) do
                teleports:Button(entry.label, ('%.0f, %.0f, %.0f'):format(entry.coords.x, entry.coords.y, entry.coords.z), function()
                    tsivtools.Action('self.teleport', { saved = index })
                end)
            end
        end

        if can('self.tpcoords') then
            menu:Button('To coordinates', 'Type or paste x, y, z', function()
                local input = ask('Teleport to coordinates', 'Teleport', {
                    label = 'Coordinates (x y z)', max = 48, required = true, placeholder = '195.0, -933.0, 30.7',
                })
                if not input then return end

                local x, y, z = input:match('(-?%d+%.?%d*)[%s,]+(-?%d+%.?%d*)[%s,]+(-?%d+%.?%d*)')
                if not x then
                    tsivtools.Notify('Could not read those coordinates !', 'error')
                    return
                end

                tsivtools.Action('self.teleport', { x = tonumber(x), y = tonumber(y), z = tonumber(z) })
            end)
        end
    end)
end

local function spectatePlayer(player)
    tsivtools.Action('player.spectate', { target = player.id })
    tsivtools.Menu.Close()
end

local function stopSpectating()
    tsivtools.StopSpectating()
    tsivtools.Action('player.spectate', {})
end

local function warnPlayer(player)
    local reason = ask(('Warn %s'):format(describe(player)), 'Warn', { label = 'Reason', max = 120 }, 'warn')
    if reason then tsivtools.Action('player.warn', { target = player.id, reason = reason }) end
end

local function kickPlayer(player)
    local reason = ask(('Kick %s'):format(describe(player)), 'Kick', { label = 'Reason', max = 120 }, 'danger')
    if reason then tsivtools.Action('player.kick', { target = player.id, reason = reason }) end
end

local function banPlayer(player)
    local answer = tsivtools.Form({
        title = ('Ban %s'):format(describe(player)),
        submit = 'Ban',
        tone = 'danger',
        fields = {
            {
                id = 'minutes', label = 'Length in minutes', type = 'number', whole = true, hint = 'Pick one or type it, 0 is permanent',
                min = 0, maxValue = 5256000, required = true,
                presets = {
                    { label = '1 hour',    value = 60 },
                    { label = '1 day',     value = 1440 },
                    { label = '3 days',    value = 4320 },
                    { label = '7 days',    value = 10080 },
                    { label = '30 days',   value = 43200 },
                    { label = 'Permanent', value = 0 },
                },
            },
            { id = 'reason', label = 'Reason', type = 'text', max = 150 },
        },
    })
    if not answer then return end
    tsivtools.Action('player.ban', { target = player.id, minutes = answer.minutes, reason = answer.reason })
end

local function waveBan(player)
    local answer = tsivtools.Form({
        title = ('WaveShield ban %s'):format(describe(player)),
        submit = 'Ban',
        tone = 'danger',
        fields = {
            {
                id = 'duration', label = 'WaveShield duration value (0 = permanent)', type = 'number', whole = true,
                default = 0, min = 0, maxValue = 2147483647, required = true,
            },
            { id = 'reason', label = 'Reason', type = 'text', max = 150, required = true },
        },
    })
    if not answer then return end
    tsivtools.Action('security.waveshield.ban', {
        target = player.id, duration = math.floor(answer.duration), reason = answer.reason,
    })
end

local function slayPlayer(player)
    if tsivtools.Confirm(('Slay %s?'):format(describe(player)), 'This kills them on the spot.', 'Slay') then
        tsivtools.Action('player.slay', { target = player.id })
    end
end

local function monitorPlayer(player)
    local longest = Config.security.maxMonitorMinutes
    local answer = tsivtools.Form({
        title = ('Monitor %s'):format(describe(player)),
        submit = 'Monitor',
        fields = {
            {
                id = 'minutes', label = ('Minutes (1 to %d)'):format(longest), type = 'number', whole = true,
                default = longest, min = 1, maxValue = longest, required = true,
            },
        },
    })
    if answer then
        TriggerServerEvent('tsivtools:security:monitor', player.id, math.floor(answer.minutes))
    end
end

local function tagPlayer(player)
    local answer = tsivtools.Form({
        title = ('Tag %s'):format(describe(player)),
        submit = 'Add tag',
        fields = {
            { id = 'content', label = 'Tag', type = 'text', max = 160, required = true },
            {
                id = 'duration', label = 'Duration', type = 'text', default = 'permanent', max = 24,
                hint = 'Like 30m, 2h, 7d, 4w or permanent',
                presets = {
                    { label = '1 hour',    value = '1h' },
                    { label = '1 day',     value = '1d' },
                    { label = '7 days',    value = '7d' },
                    { label = '30 days',   value = '30d' },
                    { label = 'Permanent', value = 'permanent' },
                },
            },
        },
    })
    if not answer then return end
    tsivtools.Action('player.tag', { target = player.id, duration = answer.duration, content = answer.content })
end

local function watchPlayer(player)
    local note = ask(('Watch %s'):format(describe(player)), 'Add to watchlist', { label = 'Note', max = 160 })
    if note then tsivtools.Action('watchlist.add', { target = player.id, note = note }) end
end

local function linkPlayer(player)
    withTarget(function(related)
        local title = ('Link %s with ID %s'):format(describe(player), related)
        local note = ask(title, 'Link', { label = 'Note', max = 160, placeholder = 'Same person, same crew...' })
        if note then tsivtools.Action('player.link', { target = player.id, related = related, note = note }) end
    end)
end

local function setRank(player, rank, label)
    local removing = rank == 'none'
    local title = removing and ('Remove the staff rank of %s?'):format(describe(player))
        or ('Set %s to %s?'):format(describe(player), label)
    if tsivtools.Confirm(title, 'Their permissions change straight away.', removing and 'Remove rank' or 'Set rank') then
        tsivtools.Action('player.setrank', { target = player.id, rank = rank })
    end
end

local function deleteSpawned(player, kind)
    local text = kind == 'all' and 'Every vehicle, prop and ped they spawned gets deleted.'
        or 'Every prop they spawned gets deleted.'
    if tsivtools.Confirm(('Clean up after %s?'):format(describe(player)), text, 'Delete') then
        tsivtools.Action('cleanup.player', { target = player.id, kind = kind })
    end
end

local function giveVehicle(player)
    local answer = tsivtools.Form({
        title = ('Give %s a vehicle'):format(describe(player)),
        submit = 'Give',
        fields = {
            { id = 'model', label = 'Model name', type = 'text', max = 32, required = true },
            { id = 'plate', label = 'Plate', type = 'text', max = 8, hint = 'Leave it empty to generate one' },
        },
    })
    if not answer then return end
    tsivtools.Action('garage.give', { target = player.id, model = answer.model, plate = answer.plate })
end

local function removeVehicle(player)
    local plate = ask(('Remove a vehicle from %s'):format(describe(player)), 'Remove',
        { label = 'Plate', max = 8, required = true }, 'danger')
    if plate then tsivtools.Action('garage.remove', { target = player.id, plate = plate }) end
end

local function openGarage(name, target)
    local page = tsivtools.Menu.Create('Garage', name)

    local function removeListed(vehicle)
        if not tsivtools.Confirm(('Remove %s (%s)?'):format(vehicle.model, vehicle.plate),
            ('It leaves the garage of %s for good.'):format(name), 'Remove') then return end
        tsivtools.Action('garage.remove', { target = target, plate = vehicle.plate })
        if stillOpen(page) then page.onOpen() end
    end

    page.onOpen = function()
        page:Load('garage.lookup', { target = target }, function(_, result)
            local lines = result.lines
            if not result.vehicles then
                page:Text(lines[1])
                return
            end

            for index, label in ipairs({ 'Owner', 'Identifier', 'Vehicles' }) do
                page:Info(label, lines[index]:match(':%s*(.*)$'))
            end

            if #result.vehicles == 0 then page:Text('This garage is empty') end
            for index, vehicle in ipairs(result.vehicles) do
                local added = lines[index + 4]:match('added .+$') or ''
                local row
                if can('garage.remove') then
                    row = page:Button(vehicle.model, added ~= '' and added or 'Enter removes it from the garage', function()
                        removeListed(vehicle)
                    end)
                else
                    row = page:Info(vehicle.model, added)
                end
                row.plate = vehicle.plate
            end
        end)
    end
    tsivtools.Menu.Push(page)
end

local function reportOn(player, title, name, payloadFrom)
    local page = tsivtools.Menu.Create(title)
    page.onOpen = function()
        page:Load('player.identifiers', { target = player.id }, function(_, details)
            local result = tsivtools.Request(name, payloadFrom(details.identifier))
            page.lines = result and result.lines or { 'No answer from the server. Try again !' }
        end)
    end
    tsivtools.Menu.Push(page)
end

local function openPlayerLogs(player)
    if not can('player.identifiers') then
        tsivtools.Report('Logs', 'logs.lookup', { query = player.name, limit = 40 })
        return
    end
    reportOn(player, 'Logs', 'logs.lookup', function(identifier)
        return { query = identifier or tostring(player.id), limit = 40 }
    end)
end

local function openWaveProfile(player)
    reportOn(player, 'WaveShield profile', 'security.waveshield.profile', function(identifier)
        return { identifier = identifier }
    end)
end

local function playerHeader(player)
    return {
        plate = player.id,
        title = player.name,
        badge = player.rankLabel,
        facts = {
            { 'Ping', ('%d ms'):format(player.ping) },
            { 'Health', isDown(player) and 'Dead or loading in' or tostring(player.health) },
        },
    }
end

local function openPlayer(player)
    local page = tsivtools.Menu.Create(player.name)
    page.header = playerHeader(player)

    local fresh = true
    page.onOpen = function()
        if fresh then
            fresh = false
            return
        end
        local latest = findPlayer(player.id)
        if latest then page.header = playerHeader(latest) end
    end

    local target = { target = player.id }

    local function action(label, description, name)
        if not can(name) then return end
        page:Button(label, description, function() tsivtools.Action(name, target) end)
    end

    local function report(label, description, permission, name)
        if not can(permission) then return end
        page:Button(label, description, function() tsivtools.Report(label, name, target) end)
    end

    local function open(label, description, permission, opener, tone)
        if not can(permission) then return end
        page:Button(label, description, function() opener(player) end).tone = tone
    end

    group(page, 'Quick actions', function()
        action('Go to', 'Teleport yourself to them', 'player.goto')
        action('Bring', 'Teleport them to you', 'player.bring')
        open('Spectate', 'Closes the menu, Backspace brings you back', 'player.spectate', spectatePlayer)
        if can('player.freeze') then
            page:Button('Freeze', 'Lock them in place', function()
                tsivtools.Action('player.freeze', { target = player.id, state = true })
            end)
            page:Button('Unfreeze', 'Let them move again', function()
                tsivtools.Action('player.freeze', { target = player.id, state = false })
            end)
        end
        action('Heal', 'Full health and armour', 'player.heal')
        action('Revive', 'Get them back on their feet', 'player.revive')
        open('Stop spectating', 'Back to where you were', 'player.spectate', stopSpectating)
    end)

    group(page, 'Look into', function()
        report('Security profile', 'Risk, detections and history', 'security.view', 'security.profile')
        report('Identifiers', 'License, Steam, Discord and the rest', 'player.identifiers', 'player.identifiers')
        open('Logs', 'The last 40 records about them', 'staff.logs', openPlayerLogs)
        report('Rating', 'Tags, links, bans and records on one page', 'player.rating', 'player.rating')
        report('Aliases', 'Every name and Steam account they used', 'player.aliases', 'player.aliases')
        report('Anticheat confidence', 'How sure the anticheat is about them', 'staff.alerts', 'anticheat.confidence')
        if can('player.identifiers') then
            open('WaveShield profile', 'What WaveShield knows about them', 'security.view', openWaveProfile)
        end
        open('Garage', 'Every vehicle they own', 'garage.lookup', function() openGarage(player.name, player.id) end)
    end)

    group(page, 'Punish', function()
        open('Warn', 'They get your reason in chat', 'player.warn', warnPlayer, 'warn')
        open('Kick', 'Off the server, free to come back', 'player.kick', kickPlayer, 'warn')
        open('Ban', 'Pick a length and a reason', 'player.ban', banPlayer, 'danger')
        if can('security.view') then
            open('WaveShield ban', 'Ban them through WaveShield', 'security.waveshield.ban', waveBan, 'danger')
        end
        open('Slay', 'Kill them', 'player.slay', slayPlayer, 'danger')
    end)

    group(page, 'Manage', function()
        if can('player.setrank') then
            local values, held = {}, 1
            for _, rank in ipairs(tsivtools.Ranks()) do
                if rank.level <= permissions.level then
                    values[#values + 1] = { label = rank.label, value = rank.name }
                    if rank.name == player.rank then held = #values end
                end
            end
            values[#values + 1] = { label = 'remove rank', value = 'none' }

            page:List('Staff rank', 'Pick one with the arrow keys, Enter sets it', values, function(value, index)
                setRank(player, value, values[index].label)
            end).selected = held
        end
        open('Add a tag', 'A note on their record, with an end date if you want', 'player.tags', tagPlayer)
        open('Add to the watchlist', 'Staff get told when they join', 'player.watchlist', watchPlayer)
        open('Link to another player', 'Pick the second player from the list', 'player.relationships', linkPlayer)
        if can('security.view') then
            open('Monitor', 'Keep an eye on them for a few minutes', 'security.monitor', monitorPlayer)
        end
        open('Give a vehicle', 'Straight into their garage', 'garage.give', giveVehicle)
        open('Remove a vehicle by plate', 'Out of their garage for good', 'garage.remove', removeVehicle, 'danger')
        open('Delete everything they spawned', 'Vehicles, props and peds', 'prop.deleteplayer', function()
            deleteSpawned(player, 'all')
        end, 'danger')
        open('Delete only the props they spawned', 'Their vehicles and peds stay', 'prop.deleteplayer', function()
            deleteSpawned(player, 'props')
        end, 'danger')
    end)

    tsivtools.Menu.Push(page)
end

local function openPlayerById(id)
    local player = findPlayer(id)
    if player then openPlayer(player) end
end

local function offlineBan(entry)
    local reason = ask(('Offline ban %s'):format(entry.name), 'Continue', { label = 'Reason', max = 150 }, 'danger')
    if not reason then return end
    if tsivtools.Confirm(('Ban %s for good?'):format(entry.name), 'An offline ban is always permanent.', 'Ban') then
        tsivtools.Action('watchlist.ban', { identifiers = entry.identifiers, name = entry.name, reason = reason })
    end
end

local function openWatched(entry)
    local page = tsivtools.Menu.Create(entry.name)
    page.header = {
        plate = entry.online,
        title = entry.name,
        badge = entry.online and 'Online' or 'Offline',
        facts = {},
    }

    if entry.note and entry.note ~= '' then page:Text(entry.note) end

    if entry.online then
        page:Button('Open their player page', 'Go to, spectate, warn, ban and the rest', function()
            openPlayerById(entry.online)
        end)
    elseif can('player.ban') then
        page:Button('Offline ban', 'Uses the identifiers below', function() offlineBan(entry) end).tone = 'danger'
    end
    page:Button('Remove from the watchlist', 'Staff no longer get told when they join', function()
        tsivtools.Action('watchlist.remove', { identifier = entry.identifier })
        if stillOpen(page) then tsivtools.Menu.Back() end
    end)

    page:Label('Identifiers')
    page:Info('Main', entry.identifier)
    page:Info('Discord', entry.identifiers.discord or 'not recorded')
    for kind, value in pairs(entry.identifiers) do
        if kind ~= 'discord' then page:Info(kind, value) end
    end

    tsivtools.Menu.Push(page)
end

local function watchlistMenu()
    local menu = tsivtools.Menu.Create('Watchlist')
    local online = true

    menu.onOpen = function()
        menu:Load('watchlist.list', { online = online }, function(_, entries)
            menu.subtitle = ('%d %s'):format(#entries, online and 'online' or 'in total')
            menu:Checkbox('Online only', 'Turn it off to see everybody on the list', function() return online end, function(state)
                online = state
                menu.onOpen()
            end)
            for _, entry in ipairs(entries) do
                menu:Button(entry.name, entry.note ~= '' and entry.note or entry.identifier, function() openWatched(entry) end):Set({
                    plate = entry.online,
                    right = entry.online and 'online' or 'offline',
                    keywords = entry.identifier,
                })
            end
            if #entries == 0 then
                menu:Text(online and 'Nobody on the watchlist is online' or 'The watchlist is empty')
            end
        end)
    end
    return menu
end

local function openBan(ban)
    local name = ban.name ~= '' and ban.name or ban.identifier
    local page = tsivtools.Menu.Create(('Ban #%s'):format(ban.id), name)
    page:Info('Player', name)
    page:Info('Reason', ban.reason)
    page:Info('Expires', ban.expiresText)
    page:Info('Banned by', ban.bannedBy)
    page:Info('Identifier', ban.identifier)
    page:Button('Unban', 'They can join again straight away', function()
        if not tsivtools.Confirm(('Unban %s?'):format(name), ('Ban #%s: %s'):format(ban.id, ban.reason), 'Unban') then return end
        tsivtools.Action('player.unban', { banId = ban.id })
        if stillOpen(page) then tsivtools.Menu.Back() end
    end).tone = 'danger'
    tsivtools.Menu.Push(page)
end

local function bansMenu()
    local menu = tsivtools.Menu.Create('Bans')
    local query = nil

    menu.onOpen = function()
        menu:Load('bans.list', { query = query }, function(_, bans)
            menu:Button('Search all bans', 'By name or identifier, leave it empty for the newest', function()
                local text = ask('Search bans', 'Search', { label = 'Name or identifier', default = query, max = 64 })
                if not text then return end
                query = text
                menu.onOpen()
            end).right = query
            for _, ban in ipairs(bans) do
                menu:Button(('#%s  %s'):format(ban.id, ban.name ~= '' and ban.name or ban.identifier), ban.reason, function()
                    openBan(ban)
                end):Set({ right = ban.expiresText, keywords = ('%s %s'):format(ban.identifier, ban.bannedBy) })
            end
            if #bans == 0 then menu:Text('No active bans found') end
        end)
    end
    return menu
end

local function buildPlayers(menu)
    if not can('player.list') then return end

    menu.searchable = 'Search by name or ID'
    local watchlist = can('player.watchlist') and watchlistMenu()
    local bans = can('player.unban') and bansMenu()

    local function tools()
        menu:Button('Enter an ID', 'Opens their page if they are online', function() enterId(openPlayer) end)
        if tsivtools.State.spectating then
            menu:Button('Stop spectating', 'Back to where you were', function()
                stopSpectating()
                menu.onOpen()
            end)
        end
        if watchlist then menu:Attach('Watchlist', 'Players staff keep an eye on, offline ones too', watchlist) end
        if bans then menu:Attach('Bans', 'Search the active bans and lift them', bans) end
    end

    menu.onOpen = function()
        menu:Load('player.list', nil, function(_, players)
            menu.subtitle = ('%d online'):format(#players)
            tools()
            menu:Label('Online players')
            listPlayers(menu, players, openPlayer)
        end)
    end

    tools()
end

local severityTones = { critical = 'danger', high = 'danger', medium = 'warn' }

local function openAlert(alert)
    local page = tsivtools.Menu.Create(alert.name)
    page.header = {
        plate = alert.target,
        title = alert.name,
        badge = alert.severity,
        facts = {
            { 'Risk', ('%d/100'):format(alert.risk) },
            { 'Type', alert.kind },
            { 'Found by', alert.sourceSystem },
        },
    }
    page:Text(alert.message)
    page:Button('Security profile', 'Risk, detections and history', function()
        tsivtools.Report('Security profile', 'security.profile', { target = alert.target })
    end)
    if can('player.spectate') then
        page:Button('Spectate', 'Closes the menu, Backspace brings you back', function()
            spectatePlayer({ id = alert.target })
        end)
    end
    if can('player.list') then
        page:Button('Open their player page', 'Go to, warn, ban and the rest', function() openPlayerById(alert.target) end)
    end
    tsivtools.Menu.Push(page)
end

local function choicesFrom(values)
    local choices = {}
    for index, value in ipairs(values) do
        choices[index] = { label = value:sub(1, 1):upper() .. value:sub(2), value = value }
    end
    return choices
end

local severities = choicesFrom({ 'all', 'critical', 'high', 'medium', 'low' })
local kinds = choicesFrom({ 'all', 'aim', 'injection', 'event abuse', 'entity abuse', 'explosion abuse', 'vehicle abuse' })

local function openDetections()
    local answer = tsivtools.Form({
        title = 'Detections',
        submit = 'Show',
        fields = {
            { id = 'severity', label = 'Severity', type = 'choice', choices = severities },
            { id = 'kind', label = 'Type', type = 'choice', choices = kinds },
        },
    })
    if not answer then return end
    tsivtools.Report(('Detections (severity %s, type %s)'):format(answer.severity, answer.kind),
        'security.detections', { severity = answer.severity, kind = answer.kind })
end

local function waveUnban()
    local banId = ask('WaveShield unban', 'Continue', { label = 'WaveShield ban ID', max = 128, required = true })
    if not banId then return end
    if tsivtools.Confirm(('Remove WaveShield ban %s?'):format(banId), 'They can join again straight away.', 'Unban') then
        tsivtools.Action('security.waveshield.unban', { banId = banId })
    end
end

local function buildSecurity(menu)
    local function report(label, description, name)
        menu:Button(label, description, function() tsivtools.Report(label, name) end)
    end

    if can('security.view') then
        group(menu, 'Right now', function()
            local alerts = menu:Submenu('Live alerts', 'Online players with recent detections')
            alerts.empty = 'No active alerts'
            alerts.onOpen = function()
                alerts:Load('security.alerts', nil, function(_, list)
                    for _, alert in ipairs(list) do
                        alerts:Button(alert.name, ('%s: %s'):format(alert.kind, alert.message), function() openAlert(alert) end):Set({
                            plate = alert.target,
                            right = ('risk %d'):format(alert.risk),
                            badge = alert.severity,
                            badgeTone = severityTones[alert.severity],
                        })
                    end
                end)
            end

            report('Overview', 'Active threats, incidents and monitors', 'security.status')
            menu:Button('Detections', 'Everything flagged recently, by severity and type', openDetections)
            report('Statistics', 'Detections counted by type', 'security.statistics')
        end)

        group(menu, 'WaveShield', function()
            local online = menu:Submenu('Online players', 'Pick one for their WaveShield profile')
            online.empty = 'WaveShield reports nobody online'
            online.onOpen = function()
                online:Load('security.waveshield.players', nil, function(_, result)
                    if result.error then
                        online:Text('Unavailable: ' .. result.error)
                        return
                    end
                    online.subtitle = ('%d reported by WaveShield'):format(#result.players)
                    for _, player in ipairs(result.players) do
                        online:Button(player.name, player.license, function()
                            tsivtools.Report('WaveShield profile', 'security.waveshield.profile', { identifier = player.license })
                        end)
                    end
                end)
            end

            report('Detection feed', 'The latest WaveShield logs', 'security.waveshield.logs')
            if can('security.waveshield.ban') then
                report('Active bans', 'Every WaveShield ban with its ID', 'security.waveshield.bans')
                if not can('player.list') then
                    menu:Button('Ban a player', 'By player ID', function() choosePlayer('Player ID', waveBan) end).tone = 'danger'
                end
            end
            if can('security.waveshield.unban') then
                menu:Button('Unban by ID', 'Needs the WaveShield ban ID', waveUnban).tone = 'danger'
            end
            report('Status', 'Connection, version and last heartbeat', 'security.waveshield')
            report('Check the API key', 'If this fails and you are not the owner, tell a dev', 'security.waveshield.verify')
        end)
    end

    group(menu, 'Health', function()
        if can('security.view') then
            report('Security health', 'WaveShield, the anticheat and the server', 'security.health')
        end
        if can('staff.alerts') then
            report('Anticheat status', 'Every module and its limits', 'anticheat.status')
        end
    end)
end

local function buildVehicles(menu)
    group(menu, 'Nearest vehicle', function()
        if can('vehicle.repair') then
            menu:Button('Repair', 'Good as new', function() tsivtools.Action('vehicle.repair', {}) end)
        end
        if can('vehicle.refuel') then
            menu:Button('Refuel', 'Fills the tank', function() tsivtools.Action('vehicle.refuel', {}) end)
        end
        if can('vehicle.flip') then
            menu:Button('Flip', 'Back on its wheels', function() tsivtools.Action('vehicle.flip', {}) end)
        end
        if can('vehicle.delete') then
            menu:Button('Delete', 'The one you aim at, or the nearest', function() tsivtools.Action('vehicle.delete', {}) end)
        end
    end)

    group(menu, 'Spawn', function()
        if not can('vehicle.spawn') then return end
        if #Config.vehiclelist > 0 then
            local list = menu:Submenu('From the list', 'The vehicles set in the config')
            for _, entry in ipairs(Config.vehiclelist) do
                list:Button(entry.label, entry.model, function()
                    tsivtools.Action('vehicle.spawn', { model = entry.model })
                end)
            end
        end

        menu:Button('By model name', 'Any model the server has', function()
            local model = ask('Spawn a vehicle', 'Spawn', { label = 'Model name', max = 32, required = true })
            if model then tsivtools.Action('vehicle.spawn', { model = model }) end
        end)
    end)

    group(menu, 'Clean up', function()
        if can('vehicle.dvarea') then
            radiusList(menu, 'Delete empty vehicles around you', 'Pick a radius with the arrow keys', function(radius)
                tsivtools.Action('cleanup.area', { kind = 'vehicles', radius = radius })
            end)
            radiusList(menu, 'Delete all vehicles around you', 'Even with people inside', function(radius)
                tsivtools.Action('cleanup.area', { kind = 'vehicles', radius = radius, includeOccupied = true })
            end).tone = 'warn'
        end

        if can('vehicle.dvall') then
            menu:Button('Delete every empty vehicle on the map', 'All staff get told', function()
                if tsivtools.Confirm('Delete every empty vehicle on the map?', 'Parked player vehicles go too. All staff get told.', 'Delete all') then
                    tsivtools.Action('cleanup.area', { kind = 'vehicles', all = true })
                end
            end).tone = 'danger'
        end
    end)
end

local trafficLabels = {
    { key = 'vehicles', label = 'Disable traffic vehicles' },
    { key = 'peds',     label = 'Disable walking peds' },
    { key = 'cops',     label = 'Disable random cops' },
    { key = 'boats',    label = 'Disable random boats' },
    { key = 'trains',   label = 'Disable trains' },
}

local function buildProps(menu)
    group(menu, 'Around you', function()
        if can('prop.deletenearest') then
            menu:Button('Delete a prop', 'The one you aim at, or the nearest', function()
                local entity = tsivtools.RaycastEntity(30.0)
                if not entity or GetEntityType(entity) ~= 3 then
                    entity = tsivtools.ClosestObject(10.0)
                end
                tsivtools.DeleteEntityViaServer(entity, 'props')
            end)
        end

        if can('prop.deletearea') then
            radiusList(menu, 'Delete props around you', 'Pick a radius with the arrow keys', function(radius)
                tsivtools.Action('cleanup.area', { kind = 'props', radius = radius })
            end)
            radiusList(menu, 'Delete peds around you', 'Players are never touched', function(radius)
                tsivtools.Action('cleanup.area', { kind = 'peds', radius = radius })
            end)
        end

        if can('prop.spawn') then
            menu:Button('Spawn a prop', 'Any model name, right in front of you', function()
                local model = ask('Spawn a prop', 'Spawn', { label = 'Model name', max = 48, required = true })
                if model then tsivtools.Action('prop.spawn', { model = model }) end
            end)
        end
    end)

    group(menu, 'Clean up', function()
        if can('prop.deleteplayer') then
            menu:Button('Delete everything a player spawned', 'Vehicles, props and peds', function()
                choosePlayer('Who spawned it?', function(player) deleteSpawned(player, 'all') end)
            end).tone = 'danger'
            menu:Button('Delete only the props a player spawned', 'Their vehicles and peds stay', function()
                choosePlayer('Who spawned them?', function(player) deleteSpawned(player, 'props') end)
            end).tone = 'danger'
        end

        if can('prop.deleteall') then
            menu:Button('Delete every prop on the map', 'All staff get told', function()
                if tsivtools.Confirm('Delete every prop on the map?', 'Props placed by scripts go too. All staff get told.', 'Delete all') then
                    tsivtools.Action('cleanup.area', { kind = 'props', all = true })
                end
            end).tone = 'danger'
        end
    end)

    group(menu, 'Traffic on the whole server', function()
        if can('world.traffic') then
            for _, entry in ipairs(trafficLabels) do
                menu:Checkbox(entry.label, 'Applies to everyone', function() return tsivtools.Traffic[entry.key] end, function(state)
                    tsivtools.Action('world.traffic', { key = entry.key, state = state })
                end)
            end
        end

        if can('world.cleartraffic') then
            menu:Button('Clear traffic now', 'Only cars and peds the game spawned itself', function()
                tsivtools.Action('world.cleartraffic', {})
            end)
        end
    end)

    group(menu, 'Logging', function()
        if can('prop.toggleproplog') then
            menu:Checkbox('Log every prop spawn', 'Each prop spawned on the server shows in the console', function()
                return permissions.propLogging
            end, function(state)
                tsivtools.Action('prop.toggleproplog', { state = state })
            end)
        end
    end)
end

local function buildGarage(menu)
    group(menu, 'Online players', function()
        if can('garage.lookup') then
            menu:Button('Open a garage', 'Every vehicle a player owns', function()
                choosePlayer('Whose garage?', function(player) openGarage(player.name, player.id) end)
            end)
        end
        if can('garage.give') then
            menu:Button('Give a vehicle', 'Straight into their garage', function()
                choosePlayer('Who gets the vehicle?', giveVehicle)
            end)
        end
        if can('garage.remove') then
            menu:Button('Remove a vehicle by plate', 'Out of their garage for good', function()
                choosePlayer('Whose vehicle?', removeVehicle)
            end).tone = 'danger'
        end
    end)

    group(menu, 'Offline players', function()
        if can('garage.lookup') then
            menu:Button('Open a garage by identifier', 'Like license:... or steam:...', function()
                local identifier = ask('Open a garage', 'Open', {
                    label = 'Identifier', max = 80, required = true, placeholder = 'license:...',
                })
                if identifier then openGarage(identifier, identifier) end
            end)
        end
        if can('garage.remove') then
            menu:Button('Remove by identifier and plate', 'Out of their garage for good', function()
                local answer = tsivtools.Form({
                    title = 'Remove a vehicle',
                    submit = 'Remove',
                    tone = 'danger',
                    fields = {
                        { id = 'identifier', label = 'Identifier', type = 'text', max = 80, required = true, placeholder = 'license:...' },
                        { id = 'plate', label = 'Plate', type = 'text', max = 8, required = true },
                    },
                })
                if answer then
                    tsivtools.Action('garage.remove', { target = answer.identifier, plate = answer.plate })
                end
            end).tone = 'danger'
        end
    end)
end

local function buildStaff(menu)
    group(menu, 'Team', function()
        if can('staff.online') then
            local online = menu:Submenu('Online staff', 'Who is on right now')
            online.empty = 'No staff online'
            online.onOpen = function()
                online:Load('staff.online', nil, function(_, result)
                    if #result.staff > 0 then online:Text(result.lines[#result.lines]) end
                    for _, member in ipairs(result.staff) do
                        local row
                        if can('player.list') then
                            row = online:Button(member.name, member.identifier, function() openPlayerById(member.source) end)
                        else
                            row = online:Info(member.name, member.identifier)
                        end
                        row:Set({ plate = member.source, badge = member.rankLabel })
                    end
                end)
            end
        end

        if can('staff.chat') then
            menu:Button('Staff chat', 'Only staff can see it', function()
                local message = ask('Staff chat', 'Send', { label = 'Message', max = 180, required = true })
                if message then tsivtools.Action('staff.chat', { message = message }) end
            end)
        end

        if can('staff.announce') then
            menu:Button('Announce to the server', 'Everybody gets it in chat', function()
                local message = ask('Announce to the server', 'Announce', { label = 'Message', max = 180, required = true })
                if message then tsivtools.Action('staff.announce', { message = message }) end
            end)
        end
    end)

    group(menu, 'Logs', function()
        if not can('staff.logs') then return end

        local values = {}
        for _, category in ipairs({ 'all', 'staff', 'anticheat', 'props', 'connect', 'ban', 'garage' }) do
            values[#values + 1] = { label = category, value = category }
        end
        menu:List('Recent logs', 'Pick a type with the arrow keys, Enter opens it', values, function(value)
            tsivtools.Report(('Recent logs (%s)'):format(value), 'logs.recent', { category = value, limit = 40 })
        end)

        menu:Button('Search the logs', 'By identifier or name, offline players too', function()
            local query = ask('Search the logs', 'Search', { label = 'Identifier or name', max = 64, required = true })
            if query then
                tsivtools.Report(('Logs of %s'):format(query), 'logs.lookup', { query = query, limit = 40 })
            end
        end)

        if not can('player.list') and can('player.identifiers') then
            menu:Button('Logs of a player', 'By player ID', function() choosePlayer('Player ID', openPlayerLogs) end)
        end
    end)

    group(menu, 'Server', function()
        if can('staff.serverinfo') then
            menu:Button('Server info', 'Players, entities, resources and uptime', function()
                tsivtools.Report('Server info', 'staff.serverinfo')
            end)
        end
    end)
end

local builders = {
    self     = buildSelf,
    players  = buildPlayers,
    security = buildSecurity,
    vehicle  = buildVehicles,
    props    = buildProps,
    garage   = buildGarage,
    staff    = buildStaff,
}

local descriptions = {
    self     = 'Your own powers, health and teleports',
    players  = 'Everyone online, the watchlist and bans',
    security = 'Alerts, detections and WaveShield',
    vehicle  = 'Repair, spawn and clean up',
    props    = 'Props, peds, traffic and clean up',
    garage   = 'Look up, give and remove owned vehicles',
    staff    = 'Your team, the logs and the server',
}

local function buildRoot()
    local name = GetPlayerName(PlayerId())
    root = tsivtools.Menu.Create(Config.menutitle, ('%s  /  %s'):format(name, permissions.rankLabel))
    root.staff = { name = name, rank = permissions.rankLabel }

    for _, entry in ipairs(Config.menusections) do
        local builder = builders[entry.id]
        if builder then
            section(root, entry.label, descriptions[entry.id], builder, entry.id)
        end
    end

    if #root.items == 0 then
        root:Label('You are not allowed to use this menu')
    end
end

local function sameAccess(a, b)
    if not a or not b or a.rank ~= b.rank then return false end
    for key in pairs(a.granted) do
        if not b.granted[key] then return false end
    end
    for key in pairs(b.granted) do
        if not a.granted[key] then return false end
    end
    return true
end

local function dropLostPowers()
    local state = tsivtools.State
    local ped = PlayerPedId()

    if state.spectating and not can('player.spectate') then tsivtools.StopSpectating() end
    if state.noclip and not can('self.noclip') then state.noclip = false end

    if state.god and not can('self.godmode') then
        state.god = false
        SetEntityInvincible(ped, false)
        SetPlayerInvincible(PlayerId(), false)
    end

    if state.invisible and not can('self.invisible') then
        state.invisible = false
        SetEntityVisible(ped, state.spectating == nil, false)
    end
end

RegisterNetEvent(tsivtools.Events.permissions, function(payload)
    local previous = permissions
    permissions = payload
    tsivtools.State.staff = payload ~= nil

    if payload and payload.traffic then
        tsivtools.ApplyTraffic(payload.traffic)
    end

    dropLostPowers()

    if not can('menu.open') then
        root = nil
        tsivtools.Menu.Close()
        return
    end

    if tsivtools.Menu.IsOpen() then
        if sameAccess(previous, permissions) then
            tsivtools.Menu.Refresh()
            return
        end
        buildRoot()
        tsivtools.Menu.Open(root)
        return
    end

    buildRoot()
end)

local function askForPermissions()
    TriggerServerEvent(tsivtools.Events.ready)
end

AddEventHandler('playerSpawned', askForPermissions)

CreateThread(function()
    Wait(2000)
    askForPermissions()
end)

local function toggleMenu()
    if tsivtools.Menu.IsOpen() then
        tsivtools.Menu.Close()
        return
    end

    if not permissions then
        askForPermissions()
        Wait(400)
    end

    if not can('menu.open') then return end

    if not root then buildRoot() end
    tsivtools.Menu.Open(root)
end

RegisterCommand(Config.menucommand, function()
    CreateThread(toggleMenu)
end, false)

RegisterKeyMapping(Config.menucommand, 'Staff Menu', 'keyboard', Config.menukey)

local function restorePed()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle ~= 0 then
        FreezeEntityPosition(vehicle, false)
        SetEntityCollision(vehicle, true, true)
    end
    FreezeEntityPosition(ped, false)
    SetEntityCollision(ped, true, true)
    SetEntityInvincible(ped, false)
    SetPlayerInvincible(PlayerId(), false)
    SetEntityVisible(ped, true, false)
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= tsivtools.resource then return end
    local state = tsivtools.State
    if tsivtools.Menu.IsOpen() then tsivtools.Menu.Close() end
    if state.spectating then tsivtools.StopSpectating() end

    local changed = state.noclip or state.god or state.invisible
    if state.noclip then tsivtools.ToggleNoclip(false) end
    if changed then restorePed() end
end)
