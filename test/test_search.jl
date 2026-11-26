using Test
using Agile: MATE, MAX_PLY, Move, parse_fen, SearchContext, search_iterative, move_to_uci, quiescence!

function move_uci(move)
    if isnothing(move)
        return nothing
    end
    
    return move_to_uci(move)
end

function fresh_context(;node_limit::Int=0, is_silent::Bool=true)
    context = SearchContext(0, UInt64(0), false, node_limit, 0)
    context.silent = is_silent

    return context
end

function run_search(fen::String; depth::Int=3, node_limit::Int=0)
    position = parse_fen(fen)
    context = fresh_context(;node_limit=node_limit)
    history = UInt64[position.hash]

    move, score = search_iterative(position, depth, 0, history, context)

    return position, move, score, context
end

@testset "Mates" begin
    m1 = run_search("7k/6pp/8/8/8/8/8/5RK1 w - - 0 1")
    m2 = run_search("r4r1k/pb2Nppp/1b6/8/P7/R2Q4/5PPP/6K1 w - - 0 1")
    m3 = run_search("r5k1/5ppp/2n5/8/2Q5/8/6PP/5RK1 w - - 0 1")

    @test move_uci(m1[2]) == "f1f8"
    @test m1[3] == MATE - 1

    @test move_uci(m2[2]) == "d3h7"
    @test m2[3] == MATE - 3

    @test move_uci(m3[2]) == "c4f7"
    @test m3[3] == MATE - 5
end

@testset "Game Over" begin
    m0 = run_search("8/8/8/8/8/4k3/4q3/4K3 w - - 0 1")
    s = run_search("4k3/8/8/8/8/1q6/8/K7 w - - 0 1")
    
    @test isnothing(m0[2])
    @test m0[3] == - MATE

    @test isnothing(s[2])
    @test s[3] == 0
end

@testset "Fifty Move" begin
    # Mate in one, checkmate occurs on 100th hm
    p1 = run_search("6k1/5ppp/8/8/8/8/5PPP/2R3K1 w - - 99 100")
    @test_broken p1[3] == MATE - 1
end

@testset "Quiescence" begin
    p1 = parse_fen("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1")
    context = fresh_context()
    buffers = [Move[] for _ in 0:(MAX_PLY + 2)]

    score = quiescence!(p1, 0, buffers, - MATE, MATE, context)

    @test_broken score == 0
end
