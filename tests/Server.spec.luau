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

return true
