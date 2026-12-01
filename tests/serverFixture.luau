--!nonstrict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local Fixture = {}

-- Load the actual Roblox-bound modules with service/module references supplied by
-- the fixture; no production source is rewritten. HTTP and lifecycle are mocked.
local function loadModule(path, scriptNode, environment)
    local env = table.clone(environment or {})
    env.script = scriptNode
    env.require = function(module)
        return module
    end
    return luau.load(fs.readFile(path), { environment = env, debugName = path })()
end

function Fixture.server(opts)
    opts = opts or {}
    local delivered = {}
    local shared = {
        Defaults = require("../src/Shared/Defaults"),
        Json = {
            tryDecode = function(text)
                return pcall(serde.decode, "json", text)
            end,
        },
        Logger = require("../src/Shared/Logger"),
        Uuid = require("../src/Shared/Uuid"),
        RetryPolicy = require("../src/Shared/RetryPolicy"),
        Version = require("../src/Shared/Version"),
        Sanitize = require("../src/Shared/Sanitize"),
        Types = {},
    }
    local modules = {
        Parent = { Shared = shared },
        FlagCache = require("../src/Server/FlagCache"),
        PlayerState = require("../src/Server/PlayerState"),
        EventQueue = require("../src/Server/EventQueue"),
        Session = require("../src/Server/Session"),
        BeforeSend = require("../src/Server/BeforeSend"),
        ExceptionBuilder = require("../src/Server/ExceptionBuilder"),
        Storage = { MemoryStorage = require("../src/Server/Storage/MemoryStorage") },
        Context = {
            new = function()
                return {
                    base = function()
                        return {}
                    end,
                }
            end,
        },
        Transport = {
            new = function()
                return {
                    fetchFlags = opts.fetchFlags or function()
                        return { ok = true, body = opts.response }
                    end,
                    sendBatch = function(_, batch)
                        for _, event in batch.batch do
                            table.insert(delivered, event)
                        end
                        return { ok = true, statusCode = 200 }
                    end,
                }
            end,
        },
        Autocapture = {
            new = function()
                return { start = function() end, stop = function() end }
            end,
        },
        ErrorTracking = {},
        RelayServer = {},
    }
    local environment = {
        task = {
            spawn = function(fn)
                coroutine.wrap(fn)()
            end,
            wait = function()
                coroutine.yield()
            end,
        },
    }
    modules.FeatureFlags =
        loadModule("src/Server/FeatureFlags.luau", { Parent = modules }, environment)
    modules.PlayerRegistry = loadModule("src/Server/PlayerRegistry.luau", { Parent = modules })
    environment.game = {
        GetService = function()
            return {
                IsServer = function()
                    return true
                end,
            }
        end,
        BindToClose = function() end,
    }
    environment.Random = {
        new = function()
            return {
                NextInteger = function()
                    return 42
                end,
            }
        end,
    }
    environment.DateTime = {
        now = function()
            return {
                UnixTimestampMillis = 1700000000000,
                ToIsoDate = function()
                    return "2023-11-14T22:13:20Z"
                end,
            }
        end,
    }
    local config = {
        projectToken = "phc_test",
        captureErrors = false,
        captureLifecycleEvents = false,
        allowClientEvents = false,
        preloadFeatureFlags = false,
        logLevel = "none",
    }
    for key, value in opts.config or {} do
        config[key] = value
    end
    local sdk = loadModule("src/Server/init.luau", modules, environment)
    sdk:Init(config)
    return sdk, delivered
end

return Fixture
