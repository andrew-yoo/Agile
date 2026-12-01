function perft(position::Position, depth::Int)::Int
    if depth == 0
        return 1
    end

    moving_color = Int(position.side)

    nodes = 0

    for move in generate_moves(position)
        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        if depth == 1
            nodes += 1
        else
            nodes += perft(child, depth -1)
        end
    end
    return nodes
end
