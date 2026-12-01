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

return true
