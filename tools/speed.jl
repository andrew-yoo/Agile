#=
Script to measure the change in bench speed between two versions.

Inspired by StockDory: https://github.com/TheBlackPlague/StockDory/blob/master/benchmark/benchmark.py
=#

using Random
using Statistics

const α = 0.05
const SUMMARY = r"^([0-9]+)\s+nodes\s+([0-9]+)\s+nps$"

struct BenchResult
    nodes::Int
    nps::Int
end

function parse_result(output::String)
    matches = filter(!isnothing, [match(SUMMARY, strip(line)) for line in eachline(IOBuffer(output))])

    if length(matches) ≠ 1
        error("expected one match for '<nodes> nodes <nps> nps' summary")
    end

    nodes = parse(Int, matches[1].captures[1])
    nps = parse(Int, matches[1].captures[2])

    return BenchResult(nodes, nps)
end

function stop!(process)
    process_running(process) && kill(process)

    wait(process)
end

function run_bench(executable::String; timeout::Int=300)
    mktemp() do _, output_io
        command = pipeline(
            ignorestatus(Cmd([executable])),
            stdin = IOBuffer("bench\nquit\n"),
            stdout = output_io,
            stderr = output_io
        )
    
        process = run(command; wait = false)

        status = try
            timedwait(() -> !process_running(process), timeout; pollint = 0.05)
        catch
            stop!(process)
            rethrow()
        end

        if status == :timed_out
            stop!(process)
            error("$executable: bench timed out after $timeout s")
        end

        wait(process)
        flush(output_io)
        seekstart(output_io)
        output = read(output_io, String)

        if process.exitcode ≠ 0
            error("$executable: bench exited with code $(process.exitcode)\n$(last(output, 2000))")
        end

        try
            return parse_result(output)
        catch err
            if err isa ArgumentError
                error("$executable: $(err.msg)")
            end
            rethrow()
        end
    end
end

function paired_sign_flip_test(a::Vector, b::Vector, num_perms::Int, rng::AbstractRNG)::Tuple{Float64, Float64}
    ((length(a) ≠ length(b)) || length(a) ≤ 0) && error("Vectors must be the same, nonempty size")
    num_perms ≤ 0 && error("`num_perms` must be positive")

    n = length(a)
    log_ratios = [log(b[i]) - log(a[i]) for i in 1:n]

    observed_mean = sum(log_ratios) / n

    extreme = 0

    for _ in 1:num_perms
        permuted_sum = 0

        for lr in log_ratios
            permuted_sum += rand(rng, Bool) ? lr : - lr
        end
        
        if abs(permuted_sum / n) ≥ abs(observed_mean)
            extreme += 1
        end
    end

    p = (extreme + 1) / (num_perms + 1)

    return observed_mean, p
end

function random_pair(old::String, new::String, rng::AbstractRNG)::Tuple{Float64, Float64}
    if rand(rng, Bool)
        old_time = run_bench(old).nps
        new_time = run_bench(new).nps

        return old_time, new_time
    else
        new_time = run_bench(new).nps
        old_time = run_bench(old).nps

        return old_time, new_time
    end
end

function main(args::Vector{String})::Int
    t0 = time_ns()
    old, new, n = args[1], args[2], parse(Int, args[3])

    rng = Xoshiro(123456789)

    # Warmup
    random_pair(old, new, rng)

    old_times = Vector{Float64}(undef, n)
    new_times = Vector{Float64}(undef, n)

    # Tests
    for i in 1:n
        old_times[i], new_times[i] = random_pair(old, new, rng)
    end

    # Stats
    log_ratio, p = paired_sign_flip_test(old_times, new_times, 2^20, rng)

    old_mean = mean(old_times)
    new_mean = mean(new_times)

    if log_ratio > 0
        result = "faster"
    elseif log_ratio < 0
        result = "slower"
    else
        result = "unchanged"
    end

    speed_change = expm1(log_ratio)

    if p < α
        significance = "statistically significant"
    else
        significance = "not statistically significant"
    end

    println()
    println("SPEED BENCHMARK RESULTS")
    println()
    println("Elapsed time: $(round((time_ns() - t0) / 1e9; digits=2))")
    println()
    println("Old mean: $old_mean")
    println("New mean: $new_mean")
    println("Speed change: $(round(100 * speed_change; digits=2))%")
    println()
    println("p-value: $(round(p; digits=4))")
    println()
    println("Verdict: new ($new) is $result, and the difference is $significance")

    return 0
end


if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    exit(main(ARGS))
end
