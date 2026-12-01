--!nonstrict
-- Pure builder for PostHog `$exception` event properties.
--
-- Roblox surfaces errors as strings (a message and a traceback), so this follows
-- the PostHog Unity SDK's "log string" parsing path rather than its typed-exception
-- path. No Roblox dependency, so it is unit-testable in isolation.

local MAX_STACK_FRAMES = 50

local ExceptionBuilder = {}

local function trim(text: string): string
    return (text:gsub("^%s*(.-)%s*$", "%1"))
end

-- Parses a single traceback line into a stack frame, or nil if it is not a frame.
local function parseLine(line: string)
    line = trim(line)
    if line == "" or line == "Stack Begin" or line == "Stack End" then
        return nil
    end

    -- Legacy form: Script 'ServerScriptService.Main', Line 23 - function foo
    local source, lineNumber, funcPart = line:match("^Script '(.-)',%s*Line (%d+)%s*%-?%s*(.*)$")

    if not source then
        -- Common form: ServerScriptService.Main:23 function foo  (or no function)
        source, lineNumber, funcPart = line:match("^(.-):(%d+)%s*(.*)$")
    end

    if not source then
        return nil
    end

    local functionName = nil
    if funcPart and funcPart ~= "" then
        functionName = trim((funcPart:gsub("^function%s+", "")))
        if functionName == "" or functionName == "-" then
            functionName = nil
        end
    end

    local frame = {
        platform = "custom",
        lang = "luau",
        filename = source,
        abs_path = source,
        lineno = tonumber(lineNumber),
        in_app = true,
    }
    if functionName then
        frame["function"] = functionName
    end
    return frame
end

-- Parses a Roblox traceback string into an ordered list of stack frames.
function ExceptionBuilder.parseTraceback(trace: string?): { any }
    local frames = {}
    if type(trace) ~= "string" or trace == "" then
        return frames
    end

    for line in trace:gmatch("[^\r\n]+") do
        if #frames >= MAX_STACK_FRAMES then
            break
        end
        local frame = parseLine(line)
        if frame then
            table.insert(frames, frame)
        end
    end

    return frames
end

-- Normalizes the public CaptureException input: a plain message string or a
-- structured { type?, message, trace? } table (Types.ExceptionInput). An explicit
-- trace argument wins over a trace carried in the table. Any other value is
-- stringified. Returns (message, trace, exceptionType).
function ExceptionBuilder.normalize(exception: any, trace: string?): (string, string?, string?)
    if type(exception) == "table" then
        local message = if type(exception.message) == "string" then exception.message else ""
        local tableTrace = if type(exception.trace) == "string" then exception.trace else nil
        local exceptionType = if type(exception.type) == "string" then exception.type else nil
        return message, trace or tableTrace, exceptionType
    end
    if type(exception) == "string" then
        return exception, trace, nil
    end
    if exception == nil then
        return "", trace, nil
    end
    return tostring(exception), trace, nil
end

local function encodePathSegment(text: string): string
    return (
        text:gsub("[^%w%-%._~]", function(char)
            return string.format("%%%02X", string.byte(char))
        end)
    )
end

function ExceptionBuilder.personUrl(host: string, projectToken: string, distinctId: string): string
    local appHost = host:gsub("%.i%.", ".")
    return `{appHost}/project/{projectToken}/person/{encodePathSegment(distinctId)}`
end

-- Builds the `$exception` event properties.
-- opts: {
--   handled: boolean?,        -- true for manual CaptureException, false for global handler
--   exceptionType: string?,   -- defaults to "Error"
--   mechanismType: string?,   -- defaults based on `handled`
-- }
function ExceptionBuilder.build(message: string?, trace: string?, opts: any?)
    opts = opts or {}

    local handled = opts.handled == true
    local exceptionType = opts.exceptionType or "Error"
    local value = message or ""
    local frames = ExceptionBuilder.parseTraceback(trace)
    local mechanismType = opts.mechanismType
        or (if handled then "generic" else "roblox.ScriptContext")

    return {
        ["$exception_type"] = exceptionType,
        ["$exception_message"] = value,
        ["$exception_level"] = "error",
        ["$exception_handled"] = handled,
        ["$exception_source"] = "roblox_sdk",
        ["$exception_list"] = {
            {
                type = exceptionType,
                value = value,
                mechanism = {
                    type = mechanismType,
                    handled = handled,
                    source = "roblox",
                    synthetic = true,
                },
                stacktrace = {
                    type = "raw",
                    frames = frames,
                },
            },
        },
    }
end

return ExceptionBuilder
