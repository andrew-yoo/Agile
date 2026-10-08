using PackageCompiler

const ROOT = dirname(@__DIR__)

create_app(
    ROOT,
    joinpath(@__DIR__, "build");
    executables = ["agile" => "julia_main"],
    precompile_execution_file = joinpath(@__DIR__, "precompile.jl"),
    filter_stdlibs = true,
    cpu_target = "native",
    force = true,
)
