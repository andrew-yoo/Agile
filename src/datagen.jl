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
    output::String = "datagen_$(UInt64(floor(time()))).vf"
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

@inline function true_false(string::AbstractString)::Bool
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

function fixed_nodes(position::Position, history::Vector{UInt64}, soft_nodes::Int, max_depth::Int)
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

function play_datagen_game(config::DatagenConfig, rng::SplitMix64)::Union{DatagenGame, Nothing}
    position, history, score = build_opening(config, rng)

    tt_clear!()

    starting_position = position
    starting_score = score

    moves = DatagenMove[]
    result = GameResult.ONGOING

    winning_counts = [0, 0]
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
                    result = GameResult.WHITE_WIN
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

            if maximum(winning_counts) >= config.win_adj_count
                if winning_counts[1] > 0
                    result = GameResult.WHITE_WIN
                else
                    result = GameResult.BLACK_WIN
                end
                
                break
            end
        else
            winning_counts = [0, 0]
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

# Viriformat: https://github.com/cosmobobak/viriformat

@inline function write_le_byte(io::IO, n::UInt16)
    write(io, UInt8(n & 0xff))
    write(io, UInt8((n >> 8) & 0xff))
end

@inline function write_le_byte(io::IO, n::UInt64)
    for i in 0:8:56
        write(io, UInt8((n >> i) & 0xff))
    end
end

@inline function write_le_byte(io::IO, n::UInt128)
    for i in 0:8:120
        write(io, UInt8((n >> i) & 0xff))
    end
end

@inline function write_le_i16(io::IO, n::Int16)
    write_le_byte(io, reinterpret(UInt16, n))
end

@inline function castle_rook_to(king_to::Int)::Int
    # "Castling moves are represented as king-takes-rook; a classical chess kingside castling would be represented as "E1 to H1". This is done to support Chess960."

    if king_to == 6 # White O-O
        return 7
    elseif king_to == 2 # White O-O-O
        return 0
    elseif king_to == 62 # Black O-O
        return 63
    elseif king_to == 58 # Black O-O-O
        return 56
    else
        error("invalid castling king square")
    end
end

@inline function encode_vf_move(move::Move)::UInt16
    from, to = UInt16(move.from), UInt16(move.to)
    
    if move.flag == flag.EP
        # promo empty, type 1
        vf_flag = UInt16(0x4000)

    elseif move.flag == flag.CASTLE
        # promo empty, type 2
        vf_flag = UInt16(0x8000)
        to = UInt16(castle_rook_to(Int(move.to)))

    elseif move.flag == flag.PROMO_N
        # promo 0, type 3
        vf_flag = UInt16(0xC000)

    elseif move.flag == flag.PROMO_B
        # promo 1, type 3
        vf_flag = UInt16(0xD000)

    elseif move.flag == flag.PROMO_R
        # promo 2, type 3
        vf_flag = UInt16(0xE000)

    elseif move.flag == flag.PROMO_Q
        # promo 3, type 3
        vf_flag = UInt16(0xF000)

    else
        vf_flag = UInt16(0)
    end

    return from | (to << 6) | vf_flag
end

@inline function piece_nibble(position::Position, square::Int, piece::Int, color::Int)::UInt8
    piece_type = UInt8(piece - 1)

    if piece == ROOK
        if ((square == 0) && ((position.castling & CASTLE_WQ) != 0)) || ((square == 7) && ((position.castling & CASTLE_WK) != 0)) || ((square == 56) && ((position.castling & CASTLE_BQ) != 0)) || ((square == 63) && ((position.castling & CASTLE_BK) != 0))
            piece_type = 0x06
        end
    end

    if color == WHITE
        return piece_type
    else
        return piece_type | 0x08
    end
end

function encode_vf_header(position::Position, score::Int16, result::UInt8)::Vector{UInt8}
    bitboards = position.bitboards
    occupancy = bitboards[WHITE_OCCUPANCY] | bitboards[BLACK_OCCUPANCY]

    pieces = UInt128(0)
    index = 0
    occ = occupancy

    while occ != 0
        square = trailing_zeros(occ)
        occ &= occ - UInt64(1)

        piece = Int(position.mailbox[square + 1])
        
        if bitboards[WHITE_OCCUPANCY] & bit(square) != 0
            color = Int(WHITE)
        else
            color = Int(BLACK)
        end

        nibble = piece_nibble(position, square, piece, color)

        pieces |= UInt128(nibble) << (4 * index)

        index += 1
    end

    if position.ep == NO_SQUARE
        ep = 0x40
    else
        ep = Int(position.ep)
    end

    if position.side == WHITE
        moving_color = 0x00
    else
        moving_color = 0x80
    end

    io = IOBuffer()
    write_le_byte(io, occupancy)
    write_le_byte(io, pieces)
    write(io, UInt8(ep | moving_color))
    write(io, UInt8(min(Int(position.halfmove), 255)))
    write_le_byte(io, UInt16(min(Int(position.fullmove), 65535)))
    write_le_i16(io, score)
    write(io, result)
    write(io, 0x00)

    return take!(io)
end

function encode_vf_game(game::DatagenGame)::Vector{UInt8}
    io = IOBuffer()

    write(io, encode_vf_header(game.starting_position, game.starting_score, game.result))

    for move in game.moves
        write_le_byte(io, encode_vf_move(move.move_data))

        write_le_i16(io, move.eval_score)
    end

    # Four zeroed bytes to signal termination
    for _ in 1:4
        write(io, UInt8(0))
    end

    return take!(io)
end

function datagen(config::DatagenConfig)::Nothing
    t0 = time_ns()

    rng = SplitMix64(config.seed)

    println(stderr, "\nAGILE DATAGEN MODE\n")
    println(stderr, "seed: $(config.seed)")
    println(stderr, "output file: $(config.output)\n")

    io = open(config.output, "w")
    total_games, total_positions = 0, 0

    try
        while total_games < config.games
            game = play_datagen_game(config, rng)

            if isnothing(game)
                continue
            end

            write(io, encode_vf_game(game))
            flush(io)

            total_games += 1
            total_positions += length(game.moves)

            if (total_games % 100 == 0) || (total_games == config.games)
                elapsed_time = time_ns() - t0
                pos_per_sec = round(Int, total_positions * 1_000_000_000 / elapsed_time)
                avg_positions = total_positions ÷ total_games

                print(stderr, "$(total_games) / $(config.games) games, ")
                print(stderr, "$(total_positions) pos, ")
                print(stderr, "$(round(Int, elapsed_time / 1_000_000_000)) sec, ")
                print(stderr, "$(pos_per_sec) pos/sec, ")
                println(stderr, "$(avg_positions) pos/game")
            end
        end
    finally
        flush(io)
        close(io)
    end

    return nothing
end

