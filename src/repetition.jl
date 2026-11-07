function is_repetition(history::Vector{UInt64}, root_index::Int, halfmove::Int)::Bool
    n = length(history)

    current = @inbounds history[n]

    lower = max(1, n - halfmove) 

    repetitions = 0

    i = n - 2

    while i >= lower
        if @inbounds history[i] == current
            if i > root_index
                return true
            end

            repetitions += 1

            # Seen twice before, not including now
            if repetitions >= 2
                return true
            end
        end

        i -= 2
    end

    return false
end
