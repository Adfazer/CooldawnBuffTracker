-- preset_window.lua
-- Окно управления пресетами настроек CooldawnBuffTracker.
-- Пресет хранит полную раскладку (позиция/размер/цвета/баффы) для трёх типов
-- юнитов. Сами операции с пресетами реализованы в helpers.lua, здесь только UI.
local api = require("api")
local helpers = require('CooldawnBuffTracker/helpers')
local CbtWindow = require('CooldawnBuffTracker/util/cbt_window')
local locale = require('CooldawnBuffTracker/locale')
local L = locale.L

local presetWindow = nil
-- Язык, на котором построено окно: после смены языка кэш уничтожается (1.33.0).
local presetLang = nil
local presetControls = {}
local presetListWidgets = {}
local presetListPage = 1
local presetsPerPage = 7
-- Счётчик сборки списка: id виджетов engine-global, а Free не уничтожает
-- виджет, поэтому повторное использование id могло вернуть мёртвый виджет
-- со старым обработчиком (кнопка Delete чужого пресета).
local listBuildSeq = 0

-- Диалог выбора при слиянии записей пресета.
local mergeWindow = nil
local mergeLang = nil
local mergeControls = {}
local mergeRows = {}
local mergeState = nil
local mergePage = 1
local MERGE_ROWS_PER_PAGE = 4
local MERGE_ROW_STEP = 94
local MERGE_ROW_H = 90
-- Карточки идут ДВУМЯ строками на всю ширину, а не в две колонки: в колонках
-- длинный текст наезжал на соседнюю карточку и вылезал за рамку.
local MERGE_ROW_W = 850
local MERGE_TEXT_W = 840

-- Предварительное объявление локальных функций (Lua 5.1 требует порядка)
local openPresetWindow, closePresetWindow, destroyPresetWindow
local createPresetWindowUI, updatePresetList, updateActivePresetLabel
local showError, hideError
local openMergeWindow, closeMergeWindow, destroyMergeWindow
local refreshMergeRows, applyMerge

-- Убираем пробелы по краям имени пресета
local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s*(.-)%s*$", "%1"))
end

-- Лениво обновляем открытое окно настроек (избегаем циклического require)
local function refreshSettingsPage()
    local ok, settingsPage = pcall(require, "CooldawnBuffTracker/settings_page")
    if ok and settingsPage and settingsPage.refreshFromExternal then
        pcall(settingsPage.refreshFromExternal)
    end
end

-- Показать / скрыть панель ошибок
showError = function(message)
    if presetControls.errorLabel then
        -- Сообщения приходят английскими литералами (или уже переведёнными из
        -- helpers): L оставляет неизвестную строку как есть.
        presetControls.errorLabel:SetText(L(tostring(message or "")))
    end
    if presetControls.errorPanel then
        presetControls.errorPanel:Show(true)
    end
end

hideError = function()
    if presetControls.errorPanel then
        presetControls.errorPanel:Show(false)
    end
end

-- Обновить надпись об активном пресете
updateActivePresetLabel = function()
    if not presetControls.activeLabel then return end
    local active = helpers.getActivePresetName()
    if active and active ~= "" then
        presetControls.activeLabel:SetText(L("Active preset: %s", active))
        presetControls.activeLabel.style:SetColor(0.2, 1, 0.2, 1)
    else
        presetControls.activeLabel:SetText(L("Active preset: None"))
        presetControls.activeLabel.style:SetColor(0.87, 0.69, 0, 1)
    end
end

-- ----- Обработчики действий -----

local function onSaveClicked()
    if not presetControls.nameInput then return end

    local name = trim(presetControls.nameInput:GetText())
    if name == "" then
        showError("Preset name cannot be empty")
        return
    end

    -- Пресет с таким именем уже существует
    if helpers.getPreset(name) then
        showError(L("Preset already exists: %s", name))
        return
    end

    helpers.savePresetFromCurrent(name)
    presetControls.nameInput:SetText("")
    hideError()

    -- Перейти на последнюю страницу, чтобы показать новый пресет
    local names = helpers.getPresetNames()
    presetListPage = math.max(1, math.ceil(#names / presetsPerPage))

    updateActivePresetLabel()
    updatePresetList()
    refreshSettingsPage()
end

local function applyLoadedPreset()
    -- Применяем пресет: пересобираем список баффов и канвасы.
    -- ВАЖНО: НЕ вызываем helpers.updateSettings() — она перезаписывает posX/posY
    -- текущей позицией канваса и затёрла бы позицию из пресета. Позиция, размер
    -- и набор баффов применятся из настроек этим событием и на ближайшем кадре
    -- (OnUpdate -> updateBuffIcons).
    api:Emit("ADDON_CBT_BUFFS_CHANGED")
    refreshSettingsPage()

    updateActivePresetLabel()
    updatePresetList()
end

local function onLoadClicked(presetName)
    local ok, err, conflicts = helpers.loadPreset(presetName)

    if not ok and err == "conflicts" then
        openMergeWindow(presetName, conflicts)
        return
    end

    if not ok then
        showError(err or "Failed to load preset")
        return
    end

    hideError()
    applyLoadedPreset()
end

local function onDeleteClicked(presetName)
    local ok, err = helpers.deletePreset(presetName)
    if not ok then
        showError(err or "Failed to delete preset")
        return
    end

    hideError()
    updateActivePresetLabel()
    updatePresetList()
    refreshSettingsPage()
end

-- ----- Построение списка пресетов -----

updatePresetList = function()
    listBuildSeq = listBuildSeq + 1
    local seq = listBuildSeq

    -- Очищаем ранее созданные элементы списка
    for _, widget in ipairs(presetListWidgets) do
        if widget then
            pcall(function() widget:Show(false) end)
            pcall(function() widget:RemoveAllAnchors() end)
            -- Free, not just hide: rows are rebuilt on every page/list refresh.
            pcall(function() api.Interface:Free(widget) end)
        end
    end
    presetListWidgets = {}

    local container = presetControls.listContainer
    if not container then return end

    local names = helpers.getPresetNames()
    local activeName = helpers.getActivePresetName()

    -- Пагинация
    local totalPages = math.max(1, math.ceil(#names / presetsPerPage))
    if presetListPage > totalPages then presetListPage = totalPages end
    if presetListPage < 1 then presetListPage = 1 end

    if presetControls.pageIndicator then
        presetControls.pageIndicator:SetText(presetListPage .. "/" .. totalPages)
    end

    -- Пустой список
    if #names == 0 then
        local emptyLabel = helpers.createLabel('cbtPresetEmpty', container, "No presets saved", 0, 0, 16)
        emptyLabel:SetWidth(470)
        emptyLabel:RemoveAllAnchors()
        emptyLabel:AddAnchor("TOP", container, 0, 20)
        emptyLabel.style:SetAlign(ALIGN.CENTER)
        emptyLabel:Show(true)
        table.insert(presetListWidgets, emptyLabel)
        return
    end

    local startIndex = (presetListPage - 1) * presetsPerPage + 1
    local endIndex = math.min(startIndex + presetsPerPage - 1, #names)

    local yOffset = 8
    for i = startIndex, endIndex do
        local presetName = names[i]
        local isActive = (presetName == activeName)

        local row = api.Interface:CreateWidget('window', 'cbtPresetRow_' .. seq .. '_' .. i, container)
        row:SetExtent(470, 22)
        row:RemoveAllAnchors()
        row:AddAnchor("TOPLEFT", container, 10, yOffset)
        row:Show(true)
        CbtWindow.TooltipDynamic(row, function()
            return L("Preset %s%s: Load applies its layout to all units, Delete removes it.",
                tostring(presetName), isActive and L(" (active)") or "")
        end)

        -- Имя пресета (со звёздочкой, если активен)
        local displayName = (isActive and "* " or "") .. presetName
        local nameLabel = helpers.createLabel('cbtPresetRowName_' .. seq .. '_' .. i, row, displayName, 0, 2, 14)
        nameLabel:SetExtent(250, 20)
        nameLabel:Show(true)

        -- Кнопка загрузки
        local loadButton = helpers.createButton('cbtPresetLoadBtn_' .. seq .. '_' .. i, row, isActive and "Active" or "Load", 260, 0)
        loadButton:SetExtent(90, 20)
        loadButton:Show(true)
        CbtWindow.TooltipDynamic(loadButton, function()
            if isActive then
                return L("Re-apply the active preset %s.", tostring(presetName))
            end
            return L("Load preset %s: position, size, colours and tracked entries.",
                tostring(presetName))
        end)
        loadButton:SetHandler("OnClick", function()
            onLoadClicked(presetName)
        end)

        -- Кнопка удаления
        local deleteButton = helpers.createButton('cbtPresetDelBtn_' .. seq .. '_' .. i, row, 'Delete', 360, 0)
        deleteButton:SetExtent(90, 20)
        deleteButton:Show(true)
        CbtWindow.TooltipDynamic(deleteButton, function()
            return L("Delete preset %s. Cannot be undone.", tostring(presetName))
        end)
        deleteButton:SetHandler("OnClick", function()
            onDeleteClicked(presetName)
        end)

        table.insert(presetListWidgets, row)
        yOffset = yOffset + 26
    end
end

-- ----- Создание окна -----

createPresetWindowUI = function()
    presetWindow = CbtWindow.Create("CooldawnBuffTrackerPresets", "Presets", 520, 470, closePresetWindow)
    if not presetWindow then return end
    presetLang = locale.current()

    -- Надпись об активном пресете
    local activeLabel = helpers.createLabel('cbtPresetActive', presetWindow, 'Active preset: None', 15, 38, 16)
    activeLabel:SetWidth(490)
    activeLabel:Show(true)
    CbtWindow.Tooltip(activeLabel, "Preset currently applied to all three units.")
    presetControls.activeLabel = activeLabel

    -- Секция: сохранить текущие настройки как новый пресет
    local nameLabel = helpers.createLabel('cbtPresetNameLabel', presetWindow, 'New preset name:', 15, 65, 15)
    nameLabel:SetWidth(140)
    nameLabel:Show(true)

    local nameInput = helpers.createEdit('cbtPresetNameInput', presetWindow, "", 160, 63)
    nameInput:SetWidth(200)
    nameInput:SetMaxTextLength(40)
    CbtWindow.Tooltip(nameInput, "Name for the new preset, up to 40 characters. Must be unique.")
    nameInput:Show(true)
    presetControls.nameInput = nameInput

    local saveButton = helpers.createButton('cbtPresetSaveBtn', presetWindow, 'Save current', 375, 59)
    saveButton:SetExtent(125, 26)
    saveButton:Show(true)
    CbtWindow.Tooltip(saveButton,
        "Save the current layout of all units (position, size, colours, grid, tracked entries) as a preset.")
    saveButton:SetHandler("OnClick", onSaveClicked)
    presetControls.saveButton = saveButton

    -- Заголовок списка
    local listHeader = helpers.createLabel('cbtPresetListHeader', presetWindow, 'Saved presets:', 15, 104, 16)
    listHeader:SetWidth(490)
    listHeader:Show(true)

    -- Контейнер списка
    local listContainer = api.Interface:CreateWidget('window', 'cbtPresetListContainer', presetWindow)
    listContainer:SetExtent(490, 235)
    listContainer:RemoveAllAnchors()
    listContainer:AddAnchor("TOPLEFT", presetWindow, 15, 132)
    listContainer:Show(true)
    listContainer:Clickable(true)
    if listContainer.EnableScissor then
        listContainer:EnableScissor(true)
    end

    -- Рамка контейнера
    local listBorder = listContainer:CreateNinePartDrawable("ui/chat_option.dds", "artwork")
    listBorder:SetCoords(0, 0, 27, 16)
    listBorder:SetInset(9, 8, 9, 7)
    listBorder:SetColor(0.28, 0.30, 0.34, 1)
    listBorder:AddAnchor("TOPLEFT", listContainer, -1, -1)
    listBorder:AddAnchor("BOTTOMRIGHT", listContainer, 1, 1)

    -- Фон контейнера
    local listBg = listContainer:CreateColorDrawable(0.10, 0.11, 0.13, 0.96, "background")
    listBg:AddAnchor("TOPLEFT", listContainer, 0, 0)
    listBg:AddAnchor("BOTTOMRIGHT", listContainer, 0, 0)

    presetControls.listContainer = listContainer

    -- Пагинация (внизу контейнера)
    local prevButton = helpers.createButton('cbtPresetPrevBtn', listContainer, '<', 0, 0)
    prevButton:SetExtent(30, 25)
    prevButton:RemoveAllAnchors()
    prevButton:AddAnchor("BOTTOMLEFT", listContainer, 10, -5)
    CbtWindow.Tooltip(prevButton, "Previous page of presets.")
    prevButton:SetHandler("OnClick", function()
        if presetListPage > 1 then
            presetListPage = presetListPage - 1
            updatePresetList()
        end
    end)
    prevButton:Show(true)
    presetControls.prevButton = prevButton

    local pageIndicator = helpers.createLabel('cbtPresetPageIndicator', listContainer, "1/1", 0, 0, 14)
    pageIndicator:SetExtent(50, 25)
    pageIndicator:RemoveAllAnchors()
    pageIndicator:AddAnchor("LEFT", prevButton, "RIGHT", 5, 0)
    pageIndicator.style:SetAlign(ALIGN.CENTER)
    pageIndicator:Show(true)
    CbtWindow.TooltipDynamic(pageIndicator, function(self)
        return L("Page %s - 7 presets per page.", tostring(self:GetText() or "1/1"))
    end)
    presetControls.pageIndicator = pageIndicator

    local nextButton = helpers.createButton('cbtPresetNextBtn', listContainer, '>', 0, 0)
    nextButton:SetExtent(30, 25)
    nextButton:RemoveAllAnchors()
    nextButton:AddAnchor("LEFT", pageIndicator, "RIGHT", 5, 0)
    CbtWindow.Tooltip(nextButton, "Next page of presets.")
    nextButton:SetHandler("OnClick", function()
        local names = helpers.getPresetNames()
        local totalPages = math.max(1, math.ceil(#names / presetsPerPage))
        if presetListPage < totalPages then
            presetListPage = presetListPage + 1
            updatePresetList()
        end
    end)
    nextButton:Show(true)
    presetControls.nextButton = nextButton

    -- Панель ошибок
    local errorPanel = api.Interface:CreateWidget('window', 'cbtPresetErrorPanel', presetWindow)
    errorPanel:SetExtent(490, 25)
    errorPanel:RemoveAllAnchors()
    errorPanel:AddAnchor("TOPLEFT", presetWindow, 15, 382)

    local errorBorder = errorPanel:CreateNinePartDrawable("ui/chat_option.dds", "artwork")
    errorBorder:SetCoords(0, 0, 27, 16)
    errorBorder:SetInset(0, 8, 0, 7)
    errorBorder:AddAnchor("TOPLEFT", errorPanel, -1, -1)
    errorBorder:AddAnchor("BOTTOMRIGHT", errorPanel, 1, 1)

    local errorBg = errorPanel:CreateColorDrawable(0.10, 0.11, 0.13, 0.96, "background")
    errorBg:AddAnchor("TOPLEFT", errorPanel, 0, 0)
    errorBg:AddAnchor("BOTTOMRIGHT", errorPanel, 0, 0)

    local errorLabel = helpers.createLabel('cbtPresetErrorLabel', errorPanel, '', 5, 5, 14)
    errorLabel:SetExtent(480, 20)
    errorLabel.style:SetColor(0.95, 0.45, 0.45, 1)
    errorLabel:Show(true)
    presetControls.errorLabel = errorLabel
    presetControls.errorPanel = errorPanel
    errorPanel:Show(false)

end

-- ----- Публичные функции -----

openPresetWindow = function()
    -- Поведение-переключатель: если окно открыто — закрываем
    if presetWindow and presetWindow:IsVisible() then
        closePresetWindow()
        return
    end

    -- Смена языка: подписи кэша устарели — уничтожаем окно и строим заново.
    if presetWindow and presetLang ~= locale.current() then
        destroyPresetWindow()
    end

    if not presetWindow then
        createPresetWindowUI()
    end

    hideError()
    updateActivePresetLabel()
    updatePresetList()
    presetWindow:Show(true)
end

closePresetWindow = function()
    if presetWindow then
        presetWindow:Show(false)
    end
end

-- Полное уничтожение окна (смена языка, выгрузка аддона): кэш виджетов
-- иначе показывает подписи языка, на котором окно было построено.
destroyPresetWindow = function()
    -- Строки списка освобождаем ДО сброса ссылок: раньше они просто терялись,
    -- и их кнопки Load/Delete оставались жить со старыми обработчиками.
    for _, widget in ipairs(presetListWidgets) do
        if widget then
            pcall(function() widget:Show(false) end)
            pcall(function() widget:RemoveAllAnchors() end)
            pcall(function() api.Interface:Free(widget) end)
        end
    end
    if presetWindow then
        pcall(function() CbtWindow.Destroy(presetWindow) end)
        presetWindow = nil
    end
    presetControls = {}
    presetListWidgets = {}
    presetLang = nil
end

-- ----- Диалог выбора при слиянии записей пресета -----

local KIND_LABEL = { buff = "Buff/Debuff", skill = "Skill", mana = "Mana skill" }
local CHOICE_KEYS = { "current", "preset", "both" }

local function paintChoice(row)
    local conflict = row.conflict
    if not conflict then return end
    local buttons = { current = row.btnCurrent, preset = row.btnPreset, both = row.btnBoth }
    for _, key in ipairs(CHOICE_KEYS) do
        local btn = buttons[key]
        if btn and btn.textLabel then
            if key == conflict.choice then
                btn.textLabel.style:SetColor(0.87, 0.69, 0, 1)
            else
                btn.textLabel.style:SetColor(0.72, 0.74, 0.80, 1)
            end
        end
    end
    if row.renameEdit then
        row.renameEdit:Show(conflict.kind == "name" and conflict.choice == "both")
    end
end

local function cardText(side, card)
    local tracked = ""
    if #card.tracked > 0 then
        tracked = L(" - tracked: %s", table.concat(card.tracked, ", "))
    end
    return L("%s: %s (%s) - %s, CD %s s, D %s s%s",
        side, card.name, card.id,
        L(KIND_LABEL[card.kind] or "Buff/Debuff"),
        tostring(card.cooldown), tostring(card.timeOfAction), tracked)
end

local function setMergeError(message)
    if not mergeControls.errorLabel then return end
    if message and message ~= "" then
        mergeControls.errorLabel:SetText(L(message))
        mergeControls.errorLabel:Show(true)
    else
        mergeControls.errorLabel:SetText("")
        mergeControls.errorLabel:Show(false)
    end
end

local function buildMergeRow(index)
    local container = mergeControls.container
    local row = container:CreateChildWidget("emptywidget", "cbtMergeRow" .. index, 0, true)
    row:SetExtent(MERGE_ROW_W, MERGE_ROW_H)
    row:RemoveAllAnchors()
    row:AddAnchor("TOPLEFT", container, 10, 8 + (index - 1) * MERGE_ROW_STEP)
    row:Show(false)

    local kindLabel = helpers.createLabel('cbtMergeKind' .. index, row, "", 0, 0, 13)
    kindLabel:SetWidth(MERGE_TEXT_W)
    kindLabel:Show(true)

    local curLabel = helpers.createLabel('cbtMergeCur' .. index, row, "", 0, 20, 12)
    curLabel:SetWidth(MERGE_TEXT_W)
    curLabel.style:SetColor(0.80, 0.82, 0.86, 1)
    curLabel:Show(true)

    local preLabel = helpers.createLabel('cbtMergePre' .. index, row, "", 0, 40, 12)
    preLabel:SetWidth(MERGE_TEXT_W)
    preLabel.style:SetColor(0.80, 0.82, 0.86, 1)
    preLabel:Show(true)

    local btnCurrent = helpers.createButton('cbtMergeBtnCur' .. index, row, 'Keep current', 0, 62,
        "Keep the entry you already have and drop the preset one.")
    btnCurrent:SetExtent(130, 22)
    btnCurrent:Show(true)

    local btnPreset = helpers.createButton('cbtMergeBtnPre' .. index, row, 'Keep preset', 140, 62,
        "Keep the entry from the preset and drop the current one.")
    btnPreset:SetExtent(150, 22)
    btnPreset:Show(true)

    local btnBoth = helpers.createButton('cbtMergeBtnBoth' .. index, row, 'Keep both', 300, 62,
        "Keep both entries. The preset one must be renamed so the two names differ.")
    btnBoth:SetExtent(120, 22)
    btnBoth:Show(false)

    local renameEdit = helpers.createEdit('cbtMergeRename' .. index, row, "", 430, 62,
        "New name for the preset entry. Only the displayed name changes, the id stays the same, so tracking is not affected.")
    renameEdit:SetExtent(230, 20)
    renameEdit:SetMaxTextLength(40)
    renameEdit:Show(false)

    row.kindLabel = kindLabel
    row.curLabel = curLabel
    row.preLabel = preLabel
    row.btnCurrent = btnCurrent
    row.btnPreset = btnPreset
    row.btnBoth = btnBoth
    row.renameEdit = renameEdit
    row.conflict = nil

    btnCurrent:SetHandler("OnClick", function()
        if not row.conflict then return end
        row.conflict.choice = "current"
        row.conflict.newName = ""
        paintChoice(row)
    end)
    btnPreset:SetHandler("OnClick", function()
        if not row.conflict then return end
        row.conflict.choice = "preset"
        row.conflict.newName = ""
        paintChoice(row)
    end)
    btnBoth:SetHandler("OnClick", function()
        if not row.conflict then return end
        row.conflict.choice = "both"
        paintChoice(row)
    end)
    renameEdit:SetHandler("OnTextChanged", function(self)
        if not row.conflict then return end
        row.conflict.newName = trim(self:GetText())
    end)

    return row
end

refreshMergeRows = function()
    if not mergeState then return end
    local conflicts = mergeState.conflicts
    local totalPages = math.max(1, math.ceil(#conflicts / MERGE_ROWS_PER_PAGE))
    if mergePage > totalPages then mergePage = totalPages end
    if mergePage < 1 then mergePage = 1 end

    if mergeControls.pageIndicator then
        mergeControls.pageIndicator:SetText(mergePage .. "/" .. totalPages)
    end

    local startIndex = (mergePage - 1) * MERGE_ROWS_PER_PAGE + 1
    for i = 1, MERGE_ROWS_PER_PAGE do
        local row = mergeRows[i]
        if not row then break end
        local conflict = conflicts[startIndex + i - 1]
        row.conflict = conflict
        if conflict then
            if conflict.kind == "id" then
                row.kindLabel:SetText(L("Same id - only one entry can stay."))
            else
                row.kindLabel:SetText(L("Same name, different ids - you may keep both."))
            end
            row.curLabel:SetText(cardText(L("Current"), conflict.current))
            row.preLabel:SetText(cardText(L("Preset"), conflict.preset))
            row.btnBoth:Show(conflict.kind == "name")
            row.renameEdit:SetText(conflict.newName or "")
            row:Show(true)
            paintChoice(row)
        else
            row:Show(false)
        end
    end
end

applyMerge = function()
    if not mergeState then return end

    -- Проверяем, что у каждой записи, которую оставляют вместе, новое имя
    -- непустое и не совпадает с уже занятыми.
    local taken = {}
    local settings = api.GetSettings("CooldawnBuffTracker")
    for _, c in ipairs(settings.customBuffs or {}) do
        if type(c) == "table" and c.name then taken[tostring(c.name)] = true end
    end
    local preset = helpers.getPreset(mergeState.presetName)
    for _, p in ipairs((preset and preset.customBuffs) or {}) do
        if type(p) == "table" and p.name then taken[tostring(p.name)] = true end
    end

    for _, cf in ipairs(mergeState.conflicts) do
        if cf.kind == "name" and cf.choice == "both" then
            local newName = trim(cf.newName or "")
            if newName == "" then
                setMergeError("Enter a new name for the preset entry.")
                return
            end
            if newName == cf.current.name then
                setMergeError("The new name must differ from the existing one.")
                return
            end
            -- имя может совпадать только с самой переименовываемой записью пресета
            if taken[newName] and newName ~= cf.preset.name then
                setMergeError("This name is already used by another entry.")
                return
            end
            cf.newName = newName
        end
    end

    local ok, err = helpers.applyPresetLoad(mergeState.presetName, mergeState.conflicts)
    if not ok then
        setMergeError(err or "Failed to load preset")
        return
    end

    setMergeError("")
    closeMergeWindow()
    hideError()
    applyLoadedPreset()
end

closeMergeWindow = function()
    if mergeWindow then
        mergeWindow:Show(false)
    end
end

destroyMergeWindow = function()
    if mergeWindow then
        pcall(function() CbtWindow.Destroy(mergeWindow) end)
        mergeWindow = nil
    end
    mergeControls = {}
    mergeRows = {}
    mergeLang = nil
    mergeState = nil
end

local function createMergeWindowUI()
    mergeWindow = CbtWindow.Create("CooldawnBuffTrackerPresetMerge", "Preset entries", 900, 560, closeMergeWindow)
    if not mergeWindow then return end
    mergeLang = locale.current()

    local headerLabel = helpers.createLabel('cbtMergeHeader', mergeWindow, "", 15, 38, 15)
    headerLabel:SetWidth(870)
    headerLabel:Show(true)
    mergeControls.headerLabel = headerLabel

    local container = api.Interface:CreateWidget('window', 'cbtMergeListContainer', mergeWindow)
    container:SetExtent(870, 400)
    container:RemoveAllAnchors()
    container:AddAnchor("TOPLEFT", mergeWindow, 15, 66)
    container:Show(true)
    container:Clickable(true)
    if container.EnableScissor then
        container:EnableScissor(true)
    end

    local listBorder = container:CreateNinePartDrawable("ui/chat_option.dds", "artwork")
    listBorder:SetCoords(0, 0, 27, 16)
    listBorder:SetInset(9, 8, 9, 7)
    listBorder:SetColor(0.28, 0.30, 0.34, 1)
    listBorder:AddAnchor("TOPLEFT", container, -1, -1)
    listBorder:AddAnchor("BOTTOMRIGHT", container, 1, 1)

    local listBg = container:CreateColorDrawable(0.10, 0.11, 0.13, 0.96, "background")
    listBg:AddAnchor("TOPLEFT", container, 0, 0)
    listBg:AddAnchor("BOTTOMRIGHT", container, 0, 0)

    mergeControls.container = container

    -- Строки создаются один раз и переиспользуются по индексу.
    mergeRows = {}
    for i = 1, MERGE_ROWS_PER_PAGE do
        mergeRows[i] = buildMergeRow(i)
    end

    -- Листалка стоит ПОД списком, а не внутри него: внутри она наезжала на
    -- кнопки последней строки.
    local prevButton = helpers.createButton('cbtMergePrevBtn', mergeWindow, '<', 0, 0)
    prevButton:SetExtent(30, 25)
    prevButton:RemoveAllAnchors()
    prevButton:AddAnchor("TOPLEFT", mergeWindow, 15, 474)
    CbtWindow.Tooltip(prevButton, "Previous page of conflicts.")
    prevButton:SetHandler("OnClick", function()
        if mergePage > 1 then
            mergePage = mergePage - 1
            refreshMergeRows()
        end
    end)
    prevButton:Show(true)

    local pageIndicator = helpers.createLabel('cbtMergePageIndicator', mergeWindow, "1/1", 0, 0, 14)
    pageIndicator:SetExtent(50, 25)
    pageIndicator:RemoveAllAnchors()
    pageIndicator:AddAnchor("LEFT", prevButton, "RIGHT", 5, 0)
    pageIndicator.style:SetAlign(ALIGN.CENTER)
    pageIndicator:Show(true)
    CbtWindow.TooltipDynamic(pageIndicator, function(self)
        return L("Page %s - 4 conflicts per page.", tostring(self:GetText() or "1/1"))
    end)
    mergeControls.pageIndicator = pageIndicator

    local nextButton = helpers.createButton('cbtMergeNextBtn', mergeWindow, '>', 0, 0)
    nextButton:SetExtent(30, 25)
    nextButton:RemoveAllAnchors()
    nextButton:AddAnchor("LEFT", pageIndicator, "RIGHT", 5, 0)
    CbtWindow.Tooltip(nextButton, "Next page of conflicts.")
    nextButton:SetHandler("OnClick", function()
        local total = mergeState and #mergeState.conflicts or 0
        local totalPages = math.max(1, math.ceil(total / MERGE_ROWS_PER_PAGE))
        if mergePage < totalPages then
            mergePage = mergePage + 1
            refreshMergeRows()
        end
    end)
    nextButton:Show(true)

    local cancelButton = helpers.createButton('cbtMergeCancelBtn', mergeWindow, 'Cancel', 0, 0,
        "Close without loading the preset. Nothing changes.")
    cancelButton:SetExtent(110, 26)
    cancelButton:RemoveAllAnchors()
    cancelButton:AddAnchor("BOTTOMLEFT", mergeWindow, 15, -18)
    cancelButton:SetHandler("OnClick", closeMergeWindow)
    cancelButton:Show(true)

    local applyButton = helpers.createButton('cbtMergeApplyBtn', mergeWindow, 'Apply', 0, 0,
        "Load the preset with the choices above.")
    applyButton:SetExtent(110, 26)
    applyButton:RemoveAllAnchors()
    applyButton:AddAnchor("BOTTOMRIGHT", mergeWindow, -15, -18)
    applyButton:SetHandler("OnClick", applyMerge)
    applyButton:Show(true)

    local errorLabel = helpers.createLabel('cbtMergeError', mergeWindow, "", 0, 0, 14)
    errorLabel:SetExtent(520, 22)
    errorLabel:RemoveAllAnchors()
    errorLabel:AddAnchor("BOTTOM", mergeWindow, 0, -22)
    errorLabel.style:SetAlign(ALIGN.CENTER)
    errorLabel.style:SetColor(0.95, 0.45, 0.45, 1)
    errorLabel:Show(false)
    mergeControls.errorLabel = errorLabel
end

openMergeWindow = function(presetName, conflicts)
    if mergeWindow and mergeLang ~= locale.current() then
        destroyMergeWindow()
    end
    if not mergeWindow then
        createMergeWindowUI()
    end
    if not mergeWindow then return end

    mergeState = { presetName = presetName, conflicts = conflicts }
    mergePage = 1
    setMergeError("")
    if mergeControls.headerLabel then
        mergeControls.headerLabel:SetText(L("Preset %s: %d entries need your choice.",
            tostring(presetName), #conflicts))
    end
    refreshMergeRows()
    mergeWindow:Show(true)
end

return {
    openPresetWindow = openPresetWindow,
    closePresetWindow = closePresetWindow,
    destroyPresetWindow = destroyPresetWindow
}
