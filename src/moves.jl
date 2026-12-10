@inline function occupancies(position::Position)
    if position.side == WHITE
        moving_occupancy = position.bitboards[WHITE_OCCUPANCY]
        opposing_occupancy = position.bitboards[BLACK_OCCUPANCY]
    else
        opposing_occupancy = position.bitboards[WHITE_OCCUPANCY]
        moving_occupancy = position.bitboards[BLACK_OCCUPANCY]
    end

    return moving_occupancy, opposing_occupancy
end

function generate_moves(position::Position)::Vector{Move}
    moves = Move[]
    sizehint!(moves, 64)

    return generate_moves!(moves, position)
end

function generate_moves!(moves::Vector{Move}, position::Position)
    empty!(moves)

    us, them = occupancies(position::Position)
    occupied = us | them

    generate_pawn_moves!(moves, position, us, them, ~occupied, false)
    generate_piece_moves!(moves, position, us, occupied, ~us)
    generate_castling_moves!(moves, position, us, occupied)

    return moves
end

function generate_captures!(moves::Vector{Move}, position::Position)
    empty!(moves)

    us, them = occupancies(position)
    occupied = us | them

    generate_pawn_moves!(moves, position, us, them, ~occupied, true)
    generate_piece_moves!(moves, position, us, occupied, them)
    
    return moves
end

function add_promos!(moves::Vector{Move}, from::Int, to::Int)::Nothing
    for flag in (flag.PROMO_N, flag.PROMO_B, flag.PROMO_R, flag.PROMO_Q)
        push!(moves, Move(UInt8(from), UInt8(to), flag, 0))
    end

    return nothing
end

@inline function add_moves_from!(moves::Vector{Move}, from::Int, targets::UInt64)
    while targets > 0
        to = trailing_zeros(targets)

        targets &= targets - UInt64(1)

        push!(moves, Move(UInt8(from), UInt8(to), flag.QUIET, 0))
    end

    return nothing
end

@inline function add_pawn_moves!(moves::Vector{Move}, targets::UInt64, δ::Int, move_flag::UInt8)::Nothing
    while targets > 0
        to = trailing_zeros(targets)

        targets &= targets - UInt64(1)

        push!(moves, Move(UInt8(to - δ), UInt8(to), move_flag, 0))
    end

    return nothing
end

@inline function add_pawn_promos!(moves::Vector{Move}, targets::UInt64, δ::Int)
    while targets > 0
        to = trailing_zeros(targets)

        targets &= targets - UInt64(1)

        add_promos!(moves, to - δ, to)
    end

    return nothing
end

@inline function add_pawn_captures!(moves::Vector{Move}, targets::UInt64, δ::Int, promo_rank::UInt64)
    add_pawn_promos!(moves, targets & promo_rank, δ)
    add_pawn_moves!(moves, targets & ~promo_rank, δ, flag.QUIET)

    return nothing
end

@inline function add_ep!(moves::Vector{Move}, position::Position, pawns::UInt64, attacking_color::Int8)
    ep = Int(position.ep)

    if ep == NO_SQUARE
        return nothing
    end

    attackers = pawns & PAWN_ATTACKS[attacking_color][ep + 1]
    
    while attackers > 0
        from = trailing_zeros(attackers)
        
        attackers &= attackers - UInt64(1)
        push!(moves, Move(UInt8(from), UInt8(ep), flag.EP, 0))
    end

    return nothing    
end

@inline function generate_pawn_moves!(moves::Vector{Move}, position::Position, us::UInt64, them::UInt64, empty::UInt64, captures::Bool)
    bitboards = position.bitboards
    our_pawns = bitboards[PAWN] & us

    if our_pawns == 0
        return nothing
    end

    if position.side == WHITE
        # Bitboard of all squares pawns can reach in a single step
        single = north(our_pawns) & empty

        if !captures
            add_pawn_moves!(moves, single & ~RANK_8, 8, flag.QUIET) # non-promo single moves
            add_pawn_moves!(moves, north(single & RANK_3) & empty, 16, flag.QUIET) # double push for pawns that were just on their starting square
        end

        add_pawn_promos!(moves, single & RANK_8, 8)
        add_pawn_captures!(moves, nw(our_pawns) & them, 7, RANK_8)
        add_pawn_captures!(moves, ne(our_pawns) & them, 9, RANK_8)
        add_ep!(moves, position, our_pawns, BLACK)

    else
        single = south(our_pawns) & empty

        if !captures
            add_pawn_moves!(moves, single & ~RANK_1, -8, flag.QUIET)
            add_pawn_moves!(moves, south(single & RANK_6) & empty, -16, flag.QUIET)
        end

        add_pawn_promos!(moves, single & RANK_1, -8)
        add_pawn_captures!(moves, se(our_pawns) & them, -7, RANK_1)
        add_pawn_captures!(moves, sw(our_pawns) & them, -9, RANK_1)
        add_ep!(moves, position, our_pawns, WHITE)
    end

    return nothing
end

@inline function generate_step_moves!(moves::Vector{Move}, position::Position, us::UInt64, targets::UInt64, attacks, piece)
    our_pieces = position.bitboards[piece] & us

    while our_pieces > 0
        from = trailing_zeros(our_pieces)

        our_pieces &= our_pieces - UInt64(1)

        tos = attacks[from + 1] & targets
        
        add_moves_from!(moves, from, tos)
    end

    return nothing
end

@inline function generate_slider_moves!(moves::Vector{Move}, pieces::UInt64, occupied::UInt64, targets::UInt64, attacks)
    while pieces > 0
        from = trailing_zeros(pieces)

        pieces &= pieces - UInt64(1)

        tos = attacks(from, occupied) & targets

        add_moves_from!(moves, from, tos)
    end

    return nothing
end

function generate_bishop_moves!(moves::Vector{Move}, position::Position, us::UInt64, occupied::UInt64, targets::UInt64)
    bitboards = position.bitboards

    our_pieces = (bitboards[BISHOP] | bitboards[QUEEN]) & us
    generate_slider_moves!(moves, our_pieces, occupied, targets, bishop_attacks)

    return nothing
end

function generate_rook_moves!(moves::Vector{Move}, position::Position, us::UInt64, occupied::UInt64, targets::UInt64)
    bitboards = position.bitboards

    our_pieces = (bitboards[ROOK] | bitboards[QUEEN]) & us 
    generate_slider_moves!(moves, our_pieces, occupied, targets, rook_attacks)

    return nothing
end

@inline function generate_piece_moves!(moves::Vector{Move}, position::Position, us::UInt64, occupied::UInt64, targets::UInt64)
    generate_step_moves!(moves, position, us, targets, KNIGHT_ATTACKS, KNIGHT)
    generate_step_moves!(moves, position, us, targets, KING_ATTACKS, KING)

    generate_rook_moves!(moves, position, us, occupied, targets)
    generate_bishop_moves!(moves, position, us, occupied, targets)

    return nothing
end

@inline function add_castling_moves!(moves::Vector{Move}, position::Position, us::UInt64, occupied::UInt64, king_from::Int, rook_from::Int)::Nothing
    king_from_bit = bit(king_from)
    rook_from_bit = bit(rook_from)

    if ((position.bitboards[KING] & us & king_from_bit) == 0) || ((position.bitboards[ROOK] & us & rook_from_bit) == 0)
        return nothing
    end

    king_to, rook_to = castling_to(king_from, rook_from)

    if king_from == king_to
        king_between = UInt64(0)
    else
        king_between = @inbounds(BETWEEN[king_from + 1, king_to + 1]) | bit(king_to)
    end

    if rook_from == rook_to
        rook_between = UInt64(0)
    else
        rook_between = @inbounds(BETWEEN[rook_from + 1, rook_to + 1]) | bit(rook_to)
    end

    obstacles = (king_between | rook_between) & ~(king_from_bit | rook_from_bit)

    if obstacles & occupied != 0
        return nothing
    end

    opposing_color = 3 - Int(position.side)

    # Can't castle while in check
    if is_attacked(position, king_from, opposing_color)
        return nothing
    end

    # Can't castle through check
    obstacles_occupancy = occupied & ~(king_from_bit | rook_from_bit)

    remaining_squares = king_between

    while remaining_squares > 0
        square = trailing_zeros(remaining_squares)
        remaining_squares &= remaining_squares - UInt64(1)

        if is_attacked(position, square, opposing_color, obstacles_occupancy)
            return nothing
        end
    end

    push!(moves, Move(UInt8(king_from), UInt8(king_to), flag.CASTLE, 0))
    return nothing
end

@inline function generate_castling_moves!(moves::Vector{Move}, position::Position, us::UInt64, occupied::UInt64)::Nothing
    if position.side == WHITE
        if position.castling & CASTLE_WK != 0
            add_castling_moves!(moves, position, us, occupied, 4, 7)
        end

        if position.castling & CASTLE_WQ != 0
            add_castling_moves!(moves, position, us, occupied, 4, 0)
        end
    else
        if position.castling & CASTLE_BK != 0
            add_castling_moves!(moves, position, us, occupied, 60, 63)
        end

        if position.castling & CASTLE_BQ != 0
            add_castling_moves!(moves, position, us, occupied, 60, 56)
        end
    end

    return nothing
end
