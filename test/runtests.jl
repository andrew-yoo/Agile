using Test

@testset "Perft" begin
    include(joinpath(@__DIR__, "test_perft.jl"))
end

@testset "Search" begin
    include(joinpath(@__DIR__, "test_search.jl"))
end

@testset "TT" begin
    include(joinpath(@__DIR__, "test_tt.jl"))
end
