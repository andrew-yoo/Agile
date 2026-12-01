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

function divide(position::Position, depth::Int)
    tracker = Tuple{String, Int}[]
    s = 0

    moving_color = Int(position.side)

    for move in generate_moves(position)
        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        if depth <= 1
            nodes = 1
        else
            nodes = perft(child, depth - 1)
        end

        push!(tracker, (move_to_uci(move), nodes))
        s += nodes
    end

    return tracker, s
end

function go_perft(position, depth)
    start_ns = time_ns()
    
    moves, total = divide(position, depth)

    elapsed_ns = time_ns() - start_ns

    for (uci_string, node_count) in moves
        println("$uci_string: $node_count")
    end

    if elapsed_ns == 0
        nps = 0
    else
        nps = Int(total * 1e9 ÷ elapsed_ns)
    end

    println("$total nodes $nps nps")
end
