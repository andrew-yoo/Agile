const ZOBRIST_SEED = 0x3141592653589793

function zobrist_keys(n::Int=(2*6*64+4+8+1))
    keys = Vector{UInt64}(undef, n)

    state = ZOBRIST_SEED

    for i in eachindex(keys)
        state = stateless_split_mix64(state)
        keys[i] = state
    end

    return keys
end

const ZOBRIST_KEYS = zobrist_keys()
const ZOBRIST_PIECES = reshape(ZOBRIST_KEYS[1:768], 2, 6, 64)
const ZOBRIST_CASTLE = ZOBRIST_KEYS[769:772]
const ZOBRIST_EP_FILE = ZOBRIST_KEYS[773:780]
const ZOBRIST_SIDE = ZOBRIST_KEYS[781]

function compute_hash(position::Position)::UInt64
    hash = UInt64(0)

    @inbounds for square in 0:63
        piece = Int(position.mailbox[square + 1])

        if piece != EMPTY
            if bit(square) & position.bitboards[WHITE_OCCUPANCY] != 0
                color = WHITE
            else
                color = BLACK
            end

            hash ⊻= ZOBRIST_PIECES[color, piece, square + 1] 
        end
    end

    for (right, key_index) in ((CASTLE_WK, 1), (CASTLE_WQ, 2), (CASTLE_BK, 3), (CASTLE_BQ, 4))
        if (position.castling & right) != 0
            hash ⊻= ZOBRIST_CASTLE[key_index]
        end
    end
    
    if position.ep != NO_SQUARE
        hash ⊻= ZOBRIST_EP_FILE[(Int(position.ep) & 7) + 1]
    end

    if position.side == BLACK
        hash ⊻= ZOBRIST_SIDE
    end

    return hash
end
