using Test
using Agile: Position, parse_fen, generate_moves, make_move, in_check, compute_hash, is_repetition, parse_uci_move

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