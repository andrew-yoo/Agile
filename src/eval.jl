function evaluate(position::Position, nnue::Bool=false)
    if nnue
        return evaluate_nnue(position)
    else
        return evaluate_hce(position)
    end
end
