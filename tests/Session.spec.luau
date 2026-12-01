--!nonstrict
local h = require("./helper")
local Session = require("../src/Server/Session")

local function fakeUuid(id)
    return {
        generate = function()
            return id
        end,
    }
end

h.test("Session: create uses the uuid generator and start time", function()
    local session = Session.create(fakeUuid("abc"), 1000)
    h.expectEqual(session.id, "abc")
    h.expectEqual(session.startTime, 1000)
end)

h.test("Session: round-trips through teleport data", function()
    local data = Session.toTeleportData({ id = "sid", startTime = 42 })
    local restored = Session.fromTeleportData(data)
    h.expectEqual(restored.id, "sid")
    h.expectEqual(restored.startTime, 42)
end)

h.test("Session: fromTeleportData rejects missing or malformed data", function()
    h.expectNil(Session.fromTeleportData(nil))
    h.expectNil(Session.fromTeleportData("nope"))
    h.expectNil(Session.fromTeleportData({}))
    h.expectNil(Session.fromTeleportData({ __posthog = { id = 5, startTime = "x" } }))
end)

local DAY = 24 * 60 * 60

for _, case in
    {
        { name = "a fresh session", age = 0, rotates = false },
        { name = "a session exactly 24 hours old", age = DAY, rotates = false },
        { name = "a session just over 24 hours old", age = DAY + 1, rotates = true },
    }
do
    h.test(`Session: current for {case.name}`, function()
        local session = { id = "old", startTime = 1000 }
        local current = Session.current(session, fakeUuid("new"), 1000 + case.age)
        h.expectEqual(
            current,
            if case.rotates then { id = "new", startTime = 1000 + case.age } else session
        )
    end)
end

return true
