using PackageCompiler

const ROOT = dirname(@__DIR__)
const BUILD_DIR = joinpath(ROOT, "build")

create_app(
    ROOT,
    BUILD_DIR;
    executables = ["agile" => "julia_main"],
    precompile_execution_file = joinpath(@__DIR__, "precompile.jl"),
    filter_stdlibs = true,
    cpu_target = "native",
    force = true,
)

# After app is created

include(joinpath(@__DIR__, "download.jl"))
download_net(BUILD_DIR)
