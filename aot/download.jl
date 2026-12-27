# Inspired by Icarus https://github.com/Sp00ph/icarus/blob/main/download-net.py

using Downloads, SHA

const ROOT = dirname(@__DIR__)
const EXTENSION = ".agile"

@inline function sha256_hex(x)
    return bytes2hex(sha256(x))
end

function download_net(dir::String)
    name, hash = eachline("net.txt")
    path = joinpath(dir, "$name$EXTENSION")

    try
        if sha256_hex(read(path)) == hash
            println("Net already downloaded")
        end
        return
    catch
    end

    println("Downloading $name")

    url = "https://github.com/andrew-yoo/AgileNets/releases/download/$name/$name$EXTENSION"
    net = read(Downloads.download(url))

    if sha256_hex(net) ≠ hash
        println("Hash invalid")
        exit(1)
    end

    open(path, "w") do file
        write(file, net)
    end
end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    working_dir = pwd()
    download_net(working_dir)
end
