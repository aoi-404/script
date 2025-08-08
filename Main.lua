local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera
local Remote = ReplicatedStorage.GameEvents.PetMutationMachineService_RE
local PlaceId = game.PlaceId
local JobId = game.JobId

-- Target version for old server
local target_version = 1681
local mutation_wanted = "Mega"
local job_id_teleport = "ece4c226-2d7d-493d-b204-d7295051b687" -- put your job id (make sure the server is not full dawg)
local job_id_teleport_support = true -- make it true if you want job id support

local function getPlaceVersion()
    local placeVersion = "Unknown"
    pcall(function()
        for _, v in pairs(CoreGui:GetDescendants()) do
            if v:IsA("TextLabel") and v.Text:find("Place Version:") then
                placeVersion = tonumber(v.Text:match("Place Version:%s*(%d+)")) or "Unknown"
                break
            end
        end
    end)
    return placeVersion
end

local function wait_for_load()
    while not LocalPlayer:GetAttribute("Finished_Loading") do task.wait() end
    while not LocalPlayer:GetAttribute("DataFullyLoaded") do task.wait() end
    while not LocalPlayer:GetAttribute("Setup_Finished") do task.wait() end
    ReplicatedStorage.GameEvents.Finish_Loading:FireServer()
    ReplicatedStorage.GameEvents.LoadScreenEvent:FireServer(LocalPlayer)
    while not LocalPlayer:GetAttribute("Loading_Screen_Finished") do task.wait() end
    task.wait(1)
end

if not LocalPlayer:GetAttribute("Loading_Screen_Finished") then
    wait_for_load()
end

local all_mutations = {
    "Shiny", "Inverted", "Frozen", "Windy", "Mega", "Tiny", "Golden",
    "Ironskin", "Rainbow", "Shocked", "Radiant", "Ascended"
}

local function ServerHop()
    local reqfunc = http_request or request or HttpPost or (syn and syn.request) or (fluxus and fluxus.request)
    if not reqfunc then
        warn("Exploit not supported for HTTP requests, falling back to default teleport")
        local success, err = pcall(function()
            TeleportService:Teleport(PlaceId, LocalPlayer)
        end)
        if not success then
            warn("Default teleport failed: " .. tostring(err))
        end
        return success
    end

    local servers = {}
    local failedJobIds = {}
    local maxAttempts = 5
    local attempts = 0
    local baseDelay = 10

    while attempts < maxAttempts do
        local success, req = pcall(function()
            return reqfunc({
                Url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=100&excludeFullGames=true", PlaceId),
                Method = "GET"
            })
        end)

        if not success or not req or not req.Body then
            warn("Failed to fetch server list: " .. tostring(req and req.Body or "No response"))
            attempts = attempts + 1
            task.wait(baseDelay * (2 ^ attempts)) -- Exponential backoff
            continue
        end

        local body = HttpService:JSONDecode(req.Body)
        if body and body.data then
            servers = {}
            for _, v in pairs(body.data) do
                if v.playing < v.maxPlayers and v.id ~= JobId and not failedJobIds[v.id] then
                    table.insert(servers, v.id)
                end
            end
        end

        if #servers > 0 then
            local targetJobId = servers[math.random(1, #servers)]
            local success, err = pcall(function()
                TeleportService:TeleportToPlaceInstance(PlaceId, targetJobId, LocalPlayer)
            end)
            if success then
                print("Teleporting to JobId: " .. targetJobId)
                wait_for_load()
                local newPlaceVersion = getPlaceVersion()
                if type(newPlaceVersion) == "number" and newPlaceVersion <= target_version then
                    return true
                else
                    warn("Teleported to new server (v" .. tostring(newPlaceVersion) .. "), retrying...")
                    failedJobIds[targetJobId] = true
                end
            else
                warn("Teleport failed to JobId " .. targetJobId .. ": " .. tostring(err))
                failedJobIds[targetJobId] = true
                attempts = attempts + 1
                task.wait(baseDelay * (2 ^ attempts))
            end
        else
            warn("No available servers found")
            attempts = attempts + 1
            task.wait(baseDelay * (2 ^ attempts))
        end
    end

    warn("Max attempts reached, falling back to default teleport")
    local success, err = pcall(function()
        TeleportService:Teleport(PlaceId, LocalPlayer)
    end)
    if not success then
        warn("Default teleport failed: " .. tostring(err))
    end
    return success
end

local function check_pet(pet)
    if pet:IsA("Model") and pet.Parent == Camera then
        local start = tick()
        local time_limit = 0.2
        local found_mutation = nil

        while tick() - start < time_limit do
            for _, name in ipairs(all_mutations) do
                if pet:GetAttribute(name) == true then
                    found_mutation = name
                    break
                end
            end
            if found_mutation then break end
            task.wait()
        end
        
        if found_mutation == mutation_wanted then
            -- Success: Disconnect the listener
            return true 
        else
            -- Fail: Rejoin to the same server
            TeleportService:Teleport(PlaceId, LocalPlayer)
            return false
        end
    end
    return false
end

local function AutoReconnect()
    local currentVersion = getPlaceVersion()
    if job_id_teleport_support and job_id_teleport ~= "" then
        print("Attempting to teleport to custom JobId: " .. job_id_teleport)
        local success, err = pcall(function()
            TeleportService:TeleportToPlaceInstance(PlaceId, job_id_teleport, LocalPlayer)
        end)
        if success then
            wait_for_load()
            local newPlaceVersion = getPlaceVersion()
            if type(newPlaceVersion) == "number" and newPlaceVersion <= target_version then
                print("Successfully teleported to custom JobId with version: " .. tostring(newPlaceVersion))
            else
                warn("Custom JobId has version " .. tostring(newPlaceVersion) .. ", falling back to server hop...")
                local hopSuccess = ServerHop()
                if not hopSuccess then
                    warn("Server hop failed after custom JobId, retrying in 10 seconds...")
                    task.wait(10)
                    spawn(AutoReconnect)
                    return
                end
            end
        else
            warn("Failed to teleport to custom JobId: " .. tostring(err) .. ", falling back to server hop...")
            local hopSuccess = ServerHop()
            if not hopSuccess then
                warn("Server hop failed, retrying in 10 seconds...")
                task.wait(10)
                spawn(AutoReconnect)
                return
            end
        end
    elseif type(currentVersion) == "number" and currentVersion <= target_version then
        local conn
        conn = Camera.DescendantAdded:Connect(function(child)
            if check_pet(child) then
                conn:Disconnect()
            end
        end)
        Remote:FireServer("ClaimMutatedPet")
    else
        local success = ServerHop()
        if not success then
            warn("Server hop failed, retrying...")
            task.wait(10)
            spawn(AutoReconnect)
        end
    end
end

-- Start auto-reconnect loop
spawn(AutoReconnect)
