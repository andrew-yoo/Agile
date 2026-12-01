module Agile

using StaticArrays

include("types.jl")
include("bitboards.jl")
include("rng.jl")
include("zobrist.jl")
include("attacks.jl")
include("fen.jl")
include("board.jl")
include("moves.jl")
include("see.jl")
include("hce.jl")
include("nnue.jl")
include("eval.jl")
include("tt.jl")
include("repetition.jl")
include("history.jl")
include("search.jl")
include("moveio.jl")
include("perft.jl")
include("bench.jl")
include("datagen.jl")
include("uci.jl")

function julia_main()::Int32
    uci_loop()
    return 0
end

end
