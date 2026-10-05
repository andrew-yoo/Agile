function is_attacked(position::Position, target_square::Int, attacking_color::Int)::Bool
    bitboards = position.bitboards

    all_occupied_squares = bitboards[WHITE_OCCUPANCY] | bitboards[BLACK_OCCUPANCY]

    if attacking_color == WHITE
        attacking_pieces = bitboards[WHITE_OCCUPANCY]
    else
        attacking_pieces = bitboards[BLACK_OCCUPANCY]
    end

    opposite_color = 3 - attacking_color

    # Check pawn attacks
    pawn_attackers = PAWN_ATTACKS[opposite_color][target_square + 1] & bitboards[PAWN] & attacking_pieces
    if pawn_attackers != 0
        return true
    end

    # Check knight attacks
    knight_attackers = KNIGHT_ATTACKS[opposite_color][target_square + 1] & bitboards[KNIGHT] & attacking_pieces
    if knight_attackers != 0
        return true
    end

    # Check king attacks
    king_attackers = KING_ATTACKS[opposite_color][target_square + 1] & bitboards[KING] & attacking_pieces
    if king_attackers != 0
        return true
    end

    # Check rook/queen attacks
    rook_attackers = rook_attacks(target_square, all_occupied_squares) & (bitboards[ROOK] | bitboards[QUEEN]) & attacking_pieces
    if rook_attackers != 0
        return true
    end

    # Check bishop/queen attacks
    bishop_attackers = bishop_attacks(target_square, all_occupied_squares) & (bitboards[BISHOP] | bitboards[QUEEN]) & attacking_pieces
    if bishop_attackers != 0
        return true
    end

    return false
end
