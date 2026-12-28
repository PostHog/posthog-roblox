--!nonstrict
-- Typed records of a /flags/?v=4 response.

local h = require("./helper")
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Fixture = require("./serverFixture")
local Defaults = require("../src/Shared/Defaults")
local Version = require("../src/Shared/Version")
local FlagCache = require("../src/Server/FlagCache")
local PlayerState = require("../src/Server/PlayerState")

-- Copied unchanged from posthog-sdk-test-harness; SOURCE.json names the release.
local FIXTURES = "tests/fixtures/feature_flag_rules_v2/"

local function fixture(name: string): any
    return serde.decode("json", fs.readFile(FIXTURES .. name))
end

-- A decoded null is absent in Luau, but the reader cases list the fields to set to null.
local NULL = "(null)"

local function readersFixture(): any
    local text = fs.readFile(FIXTURES .. "readers.json")
    return serde.decode("json", (string.gsub(text, ":%s*null", `: "{NULL}"`)))
end

local function dropNulls(value: any): any
    if type(value) ~= "table" then
        return if value == NULL then nil else value
    end
    for key, item in value do
        value[key] = dropNulls(item)
    end
    return value
end

local function tryDecode(text: string): (boolean, any)
    return pcall(serde.decode, "json", text)
end

-- Applies a JSON response, as the SDK does after decoding it.
local function apply(json: string, store: any?): any
    store = store or FlagCache.empty()
    FlagCache.applyResponse(store, serde.decode("json", json), tryDecode)
    return store
end

local function splitPointer(root: any, pointer: string): (any, string)
    local path = string.split(pointer, "/")
    local target = root
    for index = 2, #path - 1 do
        target = target[path[index]]
    end
    return target, path[#path]
end

h.test("FlagsResponseV4: the request asks for version 4", function()
    local url
    local json = {
        encode = function()
            return "{}"
        end,
    }
    local modules = { Parent = { Parent = { Shared = { Defaults = Defaults, Json = json } } } }
    local Transport = Fixture.loadModule("src/Server/Transport.luau", modules, {
        game = {
            GetService = function()
                return {
                    RequestAsync = function(_, request)
                        url = request.Url
                        return { Success = true, StatusCode = 200, Body = "" }
                    end,
                }
            end,
        },
    })
    local transport = Transport.new({ host = "https://us.i.posthog.com" })
    transport:fetchFlags({})
    h.expectEqual(url, "https://us.i.posthog.com/flags/?v=4")
end)

h.test("FlagsResponseV4: contract fixtures are unchanged", function()
    for name, file in fixture("SOURCE.json").files do
        h.expectEqual(serde.hash("sha256", fs.readFile(FIXTURES .. name)), file.sha256, name)
    end
end)

for _, scenario in readersFixture().cases do
    h.test(`FlagsResponseV4: {scenario.id}`, function()
        local body = readersFixture().templates[scenario.template]
        for _, pointer in scenario.remove or {} do
            local target, name = splitPointer(body, pointer)
            target[name] = nil
        end
        for pointer, value in scenario.set or {} do
            local target, name = splitPointer(body, pointer)
            target[name] = value
        end
        local store = FlagCache.empty()
        FlagCache.applyResponse(store, dropNulls(body), tryDecode)

        local expected = dropNulls(scenario.reader)
        local key = expected.requested_key
        local value = FlagCache.getValue(store, key)
        if expected.error_code == "FLAG_NOT_FOUND" then
            h.expectNil(value)
        elseif expected.error_code == "GENERAL" then
            h.expectNil(value)
            h.expectNil(FlagCache.getPayload(store, key))
            h.expectTrue(store.failed[key])
            h.expectNil(FlagCache.getDetails(store, key).record.value)
        elseif expected.error_code == "PARSE_ERROR" then
            h.expectFalse(value)
            h.expectNil(FlagCache.getPayload(store, key))
        else
            h.expectEqual(value, expected.value)
        end
    end)
end

h.test("FlagsResponseV4: value fixtures give the older value and payload", function()
    for _, scenario in fixture("v2_value_evaluation.json").cases do
        if scenario.expected.status ~= "success" then
            continue
        end
        local store = FlagCache.empty()
        local metadata = { id = 401, config_version = 2 }
        FlagCache.applyResponse(
            store,
            { flags = { garden = { value = scenario.expected.value, metadata = metadata } } },
            tryDecode
        )
        h.expectEqual(FlagCache.getValue(store, "garden"), scenario.legacy.value, scenario.id)
        h.expectEqual(FlagCache.getPayload(store, "garden"), scenario.legacy.payload, scenario.id)
        h.expectEqual(
            FlagCache.getDetails(store, "garden").record.value,
            scenario.expected.value,
            scenario.id
        )
    end
end)

for _, case in
    {
        { value = "true", expected = true, payload = { a = 1 } },
        { value = "false", expected = false, payload = { a = 1 } },
        { value = "null", expected = false, payload = { a = 1 } },
        { value = '"blue"', expected = "blue", payload = { a = 1 } },
        { value = "0", expected = true, payload = 0 },
        { value = '{"columns":2}', expected = true, payload = { columns = 2 } },
    }
do
    h.test(`FlagsResponseV4: value {case.value} beside a sent payload`, function()
        local metadata = '{"id":1,"payload":"{\\"a\\":1}"}'
        local store = apply(`\{"flags":\{"garden":\{"value":{case.value},"metadata":{metadata}}}}`)
        h.expectEqual(FlagCache.getValue(store, "garden"), case.expected)
        h.expectEqual(FlagCache.getPayload(store, "garden"), case.payload)
        h.expectEqual(
            FlagCache.getDetails(store, "garden").record.metadata.payload,
            '{"a":1}',
            "the stored record is as sent"
        )
    end)
end

for _, record in
    {
        '"on"',
        "[]",
        '{"value":[1]}',
        '{"value":[null,1]}',
        '{"value":true,"key":1}',
        '{"value":true,"failed":"no"}',
        '{"value":true,"reason":"text"}',
        '{"value":true,"reason":{"code":1}}',
        '{"value":true,"reason":{"condition_index":0.5}}',
        '{"value":true,"reason":{"description":false}}',
        '{"value":true,"reason":[1]}',
        '{"value":true,"metadata":"text"}',
        '{"value":true,"metadata":[1]}',
        '{"value":true,"metadata":{"id":"1"}}',
        '{"value":true,"metadata":{"version":1.5}}',
        '{"value":true,"metadata":{"config_version":"2"}}',
        '{"value":true,"metadata":{"description":1}}',
        '{"value":true,"metadata":{"has_experiment":1}}',
        '{"value":true,"metadata":{"rule_type":1}}',
        '{"value":true,"metadata":{"rule_id":1}}',
        '{"value":true,"metadata":{"variant_key":1}}',
        '{"value":true,"metadata":{"forced_variant":"yes"}}',
        '{"value":true,"metadata":{"experiment_id":"9"}}',
    }
do
    h.test(`FlagsResponseV4: {record} reads as disabled and leaves other flags alone`, function()
        local store = apply(`\{"flags":\{"garden":{record},"sibling":\{"value":"blue"}}}`)
        h.expectFalse(FlagCache.getValue(store, "garden"))
        h.expectEqual(FlagCache.getValue(store, "sibling"), "blue")
    end)
end

h.test("FlagsResponseV4: a number that is not finite reads as disabled", function()
    for _, value in { math.huge, -math.huge, 0 / 0 } do
        local store = FlagCache.empty()
        FlagCache.applyResponse(store, { flags = { garden = { value = value } } })
        h.expectFalse(FlagCache.getValue(store, "garden"))
    end
end)

h.test("FlagsResponseV4: only a failed record keeps the cached value", function()
    local blue = '{"value":"blue","metadata":{"payload":"1"}}'
    local store = apply(`\{"flags":\{"failed":{blue},"unreadable":{blue},"absent":{blue}}}`)
    apply(
        '{"errorsWhileComputingFlags":true,"flags":{"failed":{"value":"red","failed":true},"unreadable":{"value":[1]}}}',
        store
    )
    for _, key in { "failed", "absent" } do
        h.expectEqual(FlagCache.getValue(store, key), "blue", key)
        h.expectEqual(FlagCache.getPayload(store, key), 1, key)
    end
    h.expectFalse(FlagCache.getValue(store, "unreadable"))
    h.expectNil(FlagCache.getPayload(store, "unreadable"))
end)

h.test("FlagsResponseV4: an older record ignores rule context", function()
    local store = apply(
        '{"flags":{"garden":{"enabled":true,"variant":"blue","metadata":{"id":1,"rule_type":7}}}}'
    )
    h.expectEqual(FlagCache.getValue(store, "garden"), "blue")
    h.expectNil(FlagCache.getDetails(store, "garden").record)
end)

for _, case in
    {
        { json = '{"flags":{"a":{"value":null}}}', expected = false },
        { json = '{"flags":{"a":{"value":[1]}}}', expected = false },
        { json = '{"flags":{}}', expected = false },
        { json = '{"flags":{"a":{"value":1},"b":{"enabled":false}}}', expected = true },
        { json = '{"featureFlags":{"a":true}}', expected = true },
        { json = "{}", expected = false },
    }
do
    h.test(`FlagsResponseV4: older records in {case.json}`, function()
        h.expectEqual(FlagCache.hasOlderRecords(serde.decode("json", case.json)), case.expected)
    end)
end

h.test("FlagsResponseV4: older records are logged once per client", function()
    local FeatureFlags = Fixture.loadModule("src/Server/FeatureFlags.luau", {
        Parent = {
            FlagCache = FlagCache,
            Parent = {
                Shared = {
                    Defaults = Defaults,
                    Json = { tryDecode = tryDecode },
                    Version = Version,
                    RetryPolicy = require("../src/Shared/RetryPolicy"),
                },
            },
        },
    })
    local logged = 0
    local flags = FeatureFlags.new({
        config = Defaults.resolve({ projectToken = "phc_test" }),
        transport = {
            fetchFlags = function()
                return { ok = true, body = { flags = { garden = { enabled = true } } } }
            end,
        },
        logger = {
            debug = function(_, message)
                if string.find(message, "v=4", 1, true) then
                    logged += 1
                end
            end,
        },
    })
    local player = PlayerState.new("player")
    flags:reload(player)
    flags:reload(player)
    h.expectEqual(logged, 1)
end)

h.test("FlagsResponseV4: typed and older records send the same event", function()
    local captured = {}
    for _, record in { { value = "blue" }, { enabled = true, variant = "blue" } } do
        record.reason = { code = "condition_match", condition_index = 0, description = "Matched" }
        record.metadata = { id = 5, version = 3 }
        local sdk, events = Fixture.server({
            response = { requestId = "request-1", flags = { garden = record } },
            config = { sendFeatureFlagEvents = true },
        })
        sdk:ReloadFeatureFlags()
        h.expectEqual(sdk:GetFeatureFlag(nil, "garden").variant, "blue")
        sdk:Flush()
        local properties = {}
        for name, value in events[1].properties do
            if string.find(name, "$feature_flag", 1, true) then
                properties[name] = value
            end
        end
        table.insert(captured, properties)
        sdk:Shutdown()
    end
    h.expectEqual(captured[1]["$feature_flag_reason"], "Matched")
    h.expectEqual(captured[1], captured[2])
end)

return true
