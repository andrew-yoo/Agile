@inline function stateless_split_mix64(seed::UInt64)
    z = seed + 0x9e3779b97f4a7c15

    z = (z ⊻ (z >> 30)) * 0xbf58476d1ce4e5b9
    z = (z ⊻ (z >> 27)) * 0x94d049bb133111eb

    return z ⊻ (z >> 31)
end

mutable struct SplitMix64
    state::UInt64
end

@inline function stateful_split_mix_64(rng::SplitMix64)::UInt64
    rng.state += 0x9e3779b97f4a7c15
    z = rng.state

    z = (z ⊻ (z >> 30)) * 0xbf58476d1ce4e5b9
    z = (z ⊻ (z >> 27)) * 0x94d049bb133111eb

    return z ⊻ (z >> 31)
end

# Modulo bias is negligible
@inline function rand_index!(rng::SplitMix64, n::Int)
    return Int(stateful_split_mix_64(rng) % UInt64(n)) + 1
end