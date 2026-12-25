tsivtools.Menu = {}

local Menu = tsivtools.Menu

local current = nil
local stack = {}
local dialog = nil
local goingBack = false

local lastPage = 0
local lastRow = 0
local lastToken = 0

local function sound(name)
    if Config.menusounds then
        PlaySoundFrontend(-1, name, 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    end
end

local Item = {}
Item.__index = Item

function Item:Set(fields)
    for key, value in pairs(fields) do self[key] = value end
    return self
end

function Item:SetLabel(label)
    self.label = label
    return self
end

function Item:SetDescription(description)
    self.description = description
    return self
end

local MenuObject = {}
MenuObject.__index = MenuObject

function Menu.Create(title, subtitle)
    lastPage = lastPage + 1
    return setmetatable({
        page = lastPage,
        title = title or Config.menutitle or 'Staff menu',
        subtitle = subtitle or '',
        items = {},
    }, MenuObject)
end

local function add(menu, kind, label, description, enabled)
    lastRow = lastRow + 1
    local item = setmetatable({
        id = lastRow,
        kind = kind,
        label = label,
        description = description or '',
        enabled = enabled,
    }, Item)
    menu.items[#menu.items + 1] = item
    return item
end

function MenuObject:Button(label, description, onSelect)
    local item = add(self, 'button', label, description, true)
    item.onSelect = onSelect
    return item
end

function MenuObject:Checkbox(label, description, checked, onToggle)
    local item = add(self, 'checkbox', label, description, true)
    item.checked = checked
    item.onToggle = onToggle
    return item
end

function MenuObject:List(label, description, values, onSelect, onChange)
    local item = add(self, 'list', label, description, true)
    item.values = values
    item.selected = 1
    item.onSelect = onSelect
    item.onChange = onChange
    return item
end

function MenuObject:Attach(label, description, submenu)
    local item = add(self, 'submenu', label, description, true)
    item.submenu = submenu
    return item
end

function MenuObject:Submenu(label, description, subtitle)
    local sub = Menu.Create(label, subtitle or self.subtitle)
    return sub, self:Attach(label, description, sub)
end

function MenuObject:Label(text)
    return add(self, 'label', text, '', false)
end

function MenuObject:Info(label, value)
    local item = add(self, 'info', label, '', false)
    item.right = value
    return item
end

function MenuObject:Text(text)
    return add(self, 'text', text, '', false)
end

local function rowById(menu, id)
    for index, item in ipairs(menu.items) do
        if item.id == id then return item, index end
    end
end

function MenuObject:SelectedItem()
    return (rowById(self, self.cursor))
end

function MenuObject:Clear()
    local item, index = rowById(self, self.cursor)
    if item then
        self.lost = { kind = item.kind, label = item.label, plate = item.plate, index = index }
    end
    self.items = {}
    self.lines = nil
end

local function findCursor(menu)
    if rowById(menu, menu.cursor) then return menu.cursor end

    local lost = menu.lost
    if not lost then return 0 end

    local nearest = nil
    for index, item in ipairs(menu.items) do
        if item.enabled then
            if item.kind == lost.kind and item.label == lost.label and item.plate == lost.plate then
                nearest = item
                break
            end
            if index <= lost.index or not nearest then nearest = item end
        end
    end
    if not nearest then return 0 end

    menu.cursor = nearest.id
    return nearest.id
end

local function valueLabel(value)
    if type(value) == 'table' then value = value.label or value.value end
    return tostring(value)
end

local function valueOf(value)
    if type(value) == 'table' then return value.value end
    return value
end

local function text(value)
    return value ~= nil and tostring(value) or nil
end

local function isChecked(item)
    local checked = item.checked
    if type(checked) == 'function' then checked = checked() end
    return checked and true or false
end

local function describe(item)
    local row = {
        id = item.id,
        kind = item.kind,
        label = tostring(item.label),
        description = tostring(item.description),
        enabled = item.enabled and true or false,
        right = text(item.right),
        plate = text(item.plate),
        tone = item.tone,
        badge = text(item.badge),
        badgeTone = item.badgeTone,
        keywords = text(item.keywords),
    }

    if item.kind == 'checkbox' then
        row.checked = isChecked(item)
    elseif item.kind == 'list' then
        row.values = {}
        for index, value in ipairs(item.values) do row.values[index] = valueLabel(value) end
        row.listIndex = item.selected
    end

    return row
end

local function sections()
    local out = {}
    for _, item in ipairs(stack[1].items) do
        if item.kind == 'submenu' then
            out[#out + 1] = {
                id = item.id,
                label = tostring(item.label),
                icon = item.icon,
                active = stack[2] == item.submenu,
            }
        end
    end
    return out
end

local function render()
    if not current then return end

    local items = {}
    for index, item in ipairs(current.items) do items[index] = describe(item) end

    local path = {}
    for index = 2, #stack do path[#path + 1] = tostring(stack[index].title) end

    SendNUIMessage({
        action = 'menu:render',
        page = current.page,
        depth = #stack,
        title = tostring(current.title),
        subtitle = tostring(current.subtitle),
        path = path,
        sections = sections(),
        header = current.header,
        searchable = current.searchable,
        loading = current.loading and true or false,
        empty = current.empty or 'Nothing here',
        canRefresh = current.onOpen ~= nil,
        lines = current.lines,
        items = items,
        selected = findCursor(current),
        keepSearch = goingBack,
        maxRows = Config.menumaxvisible,
    })
    goingBack = false
end

local function show(menu)
    current = menu
    if not menu.onOpen then
        render()
        return
    end

    local waiting = false
    Citizen.CreateThreadNow(function()
        menu.onOpen(menu)
        if waiting and current == menu then render() end
    end)
    waiting = true
    if current == menu then render() end
end

local function dropDialog()
    if not dialog then return end
    SendNUIMessage({ action = 'dialog:close', token = dialog.token })
    dialog.values = nil
    dialog.done = true
end

local blockedAfterClose = { 177, 194, 199, 200, 202, 322 }

local function holdControls()
    CreateThread(function()
        while current do
            DisableAllControlActions(0)
            Wait(0)
        end

        local release = GetGameTimer() + 250
        while not current and (GetGameTimer() < release
            or IsDisabledControlPressed(0, 194) or IsDisabledControlPressed(0, 200)) do
            for _, control in ipairs(blockedAfterClose) do DisableControlAction(0, control, true) end
            Wait(0)
        end
    end)
end

function Menu.Open(menu)
    dropDialog()
    local wasOpen = current ~= nil
    stack = { menu }
    menu.cursor, menu.lost = nil, nil
    goingBack = false

    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'menu:open',
        accent = { r = Config.menucolour[1], g = Config.menucolour[2], b = Config.menucolour[3] },
        position = Config.menuposition,
        key = #Config.menukey > 1 and Config.menukey:lower() or '',
        brand = Config.menuwatermark,
        staff = menu.staff,
    })
    show(menu)
    if not wasOpen then holdControls() end
end

function Menu.Close()
    dropDialog()
    if not current then return end
    local closing = current
    current = nil
    stack = {}
    SendNUIMessage({ action = 'menu:close' })
    SetNuiFocus(false, false)
    if closing.onClose then closing.onClose(closing) end
end

function Menu.IsOpen()
    return current ~= nil
end

function Menu.Current()
    return current
end

function Menu.Refresh()
    render()
end

function Menu.Push(menu)
    if not current then
        Menu.Open(menu)
        return
    end
    menu.cursor, menu.lost = nil, nil
    goingBack = false
    stack[#stack + 1] = menu
    show(menu)
end

function Menu.Back()
    if #stack <= 1 then
        Menu.Close()
        return
    end
    stack[#stack] = nil
    goingBack = true
    show(stack[#stack])
end

function MenuObject:Load(name, payload, build)
    local ticket = {}
    self.ticket = ticket
    self.loading = true

    CreateThread(function()
        local result = tsivtools.Request(name, payload, 20000)
        if self.ticket ~= ticket then return end

        self:Clear()
        if result == nil then
            self:Text('No answer from the server. Try again !')
        else
            build(self, result)
        end
        if self.ticket ~= ticket then return end

        self.loading = false
        if current == self then render() end
    end)
end

function tsivtools.Report(title, name, payload)
    local page = Menu.Create(title)
    page.onOpen = function()
        page:Load(name, payload, function(_, block)
            page.lines = block.lines
        end)
    end
    Menu.Push(page)
end

local function run(item)
    if item.kind == 'checkbox' then
        local checked = not isChecked(item)
        if type(item.checked) ~= 'function' then item.checked = checked end
        if item.onToggle then item.onToggle(checked, item) end
    elseif item.kind == 'list' then
        if item.onSelect then
            item.onSelect(valueOf(item.values[item.selected]), item.selected, item)
        end
    elseif item.onSelect then
        item.onSelect(item)
    end
end

local function activate(item)
    if item.busy or not item.enabled then return end
    sound('SELECT')

    if item.kind == 'submenu' then
        Menu.Push(item.submenu)
        return
    end

    local menu = current
    item.busy = true
    local ok, err = pcall(run, item)
    item.busy = false

    if not ok then
        tsivtools.Print(('"%s" failed: %s'):format(item.label, err))
        tsivtools.Notify('Something went wrong, check F8 !', 'error')
    end
    if current == menu then render() end
end

local function onPage(name, handler)
    RegisterNUICallback(name, function(data, cb)
        cb('ok')
        CreateThread(function() handler(data) end)
    end)
end

local function onRow(name, handler)
    onPage(name, function(data)
        if not current or dialog or data.page ~= current.page then return end
        local item = rowById(current, data.id)
        if item then handler(item, data) end
    end)
end

onRow('menuSelect', function(item)
    if current.cursor == item.id then return end
    current.cursor = item.id
    sound('NAV_UP_DOWN')
end)

onRow('menuActivate', function(item)
    current.cursor = item.id
    activate(item)
end)

onRow('menuList', function(item, data)
    if item.kind ~= 'list' or not item.values[data.index] then return end
    local menu = current
    menu.cursor = item.id
    item.selected = data.index
    sound('NAV_LEFT_RIGHT')
    if item.onChange then
        item.onChange(valueOf(item.values[item.selected]), item.selected, item)
    end
    if current == menu then
        SendNUIMessage({ action = 'menu:patch', page = menu.page, item = describe(item) })
    end
end)

onPage('menuSection', function(data)
    if not current or dialog then return end
    local item = rowById(stack[1], data.id)
    if not item or item.kind ~= 'submenu' then return end
    sound('NAV_LEFT_RIGHT')
    stack = { stack[1] }
    Menu.Push(item.submenu)
end)

onPage('menuBack', function()
    if not current or dialog then return end
    sound('BACK')
    Menu.Back()
end)

onPage('menuClose', function()
    if not current then return end
    sound('QUIT')
    Menu.Close()
end)

onPage('menuRefresh', function(data)
    if not current or dialog or data.page ~= current.page then return end
    show(current)
end)

local function readField(field, value)
    if field.type == 'number' then return tonumber(value) end
    if field.type == 'choice' then
        local choice = field.choices[value]
        return choice and choice.value
    end
    return tostring(value or '')
end

local function describeField(field)
    local out = {
        id = field.id,
        label = field.label or '',
        type = field.type or 'text',
        default = field.default,
        max = field.max,
        min = field.min,
        maxValue = field.maxValue,
        whole = field.whole,
        required = field.required,
        placeholder = field.placeholder,
        hint = field.hint,
        presets = field.presets,
    }
    if field.type == 'choice' then
        out.choices = {}
        out.default = 1
        for index, choice in ipairs(field.choices) do
            out.choices[index] = { label = choice.label }
            if choice.value == field.default then out.default = index end
        end
    end
    return out
end

function tsivtools.Form(form)
    if dialog then return nil end

    local fields = {}
    for index, field in ipairs(form.fields) do fields[index] = describeField(field) end

    lastToken = lastToken + 1
    local waiting = { token = lastToken }
    dialog = waiting

    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'dialog:open',
        token = waiting.token,
        title = form.title,
        text = form.text,
        submit = form.submit or 'OK',
        tone = form.tone,
        fields = fields,
    })

    while not waiting.done do Wait(0) end

    dialog = nil
    if not current then SetNuiFocus(false, false) end
    if not waiting.values then return nil end

    local out = {}
    for _, field in ipairs(form.fields) do
        out[field.id] = readField(field, waiting.values[field.id])
    end
    return out
end

function tsivtools.Confirm(title, message, button)
    return tsivtools.Form({
        title = title,
        text = message,
        submit = button,
        tone = 'danger',
        fields = {},
    }) ~= nil
end

function tsivtools.Input(title, default, maxLength)
    local answer = tsivtools.Form({
        title = title or 'Enter a value',
        fields = { { id = 'value', default = default, max = maxLength or 64 } },
    })
    return answer and answer.value
end

function tsivtools.InputNumber(title, default, maxLength)
    local answer = tsivtools.Form({
        title = title or 'Enter a number',
        fields = { { id = 'value', type = 'number', default = default, max = maxLength or 10 } },
    })
    return answer and answer.value
end

local function onDialog(name, handler)
    RegisterNUICallback(name, function(data, cb)
        cb('ok')
        if dialog and not dialog.done and dialog.token == data.token then handler(data) end
    end)
end

onDialog('dialogSubmit', function(data)
    dialog.values = data.values
    dialog.done = true
end)

onDialog('dialogCancel', function()
    dialog.done = true
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= tsivtools.resource then return end
    SetNuiFocus(false, false)
end)
