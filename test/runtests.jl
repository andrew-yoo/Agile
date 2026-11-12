using Agile: parse_fen, Position, generate_moves, make_move, in_check, compute_hash, is_repetition, parse_uci_move
using Test

function perft(position::Position, depth::Int)::UInt64
    if depth == 0
        return UInt64(1)
    end

    moving_color = Int(position.side)

    nodes = UInt64(0)

    for move in generate_moves(position)
        child = make_move(position, move)
        
        if in_check(child, moving_color)
            continue
        end

        if depth == 1
            nodes += UInt64(1)
        else
            nodes += perft(child, depth -1)
        end
    end
    return nodes
end

function perft_test(fen::String, values::Vector{Int})
    position = parse_fen(fen)

    # for depth in 1:length(values)
    for depth in 1:(length(values) - 1)
        @test perft(position, depth) == values[depth] 
    end
end

function walk_verify(position::Position, depth::Int)
    if depth == 0
        return
    end

    moving_color = Int(position.side)

    for move in generate_moves(position)
        child = make_move(position, move)
        @test child.hash == compute_hash(child)

        if in_check(child, moving_color)
            continue
        end

        walk_verify(child, depth - 1)
    end
end

function walk_verify_test(fen::String, depth::Int)
    position = parse_fen(fen)
    walk_verify(position, depth)
end

# Taken from Ethereal 
# https://raw.githubusercontent.com/AndyGrant/Ethereal/refs/heads/master/src/perft/standard.epd

@testset "Perft" begin
    perft_test("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", [20, 400, 8902, 197281, 4865609, 119060324])
    perft_test("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", [48, 2039, 97862, 4085603, 193690690])
    perft_test("4k3/8/8/8/8/8/8/4K2R w K - 0 1", [15, 66, 1197, 7059, 133987, 764643])
    perft_test("4k3/8/8/8/8/8/8/R3K3 w Q - 0 1", [16, 71, 1287, 7626, 145232, 846648])
    perft_test("4k2r/8/8/8/8/8/8/4K3 w k - 0 1", [5, 75, 459, 8290, 47635, 899442])
    perft_test("r3k3/8/8/8/8/8/8/4K3 w q - 0 1", [5, 80, 493, 8897, 52710, 1001523])
    perft_test("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", [26, 112, 3189, 17945, 532933, 2788982])
    perft_test("r3k2r/8/8/8/8/8/8/4K3 w kq - 0 1", [5, 130, 782, 22180, 118882, 3517770])
    perft_test("8/8/8/8/8/8/6k1/4K2R w K - 0 1", [12, 38, 564, 2219, 37735, 185867])
    perft_test("8/8/8/8/8/8/1k6/R3K3 w Q - 0 1", [15, 65, 1018, 4573, 80619, 413018])
    perft_test("4k2r/6K1/8/8/8/8/8/8 w k - 0 1", [3, 32, 134, 2073, 10485, 179869])
    perft_test("r3k3/1K6/8/8/8/8/8/8 w q - 0 1", [4, 49, 243, 3991, 20780, 367724])
    perft_test("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", [26, 568, 13744, 314346, 7594526, 179862938])
    perft_test("r3k2r/8/8/8/8/8/8/1R2K2R w Kkq - 0 1", [25, 567, 14095, 328965, 8153719, 195629489])
    perft_test("r3k2r/8/8/8/8/8/8/2R1K2R w Kkq - 0 1", [25, 548, 13502, 312835, 7736373, 184411439])
    perft_test("r3k2r/8/8/8/8/8/8/R3K1R1 w Qkq - 0 1", [25, 547, 13579, 316214, 7878456, 189224276])
    perft_test("1r2k2r/8/8/8/8/8/8/R3K2R w KQk - 0 1", [26, 583, 14252, 334705, 8198901, 198328929])
    perft_test("2r1k2r/8/8/8/8/8/8/R3K2R w KQk - 0 1", [25, 560, 13592, 317324, 7710115, 185959088])
    perft_test("r3k1r1/8/8/8/8/8/8/R3K2R w KQq - 0 1", [25, 560, 13607, 320792, 7848606, 190755813])
end

@testset "Zobrist" begin
    walk_verify_test("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", 4)
    walk_verify_test("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 4)
    walk_verify_test("4k3/8/8/8/8/8/8/4K2R w K - 0 1", 4)
    walk_verify_test("4k3/8/8/8/8/8/8/R3K3 w Q - 0 1", 4)
    walk_verify_test("4k2r/8/8/8/8/8/8/4K3 w k - 0 1", 4)
    walk_verify_test("r3k3/8/8/8/8/8/8/4K3 w q - 0 1", 4)
    walk_verify_test("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", 4)
    walk_verify_test("r3k2r/8/8/8/8/8/8/4K3 w kq - 0 1", 4)
    walk_verify_test("8/8/8/8/8/8/6k1/4K2R w K - 0 1", 4)
    walk_verify_test("8/8/8/8/8/8/1k6/R3K3 w Q - 0 1", 4)
    walk_verify_test("4k2r/6K1/8/8/8/8/8/8 w k - 0 1", 4)
end

@testset "Repetition" begin
    p1 = parse_fen("4k3/8/8/8/8/8/8/4K2R w - - 0 1")
    history = UInt64[p1.hash]

    # Twofold
    for mv in ("h1g1", "e8d8", "g1h1", "d8e8")
        p1 = make_move(p1, parse_uci_move(p1, mv))
        push!(history, p1.hash)
    end
    @test p1.hash == history[1]
    @test !is_repetition(history, length(history), Int(p1.halfmove))

    # Threefold
    for mv in ("h1g1", "e8d8", "g1h1", "d8e8")
        p1 = make_move(p1, parse_uci_move(p1, mv))
        push!(history, p1.hash)
    end
    @test p1.hash == history[1] == history[5]
    @test is_repetition(history, length(history), Int(p1.halfmove))
end