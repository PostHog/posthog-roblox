--!nonstrict
-- Default configuration values, shared constants, and config resolution.
--
-- This module has no internal requires so it can be unit-tested headlessly under
-- lune. The public config shape lives in Shared/Types (PostHog.Config).

local Defaults = {}

Defaults.HOST = "https://us.i.posthog.com"
Defaults.FLUSH_AT = 20
Defaults.FLUSH_INTERVAL_SECONDS = 30
Defaults.MAX_QUEUE_SIZE = 1000
Defaults.MAX_BATCH_SIZE = 50
Defaults.PRELOAD_FEATURE_FLAGS = true
Defaults.SEND_FEATURE_FLAG_EVENTS = true
Defaults.SEND_DEFAULT_PERSON_PROPERTIES_FOR_FLAGS = true
Defaults.FEATURE_FLAG_REQUEST_MAX_RETRIES = 1
Defaults.CAPTURE_LIFECYCLE_EVENTS = true
Defaults.CAPTURE_ERRORS = true
Defaults.ERROR_DEBOUNCE_SECONDS = 1
Defaults.PERSON_PROFILES = "identified_only"
Defaults.LOG_LEVEL = "warn"
Defaults.SERVER_DISTINCT_ID = "server"
Defaults.ALLOW_CLIENT_EVENTS = true
Defaults.CLIENT_RATE_LIMIT_PER_SECOND = 20
Defaults.MAX_CLIENT_PROPERTY_COUNT = 100

-- Wire / protocol constants.
Defaults.FLAGS_VERSION = 2
Defaults.REMOTE_NAME = "PostHogRelay"
Defaults.REQUEST_TIMEOUT_SECONDS = 10
-- BindToClose grants ~30s; leave headroom for the final batches.
Defaults.SHUTDOWN_FLUSH_BUDGET_SECONDS = 25
Defaults.RETRY_DELAY_SECONDS = 5
Defaults.MAX_RETRY_DELAY_SECONDS = 30

-- Event names. Lifecycle names are overridable; system ($-prefixed) ones are not.
Defaults.EVENTS = {
    PLAYER_JOINED = "player_joined",
    PLAYER_LEFT = "player_left",
    PLAYER_IDLE = "player_idle",
    SERVER_STARTED = "server_started",
    SERVER_SHUTDOWN = "server_shutdown",
    IDENTIFY = "$identify",
    CREATE_ALIAS = "$create_alias",
    GROUP_IDENTIFY = "$groupidentify",
    FEATURE_FLAG_CALLED = "$feature_flag_called",
    EXCEPTION = "$exception",
    SCREEN = "$screen",
}

local function coalesce(value: any, fallback: any): any
    if value == nil then
        return fallback
    end
    return value
end

function Defaults.projectToken(config): string?
    if type(config) ~= "table" then
        return nil
    end

    -- `apiKey` is the pre-0.2 name for `projectToken`, accepted as an alias.
    local projectToken = config.projectToken
    if projectToken == nil then
        projectToken = config.apiKey
    end
    if type(projectToken) ~= "string" or projectToken:match("^%s*$") then
        return nil
    end
    return projectToken
end

-- Fills a user config with defaults and validates it. Returns the resolved config.
-- Raises if the project token is missing or a numeric option is out of range.
function Defaults.resolve(config)
    assert(type(config) == "table", "PostHog config must be a table")

    local projectToken = Defaults.projectToken(config)
    assert(projectToken, "PostHog config.projectToken is required")

    local resolved = {
        projectToken = projectToken,
        host = coalesce(config.host, Defaults.HOST),
        flushAt = coalesce(config.flushAt, Defaults.FLUSH_AT),
        flushIntervalSeconds = coalesce(
            config.flushIntervalSeconds,
            Defaults.FLUSH_INTERVAL_SECONDS
        ),
        maxQueueSize = coalesce(config.maxQueueSize, Defaults.MAX_QUEUE_SIZE),
        maxBatchSize = coalesce(config.maxBatchSize, Defaults.MAX_BATCH_SIZE),
        preloadFeatureFlags = coalesce(config.preloadFeatureFlags, Defaults.PRELOAD_FEATURE_FLAGS),
        sendFeatureFlagEvents = coalesce(
            config.sendFeatureFlagEvents,
            Defaults.SEND_FEATURE_FLAG_EVENTS
        ),
        sendDefaultPersonPropertiesForFlags = coalesce(
            config.sendDefaultPersonPropertiesForFlags,
            Defaults.SEND_DEFAULT_PERSON_PROPERTIES_FOR_FLAGS
        ),
        featureFlagRequestMaxRetries = coalesce(
            config.featureFlagRequestMaxRetries,
            Defaults.FEATURE_FLAG_REQUEST_MAX_RETRIES
        ),
        captureLifecycleEvents = coalesce(
            config.captureLifecycleEvents,
            Defaults.CAPTURE_LIFECYCLE_EVENTS
        ),
        captureErrors = coalesce(config.captureErrors, Defaults.CAPTURE_ERRORS),
        errorDebounceSeconds = coalesce(
            config.errorDebounceSeconds,
            Defaults.ERROR_DEBOUNCE_SECONDS
        ),
        personProfiles = coalesce(config.personProfiles, Defaults.PERSON_PROFILES),
        serverDistinctId = coalesce(config.serverDistinctId, Defaults.SERVER_DISTINCT_ID),
        -- `enableClientRelay` is the pre-0.2 name for `allowClientEvents`.
        allowClientEvents = coalesce(
            config.allowClientEvents,
            coalesce(config.enableClientRelay, Defaults.ALLOW_CLIENT_EVENTS)
        ),
        clientRateLimitPerSecond = coalesce(
            config.clientRateLimitPerSecond,
            Defaults.CLIENT_RATE_LIMIT_PER_SECOND
        ),
        maxClientPropertyCount = coalesce(
            config.maxClientPropertyCount,
            Defaults.MAX_CLIENT_PROPERTY_COUNT
        ),
        logLevel = coalesce(config.logLevel, Defaults.LOG_LEVEL),
        storage = config.storage,
        beforeSend = config.beforeSend,
        onFeatureFlagsLoaded = config.onFeatureFlagsLoaded,
    }

    assert(
        resolved.beforeSend == nil or type(resolved.beforeSend) == "function",
        "config.beforeSend must be a function"
    )
    assert(
        resolved.onFeatureFlagsLoaded == nil or type(resolved.onFeatureFlagsLoaded) == "function",
        "config.onFeatureFlagsLoaded must be a function"
    )

    assert((resolved.flushAt :: number) >= 1, "config.flushAt must be at least 1")
    assert(
        (resolved.flushIntervalSeconds :: number) >= 1,
        "config.flushIntervalSeconds must be at least 1"
    )
    assert((resolved.maxQueueSize :: number) >= 1, "config.maxQueueSize must be at least 1")
    assert((resolved.maxBatchSize :: number) >= 1, "config.maxBatchSize must be at least 1")
    assert(
        (resolved.featureFlagRequestMaxRetries :: number) >= 0,
        "config.featureFlagRequestMaxRetries must be at least 0"
    )

    -- Normalize the host: strip any trailing slash so we can append paths cleanly.
    resolved.host = (resolved.host :: string):gsub("/+$", "")

    return resolved
end

return Defaults
