--!nonstrict
local h = require("./helper")
local Fixture = require("./serverFixture")
local Version = require("../src/Shared/Version")

local function server(response, sendEvents, fetchFlags)
    return Fixture.server({
        response = response,
        fetchFlags = fetchFlags,
        config = { sendFeatureFlagEvents = sendEvents },
    })
end

for _, errorBit in { false, "absent", true } do
    h.test(
        `FeatureFlags: public failed reads, defaults and events with global errors {errorBit}`,
        function()
            local response = {
                flags = {
                    checkout = {
                        enabled = false,
                        variant = "failed-variant",
                        failed = true,
                        metadata = { id = 42, version = 7, payload = "failed-payload" },
                        reason = { description = "Evaluation failed" },
                    },
                    disabled = { enabled = false, failed = false },
                },
                featureFlags = { checkout = "mirror" },
                featureFlagPayloads = { checkout = "mirror-payload" },
                requestId = "request-1",
                errorsWhileComputingFlags = if errorBit == "absent" then nil else errorBit,
            }
            local sdk, events = server(response, true)
            h.expectTrue(sdk:ReloadFeatureFlags())
            local result = sdk:GetFeatureFlag(nil, "checkout")
            h.expectEqual(result, { key = "checkout", value = false, isEnabled = false })
            h.expectNil(sdk:GetFeatureFlagPayload(nil, "checkout"))
            h.expectTrue(sdk:IsFeatureEnabled(nil, "checkout", true))
            sdk:Flush()
            h.expectEqual(#events, 1, "failed reads deduplicate")
            local props = events[1].properties
            h.expectFalse(
                props["$feature_flag_response"],
                "missing false sentinel, not true default or variant"
            )
            h.expectEqual(
                props["$feature_flag_error"],
                if errorBit == true
                    then "evaluation_failed,errors_while_computing_flags"
                    else "evaluation_failed"
            )
            h.expectEqual(props["$feature_flag_id"], 42)
            h.expectEqual(props["$feature_flag_version"], 7)
            h.expectEqual(props["$feature_flag_reason"], "Evaluation failed")
            h.expectEqual(props["$feature_flag_request_id"], "request-1")
            h.expectFalse(
                sdk:IsFeatureEnabled(nil, "disabled", true),
                "healthy false defeats true default"
            )
            sdk:Flush()
            h.expectEqual(#events, 2)
            h.expectEqual(
                events[2].properties["$feature_flag_error"],
                if errorBit == true then "errors_while_computing_flags" else nil
            )
            h.expectTrue(sdk:IsFeatureEnabled(nil, "missing", true))
            sdk:Flush()
            h.expectEqual(#events, 2, "ordinary missing keys still do not emit")
            sdk:Shutdown()

            local scalar, scalarEvents = server(response, true)
            scalar:ReloadFeatureFlags()
            h.expectTrue(scalar:IsFeatureEnabled(nil, "checkout", true))
            scalar:Flush()
            h.expectEqual(
                #scalarEvents,
                1,
                "boolean getter emits failed read without structured getter"
            )
            h.expectFalse(scalarEvents[1].properties["$feature_flag_response"])
            scalar:Shutdown()

            local suppressed, suppressedEvents = server(response, false)
            suppressed:ReloadFeatureFlags()
            suppressed:GetFeatureFlag(nil, "checkout")
            h.expectTrue(suppressed:IsFeatureEnabled(nil, "checkout", true))
            suppressed:Flush()
            h.expectEqual(#suppressedEvents, 0, "event config suppresses failed reads")
            suppressed:Shutdown()
        end
    )
end

h.test("FeatureFlags: retained successful pair has no unused remote failure diagnostic", function()
    for _, value in { true, false, "blue" } do
        local response = {
            flags = {
                checkout = {
                    enabled = value ~= false,
                    variant = if type(value) == "string" then value else nil,
                    metadata = { payload = "successful-payload" },
                },
            },
        }
        local sdk, events = server(response, true)
        sdk:ReloadFeatureFlags()
        response.errorsWhileComputingFlags = true
        response.flags.checkout =
            { enabled = false, failed = true, metadata = { payload = "failed" } }
        response.featureFlags = { checkout = "failed-mirror" }
        response.featureFlagPayloads = { checkout = "failed-payload" }
        sdk:ReloadFeatureFlags()
        h.expectEqual(sdk:GetFeatureFlag(nil, "checkout").value, value)
        h.expectEqual(sdk:GetFeatureFlagPayload(nil, "checkout"), "successful-payload")
        sdk:Flush()
        h.expectEqual(#events, 1)
        h.expectEqual(events[1].properties["$feature_flag_error"], "errors_while_computing_flags")
        sdk:Shutdown()
    end
end)

for _, case in
    {
        { name = "an object", payload = '{"text":"Hi there!"}', expected = { text = "Hi there!" } },
        { name = "false", payload = "false", expected = false },
        { name = "zero", payload = "0", expected = 0 },
    }
do
    h.test(`FeatureFlags: public reads return a decoded {case.name} payload`, function()
        local sdk = server({
            flags = {
                greeting = {
                    enabled = true,
                    variant = "friendly",
                    metadata = { payload = case.payload },
                },
            },
        }, false)
        sdk:ReloadFeatureFlags()
        h.expectEqual(sdk:GetFeatureFlag(nil, "greeting").payload, case.expected)
        h.expectEqual(sdk:GetFeatureFlagPayload(nil, "greeting"), case.expected)
        sdk:Shutdown()
    end)
end

for _, case in
    {
        { name = "after the newer one", order = { 2, 1 } },
        { name = "before the newer one", order = { 1, 2 } },
    }
do
    h.test(`FeatureFlags: older reload response arriving {case.name} does not win`, function()
        local pending = {}
        local sdk = server(nil, false, function()
            table.insert(pending, coroutine.running())
            return coroutine.yield()
        end)
        for _ = 1, 2 do
            coroutine.wrap(function()
                sdk:ReloadFeatureFlags()
            end)()
        end
        for _, request in case.order do
            h.expectTrue((coroutine.resume(pending[request], {
                ok = true,
                body = { featureFlags = { checkout = `response-{request}` } },
            })))
        end
        h.expectEqual(sdk:GetFeatureFlag(nil, "checkout").value, "response-2")
        sdk:Shutdown()
    end)
end

local function recordingServer()
    local bodies = {}
    local sdk = server(nil, false, function(_, body)
        table.insert(bodies, body)
        return { ok = true, body = { flags = {} } }
    end)
    return sdk, bodies
end

h.test("FeatureFlags: ResetPersonPropertiesForFlags clears overrides and reloads", function()
    local sdk, bodies = recordingServer()
    sdk:SetPersonPropertiesForFlags(nil, { plan = "pro" })
    sdk:ResetPersonPropertiesForFlags(nil)
    h.expectEqual(#bodies, 2)
    h.expectEqual(bodies[1].person_properties.plan, "pro")
    h.expectNil(bodies[2].person_properties.plan)
    sdk:Shutdown()
end)

for _, case in
    {
        {
            name = "one group type",
            groupType = "company",
            expected = { guild = { rank = 1 } },
        },
        { name = "every group type", groupType = nil, expected = nil },
    }
do
    h.test(`FeatureFlags: ResetGroupPropertiesForFlags clears {case.name} and reloads`, function()
        local sdk, bodies = recordingServer()
        sdk:SetGroupPropertiesForFlags(nil, "company", { tier = "gold" }, false)
        sdk:SetGroupPropertiesForFlags(nil, "guild", { rank = 1 }, false)
        sdk:ResetGroupPropertiesForFlags(nil, case.groupType)
        h.expectEqual(#bodies, 1)
        h.expectEqual(bodies[1].group_properties, case.expected)
        sdk:Shutdown()
    end)
end

for _, case in
    {
        {
            name = "ResetPersonPropertiesForFlags",
            reset = function(sdk)
                sdk:ResetPersonPropertiesForFlags(nil, false)
            end,
        },
        {
            name = "ResetGroupPropertiesForFlags",
            reset = function(sdk)
                sdk:ResetGroupPropertiesForFlags(nil, nil, false)
            end,
        },
    }
do
    h.test(`FeatureFlags: {case.name} skips the reload when asked`, function()
        local sdk, bodies = recordingServer()
        case.reset(sdk)
        h.expectEqual(#bodies, 0)
        sdk:Shutdown()
    end)
end

for _, case in
    {
        {
            name = "a successful reload",
            result = { ok = true, body = { flags = {} } },
            loaded = true,
        },
        { name = "a failed reload", result = { ok = false, statusCode = 400 }, loaded = false },
    }
do
    h.test(`FeatureFlags: onFeatureFlagsLoaded runs after {case.name}`, function()
        local calls = {}
        local sdk = Fixture.server({
            fetchFlags = function()
                return case.result
            end,
            config = {
                onFeatureFlagsLoaded = function(distinctId, loaded)
                    table.insert(calls, { distinctId = distinctId, loaded = loaded })
                end,
            },
        })
        h.expectEqual(sdk:ReloadFeatureFlags("user-1"), case.loaded)
        h.expectEqual(calls, { { distinctId = "user-1", loaded = case.loaded } })
        sdk:Shutdown()
    end)
end

for _, case in
    {
        { name = "in order", order = { 1, 2 } },
        { name = "out of order", order = { 2, 1 } },
    }
do
    h.test(
        `FeatureFlags: onFeatureFlagsLoaded runs for every reload finishing {case.name}`,
        function()
            local pending = {}
            local calls = {}
            local sdk = Fixture.server({
                fetchFlags = function()
                    table.insert(pending, coroutine.running())
                    return coroutine.yield()
                end,
                config = {
                    sendFeatureFlagEvents = false,
                    onFeatureFlagsLoaded = function(distinctId, loaded)
                        table.insert(calls, { distinctId = distinctId, loaded = loaded })
                    end,
                },
            })
            for _ = 1, 2 do
                coroutine.wrap(function()
                    sdk:ReloadFeatureFlags("user-1")
                end)()
            end
            for _, request in case.order do
                h.expectTrue((coroutine.resume(pending[request], {
                    ok = true,
                    body = { featureFlags = { checkout = `response-{request}` } },
                })))
            end
            h.expectEqual(calls, {
                { distinctId = "user-1", loaded = true },
                { distinctId = "user-1", loaded = true },
            })
            h.expectEqual(sdk:GetFeatureFlag("user-1", "checkout").value, "response-2")
            sdk:Shutdown()
        end
    )
end

h.test("FeatureFlags: a throwing onFeatureFlagsLoaded does not fail the reload", function()
    local sdk = Fixture.server({
        response = { flags = { checkout = { enabled = true } } },
        config = {
            sendFeatureFlagEvents = false,
            onFeatureFlagsLoaded = function()
                error("boom")
            end,
        },
    })
    h.expectTrue(sdk:ReloadFeatureFlags("user-1"))
    h.expectTrue(sdk:IsFeatureEnabled("user-1", "checkout"))
    sdk:Shutdown()
end)

h.test("FeatureFlags: flag requests send the default person properties", function()
    local sdk, bodies = recordingServer()
    sdk:ReloadFeatureFlags("user-1")
    h.expectEqual(bodies[1].person_properties, {
        ["$lib"] = Version.LibraryName,
        ["$lib_version"] = Version.SdkVersion,
        ["$os_name"] = "Roblox",
    })
    sdk:Shutdown()
end)

return true
