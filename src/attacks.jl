# BMI2 instructions found here: https://discourse.julialang.org/t/bit-manipulation-instruction-set/5368/4
@inline function pext64(x::UInt64, y::UInt64)::UInt64
    return ccall("llvm.x86.bmi.pext.64", llvmcall, UInt64, (UInt64, UInt64), x, y)
end

const ROOK_DIRECTIONS = ((1,0), (-1,0), (0,1), (0,-1))
const BISHOP_DIRECTIONS = ((1,1), (1,-1), (-1,1), (-1,-1))

function sliding_attacks(square::Int, occupancy::UInt64, directions)::UInt64
    attacks = zero(UInt64)
    starting_file = square & 7
    starting_rank = square >> 3

    for (file_direction, rank_direction) in directions
        file = starting_file + file_direction
        rank = starting_rank + rank_direction

        while (0 <= file < 8) && (0 <= rank < 8)
            target_square = 8 * rank + file

            # Add the target square to the attacks bitboard
            attacks |= bit(target_square)

            # If the square is occupied, then the piece can't move any further
            if (occupancy & bit(target_square)) != UInt64(0)
                break
            end
        
            file += file_direction
            rank += rank_direction
        end
    end
    return attacks
end

function relevant_mask(square::Int, directions)::UInt64
    mask = zero(UInt64)
    starting_file = square & 7
    starting_rank = square >> 3

    for (file_direction, rank_direction) in directions
        file = starting_file + file_direction
        rank = starting_rank + rank_direction
        
        while (0 <= file < 8) && (0 <= rank < 8)
            next_file = file + file_direction
            next_rank = rank + rank_direction

            if !((0 <= next_file < 8) && (0 <= next_rank < 8))
                break
            end

            current_square = 8 * rank + file

            # Add the current square to the mask bitboard
            mask |= bit(current_square)

            file = next_file
            rank = next_rank
        end
    end
    return mask
end
