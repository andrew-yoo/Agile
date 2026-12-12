using Agile

function workload()
    pos = Agile.parse_fen(Agile.STARTPOS)

    # Example opening line
    for mv in ("e2e4", "e7e5", "g1f3", "b8c6", "f1b5")
        m = Agile.parse_uci_move(pos, mv)
        m === nothing && continue
        pos = Agile.make_move(pos, m)
    end

    # Core search, movegen, eval, ...
    Agile.evaluate(pos)
    Agile.search(pos, 3)
    Agile.move_to_uci(Agile.generate_moves(pos)[1])

    # Move formatting edge cases (castling, promotion).
    Agile.move_to_uci(Agile.Move(0x04, 0x07, Agile.flag.CASTLE, 0))
    Agile.move_to_uci(Agile.Move(0x34, 0x3C, Agile.flag.PROMO_Q, 0))

    # UCI stuff
    Agile.parse_position(["position", "startpos", "moves", "e2e4"])
    Agile.parse_depth(["go", "depth", "3"])
    Agile.score_string(0)
    Agile.score_string(Agile.MATE - 1)
    Agile.parse_go_limits(pos, ["go", "depth", "3"])
    Agile.tt_hashfull()

    # DFRC
    Agile.DFRC[] = true
    Agile.move_to_uci(Agile.Move(0x04, 0x07, Agile.flag.CASTLE, 0))
    Agile.DFRC[] = false

    task = Agile.handle_go(pos, UInt64[pos.hash], ["go", "depth", "1"])

    if !isnothing(task)
        wait(task)
    end

    return nothing
end

workload()
