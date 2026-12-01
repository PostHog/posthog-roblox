--!nonstrict
local h = require("./helper")
local Fixture = require("./serverFixture")
local Defaults = require("../src/Shared/Defaults")
local Session = require("../src/Server/Session")

local DAY = 24 * 60 * 60

local function connection()
    return { Disconnect = function() end }
end

local function startAutocapture(state, now)
    local removing
    local captured = {}
    local players = {
        PlayerAdded = { Connect = connection },
        PlayerRemoving = {
            Connect = function(_, handler)
                removing = handler
                return connection()
            end,
        },
        GetPlayers = function()
            return {}
        end,
    }
    local Autocapture = Fixture.loadModule(
        "src/Server/Autocapture.luau",
        { Parent = { Session = Session, Parent = { Shared = { Defaults = Defaults } } } },
        {
            game = {
                GetService = function()
                    return players
                end,
            },
        }
    )
    Autocapture.new({
        config = { captureLifecycleEvents = true },
        logger = { debug = function() end },
        registry = {
            get = function()
                return state
            end,
            remove = function() end,
        },
        uuid = {
            generate = function()
                return "new"
            end,
        },
        now = now,
        capture = function(_, eventName, properties)
            table.insert(captured, { event = eventName, properties = properties })
        end,
    }):start()
    return removing, captured
end

for _, case in
    {
        { name = "an hour old", age = 3600, sessionId = "old", duration = 3600 },
        { name = "exactly 24 hours old", age = DAY, sessionId = "old", duration = DAY },
        { name = "just over 24 hours old", age = DAY + 1, sessionId = "new", duration = 0 },
    }
do
    h.test(`Autocapture: player_left duration matches a session {case.name}`, function()
        local state = { session = { id = "old", startTime = 1000 } }
        local removing, captured = startAutocapture(state, function()
            return 1000 + case.age
        end)
        removing({ UserId = 1 })
        h.expectEqual(#captured, 1)
        h.expectEqual(captured[1].event, "player_left")
        h.expectEqual(captured[1].properties.session_duration_seconds, case.duration)
        h.expectEqual(state.session.id, case.sessionId)
    end)
end

return true
