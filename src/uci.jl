const ENGINE_STRING = "Agile"
const VERSION_STRING = "0.1.0"
const AUTHOR_STRING = "Andrew Yoo"

function uci_loop()
    while !eof(stdin)
        line = strip(readline(stdin))
        isempty(line) && continue

        if line == "uci"
            println("id name $ENGINE_STRING $VERSION_STRING")
            println("id author $AUTHOR_STRING")
            println("uciok")
            flush(stdout)

        elseif line == "isready"
            println("readyok")
            flush(stdout)

        elseif startswith(line, "setoption")

        elseif line == "ucinewgame"
        end
    end
end