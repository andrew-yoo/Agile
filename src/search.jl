const MATE = 100000

mutable struct SearchContext
    nodes::Int
    deadline::UInt64 # time_ns() deadline, 0 means no
    stopped::Bool
end

function negamax!(position::Position, depth::Int, ply::Int, buffers::Vector{Vector{Move}}, alpha::Int, beta::Int, context::SearchContext)::Int
    context.nodes += 1

    if (context.deadline != 0) && ((context.nodes & 1023) == 1023) && (time_ns() >= context.deadline)
        context.stopped = true
    end

    if context.stopped
        return 0
    end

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

        score = - negamax!(child, depth - 1, ply + 1, buffers, - beta, - alpha, context)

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

function search(position::Position, depth::Int, first_move=nothing)
    return search(position, depth, first_move, SearchContext(0, UInt64(0), false))
end

function search(position::Position, depth::Int, first_move, context::SearchContext)
    buffers = [Move[] for _ in 0:depth]
    
    moving_color = Int(position.side)
    
    moves = buffers[1]
    
    generate_moves!(moves, position)

    if !isnothing(first_move)
        preferred_index = findfirst(==(first_move), moves)
        if !isnothing(preferred_index) && (preferred_index != firstindex(moves))
            moves[preferred_index], moves[begin] =
                moves[begin], moves[preferred_index]
        end
    end

    search_bound = MATE + 1
    best_move = nothing
    best_score = - search_bound
    alpha = - search_bound
    beta = search_bound
    legal = 0

    for move in moves
        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        legal += 1

        score = - negamax!(child, depth - 1, 1, buffers, - beta, - alpha, context)

        if context.stopped
            return best_move, best_score
        end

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
        end

        return nothing, 0
    end

    return best_move, best_score
end

function search_iterative(position::Position, max_depth::Int, budget_ms::Int)
    if budget_ms > 0
        deadline = time_ns() + UInt64(budget_ms) * 1_000_000
    else
        deadline = UInt64(0)
    end

    context = SearchContext(0, UInt64(0), false)  
    best_move = nothing
    best_score = 0
    first = nothing

    for depth in 1:max_depth
        t0 = time_ns()

        move, score = search(position, depth, first, context)
        elapsed = (time_ns() - t0) ÷ 1_000_000

        if context.stopped
            break
        end

        if depth == 1
            context.deadline = deadline
        end
        
        if isnothing(move)
            return nothing, score
        end

        best_move = move
        best_score = score
        first = move

        if elapsed > 0
            nps = (context.nodes * 1000) ÷ elapsed
        else
            nps = 0
        end

        println("info depth $depth score $(score_string(score)) time $elapsed nodes $(context.nodes) nps $nps pv $(move_to_uci(move))")
        flush(stdout)

        if (deadline != 0) && (time_ns() >= deadline)
            break
        end
    end
    return best_move, best_score
end