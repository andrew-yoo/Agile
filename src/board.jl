function is_attacked(position::Position, target_square::Int, attacking_color::Int)::Bool
    bitboards = position.bitboards

    @inbounds begin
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
        knight_attackers = KNIGHT_ATTACKS[target_square + 1] & bitboards[KNIGHT] & attacking_pieces
        if knight_attackers != 0
            return true
        end

        # Check king attacks
        king_attackers = KING_ATTACKS[target_square + 1] & bitboards[KING] & attacking_pieces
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
end

@inline function king_square(position::Position, color::Int)::Int
    if color == WHITE
        occupancy = WHITE_OCCUPANCY
    else
        occupancy = BLACK_OCCUPANCY
    end

    @inbounds king_bits = position.bitboards[KING] & position.bitboards[occupancy]

    return trailing_zeros(king_bits)
end

@inline function in_check(position::Position, color::Int)::Bool
    return is_attacked(position, king_square(position, color), 3 - color)
end

function make_move(position::Position, move::Move)::Position
    bitboards = position.bitboards
    mailbox = position.mailbox

    moving_color = Int(position.side)
    opposing_color = 3 - moving_color

    if moving_color == WHITE
        moving_occupancy_index = WHITE_OCCUPANCY
        opposing_occupancy_index = BLACK_OCCUPANCY
    else
        moving_occupancy_index = BLACK_OCCUPANCY
        opposing_occupancy_index = WHITE_OCCUPANCY
    end

    from_square = Int(move.from)
    to_square = Int(move.to)

    from_bit = bit(from_square)
    to_bit = bit(to_square)

    moving_piece = Int(mailbox[from_square + 1])
    captured_piece = Int(mailbox[to_square + 1])

    # 1. Handle captures
    if move.flag == flag.EP
        if moving_color == WHITE
            captured_pawn_square = to_square - 8
        else
            captured_pawn_square = to_square + 8
        end

        captured_pawn_bit = bit(captured_pawn_square)

        # Remove captured pawn from pawn bitboard
        updated_pawn_bitboard = bitboards[PAWN] & ~captured_pawn_bit

        bitboards = setindex(bitboards, updated_pawn_bitboard, PAWN)

        # Remove captured pawn from opponent occupancy bitboard
        updated_opposing_occupancy = bitboards[opposing_occupancy_index] & ~captured_pawn_bit

        bitboards = setindex(bitboards, updated_opposing_occupancy, opposing_occupancy_index)

        # Remove captured pawn from mailbox
        mailbox = setindex(mailbox, EMPTY, captured_pawn_square + 1)
    elseif captured_piece != EMPTY
        # Remove captured piece from its bitboard
        captured_piece_bitboard = bitboards[captured_piece] & ~to_bit

        bitboards = setindex(bitboards, captured_piece_bitboard, captured_piece)

        # Remove captured piece from opponent's occupancy
        updated_opposing_occupancy = bitboards[opposing_occupancy_index] & ~to_bit

        bitboards = setindex(bitboards, updated_opposing_occupancy, opposing_occupancy_index)
    end

    # 2. Move the piece
    updated_piece_bitboard = (bitboards[moving_piece] & ~from_bit) | to_bit

    bitboards = setindex(bitboards, updated_piece_bitboard, moving_piece)

    updated_occupancy = (bitboards[moving_occupancy_index] & ~from_bit) | to_bit
    
    bitboards = setindex(bitboards, updated_occupancy, moving_occupancy_index)

    mailbox = setindex(mailbox, UInt8(moving_piece), to_square + 1)

    mailbox = setindex(mailbox, EMPTY, from_square + 1)

    # 3. Handle promotions
    is_promotion = (flag.PROMO_N <= move.flag <= flag.PROMO_Q)

    if is_promotion
        promoted_piece = Int(move.flag)

        # Remove pawn
        updated_pawn_bitboard = bitboards[PAWN] & ~to_bit

        bitboards = setindex(bitboards, updated_pawn_bitboard, PAWN)

        # Add new promoted piece
        updated_promoted_bitboard = bitboards[promoted_piece] | to_bit

        bitboards = setindex(bitboards, updated_promoted_bitboard, promoted_piece)

        # Store promoted piece in mailbox
        mailbox = setindex(mailbox, UInt8(promoted_piece), to_square + 1)
    end

    # 4. Move rook during castling
    if move.flag == flag.CASTLE
        rook_from_square = 0
        rook_to_square = 0

        if to_square == 6
            # White O-O
            rook_from_square = 7
            rook_to_square = 5

        elseif to_square == 2
            # White O-O-O
            rook_from_square = 0
            rook_to_square = 3

        elseif to_square == 62
            # Black O-O
            rook_from_square = 63
            rook_to_square = 61

        elseif to_square == 58
            # Black O-O-O
            rook_from_square = 56
            rook_to_square = 59
        end

        rook_from_bit = bit(rook_from_square)
        rook_to_bit = bit(rook_to_square)

        # Move rook on rook bitboard
        updated_rook_bitboard = (bitboards[ROOK] & ~rook_from_bit) | rook_to_bit

        bitboards = setindex(bitboards, updated_rook_bitboard, ROOK)

        # Move rook on occupancy bitboard
        updated_moving_occupancy = (bitboards[moving_occupancy_index] & ~rook_from_bit) | rook_to_bit

        bitboards = setindex(bitboards, updated_moving_occupancy, moving_occupancy_index)

        # Update rook on mailbox
        mailbox = setindex(mailbox, EMPTY, rook_from_square + 1)
        mailbox = setindex(mailbox, UInt8(ROOK), rook_to_square + 1)
    end

    # 5. Update castling rights
    castling_rights = UInt8(position.castling)
    
    # Moving the king revokes both castling rights
    if moving_piece == KING
        if moving_color == WHITE
            castling_rights &= ~(CASTLE_WK | CASTLE_WQ)
        else
            castling_rights &= ~(CASTLE_BK | CASTLE_BQ)
        end
    end

    # Moving a rook revokes only one castling right
    rook_start_squares = ((0,  CASTLE_WQ), (7,  CASTLE_WK), (56, CASTLE_BQ), (63, CASTLE_BK))

    for (rook_square, castling_right) in rook_start_squares
        if from_square == rook_square || to_square == rook_square
            castling_rights &= ~castling_right
        end
    end

    # 6. Set en passant square if applicable
    en_passant_square = NO_SQUARE

    if (moving_piece == PAWN) && (abs(to_square - from_square) == 16)
        en_passant_square = UInt8((from_square + to_square) >> 1)
    end

    # 7. Update move counters
    if (moving_piece == PAWN) || (captured_piece != EMPTY) || (move.flag == flag.EP)
        halfmove_clock = UInt16(0)
    else
        halfmove_clock = position.halfmove + UInt16(1)
    end

    if moving_color == WHITE
        fullmove_number = position.fullmove
    else
        fullmove_number = position.fullmove + UInt16(1)
    end

    # 8. Update hash
    new_hash = position.hash
    new_hash ⊻= ZOBRIST_SIDE

    for (right, key_index) in ((CASTLE_WK, 1),(CASTLE_WQ, 2),(CASTLE_BK, 3),(CASTLE_BQ, 4))
        if Int(position.castling & right) != 0
            new_hash ⊻= ZOBRIST_CASTLE[key_index]
        end

        if Int(castling_rights & right) != 0
            new_hash ⊻= ZOBRIST_CASTLE[key_index]
        end
    end

    if position.ep != NO_SQUARE
        new_hash ⊻= ZOBRIST_EP_FILE[(Int(position.ep) & 7) + 1]
    end

    if en_passant_square != NO_SQUARE
        new_hash ⊻= ZOBRIST_EP_FILE[(Int(en_passant_square) & 7) + 1]
    end

    new_hash ⊻= ZOBRIST_PIECES[moving_color, moving_piece, from_square + 1]
    new_hash ⊻= ZOBRIST_PIECES[moving_color, moving_piece, to_square + 1]

    if move.flag == flag.EP
        new_hash ⊻= ZOBRIST_PIECES[opposing_color, PAWN, captured_pawn_square + 1]

    elseif captured_piece != EMPTY
        new_hash ⊻= ZOBRIST_PIECES[opposing_color, captured_piece, to_square + 1]
    end

    if is_promotion
        new_hash ⊻= ZOBRIST_PIECES[moving_color, PAWN, to_square + 1]
        new_hash ⊻= ZOBRIST_PIECES[moving_color, promoted_piece, to_square + 1]
    end

    if move.flag == flag.CASTLE
        new_hash ⊻= ZOBRIST_PIECES[moving_color, ROOK, rook_from_square + 1]
        new_hash ⊻= ZOBRIST_PIECES[moving_color, ROOK, rook_to_square + 1]
    end


    return Position(
        bitboards, 
        UInt8(opposing_color),
        castling_rights,
        en_passant_square,
        halfmove_clock,
        fullmove_number,
        mailbox,
        new_hash)
end

@inline function make_null_move(position::Position)::Position
    new_hash = position.hash ⊻ ZOBRIST_SIDE

    if position.ep != NO_SQUARE
        new_hash ⊻= ZOBRIST_EP_FILE[(Int(position.ep) & 7) + 1]
    end

    return Position(
        position.bitboards,
        UInt8(3) - position.side,
        position.castling,
        NO_SQUARE,
        position.halfmove,
        position.fullmove,
        position.mailbox,
        new_hash
    )
end

@inline function has_non_pawn_material(position::Position)::Bool
    color = Int(position.side)

    if color == WHITE
        occupancy = WHITE_OCCUPANCY
    else
        occupancy = BLACK_OCCUPANCY
    end

    non_pawns = position.bitboards[KNIGHT] | position.bitboards[BISHOP] | position.bitboards[ROOK] | position.bitboards[QUEEN]

    return (non_pawns & position.bitboards[occupancy]) != 0
end
