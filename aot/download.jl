using Downloads, SHA

@inline function sha256_hex(x)
    return bytes2hex(sha256(x))
end

function main()
    name, hash = eachline("net.txt")

    try
        if sha256_hex(read(name)) == hash
            println("Net already downloaded")
        end
        # return
    catch
    end

    println("Downloading $name")

    url = "https://github.com/andrew-yoo/AgileNets/releases/download/$name/$name"

    net = read(Downloads.download(url))

    if sha256_hex(net) ≠ hash
        println("Hash invalid")
        exit(1)
    end

    open(name, "w") do file
        write(file, net)
    end
end

main()
