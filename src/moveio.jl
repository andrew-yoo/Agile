const DFRC = Ref(false)

function square_string(square::Int)
    file = Char(Int('a') + (Int(square) & 7))
    rank = Char(Int('1') + (Int(square) >> 3))
    return string(file, rank)
end

function is_promotion(move::Move)
    return move.flag in (flag.PROMO_N, flag.PROMO_B, flag.PROMO_R, flag.PROMO_Q)
end

function promo_flag(char::Char)
    if char == 'n'
        return flag.PROMO_N
    elseif char == 'b'
        return flag.PROMO_B
    elseif char == 'r'
        return flag.PROMO_R
    elseif char == 'q'
        return flag.PROMO_Q
    end

    return 0x00
end

function move_to_uci(move::Move)
    from_square = Int(move.from)
    to_square = Int(move.to)

    if move.flag == flag.CASTLE
        if DFRC[]
            return square_string(from_square) * square_string(to_square)
        else
            king_to, rook_to = castling_to(from_square, to_square)
            return square_string(from_square) * square_string(king_to)
        end
    end

    promotion_suffix = ""

    if move.flag == flag.PROMO_N
        promotion_suffix = "n"
    elseif move.flag == flag.PROMO_B
        promotion_suffix = "b"
    elseif move.flag == flag.PROMO_R
        promotion_suffix = "r"
    elseif move.flag == flag.PROMO_Q
        promotion_suffix = "q"
    end

    return square_string(from_square) * square_string(to_square) * promotion_suffix
end

function parse_uci_move(position::Position, s::AbstractString)
    len = length(s)

    if (len != 4) && (len != 5)
        return nothing
    end

    from_file = s[1] - 'a'
    from_rank = s[2] - '1'
    to_file = s[3] - 'a'
    to_rank = s[4] - '1'

    from_square = from_rank * 8 + from_file
    to_square   = to_rank * 8 + to_file

    promotion_flag = 0x00
    if len == 5
        promotion_flag = promo_flag(s[5])
    end

    moving_side = Int(position.side)

    for move in generate_moves(position)
        if move.from != from_square
            continue
        end

        if move.flag == flag.CASTLE
            king_to, rook_to = castling_to(Int(move.from), Int(move.to))

            if (move.to != to_square) && (king_to != to_square)
                continue
            end

        elseif move.to != to_square
            continue
        end

        if is_promotion(move)
            # Flag must match piece
            if move.flag != promotion_flag
                continue
            end
        else
            if promotion_flag != 0x00
                continue
            end
        end

        if in_check(make_move(position, move), moving_side)
            continue
        end
        return move
    end
    return nothing
end
