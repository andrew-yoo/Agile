# A1 = 0, H1 = 7, A8 = 56, H8 = 63

const FILE_A = 0x0101010101010101
const FILE_H = 0x8080808080808080

const RANK_1 = 0x00000000000000FF
const RANK_2 = 0x000000000000FF00
const RANK_3 = 0x0000000000FF0000
const RANK_4 = 0x00000000FF000000
const RANK_5 = 0x000000FF00000000
const RANK_6 = 0x0000FF0000000000
const RANK_7 = 0x00FF000000000000
const RANK_8 = 0xFF00000000000000

north(bb) = bb << 8
south(bb) = bb >> 8
east(bb) = (bb & ~FILE_H) << 1
west(bb) = (bb & ~FILE_A) >> 1
ne(bb) = (bb & ~FILE_H) << 9
nw(bb) = (bb & ~FILE_A) << 7
se(bb) = (bb & ~FILE_H) >> 7
sw(bb) = (bb & ~FILE_A) >> 9

@inline function castling_to(king::Int, rook::Int)::Tuple{Int, Int}
    # Clear last 3 LSB to get either A1 (0) of A8 (56)
    rank = king & ~7

    # king to, rook to
    if king > rook
        return rank + 2, rank + 3
    else
        return rank + 6, rank + 5
    end
end

@inline function pop_lsb!(bb::Ref{UInt64})
    square = trailing_zeros(bb[])
    bb[] &= bb[] - UInt64(1)
    return square
end

@inline bit(square) = UInt64(1) << square

function print_bb(bb::UInt64)
    for rank in 7:-1:0
        for file in 0:7
            square_index = 8 * rank + file
            shifted_bitboard = bb >> square_index
            square_bit = shifted_bitboard & UInt64(1)
            
            if square_bit == UInt64(1)
                print("1 ")
            else
                print(". ")
            end
        end
        println()
    end
end
