local _, ns = ...
local T, N = ns.T, ns.Names

T.add("REQ-NAME-01", "canonical name stays", function()
    T.eq(N.Normalize("Cline Gloomhaunt"), "Cline Gloomhaunt")
end)

T.add("REQ-NAME-02", "hyphen form becomes space form", function()
    T.eq(N.Normalize("Cline-Gloomhaunt"), "Cline Gloomhaunt")
end)

T.add("REQ-NAME-03", "server label is dropped", function()
    T.eq(N.Normalize("Cline-Gloomhaunt-ClassicBetaPvP2", "Classic Beta PvP 2"), "Cline Gloomhaunt")
    T.eq(N.Normalize("Cline Gloomhaunt-ClassicBetaPvP2", "ClassicBetaPvP2"), "Cline Gloomhaunt")
    T.eq(N.Normalize("Cline-Gloomhaunt-Whatever"), "Cline Gloomhaunt")
end)

T.add("REQ-NAME-04", "spaces are trimmed and collapsed", function()
    T.eq(N.Normalize("  Cline    Gloomhaunt "), "Cline Gloomhaunt")
end)

T.add("REQ-NAME-05", "bare first name resolves only when unique", function()
    T.eq(N.Normalize("Cline"), "Cline")
    T.eq(N.ResolveFirst("Cline", { "Cline Gloomhaunt", "Bob Smith" }), "Cline Gloomhaunt")
    T.eq(N.ResolveFirst("Cline", { "Cline Gloomhaunt", "Cline Other" }), "Cline")
    T.eq(N.ResolveFirst("Cline-Gloomhaunt", {}), "Cline Gloomhaunt")
end)

T.add("REQ-NAME-06", "whisper and unit spellings", function()
    T.eq(N.ForWhisper("Cline Gloomhaunt"), "Cline-Gloomhaunt")
    T.eq(N.ForWhisper("Cline-Gloomhaunt-X"), "Cline-Gloomhaunt")
    T.eq(N.ForUnit("Cline-Gloomhaunt"), "Cline Gloomhaunt")
end)

T.add("REQ-NAME-08", "bad input gives nil", function()
    T.eq(N.Normalize(nil), nil)
    T.eq(N.Normalize(""), nil)
    T.eq(N.Normalize("   "), nil)
    T.eq(N.Normalize(42), nil)
end)

T.add("REQ-UI-13", "suggestions: word starts first, then any match; case-insensitive; capped", function()
    local names = { "Bert Beta", "Anna Alpha", "Albert Zett", "Cline Gloomhaunt", "Anna Alpha", "Carl Gamma" }
    T.same(N.Match(names, "al"), { "Albert Zett", "Anna Alpha" })
    T.same(N.Match(names, "BERT"), { "Bert Beta", "Albert Zett" })
    T.same(N.Match(names, "gamma"), { "Carl Gamma" })
    T.same(N.Match(names, "anna-al"), { "Anna Alpha" })
    T.same(N.Match(names, "  "), {})
    T.same(N.Match(names, "a", 2), { "Albert Zett", "Anna Alpha" })
    T.same(N.Match(names, "%."), {}, "no pattern characters")
end)
