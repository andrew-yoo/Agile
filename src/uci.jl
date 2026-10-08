const ENGINE_STRING = "Agile"
const VERSION_STRING = "0.1.0"
const AUTHOR_STRING = "Andrew Yoo"
const DEFAULT_DEPTH = 4

function parse_position(tokens)
    len = length(tokens)

    if len == 1
        return parse_fen(STARTPOS)
    end

    position_type = tokens[2]

    if position_type == "startpos"
        position = parse_fen(STARTPOS)
        moves_marker_index = 3

    elseif position_type == "fen"
        fen = join(tokens[3:8], " ")
        position = parse_fen(fen)
        moves_marker_index = 9

    else
        # Defaults to startpos upon unrecognized position
        position = parse_fen(STARTPOS)

    end

    # Count moves only if the "moves" string is included
    if (moves_marker_index <= len) && (tokens[moves_marker_index] == "moves")
        first_move_index = moves_marker_index + 1

        for move_index in first_move_index:length(tokens) 
            move = parse_uci_move(position, tokens[move_index])

            # Stop if the move cannot be parsed
            if move === nothing 
                break
            end

            position = make_move(position, move)
        end
    end

    return position
end

function parse_depth(tokens)::Int
    for i in 1:length(tokens) - 1
        if tokens[i] == "depth"
            return parse(Int, tokens[i + 1])
        end
    end
    return DEFAULT_DEPTH
end

function handle_go(position::Position, tokens)
    depth = parse_depth(tokens)
    t0 = time_ns()
    best_move, best_score = search(position, depth)
    elapsed_time_ms = (time_ns() - t0) ÷ 1_000_000

    println("info depth $depth score $(score_string(best_score)) time $elapsed_time_ms")
    flush(stdout)

    if ~isnothing(best_move)
        best_move_uci = move_to_uci(best_move)
    else
        best_move_uci = "0000"
    end

    println("bestmove $best_move_uci")
    flush(stdout)
end

function score_string(score::Int)
    # Check if forced mate
    if abs(score) >= MATE - 1000
        # Need moves, not plies
        num_moves = (MATE - abs(score) + 1) ÷ 2
        if score > 0
            return "mate $num_moves"
        else
            return "mate $(-num_moves)"
        end
    end

    return "cp $score"
end

function uci_loop()
    position = parse_fen(STARTPOS)
    while !eof(stdin)
        line = strip(readline(stdin))
        
        if isempty(line)
            continue
        end

        tokens = split(line)
        cmd = tokens[1]

        if cmd == "uci"
            println("id name $ENGINE_STRING $VERSION_STRING")
            println("id author $AUTHOR_STRING")
            println("uciok")
            flush(stdout)

        elseif cmd == "isready"
            println("readyok")
            flush(stdout)

        elseif cmd == "setoption"

        elseif cmd == "ucinewgame"
            position = parse_fen(STARTPOS)
        
        elseif cmd == "position"
            position = parse_position(tokens)

        elseif cmd == "go"
            handle_go(position, tokens)

        elseif cmd == "stop"

        elseif cmd == "quit"
            break
        end
    end
end