function evaluate(position::Position, nnue::Bool)
    if nnue
        return evaluate_nnue(position)
    else
        return evaluate_hce(position)
    end
end

function evaluate(position::Position)::Int
    net = NNUE_NETWORK[]
    
    if NNUE_ENABLED[] && !isnothing(net)
        return evaluate_nnue(position)
    end

    return evaluate_hce(position)
end

function evaluate(position::Position, accumulator::Accumulator)::Int
    net = NNUE_NETWORK[]
    
    if NNUE_ENABLED[] && !isnothing(net)
        return evaluate_nnue(position, accumulator, net)
    end

    return evaluate_hce(position)
end
