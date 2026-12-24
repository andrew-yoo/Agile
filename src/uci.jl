const ENGINE_STRING = "Agile"
const VERSION_STRING = "0.1.0"
const AUTHOR_STRING = "Andrew Yoo"
const HASH_STRINGS = [string(DEFAULT_HASH_SIZE), "1", "1048576"]
const MOVE_OVERHEAD_MS = 100
const MOVETIME_LATENCY_MS = 10
const DEFAULT_MAX_DEPTH = 128

struct SearchLimits
    max_depth::Int
    budget_ms::Int
    node_limit::Int
end

function parse_position(tokens)::Tuple{Position, Vector{UInt64}}
    len = length(tokens)

    if len == 1
        position = parse_fen(STARTPOS)
        return position, UInt64[position.hash]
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
        moves_marker_index = 3
    end

    history = UInt64[position.hash]

    # Count moves only if the "moves" string is included
    if (moves_marker_index ≤ len) && (tokens[moves_marker_index] == "moves")
        first_move_index = moves_marker_index + 1

        for move_index in first_move_index:length(tokens) 
            move = parse_uci_move(position, tokens[move_index])

            # Stop if the move cannot be parsed
            if move === nothing 
                break
            end

            position = make_move(position, move)
            push!(history, position.hash)
        end
    end

    return position, history
end

function parse_depth(tokens)::Int
    for i in 1:length(tokens) - 1
        if tokens[i] == "depth"
            return parse(Int, tokens[i + 1])
        end
    end
    # Effectively unbounded depth
    return 128
end

function parse_int_options(tokens, name, default=0)
    for i in 1:length(tokens) - 1
        if tokens[i] == name
            return parse(Int, tokens[i + 1])
        end
    end

    return default
end

function parse_go_limits(position::Position, tokens)::SearchLimits
    max_depth = clamp(parse_int_options(tokens, "depth", DEFAULT_MAX_DEPTH), 1, DEFAULT_MAX_DEPTH)
    
    node_limit = max(parse_int_options(tokens, "nodes", 0),0)
    movetime = max(parse_int_options(tokens, "movetime", 0), 0)
    infinite = "infinite" in tokens

    budget = 0

    if !infinite
        if movetime > 0
            budget = max(movetime - MOVETIME_LATENCY_MS, 1)
        else
            wtime = max(parse_int_options(tokens, "wtime"), 0)
            btime = max(parse_int_options(tokens, "btime"), 0)
            winc = max(parse_int_options(tokens, "winc"), 0)
            binc = max(parse_int_options(tokens, "binc"), 0)

            if position.side == WHITE
                remaining = wtime
                inc = winc
            else
                remaining = btime
                inc = binc
            end

            if remaining > 0
                available = max(remaining - MOVE_OVERHEAD_MS, 0)

                if available > 0
                    budget = clamp((available ÷ 20) + (inc ÷ 2), 1, available)
                else
                    budget = 0
                end
            end
        end
    end

    return SearchLimits(max_depth, budget, node_limit)
end

const ACTIVE_SEARCH = Ref{Union{Nothing, SearchContext}}(nothing)
const SEARCH_TASK = Ref{Union{Nothing, Task}}(nothing)

function is_searching()::Bool
    task = SEARCH_TASK[]
    return !isnothing(task) && !istaskdone(task)
end

function reap_search!()::Nothing
    task = SEARCH_TASK[]

    if !isnothing(task) && istaskdone(task)
        SEARCH_TASK[] = nothing
        ACTIVE_SEARCH[] = nothing
    end
    return nothing
end

function stop_search!(wait_for_finish::Bool=false)::Nothing
    context = ACTIVE_SEARCH[]

    if !isnothing(context)
        context.stop[] = true
    end

    if wait_for_finish
        task = SEARCH_TASK[]

        if !isnothing(task) && !istaskdone(task)
            wait(task)
        end

        reap_search!()
    end
    return nothing
end

function run_search(position::Position, history::Vector{UInt64}, limits::SearchLimits, context::SearchContext)::Nothing
    try
        best_move, best_score = search_iterative(position, limits.max_depth, limits.budget_ms, history, context)

        if isnothing(best_move)
            move_string = "0000"
        else
            move_string = move_to_uci(best_move)
        end

        println("bestmove $move_string")
    catch error
        println("info string search error: ", sprint(showerror, error))
        println("bestmove 0000")
    finally
        flush(stdout)
    end
end

function start_search(position::Position, history::Vector{UInt64}, limits::SearchLimits)::Task
    if is_searching()
        stop_search!(true)
    end
    
    reap_search!()

    context = SearchContext(; node_limit = limits.node_limit)

    ACTIVE_SEARCH[] = context

    task = if COOPERATIVE
        @async run_search(position, history, limits, context)
    else
        Threads.@spawn run_search(position, history, limits, context)
    end

    SEARCH_TASK[] = task

    return task
end

function handle_go(position::Position, history::Vector{UInt64}, tokens)
    limits = parse_go_limits(position, tokens)

    return start_search(position, history, limits)
end

function score_string(score::Int)
    # Check if forced mate
    if abs(score) ≥ MATE - 1000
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
    history = UInt64[position.hash]

    while !eof(stdin)
        line = strip(readline(stdin))
        
        if isempty(line)
            continue
        end

        reap_search!()

        tokens = split(line)
        cmd = tokens[1]

        if cmd == "uci"
            println("id name $ENGINE_STRING $VERSION_STRING")
            println("id author $AUTHOR_STRING")
            println("option name Hash type spin default $(HASH_STRINGS[1]) min $(HASH_STRINGS[2]) max $(HASH_STRINGS[3])")
            println("option name Threads type spin default 1 min 1 max 1")
            println("option name NetFile type string default net.agile")
            println("option name UCI_Chess960 type check default false")
            println("uciok")
            flush(stdout)

        elseif cmd == "isready"
            println("readyok")
            flush(stdout)

        elseif cmd == "setoption"
            stop_search!(true)

            name_index = findfirst(==("name"), tokens)
            value_index = findfirst(==("value"), tokens)

            if !isnothing(name_index) && !isnothing(value_index) && (value_index > name_index)
                name = join(tokens[name_index + 1 : value_index - 1], " ")
                value = join(tokens[value_index + 1 : end], " ")

                if name == "Hash"
                    tt_resize!(parse(Int, value))

                elseif name == "Threads"
                    if value ≠ "1"
                        println("info string multithreading not currently supported")
                    end

                elseif name == "NetFile"
                    if isempty(value)
                        NNUE_NETWORK[] = nothing
                        NNUE_ENABLED[] = false
                        println("info string NNUE disabled")
                    else
                        try 
                            load_net!(value)
                        catch
                            println("info string NNUE loading failed")
                        end
                    end

                elseif name == "UCI_Chess960"
                    if value == "true"
                        DFRC[] = true
                    end
                end
            end

        elseif cmd == "ucinewgame"
            stop_search!(true)
            position = parse_fen(STARTPOS)
            history = UInt64[position.hash]
            tt_clear!()
        
        elseif cmd == "position"
            stop_search!(true)
            position, history = parse_position(tokens)

        elseif cmd == "go"
            handle_go(position, history, tokens)

        elseif cmd == "bench"
            stop_search!(true)

            if length(tokens) ≥ 2
                bench(parse(Int, tokens[2]))
            else
                bench()
            end
        
        elseif cmd == "datagen"
            stop_search!(true)
            datagen(parse_datagen_args(tokens[2:end]))

        elseif cmd == "perft"
            stop_search!(true)

            if length(tokens) ≥ 2
                depth = parse(Int, tokens[2])
            end

            go_perft(position, depth)
            flush(stdout)

        elseif cmd == "stop"
            # Immediately stop the search
            stop_search!()

        elseif cmd == "quit"
            stop_search!(true)
            break
        end
    end

    stop_search!(true)
end
