-- Nebula Hub v18.9 - Midnight Nebula Edition
-- Feature: Auto Restock Booth + Auto Claim Booth + Anti AFK + Auto Trade
-- Authority: iPowfu | Channel: Nebula Hub

local RunService = game:GetService("RunService")
local cloneref = (cloneref or table.clone or function(i) return i end)
local ReplicatedStorage = cloneref(game:GetService("ReplicatedStorage"))
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local VIM = game:GetService("VirtualInputManager")
local VirtualUser = game:GetService("VirtualUser")

local WindUI
do
    local ok, result = pcall(function()
        return require(game:GetService("ProjectResources"):WaitForChild("Init"))
    end)
    if ok then
        WindUI = result
    else
        local success, res = pcall(function()
            if cloneref(RunService):IsStudio() then
                return require(cloneref(ReplicatedStorage:WaitForChild("WindUI"):WaitForChild("Init")))
            else
                return loadstring(game:HttpGet("https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"))()
            end
        end)
        if success then
            WindUI = res
        end
    end
end

if not WindUI then
    warn("Nebula Hub: Gagal memuat WindUI!")
    return
end

local lp = Players.LocalPlayer
local InviteCode = "dyt7dd55Ct"

local BLOCK_RARITIES = {
    "Common", "Uncommon", "Rare", "Epic", "Legendary",
    "Mythical", "Cosmic", "Secret", "Celestial", "Divine", "Infinity",
    "Radioactive", "UFO", "Money", "Arcade", "Valentines", "Volcanic", "Sugar Rush", "Admin",
}

local ITEM_RARITIES = {
    "All",
    "Common", "Uncommon", "Rare", "Epic", "Legendary",
    "Mythical", "Cosmic", "Secret", "Celestial", "Divine", "Infinity",
    "Radioactive", "UFO", "Money", "Arcade", "Valentines", "Volcanic", "Sugar Rush", "Admin",
    "Unknown",
}

local SETTINGS_FILE = "NebulaHub_Settings.json"
local SCAN_FILE = "NebulaHub_ScanCache.json"
local LEGACY_RUNTIME_KEYS = {
    AutoRestockEnabled = true,
    AutoClaimEnabled = true,
    AntiAfkEnabled = true,
}

local runtime = {
    AutoRestock = false,
    AutoClaim = false,
    AntiAfk = false,
    TradeBusy = false,
    RestockThread = nil,
    ClaimLoopThread = nil,
    AntiAfkThread = nil,
    IdledConn = nil,
    Window = nil,
}

local function CancelTask(thread)
    if thread then
        pcall(function()
            task.cancel(thread)
        end)
    end
end

local function LoadSettings()
    local d = {
        SellType = "Semua",
        FilterRarity = { "All" },
        FilterAnomali = { "All" },
        FilterMutation = { "All" },
        FilterLevelMin = 0,
        FilterLevelMax = 9999,
        StockAmount = 100,
        StockPrice = 100,
        RestockDelay = 0.2,
        RestockRules = {},
        _LegacyRestockMigration = false,
        ClaimDelay = 0.5,
        ClaimInterval = 3,
        TradeSellType = "Semua",
        TradeRarity = { "All" },
        TradeAnomali = { "All" },
        TradeMutation = { "All" },
        TradeLevelMin = 0,
        TradeLevelMax = 9999,
        TradeSlotCount = 1,
        TradeWaitAccept = 5,
        TradeWaitAfterAcc = 2,
        TradeSendDelay = 0.5,
    }
    if isfile and isfile(SETTINGS_FILE) then
        pcall(function()
            local decoded = HttpService:JSONDecode(readfile(SETTINGS_FILE))
            d._LegacyRestockMigration = decoded.RestockRules == nil
            for k, v in pairs(decoded) do
                if not LEGACY_RUNTIME_KEYS[k] then
                    d[k] = v
                end
            end
        end)
    end
    if type(d.RestockRules) ~= "table" then
        d.RestockRules = {}
    end
    return d
end

local function SaveSettings(cfg)
    pcall(function()
        local payload = {}
        for k, v in pairs(cfg) do
            if not LEGACY_RUNTIME_KEYS[k] and tostring(k):sub(1, 1) ~= "_" then
                payload[k] = v
            end
        end
        writefile(SETTINGS_FILE, HttpService:JSONEncode(payload))
    end)
end

local function SaveScanCache(names)
    pcall(function()
        writefile(SCAN_FILE, HttpService:JSONEncode({ anomalis = names }))
    end)
end

local function LoadScanCache()
    if isfile and isfile(SCAN_FILE) then
        local ok, r = pcall(function()
            return HttpService:JSONDecode(readfile(SCAN_FILE))
        end)
        if ok and r and r.anomalis then
            return r.anomalis
        end
    end
    return {}
end

local ListRemote, ClaimRemote

local function GetListRemote()
    if ListRemote then
        return ListRemote
    end
    pcall(function()
        ListRemote = ReplicatedStorage
            :WaitForChild("Shared"):WaitForChild("Remotes")
            :WaitForChild("Networking"):WaitForChild("RF/ListBoothOffering")
    end)
    return ListRemote
end

local function GetClaimRemote()
    if ClaimRemote then
        return ClaimRemote
    end
    pcall(function()
        ClaimRemote = ReplicatedStorage
            :WaitForChild("Shared"):WaitForChild("Remotes")
            :WaitForChild("Networking"):WaitForChild("RF/ClaimBooth")
    end)
    return ClaimRemote
end

local function StopAntiAfk()
    runtime.AntiAfk = false
    if runtime.IdledConn then
        pcall(function()
            runtime.IdledConn:Disconnect()
        end)
        runtime.IdledConn = nil
    end
    CancelTask(runtime.AntiAfkThread)
    runtime.AntiAfkThread = nil
end

local function StartAntiAfk()
    if runtime.AntiAfk then
        return
    end
    StopAntiAfk()
    runtime.AntiAfk = true

    runtime.IdledConn = lp.Idled:Connect(function()
        if not runtime.AntiAfk then
            return
        end
        pcall(function()
            VirtualUser:Button2Down(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
            task.wait(0.1)
            VirtualUser:Button2Up(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
        end)
    end)

    runtime.AntiAfkThread = task.spawn(function()
        while runtime.AntiAfk do
            task.wait(55)
            if not runtime.AntiAfk then
                break
            end
            pcall(function()
                local char = lp.Character
                if char then
                    local hum = char:FindFirstChildOfClass("Humanoid")
                    if hum and hum:GetState() ~= Enum.HumanoidStateType.Dead then
                        hum:ChangeState(Enum.HumanoidStateType.Jumping)
                    end
                end
                VirtualUser:Button2Down(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
                task.wait(0.05)
                VirtualUser:Button2Up(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
                pcall(function()
                    VIM:SendKeyEvent(true, Enum.KeyCode.W, false, game)
                    task.wait(0.05)
                    VIM:SendKeyEvent(false, Enum.KeyCode.W, false, game)
                end)
            end)
        end
    end)
end

local function StopRestockLoop()
    runtime.AutoRestock = false
    CancelTask(runtime.RestockThread)
    runtime.RestockThread = nil
end

local function StopClaimLoop()
    runtime.AutoClaim = false
    CancelTask(runtime.ClaimLoopThread)
    runtime.ClaimLoopThread = nil
end

local function StopAllRuntimeLoops()
    StopRestockLoop()
    StopClaimLoop()
    StopAntiAfk()
    runtime.TradeBusy = false
end

local function DestroyCurrentWindow()
    if runtime.Window then
        pcall(function()
            runtime.Window:Destroy()
        end)
        runtime.Window = nil
    end
end

local function ReadFirstStringAttribute(item, names)
    for _, attrName in ipairs(names) do
        local value = item:GetAttribute(attrName)
        if type(value) == "string" and value ~= "" then
            return value
        end
    end
    return nil
end

local function ReadFirstNumberAttribute(item, names, fallback)
    for _, attrName in ipairs(names) do
        local value = tonumber(item:GetAttribute(attrName))
        if value then
            return value
        end
    end
    return fallback
end

local function EnsureSelectionList(value, defaultValue)
    if type(value) == "table" then
        local list = {}
        for _, entry in ipairs(value) do
            if type(entry) == "string" and entry ~= "" then
                table.insert(list, entry)
            end
        end
        if #list > 0 then
            return list
        end
    elseif type(value) == "string" and value ~= "" then
        return { value }
    end
    return { defaultValue }
end

local function SelectionContains(selection, value)
    if type(value) ~= "string" then
        return false
    end

    local loweredValue = string.lower(value)
    for _, selected in ipairs(EnsureSelectionList(selection, "All")) do
        if string.lower(selected) == "all" or string.lower(selected) == loweredValue then
            return true
        end
    end
    return false
end

local function FilterSelectionToValid(selection, validValues, defaultValue)
    local validLookup = {}
    for _, entry in ipairs(validValues) do
        validLookup[string.lower(entry)] = entry
    end

    local result = {}
    local seen = {}
    for _, entry in ipairs(EnsureSelectionList(selection, defaultValue)) do
        local normalized = validLookup[string.lower(entry)]
        if normalized and not seen[normalized] then
            seen[normalized] = true
            table.insert(result, normalized)
        end
    end

    if #result == 0 then
        return { defaultValue }
    end
    return result
end

local function SelectionSummary(selection)
    local list = EnsureSelectionList(selection, "All")
    if #list == 1 then
        return list[1]
    end
    return tostring(#list) .. " pilihan"
end

local function CloneArray(values)
    local result = {}
    for _, value in ipairs(values or {}) do
        table.insert(result, value)
    end
    return result
end

local function NormalizeRestockRule(rule, anomalyValues, mutationValues)
    local normalized = {
        SellType = (rule and rule.SellType) or "Semua",
        FilterRarity = FilterSelectionToValid(rule and rule.FilterRarity or { "All" }, ITEM_RARITIES, "All"),
        FilterAnomali = FilterSelectionToValid(rule and rule.FilterAnomali or { "All" }, anomalyValues, "All"),
        FilterMutation = FilterSelectionToValid(rule and rule.FilterMutation or { "All" }, mutationValues, "All"),
        FilterLevelMin = tonumber(rule and rule.FilterLevelMin) or 0,
        FilterLevelMax = tonumber(rule and rule.FilterLevelMax) or 9999,
        StockAmount = tonumber(rule and rule.StockAmount) or 100,
        StockPrice = tonumber(rule and rule.StockPrice) or 100,
    }

    if normalized.FilterLevelMax < normalized.FilterLevelMin then
        normalized.FilterLevelMax = normalized.FilterLevelMin
    end
    if normalized.StockAmount < 1 then
        normalized.StockAmount = 1
    end
    if normalized.StockPrice < 0 then
        normalized.StockPrice = 0
    end

    return normalized
end

local function RuleSummary(rule)
    local sellType = rule.SellType or "Semua"
    local rarity = SelectionSummary(rule.FilterRarity or { "All" })
    local anomaly = SelectionSummary(rule.FilterAnomali or { "All" })
    return sellType .. " | rarity: " .. rarity .. " | anomali: " .. anomaly
        .. " | lv " .. tostring(rule.FilterLevelMin) .. "-" .. tostring(rule.FilterLevelMax)
        .. " | qty " .. tostring(rule.StockAmount) .. " | price " .. tostring(rule.StockPrice)
end

local function CollectInventoryContainers()
    local containers = {}
    local seen = {}

    local function add(container)
        if container and not seen[container] then
            seen[container] = true
            table.insert(containers, container)
        end
    end

    add(lp:FindFirstChild("Backpack") or lp.Backpack)
    add(lp.Character)
    add(lp:FindFirstChild("StarterGear"))

    pcall(function()
        local main = lp:FindFirstChild("main")
        if main then
            add(main:FindFirstChild("Inventory"))
            add(main:FindFirstChild("Backpack"))
            add(main:FindFirstChild("Items"))
        end
    end)

    return containers
end

local function GuessInventoryItemType(item, displayName)
    local luckyType = ReadFirstStringAttribute(item, {
        "LuckyBlockType", "BlockRarity", "Rarity", "Tier",
    })
    local brainrotName = ReadFirstStringAttribute(item, {
        "BrainrotName", "AnomaliName", "AnomalyName", "Anomaly",
        "Anomali", "PetName", "UnitName", "Brainrot",
    })

    if luckyType then
        return "Block", luckyType
    end
    if brainrotName then
        return "Anomali", brainrotName
    end

    local lowerName = string.lower(displayName or item.Name or "")
    if lowerName:find("brainrot", 1, true) or lowerName:find("anom", 1, true) then
        return "Anomali", displayName or item.Name
    end

    return nil, nil
end

local function ReadItemRarity(item, itemType, fallback)
    if itemType == "Block" then
        return ReadFirstStringAttribute(item, {
            "LuckyBlockType", "BlockRarity", "Rarity", "Tier",
        }) or fallback
    end

    if itemType == "Anomali" then
        return ReadFirstStringAttribute(item, {
            "BrainrotRarity", "AnomaliRarity", "AnomalyRarity", "Rarity", "Tier",
        }) or fallback or "Unknown"
    end

    return fallback
end

local function ItemMatchesFilters(item, sellType, raritySelection, anomalySelection, mutationSelection, levelMin, levelMax)
    local typeMatch = sellType == "Semua" or item.itemType == sellType
    if not typeMatch then
        return false
    end

    local rarityMatch = SelectionContains(raritySelection, item.rarity or "Unknown")
    local mutationMatch = SelectionContains(mutationSelection, item.mutation or "None")
    local levelMatch = item.level >= levelMin and item.level <= levelMax
    local anomalyMatch = item.itemType ~= "Anomali" or SelectionContains(anomalySelection, item.brainrotName)

    return rarityMatch and mutationMatch and levelMatch and anomalyMatch
end

local function ScanInventory()
    local blocks, anomals = {}, {}
    local seenItems = {}
    pcall(function()
        for _, container in ipairs(CollectInventoryContainers()) do
            for _, item in ipairs(container:GetChildren()) do
                if not seenItems[item] then
                    seenItems[item] = true

                    local displayName = ReadFirstStringAttribute(item, {
                        "DisplayName", "ItemName", "Name", "PetName",
                    }) or item.Name
                    local mutation = ReadFirstStringAttribute(item, {
                        "Mutation", "MutationName", "Mutasi",
                    }) or "None"
                    local level = ReadFirstNumberAttribute(item, {
                        "Level", "ItemLevel", "PetLevel",
                    }, 0)
                    local itemType, value = GuessInventoryItemType(item, displayName)

                    if itemType == "Block" then
                        table.insert(blocks, {
                            id = item.Name,
                            itemType = "Block",
                            displayName = displayName,
                            rarity = ReadItemRarity(item, "Block", value),
                            mutation = mutation,
                            level = level,
                        })
                    elseif itemType == "Anomali" then
                        table.insert(anomals, {
                            id = item.Name,
                            itemType = "Anomali",
                            brainrotName = value,
                            displayName = displayName,
                            rarity = ReadItemRarity(item, "Anomali", "Unknown"),
                            mutation = mutation,
                            level = level,
                        })
                    end
                end
            end
        end
    end)
    return blocks, anomals
end

local function GetUniqueAnomaliNames(anomals)
    local seen, list = {}, {}
    for _, item in ipairs(anomals) do
        if not seen[item.brainrotName] then
            seen[item.brainrotName] = true
            table.insert(list, item.brainrotName)
        end
    end
    table.sort(list)
    table.insert(list, 1, "All")
    return list
end

local function RestockItem(item, rule, counters)
    local remote = GetListRemote()
    if not remote then
        return false
    end
    local ok, result = pcall(function()
        return remote:InvokeServer(item.id, rule.StockPrice, rule.StockAmount)
    end)
    if not ok then
        counters.rejected = (counters.rejected or 0) + 1
        return false
    end
    if result == true then
        counters.restock = counters.restock + 1
        return true
    end
    counters.rejected = (counters.rejected or 0) + 1
    return false
end

local function GetAllBooths()
    local booths = {}
    pcall(function()
        local f = workspace:FindFirstChild("GameObjects") and workspace.GameObjects:FindFirstChild("Booths")
        if not f then
            return
        end
        for _, b in ipairs(f:GetChildren()) do
            table.insert(booths, b)
        end
    end)
    return booths
end

local function TeleportToBooth(booth)
    pcall(function()
        local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
        if not hrp then
            return
        end
        local cf = booth.PrimaryPart and booth.PrimaryPart.CFrame or booth:GetPivot()
        hrp.CFrame = cf * CFrame.new(0, 5, 0)
    end)
end

local function TryClaimBooth(booth)
    local remote = GetClaimRemote()
    if not remote then
        return false
    end
    local ok, result = pcall(function()
        return remote:InvokeServer(booth.Name, false)
    end)
    if not ok then
        return false
    end
    if result == true then
        return true
    end
    if type(result) == "table" and result[1] == true then
        return true
    end
    return false
end

local TradeRemote, TradeSlotRemote, TradeReadyRemote

local function GetTradeRemote()
    if TradeRemote then
        return TradeRemote
    end
    pcall(function()
        TradeRemote = ReplicatedStorage
            :WaitForChild("Shared"):WaitForChild("Remotes")
            :WaitForChild("Networking"):WaitForChild("RF/TradeSendTrade")
    end)
    return TradeRemote
end

local function GetTradeSlotRemote()
    if TradeSlotRemote then
        return TradeSlotRemote
    end
    pcall(function()
        TradeSlotRemote = ReplicatedStorage
            :WaitForChild("Shared"):WaitForChild("Remotes")
            :WaitForChild("Networking"):WaitForChild("RF/TradeSetSlotOffer")
    end)
    return TradeSlotRemote
end

local function GetTradeReadyRemote()
    if TradeReadyRemote then
        return TradeReadyRemote
    end
    pcall(function()
        TradeReadyRemote = ReplicatedStorage
            :WaitForChild("Shared"):WaitForChild("Remotes")
            :WaitForChild("Networking"):WaitForChild("RE/Trading/TradeReadyTrade")
    end)
    return TradeReadyRemote
end

local function GetMutationList()
    local list = {}
    pcall(function()
        local folder = ReplicatedStorage:WaitForChild("Assets", 3):WaitForChild("Mutations", 3)
        for _, m in ipairs(folder:GetChildren()) do
            if m:IsA("Folder") then
                for _, sub in ipairs(m:GetChildren()) do
                    table.insert(list, sub.Name)
                end
            else
                table.insert(list, m.Name)
            end
        end
    end)
    table.sort(list)
    table.insert(list, 1, "None")
    table.insert(list, 1, "All")
    return list
end

local function GetServerPlayers()
    local list = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= lp then
            table.insert(list, p.Name)
        end
    end
    if #list == 0 then
        table.insert(list, "(Tidak ada player lain)")
    end
    return list
end

local BuildUI

local function RebuildUI()
    StopAllRuntimeLoops()
    DestroyCurrentWindow()
    task.wait(0.3)
    BuildUI()
end

BuildUI = function()
    local cfg = LoadSettings()
    local scanCache = LoadScanCache()
    local anomaliValues = #scanCache > 0 and scanCache or { "All" }
    if anomaliValues[1] ~= "All" then
        table.insert(anomaliValues, 1, "All")
    end
    cfg.FilterRarity = FilterSelectionToValid(cfg.FilterRarity, ITEM_RARITIES, "All")
    cfg.FilterAnomali = FilterSelectionToValid(cfg.FilterAnomali, anomaliValues, "All")
    cfg.FilterMutation = EnsureSelectionList(cfg.FilterMutation, "All")

    local counters = { restock = 0, rejected = 0, claimCount = 0, claimedId = "-" }
    local Window = WindUI:CreateWindow({
        Title = "Nebula Hub           ",
        Folder = "nebula_configs",
        Icon = "solar:planet-2-bold-duotone",
        IconColor = Color3.fromHex("#BB86FC"),
        NewElements = true,
        AccentColor = Color3.fromHex("#6200EE"),
        HideSearchBar = false,
        OpenButton = {
            Title = "NEBULA",
            CornerRadius = UDim.new(0, 8),
            StrokeThickness = 2,
            Enabled = true,
            Draggable = true,
            OnlyMobile = false,
            Scale = 0.6,
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
                ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
                ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
            }),
        },
        Topbar = { Height = 52, ButtonsType = "Mac" },
    })
    runtime.Window = Window

    Window:Tag({ Title = " iPowfu ", Icon = "solar:shield-user-bold", Color = Color3.fromHex("#03DAC6"), Border = true })
    Window:Tag({ Title = " V18.9 ", Icon = "solar:star-fall-bold", Color = Color3.fromHex("#CF6679"), Border = true })

    local Tab = Window:Tab({ Title = "Restock Booth", Icon = "solar:shop-bold", Border = true })
    Window:Divider()

    Tab:Section({ Title = "Step 1 - Scan Inventory" })
    if #scanCache > 1 then
        Tab:Paragraph({ Title = "Cache tersedia", Desc = tostring(#scanCache - 1) .. " jenis anomali." })
    else
        Tab:Paragraph({ Title = "Belum di-scan", Desc = "Klik Scan untuk deteksi item." })
    end

    Tab:Button({
        Title = "Scan Inventory",
        Desc = "Scan backpack lalu rebuild UI otomatis",
        Icon = "solar:magnifer-bold",
        Color = Color3.fromHex("#03DAC6"),
        Callback = function()
            task.spawn(function()
                local blocks, anomals = ScanInventory()
                local uniqueNames = GetUniqueAnomaliNames(anomals)
                SaveScanCache(uniqueNames)
                WindUI:Notify({
                    Title = "Scan Selesai",
                    Content = "Block: " .. #blocks .. " | Anomali: " .. #anomals .. " (" .. (#uniqueNames - 1) .. " jenis). Runtime auto di-reset, rebuild dalam 2s...",
                    Duration = 4,
                })
                task.wait(2)
                RebuildUI()
            end)
        end,
    })

    Tab:Section({ Title = "Step 2 - Filter" })
    Tab:Dropdown({
        Title = "Tipe Item", Desc = "Pilih Block, Anomali, atau Semua", Icon = "solar:sort-by-time-bold", Value = cfg.SellType,
        Values = { "Semua", "Block", "Anomali" }, Multi = false, AllowNone = false,
        Callback = function(v) cfg.SellType = v; SaveSettings(cfg) end,
    })
    Tab:Dropdown({
        Title = "Rarity Item", Desc = "Rarity item yang akan di-list", Icon = "solar:diploma-bold", Value = cfg.FilterRarity,
        Values = ITEM_RARITIES, Multi = true, AllowNone = false,
        Callback = function(v) cfg.FilterRarity = FilterSelectionToValid(v, ITEM_RARITIES, "All"); SaveSettings(cfg) end,
    })
    Tab:Dropdown({
        Title = "Jenis Anomali", Desc = "Pilih anomali (All = semua jenis)", Icon = "solar:ufo-bold", Value = cfg.FilterAnomali,
        Values = anomaliValues, Multi = true, AllowNone = false,
        Callback = function(v) cfg.FilterAnomali = FilterSelectionToValid(v, anomaliValues, "All"); SaveSettings(cfg) end,
    })

    local restockMutList = { "All", "None" }
    pcall(function()
        local folder = ReplicatedStorage:WaitForChild("Assets", 3):WaitForChild("Mutations", 3)
        local names = {}
        for _, m in ipairs(folder:GetChildren()) do
            if m:IsA("Folder") then
                for _, sub in ipairs(m:GetChildren()) do
                    table.insert(names, sub.Name)
                end
            else
                table.insert(names, m.Name)
            end
        end
        table.sort(names)
        for _, n in ipairs(names) do
            table.insert(restockMutList, n)
        end
    end)

    cfg.FilterMutation = FilterSelectionToValid(cfg.FilterMutation, restockMutList, "All")
    local normalizedRules = {}
    for _, rule in ipairs(cfg.RestockRules) do
        table.insert(normalizedRules, NormalizeRestockRule(rule, anomaliValues, restockMutList))
    end
    if #normalizedRules == 0 and cfg._LegacyRestockMigration then
        table.insert(normalizedRules, NormalizeRestockRule({
            SellType = cfg.SellType,
            FilterRarity = cfg.FilterRarity,
            FilterAnomali = cfg.FilterAnomali,
            FilterMutation = cfg.FilterMutation,
            FilterLevelMin = cfg.FilterLevelMin,
            FilterLevelMax = cfg.FilterLevelMax,
            StockAmount = cfg.StockAmount,
            StockPrice = cfg.StockPrice,
        }, anomaliValues, restockMutList))
        cfg._LegacyRestockMigration = false
    end
    cfg.RestockRules = normalizedRules
    if not cfg._LegacyRestockMigration and #cfg.RestockRules > 0 then
        SaveSettings(cfg)
    end

    Tab:Dropdown({
        Title = "Mutation", Desc = "Filter mutation item (All = semua, None = tanpa mutation)", Icon = "solar:atom-bold", Value = cfg.FilterMutation,
        Values = restockMutList, Multi = true, AllowNone = false,
        Callback = function(v) cfg.FilterMutation = FilterSelectionToValid(v, restockMutList, "All"); SaveSettings(cfg) end,
    })
    Tab:Input({
        Title = "Level Minimum", Desc = "Hanya restock item level >= nilai ini (0 = semua)", Icon = "solar:arrow-up-bold", Placeholder = tostring(cfg.FilterLevelMin),
        Callback = function(v) local n = tonumber(v) if n and n >= 0 then cfg.FilterLevelMin = math.floor(n); SaveSettings(cfg) end end,
    })
    Tab:Input({
        Title = "Level Maksimum", Desc = "Hanya restock item level <= nilai ini (9999 = semua)", Icon = "solar:arrow-down-bold", Placeholder = tostring(cfg.FilterLevelMax),
        Callback = function(v) local n = tonumber(v) if n and n >= 0 then cfg.FilterLevelMax = math.floor(n); SaveSettings(cfg) end end,
    })

    Tab:Section({ Title = "Step 3 - Rule Builder" })
    Tab:Input({
        Title = "Jumlah (QTY)", Desc = "Jumlah item per listing", Icon = "solar:hashtag-bold", Placeholder = tostring(cfg.StockAmount),
        Callback = function(v) local n = tonumber(v) if n and n > 0 then cfg.StockAmount = n; SaveSettings(cfg) end end,
    })
    Tab:Input({
        Title = "Harga Per Item", Desc = "Harga jual per item", Icon = "solar:tag-price-bold", Placeholder = tostring(cfg.StockPrice),
        Callback = function(v) local n = tonumber(v) if n and n >= 0 then cfg.StockPrice = n; SaveSettings(cfg) end end,
    })
    Tab:Input({
        Title = "Delay Restock (detik)", Desc = "Jeda antar item - min: 0.05s", Icon = "solar:clock-circle-bold", Placeholder = tostring(cfg.RestockDelay),
        Callback = function(v) local n = tonumber(v) if n and n >= 0.05 then cfg.RestockDelay = n; SaveSettings(cfg) end end,
    })

    Tab:Button({
        Title = "Tambah Rule Listing",
        Desc = "Simpan filter di atas sebagai 1 rule auto restock",
        Icon = "solar:add-square-bold",
        Color = Color3.fromHex("#03DAC6"),
        Callback = function()
            local newRule = NormalizeRestockRule({
                SellType = cfg.SellType,
                FilterRarity = CloneArray(cfg.FilterRarity),
                FilterAnomali = CloneArray(cfg.FilterAnomali),
                FilterMutation = CloneArray(cfg.FilterMutation),
                FilterLevelMin = cfg.FilterLevelMin,
                FilterLevelMax = cfg.FilterLevelMax,
                StockAmount = cfg.StockAmount,
                StockPrice = cfg.StockPrice,
            }, anomaliValues, restockMutList)
            table.insert(cfg.RestockRules, newRule)
            SaveSettings(cfg)
            WindUI:Notify({ Title = "Rule Ditambahkan", Content = RuleSummary(newRule), Duration = 4 })
            task.spawn(function()
                task.wait(0.2)
                RebuildUI()
            end)
        end,
    })

    if #cfg.RestockRules == 0 then
        Tab:Paragraph({
            Title = "Belum ada rule",
            Desc = "Atur filter di atas, lalu klik Tambah Rule Listing.",
        })
    else
        Tab:Section({ Title = "Daftar Rule" })
        for index, rule in ipairs(cfg.RestockRules) do
            local label = "Rule " .. index
            Tab:Paragraph({
                Title = label,
                Desc = RuleSummary(rule),
            })
            Tab:Button({
                Title = label .. " - Load ke Editor",
                Desc = "Isi editor atas pakai rule ini",
                Icon = "solar:download-minimalistic-bold",
                Color = Color3.fromHex("#BB86FC"),
                Callback = function()
                    cfg.SellType = rule.SellType
                    cfg.FilterRarity = CloneArray(rule.FilterRarity)
                    cfg.FilterAnomali = CloneArray(rule.FilterAnomali)
                    cfg.FilterMutation = CloneArray(rule.FilterMutation)
                    cfg.FilterLevelMin = rule.FilterLevelMin
                    cfg.FilterLevelMax = rule.FilterLevelMax
                    cfg.StockAmount = rule.StockAmount
                    cfg.StockPrice = rule.StockPrice
                    SaveSettings(cfg)
                    WindUI:Notify({ Title = "Rule Dimuat", Content = label .. " dimuat ke editor. UI rebuild...", Duration = 3 })
                    task.spawn(function()
                        task.wait(0.2)
                        RebuildUI()
                    end)
                end,
            })
            Tab:Button({
                Title = label .. " - Hapus",
                Desc = "Hapus rule ini dari auto restock",
                Icon = "solar:trash-bin-trash-bold",
                Color = Color3.fromHex("#CF6679"),
                Callback = function()
                    table.remove(cfg.RestockRules, index)
                    SaveSettings(cfg)
                    WindUI:Notify({ Title = "Rule Dihapus", Content = label .. " dihapus. UI rebuild...", Duration = 3 })
                    task.spawn(function()
                        task.wait(0.2)
                        RebuildUI()
                    end)
                end,
            })
        end
    end

    Tab:Section({ Title = "Step 4 - Jalankan" })
    Tab:Toggle({
        Title = "Auto Restock Loop",
        Desc = "Restock terus-menerus sesuai filter",
        Icon = "solar:refresh-bold",
        Value = false,
        Callback = function(v)
            if v then
                if runtime.AutoRestock then
                    return
                end
                if #cfg.RestockRules == 0 then
                    WindUI:Notify({ Title = "Auto Restock", Content = "Tambahkan minimal 1 rule listing dulu.", Duration = 4 })
                    return
                end
                StopRestockLoop()
                runtime.AutoRestock = true
                counters.restock = 0
                counters.rejected = 0
                WindUI:Notify({ Title = "Auto Restock Aktif", Content = tostring(#cfg.RestockRules) .. " rule listing aktif.", Duration = 3 })
                runtime.RestockThread = task.spawn(function()
                    while runtime.AutoRestock do
                        local blocks, anomals = ScanInventory()
                        local inventoryItems = {}
                        for _, item in ipairs(blocks) do
                            table.insert(inventoryItems, item)
                        end
                        for _, item in ipairs(anomals) do
                            table.insert(inventoryItems, item)
                        end

                        if #inventoryItems == 0 then
                            task.wait(2)
                        else
                            local consReject = 0
                            local usedIds = {}
                            for _, rule in ipairs(cfg.RestockRules) do
                                if not runtime.AutoRestock then
                                    break
                                end
                                for _, item in ipairs(inventoryItems) do
                                    if not runtime.AutoRestock then
                                        break
                                    end
                                    local uniqueId = (item.itemType or "?") .. "::" .. tostring(item.id)
                                    if not usedIds[uniqueId] and ItemMatchesFilters(item, rule.SellType, rule.FilterRarity, rule.FilterAnomali, rule.FilterMutation, rule.FilterLevelMin, rule.FilterLevelMax) then
                                        local ok = RestockItem(item, rule, counters)
                                        if ok then
                                            usedIds[uniqueId] = true
                                            consReject = 0
                                        else
                                            consReject = consReject + 1
                                            if consReject >= 5 then
                                                break
                                            end
                                        end
                                        task.wait(cfg.RestockDelay)
                                    end
                                end
                                if consReject >= 5 then
                                    break
                                end
                            end
                            task.wait(1)
                        end
                    end
                    runtime.RestockThread = nil
                end)
            else
                StopRestockLoop()
                WindUI:Notify({ Title = "Auto Restock", Content = "Dihentikan.", Duration = 3 })
            end
        end,
    })

    local ClaimTab = Window:Tab({ Title = "Claim Booth", Icon = "solar:home-add-bold", Border = true })
    ClaimTab:Section({ Title = "Pengaturan" })
    ClaimTab:Paragraph({ Title = "Claim Booth", Desc = "Scan semua booth, claim yang kosong, lalu teleport." })
    ClaimTab:Input({
        Title = "Delay Antar Booth (detik)", Desc = "Min: 0.1s", Icon = "solar:clock-circle-bold", Placeholder = tostring(cfg.ClaimDelay),
        Callback = function(v) local n = tonumber(v) if n and n >= 0.1 then cfg.ClaimDelay = n; SaveSettings(cfg) end end,
    })
    ClaimTab:Input({
        Title = "Interval Loop (detik)", Desc = "Min: 1s", Icon = "solar:refresh-circle-bold", Placeholder = tostring(cfg.ClaimInterval),
        Callback = function(v) local n = tonumber(v) if n and n >= 1 then cfg.ClaimInterval = n; SaveSettings(cfg) end end,
    })

    ClaimTab:Section({ Title = "Claim Sekali" })
    ClaimTab:Button({
        Title = "Scan & Claim Booth Kosong",
        Desc = "Loop semua booth -> claim pertama yang kosong -> teleport",
        Icon = "solar:home-bold",
        Color = Color3.fromHex("#03DAC6"),
        Callback = function()
            task.spawn(function()
                local booths = GetAllBooths()
                if #booths == 0 then
                    WindUI:Notify({ Title = "Claim", Content = "Booth folder tidak ditemukan!", Duration = 3 })
                    return
                end
                WindUI:Notify({ Title = "Claim Dimulai", Content = "Mencoba " .. #booths .. " booth...", Duration = 3 })
                for i, booth in ipairs(booths) do
                    if TryClaimBooth(booth) then
                        task.wait(0.3)
                        TeleportToBooth(booth)
                        counters.claimCount = counters.claimCount + 1
                        counters.claimedId = booth.Name
                        WindUI:Notify({ Title = "Booth Berhasil Di-claim!", Content = "Booth ke-" .. i .. "/" .. #booths .. "\nSudah teleport ke lokasi.", Duration = 8 })
                        return
                    end
                    task.wait(cfg.ClaimDelay)
                end
                WindUI:Notify({ Title = "Semua Booth Penuh", Content = "Tidak ada booth kosong. Aktifkan Auto Claim Loop!", Duration = 5 })
            end)
        end,
    })

    ClaimTab:Section({ Title = "Auto Claim Loop" })
    ClaimTab:Paragraph({ Title = "Auto Loop", Desc = "Loop terus sampai dapat booth kosong, lalu berhenti." })
    ClaimTab:Toggle({
        Title = "Auto Claim Loop",
        Desc = "Terus scan & claim sampai dapat booth, lalu stop",
        Icon = "solar:refresh-bold",
        Value = false,
        Callback = function(v)
            if v then
                if runtime.AutoClaim then
                    return
                end
                StopClaimLoop()
                runtime.AutoClaim = true
                WindUI:Notify({ Title = "Auto Claim Loop Aktif", Content = "Scan tiap " .. cfg.ClaimInterval .. "s. Stop otomatis saat dapat booth!", Duration = 4 })
                runtime.ClaimLoopThread = task.spawn(function()
                    local round = 0
                    while runtime.AutoClaim do
                        round = round + 1
                        local booths = GetAllBooths()
                        if #booths == 0 then
                            task.wait(cfg.ClaimInterval)
                        else
                            local found = false
                            for _, booth in ipairs(booths) do
                                if not runtime.AutoClaim then
                                    break
                                end
                                if TryClaimBooth(booth) then
                                    task.wait(0.3)
                                    TeleportToBooth(booth)
                                    counters.claimCount = counters.claimCount + 1
                                    counters.claimedId = booth.Name
                                    WindUI:Notify({ Title = "Auto Claim Berhasil! Round " .. round, Content = "Booth: " .. booth.Name:sub(1, 16) .. "...\nSudah teleport ke lokasi!", Duration = 8 })
                                    found = true
                                    break
                                end
                                task.wait(cfg.ClaimDelay)
                            end
                            if found then
                                runtime.AutoClaim = false
                                break
                            end
                            task.wait(cfg.ClaimInterval)
                        end
                    end
                    runtime.ClaimLoopThread = nil
                end)
            else
                StopClaimLoop()
                WindUI:Notify({ Title = "Auto Claim", Content = "Dihentikan.", Duration = 3 })
            end
        end,
    })

    ClaimTab:Section({ Title = "Utilitas" })
    ClaimTab:Button({
        Title = "Teleport Ulang ke Booth",
        Desc = "Teleport lagi ke booth yang terakhir di-claim",
        Icon = "solar:map-point-bold",
        Color = Color3.fromHex("#BB86FC"),
        Callback = function()
            if counters.claimedId == "-" then
                WindUI:Notify({ Title = "Teleport", Content = "Belum ada booth yang di-claim!", Duration = 3 })
                return
            end
            pcall(function()
                local booth = workspace.GameObjects.Booths[counters.claimedId]
                if booth then
                    TeleportToBooth(booth)
                    WindUI:Notify({ Title = "Teleport", Content = "Berhasil teleport ke booth!", Duration = 3 })
                else
                    WindUI:Notify({ Title = "Teleport", Content = "Booth tidak ditemukan lagi!", Duration = 3 })
                end
            end)
        end,
    })

    local AfkTab = Window:Tab({ Title = "Anti AFK", Icon = "solar:user-check-bold", Border = true })
    AfkTab:Section({ Title = "Anti AFK" })
    AfkTab:Paragraph({ Title = "Triple Method", Desc = "Idled event + loop 55 detik + VIM backup. Aktifkan agar tidak di-kick." })
    AfkTab:Toggle({
        Title = "Anti AFK",
        Desc = "Aktifkan agar tidak di-kick. Triple method = 100% reliable.",
        Icon = "solar:shield-check-bold",
        Value = false,
        Callback = function(v)
            if v then
                StartAntiAfk()
                WindUI:Notify({ Title = "Anti AFK Aktif", Content = "Triple method aktif:\n• Idled event interceptor\n• Loop 55 detik\n• VIM backup", Duration = 4 })
            else
                StopAntiAfk()
                WindUI:Notify({ Title = "Anti AFK", Content = "Dimatikan.", Duration = 3 })
            end
        end,
    })

    local TradeTab = Window:Tab({ Title = "Auto Trade", Icon = "solar:transfer-horizontal-bold", Border = true })
    local tradeAnomalyValues = #scanCache > 1 and scanCache or { "All" }
    if tradeAnomalyValues[1] ~= "All" then
        table.insert(tradeAnomalyValues, 1, "All")
    end

    local tradeState = {
        TargetName = "",
        SellType = cfg.TradeSellType,
        FilterRarity = FilterSelectionToValid(cfg.TradeRarity, ITEM_RARITIES, "All"),
        FilterAnomali = FilterSelectionToValid(cfg.TradeAnomali, tradeAnomalyValues, "All"),
        FilterMutation = EnsureSelectionList(cfg.TradeMutation, "All"),
        LevelMin = cfg.TradeLevelMin,
        LevelMax = cfg.TradeLevelMax,
        SlotCount = cfg.TradeSlotCount,
        WaitAccept = cfg.TradeWaitAccept,
        WaitAfterAcc = cfg.TradeWaitAfterAcc,
        SendDelay = cfg.TradeSendDelay,
    }

    local function SaveTrade()
        cfg.TradeSellType = tradeState.SellType
        cfg.TradeRarity = tradeState.FilterRarity
        cfg.TradeAnomali = tradeState.FilterAnomali
        cfg.TradeMutation = tradeState.FilterMutation
        cfg.TradeLevelMin = tradeState.LevelMin
        cfg.TradeLevelMax = tradeState.LevelMax
        cfg.TradeSlotCount = tradeState.SlotCount
        cfg.TradeWaitAccept = tradeState.WaitAccept
        cfg.TradeWaitAfterAcc = tradeState.WaitAfterAcc
        cfg.TradeSendDelay = tradeState.SendDelay
        SaveSettings(cfg)
    end

    TradeTab:Section({ Title = "Step 1 - Target Player" })
    TradeTab:Paragraph({ Title = "Pilih Target", Desc = "Pilih dari dropdown atau ketik manual di bawah." })

    local playerList = GetServerPlayers()
    TradeTab:Dropdown({
        Title = "Player di Server", Desc = "Pilih dari player yang ada", Icon = "solar:users-group-rounded-bold", Value = playerList[1], Values = playerList,
        Multi = false, AllowNone = false,
        Callback = function(v) if v ~= "(Tidak ada player lain)" then tradeState.TargetName = v end end,
    })
    TradeTab:Button({
        Title = "Refresh List Player",
        Desc = "Update daftar player di server",
        Icon = "solar:refresh-bold",
        Color = Color3.fromHex("#03DAC6"),
        Callback = function()
            task.spawn(function()
                RebuildUI()
            end)
        end,
    })
    TradeTab:Input({
        Title = "Manual - Nama Player",
        Desc = "Ketik nama player target (override dropdown)",
        Icon = "solar:user-bold",
        Placeholder = "Contoh: PlayerName123",
        Callback = function(v) if v and v ~= "" then tradeState.TargetName = v end end,
    })

    TradeTab:Section({ Title = "Step 2 - Pilih Item yang Di-Trade" })
    TradeTab:Dropdown({
        Title = "Tipe Item", Desc = "Block, Anomali, atau Semua", Icon = "solar:sort-by-time-bold", Value = tradeState.SellType,
        Values = { "Semua", "Block", "Anomali" }, Multi = false, AllowNone = false,
        Callback = function(v) tradeState.SellType = v; SaveTrade() end,
    })
    TradeTab:Dropdown({
        Title = "Rarity Item", Desc = "Rarity item yang akan di-trade", Icon = "solar:diploma-bold", Value = tradeState.FilterRarity,
        Values = ITEM_RARITIES, Multi = true, AllowNone = false,
        Callback = function(v) tradeState.FilterRarity = FilterSelectionToValid(v, ITEM_RARITIES, "All"); SaveTrade() end,
    })
    TradeTab:Dropdown({
        Title = "Jenis Anomali", Desc = "Pilih anomali (All = semua jenis)", Icon = "solar:ufo-bold", Value = tradeState.FilterAnomali,
        Values = tradeAnomalyValues, Multi = true, AllowNone = false,
        Callback = function(v) tradeState.FilterAnomali = FilterSelectionToValid(v, tradeAnomalyValues, "All"); SaveTrade() end,
    })

    local mutationList = GetMutationList()
    tradeState.FilterMutation = FilterSelectionToValid(tradeState.FilterMutation, mutationList, "All")

    TradeTab:Dropdown({
        Title = "Mutation", Desc = "Filter mutation item (All = semua, None = tanpa mutation)", Icon = "solar:atom-bold", Value = tradeState.FilterMutation,
        Values = mutationList, Multi = true, AllowNone = false,
        Callback = function(v) tradeState.FilterMutation = FilterSelectionToValid(v, mutationList, "All"); SaveTrade() end,
    })
    TradeTab:Input({
        Title = "Level Minimum", Desc = "Item dengan level >= nilai ini yang di-trade (0 = semua)", Icon = "solar:arrow-up-bold", Placeholder = tostring(tradeState.LevelMin),
        Callback = function(v) local n = tonumber(v) if n and n >= 0 then tradeState.LevelMin = math.floor(n); SaveTrade() end end,
    })
    TradeTab:Input({
        Title = "Level Maksimum", Desc = "Item dengan level <= nilai ini yang di-trade (9999 = semua)", Icon = "solar:arrow-down-bold", Placeholder = tostring(tradeState.LevelMax),
        Callback = function(v) local n = tonumber(v) if n and n >= 0 then tradeState.LevelMax = math.floor(n); SaveTrade() end end,
    })

    TradeTab:Section({ Title = "Step 3 - Pengaturan Trade" })
    TradeTab:Input({
        Title = "Jumlah Slot Item", Desc = "Berapa item yang ditaruh di trade slot (maks sesuai game)", Icon = "solar:hashtag-bold", Placeholder = tostring(tradeState.SlotCount),
        Callback = function(v) local n = tonumber(v) if n and n >= 1 then tradeState.SlotCount = math.floor(n); SaveTrade() end end,
    })
    TradeTab:Input({
        Title = "Delay Tunggu Lawan Accept (detik)", Desc = "Jeda setelah send request - waktu buat lawan klik Accept. Min: 1s", Icon = "solar:hourglass-bold", Placeholder = tostring(tradeState.WaitAccept),
        Callback = function(v) local n = tonumber(v) if n and n >= 1 then tradeState.WaitAccept = n; SaveTrade() end end,
    })
    TradeTab:Input({
        Title = "Delay Setelah Accept (detik)", Desc = "Jeda ekstra setelah acc sebelum set item - biar server siap. Min: 1s", Icon = "solar:clock-circle-bold", Placeholder = tostring(tradeState.WaitAfterAcc),
        Callback = function(v) local n = tonumber(v) if n and n >= 1 then tradeState.WaitAfterAcc = n; SaveTrade() end end,
    })
    TradeTab:Input({
        Title = "Delay Antar Slot (detik)", Desc = "Jeda antar invoke set slot - min: 0.3s", Icon = "solar:transfer-horizontal-bold", Placeholder = tostring(tradeState.SendDelay),
        Callback = function(v) local n = tonumber(v) if n and n >= 0.3 then tradeState.SendDelay = n; SaveTrade() end end,
    })

    TradeTab:Section({ Title = "Step 4 - Jalankan Trade" })
    TradeTab:Paragraph({ Title = "Urutan Otomatis", Desc = "Send -> tunggu acc -> stabilisasi -> set item -> accept." })
    TradeTab:Button({
        Title = "Mulai Auto Trade",
        Desc = "Kirim trade -> tunggu acc -> set item -> accept",
        Icon = "solar:transfer-horizontal-bold",
        Color = Color3.fromHex("#BB86FC"),
        Callback = function()
            task.spawn(function()
                if runtime.TradeBusy then
                    WindUI:Notify({ Title = "Auto Trade", Content = "Trade lain masih berjalan.", Duration = 4 })
                    return
                end
                runtime.TradeBusy = true
                local function finishTrade()
                    runtime.TradeBusy = false
                end

                if tradeState.TargetName == "" then
                    WindUI:Notify({ Title = "Auto Trade", Content = "Pilih atau ketik nama player target dulu!", Duration = 4 })
                    finishTrade()
                    return
                end

                local targetPlayer = Players:FindFirstChild(tradeState.TargetName)
                if not targetPlayer then
                    WindUI:Notify({ Title = "Auto Trade", Content = "Player '" .. tradeState.TargetName .. "' tidak ditemukan di server!", Duration = 4 })
                    finishTrade()
                    return
                end

                local blocks, anomals = ScanInventory()
                local items = {}
                for _, item in ipairs(blocks) do
                    if ItemMatchesFilters(item, tradeState.SellType, tradeState.FilterRarity, tradeState.FilterAnomali, tradeState.FilterMutation, tradeState.LevelMin, tradeState.LevelMax) then
                        table.insert(items, item)
                    end
                end
                for _, item in ipairs(anomals) do
                    if ItemMatchesFilters(item, tradeState.SellType, tradeState.FilterRarity, tradeState.FilterAnomali, tradeState.FilterMutation, tradeState.LevelMin, tradeState.LevelMax) then
                        table.insert(items, item)
                    end
                end

                if #items == 0 then
                    WindUI:Notify({ Title = "Auto Trade", Content = "Tidak ada item yang cocok di inventory!", Duration = 4 })
                    finishTrade()
                    return
                end

                WindUI:Notify({
                    Title = "Auto Trade Dimulai",
                    Content = "Target: " .. tradeState.TargetName .. "\nItem tersedia: " .. #items .. " | Slot: " .. tradeState.SlotCount,
                    Duration = 4,
                })

                local tradeRemote = GetTradeRemote()
                if not tradeRemote then
                    WindUI:Notify({ Title = "Trade Error", Content = "RF/TradeSendTrade tidak ditemukan!", Duration = 4 })
                    finishTrade()
                    return
                end

                local ok1, res1 = pcall(function()
                    return tradeRemote:InvokeServer(targetPlayer)
                end)
                if not ok1 then
                    WindUI:Notify({ Title = "Trade Error", Content = "Gagal send trade request!\n" .. tostring(res1), Duration = 5 })
                    finishTrade()
                    return
                end

                WindUI:Notify({ Title = "Trade Request Terkirim", Content = "Menunggu " .. tradeState.WaitAccept .. "s untuk " .. tradeState.TargetName .. " accept...", Duration = tradeState.WaitAccept })
                task.wait(tradeState.WaitAccept)

                WindUI:Notify({ Title = "Stabilisasi Trade", Content = "Menunggu " .. tradeState.WaitAfterAcc .. "s biar server siap...", Duration = tradeState.WaitAfterAcc })
                task.wait(tradeState.WaitAfterAcc)

                local slotRemote = GetTradeSlotRemote()
                if not slotRemote then
                    WindUI:Notify({ Title = "Trade Error", Content = "RF/TradeSetSlotOffer tidak ditemukan!", Duration = 4 })
                    finishTrade()
                    return
                end

                local slotCount = math.min(tradeState.SlotCount, #items)
                local successSlot = 0
                WindUI:Notify({ Title = "Set Item", Content = "Memasukkan " .. slotCount .. " item ke slot trade...", Duration = 3 })
                for i = 1, slotCount do
                    local item = items[i]
                    local ok2, res2 = pcall(function()
                        return slotRemote:InvokeServer(tostring(i), item.id)
                    end)
                    if ok2 then
                        successSlot = successSlot + 1
                    else
                        warn("TradeSetSlot gagal slot " .. tostring(i) .. ": " .. tostring(res2))
                    end
                    task.wait(tradeState.SendDelay)
                end

                WindUI:Notify({ Title = "Item Di-set", Content = successSlot .. "/" .. slotCount .. " slot berhasil.\nMenunggu cooldown 3s...", Duration = 3 })
                task.wait(3)

                local readyRemote = GetTradeReadyRemote()
                if not readyRemote then
                    WindUI:Notify({ Title = "Trade Error", Content = "RE/Trading/TradeReadyTrade tidak ditemukan!", Duration = 4 })
                    finishTrade()
                    return
                end

                pcall(function()
                    readyRemote:FireServer(true, 5)
                end)
                WindUI:Notify({ Title = "Ready!", Content = "Menunggu " .. tradeState.SendDelay .. "s lalu confirm accept...", Duration = tradeState.SendDelay })
                task.wait(tradeState.SendDelay)

                pcall(function()
                    readyRemote:FireServer(true, 5)
                end)
                WindUI:Notify({
                    Title = "Auto Trade Selesai!",
                    Content = "Trade ke " .. tradeState.TargetName .. " sudah di-accept!\nSlot berhasil: " .. successSlot .. "/" .. slotCount,
                    Duration = 6,
                })
                finishTrade()
            end)
        end,
    })
    TradeTab:Button({
        Title = "Reset State Trade",
        Desc = "Bersihkan target dan reset pengaturan",
        Icon = "solar:restart-bold",
        Color = Color3.fromHex("#CF6679"),
        Callback = function()
            tradeState.TargetName = ""
            runtime.TradeBusy = false
            WindUI:Notify({ Title = "Trade", Content = "State direset.", Duration = 3 })
        end,
    })

    local InfoTab = Window:Tab({ Title = "Info", Icon = "solar:info-square-bold" })
    local Response = nil
    pcall(function()
        Response = HttpService:JSONDecode(game:HttpGet("https://discord.com/api/v9/invites/" .. InviteCode .. "?with_counts=true"))
    end)

    if Response and Response.guild then
        InfoTab:Section({ Title = "Join Discord Server!" })
        InfoTab:Paragraph({
            Title = tostring(Response.guild.name),
            Desc = tostring(Response.guild.description or "Welcome to Nebula Hub Community"),
            Image = "https://cdn.discordapp.com/icons/" .. Response.guild.id .. "/" .. Response.guild.icon .. ".png?size=1024",
            ImageSize = 48,
            Buttons = {{
                Title = "Copy Link",
                Icon = "solar:copy-bold",
                Callback = function()
                    setclipboard("https://discord.gg/" .. InviteCode)
                    WindUI:Notify({ Title = "Discord", Content = "Link disalin!" })
                end,
            }},
        })
    else
        InfoTab:Section({ Title = "Community" })
        InfoTab:Button({
            Title = "Copy Discord Link",
            Icon = "solar:share-circle-bold",
            Callback = function()
                setclipboard("https://discord.gg/" .. InviteCode)
                WindUI:Notify({ Title = "Nebula Hub", Content = "Link disalin!" })
            end,
        })
    end

    InfoTab:Section({ Title = "System" })
    InfoTab:Button({ Title = "Master: iPowfu", Icon = "solar:verified-check-bold", Color = Color3.fromHex("#ffffff") })
    InfoTab:Button({ Title = "Channel: Nebula Hub", Icon = "solar:play-circle-bold", Color = Color3.fromHex("#ffffff") })
    Window:SelectTab(Tab)
end

if type(getgenv().NebulaHubShutdown) == "function" then
    pcall(getgenv().NebulaHubShutdown)
end

getgenv().NebulaHubShutdown = function()
    StopAllRuntimeLoops()
    DestroyCurrentWindow()
end

BuildUI()

WindUI:Notify({
    Title = "Nebula Hub Loaded",
    Content = "Restock + Claim + Anti AFK + Auto Trade siap digunakan!",
    Duration = 5,
})
