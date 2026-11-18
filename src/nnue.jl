const NNUE_QA = 255
const NNUE_QB = 64
const NNUE_SCALE = 400

struct NNUE
    hidden_layer::Int
    w0::Matrix{Int16}
    b0::Vector{Int16}
    w1::Vector{Int16}
    b1::Int16
end

function infer_hidden(file_size::Int)::Int
    for n in 1:1024
        raw = 2 * (771 * n + 1)
        padded = ((raw + 63) ÷ 64) * 64

        if file_size == padded
            return hidden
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
        low = UInt16(bytes(2*i - 1))
        high = UInt16(bytes(2*i))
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
    offset += hidden

    b1 = values[offset]
    offset += 1

    if offset - 1 != 771 * hidden + 1
        error("")
    end

    return NNUE(hidden, w0, b0, w1, b1)
end

@inline function calculate_index(piece::Int, color::Int, square::Int, perspective::Int)::Int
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

function evaluate_nnue(position::Position)::Int
    
end
