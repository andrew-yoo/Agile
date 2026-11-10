# Adapted from Ursus: https://github.com/zchown/Ursus/blob/master/src/datagen.zig

@kwdef mutable struct DatagenConfig
    games::Int = 1000
    nodes::Int = 5000

    random_plies::Int = 10
    jitter::Bool = true

    opening_max_eval::Int = 500
    opening_nodes::Int = 5000
    opening_max_depth::Int = 128

    win_adj::Bool = true
    win_adj_eval::Int = 2000
    win_adj_count::Int = 4

    draw_adj::Bool = true
    draw_adj_eval::Int = 5
    draw_adj_count::Int = 8

    max_plies::Int = 512
    seed::UInt64 = UInt64(time())
    output::String = "datagen $(UInt64(time())).vf"
end

@inline function true_false(string::String)::Bool
    if string == "true"
        return true
    elseif string == "false"
        return false
    end
    
    error("Must be \"true\" or \"false\"")
end

function parse_datagen_args(args)::DatagenConfig
    config = DatagenConfig()

    i = 1

    while i <= length(args)
        key = args[i]

        if i == length(args)
            error("Missing value for $key")
        end

        value = args[i + 1]

        if key == "games"
            config.games = parse(Int, value)
        elseif key == "nodes"
            config.nodes = parse(Int, value)
        elseif key == "random_plies"
            config.random_plies = parse(Int, value)
        elseif key == "jitter"
            config.jitter = true_false(value)
        elseif key == "opening_max_eval"
            config.opening_max_eval = parse(Int, value)
        elseif key == "opening_nodes"
            config.opening_nodes = parse(Int, value)
        elseif key == "opening_max_depth"
            config.opening_max_depth = parse(Int, value)
        elseif key == "win_adj"
            config.win_adj = true_false(value)
        elseif key == "win_adj_eval"
            config.win_adj_eval = parse(Int, value)
        elseif key == "win_adj_count"
            config.win_adj_count = parse(Int, value)
        elseif key == "draw_adj"
            config.draw_adj = true_false(value)
        elseif key == "draw_adj_eval"
            config.draw_adj_eval = parse(Int, value)
        elseif key == "draw_adj_count"
            config.draw_adj_count = parse(Int, value)
        elseif key == "max_plies"
            config.max_plies = parse(Int, value)
        elseif key == "seed"
            config.seed = parse(UInt64, value)
        elseif key == "output"
            config.output = parse(String, value)
        end
    end

    return config
end

function legal_moves(position::Position)::Vector{Move}
    result = Move[]
    moving_color = Int(position.side)

    for move in generate_moves(position)
        child = make_move(position, move)

        if !in_check(child, moving_color)
            push!(result, move)
        end
    end

    return result
end

function has_legal_move(position::Position)
    moving_color = Int(position.side)

    for move in generate_moves(position)
        if !in_check(make_move(position, move), moving_color)
            return true
        end
    end
    
    return false
end

function random_legal_move(position::Position, rng::SplitMix64)::Union{Move, Nothing}
    moves = legal_moves(position)

    if isempty(moves)
        return nothing
    end

    return moves[rand_index!(rng, length(moves))]
end

function fixed_nodes(position::Position, history::Vector{UInt64}, soft_nodes::Int, max_depth::Int)::Union{Tuple{Move, Int}, Nothing}
    context = SearchContext(0, UInt64(0), false, 0, 0)

    context.silent = true
    context.soft_node_limit = soft_nodes

    return search_iterative(position, max_depth, 0, history, context)
end

function build_opening(config::DatagenConfig, rng::SplitMix64)
    # Give up after 1024 attempts
    for _ in 1:1024
        position = parse_fen(STARTPOS)

        history = UInt64[position.hash]

        plies = config.random_plies
        if config.jitter
            plies += Int(stateful_split_mix_64(rng) & UInt64(1))
        end

        valid = true

        for _ in 1:plies
            move = random_legal_move(position, rng)

            if isnothing(move)
                valid = false
                break
            end

            position = make_move(position, move)
            push!(history, position.hash)
        end

        if !valid || !has_legal_move || is_repetition(history, length(history), Int(position.halfmove))
            continue
        end

        score = 0

        move, score = fixed_nodes(position, history, config.opening_nodes, config.opening_max_depth)

        if isnothing(move) || (abs(score) > config.opening_max_eval)
            continue
        end

        if position.side == WHITE
            white_score = score
        else
            white_score = - score
        end

        return position, history, white_score
    end

    error("1024 datagen attempts exceeded")
end