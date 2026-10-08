const PIECE_VALUES = (
    100,
    300,
    350,
    500,
    900,
    0
)

function evaluate(position::Position)::Int
    bitboards = position.bitboards

    score = 0

    @inbounds for piece in 1:6
        white_score = count_ones(bitboards[piece] & bitboards[WHITE_OCCUPANCY])
        black_score = count_ones(bitboards[piece] & bitboards[BLACK_OCCUPANCY])

        score += PIECE_VALUES[piece] * (white_score - black_score)
    end

    if position.side == WHITE
        return score
    else
        return - score
    end
end