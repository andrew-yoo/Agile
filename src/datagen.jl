# Adapted from Ursus: https://github.com/zchown/Ursus/blob/master/src/datagen.zig

@kwdef mutable struct DatagenConfig
    games::Int = 1000
    nodes::Int = 5000

    random_plies::Int = 10
    jitter::Bool = true

    opening_max_eval::Int = 500
    opening_nodes::Int = 5000

    win_adj::Bool = true
    win_adj_eval::Int = 2000
    win_adj_count::Int = 4

    draw_adj::Bool = true
    draw_adj_eval::Int = 5
    draw_adj_count::Int = 8

    max_depth::Int = 128
    max_plies::Int = 512
    seed::UInt64 = UInt64(floor(time()))
    output::String = "datagen $(UInt64(floor(time()))).vf"
end

module GameResult
    const BLACK_WIN = 0x00
    const DRAW = 0x01
    const WHITE_WIN = 0x02
    const ONGOING = 0x03
end

struct DatagenMove
    move_data::Move
    eval_score::Int16
end

struct DatagenGame
    starting_position::Position
    starting_score::Int16
    moves::Vector{DatagenMove}
    result::UInt8
end

@inline function clamp_score(score::Int)::Int16
    return Int16(clamp(score, -32000, 32000))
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
        elseif key == "max_depth"
            config.max_depth = parse(Int, value)
        elseif key == "max_plies"
            config.max_plies = parse(Int, value)
        elseif key == "seed"
            config.seed = parse(UInt64, value)
        elseif key == "output"
            config.output = parse(String, value)
        else
            error("Unrecognized config")
        end

        i += 2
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

        if !valid || !has_legal_move(position) || (position.halfmove >= 100) || is_repetition(history, length(history), Int(position.halfmove))
            continue
        end

        score = 0

        if config.opening_max_eval > 0
            move, score = fixed_nodes(position, history, config.opening_nodes, config.max_depth)

            if isnothing(move) || (abs(score) > config.opening_max_eval)
                continue
            end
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

function game(config::DatagenConfig, rng::SplitMix64)::Union{DatagenGame, Nothing}
    position, history, score = build_opening(config, rng)

    tt_clear!()

    starting_position = position
    starting_score = score

    moves = DatagenMove[]
    result = GameResult.ONGOING

    winning_counts = (0, 0)
    equal_count = 0
    ply = 0

    while ply < config.max_plies
        moving_color = Int(position.side)

        # Check for checkmate or stalemate
        if !has_legal_move(position)
            if !in_check(position, moving_color)
                result = GameResult.DRAW
            else
                if moving_color == WHITE
                    result = GameResult.BLACK_WIN
                else
                    result = GameResult.WHITE_WIN_win
                end
            end

            break
        end

        # Check for draw by 50-move or threefold
        if position.halfmove >= 100 || is_repetition(history, length(history), Int(position.halfmove))
            result = GameResult.DRAW
            break
        end

        move, score = fixed_nodes(position, history, config.nodes, config.max_depth)

        if isnothing(move)
            result = GameResult.DRAW
            break
        end

        if moving_color == WHITE
            white_score = clamp_score(score)
        else
            white_score = clamp_score(-score)
        end
        
        push!(moves, DatagenMove(move, white_score))
        
        position = make_move(position, move)
        
        push!(history, position.hash)
        
        ply += 1

        abs_score = abs(white_score)

        # Adjudicate wins
        if config.win_adj && (abs_score >= config.win_adj_eval)
            if white_score > 0
                winning_counts[1] += 1
                winning_counts[2] = 0
            else
                winning_counts[1] = 0
                winning_counts[2] += 1
            end

            if abs(white_winnning_count) >= config.win_adj_count
                if white_winnning_count > 0
                    result = GameResult.WHITE_WIN_win
                else
                    result = GameResult.BLACK_WIN
                end
                
                break
            end
        else
            winning_counts = (0, 0)
        end 

        # Adjudicate draws
        if config.draw_adj && (abs_score <= config.draw_adj_eval)
            equal_count += 1

            if equal_count >= config.draw_adj_count
                result = GameResult.DRAW
                break
            end
        else
            equal_count = 0
        end
    end
    
    if result == GameResult.ONGOING
        result = GameResult.DRAW
    end

    if isempty(moves)
        return nothing
    end

    return DatagenGame(starting_position, clamp_score(starting_score), moves, result)
end