local checkluatype = SF.CheckLuaType

local expressBurst = SF.BurstObject("express", "express message", 1, 2, "Regen rate of express messages per second.", "The burst limit of express messages.")
SF.ExpressBurst = expressBurst

--- Express Library for interacting with the Express Service
-- @name express
-- @class library
-- @libtbl express_library
SF.RegisterLibrary("express")

local function checkTable()
    return nil, "express is not loaded yet"
end

local function onStarfallExpressReceived(ply, data)
    if CLIENT then
        data = ply
    end

    if type(data) ~= "table" then return end

    local contents = data.contents
    if type(contents) ~= "table" then return end

    local ent = data.ent
    if not IsValid(ent) then return end

    local instance = ent.instance
    if not instance or not instance.runScriptHook then return end

    local receiver = instance.data.express.receivers[data.name]
    if not receiver then return end

    local ok, msg = checkTable(contents)
    if not ok then
        if SERVER then
            SF.Print(instance.player, "SF: Received invalid table from express '" .. data.name .. "': " .. msg)
        elseif instance.player == LocalPlayer() then
            print("SF: Received invalid table from express '" .. data.name .. "': " .. msg)
        end

        return
    end

    if SERVER then
        instance:runFunction(receiver, instance.Types.Player.Wrap(ply), instance.Sanitize(contents))
    else
        instance:runFunction(receiver, instance.Sanitize(contents))
    end
end

local function initExpress()
    express.Receive("SF_ExpressMessage", onStarfallExpressReceived)

    local sfs = express._sfs
    local encoders = sfs.Encoder.encoders
    local getEncoder = sfs.Encoder.get_encoder_impl

    local MAX_DEPTH = 128
    local TBL_VISITING = 1
    local TBL_VERIFIED = 2

    local function checkValue(value, statusByReference, depth)
        local encoder = getEncoder(value)
        if not encoder then
            return nil, "unsupported type: " .. type(value)
        end

        if encoder == encoders["function"] then
            return nil, "unsupported type: function"
        end

        if type(value) == "table" and encoder == encoders.table then
            return checkTable(value, statusByReference, depth + 1)
        end

        return true
    end

    function checkTable(currentTable, statusByReference, depth)
        if type(currentTable) ~= "table" then
            return nil, "expected a table"
        end

        depth = depth or 0
        if depth > MAX_DEPTH then
            return nil, "table is nested too deeply"
        end

        statusByReference = statusByReference or {}

        local currentStatus = statusByReference[currentTable]
        if currentStatus == TBL_VISITING then
            return nil, "contains recursion"
        end

        if currentStatus == TBL_VERIFIED then
            return true
        end

        statusByReference[currentTable] = TBL_VISITING

        for key, value in pairs(currentTable) do
            local ok, err = checkValue(key, statusByReference, depth)
            if not ok then return nil, err end

            ok, err = checkValue(value, statusByReference, depth)
            if not ok then return nil, err end
        end

        statusByReference[currentTable] = TBL_VERIFIED
        return true
    end
end

if express then
    initExpress()
else
    hook.Add("ExpressLoaded", "AddStarfallExpressListener", function()
        print("SF Express: express initialized")
        initExpress()

        hook.Remove("ExpressLoaded", "AddStarfallExpressListener")
    end)
end

local function getCleanExpressErrorMessage(err)
    if type(err) == "table" then
        err = err.message
    end

    if type(err) ~= "string" then
        return "Unknown express error"
    end

    local index = string.find(string.reverse(err), ":", nil, true)
    if not index then
        return err
    end

    local message = string.sub(err, string.len(err) - index + 2)
    return message
end

return function(instance)

local express_library = instance.Libraries.express
local sanitize, unsanitize = instance.Sanitize, instance.Unsanitize
local ply_wrap, ply_unwrap = instance.Types.Player.Wrap, instance.Types.Player.Unwrap

local receivers = {}
instance.data.express = {receivers = receivers}

local function onProofWrapper(onProof)
    if not onProof then return end

    return function(ply)
        if SERVER then
            instance:runFunction(onProof, ply_wrap(ply))
        else
            instance:runFunction(onProof)
        end
    end
end

--- Sends a table of data through the express service.
-- @shared
-- @param string name The name of the express message.
-- @param table data The table of data to send.
-- @param Player|table|nil recipient OPTIONAL: On the server, lets you specify a player, or a list of players, to send the message to. Passing `nil` will send it to everyone.
-- @param function|nil onProof OPTIONAL: Callback when the message has been sent successfully. On the server, passes the player as an argument.
function express_library.send(name, data, recipient, onProof)
    checkluatype(name, TYPE_STRING)
    if string.len(name) > 64 then
        SF.Throw("Message name should be 64 characters or less.", 2)
    end

    checkluatype(data, TYPE_TABLE)
    if instance.IsSFType(data) then
        SF.Throw("Data must be a table", 2)
    end

    if SERVER and recipient then
        if debug.getmetatable(recipient) == instance.Types.Player then
            recipient = ply_unwrap(recipient)
        elseif instance.IsSFType(recipient) then
            SF.Throw("Recipient must be a Player or a table of Players.", 2)
        else
            checkluatype(recipient, TYPE_TABLE)

            local recipients = {}
            for i, ply in ipairs(recipient) do
                recipients[i] = ply_unwrap(ply)
            end

            if #recipients == 0 then
                SF.Throw("Recipient table cannot be empty.", 2)
            end

            recipient = recipients
        end
    end

    if onProof then checkluatype(onProof, TYPE_FUNCTION) end

    local unsanitizedData = unsanitize(data)

    local ok, err = checkTable(unsanitizedData)
    if not ok then
        SF.Throw("Could not encode data (" .. err .. ").", 2)
    end

    expressBurst:use(instance.player, 1)

    ok, err = pcall(function()
        local dataWrapper = {
            name = name,
            ent = instance.entity,
            contents = unsanitizedData
        }

        if SERVER then
            if recipient then
                express.Send("SF_ExpressMessage", dataWrapper, recipient, onProofWrapper(onProof))
            else
                express.Broadcast("SF_ExpressMessage", dataWrapper, onProofWrapper(onProof))
            end
        else
            express.Send("SF_ExpressMessage", dataWrapper, onProofWrapper(onProof))
        end
    end)

    if not ok then
        SF.Throw(getCleanExpressErrorMessage(err), 2)
    end
end

--- Attaches a callback function to a given express message name.
-- @shared
-- @param string name The name of the express message.
-- @param function func The callback or nil to remove callback. On server, the callback receives the player and data as arguments. On client, only the data.
function express_library.receive(name, func)
    checkluatype(name, TYPE_STRING)
    if string.len(name) > 64 then
        SF.Throw("Message name should be 64 characters or less.", 2)
    end

    if func then
        checkluatype(func, TYPE_FUNCTION)
    end

    receivers[name] = func
end

--- Checks if an express message can be sent.
-- @shared
-- @return boolean Whether a new express message can be sent.
function express_library.canSend()
    return expressBurst:check(instance.player) > 0
end

end
