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

function build_slider_table(directions)
    table = UInt64[]

    offsets = Vector{Int}(undef, 64)

    for square in 0:63
        # Julia uses 1-based indexing
        offsets[square + 1] = length(table) + 1

        # The occupancy squares that can affect this slider
        mask = relevant_mask(square, directions)

        number_of_occupancies = Int(1) << count_ones(mask)

        # Preallocate results for every possible occupancy
        entries = zeros(UInt64, number_of_occupancies)

        occupancy_subset = zero(UInt64)

        while true
            compressed_index = Int(pext64(occupancy_subset, mask))

            # Store the attacks
            entries[compressed_index + 1] = sliding_attacks(square, occupancy_subset, directions)

            # Generate the next submask
            occupancy_subset = (occupancy_subset - mask) & mask

            if occupancy_subset == 0
                break
            end
        end
        # Add per-square entries to the table
        append!(table, entries)
    end
    return table, offsets
end

const ROOK_MASKS = [relevant_mask(square, ROOK_DIRECTIONS) for square in 0:63]
const BISHOP_MASKS = [relevant_mask(square, BISHOP_DIRECTIONS) for square in 0:63]
const ROOK_TABLE, ROOK_OFFSETS = build_slider_table(ROOK_DIRECTIONS)
const BISHOP_TABLE, BISHOP_OFFSETS = build_slider_table(BISHOP_DIRECTIONS)

@inline function rook_attacks(square::Int, occupancy::UInt64)
    @inbounds begin
        mask = ROOK_MASKS[square + 1]

        # Keep only squares relevant to the rook
        relevant_occupancy = occupancy & mask

        compressed_index = Int(pext64(relevant_occupancy, mask))

        table_index = ROOK_OFFSETS[square + 1] + compressed_index

        return ROOK_TABLE[table_index]
    end
end

@inline function bishop_attacks(square::Int, occupancy::UInt64)
    @inbounds begin
        mask = BISHOP_MASKS[square + 1]

        relevant_occupancy = occupancy & mask

        compressed_index = Int(pext64(relevant_occupancy, mask))

        table_index = BISHOP_OFFSETS[square + 1] + compressed_index

        return BISHOP_TABLE[table_index]
    end
end

function build_between()
    between = zeros(UInt64, 64, 64)

    for i in 0:63, j in 0:63
        if i == j
            continue
        end

        if rook_attacks(i, UInt64(0) & bit(j)) != 0
            between[i+1, j+1] = rook_attacks(i, bit(j)) & rook_attacks(j, bit(i))

        elseif bishop_attacks(i, UInt64(0) & bit(j)) != 0
            between[i+1, j+1] = bishop_attacks(i, bit(j)) & bishop_attacks(j, bit(i))
        end
    end

    return between
end

const BETWEEN = build_between()

const KNIGHT_DELTAS = ((1,2),(2,1),(2,-1),(1,-2),(-1,-2),(-2,-1),(-2,1),(-1,2))
const KING_DELTAS = ((1,0),(-1,0),(0,1),(0,-1),(1,1),(1,-1),(-1,1),(-1,-1))

function build_leaper(deltas)
    attacks = zeros(UInt64, 64)

    for square in 0:63
        starting_file = square & 7
        starting_rank = square >> 3

        for (file_delta, rank_delta) in deltas
            target_file = starting_file + file_delta
            target_rank = starting_rank + rank_delta

            if (0 <= target_file < 8) && (0 <= target_rank < 8)
                target_square = 8 * target_rank + target_file

                # Add target square to attacks bitboard
                attacks[square + 1] |= bit(target_square)
            end
        end
    end
    return attacks
end

const KNIGHT_ATTACKS = build_leaper(KNIGHT_DELTAS)
const KING_ATTACKS   = build_leaper(KING_DELTAS)

function build_pawn_attacks(color)
    attacks = zeros(UInt64, 64)

    if color == WHITE
        rank_direction = 1
    else
        rank_direction = -1
    end

    for square in 0:63
        starting_file = square & 7
        starting_rank = square >> 3

        # Pawns attack diagonally
        for file_direction in (-1, 1)
            target_file = starting_file + file_direction
            target_rank = starting_rank + rank_direction

            if (0 <= target_file < 8) && (0 <= target_rank < 8)
                target_square = 8 * target_rank + target_file
                
                # Add the target square to the attacks bitboard
                attacks[square + 1] |= bit(target_square)
            end
        end
    end
    return attacks
end

const PAWN_ATTACKS = (build_pawn_attacks(WHITE), build_pawn_attacks(BLACK))
