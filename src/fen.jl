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

    # Castling rightsS
    castling = UInt8(0)
    if occursin("K", parts[3])
        castling |= CASTLE_WK
    end
    if occursin("Q", parts[3])
        castling |= CASTLE_WQ
    end
    if occursin("k", parts[3])
        castling |= CASTLE_BK
    end
    if occursin("q", parts[3])
        castling |= CASTLE_BQ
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
        p.ep,
        p.halfmove,
        p.fullmove,
        p.mailbox,
        compute_hash(p),
    )
end
