const DEFAULT_HASH_SIZE = 16

const TT_BOUND_NONE = 0x00
const TT_BOUND_LOWER = 0x01 # Fail-high (score ≥ beta)
const TT_BOUND_UPPER = 0x02 # Fail-low (score ≤ alpha)
const TT_BOUND_EXACT = 0x03

const TT_NO_MOVE = 0xFFFF

struct TTEntry
    key::UInt64
    move::UInt16
    score::Int16
    static_eval::Int16
    depth::UInt8
    flags::UInt8
end
@assert sizeof(TTEntry) == 16

const TTEntry_empty = TTEntry(0, TT_NO_MOVE, 0, 0, 0, 0)

@inline tt_flags(b::UInt8, g::UInt8, pv::Bool) = (b & 0x03) | ((g & 0x1F) << 2) | (UInt8(pv) << 7)
@inline tt_bound(f::UInt8) = f & 0x03
@inline tt_generation(f::UInt8) = (f >> 2) & 0x1F
@inline tt_is_pv(f::UInt8) = (f >> 7) == 0x01

@inline pack_move(m::Move)::UInt16 = (UInt16(m.from) << 10) | (UInt16(m.to) << 4) | UInt16(m.flag)
@inline unpack_move(p::UInt16)::Move = Move(UInt8((p >> 10) & 0x3F), UInt8((p >> 4) & 0x3F), UInt8(p & 0x07), Int32(0))

mutable struct TranspositionTable
    entries::Vector{TTEntry}
    generation::UInt8
end

# TT with default size
const TT = TranspositionTable(fill(TTEntry_empty, DEFAULT_HASH_SIZE << 16), 0x00)

@inline tt_index(key::UInt64) = Int(key & UInt64(length(TT.entries) - 1)) + 1

function tt_resize!(mb::Int)
    count = (mb * 1024 * 1024) ÷ sizeof(TTEntry)
    count = 1 << floor(Int, log2(max(1, count)))
    TT.entries = fill(TTEntry_empty, count)
    TT.generation = 0x00
end

function tt_clear!()
    fill!(TT.entries, TTEntry_empty)
    TT.generation = 0x00
end

@inline tt_new_generation!() = (TT.generation = (TT.generation + 0x01) & 0x1F)

function tt_probe(key::UInt64, ply::Int)
    entry = @inbounds TT.entries[tt_index(key)]
    entry.key == key || return nothing

    score = Int(entry.score)
    if score > MATE - 1000
        score -= ply
    elseif score < -(MATE - 1000)
        score += ply
    end

    if entry.move == TT_NO_MOVE
        move = nothing
    else
        move = unpack_move(entry.move)
    end

    return (move, score, Int(entry.static_eval),
            Int(entry.depth), tt_bound(entry.flags), tt_is_pv(entry.flags))
end

function tt_store!(key::UInt64, move::Union{Nothing,Move}, score::Int, static_eval::Int,
                   depth::Int, bound::UInt8, ply::Int, is_pv::Bool)
    index = tt_index(key)
    entry = @inbounds TT.entries[index]

    adjusted = score
    if adjusted > MATE - 1000
        adjusted += ply
    elseif adjusted < -(MATE - 1000)
        adjusted -= ply
    end

    if isnothing(move) && entry.key == key
        packed = entry.move # keep old move on fail-low
    elseif isnothing(move)
        packed = TT_NO_MOVE
    else
        packed = pack_move(move)
    end

    if entry.depth < depth || tt_generation(entry.flags) ≠ TT.generation
        safe_score = Int16(clamp(adjusted, - 32767, 32767))
        safe_eval = Int16(clamp(static_eval, - 32767, 32767))
        @inbounds TT.entries[index] = TTEntry(key, packed, safe_score, safe_eval, UInt8(depth), tt_flags(bound, TT.generation, is_pv))
    end
end

function tt_hashfull()::Int
    sample = min(length(TT.entries), 1000)

    if sample == 0
        return 0
    end

    used = 0
    generation = TT.generation

    @inbounds for i in 1:sample
        entry = TT.entries[i]

        if (entry.key ≠ 0) && (tt_generation(entry.flags) == generation)
            used += 1
        end
    end
    return (used * 1000) ÷ sample
end
