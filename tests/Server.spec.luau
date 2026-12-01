--!nonstrict
local h = require("./helper")
local Fixture = require("./serverFixture")

for _, case in
    {
        { name = "false by default", calls = {}, expected = false },
        { name = "true after OptOut", calls = { "OptOut" }, expected = true },
        { name = "false after OptOut then OptIn", calls = { "OptOut", "OptIn" }, expected = false },
    }
do
    h.test(`Server: IsOptedOut is {case.name}`, function()
        local sdk = Fixture.server()
        for _, method in case.calls do
            sdk[method](sdk, "user-1")
        end
        h.expectEqual(sdk:IsOptedOut("user-1"), case.expected)
        h.expectFalse(sdk:IsOptedOut("user-2"), "other subjects are unaffected")
        sdk:Shutdown()
    end)
end

h.test("Server: OptOut drops the subject's queued events", function()
    local sdk, delivered = Fixture.server()
    sdk:Capture("user-1", "before opt out")
    sdk:Capture("user-2", "kept")
    sdk:OptOut("user-1")
    sdk:Flush()
    h.expectEqual(#delivered, 1)
    h.expectEqual(delivered[1].distinct_id, "user-2")
    sdk:Shutdown()
end)

for _, case in
    {
        {
            name = "a subject with a person profile",
            subject = "user-1",
            expected = "https://us.posthog.com/project/phc_test/person/user-1",
        },
        { name = "the server without a person profile", subject = nil, expected = nil },
        {
            name = "the server when every event has a person profile",
            subject = nil,
            personProfiles = "always",
            expected = "https://us.posthog.com/project/phc_test/person/server",
        },
    }
do
    h.test(`Server: CaptureException person URL for {case.name}`, function()
        local sdk, delivered = Fixture.server({ config = { personProfiles = case.personProfiles } })
        sdk:CaptureException(case.subject, "boom")
        sdk:Flush()
        h.expectEqual(#delivered, 1)
        h.expectEqual(delivered[1].properties["$exception_personURL"], case.expected)
        sdk:Shutdown()
    end)
end

local DAY = 24 * 60 * 60

for _, case in
    {
        { name = "keeps the session at 24 hours", elapsed = DAY, rotates = false },
        { name = "starts a new session after 24 hours", elapsed = DAY + 1, rotates = true },
    }
do
    h.test(`Server: capture {case.name}`, function()
        local now = 1700000000
        local sdk, delivered = Fixture.server({
            now = function()
                return now
            end,
        })
        sdk:Capture(nil, "first")
        now += case.elapsed
        sdk:Capture(nil, "second")
        sdk:Flush()
        local first = delivered[1].properties["$session_id"]
        local second = delivered[2].properties["$session_id"]
        h.expect(type(first) == "string", "events carry a session id")
        h.expectEqual(first ~= second, case.rotates)
        sdk:Shutdown()
    end)
end

h.test("Server: server_shutdown uptime counts from Init across session rotations", function()
    local now = 1700000000
    local sdk, delivered, close = Fixture.server({
        now = function()
            return now
        end,
        config = { captureLifecycleEvents = true },
    })
    now += 3 * DAY
    sdk:Capture(nil, "rotates the session")
    close()
    local shutdown = delivered[#delivered]
    h.expectEqual(shutdown.event, "server_shutdown")
    h.expectEqual(shutdown.properties.uptime_seconds, 3 * DAY)
    sdk:Shutdown()
end)

return true
