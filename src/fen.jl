const STARTPOS = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

function piece_type(character::Char)::UInt8
    lowercased = lowercase(character)

    if lowercased == 'p'
        return PAWN
    elseif lowercased == 'n'
        return KNIGHT
    elseif lowercased == 'b'
        return BISHOP
    elseif lowercased == 'r'
        return ROOK
    elseif lowercased == 'q'
        return QUEEN
    else
        return KING
    end
end

function parse_fen(fen::String)::Position
    parts = split(fen)
    bitboards = zeros(UInt64, 8)
   
    mailbox = zeros(UInt8, 64)

    rank = 7
    file = 0

    # Board text
    for char in parts[1]
        if char == '/'
            rank -= 1
            file = 0
        elseif isdigit(char)
            # Digit represents that many empty squares
            file += parse(Int, string(char))
        else
            if isuppercase(char)
                color = WHITE
            else
                color = BLACK
            end

            piece = piece_type(char)
            square = 8 * rank + file

            # Add square to the piece bitboard
            bitboards[piece] |= bit(square)

            if color == WHITE
                bitboards[WHITE_OCCUPANCY] |= bit(square)
            else
                bitboards[BLACK_OCCUPANCY] |= bit(square)
            end

            mailbox[square + 1] = piece

            file += 1
        end
    end

    if parts[2] == "w"
        side = WHITE
    else
        side = BLACK
    end

    # Castling rights
    castling = UInt8(0)
    
    castle_rook_squares = (NO_SQUARE, NO_SQUARE, NO_SQUARE, NO_SQUARE)

    white_king = trailing_zeros(bitboards[KING] & bitboards[WHITE_OCCUPANCY])
    black_king = trailing_zeros(bitboards[KING] & bitboards[BLACK_OCCUPANCY])
    
    white_rooks_home = bitboards[ROOK] & bitboards[WHITE_OCCUPANCY] & RANK_1
    black_rooks_home = bitboards[ROOK] & bitboards[BLACK_OCCUPANCY] & RANK_8

    # Supports standard chess FENs as well as Shredder FENs for DFRC

    for right in parts[3]
        if right == '-'
            break

        elseif right == 'K'
            square = outermost_rook(white_king, white_rooks_home, true)

            if square >= 0
                castling |= CASTLE_WK
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 1)
            end

        elseif right == 'Q'
            square = outermost_rook(white_king, white_rooks_home, false)

            if square >= 0
                castling |= CASTLE_WQ
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 2)
            end

        elseif right == 'k'
            square = outermost_rook(black_king, black_rooks_home, true)

            if square >= 0
                castling |= CASTLE_BK
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 3)
            end

        elseif right == 'q'
            square = outermost_rook(black_king, black_rooks_home, false)

            if square >= 0
                castling |= CASTLE_BQ
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 4)
            end
        
        elseif 'A' <= right <= 'H'
            square = Int(right - 'A')

            if square > (white_king & 7)
                castling |= CASTLE_WK
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 1)
            else
                castling |= CASTLE_WQ
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 2)
            end
        
        elseif 'a' <= right <= 'h'
            square = 56 + Int(right - 'a')

            if square > black_king
                castling |= CASTLE_BK
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 3)
            else
                castling |= CASTLE_BQ
                castle_rook_squares = Base.setindex(castle_rook_squares, UInt8(square), 4)
            end
        end
    end

    # En passant
    if parts[4] == "-"
        ep = NO_SQUARE
    else
        ep_file = parts[4][1] - 'a'
        ep_rank = parse(Int, string(parts[4][2])) - 1

        ep = UInt8(ep_rank * 8 + ep_file)
    end

    halfmove_clock = UInt16(parse(Int, parts[5]))
    fullmove_number = UInt16(parse(Int, parts[6]))

    p = Position(
        SVector{8, UInt64}(bitboards),
        UInt8(side),
        castling,
        castle_rook_squares,
        ep,
        halfmove_clock,
        fullmove_number,
        SVector{64, UInt8}(mailbox),
        UInt64(0),
        )

    return Position(
        p.bitboards,
        p.side,
        p.castling,
        p.castle_rook_squares,
        p.ep,
        p.halfmove,
        p.fullmove,
        p.mailbox,
        compute_hash(p),
    )
end

function outermost_rook(king::Int, rooks::UInt64, kingside::Bool)
    rank = king & ~7
    
    king_file = king & 7

    if kingside
        for δ in 7:-1:(king_file + 1)
            square = rank + δ

            if rooks & bit(square) != 0
                return square
            end
        end
    else
        for δ in 0:(king_file - 1)
            square = rank + δ

            if rooks & bit(square) != 0
                return square
            end
        end
    end

    return -1
end
