const MATE = 100000

function negamax!(position::Position, depth::Int, ply::Int, buffers::Vector{Vector{Move}}, alpha::Int, beta::Int)::Int
    # Check 50-move
    if position.halfmove >= 100
        return 0
    end

    if depth <= 0
        return evaluate(position)
    end

    moving_color = Int(position.side)

    moves = buffers[ply + 1]

    generate_moves!(moves, position)

    best_score = - (MATE + 1)

    legal = 0

    for move in moves
        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        legal += 1

        score = - negamax!(child, depth - 1, ply + 1, buffers, - beta, - alpha)

        if score > best_score
            best_score = score
        end

        if best_score > alpha
            alpha = best_score
        end

        if alpha >= beta
            break
        end
    end

    if legal == 0
        if in_check(position, moving_color)
            # Checkmate
            return - MATE + ply
        else
            # Stalemate
            return 0
        end
    end

    return best_score
end

function search(position::Position, depth::Int)
    buffers = [Move[] for _ in 0:depth]

    moving_color = Int(position.side)

    moves = buffers[1]

    generate_moves!(moves, position)

    best_move = nothing

    best_score = - (MATE + 1)
    alpha = - (MATE + 1)
    beta = MATE + 1

    legal = 0

    for move in moves
        child = make_move(position, move)

        if in_check(child, moving_color)
            continue
        end

        legal += 1

        score = - negamax!(child, depth - 1, 1, buffers, - beta, - alpha)

        if score > best_score
            best_score = score
            best_move = move
        end

        if best_score > alpha
            alpha = best_score
        end
    end

    if legal == 0
        if in_check(position, moving_color)
            return nothing, - MATE
        else
            return nothing, 0
        end
    end

    return best_move, best_score
end