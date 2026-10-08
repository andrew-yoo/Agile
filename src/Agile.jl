module Agile

using StaticArrays

include("types.jl")
include("bitboards.jl")
include("attacks.jl")
include("fen.jl")
include("board.jl")
include("moves.jl")
include("eval.jl")
include("search.jl")
include("moveio.jl")
include("uci.jl")

end