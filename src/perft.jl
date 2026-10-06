function perft(position::Position, depth::Int)::UInt64
    if depth == 0
        return UInt64(1)
    end

    moving_color = Int(position.side)

    nodes = UInt64(0)

    for move in generate_moves(position)
        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        if depth == 1
            nodes += UInt64(1)
        else
            nodes += perft(child, depth -1)
        end
    end
    return nodes
end