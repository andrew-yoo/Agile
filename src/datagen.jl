# Adapted from Ursus: https://github.com/zchown/Ursus/blob/master/src/datagen.zig

@kwdef struct DatagenConfig
    games::Int = 1000
    nodes::Int = 5000
    random_plies::Int = 10
    jitter::Bool = true
    max_eval::Int = 500
    win_adj::Bool = true
    win_adj_eval::Int = 2000
    win_adj_count::Int = 4
    draw_adj::Bool = true
    draw_adj_eval::Int = 5
    draw_adj_count::Int = 8
    max_plies::Int = 512
    seed::UInt64 = UInt64(time())
    output::String = "datagen $(time()).vf"
end

@inline function true_false(string::String)::Bool
    if string == "true"
        return true
    elseif string == false
        return false
    end
    
    error("Must be \"true\" or \"false\"")
end

function parse_datagen_args(args)::DatagenConfig
    config = DatagenConfig()

    i = 1

    while i <= length(args)
        if startswith(args[i], "--")
            key = args[i][3:end]
        else
            key = args[i]
        end

        if i == length(args)
            error("Missing value for $key")
        end

        value = args[i + 1]

        if key == "games"
            config.games = parse(Int, value)
        elseif key == "nodes"
            config.nodes = parse(Int, value)
        elseif key == "random_plies"
            config.random_plies = parse(Int, value)
        elseif key == "jitter"
            config.jitter = true_false(value)
        elseif key == "max_eval"
            config.max_eval = parse(Int, value)
        elseif key == "win_adj"
            config.win_adj = true_false(value)
        elseif key == "win_adj_eval"
            config.win_adj_eval = parse(Int, value)
        elseif key == "win_adj_count"
            config.win_adj_count = parse(Int, value)
        elseif key == "draw_adj"
            config.draw_adj = true_false(value)
        elseif key == "draw_adj_eval"
            config.draw_adj_eval = parse(Int, value)
        elseif key == "draw_adj_count"
            config.draw_adj_count = parse(Int, value)
        elseif key == "max_plies"
            config.max_plies = parse(Int, value)
        elseif key == "seed"
            config.seed = parse(UInt64, value)
        elseif key == "output"
            config.output = parse(String, value)
        end
    end

    return config
end
