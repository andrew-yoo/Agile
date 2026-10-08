const ENGINE_STRING = "Agile"
const VERSION_STRING = "0.1.0"
const AUTHOR_STRING = "Andrew Yoo"

function uci_loop()
    while !eof(stdin)
        line = strip(readline(stdin))
        
        if isempty(line)
            continue
        end

        tokens = split(line)
        cmd = tokens[1]

        if cmd == "uci"
            println("id name $ENGINE_STRING $VERSION_STRING")
            println("id author $AUTHOR_STRING")
            println("uciok")
            flush(stdout)

        elseif cmd == "isready"
            println("readyok")
            flush(stdout)

        elseif cmd == "setoption"

        elseif cmd == "ucinewgame"
            position = parse_fen(STARTPOS)
        
        elseif cmd == "position"
            position = parse_position(tokens)

        elseif cmd == "go"
            handle_go(position, tokens)

        elseif cmd == "stop"

        elseif cmd == "quit"
            break
        end
    end
end