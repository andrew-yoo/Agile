#===============================================================================
Constants and parameters
===============================================================================#

const MAX_HISTORY_SCORE   = 16384
const HASH_MOVE_SCORE     = 320000
const QUEEN_PROMOTION     = 170000
const QUEEN_PROMO_CAPTURE = 180000
const GOOD_CAPTURES_BASE  = MAX_HISTORY_SCORE * 4
const KILLER_MOVE_SCORE_0 = MAX_HISTORY_SCORE * 3 + 2
const KILLER_MOVE_SCORE_1 = MAX_HISTORY_SCORE * 3 + 1
const BAD_CAPTURES_BASE   = - 20000
const UNDER_PROMOTIONS    = - 100000

const MAX_STACK_PLY = 256

const NO_KILLERS = (NO_MOVE, NO_MOVE)

const LMP_MAX_DEPTH  = 4
const LMP_BASE       = 5
const LMP_MULTIPLIER = 2

const FP_MAX_DEPTH         = 8
const FP_MARGIN_BASE       = 100
const FP_MARGIN_MULTIPLIER = 120

const RFP_MAX_DEPTH         = 7
const RFP_MARGIN_BASE       = 0
const RFP_MARGIN_MULTIPLIER = 70

const NMP_MIN_DEPTH = 3
const NMP_BASE      = 4
const NMP_DIVISOR   = 3
const NMP_MARGIN    = 0

const LMR_MIN_DEPTH        = 3
const LMR_MIN_MOVES_PV     = 3
const LMR_MIN_MOVES_NON_PV = 2

const ASPIRATION_WINDOW_MIN_DEPTH = 5
const ASPIRATION_WINDOW_BASE      = 10
const ASPIRATION_DIVISOR          = 8192
const ASPIRATION_MAX_REDUCTION    = 3

const COOPERATIVE = Threads.nthreads() == 1

#===============================================================================
Search state: structs and helpers
===============================================================================#

struct PVTable
    moves::Matrix{Move}
    lengths::Vector{Int}
end

PVTable(size::Int) = PVTable(Matrix{Move}(undef, size, size), zeros(Int, size))

mutable struct SearchStack
    killer1::Move
    killer2::Move
end

SearchStack() = SearchStack(NO_MOVE, NO_MOVE)

mutable struct SearchContext
    nodes::Int
    deadline::UInt64 # time_ns() deadline, 0 means none
    stopped::Bool
    node_limit::Int
    seldepth::Int
    stop::Threads.Atomic{Bool}
    quiet_history::QuietHistory
    soft_node_limit::Int
    silent::Bool
    accumulator::Accumulator
    stack::Vector{SearchStack}
    buffers::Vector{Vector{Move}}
    tried_quiet_moves::Vector{Vector{Move}}
    pv::PVTable
    history::Vector{UInt64}
    root_index::Int
end

function SearchContext(; node_limit::Int=0, soft_node_limit::Int=0, silent::Bool=false)
    buffers = [Move[] for _ in 1:MAX_STACK_PLY]
    stack = [SearchStack() for _ in 1:MAX_STACK_PLY]
    tried_quiet_moves = [Move[] for _ in 1:MAX_STACK_PLY]
    accumulator = Accumulator()
    pv = PVTable(MAX_STACK_PLY)
    
    return SearchContext(0, UInt64(0), false, node_limit, 0, Threads.Atomic{Bool}(false), QuietHistory(), soft_node_limit, silent, accumulator, stack, buffers, tried_quiet_moves, pv, UInt64[], 0)
end

@inline function check_limits!(context::SearchContext)::Nothing
    # Node limit
    if (context.node_limit > 0) && (context.nodes ≥ context.node_limit)
        context.stopped = true
        return nothing
    end

    # Time limit and `stop` command
    if (context.nodes & 2047) == 2047
        if (context.deadline ≠ 0) && (time_ns() ≥ context.deadline)
            context.stopped = true
        elseif context.stop[]
            context.stopped = true
        end

        if COOPERATIVE && ((context.nodes & 4095) == 4095)
            yield()
            if context.stop[]
                context.stopped = true
            end
        end
    end
    return nothing
end

#===============================================================================
Search entry points
===============================================================================#

function search(position::Position, depth::Int, first_move=nothing)
    return search(position, depth, first_move, SearchContext())
end

function search(position::Position, depth::Int, first_move, context::SearchContext)
    return search(position, depth, first_move, context, UInt64[position.hash])
end

function search(position::Position, depth::Int, first_move, context::SearchContext, history::Vector{UInt64})
    return search(position, depth, first_move, context, history, - MATE - 1, MATE + 1)
end

function search(position::Position, depth::Int, first_move, context::SearchContext, history::Vector{UInt64}, α::Int, β::Int)
    context.history = history
    context.root_index = length(history)
    return search_root!(position, depth, first_move, context, α, β)
end

#===============================================================================
Iterative deepening:

Run a depth 1 DFS, then depth 2, and so on.
===============================================================================#

function search_iterative(position::Position, max_depth::Int, budget_ms::Int, history::Vector{UInt64}=UInt64[position.hash])
    context = SearchContext()
    return search_iterative(position, max_depth, budget_ms, history, context)
end

function search_iterative(position::Position, max_depth::Int, budget_ms::Int, history::Vector{UInt64}, context::SearchContext)
    if budget_ms > 0
        deadline = time_ns() + UInt64(budget_ms) * 1_000_000
    else
        deadline = UInt64(0)
    end

    t0 = time_ns()

    best_move = nothing
    best_score = 0
    best_depth = 0
    best_pv = Move[]
    first = nothing
    previous_score = 0
    previous_exists = false

    tt_new_generation!()
    root_history = copy(history)

    for depth in 1:max_depth
        if context.stop[]
            context.stopped = true
            break
        end

        context.seldepth = 0

        #===============================================================================
        Aspiration windows:

        We expect the score to be similar to the score in the previous iterative
        deepening iteration, so we use a window, i.e., [μ-δ, μ+δ], as the [α,β] bounds.

        Some engines use a linear δ (e.g., PZChessBot); others use a quadratic δ (e.g., 
        StockDory).
        ===============================================================================#

        if previous_exists && (depth ≥ ASPIRATION_WINDOW_MIN_DEPTH)
            δ = ASPIRATION_WINDOW_BASE + previous_score^2 ÷ ASPIRATION_DIVISOR
            α = max(previous_score - δ, - MATE - 1)
            β = min(previous_score + δ, MATE + 1)
        else
            δ = 0
            α = - MATE - 1
            β = MATE + 1
        end

        move = nothing
        score = 0
        r = 0

        while true
            reduced_depth = max(depth - r, 1)
            move, score = search(position, reduced_depth, first, context, history, α, β)

            if context.stopped
                break
            end

            if score ≤ α
                # Fail low
                β = (α + β) ÷ 2
                α = max(score - δ, - MATE - 1)
                r = 0
            elseif score ≥ β
                # Fail high
                β = min(score + δ, MATE + 1)
                if - (MATE - MAX_PLY) < score < (MATE - MAX_PLY)
                    r = min(r + 1, ASPIRATION_MAX_REDUCTION)
                end
            else
                break
            end

            δ = δ + δ ÷ 2 # 1.5 * δ
        end

        if context.stopped
            if isnothing(best_move) && !isnothing(move)
                best_move = move
                best_score = score
            end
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
        best_depth = depth
        first = move
        previous_score = score
        previous_exists = true

        if !context.silent
            best_pv = sanitize_pv(position, root_history, pv_line(context.pv))

            elapsed = (time_ns() - t0) ÷ 1_000_000

            if elapsed > 0
                nps = (context.nodes * 1000) ÷ elapsed
            else
                nps = 0
            end

            pv_string = join(move_to_uci.(best_pv), " ")

            println(
                "info " *
                "depth $depth " *
                "seldepth $(context.seldepth) " *
                "score $(score_string(score)) " *
                "nodes $(context.nodes) " *
                "nps $nps " *
                "hashfull $(tt_hashfull()) " *
                "time $elapsed " *
                "pv $pv_string"
            )
            flush(stdout)
        end

        # Soft node limit
        if (context.soft_node_limit > 0) && (context.nodes ≥ context.soft_node_limit)
            break
        end

        if (deadline ≠ 0) && (time_ns() ≥ deadline)
            break
        end
    end

    # Fallback if stopped before depth 1
    if isnothing(best_move) && context.stopped
        best_move = first_legal_move(position)
    end

    if !isnothing(best_move) && !context.silent
        elapsed = (time_ns() - t0) ÷ 1_000_000

        if elapsed > 0
            nps = (context.nodes * 1000) ÷ elapsed
        else
            nps = 0
        end

        final_pv = best_pv
        pv_string = join(move_to_uci.(final_pv), " ")

        if !isempty(final_pv)
            println(
                "info " *
                "depth $best_depth " *
                "seldepth $(context.seldepth) " *
                "score $(score_string(best_score)) " *
                "nodes $(context.nodes) " *
                "nps $nps " *
                "hashfull $(tt_hashfull()) " *
                "time $elapsed " *
                "pv $pv_string"
            )
        else
            # Skip PV
            println(
                "info " *
                "depth $best_depth " *
                "seldepth $(context.seldepth) " *
                "score $(score_string(best_score)) " *
                "nodes $(context.nodes) " *
                "nps $nps " *
                "hashfull $(tt_hashfull()) " *
                "time $elapsed"
            )

        end

        flush(stdout)
    end

    return best_move, best_score
end

#===============================================================================
Root search
===============================================================================#

function search_root!(position::Position, depth::Int, first_move, context::SearchContext, α::Int, β::Int)
    history = context.history
    buffers = context.buffers
    tried_quiet_moves = context.tried_quiet_moves
    pv_table = context.pv
    stack = context.stack

    nnue_prep!(position, context)
    clear_pv!(pv_table, 0)
    
    moving_color = Int(position.side)
    
    moves = buffers[1]
    
    generate_moves!(moves, position)

    info = tt_probe(position.hash, 0)

    if isnothing(info)
        tt_move = first_move
    else
        tt_move = info[1]
    end

    score_moves!(moves, position, tt_move, (stack[1].killer1, stack[1].killer2), context.quiet_history)

    original_α = α
    best_move = nothing
    best_score = - MATE - 1
    legal = 0

    for i in eachindex(moves)
        move = select_best!(moves, i)

        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        legal += 1

        nnue_add!(position, context, move)

        push!(history, child.hash)

        if legal == 1
            # Full window on first legal root move
            score = - negamax!(child, depth - 1, 1, - β, - α, context, true, false)

            if !context.stopped && (score > α)
                update_pv!(pv_table, 0, move)
            end
        else
            # Scout search
            score = - negamax!(child, depth - 1, 1, -α - 1, - α, context, false, false)

            # Re-search full window if α is raised
            if !context.stopped && (score > α) && (score < β)
                score = - negamax!(child, depth - 1, 1, - β, - α, context, true, false)

                if !context.stopped && (score > α)
                    update_pv!(pv_table, 0, move)
                end
            end
        end

        nnue_remove!(position, context, move)

        pop!(history)

        if context.stopped
            return best_move, best_score
        end

        if score > best_score
            best_score = score
            best_move = move
        end

        if best_score > α
            α = best_score
        end
    end

    if !context.stopped && !isnothing(best_move)
        if best_score ≤ original_α
            bound = TT_BOUND_UPPER
        elseif best_score ≥ β
            bound = TT_BOUND_LOWER
        else
            bound = TT_BOUND_EXACT
        end

        tt_store!(position.hash, best_move, best_score, 0, depth, bound, 0, true)
    end

    if legal == 0
        if in_check(position, moving_color)
            return nothing, - MATE
        end

        return nothing, 0
    end

    return best_move, best_score
end

function first_legal_move(position::Position)
    moving_color = Int(position.side)

    for move in generate_moves(position)
        child = make_move(position, move)
        if !in_check(child, moving_color)
            return move
        end
    end

    return nothing
end

#===============================================================================
Move ordering and reductions
===============================================================================#

const LMR_TABLE = let
    table = zeros(Int, 64, 64)

    for depth in 1:63, moves in 1:63
        table[depth, moves] = trunc(Int, 0.7844 + log(depth) * log(moves) / 2.4696)
    end
    table
end

@inline function lmr_reduction(depth::Int, moves::Int, is_pv::Bool, is_killer::Bool)::Int
    @inbounds r = LMR_TABLE[min(depth, 63), min(moves, 63)]

    if !is_pv
        r += 1
    end

    if is_killer
        r -= 1
    end

    return max(0, r)
end

@inline function same_move(a::Move, b::Move)::Bool
    return (a.from == b.from) && (a.to == b.to) && (a.flag == b.flag)
end

@inline function is_quiet_move(position::Position, move::Move)::Bool
    move_flag = move.flag

    if move.flag == flag.CASTLE
        return true
    end

    if (move_flag == flag.EP) || (move_flag == flag.PROMO_N) || (move_flag == flag.PROMO_B) || (move_flag == flag.PROMO_R) || (move_flag == flag.PROMO_Q)
        return false
    end

    @inbounds value = position.mailbox[move.to + 1]

    return value == EMPTY
end

@inline function update_killers!(stack::Vector{SearchStack}, ply::Int, move::Move)::Nothing
    entry = stack[ply + 1]
    first = entry.killer1

    if !same_move(first, move)
        entry.killer1 = Move(move.from, move.to, move.flag, Int32(0))
        entry.killer2 = first
    end

    return nothing
end

function move_order_score(position:: Position, move::Move, killer1::Move=NO_MOVE, killer2::Move=NO_MOVE, quiet_history=nothing)::Int32
    #===============================================================================
    Move ordering:

    - Queen promo + capture
    - Queen promo
    - Good captures (positive SEE)
    - Killer moves
    - Quiet moves, ordered by history
    - Bad captures
    - Underpromotions
    ===============================================================================#

    move_flag = move.flag

    if move_flag == flag.CASTLE
        # When castling king "captures" rook
        victim = EMPTY
    elseif move_flag == flag.EP
        victim = Int(PAWN)
    else
        victim = Int(position.mailbox[move.to + 1])
    end

    if move_flag == flag.PROMO_Q
        if victim == EMPTY
            return QUEEN_PROMOTION
        else
            return QUEEN_PROMO_CAPTURE
        end

    elseif move_flag in (flag.PROMO_N, flag.PROMO_B, flag.PROMO_R)
        return UNDER_PROMOTIONS

    elseif victim ≠ EMPTY
        attacker = Int(position.mailbox[move.from + 1])

        # SEE
        is_good_capture = (see_value(victim) ≥ see_value(attacker)) || see_ge(position, move, 0)

        if is_good_capture
            base = GOOD_CAPTURES_BASE
        else
            base = BAD_CAPTURES_BASE
        end

        return base + see_value(victim) - see_value(attacker)
    end

    if same_move(move, killer1)
        return KILLER_MOVE_SCORE_0
    elseif same_move(move, killer2)
        return KILLER_MOVE_SCORE_1
    end

    if isnothing(quiet_history)
        return Int32(0)
    end

    return quiet_history_score(quiet_history, Int(position.side), move)
end

function score_moves!(moves::Vector{Move}, position::Position, first_move=nothing, killers::Tuple{Move, Move}=NO_KILLERS, quiet_history=nothing)
    # Assign every move a move-ordering score

    killer1, killer2 = killers

    for index in eachindex(moves)
        move = moves[index]
        score = move_order_score(position, move, killer1, killer2, quiet_history)

        moves[index] = Move(move.from, move.to, move.flag, score)
    end

    # Hash moves have priority
    if !isnothing(first_move)
        hash_move_index = findfirst(moves) do move
            same_from_square = move.from == first_move.from
            same_to_square = move.to == first_move.to
            same_flag = move.flag == first_move.flag

            same_from_square && same_to_square && same_flag
        end

        if !isnothing(hash_move_index)
            hash_move = moves[hash_move_index]

            moves[hash_move_index] = Move(hash_move.from, hash_move.to, hash_move.flag, HASH_MOVE_SCORE)
        end
    end
end

@inline function select_best!(moves::Vector{Move}, i::Int)::Move
    best = i

    for j in (i+1):lastindex(moves)
        if moves[j].score > moves[best].score
            best = j
        end
    end

    moves[i], moves[best] = moves[best], moves[i]

    return moves[i]
end

#===============================================================================
Quiescence search:

Limits the horizon effect by extending the search until quiet positions, i.e.,
positions without winning tactical moves, are reached. The static eval is used
as a stand-pat lower bound, which may result in a β cutoff or increase α.
Check evasions ignore stand-pat.
===============================================================================#

function quiescence!(position::Position, ply::Int, α::Int, β::Int, context::SearchContext)::Int
    buffers = context.buffers

    context.nodes += 1

    if ply > context.seldepth
        context.seldepth = ply
    end

    check_limits!(context)

    if context.stopped
        return 0
    end

    # 50 move
    fifty_move_score_result = fifty_move_score(position, ply)
    if !isnothing(fifty_move_score_result)
        return fifty_move_score_result
    end

    if ply ≥ MAX_PLY
        return evaluate(position, context.accumulator)
    end

    moving_color = Int(position.side)
    in_check_now = in_check(position, moving_color)
    moves = buffers[ply + 1]

    if in_check_now
        # No stand pat, search every check evasion
        generate_moves!(moves, position)
        best_score = - (MATE + 1)
    else
        stand_pat = evaluate(position, context.accumulator)
        
        if stand_pat ≥ β
            return stand_pat
        end

        if stand_pat > α
            α = stand_pat
        end

        best_score = stand_pat
        generate_captures!(moves, position)
    end

    score_moves!(moves, position, nothing, NO_KILLERS, context.quiet_history)

    legal = 0

    for i in eachindex(moves)
        move = select_best!(moves, i)
        
        child = make_move(position, move)

        if in_check(child, moving_color)
            continue
        end

        legal += 1

        nnue_add!(position, context, move)

        score = - quiescence!(child, ply + 1, - β, - α, context)

        nnue_remove!(position, context, move)

        if context.stopped
            return 0
        end

        best_score = max(best_score, score)
        α = max(α, best_score)
        if α ≥ β
            break
        end
    end

    if in_check_now && (legal == 0)
        return - MATE + ply
    end

    return best_score
end

#===============================================================================
Negamax
===============================================================================#

function negamax!(
    position::Position, 
    depth::Int, 
    ply::Int, 
    α::Int,
    β::Int,
    context::SearchContext,
    pv::Bool,
    null_move::Bool
)::Int
    buffers = context.buffers
    history = context.history
    tried_quiet_moves = context.tried_quiet_moves
    pv_table = context.pv
    root_index = context.root_index
    stack = context.stack

    context.nodes += 1

    if ply > context.seldepth
        context.seldepth = ply
    end

    if pv
        clear_pv!(pv_table, ply)
    end

    check_limits!(context)

    if context.stopped
        return 0
    end

    #===============================================================================
    Draw detection
    ===============================================================================#
    fifty_move_score_result = fifty_move_score(position, ply)
    if !isnothing(fifty_move_score_result)
        return fifty_move_score_result
    end

    if is_repetition(history, root_index, Int(position.halfmove))
        return 0
    end

    if depth ≤ 0
        return quiescence!(position, ply, α, β, context)
    end

    α_original = α
    #===============================================================================
    TT Probing
    ===============================================================================#

    tt_move = nothing
    info = tt_probe(position.hash, ply)

    if !isnothing(info)
        tt_move = info[1]
        if !pv && (info[4] ≥ depth)
            if (info[5] == TT_BOUND_EXACT) || ((info[5] == TT_BOUND_LOWER) && (info[2] ≥ β)) || ((info[5] == TT_BOUND_UPPER) && (info[2] ≤ α))
                return info[2]
            end
        end
    end

    moving_color = Int(position.side)

    in_check_now = in_check(position, moving_color)

    static_eval = 0

    if !pv && !in_check_now
        static_eval = evaluate(position, context.accumulator)

        #===============================================================================
        Reverse Futility Pruning:

        Prune a branch if the static eval is significantly higher than β, because the
        opponent will most likely avoid it.
        ===============================================================================#
        margin = RFP_MARGIN_MULTIPLIER * depth + RFP_MARGIN_BASE
        
        if depth ≤ RFP_MAX_DEPTH
            if (static_eval - margin ≥ β) && (abs(β) < MATE - MAX_PLY)
                return static_eval - margin
            end
        end

        #===============================================================================
        Null Move Pruning:

        Except in the case of zugzwang, it will always be better to make a move than to
        skip our turn. If we skip our turn (make a null move), and the score is still
        above β, we can prune the branch. Avoid NMP in pawn endgames for obvious
        reasons.

        Whether the null move should increment the halfmove counter is controversial.
        ===============================================================================#
        if (depth ≥ NMP_MIN_DEPTH) && !null_move && (static_eval ≥ β + NMP_MARGIN) && has_non_pawn_material(position) && (abs(β) < MATE - MAX_PLY)
            reduction = min(depth, NMP_BASE + depth ÷ NMP_DIVISOR)
            search_depth = max(1, depth - reduction)

            child = make_null_move(position)
            push!(history, child.hash)

            score = - negamax!(child, search_depth, ply + 1, - β, - β + 1, context, false, true)

            pop!(history)

            if context.stopped
                return 0
            end

            if score ≥ β
                if score ≥ MATE - MAX_PLY
                    return β
                else
                    return score
                end
            end
        end
    end

    moves = buffers[ply + 1]
    node_quiet_moves = tried_quiet_moves[ply + 1]
    empty!(node_quiet_moves)

    killer1 = stack[ply + 1].killer1
    killer2 = stack[ply + 1].killer2

    generate_moves!(moves, position)
    score_moves!(moves, position, tt_move, (killer1, killer2), context.quiet_history)

    best_score = - (MATE + 1)
    best_move = nothing

    legal = 0
    quiets = 0
    skip_quiets = false # for LMP 

    if pv
        threshold = LMR_MIN_MOVES_PV
    else
        threshold = LMR_MIN_MOVES_NON_PV
    end

    for i in eachindex(moves)
        move = select_best!(moves, i)

        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        legal += 1

        quiet = is_quiet_move(position, move)

        #===============================================================================
        Late Move Pruning:

        If a quiet move occurs late in the move ordering, it probably sucks.
        ===============================================================================#

        if !pv && !in_check_now && quiet && (depth ≤ LMP_MAX_DEPTH) && (legal > 1) && (best_score > - (MATE - MAX_PLY))
            quiets += 1

            if quiets > LMP_BASE + LMP_MULTIPLIER * depth^2
                skip_quiets = true
            end
        end

        if quiet & skip_quiets
            # important if move is killer or gives check
            is_important = (same_move(move, killer1) || same_move(move, killer2)) || (in_check(child, 3 - moving_color))

            if !is_important
                continue
            end
        end

        #===============================================================================
        Futility Pruning:

        Quiet moves are unlikely to raise the static eval drastically. Futility pruning 
        skips such quiet moves when the score is significantly below α. Does not prune
        captures, promos, check evasions, or checks.
        ===============================================================================#
        if !pv && !in_check_now && quiet && (depth ≤ FP_MAX_DEPTH) && (-(MATE - MAX_PLY) < α < (MATE - MAX_PLY))
            fut = static_eval + FP_MARGIN_BASE + FP_MARGIN_MULTIPLIER * depth

            if fut ≤ α
                opposing_color = 3 - Int(moving_color)

                if !in_check(child, opposing_color)
                    best_score = max(best_score, fut)
                    continue
                end
            end
        end

        if quiet
            push!(node_quiet_moves, move)
        end

        nnue_add!(position, context, move)

        #===============================================================================
        Late Move Reduction:

        Apply a reduction to moves occuring towards the end of the move ordering.
        ===============================================================================#

        reduction = 0
        
        if (legal > threshold) && (depth ≥ LMR_MIN_DEPTH) && !in_check_now && quiet
            is_killer = same_move(move, killer1) || same_move(move, killer2)
            reduction = lmr_reduction(depth, legal, pv, is_killer)
            reduction = min(reduction, depth - 2)
        end

        push!(history, child.hash)

        #===============================================================================
        Principal Variation Search:

        The principal variation is probably best, so it is searched with a full window: [α, β]. By 
        contrast, ensuing moves are searched with a null window: [α, α+1]. If α is
        raised, we re-search it with the full window.
        ===============================================================================#

        if legal == 1
            # Full window on first move
            score = - negamax!(child, depth - 1, ply + 1, - β, - α, context, pv, false)

            if !context.stopped && pv && (score > α)
                update_pv!(pv_table, ply, move)
            end
        else
            # Null window scout search
            score = - negamax!(child, depth - 1 - reduction, ply + 1, - α - 1, - α, context, false, false)

            if !context.stopped && (reduction > 0) && (score > α)
                score = - negamax!(child, depth - 1, ply + 1, - α - 1, - α, context, false, false)
            end

            # Re-search full window
            if !context.stopped && (score > α) && (score < β)
                score = - negamax!(child, depth - 1, ply + 1, - β, - α, context, pv, false)

                if !context.stopped && pv && (score > α)
                    update_pv!(pv_table, ply, move)
                end
            end
        end

        nnue_remove!(position, context, move)
        pop!(history)

        if context.stopped
            return 0
        end

        if score > best_score
            best_score = score
            best_move = move
        end

        if best_score > α
            α = best_score
        end

        if α ≥ β
            if quiet
                # History heuristic
                bonus = history_bonus(depth)

                update_quiet_history!(context.quiet_history, Int(position.side), move, bonus)

                for previous in node_quiet_moves
                    if !same_move(previous, move)
                        update_quiet_history!(context.quiet_history, Int(position.side), previous, - bonus)
                    end
                end
                
                update_killers!(stack, ply, move)
            end
            break
        end
    end

    if legal == 0
        if in_check_now
            # Checkmate
            return - MATE + ply
        else
            # Stalemate
            return 0
        end
    end

    if best_score ≤ α_original
        bound = TT_BOUND_UPPER
    elseif best_score ≥ β
        bound = TT_BOUND_LOWER
    else
        bound = TT_BOUND_EXACT
    end

    tt_store!(position.hash, best_move, best_score, 0, depth, bound, ply, pv)

    return best_score
end

function fifty_move_score(position::Position, ply::Int)::Union{Nothing, Int}
    if position.halfmove < 100
        return nothing
    end

    moving_color = Int(position.side)

    if !in_check(position, moving_color)
        return 0
    end
    
    moves = generate_moves(position)

    for move in moves
        child = make_move(position, move)

        if !in_check(child, moving_color)
            # Evasion ==> not checkmate
            return 0
        end
    end

    return - (MATE - ply)
end

#===============================================================================
PV helpers
===============================================================================#

@inline function clear_pv!(pv::PVTable, ply::Int)::Nothing
    @inbounds pv.lengths[ply + 1] = 0
    return nothing
end

@inline function update_pv!(pv::PVTable, ply::Int, move::Move)::Nothing
    row = ply + 1
    child = ply + 2
    len = @inbounds pv.lengths[child]

    @inbounds pv.moves[row, 1] = move

    @inbounds for i in 1:len
        pv.moves[row, i + 1] = pv.moves[child, i]
    end

    @inbounds pv.lengths[row] = len + 1

    return nothing
end

function pv_line(pv::PVTable)::Vector{Move}
    len = @inbounds pv.lengths[1]
    line = Vector{Move}(undef, len)

    @inbounds for i in 1:len
        line[i] = pv.moves[1, i]
    end

    return line
end

function sanitize_pv(position::Position, history::Vector{UInt64}, pv::Vector{Move})::Vector{Move}
    counts = Dict{UInt64, Int}()

    for hist in history
        counts[hist] = 1 + get(counts, hist, 0)
    end

    result = Move[]

    pos = position

    moving_color = Int(pos.side)

    for (index, move) in enumerate(pv)
        if pos.halfmove ≥ 100
            break
        end
    
        # Stop if it's already threefold
        if get(counts, pos.hash, 0) ≥ 3
            break
        end
    
        # Stop if position occured once after the PV move.
        if (get(counts, pos.hash, 0) ≥ 2) && (index > 1)
            break
        end

        child = make_move(pos, move)

        if in_check(child, moving_color)
            break
        end

        push!(result, move)
        counts[child.hash] = 1 + get(counts, child.hash, 0)

        pos = child
        moving_color = Int(pos.side)
    end

    return result
end

#===============================================================================
NNUE Helpers
===============================================================================#

@inline function nnue_prep!(position::Position, context::SearchContext)::Nothing
    if NNUE_ENABLED[]
        net = NNUE_NETWORK[]

        if !isnothing(net)
            nnue_rebuild!(context.accumulator, position, net)
        end
    end

    return nothing
end

@inline function nnue_add!(position::Position, context::SearchContext, move::Move)::Nothing
    if NNUE_ENABLED[]
        net = NNUE_NETWORK[]

        if !isnothing(net)
            nnue_move!(context.accumulator, position, net, move, 1)
        end
    end

    return nothing
end

@inline function nnue_remove!(position::Position, context::SearchContext, move::Move)::Nothing
    if NNUE_ENABLED[]
        net = NNUE_NETWORK[]

        if !isnothing(net)
            nnue_move!(context.accumulator, position, net, move, - 1)
        end
    end

    return nothing
end
