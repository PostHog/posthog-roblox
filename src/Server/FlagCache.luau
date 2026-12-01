--!nonstrict
-- Pure feature-flag store. Operates on already-decoded /flags response tables, so
-- it has no Roblox dependency and is unit-testable in isolation.
--
-- A "store" is a plain table:
--   { values = { [key]: boolean|string },   -- resolved flag value
--     payloads = { [key]: any },             -- decoded JSON payload
--     details = { [key]: { id, version, reason } }, -- v4 metadata (for $feature_flag_called)
--     requestId = string?,
--     evaluatedAt = number? }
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

    local failedKeys = {}
    if type(response.flags) == "table" then
        for key, flag in response.flags do
            if type(flag) == "table" and flag.failed == true then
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
    if type(response.flags) == "table" then
        for key, flag in response.flags do
            if type(flag) == "table" then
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
                    }
                    else nil
            end
        end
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
