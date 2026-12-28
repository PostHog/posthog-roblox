--!nonstrict
-- Pure feature-flag store. Operates on already-decoded /flags response tables, so
-- it has no Roblox dependency and is unit-testable in isolation.
--
-- A "store" is a plain table:
--   { values = { [key]: boolean|string },   -- resolved flag value
--     payloads = { [key]: any },             -- decoded JSON payload
--     details = { [key]: { id, version, reason, record } }, -- metadata (for $feature_flag_called)
--     requestId = string?,
--     evaluatedAt = number? }
--
-- `record` is the record of a /flags/?v=4 response as read by `readTypedFlag`: it keeps the
-- typed value, the reason code and the rule metadata.
--
-- Resolution: v4 (`flags`) takes priority over v3 (`featureFlags`). An error-free
-- response replaces all cached flags, so a flag missing from it reads as unset. A
-- response with `errorsWhileComputingFlags` is merged instead. Failed detailed
-- records never supply values or payloads, including via flat mirrors.
-- A response with no flags table keeps the cached flags. A
-- `quotaLimited` array that contains "feature_flags" wipes all cached flags.

local FlagCache = {}

function FlagCache.empty()
    return {
        values = {},
        payloads = {},
        details = {},
        failed = {},
        errorsWhileComputingFlags = false,
        requestId = nil,
        evaluatedAt = nil,
    }
end

-- `quotaLimited` lists every resource whose quota is spent, such as "recordings".
-- Only "feature_flags" means the response carries no flag evaluations.
local function limitsFeatureFlags(quotaLimited: any): boolean
    if type(quotaLimited) ~= "table" then
        return false
    end
    for _, resource in ipairs(quotaLimited) do
        if resource == "feature_flags" then
            return true
        end
    end
    return false
end

-- The fields of a typed record, with their JSON types. "integer" is a whole number.
local RECORD_FIELDS = { key = "string", failed = "boolean", reason = "table", metadata = "table" }
local REASON_FIELDS = { code = "string", condition_index = "integer", description = "string" }
local METADATA_FIELDS = {
    id = "integer",
    version = "integer",
    config_version = "integer",
    description = "string",
    has_experiment = "boolean",
    rule_type = "string",
    rule_id = "string",
    variant_key = "string",
    forced_variant = "boolean",
    experiment_id = "integer",
}

-- An empty array can't be told apart from an empty object after decoding.
local function isArray(value: any): boolean
    return type(value) == "table" and type(next(value)) == "number"
end

local function hasTypes(object: any, fields: { [string]: string }): boolean
    for name, expected in fields do
        local value = object[name]
        if value == nil then
            continue
        end
        if expected == "integer" then
            if type(value) ~= "number" or value % 1 ~= 0 then
                return false
            end
        elseif type(value) ~= expected or isArray(value) then
            return false
        end
    end
    return true
end

-- Whether a record comes from a server that does not serve /flags/?v=4. A decoded null is absent
-- in Luau, so a record without `value`, `enabled` and `variant` is a typed one with a null value.
local function isOlderRecord(flag: any): boolean
    return type(flag) == "table"
        and flag.value == nil
        and (flag.enabled ~= nil or flag.variant ~= nil)
end

local function isReadable(flag: any): boolean
    if type(flag) ~= "table" or not hasTypes(flag, RECORD_FIELDS) then
        return false
    end
    local value = flag.value
    if isArray(value) then
        return false
    end
    if type(value) == "number" and (value ~= value or math.abs(value) == math.huge) then
        return false
    end
    return hasTypes(flag.reason or {}, REASON_FIELDS)
        and hasTypes(flag.metadata or {}, METADATA_FIELDS)
end

-- Reads a typed record, which carries one `value` (boolean, string, number, object or null)
-- instead of `enabled` and `variant`. The rest of this module reads those, so they are derived
-- from the value. A record with a known field of the wrong JSON type can't be read and becomes
-- a disabled flag, so that it doesn't affect the other flags.
local function readTypedFlag(flag: any): any
    if not isReadable(flag) then
        return { enabled = false }
    end
    local value = flag.value
    local metadata = flag.metadata
    if flag.failed then
        value = nil
    elseif type(value) == "number" or type(value) == "table" then
        -- The value is its own payload, and one sent beside it is ignored.
        metadata = table.clone(metadata or {})
        metadata.payload = value
    end
    return {
        enabled = value ~= nil and value ~= false,
        variant = if type(value) == "string" then value else nil,
        failed = flag.failed,
        reason = flag.reason,
        metadata = metadata,
        record = { value = value, reason = flag.reason, metadata = flag.metadata },
    }
end

-- Resolves the value a v4 flag entry represents: a non-empty variant string, else
-- the boolean enabled state.
local function resolveV4Value(flag: any): boolean | string
    local variant = flag.variant
    if type(variant) == "string" and variant ~= "" then
        return variant
    end
    return flag.enabled == true
end

local function decodePayload(payload: any, decode: ((text: string) -> (boolean, any))?): any
    if decode and type(payload) == "string" then
        local ok, value = decode(payload)
        if ok then
            return value
        end
    end
    return payload
end

-- Whether a response has a flag without a typed value, as from a server that does not serve
-- /flags/?v=4.
function FlagCache.hasOlderRecords(response): boolean
    if type(response.flags) ~= "table" then
        return type(response.featureFlags) == "table" and next(response.featureFlags) ~= nil
    end
    for _, flag in response.flags do
        if isOlderRecord(flag) then
            return true
        end
    end
    return false
end

-- Applies a decoded /flags response to the store (in place).
function FlagCache.applyResponse(store, response, decode: ((text: string) -> (boolean, any))?)
    if type(response) ~= "table" then
        return
    end

    store.requestId = response.requestId
    store.evaluatedAt = response.evaluatedAt
    store.errorsWhileComputingFlags = response.errorsWhileComputingFlags == true

    -- Quota limited: clear everything, keep request metadata.
    if limitsFeatureFlags(response.quotaLimited) then
        table.clear(store.values)
        table.clear(store.payloads)
        table.clear(store.details)
        table.clear(store.failed)
        return
    end

    local partial = response.errorsWhileComputingFlags == true
    if
        not partial
        and (type(response.flags) == "table" or type(response.featureFlags) == "table")
    then
        table.clear(store.values)
        table.clear(store.payloads)
        table.clear(store.details)
        table.clear(store.failed)
    end

    local flags = {}
    local failedKeys = {}
    if type(response.flags) == "table" then
        for key, flag in response.flags do
            flags[key] = if isOlderRecord(flag) then flag else readTypedFlag(flag)
            if flags[key].failed == true then
                failedKeys[key] = true
            end
        end
    end

    local flatPayloads = if type(response.featureFlagPayloads) == "table"
        then response.featureFlagPayloads
        else {}

    -- v3 format, excluding mirrors of known failed detailed records.
    if type(response.featureFlags) == "table" then
        for key, value in response.featureFlags do
            if not failedKeys[key] then
                store.values[key] = value
                store.payloads[key] = nil
                store.details[key] = nil
                store.failed[key] = nil
            end
        end
    end
    for key, payload in flatPayloads do
        if not failedKeys[key] then
            store.payloads[key] = decodePayload(payload, decode)
        end
    end

    -- v4 format overrides v3 for matching keys.
    for key, flag in flags do
        local metadata = if type(flag.metadata) == "table" then flag.metadata else nil

        if flag.failed == true then
            if store.values[key] ~= nil then
                continue
            end
            store.failed[key] = true
            store.payloads[key] = nil
        else
            store.failed[key] = nil
            store.values[key] = resolveV4Value(flag)
            if metadata and metadata.payload ~= nil then
                store.payloads[key] = decodePayload(metadata.payload, decode)
            elseif flatPayloads[key] == nil then
                store.payloads[key] = nil
            end
        end

        local reason = flag.reason
        store.details[key] = if metadata
            then {
                id = metadata.id,
                version = metadata.version,
                reason = type(reason) == "table" and reason.description or nil,
                record = flag.record,
            }
            else nil
    end
end

function FlagCache.getValue(store, key: string): (boolean | string)?
    return store.values[key]
end

function FlagCache.getPayload(store, key: string): any?
    return store.payloads[key]
end

function FlagCache.getDetails(store, key: string): any?
    return store.details[key]
end

-- A flag is "enabled" when it is boolean true or a non-empty variant string.
function FlagCache.isEnabled(value: (boolean | string)?): boolean
    if type(value) == "string" then
        return value ~= ""
    end
    return value == true
end

return FlagCache
