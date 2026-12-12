-- Offline runner: loads the Core, Locales and tests files listed in the TOC and runs every test.
-- Run from the addon folder with tests/run.py (Lua 5.1 via lupa). Returns the number of failed tests.
local ns = {}
local files = {}
for line in io.lines("Designflaw TBD Loot.toc") do
    line = line:gsub("\r", "")
    if line:match("^Core\\") or line:match("^Locales\\") or line:match("^tests\\") then
        files[#files + 1] = (line:gsub("\\", "/"))
    end
end

for _, file in ipairs(files) do
    local chunk, err = loadfile(file)
    if not chunk then
        print("LOAD ERROR " .. err)
        return 1
    end
    chunk("Designflaw TBD Loot", ns)
end

local result = ns.T.Run()
for _, f in ipairs(result.failures) do
    print(("FAIL [%s] %s\n     %s"):format(f.req, f.name, f.err))
end

-- coverage: requirement IDs named by tests
local covered = {}
for _, t in ipairs(ns.T.list) do
    for id in t.req:gmatch("REQ%-%u+%-%d+") do covered[id] = true end
end
local ids = {}
for id in pairs(covered) do ids[#ids + 1] = id end
table.sort(ids)

print(("%d passed, %d failed, %d tests, %d requirements covered"):format(result.passed, result.failed, result.total, #ids))
if arg_verbose then print(table.concat(ids, " ")) end
return result.failed
