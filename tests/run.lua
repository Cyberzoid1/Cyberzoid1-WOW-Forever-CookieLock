-- Runs every test: lua tests/run.lua
-- Needs only Lua itself (5.1 or newer), not WoW.
local root = (arg and arg[0] or "tests/run.lua"):gsub("\\", "/"):match("^(.*)tests/run%.lua$") or ""

local T = {root = root, tests = {}}

function T.test(name, run)
    T.tests[#T.tests + 1] = {name = T.area .. ": " .. name, run = run}
end

function T.equal(actual, expected, what)
    if actual ~= expected then
        error(("%s: expected %s, got %s"):format(what or "value", tostring(expected), tostring(actual)), 2)
    end
end

-- Loads one of the addon's files the way WoW does, with its shared table.
function T.load(file, ns)
    local chunk = assert(loadfile(root .. "CookieLock/" .. file))
    chunk("CookieLock", ns)
    return ns
end

for _, spec in ipairs({"model_spec", "addon_spec", "sync_spec"}) do
    assert(loadfile(root .. "tests/" .. spec .. ".lua"))(T)
end

local failed = 0
for _, test in ipairs(T.tests) do
    local ok, message = xpcall(test.run, function(err)
        return tostring(err) .. "\n" .. debug.traceback("", 2)
    end)
    if not ok then
        failed = failed + 1
        print("FAILED  " .. test.name .. "\n        " .. message)
    end
end
print(("%d tests, %d failed"):format(#T.tests, failed))
os.exit(failed == 0 and 0 or 1)
