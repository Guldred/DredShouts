local _, class = UnitClass("player")
if class ~= "WARRIOR" then return end

local effects = {
    {
        key = "battle", name = "Schlachtruf", unit = "player", filter = "HELPFUL",
        ranks = { 6673, 5242, 6192, 11549, 11550, 11551, 25289, 25101, 27578 },
    },
    {
        key = "demo", name = "Demoralisierender Ruf", unit = "target", filter = "HARMFUL",
        ranks = { 1160, 6190, 11554, 11555, 11556 },
    },
    {
        key = "clap", name = "Donnerknall", unit = "target", filter = "HARMFUL",
        ranks = { 6343, 8198, 8204, 8205, 11580, 11581 },
    },
}

local cellSize = 68
local minSize, maxSize, sizeStep = 50, 250, 10
local layoutTemplate = "DisableUntrustedLayoutScriptsTemplate"

local function createArt(parent, anchor, texture)
    local art = CreateFrame("Frame", nil, parent, layoutTemplate)
    art:SetSize(42, 42)
    art:SetPoint("CENTER", anchor)
    local icon = art:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(texture)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local glow = art:CreateTexture(nil, "OVERLAY")
    glow:SetSize(cellSize, cellSize)
    glow:SetPoint("CENTER", art)
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1, 0.78, 0.22)

    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.32)
    fade:SetDuration(0.8)
    fade:SetSmoothing("IN_OUT")
    return art, pulse
end

local function setPulsing(pulse, enabled)
    if enabled then
        if not pulse:IsPlaying() then pulse:Play() end
    elseif pulse:IsPlaying() then
        pulse:Stop()
    end
end

local function finishDrag(effect)
    if not effect.dragging then return end
    local anchor = effect.anchor
    anchor:StopMovingOrSizing()
    effect.dragging = false
    -- The movable anchor has UIParent's scale, even when its icon is scaled.
    local x, y = anchor:GetCenter()
    local cx, cy = UIParent:GetCenter()
    effect.layout.x, effect.layout.y = x - cx, y - cy
    anchor:ClearAllPoints()
    anchor:SetPoint("CENTER", UIParent, "CENTER", effect.layout.x, effect.layout.y)
end

local editing = false
local doneButton, category, db
local function setEditing(enabled)
    editing = enabled
    doneButton:SetShown(enabled)
    for _, effect in ipairs(effects) do
        if not enabled then finishDrag(effect) end
        effect.preview:SetShown(enabled)
        setPulsing(effect.previewPulse, enabled and db.pulse)
        effect.anchor:EnableMouse(enabled)
        effect.anchor:EnableMouseWheel(enabled)
    end
end

local function createIndicator(effect, index, layout)
    local anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetFrameStrata("HIGH")
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    local cell = CreateFrame("Frame", nil, anchor, layoutTemplate)
    cell:SetSize(cellSize, cellSize)
    cell:SetPoint("CENTER", anchor)
    cell:Hide()

    local container = CreateFrame("AuraContainer", nil, cell, "CustomAuraContainerTemplate")
    container:SetPoint("TOPLEFT", cell)
    container:SetEditModePreviewEnabled(false)
    local spellIDs = {}
    for _, id in ipairs(effect.ranks) do spellIDs[id] = true end
    container:AddAuraGroup(effect.key, effect.filter, {
        candidateFilters = { includeSpellIDs = spellIDs },
        maxFrameCount = 1,
        layout = { elementWidth = cellSize, elementHeight = cellSize },
        initializeFrame = function(button)
            button:SetSize(cellSize, cellSize)
            button:SetMouseClickEnabled(false)
            button:EnableMouseMotion(false)
        end,
    })
    container:SetUnit(effect.unit)
    container:SetEnabled(true)

    -- An empty group leaves the clip over the icon. A matching aura moves it
    -- one cell to the right. Only the client handles the combat aura data.
    local clip = CreateFrame("Frame", nil, cell, layoutTemplate)
    clip:SetClipsChildren(true)
    clip:SetSize(cellSize, cellSize)
    clip:SetPoint("TOPLEFT", container, "TOPRIGHT")
    local texture = C_Spell.GetSpellTexture(effect.ranks[1])
    local _, livePulse = createArt(clip, cell, texture)
    local preview, previewPulse = createArt(anchor, anchor, texture)
    preview:Hide()

    local function setSize(percent)
        layout.size = math.max(minSize, math.min(maxSize, percent))
        local scale = layout.size / 100
        anchor:SetSize(cellSize * scale, cellSize * scale)
        cell:SetScale(scale)
        preview:SetScale(scale)
    end
    setSize(layout.size or 100)
    anchor:SetPoint("CENTER", UIParent, "CENTER", layout.x or (index - 2) * cellSize, layout.y or 110)
    anchor:RegisterForDrag("LeftButton")
    anchor:SetScript("OnDragStart", function()
        effect.dragging = true
        anchor:StartMoving()
    end)
    anchor:SetScript("OnDragStop", function() finishDrag(effect) end)
    anchor:EnableMouse(false)
    anchor:EnableMouseWheel(false)
    effect.anchor = anchor
    effect.layout = layout
    effect.preview = preview
    effect.previewPulse = previewPulse
    effect.livePulse = livePulse
    effect.setSize = setSize
    effect.cell = cell
    effect.container = container
end

local events = CreateFrame("Frame")
local inCombat
local watchingTarget, targetDead = false, false
local function refresh(targetChanged)
    local active = inCombat and not UnitIsDeadOrGhost("player")
    local trackTarget = active and (db.demo or db.clap)
    if trackTarget ~= watchingTarget then
        watchingTarget = trackTarget
        if trackTarget then
            events:RegisterUnitEvent("UNIT_HEALTH", "target")
        else
            events:UnregisterEvent("UNIT_HEALTH")
        end
    end
    targetDead = trackTarget and UnitIsDeadOrGhost("target")
    local hostile = trackTarget and not targetDead and UnitCanAttack("player", "target")
    for _, effect in ipairs(effects) do
        local show = active and db[effect.key] and (effect.unit == "player" or hostile)
        if show and targetChanged and effect.unit == "target" and effect.cell:IsShown() then
            effect.container:UpdateAllAuras()
        end
        effect.cell:SetShown(show)
        setPulsing(effect.livePulse, show and db.pulse)
    end
end

local function report(effect)
    print(("DredShouts – %s: %s (/dredshouts %s)"):format(
        effect.name, db[effect.key] and "an" or "aus", effect.key))
end

local function startEditing()
    if inCombat then
        print("DredShouts – Du kannst die Symbole außerhalb des Kampfes bearbeiten.")
        return
    end
    if SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    setEditing(true)
    print("DredShouts – Ziehe ein Symbol mit der linken Maustaste. Das Mausrad ändert seine Größe.")
end

local function createOptions()
    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("DredShouts")
    local sizes = Settings.CreateSliderOptions(minSize, maxSize, sizeStep)
    sizes:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
        return ("%d %%"):format(value)
    end)
    for _, effect in ipairs(effects) do
        local id = "DredShouts_" .. effect.key
        effect.tracking = Settings.RegisterProxySetting(category, id, Settings.VarType.Boolean,
            effect.name, true, function() return db[effect.key] end, function(enabled)
                db[effect.key] = enabled
                refresh()
            end)
        local unit = effect.unit == "player" and "dir" or "deinem Ziel"
        Settings.CreateCheckbox(category, effect.tracking,
            ("Symbol anzeigen, wenn %s im Kampf auf %s fehlt."):format(effect.name, unit))
        local size = Settings.RegisterProxySetting(category, id .. "_size", Settings.VarType.Number,
            "Symbolgröße – " .. effect.name, 100, function() return effect.layout.size end, effect.setSize)
        Settings.CreateSlider(category, size, sizes)
        effect.anchor:SetScript("OnMouseWheel", function(_, delta)
            size:SetValue(math.max(minSize, math.min(maxSize, effect.layout.size + sizeStep * delta)))
        end)
    end
    local pulseSetting = Settings.RegisterProxySetting(category, "DredShouts_pulse", Settings.VarType.Boolean,
        "Rand pulsieren lassen", true, function() return db.pulse end, function(enabled)
            db.pulse = enabled
            refresh()
            for _, effect in ipairs(effects) do
                setPulsing(effect.previewPulse, editing and enabled)
            end
        end)
    Settings.CreateCheckbox(category, pulseSetting, "Der goldene Rand wird sanft heller und dunkler.")
    layout:AddInitializer(CreateSettingsButtonInitializer("Position", "Symbole positionieren", startEditing,
        "Alle drei Symbole außerhalb des Kampfes mit der Maus verschieben.", true))
    Settings.RegisterAddOnCategory(category)

    doneButton = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
    doneButton:SetSize(190, 28)
    doneButton:SetPoint("TOP", UIParent, "TOP", 0, -40)
    doneButton:SetFrameStrata("DIALOG")
    doneButton:SetText("Positionierung beenden")
    doneButton:SetScript("OnClick", function() setEditing(false) end)
    doneButton:Hide()
end

events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event)
    if event == "UNIT_HEALTH" and UnitIsDeadOrGhost("target") == targetDead then return end
    if event == "PLAYER_LOGIN" then
        DredShoutsDB = DredShoutsDB or {}
        db = DredShoutsDB
        if db.pulse == nil then db.pulse = true end
        db.layouts = db.layouts or {}
        for index, effect in ipairs(effects) do
            if db[effect.key] == nil then db[effect.key] = true end
            db.layouts[effect.key] = db.layouts[effect.key] or {}
            createIndicator(effect, index, db.layouts[effect.key])
        end
        createOptions()
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        events:RegisterEvent("PLAYER_TARGET_CHANGED")
        events:RegisterEvent("PLAYER_DEAD")
        events:RegisterEvent("PLAYER_ALIVE")
        events:RegisterEvent("PLAYER_UNGHOST")
        events:RegisterUnitEvent("UNIT_FLAGS", "target", "player")
        events:RegisterUnitEvent("UNIT_FACTION", "target", "player")
    end
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_DEAD" then
        inCombat = false
    elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LOGIN"
        or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        inCombat = UnitAffectingCombat("player")
    end
    if inCombat and editing then setEditing(false) end
    refresh(event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD")
end)

SLASH_DREDSHOUTS1 = "/dredshouts"
SlashCmdList.DREDSHOUTS = function(input)
    local command = strtrim(input):lower()
    if command == "" then
        if editing then setEditing(false) end
        Settings.OpenToCategory(category:GetID())
        return
    end
    if command == "edit" then
        if editing then
            setEditing(false)
        else
            startEditing()
        end
        return
    end
    for _, effect in ipairs(effects) do
        if command == effect.key then
            effect.tracking:SetValue(not db[effect.key])
            report(effect)
            return
        end
    end
    print("DredShouts – /dredshouts öffnet die Optionen. /dredshouts edit startet die Positionierung.")
    print("DredShouts – Gib den Befehl neben einem Effekt ein, um ihn umzuschalten.")
    for _, effect in ipairs(effects) do report(effect) end
end
