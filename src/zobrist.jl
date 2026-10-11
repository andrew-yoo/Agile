const ZOBRIST_SEED = 0x3141592653589793

function split_mix64(seed::UInt64)
    z = seed + 0x9e3779b97f4a7c15

    z = (z ⊻ (z >> 30)) * 0xbf58476d1ce4e5b9
    z = (z ⊻ (z >> 27)) * 0x94d049bb133111eb

    return z ⊻ (z >> 31)
end

function zobrist_stream(n::Int)
    keys = Vector{UInt64}{undef, n}

    state = ZOBRIST_SEED

    for i in 1:n
        state = split_mix64(state)
        keys[i] = state
    end

    return keys
end
