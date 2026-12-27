using Test

@testset verbose=true "Perft" begin
    include(joinpath(@__DIR__, "test_perft.jl"))
end

@testset verbose=true "Search" begin
    include(joinpath(@__DIR__, "test_search.jl"))
end

@testset verbose=true "TT" begin
    include(joinpath(@__DIR__, "test_tt.jl"))
end
