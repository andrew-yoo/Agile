using Statistics, Mmap

struct Header
    ep::UInt8
    halfmove::UInt8
    fullmove::UInt16
    eval::Int16
    result::UInt8
end

struct Game
    header::Header
    plies::Int32
    start_ply::Int32
end

struct Description
    min::Float64
    q1::Float64
    q2::Float64
    q3::Float64
    max::Float64
    mean_::Float64
    sd::Float64
end

function read_header(data::Vector{UInt8}, offset::Int)::Header
    ep = data[offset+24]
    hm = data[offset+25]
    fm = ltoh(unsafe_load(Ptr{UInt16}(pointer(data, offset+26))))
    eval_ = reinterpret(Int16, ltoh(unsafe_load(Ptr{UInt16}(pointer(data, offset+28)))))
    res = data[offset + 30]

    return Header(ep, hm, fm, eval_, res)
end

function scan(path::String)
    lengths = Int32[]
    fm = Int32[]
    evals = Int16[]
    results = zeros(Int, 3)

    open(path) do io
        data = Mmap.mmap(io)
        num = length(data)

        i = 1

        while i + 32 - 1 <= num
            occ = ltoh(unsafe_load(Ptr{UInt64}(pointer(data, i))))

            if occ == 0
                len = ltoh(unsafe_load(Ptr{UInt16}(pointer(data, i + 10))))
                i += 16 + Int(len)
                continue
            end

            header = read_header(data, i)
            i += 32

            plies = 0

            while true
                record = ltoh(unsafe_load(Ptr{UInt32}(pointer(data, i))))
                i += 4
                if record == 0
                    break
                end

                plies += 1
            end

            start = Int32(2*(Int(header.fullmove)-1) + ((header.ep >> 7) & 1))
            game = Game(header, Int32(plies), start)

            push!(lengths, game.plies)
            push!(fm, game.start_ply + game.plies)
            push!(evals, game.header.eval)
            
            results[Int(game.header.result) + 1] += 1
        end
    end

    return lengths, fm, evals, results
end

function describe(arr)::Description
    min, q1, q2, q3, max = quantile(arr, [0, 0.25, 0.5, 0.75, 1])
    mean_ = mean(arr)
    sd = std(arr)

    return Description(min, q1, q2, q3, max, mean_, sd)
end

function show(label, d::Description)
    fields = [
        "min $(d.min)",
        "q1 $(d.q1)",
        "med $(d.q2)",
        "q3 $(d.q3)",
        "max $(d.max)",
        "mean $(round(d.mean_, digits=2))",
        "sd $(round(d.sd, digits=2))"
    ]

    print(" ", rpad(label, 5), " ")

    for(i, field) in enumerate(fields)
        if i > 1
            print(" ")
        end
        print(field)
    end

    println()
end

function stats(args::Vector{String})::Int
    for path in args
        lengths, fms, evals, results = scan(path)
        tot = sum(results)

        println(path)

        println("games: $(length(lengths)) positions: $(sum(lengths))")

        for (label, values) in (("plies", lengths), ("fm", fms), ("eval", evals))
            show(label, describe(values))
        end

        for (label, count) in (("white", results[3]), ("draw", results[2]), ("black", results[1]))
            pct = round(100 * count / tot, digits=2)

            print(" ", label, " ", count, " (", pct, "%)")
        end

        println()
    end

    return 0
end

function combine(args::Vector{String})::Int
    output = nothing
    inputs = String[]

    i = 1

    while i <= length(args)
        a = args[i]

        if a == "-o"
            if i + 1 > length(args)
                println(stderr, "missing output file location")
                return 1
            end

            output = args[i + 1]
            i += 2
        else
            push!(inputs, a)
            i += 1
        end
    end

    if isnothing(output)
        println(stderr, "missing output")
        return 1
    elseif isempty(inputs)
        println(stderr, "missing inputs")
        return 1
    end

    for file in inputs
        if !isfile(file)
            println(stderr, "file $file does not exist")
            return 2
        end
    end

    path = abspath(output)

    if isfile(path)
        println(stderr, "output already exists")
        return 1
    end

    mkpath(dirname(path))
    tmp = output * ".tmp"

    open(tmp, "w") do destination
        buffer = Vector{UInt8}(undef, 1 << 20)
        for i in inputs
            open(i) do source
                while !eof(source)
                    j = readbytes!(source, buffer)
                    write(destination, view(buffer, 1:j))
                end
            end
        end
    end
    mv(tmp, output)

    return 0
end

function main(args::Vector{String})::Int
    cmd = args[1]

    if cmd == "stats"
        return stats(args[2:end])
    elseif cmd == "combine"
        return combine(args[2:end])
    else
        println(stderr, "unrecognized command")
        return 1
    end
end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    exit(main(ARGS))
end
