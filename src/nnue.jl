const NNUE_QA = 255
const NNUE_QB = 64
const NNUE_SCALE = 400

# Mate is 32000
const MAX_STATIC_EVAL = 25000

struct NNUE
    hidden_layer::Int
    w0::Matrix{Int16}
    b0::Vector{Int16}
    w1::Vector{Int16}
    b1::Int16
end

mutable struct Accumulator
    white::Vector{Int16}
    black::Vector{Int16}
    valid::Bool
end

Accumulator() = Accumulator(Int16[], Int16[], false)

const NNUE_NETWORK = Ref{Union{Nothing, NNUE}}(nothing)
const NNUE_ENABLED = Ref{Bool}(false)

function infer_hidden(file_size::Int)::Int
    for n in 1:1024
        raw = 2 * (771 * n + 1)
        padded = ((raw + 63) ÷ 64) * 64

        if file_size == padded || file_size == raw
            return n
        end

        if raw > file_size
            break
        end
    end

    error("Invalid net size")
end

function read_nnue(file_path::String)::NNUE
    if !isfile(file_path)
        error("File not found")
    end

    bytes = read(file_path)
    file_size = length(bytes)
    hidden = infer_hidden(file_size)

    half_size = file_size ÷ 2
    values = Vector{Int16}(undef, half_size)

    @inbounds for i in 1:half_size
        low = UInt16(bytes[2*i - 1])
        high = UInt16(bytes[2*i])
        word = low | (high << 8)
        values[i] = reinterpret(Int16, word)
    end

    offset = 1

    w0 = Matrix{Int16}(undef, hidden, 768)
    count = 768 * hidden
    copyto!(w0, 1, values, offset, count)
    offset += count

    b0 = Vector{Int16}(undef, hidden)
    copyto!(b0, 1, values, offset, hidden)
    offset += hidden

    w1 = Vector{Int16}(undef, 2*hidden)
    copyto!(w1, 1, values, offset, 2 * hidden)
    offset += 2 * hidden

    b1 = values[offset]
    offset += 1

    if offset - 1 != 771 * hidden + 1
        error("")
    end

    return NNUE(hidden, w0, b0, w1, b1)
end

@inline function calculate_index(piece::Int, color::Int, square::Int, perspective::Int)::Int
    # Returns 0-based indices, aligned with Bullet and beans.bin debug: https://github.com/Kirill020708/NNUE-guide/blob/main/Debugging%20data/Basic%20NNUE%20debugging%20data.md

    if color == perspective
        index = piece - 1
    else
        # piece - 1 + 6 == piece + 5
        index = piece + 5
    end

    if perspective == WHITE
        return 64 * index + square
    else
        return 64 * index + (square ⊻ 56)
    end
end

function nnue_update_piece!(accumulator::Accumulator, net::NNUE, piece::Int, color::Int, square::Int, sign::Int)::Nothing
    white_feat = calculate_index(piece, color, square, Int(WHITE)) + 1
    black_feat = calculate_index(piece, color, square, Int(BLACK)) + 1

    if sign > 0
        @inbounds @simd for i in 1:net.hidden_layer
            accumulator.white[i] += net.w0[i, white_feat]
            accumulator.black[i] += net.w0[i, black_feat]
        end

    else
        @inbounds @simd for i in 1:net.hidden_layer
            accumulator.white[i] -= net.w0[i, white_feat]
            accumulator.black[i] -= net.w0[i, black_feat]
        end
    end
    
    return nothing
end

function nnue_rebuild!(accumulator::Accumulator, position::Position, net::NNUE)::Nothing
    hidden = net.hidden_layer

    if length(accumulator.white) != hidden
        resize!(accumulator.white, hidden)
        resize!(accumulator.black, hidden)
    end

    @inbounds for i in 1:hidden
        accumulator.white[i] = net.b0[i]
        accumulator.black[i] = net.b0[i]
    end

    @inbounds for color in (Int(WHITE), Int(BLACK))
        if color == WHITE
            occupancy = position.bitboards[WHITE_OCCUPANCY]
        else
            occupancy = position.bitboards[BLACK_OCCUPANCY]
        end

        for piece in 1:6
            piece_occupancy = position.bitboards[piece] & occupancy

            while piece_occupancy != 0
                square = trailing_zeros(piece_occupancy)

                piece_occupancy &= piece_occupancy - UInt64(1)

                nnue_update_piece!(accumulator, net, piece, color, square, 1)
            end
        end
    end

    accumulator.valid = true

    return nothing
end

function nnue_castle(to::Int)::Tuple{Int, Int}
    if to == 6
        # White O-O
        return (7,5)

    elseif to == 2
        # White O-O-O
        return (0,3)
    
    elseif to == 62
        # Black O-O
        return (63,61)
    
    else
        # Black O-O-O
        return (56, 59)
    end
end

function nnue_move!(accumulator::Accumulator, position::Position, net::NNUE, move::Move, sign::Int)::Nothing
    moving_color = Int(position.side)
    opposing_color = 3 - moving_color

    to, from = Int(move.to), Int(move.from)

    moving_piece = Int(position.mailbox[from + 1])

    nnue_update_piece!(accumulator, net, moving_piece, moving_color, from, - sign)

    if move.flag == flag.EP
        if moving_color == WHITE
            captured_pawn_square = to - 8
        else
            captured_pawn_square = to + 8
        end

        nnue_update_piece!(accumulator, net, Int(PAWN), opposing_color, captured_pawn_square, - sign)
    
    elseif move.flag == flag.CASTLE
        rook_from, rook_to = nnue_castle(to)

        nnue_update_piece!(accumulator, net, Int(ROOK), moving_color, rook_from, - sign)
        nnue_update_piece!(accumulator, net, Int(ROOK), moving_color, rook_to, sign)

    elseif move.flag in (flag.PROMO_N, flag.PROMO_B, flag.PROMO_R, flag.PROMO_Q)
        captured_piece = Int(position.mailbox[to + 1])

        if captured_piece != EMPTY
            nnue_update_piece!(accumulator, net, captured_piece, opposing_color, to, - sign)
        end

        promoted_piece = Int(move.flag)
        nnue_update_piece!(accumulator, net, promoted_piece, moving_color, to, sign)

        accumulator.valid = true

        return nothing
    
    else
        captured_piece = Int(position.mailbox[to + 1])

        if captured_piece != EMPTY
            nnue_update_piece!(accumulator, net, captured_piece, opposing_color, to, - sign)
        end
    end

    nnue_update_piece!(accumulator, net, moving_piece, moving_color, to, sign)

    accumulator.valid = true

    return nothing
end

function evaluate_nnue(position::Position)::Int
    net = NNUE_NETWORK[]

    if isnothing(net)
        error("No net")
    end

    accumulator = Accumulator()
    
    nnue_rebuild!(accumulator, position, net)

    return evaluate_nnue(position, accumulator, net)
end

function evaluate_nnue(position::Position, accumulator::Accumulator, net::NNUE)::Int
    if !accumulator.valid || length(accumulator.white) != net.hidden_layer
        nnue_rebuild!(accumulator, position, net)
    end

    if position.side == WHITE
        moving_accumulator = accumulator.white
        opposing_accumulator = accumulator.black
    else
        moving_accumulator = accumulator.black
        opposing_accumulator = accumulator.white
    end

    hidden = net.hidden_layer
    s = Int64(0)

    @inbounds @simd for i in 1:hidden
        a = clamp(Int(moving_accumulator[i]), 0, NNUE_QA)
        b = clamp(Int(opposing_accumulator[i]), 0, NNUE_QA)

        s += a^2 * Int64(net.w1[i])
        s += b^2 * Int64(net.w1[hidden + i])
    end

    score = (s ÷ NNUE_QA) + Int64(net.b1)

    return clamp(Int((score * NNUE_SCALE) ÷ (NNUE_QA * NNUE_QB)), - MAX_STATIC_EVAL, MAX_STATIC_EVAL)
end

function extension_files(directory::String, extension::String="agile")::Vector{String}
    if !isdir(directory)
        return String[]
    end

    files = String[]

    for name in readdir(directory)
        if !endswith(lowercase(name), ".$extension")
            continue
        end

        file_path = joinpath(directory, name)

        if isfile(file_path)
            push!(files, file_path)
        end
    end

    return sort(files)
end

function default_net_locations()::Vector{String}
    possible = String[]

    # AOT Compiled
    push!(possible, dirname(Sys.BINDIR))
    push!(possible, Sys.BINDIR)

    # Julia JIT Compiler
    push!(possible, normpath(joinpath(@__DIR__, "..")))
    push!(possible, pwd())
   
    try
        push!(possible, dirname(abspath(Base.PROGRAM_FILE)))
    catch
    end

    unique!(possible)

    paths = String[]

    for p in possible
        for path in extension_files(p)
            if !(path in paths)
                push!(paths, path)
            end
        end
    end


    return unique(paths)
end

function load_net!(path::String)::NNUE
    net = read_nnue(path)
    
    NNUE_NETWORK[] = net
    NNUE_ENABLED[] = true

    println("info string NNUE Net loaded: $(path), HL: $(net.hidden_layer)")

    return net
end

function load_default_net!()::Bool
    defaults = default_net_locations()
    
    for path in defaults
        if !isfile(path)
            continue
        end

        try load_net!(path)
            return true
        catch
            println("info string NNUE net loading failed: $path")
        end
    end

    return false
end

function __init__()::Nothing
    load_default_net!()
    return nothing
end
