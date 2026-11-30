-- Seeded RNG for the A-Life simulation (Park-Miller "minimal standard", multiplier 48271).
-- The state is one integer below 2^31, so it serialises as a plain number, and every
-- product stays below 2^53, so the sequence is exact on any Lua with double numbers.
-- The simulation never calls math.random: the same seed gives the same world.
local M = 2147483647
local A = 48271

local Rng = {}
Rng.__index = Rng

function Rng.new(seed)
    local s = math.floor(tonumber(seed) or 1) % M
    if s == 0 then s = 1 end
    return setmetatable({ state = s }, Rng)
end

-- Uniform in [0, 1).
function Rng:next()
    self.state = (self.state * A) % M
    return (self.state - 1) / (M - 1)
end

-- Uniform integer in [lo, hi].
function Rng:int(lo, hi)
    if hi <= lo then return lo end
    return lo + math.floor(self:next() * (hi - lo + 1))
end

return Rng
