using Test
using Agile: parse_fen, Position, generate_moves, make_move, in_check, compute_hash, is_repetition, parse_uci_move, perft

function perft_test(fen::String, values::Vector{Int})
    position = parse_fen(fen)

    # TODO: add more granularity for depth because the perft is really slow

    # for depth in 1:length(values)
    for depth in 1:(length(values) - 1)
        @test perft(position, depth) == values[depth] 
    end
end

# Taken from Ethereal 
# https://raw.githubusercontent.com/AndyGrant/Ethereal/refs/heads/master/src/perft/standard.epd

@testset "Standard" begin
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

# Also from Ethereal
@testset "FRC" begin
    perft_test("bqnb1rkr/pp3ppp/3ppn2/2p5/5P2/P2P4/NPP1P1PP/BQ1BNRKR w HFhf - 2 9 ", [21, 528, 12189, 326672, 8146062, 227689589])
    perft_test("2nnrbkr/p1qppppp/8/1ppb4/6PP/3PP3/PPP2P2/BQNNRBKR w HEhe - 1 9", [21, 807, 18002, 667366, 16253601, 590751109])
    perft_test("b1q1rrkb/pppppppp/3nn3/8/P7/1PPP4/4PPPP/BQNNRKRB w GE - 1 9", [20, 479, 10471, 273318, 6417013, 177654692])
    perft_test("qbbnnrkr/2pp2pp/p7/1p2pp2/8/P3PP2/1PPP1KPP/QBBNNR1R w hf - 0 9", [22, 593, 13440, 382958, 9183776, 274103539])
    perft_test("1nbbnrkr/p1p1ppp1/3p4/1p3P1p/3Pq2P/8/PPP1P1P1/QNBBNRKR w HFhf - 0 9", [28, 1120, 31058, 1171749, 34030312, 1250970898])
    perft_test("qnbnr1kr/ppp1b1pp/4p3/3p1p2/8/2NPP3/PPP1BPPP/QNB1R1KR w HEhe - 1 9", [29, 899, 26578, 824055, 24851983, 775718317])
end


# From Pawnocchio https://discord.com/channels/435943710472011776/1395712575433605201
@testset "DFRC" begin
    # Some X-FENs
    perft_test("nrnqbbkr/pppppppp/8/8/8/8/PPPPPPPP/RNBBNQKR w KQkq - 0 1", [20, 380, 8533, 183663, 4559043, 109424016])
    perft_test("rqknnbbr/pppppppp/8/8/8/8/PPPPPPPP/BQNNRKRB w KQkq - 0 1", [21, 420, 9752, 218052, 5522932, 135071234])
    perft_test("bnrnkqrb/pppppppp/8/8/8/8/PPPPPPPP/BBNRQKNR w KQkq - 0 1", [20, 400, 8994, 200208, 4939918, 121644229])
    perft_test("rnkqbnrb/pppppppp/8/8/8/8/PPPPPPPP/QNRNBKRB w KQkq - 0 1", [21, 420, 9700, 215914, 5429300, 132565692])
    perft_test("qbbnnrkr/pppppppp/8/8/8/8/PPPPPPPP/NNRQKBBR w KQkq - 0 1", [19, 380, 8118, 181425, 4352950, 106593847])
    perft_test("rkrbbnnq/pppppppp/8/8/8/8/PPPPPPPP/RNBKQRNB w KQkq - 0 1", [20, 400, 8862, 195942, 4794623, 115209056])
    perft_test("qnrbbnkr/pppppppp/8/8/8/8/PPPPPPPP/BQRKNNRB w KQkq - 0 1", [21, 420, 9752, 217517, 5527917, 134407104])
    perft_test("qbnrbkrn/pppppppp/8/8/8/8/PPPPPPPP/RBQKBNRN w KQkq - 0 1", [19, 380, 8156, 180803, 4353316, 105147172])
    perft_test("nrnbbkrq/pppppppp/8/8/8/8/PPPPPPPP/NNBRQKRB w KQkq - 0 1", [20, 400, 8802, 194686, 4759190, 115282015])
    perft_test("brqnknrb/pppppppp/8/8/8/8/PPPPPPPP/RBNKBNRQ w KQkq - 0 1", [20, 400, 8974, 202015, 4983328, 124120365])

    # The rest are Shredder-FENs
    perft_test("rbkrnnbq/pppppppp/8/8/8/8/PPPPPPPP/NBRKBQRN w CGad - 0 1", [19, 380, 8116, 180638, 4300704, 104569936])
    perft_test("rbnkrnbq/pppppppp/8/8/8/8/PPPPPPPP/NRNKBQRB w BGae - 0 1", [19, 380, 8202, 182873, 4423916, 107725466])
    perft_test("brnbknqr/pppppppp/8/8/8/8/PPPPPPPP/BQNBRNKR w EHbh - 0 1", [20, 400, 9052, 203025, 5089467, 125154098])
    perft_test("rqnbbknr/pppppppp/8/8/8/8/PPPPPPPP/NQRNKBBR w CHah - 0 1", [19, 380, 8290, 186735, 4540872, 112638192])
    perft_test("qrknbnrb/pppppppp/8/8/8/8/PPPPPPPP/BBRKNRNQ w CFbg - 0 1", [21, 420, 9732, 216304, 5447236, 133281081])
    perft_test("nrkrbbqn/pppppppp/8/8/8/8/PPPPPPPP/RNKBBRNQ w AFbd - 0 1", [20, 360, 8050, 164459, 4020438, 92148446])
    perft_test("bqrnknrb/pppppppp/8/8/8/8/PPPPPPPP/RKQNRBBN w AEcg - 0 1", [19, 380, 8232, 185827, 4471427, 111489077])
    perft_test("bbrqknnr/pppppppp/8/8/8/8/PPPPPPPP/RKNQBBNR w AHch - 0 1", [20, 400, 9004, 199732, 4972675, 122379211])
    perft_test("brnnqbkr/pppppppp/8/8/8/8/PPPPPPPP/NRKBQNBR w BHbh - 0 1", [19, 380, 8198, 184005, 4435529, 109627045])
    perft_test("nbbqrknr/pppppppp/8/8/8/8/PPPPPPPP/BBRNQKNR w CHeh - 0 1", [20, 380, 8603, 184178, 4597529, 109910497])
    
    perft_test("qrkbbnnr/pppppppp/8/8/8/8/PPPPPPPP/RKRQNNBB w CAhb - 0 1", [20, 400, 8958, 197450, 4841090, 116938886])
    perft_test("brnnkrqb/pppppppp/8/8/8/8/PPPPPPPP/RKRNBBNQ w CAfb - 0 1", [20, 400, 8932, 198958, 4836708, 118810122])
    perft_test("rkrbbnqn/pppppppp/8/8/8/8/PPPPPPPP/RKRNNBBQ w CAca - 0 1", [20, 380, 8523, 180547, 4418693, 103131436])
    perft_test("bbnqrknr/pppppppp/8/8/8/8/PPPPPPPP/RKRQBBNN w CAhe - 0 1", [19, 380, 8084, 181092, 4298632, 106065795])
    perft_test("rqbnkrnb/pppppppp/8/8/8/8/PPPPPPPP/RKRBBNNQ w CAfa - 0 1", [20, 400, 8878, 198231, 4801472, 117416119])
end
