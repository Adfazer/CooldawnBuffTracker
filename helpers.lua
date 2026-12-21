local api = require("api")
local defaultSettings = require('CooldawnBuffTracker/default_settings')
local CbtWindow = require('CooldawnBuffTracker/util/cbt_window')
local CbtLog = require('CooldawnBuffTracker/util/cbt_log')
local locale = require('CooldawnBuffTracker/locale')
local helpers = {}
local settingsOpened = false

-- Реестр живых канвасов: { playerpet = {widget1, widget2, ...}, ... }.
-- Заполняется из main.lua (helpers.setCanvasRegistry), чтобы helpers мог
-- сохранять позицию КАЖДОГО канваса, не зная деталей UI.
local CANVAS_REGISTRY = nil
local refreshCallback = nil

function helpers.setCanvasRegistry(registry)
    CANVAS_REGISTRY = registry
end

function helpers.getCanvasRegistry()
    return CANVAS_REGISTRY
end

-- Колбэк полного обновления панелей после изменения настроек.
function helpers.setRefreshCallback(fn)
    refreshCallback = fn
end

-- Глубокая копия таблицы (используется и для defaults, и для пресетов).
local function deepCopy(original)
    if type(original) ~= "table" then
        return original
    end
    local copy = {}
    for key, value in pairs(original) do
        copy[key] = deepCopy(value)
    end
    return copy
end

-- Функция-помощник для форматирования ID баффа (без экспоненты)
function helpers.formatBuffId(buffId)
    if type(buffId) == "number" then
        return string.format("%.0f", buffId)
    else
        return tostring(buffId)
    end
end

-- Тип кастомной записи: "buff" (бафф/дебафф), "skill" (навык по боевому логу)
-- или "mana" (навык маунта с маной). Для записей без kind — эвристика.
function helpers.entryKind(cb)
    if defaultSettings and defaultSettings.entryKind then
        return defaultSettings.entryKind(cb)
    end
    if type(cb) ~= "table" then return "buff" end
    return cb.kind or "buff"
end

-- Main functions for working with settings
function helpers.getSettings(cnv, playerCnv, targetCnv)
    local settings = api.GetSettings("CooldawnBuffTracker")

    -- Миграция новых полей (canvases, presets и т.д.) без перезаписи данных
    if defaultSettings and defaultSettings.migrate then
        settings = defaultSettings.migrate(settings)
    end

    -- 1.30.0: язык интерфейса живёт в настройках; держим locale в согласии с ним.
    locale.applySettings(settings)

    -- Check and set default settings (глубокая копия: canvases/defaults не должны
    -- разделять таблицы с модулем defaults)
    for _, unitType in ipairs(defaultSettings.unitTypes or {"playerpet", "player", "target"}) do
        if type(settings[unitType]) ~= "table" then
            settings[unitType] = deepCopy(defaultSettings[unitType])
        end
    end

    return settings
end

local UNIT_TYPES = {"playerpet", "player", "target"}

-- Раньше здесь читалось смещение каждого живого канваса и писалось в
-- canvases[i].posX/posY. Это убрано: см. комментарий внутри функции.
function helpers.saveCanvasPositions(settings)
    -- Намеренно пустая. Смещение виджета НЕЛЬЗЯ читать вне перетаскивания:
    -- GetOffset/GetEffectiveOffset отдают то pre-, то post-layout значения, и вне
    -- drag-стопа это post-layout, то есть device-пиксели. При UI scale ~= 1 они
    -- отличаются от того, что мы сами записали в AddAnchor, сравнение с
    -- appliedPosX даёт «виджет сдвинут», и следующая пересборка раскладки
    -- уводит панель вверх-влево на pos * (1 - 1/scale). При scale 1.0 pre- и
    -- post-layout совпадают, поэтому баг виден только не на 100%.
    -- Позицию пишет только OnDragStop — сразу после StopMovingOrSizing(),
    -- где значение ещё в пространстве якоря.
    return
end

function helpers.updateSettings(newSettings)
    local settings = newSettings or api.GetSettings("CooldawnBuffTracker")
    if not settings then return api.GetSettings("CooldawnBuffTracker") end

    helpers.saveCanvasPositions(settings)

    -- Ensure changes are saved in settings
    api.SaveSettings()

    -- Явное обновление панелей: пересоздаёт канвасы под текущее число канвасов
    -- и перерисовывает иконки (раньше здесь был мёртвый canvas.OnSettingsSaved).
    if refreshCallback then
        pcall(refreshCallback)
    end

    return api.GetSettings("CooldawnBuffTracker")
end

function helpers.resetSettingsToDefault()
    local settings = api.GetSettings("CooldawnBuffTracker")

    -- Глубокая копия дефолтов: у каждого юнита свой canvases/canvasOf
    for _, unitType in ipairs(UNIT_TYPES) do
        settings[unitType] = deepCopy(defaultSettings[unitType])
    end

    -- Save settings
    api.SaveSettings()

    if refreshCallback then
        pcall(refreshCallback)
    end

    return settings
end

-- Functions for working with UI
-- 1.30.0: тексты виджетов переводятся здесь, поэтому существующие вызовы
-- (createLabel/createButton) локализуются без правки каждой строки. Неизвестная
-- строка (имя баффа, id, имя пресета) возвращается как есть.
function helpers.createLabel(id, parent, text, offsetX, offsetY, fontSize)
    local label = api.Interface:CreateWidget('label', id, parent)
    label:AddAnchor("TOPLEFT", offsetX, offsetY)
    label:SetExtent(255, 20)
    label:SetText(locale.L(text))
    
    -- Set color if available
    if FONT_COLOR and FONT_COLOR.TITLE then
        -- Золото читается и на тёмной подложке, и на светлой теме клиента
        label.style:SetColor(FONT_COLOR.TITLE[1], FONT_COLOR.TITLE[2], FONT_COLOR.TITLE[3], 1)
    else
        label.style:SetColor(0.87, 0.69, 0, 1) -- Gold color by default
    end
    
    label.style:SetAlign(ALIGN.LEFT)
    label.style:SetFontSize(fontSize or 18)
    -- Clickable(false) отключает hit-testing: сама подпись OnEnter не получит.
    -- Помечаем её, чтобы CbtWindow.Tooltip поставил прозрачный hover-прокси
    -- над подписью (кликов у подписей нет, click-through не страдает).
    if label.Clickable then label:Clickable(false) end
    if CbtWindow.MarkNoHover then CbtWindow.MarkNoHover(label) end

    return label
end

function helpers.createEdit(id, parent, text, offsetX, offsetY, tip)
    local field = W_CTRL.CreateEdit(id, parent)
    field:SetExtent(100, 20)
    field:AddAnchor("TOPLEFT", offsetX, offsetY)
    field:SetText(tostring(text))
    field.style:SetAlign(ALIGN.LEFT)
    field:SetInitVal(tonumber(text) or 0)
    CbtWindow.StyleEdit(field)
    if tip then CbtWindow.Tooltip(field, tip) end

    return field
end

function helpers.createButton(id, parent, text, x, y, tip)
    local button
    if parent and parent.CreateChildWidget then
        button = parent:CreateChildWidget("button", id, 0, true)
    end
    if not button then
        button = api.Interface:CreateWidget('button', id, parent)
    end
    button:AddAnchor("TOPLEFT", x, y)
    button:SetExtent(95, 26)
    button:SetText("") -- нативную надпись гасим, рисуем свою (тёмная тема)

    -- Плоская тёмная кнопка в стиле BetterBars: рамка + заливка + светлый текст
    local border = button:CreateColorDrawable(0.00, 0.00, 0.00, 0.90, "background")
    border:AddAnchor("TOPLEFT", button, 0, 0)
    border:AddAnchor("BOTTOMRIGHT", button, 0, 0)
    local fill = button:CreateColorDrawable(0.12, 0.13, 0.15, 0.95, "background")
    fill:AddAnchor("TOPLEFT", button, 1, 1)
    fill:AddAnchor("BOTTOMRIGHT", button, -1, -1)

    local label = button:CreateChildWidget("label", id .. "_text", 0, true)
    label:SetExtent(80, 20)
    label:AddAnchor("LEFT", button, 4, 0)
    label:AddAnchor("RIGHT", button, -4, 0)
    label.style:SetAlign(ALIGN.CENTER)
    label.style:SetFontSize(13)
    label.style:SetColor(0.87, 0.69, 0, 1)
    label:SetText(locale.L(text or ""))
    if label.Clickable then label:Clickable(false) end
    button.textLabel = label

    -- Текст кнопки тоже идёт через L(): состояния вида "Lock: ON", "Debug: OFF"
    -- и заголовки, которые переставляются после создания, локализуются сразу.
    function button:SetText(t)
        if self.textLabel then self.textLabel:SetText(locale.L(t or "")) end
    end

    -- Hover-подсветка через CbtWindow.Hover: тултип потом её не затирает.
    CbtWindow.Hover(button, function()
        fill:SetColor(0.18, 0.19, 0.23, 0.95)
    end, function()
        fill:SetColor(0.12, 0.13, 0.15, 0.95)
    end)

    -- Подсказка ставится после ховер-подсветки: CbtWindow.Tooltip цепляет
    -- прежние OnEnter/OnLeave, поэтому подсветка остаётся.
    if tip then CbtWindow.Tooltip(button, tip) end

    return button
end

-- Create color pick button
function helpers.createColorPickButton(id, parent, color, offsetX, offsetY)
    local colorButton = nil
    
    -- Продолжаем использовать локальный модуль
    local createColorPickButtonsModule = require('CooldawnBuffTracker/util/color_picker')
    
    if createColorPickButtonsModule then
        colorButton = createColorPickButtonsModule(id, parent)
        colorButton:SetExtent(23, 15)
        colorButton:AddAnchor("TOPLEFT", parent, offsetX, offsetY)
        colorButton.colorBG:SetColor(color.r or 1, color.g or 1, color.b or 1, 1)
        
        function colorButton:SelectedProcedure(r, g, b, a)
            self.colorBG:SetColor(r, g, b, a)
        end
        
        local F_ETC = require('CooldawnBuffTracker/util/etc')
            
        if F_ETC then
            function colorButton:OnClick()
                F_ETC.HidePallet()
                local palletWindow = F_ETC.ShowPallet(self)
                function palletWindow:OnHide() F_ETC.HidePallet() end
                palletWindow:SetHandler("OnHide", palletWindow.OnHide)
            end
            colorButton:SetHandler("OnClick", colorButton.OnClick)
        end
    else
        -- Create simple color button if module is not available
        colorButton = api.Interface:CreateWidget('button', id, parent)
        colorButton:AddAnchor("TOPLEFT", parent, offsetX, offsetY)
        colorButton:SetExtent(23, 15)
        
        local colorBG = colorButton:CreateColorDrawable(color.r or 1, color.g or 1, color.b or 1, 1, "background")
        colorBG:AddAnchor("TOPLEFT", colorButton, 1, 1)
        colorBG:AddAnchor("BOTTOMRIGHT", colorButton, -1, -1)
        colorButton.colorBG = colorBG
    end
    
    return colorButton
end

-- Functions for managing settings state
function helpers.setSettingsPageOpened(state) 
    settingsOpened = state 
end

function helpers.getSettingsPageOpened()
    return settingsOpened
end

-- =========================================================================
-- Пресеты настроек
-- Пресет хранит полную раскладку для трёх типов юнитов (позиция, размер,
-- цвета, showLabel/showTimer И список отслеживаемых баффов trackedBuffs)
-- и, с 2.0.3, снимок пользовательских записей customBuffs.
-- Загрузка пресета записи НЕ заменяет, а сливает с текущими: записи, которых
-- в пресете нет, остаются. Совпадения выносятся в диалог выбора.
-- debugBuffId остаётся глобальным.
-- =========================================================================

-- Типы юнитов, чьи настройки сохраняются в пресете
local PRESET_UNIT_TYPES = {"playerpet", "player", "target"}

-- Глубокое (рекурсивное) копирование таблицы.
-- Нужно, чтобы пресеты были независимы от текущих настроек: без этого
-- присваивание создаёт ссылку, и правка настроек меняла бы сам пресет.
-- seen защищает от циклов: без него рекурсия падает с переполнением стека,
-- а api.serialize на циклической таблице бросает исключение и SaveSettings
-- перестаёт писать файл вообще.
function helpers.cloneTable(original, seen)
    if type(original) ~= "table" then
        return original
    end
    seen = seen or {}
    if seen[original] then
        return seen[original]
    end

    local copy = {}
    seen[original] = copy
    for key, value in pairs(original) do
        if type(value) == "table" then
            copy[key] = helpers.cloneTable(value, seen)
        else
            copy[key] = value
        end
    end
    return copy
end

-- Список имён всех пресетов (отсортирован для стабильного порядка в UI)
function helpers.getPresetNames()
    local settings = api.GetSettings("CooldawnBuffTracker")
    local names = {}
    if settings and settings.presets then
        for name, _ in pairs(settings.presets) do
            table.insert(names, name)
        end
        table.sort(names)
    end
    return names
end

-- Получить данные пресета по имени
function helpers.getPreset(presetName)
    local settings = api.GetSettings("CooldawnBuffTracker")
    if not presetName or not settings or not settings.presets then
        return nil
    end
    return settings.presets[presetName]
end

-- Сохранить текущие настройки как пресет с указанным именем (с глубоким копированием)
function helpers.savePresetFromCurrent(presetName)
    if not presetName or presetName == "" then
        return false, "Empty preset name"
    end

    local settings = api.GetSettings("CooldawnBuffTracker")
    if not settings.presets then settings.presets = {} end

    local preset = { name = presetName }
    for _, unitType in ipairs(PRESET_UNIT_TYPES) do
        preset[unitType] = helpers.cloneTable(settings[unitType] or {})
    end
    -- 2.0.3: пресет несёт и пользовательские записи. Раньше они оставались
    -- глобальными, и загрузка пресета показывала id без имени и без CD/D.
    preset.customBuffs = helpers.cloneTable(settings.customBuffs or {})

    settings.presets[presetName] = preset
    settings.activePresetName = presetName

    pcall(function() api.SaveSettings() end)
    CbtLog.success("Preset saved: %s", CbtLog.hl(presetName))
    return true
end

-- Удалить пресет. Если удаляем активный — сбрасываем activePresetName.
function helpers.deletePreset(presetName)
    local settings = api.GetSettings("CooldawnBuffTracker")
    if not settings.presets or settings.presets[presetName] == nil then
        return false, "Preset not found"
    end

    settings.presets[presetName] = nil
    if settings.activePresetName == presetName then
        settings.activePresetName = nil
    end

    pcall(function() api.SaveSettings() end)
    CbtLog.success("Preset deleted: %s", CbtLog.hl(presetName))
    return true
end

-- В каких юнитах отслеживается id (для карточки конфликта).
local function trackedUnits(unitTables, id)
    local out = {}
    local key = tostring(id)
    for _, unitType in ipairs(PRESET_UNIT_TYPES) do
        local list = unitTables[unitType] and unitTables[unitType].trackedBuffs
        if type(list) == "table" then
            for _, x in ipairs(list) do
                if tostring(x) == key then
                    out[#out + 1] = unitType
                    break
                end
            end
        end
    end
    return out
end

local function entryCard(e, unitTables)
    return {
        id = tostring(e.id or ""),
        name = tostring(e.name or ""),
        kind = tostring(e.kind or "buff"),
        cooldown = tonumber(e.cooldown) or 0,
        timeOfAction = tonumber(e.timeOfAction) or 0,
        tracked = trackedUnits(unitTables, e.id),
    }
end

-- Сравнить записи пресета с текущими. Возвращает список конфликтов
-- (пустой, если конфликтов нет) или nil + ошибку.
function helpers.planPresetLoad(presetName)
    local settings = api.GetSettings("CooldawnBuffTracker")
    local preset = helpers.getPreset(presetName)

    if not preset then
        return nil, "Preset not found"
    end

    local conflicts = {}
    local seenConflict = {}
    local function addConflict(cf)
        -- одна и та же пара не должна попасть в список дважды: в текущем
        -- списке могли накопиться копии одной записи (см. applyPresetLoad).
        local key = cf.kind .. "|" .. cf.current.id .. "|" .. cf.preset.id
        if seenConflict[key] then return end
        seenConflict[key] = true
        conflicts[#conflicts + 1] = cf
    end

    local presetEntries = preset.customBuffs
    if type(presetEntries) ~= "table" or #presetEntries == 0 then
        return conflicts
    end

    local current = settings.customBuffs or {}
    local byId = {}
    for _, c in ipairs(current) do
        if type(c) == "table" and c.id ~= nil then
            byId[tostring(c.id)] = c
        end
    end

    local currentUnits, presetUnits = {}, {}
    for _, ut in ipairs(PRESET_UNIT_TYPES) do
        currentUnits[ut] = settings[ut]
        presetUnits[ut] = preset[ut]
    end

    -- 1. совпадение по id: запись одна, оставить можно только одну.
    -- Если записи совпадают по существу (имя, тип, КД, длительность) —
    -- выбирать нечего, конфликт не поднимаем.
    for _, p in ipairs(presetEntries) do
        if type(p) == "table" and p.id ~= nil then
            local key = tostring(p.id)
            local c = byId[key]
            if c then
                local cc = entryCard(c, currentUnits)
                local pc = entryCard(p, presetUnits)
                local same = cc.name == pc.name and cc.kind == pc.kind
                    and cc.cooldown == pc.cooldown and cc.timeOfAction == pc.timeOfAction
                if not same then
                    addConflict({
                        kind = "id",
                        current = cc,
                        preset = pc,
                        choice = "preset",
                        newName = "",
                    })
                end
            end
        end
    end

    -- 2. совпадение по имени у записей с РАЗНЫМИ id: можно оставить обе
    for _, p in ipairs(presetEntries) do
        if type(p) == "table" and p.name ~= nil and p.name ~= "" then
            local key = tostring(p.id)
            for _, c in ipairs(current) do
                if type(c) == "table" and c.name == p.name and tostring(c.id) ~= key then
                    addConflict({
                        kind = "name",
                        current = entryCard(c, currentUnits),
                        preset = entryCard(p, presetUnits),
                        choice = "current",
                        newName = "",
                    })
                end
            end
        end
    end

    return conflicts
end

-- Применить пресет: раскладка юнитов + слияние записей по решениям.
-- decisions — массив { kind, choice, newName, current, preset } из диалога.
function helpers.applyPresetLoad(presetName, decisions)
    local settings = api.GetSettings("CooldawnBuffTracker")
    local preset = helpers.getPreset(presetName)

    if not preset then
        return false, "Preset not found"
    end

    -- 1. раскладка юнитов
    for _, unitType in ipairs(PRESET_UNIT_TYPES) do
        if preset[unitType] then
            local cloned = helpers.cloneTable(preset[unitType])
            -- Пресет старого формата (плоские posX/iconSize/...): конвертируем в
            -- canvases[1] ДО добавления defaults, иначе раскладка потеряется.
            if defaultSettings and defaultSettings.normalizeUnit then
                defaultSettings.normalizeUnit(cloned, unitType)
            end
            -- Недостающие поля — КОПИЕЙ дефолтов. Раньше здесь была ссылка, и
            -- правка настроек после загрузки пресета меняла таблицы в модуле
            -- дефолтов на всю сессию.
            if defaultSettings and defaultSettings[unitType] then
                for k, v in pairs(defaultSettings[unitType]) do
                    if k ~= "canvases" and cloned[k] == nil then
                        cloned[k] = helpers.cloneTable(v)
                    end
                end
                if type(cloned.canvases) ~= "table" or #cloned.canvases == 0 then
                    cloned.canvases = helpers.cloneTable(defaultSettings[unitType].canvases)
                end
            end
            settings[unitType] = cloned
        end
    end

    -- 2. слияние пользовательских записей
    local presetEntries = preset.customBuffs
    if type(presetEntries) == "table" then
        local current = settings.customBuffs or {}
        local d = decisions or {}

        local dropCurrent = {}   -- id текущей записи, которую убираем
        local addPreset = {}     -- id записи пресета, которую добавляем
        local renamePreset = {}  -- id записи пресета -> новое имя
        local skipPreset = {}    -- id записи пресета, которую не добавляем
        local forcedAdd = {}     -- id, где конфликт по id решён в пользу пресета
        local conflicted = {}    -- id записи пресета, попавший в конфликт

        for _, cf in ipairs(d) do
            local pKey = tostring(cf.preset.id)
            local cKey = tostring(cf.current.id)
            conflicted[pKey] = true
            if cf.kind == "id" then
                if cf.choice == "preset" then
                    dropCurrent[cKey] = true
                    addPreset[pKey] = true
                    forcedAdd[pKey] = true
                else
                    skipPreset[pKey] = true
                end
            else
                if cf.choice == "preset" then
                    dropCurrent[cKey] = true
                    addPreset[pKey] = true
                elseif cf.choice == "both" then
                    addPreset[pKey] = true
                    renamePreset[pKey] = tostring(cf.newName or "")
                else
                    skipPreset[pKey] = true
                end
            end
        end

        -- записи пресета, не попавшие ни в один конфликт, добавляем без вопросов
        for _, p in ipairs(presetEntries) do
            if type(p) == "table" and p.id ~= nil then
                local key = tostring(p.id)
                if not conflicted[key] then
                    addPreset[key] = true
                end
            end
        end

        local result = {}
        local keptIds = {}    -- id, который уже занят оставленной текущей записью
        local keptSigs = {}   -- id -> сигнатура записи, чтобы не копить точные дубли
        for _, c in ipairs(current) do
            if type(c) ~= "table" then
                result[#result + 1] = c
            elseif c.id == nil then
                result[#result + 1] = c
            else
                local key = tostring(c.id)
                if not dropCurrent[key] then
                    local sig = tostring(c.name or "") .. "|" .. tostring(c.kind or "buff")
                        .. "|" .. tostring(tonumber(c.cooldown) or 0)
                        .. "|" .. tostring(tonumber(c.timeOfAction) or 0)
                    -- точная копия уже есть: не размножаем запись
                    if not (keptIds[key] and keptSigs[key] == sig) then
                        result[#result + 1] = c
                        keptIds[key] = true
                        keptSigs[key] = sig
                    end
                end
            end
        end
        for _, p in ipairs(presetEntries) do
            if type(p) == "table" and p.id ~= nil then
                local key = tostring(p.id)
                local wanted = addPreset[key] and (forcedAdd[key] or not skipPreset[key])
                -- id уже занят оставленной текущей записью — добавлять копию нельзя,
                -- иначе одна запись размножается при каждой загрузке пресета.
                if wanted and not keptIds[key] then
                    local copy = helpers.cloneTable(p)
                    local newName = renamePreset[key]
                    if newName and newName ~= "" then
                        copy.name = newName
                    end
                    result[#result + 1] = copy
                    keptIds[key] = true
                end
            end
        end
        settings.customBuffs = result
    end

    settings.activePresetName = presetName

    pcall(function() api.SaveSettings() end)
    CbtLog.success("Preset loaded: %s", CbtLog.hl(presetName))
    return true
end

-- Загрузить пресет. Если есть конфликты записей — возвращает
-- false, "conflicts", conflicts, и НИЧЕГО не применяет: выбор делает диалог.
function helpers.loadPreset(presetName)
    local conflicts, err = helpers.planPresetLoad(presetName)

    if not conflicts then
        CbtLog.error("Preset not found: %s", CbtLog.hl(presetName))
        return false, err or "Preset not found"
    end

    if #conflicts > 0 then
        return false, "conflicts", conflicts
    end

    return helpers.applyPresetLoad(presetName, {})
end

-- Есть ли сейчас активный пресет
function helpers.hasActivePreset()
    local settings = api.GetSettings("CooldawnBuffTracker")
    return settings.activePresetName ~= nil and settings.activePresetName ~= ""
end

-- Имя активного пресета (или nil)
function helpers.getActivePresetName()
    local settings = api.GetSettings("CooldawnBuffTracker")
    return settings.activePresetName
end

-- Сбросить активный пресет (вызывается при ручном изменении настроек)
function helpers.clearActivePreset()
    local settings = api.GetSettings("CooldawnBuffTracker")
    if settings.activePresetName ~= nil then
        settings.activePresetName = nil
        pcall(function() api.SaveSettings() end)
    end
end

return helpers
