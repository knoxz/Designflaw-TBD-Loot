-- Tiny test framework. Same files run offline (tests/run.py) and in game (/tbd selftest).
local _, ns = ...

local T = { list = {} }
ns.T = T

-- req: the requirement ID(s) the test covers, e.g. "REQ-PRIO-02"
function T.add(req, name, fn)
    T.list[#T.list + 1] = { req = req, name = name, fn = fn }
end

local function show(v)
    if type(v) == "table" then
        local ok, s = pcall(ns.Codec.Encode, v)
        return ok and s or tostring(v)
    end
    return tostring(v)
end

function T.eq(actual, expected, msg)
    if actual ~= expected then
        error((msg and msg .. ": " or "") .. "expected " .. show(expected) .. ", got " .. show(actual), 2)
    end
end

function T.same(actual, expected, msg)
    local a, e = ns.Codec.Encode(actual), ns.Codec.Encode(expected)
    if a ~= e then error((msg and msg .. ": " or "") .. "expected " .. e .. ", got " .. a, 2) end
end

function T.ok(v, msg)
    if not v then error(msg or "expected true", 2) end
end

-- A synced world: one shared log, events with increasing time.
function T.World(startT)
    local w = { store = {}, t = startT or 1700000000 }
    w.log = ns.Log.New(w.store)
    function w:ev(author, kind, data, t)
        if t then self.t = t else self.t = self.t + 60 end
        local ev = self.log:Create(author, kind, data or {}, self.t)
        return ev
    end
    function w:state() return ns.Replay.Run(self.log:Sorted()) end
    function w:verdict(ev) return self:state().verdicts[ns.Log.Id(ev.a, ev.n)] end
    function w:okay(ev) local v = self:verdict(ev); return v and v.ok end
    return w
end

-- Common setup: roster owned by "Olga Owner", officer "Otto Officer", and the usual test raiders as members
-- (REQ-ROLE-10). Owner and officer are not members. Attendance counts from the first raid (graceWeeks and minWeeks 0)
-- unless the test sets them.
T.OWNER, T.OFFICER = "Olga Owner", "Otto Officer"
T.MEMBERS = { "Anna Alpha", "Bert Beta", "Carl Gamma", "Dora Delta", "Erik Absent" }
function T.Roster(w, settings, members)
    local s = { graceWeeks = 0, minWeeks = 0 }
    for k, v in pairs(settings or {}) do s[k] = v end
    w:ev(T.OWNER, "ROSTER_CREATE", { guild = "TBD", settings = s })
    w:ev(T.OWNER, "OFFICER_ADD", { player = T.OFFICER })
    if members ~= false then w:ev(T.OWNER, "MEMBER_ADD", { players = members or T.MEMBERS }) end
end

function T.Run()
    local passed, failed, failures = 0, 0, {}
    for _, t in ipairs(T.list) do
        local ok, err = pcall(t.fn)
        if ok then
            passed = passed + 1
        else
            failed = failed + 1
            failures[#failures + 1] = { req = t.req, name = t.name, err = tostring(err) }
        end
    end
    return { passed = passed, failed = failed, failures = failures, total = #T.list }
end
