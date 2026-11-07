const HISTORY_MAX = 16384
const HISTORY_BONUS_FACTOR = 300
const HISTORY_BONUS_SUBTRACT = 250
const HISTORY_BONUS_MAX = 1200

struct QuietHistory
    scores::Array{Int32, 3}
end

QuietHistory() = QuietHistory(zeros(Int32, 2, 64, 64))

@inline function history_bonus(depth::Int)::Int32
    return Int32(clamp(HISTORY_BONUS_FACTOR * depth - HISTORY_BONUS_SUBTRACT, 0, HISTORY_BONUS_MAX))
end

@inline function quiet_history_score(quiet_history::QuietHistory, side::Int, move::Move)::Int32
    row = Int(move.from) + 1
    col = Int(move.to) + 1

    @inbounds return quiet_history.scores[side, row, col]
end

@inline function update_quiet_history!(quiet_history::QuietHistory, side::Int, move::Move, bonus::Int32)::Nothing
    row = Int(move.from) + 1
    col = Int(move.to) + 1

    entry = @inbounds quiet_history.scores[side, row, col]

    updated = entry + bonus - entry * abs(bonus) ÷ Int32(HISTORY_MAX)

    @inbounds quiet_history.scores[side, row, col] = clamp(updated, - Int32(HISTORY_MAX), Int32(HISTORY_MAX))

    return nothing
end
