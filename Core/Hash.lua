-- Hash without a bit library (REQ-LOG-14): two polynomial hashes mod primes below 2^31.
-- Detects accidents and casual edits. It is not cryptographic and does not claim to be.
local _, ns = ...

local byte, format = string.byte, string.format

local P1, P2 = 2147483647, 2147483629
local M1, M2 = 131, 137

function ns.Hash(s)
    local h1, h2 = 7, 11
    local len = #s
    local i = 1
    while i <= len do
        local last = i + 7
        if last > len then last = len end
        local bytes = { byte(s, i, last) }
        for j = 1, #bytes do
            local b = bytes[j]
            h1 = (h1 * M1 + b) % P1
            h2 = (h2 * M2 + b) % P2
        end
        i = last + 1
    end
    -- mix in the length so prefixes differ more
    h1 = (h1 * M1 + len % 256) % P1
    h2 = (h2 * M2 + len % 256) % P2
    return format("%08x%08x", h1, h2)
end
