const SEE_PIECE_VALUES = (88, 309, 331, 494, 980, 0)

@inline function see_value(piece::Int)::Int
    return @inbounds SEE_PIECE_VALUES[piece]
end

@inline function attackers_to(position::Position, square::Int, occupancy::UInt64)::UInt64
    bitboards = position.bitboards

    white_occupancy = bitboards[WHITE_OCCUPANCY]
    black_occupancy = bitboards[BLACK_OCCUPANCY]

    # For white pawns attacking a square equivalent to use the black PAWN_ATTACKS and vice versa
    pawn_attackers = (@inbounds(PAWN_ATTACKS[BLACK][square + 1]) & bitboards[PAWN] & white_occupancy) | (@inbounds(PAWN_ATTACKS[WHITE][square + 1]) & bitboards[PAWN] & black_occupancy)

    knight_attackers = @inbounds(KNIGHT_ATTACKS[square + 1]) & bitboards[KNIGHT]
    king_attackers = @inbounds(KING_ATTACKS[square + 1] & bitboards[KING])

    bishop_attackers = bishop_attacks(square, occupancy) & (bitboards[BISHOP] | bitboards[QUEEN])
    rook_attackers = rook_attacks(square, occupancy) & (bitboards[ROOK] | bitboards[QUEEN])

    return pawn_attackers | knight_attackers | king_attackers | bishop_attackers | rook_attackers
end

@inline function see_gain(position::Position, move::Move)::Int
    if move.flag == flag.CASTLE
        return 0
    elseif move.flag == flag.EP
        return SEE_PIECE_VALUES[PAWN]
    end

    victim = Int(@inbounds(position.mailbox[move.to + 1]))
    
    if victim == EMPTY
        value = 0
    else
        value = SEE_PIECE_VALUES[victim]
    end

    if flag.PROMO_N <= Int(move.flag) <= flag.PROMO_Q
        value += SEE_PIECE_VALUES[Int(move.flag)] - SEE_PIECE_VALUES[PAWN] # Promoting loses the pawn
    end

    return value
end

function see_ge(position::Position, move::Move, threshold::Int = 0)::Bool
    if move.flag == flag.CASTLE
        return threshold <= 0
    end

    from = Int(move.from)
    to = Int(move.to)

    exchange_balance = see_gain(position, move) - threshold
    
    # If the balance is already negative, recaptures can only make it worse
    if exchange_balance < 0
        return false
    end

    # Piece is recaptured
    if flag.PROMO_N <= Int(move.flag) <= flag.PROMO_Q
        next_piece = Int(move.flag)
    else
        next_piece = Int(@inbounds(position.mailbox[from + 1]))
    end

    exchange_balance = SEE_PIECE_VALUES[next_piece] - exchange_balance
    
    # If the balance is ≤ 0, don't need to consider more recaptures
    if exchange_balance <= 0
        return true
    end

    bitboards = position.bitboards

    # Occupancy bitboard from after the move
    occupied = ((bitboards[WHITE_OCCUPANCY] | bitboards[BLACK_OCCUPANCY]) ⊻ bit(from)) | bit(to)

    if move.flag == flag.EP
        if Int(position.side) == WHITE
            capture_square = to - 8
        else
            capture_square = to + 8
        end

        occupied ⊻= bit(capture_square)
    end

    diagonal_sliders = bitboards[BISHOP] | bitboards[QUEEN]
    orthogonal_sliders = bitboards[ROOK] | bitboards[QUEEN]

    attackers = attackers_to(position, to, occupied)
    side = Int(position.side)

    result = 1 # Good for moving side

    while true
        side = 3 - side

        # Don't consider attackers from squares that are no longer occupied, as they may have been traded already
        attackers &= occupied

        if side == WHITE
            moving_occupancy = bitboards[WHITE_OCCUPANCY]
        else
            moving_occupancy = bitboards[BLACK_OCCUPANCY]
        end

        attackers_moving = attackers & moving_occupancy

        if attackers_moving == 0
            break
        end

        # Change "winning" side
        result ⊻= 1

        # Pawn SEE
        attacker_bit = attackers_moving & bitboards[PAWN]

        if attacker_bit != 0
            exchange_balance = SEE_PIECE_VALUES[PAWN] - exchange_balance

            if exchange_balance < result
                break
            end

            occupied ⊻= attacker_bit & (~attacker_bit + UInt64(1))

            attackers |= bishop_attacks(to, occupied) & diagonal_sliders

            continue
        end

        # Knight SEE
        attacker_bit = attackers_moving & bitboards[KNIGHT]

        if attacker_bit != 0
            exchange_balance = SEE_PIECE_VALUES[KNIGHT] - exchange_balance

            if exchange_balance < result
                break
            end

            occupied ⊻= attacker_bit & (~attacker_bit + UInt64(1))

            continue
        end

        # Bishop SEE
        attacker_bit = attackers_moving & bitboards[BISHOP]

        if attacker_bit != 0
            exchange_balance = SEE_PIECE_VALUES[BISHOP] - exchange_balance

            if exchange_balance < result
                break
            end

            occupied ⊻= attacker_bit & (~attacker_bit + UInt64(1))

            attackers |= bishop_attacks(to, occupied) & diagonal_sliders

            continue
        end

        # Rook SEE
        attacker_bit = attackers_moving & bitboards[ROOK]

        if attacker_bit != 0
            exchange_balance = SEE_PIECE_VALUES[ROOK] - exchange_balance

            if exchange_balance < result
                break
            end

            occupied ⊻= attacker_bit & (~attacker_bit + UInt64(1))

            attackers |= rook_attacks(to, occupied) & orthogonal_sliders

            continue
        end

        # Queen SEE
        attacker_bit = attackers_moving & bitboards[QUEEN]

        if attacker_bit != 0
            exchange_balance = SEE_PIECE_VALUES[QUEEN] - exchange_balance

            if exchange_balance < result
                break
            end

            occupied ⊻= attacker_bit & (~attacker_bit + UInt64(1))

            attackers |= bishop_attacks(to, occupied) & diagonal_sliders
            attackers |= rook_attacks(to, occupied) & orthogonal_sliders

            continue
        end

        # King SEE
        if side == WHITE
            opposing_occupancy = bitboards[BLACK_OCCUPANCY]
        else
            opposing_occupancy = bitboards[WHITE_OCCUPANCY]
        end
        
        if (attackers & opposing_occupancy) != 0
            return (result ⊻ 1) != 0
        else
            return result != 0
        end
    end

    return result != 0
end
