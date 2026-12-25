#=
Benchmark Agile NNUE networks against viriformat data.

Usage:

julia --project=tools tools/nets.jl filter [-o output.filtered] [--force] <input.vf>

julia --project=tools tools/nets.jl bench [options] <input.filtered|input.vf> [net ...]

Benchmark options include --space cp|sigmoid to choose whether RMSE is computed
over centipawn evaluations or sigmoid(score / 400) win probabilities.

The filter mirrors Bullet's default viriformat filter: board ply >= 16,
at least 4 pieces, |score| < 31339, side-to-move not in check, and the
move played is not a capture, en-passant, or promotion.

Benchmark inputs may be either a cached .filtered file or a viriformat
.vf file. In the latter case the .filtered cache is created automatically
if it does not exist.
=#

using Plots
using Dates
using Mmap
using Agile

const FILTERED_MAGIC = UInt8['A', 'G', 'F', 'I', 'L', 'T', '0', '1']
const FILTERED_VERSION = UInt32(1)
const FILTERED_RECORD_SIZE = 27
const FILTERED_HEADER_SIZE = 64

const DEFAULT_MIN_PLY = 16
const DEFAULT_MIN_PIECES = 4
const DEFAULT_MAX_EVAL = 31339

const NNUE_SCALE = 400
const NNUE_QA = 255
const NNUE_QB = 64
const MAX_STATIC_EVAL = 25000
const SIGMOID_SCALE = 400.0

@inline function read_u16(data::Vector{UInt8}, offset::Int)::UInt16
    return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
end

@inline function read_u32(data::Vector{UInt8}, offset::Int)::UInt32
    return UInt32(data[offset]) |
           (UInt32(data[offset + 1]) << 8) |
           (UInt32(data[offset + 2]) << 16) |
           (UInt32(data[offset + 3]) << 24)
end

@inline function read_u64(data::Vector{UInt8}, offset::Int)::UInt64
    value = UInt64(0)

    for i in 0:7
        value |= UInt64(data[offset + i]) << (8 * i)
    end

    return value
end

function write_u32_le(io::IO, value::UInt32)
    write(io, UInt8(value & 0xff))
    write(io, UInt8((value >> 8) & 0xff))
    write(io, UInt8((value >> 16) & 0xff))
    write(io, UInt8((value >> 24) & 0xff))
    return nothing
end

function write_u64_le(io::IO, value::UInt64)
    for i in 0:7
        write(io, UInt8((value >> (8 * i)) & 0xff))
    end

    return nothing
end

function write_filtered_header(
    io::IO;
    count::UInt64 = UInt64(0),
    min_ply::Int = DEFAULT_MIN_PLY,
    min_pieces::Int = DEFAULT_MIN_PIECES,
    max_eval::Int = DEFAULT_MAX_EVAL,
)
    write(io, FILTERED_MAGIC)
    write_u32_le(io, FILTERED_VERSION)
    write_u32_le(io, UInt32(FILTERED_RECORD_SIZE))
    write_u64_le(io, count)
    write_u32_le(io, UInt32(min_ply))
    write_u32_le(io, UInt32(min_pieces))
    write_u32_le(io, UInt32(max_eval))
    write_u32_le(io, UInt32(0x03)) # filter_tactical + filter_check
    write(io, zeros(UInt8, FILTERED_HEADER_SIZE - 40))
    return nothing
end

function read_filtered_header(data::Vector{UInt8})
    if length(data) < FILTERED_HEADER_SIZE
        error("filtered cache is too small")
    end

    for i in eachindex(FILTERED_MAGIC)
        if data[i] ≠ FILTERED_MAGIC[i]
            error("not an Agile filtered cache")
        end
    end

    version = read_u32(data, 9)
    record_size = read_u32(data, 13)
    count = read_u64(data, 17)
    min_ply = Int(read_u32(data, 25))
    min_pieces = Int(read_u32(data, 29))
    max_eval = Int(read_u32(data, 33))

    if version ≠ FILTERED_VERSION
        error("unsupported filtered cache version: $version")
    end

    if record_size ≠ FILTERED_RECORD_SIZE
        error("unexpected filtered record size: $record_size")
    end

    expected = UInt64(FILTERED_HEADER_SIZE) + count * UInt64(FILTERED_RECORD_SIZE)

    if UInt64(length(data)) < expected
        error("filtered cache is truncated")
    end

    return (
        count = Int(count),
        min_ply = min_ply,
        min_pieces = min_pieces,
        max_eval = max_eval,
    )
end

@inline function piece_nibble(lo::UInt64, hi::UInt64, index::Int)::UInt8
    if index < 16
        return UInt8((lo >> (4 * index)) & 0x0f)
    else
        return UInt8((hi >> (4 * (index - 16))) & 0x0f)
    end
end

function decode_position(data::Vector{UInt8}, start::Int)
    occupancy = ltoh(unsafe_load(Ptr{UInt64}(pointer(data, start))))
    pieces_lo = ltoh(unsafe_load(Ptr{UInt64}(pointer(data, start + 8))))
    pieces_hi = ltoh(unsafe_load(Ptr{UInt64}(pointer(data, start + 16))))

    bitboards = zeros(UInt64, 8)
    mailbox = zeros(UInt8, 64)

    occ = occupancy
    index = 0
    has_castling_rook = false

    while occ ≠ 0
        square = trailing_zeros(occ)
        occ &= occ - UInt64(1)

        nibble = piece_nibble(pieces_lo, pieces_hi, index)
        index += 1

        piece_type = nibble & 0x07
        color = (nibble & 0x08) == 0 ? Int(Agile.WHITE) : Int(Agile.BLACK)

        if piece_type == 6
            piece = Int(Agile.ROOK)
            has_castling_rook = true
        elseif piece_type ≤ 5
            piece = Int(piece_type) + 1
        else
            error("invalid piece nibble in viriformat header")
        end

        square_bit = UInt64(1) << square
        bitboards[piece] |= square_bit
        bitboards[color == Int(Agile.WHITE) ? Agile.WHITE_OCCUPANCY : Agile.BLACK_OCCUPANCY] |= square_bit
        mailbox[square + 1] = UInt8(piece)
    end

    castling = UInt8(0)
    castle_rooks = (UInt8(Agile.NO_SQUARE), UInt8(Agile.NO_SQUARE), UInt8(Agile.NO_SQUARE), UInt8(Agile.NO_SQUARE))

    if has_castling_rook
        white_king_bits = bitboards[Agile.KING] & bitboards[Agile.WHITE_OCCUPANCY]
        black_king_bits = bitboards[Agile.KING] & bitboards[Agile.BLACK_OCCUPANCY]
        white_king = white_king_bits == 0 ? -1 : trailing_zeros(white_king_bits)
        black_king = black_king_bits == 0 ? -1 : trailing_zeros(black_king_bits)

        occ = occupancy
        index = 0

        while occ ≠ 0
            square = trailing_zeros(occ)
            occ &= occ - UInt64(1)

            nibble = piece_nibble(pieces_lo, pieces_hi, index)
            index += 1

            if (nibble & 0x07) == 6
                if (nibble & 0x08) == 0
                    if square > white_king
                        castling |= Agile.CASTLE_WK
                        castle_rooks = Base.setindex(castle_rooks, UInt8(square), 1)
                    else
                        castling |= Agile.CASTLE_WQ
                        castle_rooks = Base.setindex(castle_rooks, UInt8(square), 2)
                    end
                else
                    if square > black_king
                        castling |= Agile.CASTLE_BK
                        castle_rooks = Base.setindex(castle_rooks, UInt8(square), 3)
                    else
                        castling |= Agile.CASTLE_BQ
                        castle_rooks = Base.setindex(castle_rooks, UInt8(square), 4)
                    end
                end
            end
        end
    end

    ep_side = data[start + 24]
    side = (ep_side & 0x80) == 0 ? Agile.WHITE : Agile.BLACK
    ep_field = ep_side & 0x7f
    ep = ep_field ≥ 64 ? UInt8(Agile.NO_SQUARE) : UInt8(ep_field)
    halfmove = UInt16(data[start + 25])
    fullmove = read_u16(data, start + 26)

    position = Agile.Position(
        Agile.SVector{8, UInt64}(bitboards),
        UInt8(side),
        castling,
        castle_rooks,
        ep,
        halfmove,
        fullmove,
        Agile.SVector{64, UInt8}(mailbox),
        UInt64(0),
    )

    ply = max(0, (Int(fullmove) - 1) * 2 + (side == Agile.BLACK ? 1 : 0))

    return position, ply
end

@inline function write_position_record!(
    buffer::Vector{UInt8},
    offset::Int,
    position::Agile.Position,
    score_bits::UInt16,
    result::UInt8,
)::Nothing
    white_occupancy = position.bitboards[Agile.WHITE_OCCUPANCY]
    black_occupancy = position.bitboards[Agile.BLACK_OCCUPANCY]
    occupancy = white_occupancy | black_occupancy

    pieces_lo = UInt64(0)
    pieces_hi = UInt64(0)

    bits = occupancy
    index = 0

    while bits ≠ 0
        square = trailing_zeros(bits)
        bits &= bits - UInt64(1)

        piece = Int(position.mailbox[square + 1])
        color_bit = (black_occupancy & (UInt64(1) << square)) == 0 ? 0x00 : 0x08
        nibble = UInt64((piece - 1) | color_bit)

        if index < 16
            pieces_lo |= nibble << (4 * index)
        else
            pieces_hi |= nibble << (4 * (index - 16))
        end

        index += 1
    end

    @inbounds for byte in 0:7
        buffer[offset + byte] = UInt8((occupancy >> (8 * byte)) & 0xff)
        buffer[offset + 8 + byte] = UInt8((pieces_lo >> (8 * byte)) & 0xff)
        buffer[offset + 16 + byte] = UInt8((pieces_hi >> (8 * byte)) & 0xff)
    end

    @inbounds begin
        buffer[offset + 24] = UInt8(score_bits & 0xff)
        buffer[offset + 25] = UInt8((score_bits >> 8) & 0xff)
        buffer[offset + 26] = UInt8((result << 1) | (position.side == Agile.BLACK ? 0x01 : 0x00))
    end

    return nothing
end

@inline function encode_move_flag(raw_move::UInt16, mtype::UInt16)::UInt8
    if mtype == 1
        return Agile.flag.EP
    elseif mtype == 2
        return Agile.flag.CASTLE
    elseif mtype == 3
        return UInt8(Int(Agile.flag.PROMO_N) + Int((raw_move >> 12) & 0x03))
    else
        return Agile.flag.QUIET
    end
end

function filter_viriformat(
    input_path::String,
    output_path::String;
    min_ply::Int = DEFAULT_MIN_PLY,
    min_pieces::Int = DEFAULT_MIN_PIECES,
    max_eval::Int = DEFAULT_MAX_EVAL,
    force::Bool = false,
    max_games::Int = typemax(Int),
)
    if !isfile(input_path)
        error("input file does not exist: $input_path")
    end

    output_path = abspath(output_path)

    if isfile(output_path) && !force
        error("output already exists: $output_path (use --force to overwrite)")
    end

    mkpath(dirname(output_path))
    tmp_path = output_path * ".tmp"
    rm(tmp_path; force = true)

    games = 0
    positions = 0
    kept = 0
    t0 = time()
    last_report = t0

    buffer = Vector{UInt8}(undef, 1 << 20)
    bpos = 1

    open(tmp_path, "w+") do destination
        write_filtered_header(
            destination;
            count = UInt64(0),
            min_ply = min_ply,
            min_pieces = min_pieces,
            max_eval = max_eval,
        )

        open(input_path) do source
            data = Mmap.mmap(source)
            n = length(data)
            i = 1

            while (i + 31 ≤ n) && (games < max_games)
                occupancy = ltoh(unsafe_load(Ptr{UInt64}(pointer(data, i))))

                if occupancy == 0
                    len = ltoh(unsafe_load(Ptr{UInt16}(pointer(data, i + 10))))
                    i += 20 + Int(len)
                    continue
                end

                result = data[i + 30] & 0x03

                position, ply = decode_position(data, i)
                i += 32
                games += 1

                while i + 3 ≤ n
                    record = ltoh(unsafe_load(Ptr{UInt32}(pointer(data, i))))
                    i += 4

                    if record == 0
                        break
                    end

                    raw_move = UInt16(record & 0xffff)
                    score_bits = UInt16(record >> 16)
                    score = reinterpret(Int16, score_bits)
                    mtype = (raw_move >> 14) & 0x03
                    from = Int(raw_move & 0x3f)
                    to = Int((raw_move >> 6) & 0x3f)

                    positions += 1

                    tactical = (mtype == 1) ||
                               (mtype == 3) ||
                               ((mtype == 0) && (position.mailbox[to + 1] ≠ Agile.EMPTY))

                    passes = ply ≥ min_ply &&
                             abs(Int(score)) < max_eval &&
                             count_ones(position.bitboards[Agile.WHITE_OCCUPANCY] |
                                        position.bitboards[Agile.BLACK_OCCUPANCY]) ≥ min_pieces &&
                             !tactical &&
                             !Agile.in_check(position, Int(position.side))

                    if passes
                        if bpos + FILTERED_RECORD_SIZE - 1 > length(buffer)
                            write(destination, view(buffer, 1:(bpos - 1)))
                            bpos = 1
                        end

                        write_position_record!(buffer, bpos, position, score_bits, result)
                        bpos += FILTERED_RECORD_SIZE
                        kept += 1
                    end

                    move_flag = encode_move_flag(raw_move, mtype)
                    move = Agile.Move(UInt8(from), UInt8(to), move_flag, Int32(0))
                    position = Agile.make_move(position, move)
                    ply += 1
                end

                if (games % 10_000 == 0) || (time() - last_report ≥ 5.0)
                    now = time()
                    elapsed = now - t0
                    rate = elapsed > 0 ? positions / elapsed : 0.0
                    pct = positions == 0 ? 0.0 : 100.0 * kept / positions
                    println(
                        stderr,
                        "filtered: $games games, $positions positions, $kept kept ($(round(pct; digits=2))%), ",
                        "$(round(Int, rate)) pos/s",
                    )
                    last_report = now
                end
            end

            if bpos > 1
                write(destination, view(buffer, 1:(bpos - 1)))
            end
        end

        flush(destination)
        seek(destination, 16)
        write_u64_le(destination, UInt64(kept))
        flush(destination)
    end

    if isfile(output_path)
        rm(output_path; force = true)
    end
    mv(tmp_path, output_path)

    elapsed = time() - t0
    pct = positions == 0 ? 0.0 : 100.0 * kept / positions
    println(
        stderr,
        "saved $output_path: $kept / $positions positions ($(round(pct; digits=2))%) ",
        "from $games games in $(round(elapsed; digits=1))s",
    )

    return kept
end

@inline function record_offset(index::Int)::Int
    return FILTERED_HEADER_SIZE + (index - 1) * FILTERED_RECORD_SIZE + 1
end

function discover_nets(input_path::String)::Vector{String}
    directory = dirname(abspath(input_path))
    names = sort(readdir(directory))
    nets = String[]

    for name in names
        if endswith(lowercase(name), ".agile")
            path = joinpath(directory, name)
            if isfile(path)
                push!(nets, path)
            end
        end
    end

    return nets
end

function net_label(path::String)::String
    name = basename(path)
    return endswith(lowercase(name), ".agile") ? name[1:(end - 6)] : name
end

function net_date(label::String)::Union{Date, Nothing}
    match_result = match(r"^(\d{8})", label)

    if isnothing(match_result)
        return nothing
    end

    try
        return Date(match_result.captures[1], "yyyymmdd")
    catch
        return nothing
    end
end

mutable struct WorkerState
    white_acc::Vector{Vector{Int16}}
    black_acc::Vector{Vector{Int16}}
    sums_cp::Vector{Float64}
    sums_sigmoid::Vector{Float64}
    counts::Vector{Int64}
    feats_w::Vector{Int}
    feats_b::Vector{Int}
end

function WorkerState(nets::Vector{Agile.NNUE})
    white_acc = [Vector{Int16}(undef, net.hidden_layer) for net in nets]
    black_acc = [Vector{Int16}(undef, net.hidden_layer) for net in nets]

    return WorkerState(
        white_acc,
        black_acc,
        zeros(Float64, length(nets)),
        zeros(Float64, length(nets)),
        zeros(Int64, length(nets)),
        Vector{Int}(undef, 32),
        Vector{Int}(undef, 32),
    )
end

@inline function index_piece_features!(
    worker::WorkerState,
    data::Vector{UInt8},
    offset::Int,
)::Tuple{Int, UInt8}
    occupancy = ltoh(unsafe_load(Ptr{UInt64}(pointer(data, offset))))
    flags = data[offset + 26]
    side = (flags & 0x01) == 0 ? Int(Agile.WHITE) : Int(Agile.BLACK)

    feats_w = worker.feats_w
    feats_b = worker.feats_b
    count = 0

    bits = occupancy
    nibble_index = 0

    while bits ≠ 0
        square = trailing_zeros(bits)
        bits &= bits - UInt64(1)

        piece_byte = data[offset + 8 + (nibble_index >> 1)]
        nibble = (nibble_index & 1) == 0 ? (piece_byte & 0x0f) : (piece_byte >> 4)
        nibble_index += 1

        piece_type = nibble & 0x07
        piece = piece_type == 6 ? Int(Agile.ROOK) : Int(piece_type) + 1
        color = (nibble & 0x08) == 0 ? Int(Agile.WHITE) : Int(Agile.BLACK)

        white_index = color == Int(Agile.WHITE) ? piece - 1 : piece + 5
        black_index = color == Int(Agile.BLACK) ? piece - 1 : piece + 5

        count += 1
        feats_w[count] = 64 * white_index + square + 1
        feats_b[count] = 64 * black_index + (square ⊻ 56) + 1
    end

    return count, UInt8(side)
end

@inline function evaluate_worker!(
    worker::WorkerState,
    nets::Vector{Agile.NNUE},
    nfeat::Int,
    side::UInt8,
    label::Int,
)
    feats_w = worker.feats_w
    feats_b = worker.feats_b
    label_probability = 1.0 / (1.0 + exp(-Float64(label) / SIGMOID_SCALE))

    @inbounds for net_index in eachindex(nets)
        net = nets[net_index]
        hidden = net.hidden_layer
        accumulator_white = worker.white_acc[net_index]
        accumulator_black = worker.black_acc[net_index]

        copyto!(accumulator_white, net.b0)
        copyto!(accumulator_black, net.b0)

        w0 = net.w0

        for feature_index in 1:nfeat
            white_feature = feats_w[feature_index]

            @simd for i in 1:hidden
                accumulator_white[i] += w0[i, white_feature]
            end
        end

        for feature_index in 1:nfeat
            black_feature = feats_b[feature_index]

            @simd for i in 1:hidden
                accumulator_black[i] += w0[i, black_feature]
            end
        end

        moving = side == Agile.WHITE ? accumulator_white : accumulator_black
        opposing = side == Agile.WHITE ? accumulator_black : accumulator_white
        w1 = net.w1

        s = Int64(0)

        @simd for i in 1:hidden
            a = clamp(Int(moving[i]), 0, NNUE_QA)
            b = clamp(Int(opposing[i]), 0, NNUE_QA)

            s += Int64(a * a) * Int64(w1[i])
            s += Int64(b * b) * Int64(w1[hidden + i])
        end

        output = (s ÷ NNUE_QA) + Int64(net.b1)
        eval_stm = clamp(Int((output * NNUE_SCALE) ÷ (NNUE_QA * NNUE_QB)), -MAX_STATIC_EVAL, MAX_STATIC_EVAL)
        white_eval = side == Agile.WHITE ? eval_stm : -eval_stm

        cp_error = Float64(white_eval - label)
        worker.sums_cp[net_index] += cp_error * cp_error

        prediction_probability = 1.0 / (1.0 + exp(-Float64(white_eval) / SIGMOID_SCALE))
        sigmoid_error = prediction_probability - label_probability
        worker.sums_sigmoid[net_index] += sigmoid_error * sigmoid_error

        worker.counts[net_index] += 1
    end

    return nothing
end

function benchmark_filtered(
    cache_path::String,
    net_paths::Vector{String};
    limit::Int = typemax(Int),
)
    if isempty(net_paths)
        error("no networks supplied")
    end

    nets = Agile.NNUE[]
    labels = String[]

    for path in net_paths
        push!(nets, Agile.read_nnue(path))
        push!(labels, net_label(path))
    end

    total_positions = 0
    t0 = time()

    open(cache_path) do source
        data = Mmap.mmap(source)
        header = read_filtered_header(data)
        total_positions = min(header.count, limit)

        if total_positions == 0
            error("filtered cache contains no positions")
        end

        println(
            "benchmarking $(length(nets)) nets on $total_positions positions ",
            "with $(Threads.nthreads()) thread(s)",
        )

        thread_count = Threads.nthreads()
        workers = [WorkerState(nets) for _ in 1:thread_count]
        progress = Threads.Atomic{Int64}(0)
        report_lock = ReentrantLock()
        last_report = Ref{Float64}(time())
        report_interval = max(Int64(1), total_positions ÷ 100)

        Threads.@threads :static for group in 1:(Threads.nthreads())
            first_index = fld((group - 1) * total_positions, thread_count) + 1
            last_index = fld(group * total_positions, thread_count)
            worker = workers[group]

            if first_index ≤ last_index
                batch_start = first_index

                while batch_start ≤ last_index
                    batch_end = min(last_index, batch_start + 65_535)

                    for position_index in batch_start:batch_end
                        offset = record_offset(position_index)

                        nfeat, side = index_piece_features!(worker, data, offset)
                        score_bits = UInt16(data[offset + 24]) | (UInt16(data[offset + 25]) << 8)
                        label = Int(reinterpret(Int16, score_bits))

                        evaluate_worker!(worker, nets, nfeat, side, label)
                    end

                    done = Threads.atomic_add!(progress, Int64(batch_end - batch_start + 1)) +
                           Int64(batch_end - batch_start + 1)

                    if done ≥ total_positions || mod(done, report_interval) < Int64(batch_end - batch_start + 1)
                        lock(report_lock) do
                            now = time()

                            if (now - last_report[] ≥ 2.0) || (done ≥ total_positions)
                                pct = 100.0 * done / total_positions
                                println(stderr, "bench: $done / $total_positions positions ($(round(pct; digits=1))%)")
                                last_report[] = now
                            end
                        end
                    end

                    batch_start = batch_end + 1
                end
            end
        end

        sums_cp = zeros(Float64, length(nets))
        sums_sigmoid = zeros(Float64, length(nets))
        counts = zeros(Int64, length(nets))

        for worker in workers
            sums_cp .+= worker.sums_cp
            sums_sigmoid .+= worker.sums_sigmoid
            counts .+= worker.counts
        end

        rmses_cp = [sqrt(sums_cp[i] / counts[i]) for i in eachindex(nets)]
        rmses_sigmoid = [sqrt(sums_sigmoid[i] / counts[i]) for i in eachindex(nets)]

        ordered = sortperm(labels)
        println()
        println(rpad("net", 28), rpad("positions", 16), rpad("RMSE (cp)", 16), "RMSE (sigmoid)")

        for i in ordered
            println(
                rpad(labels[i], 28),
                rpad(string(counts[i]), 16),
                rpad(round(rmses_cp[i]; digits=4), 16),
                round(rmses_sigmoid[i]; digits=6),
            )
        end

        elapsed = time() - t0
        println("\nbenchmark completed in $(round(elapsed; digits=1))s")

        return labels, counts, rmses_cp, rmses_sigmoid
    end
end

function sorted_net_order(labels::Vector{String})
    dates = [net_date(label) for label in labels]

    if all(!isnothing, dates)
        return sortperm([(dates[i], labels[i]) for i in eachindex(labels)])
    end

    return sortperm(labels)
end

function write_results_csv(
    path::String,
    labels::Vector{String},
    counts::Vector{Int64},
    rmses_cp::Vector{Float64},
    rmses_sigmoid::Vector{Float64},
)
    path = abspath(path)
    mkpath(dirname(path))

    order = sorted_net_order(labels)

    open(path, "w") do io
        println(io, "net,date,positions,rmse_cp,rmse_sigmoid")

        for i in order
            date = net_date(labels[i])
            date_text = isnothing(date) ? "" : Dates.format(date, "yyyy-mm-dd")
            println(
                io,
                labels[i], ",",
                date_text, ",",
                counts[i], ",",
                rmses_cp[i], ",",
                rmses_sigmoid[i],
            )
        end
    end

    println("saved results: $path")
    return nothing
end

function read_results_csv(path::String)
    if !isfile(path)
        error("results file does not exist: $path")
    end

    lines = readlines(path)

    if isempty(lines)
        error("results file is empty: $path")
    end

    header = strip.(split(lines[1], ','))
    net_index = findfirst(==("net"), header)
    cp_index = findfirst(==("rmse_cp"), header)
    sigmoid_index = findfirst(==("rmse_sigmoid"), header)

    if isnothing(net_index) || isnothing(cp_index) || isnothing(sigmoid_index)
        error("results CSV must contain net, rmse_cp, and rmse_sigmoid columns")
    end

    labels = String[]
    rmses_cp = Float64[]
    rmses_sigmoid = Float64[]

    for line in lines[2:end]
        stripped = strip(line)

        if isempty(stripped)
            continue
        end

        fields = strip.(split(stripped, ','))

        if length(fields) < max(net_index, cp_index, sigmoid_index)
            error("malformed results CSV row: $line")
        end

        push!(labels, fields[net_index])
        push!(rmses_cp, parse(Float64, fields[cp_index]))
        push!(rmses_sigmoid, parse(Float64, fields[sigmoid_index]))
    end

    return labels, rmses_cp, rmses_sigmoid
end

function plot_rmse(
    labels::Vector{String},
    rmses::Vector{Float64},
    output_path::String;
    space::Symbol = :cp,
)
    dates = [net_date(label) for label in labels]
    has_dates = all(!isnothing, dates)

    order = sorted_net_order(labels)
    sorted_labels = labels[order]
    sorted_rmses = rmses[order]
    sorted_dates = dates[order]
    count = length(sorted_labels)

    if has_dates
        base_date = minimum(sorted_dates)
        raw_x = [Float64(Dates.value(date) - Dates.value(base_date)) for date in sorted_dates]
        x_values = copy(raw_x)

        # Offset points sharing a date so numbered markers do not overlap.
        i = 1
        while i ≤ length(raw_x)
            j = i
            while j < length(raw_x) && raw_x[j + 1] == raw_x[i]
                j += 1
            end

            group_size = j - i + 1

            if group_size > 1
                spacing = 0.85
                for k in i:j
                    x_values[k] = raw_x[k] + (k - (i + j) / 2) * spacing
                end
            end

            i = j + 1
        end

        min_x = minimum(raw_x)
        max_x = maximum(raw_x)
        span = max_x - min_x

        if span == 0
            tick_values = [0.0]
        else
            tick_count = min(6, max(2, round(Int, span) + 1))
            tick_values = unique(round.(collect(range(min_x, max_x; length = tick_count))))
        end

        tick_labels = [Dates.format(base_date + Day(round(Int, tick)), "yyyy-mm-dd") for tick in tick_values]
        x_label = "Date"
        x_limits = (min_x - 1.0, max_x + 1.0)
    else
        x_values = Float64.(1:count)
        tick_values = x_values
        tick_labels = sorted_labels
        x_label = "Net"
        x_limits = (0.5, count + 0.5)
    end

    ylabel_text = space === :sigmoid ? "RMSE (sigmoid(score / 400))" : "RMSE (cp)"
    title_text = space === :sigmoid ? "Agile NNUE RMSE (sigmoid space)" : "Agile NNUE RMSE"

    y_min = minimum(sorted_rmses)
    y_max = maximum(sorted_rmses)

    if y_min > 0
        y_pad = 0.08
        y_limits = (10.0^(log10(y_min) - y_pad), 10.0^(log10(y_max) + y_pad))
    else
        y_limits = nothing
    end

    gr()

    main_plot = scatter(
        x_values,
        sorted_rmses;
        yscale = :log10,
        xlabel = x_label,
        ylabel = ylabel_text,
        title = title_text,
        legend = false,
        markershape = :circle,
        markersize = 16,
        markercolor = :steelblue,
        markerstrokecolor = :white,
        markerstrokewidth = 1.5,
        xticks = (tick_values, tick_labels),
        xlims = x_limits,
        ylims = y_limits,
    )

    for i in eachindex(x_values)
        annotate!(main_plot, x_values[i], sorted_rmses[i], text(string(i), 7, :white, :center))
    end

    table_title = space === :sigmoid ? "Net / RMSE (sigmoid)" : "Net / RMSE (cp)"
    table_plot = plot(
        xlims = (0.0, 1.0),
        ylims = (0.0, count + 0.5),
        axis = false,
        framestyle = :none,
        legend = false,
        title = table_title,
        titlefontsize = 9,
    )

    digits = space === :sigmoid ? 6 : 3

    for i in eachindex(sorted_labels)
        row = "$(lpad(i, 2)). $(rpad(sorted_labels[i], 18)) $(round(sorted_rmses[i]; digits = digits))"
        annotate!(table_plot, 0.03, count + 0.5 - i, text(row, 8, :left))
    end

    layout = @layout [main{0.72w} table{0.28w}]
    combined = plot(
        main_plot,
        table_plot;
        layout = layout,
        size = (1600, 750),
        left_margin = 20 * Plots.mm,
        right_margin = 8 * Plots.mm,
        top_margin = 5 * Plots.mm,
        bottom_margin = 10 * Plots.mm,
    )

    output_path = abspath(output_path)
    mkpath(dirname(output_path))
    savefig(combined, output_path)
    println("saved plot: $output_path")

    return nothing
end

function default_filtered_path(input_path::String)::String
    base, _ = splitext(input_path)
    return base * ".filtered"
end

function is_filtered_file(path::String)::Bool
    if !isfile(path)
        return false
    end

    open(path) do io
        magic = read(io, length(FILTERED_MAGIC))

        return length(magic) == length(FILTERED_MAGIC) && magic == FILTERED_MAGIC
    end
end

function filter_command(args::Vector{String})::Int
    input = nothing
    output = nothing
    min_ply = DEFAULT_MIN_PLY
    min_pieces = DEFAULT_MIN_PIECES
    max_eval = DEFAULT_MAX_EVAL
    force = false
    max_games = typemax(Int)

    i = 1

    while i ≤ length(args)
        arg = args[i]

        if arg == "-o"
            if i == length(args)
                println(stderr, "missing value for -o")
                return 1
            end

            output = args[i + 1]
            i += 2
        elseif arg == "--force"
            force = true
            i += 1
        elseif arg == "--min-ply"
            if i == length(args)
                println(stderr, "missing value for --min-ply")
                return 1
            end
            min_ply = parse(Int, args[i + 1])
            i += 2
        elseif arg == "--min-pieces"
            if i == length(args)
                println(stderr, "missing value for --min-pieces")
                return 1
            end
            min_pieces = parse(Int, args[i + 1])
            i += 2
        elseif arg == "--max-eval"
            if i == length(args)
                println(stderr, "missing value for --max-eval")
                return 1
            end
            max_eval = parse(Int, args[i + 1])
            i += 2
        elseif arg == "--max-games"
            if i == length(args)
                println(stderr, "missing value for --max-games")
                return 1
            end
            max_games = parse(Int, args[i + 1])
            i += 2
        elseif startswith(arg, "-")
            println(stderr, "unknown option: $arg")
            return 1
        elseif isnothing(input)
            input = arg
            i += 1
        else
            println(stderr, "unexpected argument: $arg")
            return 1
        end
    end

    if isnothing(input)
        println(stderr, "missing input file")
        return 1
    end

    if !isfile(input)
        println(stderr, "file does not exist: $input")
        return 2
    end

    if isnothing(output)
        output = default_filtered_path(input)
    end

    filter_viriformat(
        input,
        output;
        min_ply = min_ply,
        min_pieces = min_pieces,
        max_eval = max_eval,
        force = force,
        max_games = max_games,
    )

    return 0
end

function bench_command(args::Vector{String})::Int
    input = nothing
    output = nothing
    csv_output = nothing
    limit = typemax(Int)
    filter_force = false
    net_paths = String[]
    min_ply = DEFAULT_MIN_PLY
    min_pieces = DEFAULT_MIN_PIECES
    max_eval = DEFAULT_MAX_EVAL
    space = :cp

    i = 1

    while i ≤ length(args)
        arg = args[i]

        if arg == "-o"
            if i == length(args)
                println(stderr, "missing value for -o")
                return 1
            end

            output = args[i + 1]
            i += 2
        elseif arg == "--csv"
            if i == length(args)
                println(stderr, "missing value for --csv")
                return 1
            end

            csv_output = args[i + 1]
            i += 2
        elseif arg == "--space"
            if i == length(args)
                println(stderr, "missing value for --space")
                return 1
            end

            value = args[i + 1]

            if value == "cp"
                space = :cp
            elseif value == "sigmoid"
                space = :sigmoid
            else
                println(stderr, "unknown space: $value (expected cp or sigmoid)")
                return 1
            end

            i += 2
        elseif arg == "--limit"
            if i == length(args)
                println(stderr, "missing value for --limit")
                return 1
            end

            limit = parse(Int, args[i + 1])
            i += 2
        elseif arg == "--force"
            filter_force = true
            i += 1
        elseif arg == "--min-ply"
            if i == length(args)
                println(stderr, "missing value for --min-ply")
                return 1
            end
            min_ply = parse(Int, args[i + 1])
            i += 2
        elseif arg == "--min-pieces"
            if i == length(args)
                println(stderr, "missing value for --min-pieces")
                return 1
            end
            min_pieces = parse(Int, args[i + 1])
            i += 2
        elseif arg == "--max-eval"
            if i == length(args)
                println(stderr, "missing value for --max-eval")
                return 1
            end
            max_eval = parse(Int, args[i + 1])
            i += 2
        elseif startswith(arg, "-")
            println(stderr, "unknown option: $arg")
            return 1
        elseif isnothing(input)
            input = arg
            i += 1
        else
            push!(net_paths, arg)
            i += 1
        end
    end

    if isnothing(input)
        println(stderr, "missing input file")
        return 1
    end

    if !isfile(input)
        println(stderr, "file does not exist: $input")
        return 2
    end

    cache_path = input

    if !is_filtered_file(input) && !endswith(lowercase(input), ".filtered")
        cache_path = default_filtered_path(input)

        if !isfile(cache_path) || filter_force
            filter_viriformat(
                input,
                cache_path;
                min_ply = min_ply,
                min_pieces = min_pieces,
                max_eval = max_eval,
                force = true,
            )
        end
    end

    if isempty(net_paths)
        net_paths = discover_nets(input)
    end

    if isempty(net_paths)
        println(stderr, "no .agile networks found")
        return 1
    end

    for path in net_paths
        if !isfile(path)
            println(stderr, "network file does not exist: $path")
            return 2
        end
    end

    labels, counts, rmses_cp, rmses_sigmoid = benchmark_filtered(cache_path, net_paths; limit = limit)

    if isnothing(output)
        output = joinpath(dirname(abspath(input)), "rmse.svg")
    end

    if isnothing(csv_output)
        output_directory = dirname(abspath(output))
        output_base, _ = splitext(basename(output))
        csv_output = joinpath(output_directory, output_base * ".csv")
    end

    write_results_csv(csv_output, labels, counts, rmses_cp, rmses_sigmoid)

    rmses = space === :sigmoid ? rmses_sigmoid : rmses_cp
    plot_rmse(labels, rmses, output; space = space)

    return 0
end

function plot_command(args::Vector{String})::Int
    input = nothing
    output = nothing
    space = :cp

    i = 1

    while i ≤ length(args)
        arg = args[i]

        if arg == "-o"
            if i == length(args)
                println(stderr, "missing value for -o")
                return 1
            end

            output = args[i + 1]
            i += 2
        elseif arg == "--space"
            if i == length(args)
                println(stderr, "missing value for --space")
                return 1
            end

            value = args[i + 1]

            if value == "cp"
                space = :cp
            elseif value == "sigmoid"
                space = :sigmoid
            else
                println(stderr, "unknown space: $value (expected cp or sigmoid)")
                return 1
            end

            i += 2
        elseif startswith(arg, "-")
            println(stderr, "unknown option: $arg")
            return 1
        elseif isnothing(input)
            input = arg
            i += 1
        else
            println(stderr, "unexpected argument: $arg")
            return 1
        end
    end

    if isnothing(input)
        println(stderr, "missing results CSV file")
        return 1
    end

    if !isfile(input)
        println(stderr, "file does not exist: $input")
        return 2
    end

    labels, rmses_cp, rmses_sigmoid = read_results_csv(input)
    rmses = space === :sigmoid ? rmses_sigmoid : rmses_cp

    if isnothing(output)
        base, _ = splitext(input)
        output = base * ".svg"
    end

    plot_rmse(labels, rmses, output; space = space)
    return 0
end

function print_usage()
    println(
        stderr,
        """
        Usage:
          julia --project=tools tools/nets.jl filter [-o output.filtered] [--force] <input.vf>
          julia --project=tools tools/nets.jl bench [-o plot.svg] [--csv results.csv] [--limit N] <input.filtered|input.vf> [net ...]
          julia --project=tools tools/nets.jl plot [-o plot.svg] [--space cp|sigmoid] <results.csv>

        Filter options:
          -o PATH            output cache path (default: input with .filtered extension)
          --force            overwrite an existing cache
          --min-ply N        minimum board ply (default: $DEFAULT_MIN_PLY)
          --min-pieces N     minimum piece count (default: $DEFAULT_MIN_PIECES)
          --max-eval N       exclude |score| >= N (default: $DEFAULT_MAX_EVAL)
          --max-games N      process at most N games (testing)

        Benchmark options:
          -o PATH            plot output path (default: rmse.svg beside input)
          --csv PATH         results CSV output path (default: matching .csv beside plot)
          --space cp|sigmoid plot loss in centipawns or sigmoid(score / 400) space (default: cp)
          --limit N          evaluate only the first N cached positions
          --force            rebuild the cache when input is a .vf file
          --min-ply N        filter setting used when creating a cache
          --min-pieces N     filter setting used when creating a cache
          --max-eval N       filter setting used when creating a cache

        Plot options:
          -o PATH            SVG output path (default: results CSV with .svg extension)
          --space cp|sigmoid plot loss in centipawns or sigmoid(score / 400) space (default: cp)
        """,
    )
    return nothing
end

function main(args::Vector{String})::Int
    if isempty(args)
        print_usage()
        return 1
    end

    command = args[1]

    if command == "filter"
        return filter_command(args[2:end])
    elseif command == "bench"
        return bench_command(args[2:end])
    elseif command == "plot"
        return plot_command(args[2:end])
    elseif command == "help" || command == "--help" || command == "-h"
        print_usage()
        return 0
    else
        println(stderr, "unknown command: $command")
        print_usage()
        return 1
    end
end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    exit(main(ARGS))
end
