using Agile: parse_fen, perft
using Test

@testset "Perft" begin
    pos01 = parse_fen("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
    @test perft(pos01, 1) == 20
    @test perft(pos01, 2) == 400
    @test perft(pos01, 3) == 8902
    @test perft(pos01, 4) == 197281
    # @test perft(pos01, 5) == 4865609
    # @test perft(pos01, 6) == 119060324

    pos02 = parse_fen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    @test perft(pos02, 1) == 48
    @test perft(pos02, 2) == 2039
    @test perft(pos02, 3) == 97862
    @test perft(pos02, 4) == 4085603
    # @test perft(pos02, 5) == 193690690

    pos03 = parse_fen("4k3/8/8/8/8/8/8/4K2R w K - 0 1")
    @test perft(pos03, 1) == 15
    @test perft(pos03, 2) == 66
    @test perft(pos03, 3) == 1197
    @test perft(pos03, 4) == 7059
    # @test perft(pos03, 5) == 133987
    # @test perft(pos03, 6) == 764643

    pos04 = parse_fen("4k3/8/8/8/8/8/8/R3K3 w Q - 0 1")
    @test perft(pos04, 1) == 16
    @test perft(pos04, 2) == 71
    @test perft(pos04, 3) == 1287
    @test perft(pos04, 4) == 7626
    # @test perft(pos04, 5) == 145232
    # @test perft(pos04, 6) == 846648

    pos05 = parse_fen("4k2r/8/8/8/8/8/8/4K3 w k - 0 1")
    @test perft(pos05, 1) == 5
    @test perft(pos05, 2) == 75
    @test perft(pos05, 3) == 459
    @test perft(pos05, 4) == 8290
    # @test perft(pos05, 5) == 47635
    # @test perft(pos05, 6) == 899442

    pos06 = parse_fen("r3k3/8/8/8/8/8/8/4K3 w q - 0 1")
    @test perft(pos06, 1) == 5
    @test perft(pos06, 2) == 80
    @test perft(pos06, 3) == 493
    @test perft(pos06, 4) == 8897
    # @test perft(pos06, 5) == 52710
    # @test perft(pos06, 6) == 1001523

    pos07 = parse_fen("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1")
    @test perft(pos07, 1) == 26
    @test perft(pos07, 2) == 112
    @test perft(pos07, 3) == 3189
    @test perft(pos07, 4) == 17945
    # @test perft(pos07, 5) == 532933
    # @test perft(pos07, 6) == 2788982

    pos08 = parse_fen("r3k2r/8/8/8/8/8/8/4K3 w kq - 0 1")
    @test perft(pos08, 1) == 5
    @test perft(pos08, 2) == 130
    @test perft(pos08, 3) == 782
    @test perft(pos08, 4) == 22180
    # @test perft(pos08, 5) == 118882
    # @test perft(pos08, 6) == 3517770

    pos09 = parse_fen("8/8/8/8/8/8/6k1/4K2R w K - 0 1")
    @test perft(pos09, 1) == 12
    @test perft(pos09, 2) == 38
    @test perft(pos09, 3) == 564
    @test perft(pos09, 4) == 2219
    # @test perft(pos09, 5) == 37735
    # @test perft(pos09, 6) == 185867

    pos10 = parse_fen("8/8/8/8/8/8/1k6/R3K3 w Q - 0 1")
    @test perft(pos10, 1) == 15
    @test perft(pos10, 2) == 65
    @test perft(pos10, 3) == 1018
    @test perft(pos10, 4) == 4573
    # @test perft(pos10, 5) == 80619
    # @test perft(pos10, 6) == 413018

    pos11 = parse_fen("4k2r/6K1/8/8/8/8/8/8 w k - 0 1") 
    @test perft(pos11, 1) == 3
    @test perft(pos11, 2) == 32
    @test perft(pos11, 3) == 134
    @test perft(pos11, 4) == 2073
    # @test perft(pos11, 5) == 10485
    # @test perft(pos11, 6) == 179869

    pos12 = parse_fen("r3k3/1K6/8/8/8/8/8/8 w q - 0 1")
    @test perft(pos12, 1) == 4
    @test perft(pos12, 2) == 49
    @test perft(pos12, 3) == 243
    @test perft(pos12, 4) == 3991
    # @test perft(pos12, 5) == 20780
    # @test perft(pos12, 6) == 367724

    pos13 = parse_fen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
    @test perft(pos13, 1) == 26
    @test perft(pos13, 2) == 568
    @test perft(pos13, 3) == 13744
    @test perft(pos13, 4) == 314346
    # @test perft(pos13, 5) == 7594526
    # @test perft(pos13, 6) == 179862938

    pos14 = parse_fen("r3k2r/8/8/8/8/8/8/1R2K2R w Kkq - 0 1")
    @test perft(pos14, 1) == 25
    @test perft(pos14, 2) == 567
    @test perft(pos14, 3) == 14095
    @test perft(pos14, 4) == 328965
    # @test perft(pos14, 5) == 8153719
    # @test perft(pos14, 6) == 195629489

    pos15 = parse_fen("r3k2r/8/8/8/8/8/8/2R1K2R w Kkq - 0 1")
    @test perft(pos15, 1) == 25
    @test perft(pos15, 2) == 548
    @test perft(pos15, 3) == 13502
    @test perft(pos15, 4) == 312835
    # @test perft(pos15, 5) == 7736373
    # @test perft(pos15, 6) == 184411439
end