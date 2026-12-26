ScriptHost:LoadScript("scripts/autotracking/utils.lua");

ScriptHost:LoadScript("scripts/autotracking/item_development_mapping.lua")
ScriptHost:LoadScript("scripts/autotracking/item_mapping.lua")
ScriptHost:LoadScript("scripts/autotracking/key_mapping.lua")
ScriptHost:LoadScript("scripts/autotracking/level_mapping.lua")
ScriptHost:LoadScript("scripts/autotracking/settings_mapping.lua")

HINT_STATUS_MAPPING = {}
if Highlight then
    HINT_STATUS_MAPPING = {
        [20] = Highlight.Avoid,
        [40] = Highlight.None,
        [10] = Highlight.NoPriority,
        [0] = Highlight.Unspecified,
        [30] = Highlight.Priority,
    }
end

CUR_INDEX = -1
LOCAL_ITEMS = {}
GLOBAL_ITEMS = {}

-- gets the data storage key for hints for the current player
-- returns nil when not connected to AP
function getHintDataStorageKey()
    if AutoTracker:GetConnectionState("AP") ~= 3 or Archipelago.TeamNumber == nil or Archipelago.TeamNumber == -1 or Archipelago.PlayerNumber == nil or Archipelago.PlayerNumber == -1 then
        if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print("Tried to call getHintDataStorageKey while not connect to AP server")
        end
        return nil
    end
    return string.format("_read_hints_%s_%s", Archipelago.TeamNumber, Archipelago.PlayerNumber)
end

-- resets an item to its initial state
function resetItem(item_code, item_type)
    local obj = Tracker:FindObjectForCode(item_code)
    if obj then
        item_type = item_type or obj.Type
        if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("resetItem: resetting item %s of type %s", item_code, item_type))
        end
        if item_type == "toggle" or item_type == "toggle_badged" then
            obj.Active = false
        elseif item_type == "progressive" or item_type == "progressive_toggle" then
            obj.CurrentStage = 0
            obj.Active = false
        elseif item_type == "consumable" then
            obj.AcquiredCount = 0
        elseif item_type == "custom" then
            -- your code for your custom lua items goes here
            obj.Active = false
            obj.AcquiredCount = 0
        elseif item_type == "static" and AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("resetItem: tried to reset static item %s", item_code))
        elseif item_type == "composite_toggle" and AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format(
                "resetItem: tried to reset composite_toggle item %s but composite_toggle cannot be accessed via lua." ..
                "Please use the respective left/right toggle item codes instead.", item_code))
        elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("resetItem: unknown item type %s for code %s", item_type, item_code))
        end
    elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("resetItem: could not find item object for code %s", item_code))
    end
end

-- advances the state of an item
function incrementItem(item_code, item_type, multiplier)
    local obj = Tracker:FindObjectForCode(item_code)
    if obj then
        item_type = item_type or obj.Type
        if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("incrementItem: code: %s, type %s", item_code, item_type))
        end
        if item_type == "toggle" or item_type == "toggle_badged" then
            obj.Active = true

            -- Check if item belongs to item development/is a key

            if ITEM_DEVELOPMENT_REVERSE_LOOKUP[item_code] ~= nil then
                local idCode = ITEM_DEVELOPMENT_REVERSE_LOOKUP[item_code]
                local hasAllForItem = true;

                for _, value in ipairs(ITEM_DEVELOPMENT_MAPPING[idCode]) do
                    local subobj = Tracker:FindObjectForCode(value);

                    if subobj and subobj.Active == false then
                        hasAllForItem = false
                    end
                end

                if hasAllForItem then
                    incrementItem(idCode, "toggle", 0)
                end
            end

            if KEYS_REVERSE_LOOKUP[item_code] ~= nil then
                local keyCode = KEYS_REVERSE_LOOKUP[item_code]
                local keyObj = Tracker:FindObjectForCode(keyCode);
                local keyCount = 0

                for _, value in ipairs(KEY_MAPPING[keyCode]) do
                    local subobj = Tracker:FindObjectForCode(value);

                    if subobj and subobj.Active then
                        keyCount = keyCount + 1;
                    end
                end

                if keyObj and keyCount > 0 then
                    keyObj.Active = true
                    keyObj.AcquiredCount = keyCount
                end
            end

        elseif item_type == "progressive" or item_type == "progressive_toggle" then
            if obj.Active then
                obj.CurrentStage = obj.CurrentStage + 1
            else
                obj.Active = true
            end
        elseif item_type == "consumable" then
            obj.AcquiredCount = obj.AcquiredCount + obj.Increment * multiplier
        elseif item_type == "custom" then
            -- your code for your custom lua items goes here
            obj.Active = true;
        elseif item_type == "static" and AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("incrementItem: tried to increment static item %s", item_code))
        elseif item_type == "composite_toggle" and AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format(
                "incrementItem: tried to increment composite_toggle item %s but composite_toggle cannot be access via lua." ..
                "Please use the respective left/right toggle item codes instead.", item_code))
        elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("incrementItem: unknown item type %s for code %s", item_type, item_code))
        end
    elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("incrementItem: could not find object for code %s", item_code))
    end
end

-- apply everything needed from slot_data, called from onClear
function apply_slot_data(slot_data)
    -- put any code here that slot_data should affect (toggling setting items for example)
end

-- called right after an AP slot is connected
function onClear(slot_data)
    -- use bulk update to pause logic updates until we are done resetting all items/locations
    Tracker.BulkUpdate = true
    if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("called onClear, slot_data:\n%s", dump_table(slot_data)))
    end
    CUR_INDEX = -1

    -- reset locations
    for _, mapping_entry in pairs(LOCATION_MAPPING) do
        if mapping_entry then
            local location_code = mapping_entry[2]
            if location_code then
                if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                    print(string.format("onClear: clearing location %s", location_code))
                end
                if location_code:sub(1, 1) == "@" then
                    local obj = Tracker:FindObjectForCode(location_code)
                    if obj then
                        obj.AvailableChestCount = obj.ChestCount
                        if obj.Highlight then
                            obj.Highlight = Highlight.None
                        end
                    elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                        print(string.format("onClear: could not find location object for code %s", location_code))
                    end
                else
                    -- reset hosted item
                    local item_type = mapping_entry[3]
                    resetItem(location_code, item_type)
                end
            elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                print(string.format("onClear: skipping mapping_entry with no location_code"))
            end
        elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("onClear: skipping empty mapping_entry"))
        end
    end

    -- reset items
    for _, mapping_entry in pairs(ITEM_MAPPING) do
        for _, item_table in ipairs(mapping_entry) do
            if item_table then
                local item_code = item_table[1]
                local item_type = item_table[2]
                if item_code then
                    resetItem(item_code, item_type)
                elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                    print(string.format("onClear: skipping item_table with no item_code"))
                end
            elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                print(string.format("onClear: skipping empty item_table"))
            end
        end
    end

    -- reset settings
    for key, value in pairs(slot_data) do
        if key == "startingSpecialWeapon" then
            local object = Tracker:FindObjectForCode(SLOT_CODES["startingSpecialWeapon"].code)

            if object then
                object.CurrentStage = SLOT_CODES["startingSpecialWeapon"].mapping[value]
            elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                print(string.format("No setting could be found for key: %s", key))
            end
        elseif key == "options" then
            for opKey, opValue in pairs(slot_data["options"]) do
                if SLOT_CODES[opKey] then
                    local object = Tracker:FindObjectForCode(SLOT_CODES[opKey].code)

                    if object then
                        if SLOT_CODES[opKey].type == "toggle" then
                            if opValue == true or opValue == 1 then
                                object.Active = true
                            elseif opValue == false or opValue == 0 then
                                object.Active = false
                            else
                                print(string.format("Invalid toggle setting %s: %s", opKey, tostring(opValue)))
                            end
                        elseif SLOT_CODES[opKey].type == "progressive" then
                            object.CurrentStage = SLOT_CODES[opKey].mapping[opValue]
                        end
                    elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                        print(string.format("No setting could be found for key: %s", opKey))
                    end
                end
            end
        end
    end

    PLAYER_ID = Archipelago.PlayerNumber or -1
    TEAM_NUMBER = Archipelago.TeamNumber or 0
    SLOT_DATA = slot_data

    if Archipelago.PlayerNumber > -1 then
        apply_slot_data(SLOT_DATA)

        ap_autotab = "Slot:" .. PLAYER_ID .. ":MML_ROOM"
        print("Setting notify for: "..ap_autotab)
        Archipelago:SetNotify({ap_autotab})
        Archipelago:Get({ap_autotab})
    end

    LOCAL_ITEMS = {}
    GLOBAL_ITEMS = {}

    -- setup data storage tracking for hint tracking
    local data_strorage_keys = {}
    if PopVersion >= "0.32.0" then
        data_strorage_keys = { getHintDataStorageKey() }
    end

    -- subscribes to the data storage keys for updates
    -- triggers callback in the SetNotify handler on update
    Archipelago:SetNotify(data_strorage_keys)
    -- gets the current value for the data storage keys
    -- triggers callback in the Retrieved handler when result is received
    Archipelago:Get(data_strorage_keys)
    Tracker.BulkUpdate = false
end

-- called when an item gets collected
function onItem(index, item_id, item_name, player_number)
    if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("called onItem: %s, %s, %s, %s, %s", index, item_id, item_name, player_number, CUR_INDEX))
    end
    if not AUTOTRACKER_ENABLE_ITEM_TRACKING then
        return
    end
    if index <= CUR_INDEX then
        return
    end
    local is_local = player_number == Archipelago.PlayerNumber
    CUR_INDEX = index
    local mapping_entry = ITEM_MAPPING[item_id]
    if not mapping_entry then
        if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("onItem: could not find item mapping for id %s", item_id))
        end
        return
    end
    for _, item_table in pairs(mapping_entry) do
        if item_table then
            local item_code = item_table[1]
            local item_type = item_table[2]
            local multiplier = item_table[3] or 1
            if item_code then
                incrementItem(item_code, item_type, multiplier)
                -- keep track which items we touch are local and which are global
                if is_local then
                    if LOCAL_ITEMS[item_code] then
                        LOCAL_ITEMS[item_code] = LOCAL_ITEMS[item_code] + 1
                    else
                        LOCAL_ITEMS[item_code] = 1
                    end
                else
                    if GLOBAL_ITEMS[item_code] then
                        GLOBAL_ITEMS[item_code] = GLOBAL_ITEMS[item_code] + 1
                    else
                        GLOBAL_ITEMS[item_code] = 1
                    end
                end
            elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
                print(string.format("onClear: skipping item_table with no item_code"))
            end
        elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("onClear: skipping empty item_table"))
        end
    end
    if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("local items: %s", dump_table(LOCAL_ITEMS)))
        print(string.format("global items: %s", dump_table(GLOBAL_ITEMS)))
    end
end

-- called when a location gets cleared
function onLocation(location_id, location_name)
    if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("called onLocation: %s, %s", location_id, location_name))
    end
    if not AUTOTRACKER_ENABLE_LOCATION_TRACKING then
        return
    end
    local mapping_entry = LOCATION_MAPPING[location_id]
    if not mapping_entry then
        if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("onLocation: could not find location mapping for id %s", location_id))
        end
        return
    end

    local location_code = mapping_entry[2]
    if location_code then
        local obj = Tracker:FindObjectForCode(location_code)
        if obj then
            if location_code:sub(1, 1) == "@" then
                obj.AvailableChestCount = obj.AvailableChestCount - 1
            else
                -- increment hosted item
                local item_type = mapping_entry[3]
                incrementItem(location_code, item_type)
            end
        elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("onLocation: could not find object for code %s", location_code))
        end
    elseif AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("onLocation: skipping mapping_entry with no location_code"))
    end
end

-- called when a locations is scouted
function onScout(location_id, location_name, item_id, item_name, item_player)
    if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("called onScout: %s, %s, %s, %s, %s", location_id, location_name, item_id, item_name,
            item_player))
    end
    -- not implemented yet :(
end

-- called when a bounce message is received
function onBounce(json)
    if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
        print(string.format("called onBounce: %s", dump_table(json)))
    end
    -- your code goes here
end

-- called whenever Archipelago:Get returns data from the data storage or
-- whenever a subscribed to (via Archipelago:SetNotify) key in data storgae is updated
-- oldValue might be nil (always nil for "_read" prefixed keys and via retrieved handler (from Archipelago:Get))
function onDataStorageUpdate(key, value, oldValue)
    -- print(string.format("onDataStorageUpdate: key - %s, value - %s, oldValue - %s", key, value, oldValue))
    if (key == ap_autotab and value ~= nil and Tracker:FindObjectForCode("autotab").Active) then
        autoTab(value)
    end
    --if you plan to only use the hints key, you can remove this if
    if key == getHintDataStorageKey() then
        onHintsUpdate(value)
    end
end

-- called whenever the hints key in data storage updated
-- NOTE: this should correctly handle having multiple mapped locations in a section.
--       if you only map sections 1 to 1 you can simplfy this. for an example see
--       https://github.com/Cyb3RGER/sm_ap_tracker/blob/main/scripts/autotracking/archipelago.lua
function onHintsUpdate(hints)
    -- Highlight is only supported since version 0.32.0
    if PopVersion < "0.32.0" or not AUTOTRACKER_ENABLE_LOCATION_TRACKING then
        return
    end
    local player_number = Archipelago.PlayerNumber
    -- get all new highlight values per section
    local sections_to_update = {}
    for _, hint in ipairs(hints) do
        -- we only care about hints in our world
        if hint.finding_player == player_number then
            updateHint(hint, sections_to_update)
        end
    end
    -- update the sections
    for location_code, highlight_code in pairs(sections_to_update) do
        -- find the location object
        local obj = Tracker:FindObjectForCode(location_code)
        -- check if we got the location and if it supports Highlight
        if obj and obj.Highlight then
            obj.Highlight = highlight_code
        end
    end
end

-- update section highlight based on the hint
function updateHint(hint, sections_to_update)
    -- get the highlight enum value for the hint status
    local hint_status = hint.status
    local highlight_code = nil
    if hint_status then
        highlight_code = HINT_STATUS_MAPPING[hint_status]
    end
    if not highlight_code then
        if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("updateHint: unknown hint status %s for hint on location id %s", hint.status,
                hint.location))
        end
        -- try to "recover" by checking hint.found (older AP versions without hint.status)
        if hint.found == true then
            highlight_code = Highlight.None
        elseif hint.found == false then
            highlight_code = Highlight.Unspecified
        else
            return
        end
    end
    -- get the location mapping for the location id
    local mapping_entry = LOCATION_MAPPING[hint.location]
    if not mapping_entry then
        if AUTOTRACKER_ENABLE_DEBUG_LOGGING_AP then
            print(string.format("updateHint: could not find location mapping for id %s", hint.location))
        end
        return
    end

    local location_code = mapping_entry[2]
    -- skip hosted items, they don't support Highlight
    if location_code and location_code:sub(1, 1) == "@" then
        -- see if we already set a Highlight for this section
        local existing_highlight_code = sections_to_update[location_code]
        if existing_highlight_code then
            -- make sure we only replace None or "increase" the highlight but never overwrite with None
            -- this so sections with mulitple mapped locations show the "highest" Highlight and
            -- only show no Highlight when all hints are found
            if existing_highlight_code == Highlight.None or (existing_highlight_code < highlight_code and highlight_code ~= Highlight.None) then
                sections_to_update[location_code] = highlight_code
            end
        else
            sections_to_update[location_code] = highlight_code
        end
    end
end

-- add AP callbacks
-- un-/comment as needed
Archipelago:AddClearHandler("clear handler", onClear)
if AUTOTRACKER_ENABLE_ITEM_TRACKING then
    Archipelago:AddItemHandler("item handler", onItem)
end
if AUTOTRACKER_ENABLE_LOCATION_TRACKING then
    Archipelago:AddLocationHandler("location handler", onLocation)
end
Archipelago:AddRetrievedHandler("retrieved handler", onDataStorageUpdate)
Archipelago:AddSetReplyHandler("set reply handler", onDataStorageUpdate)
-- Archipelago:AddScoutHandler("scout handler", onScout)
-- Archipelago:AddBouncedHandler("bounce handler", onBounce)
