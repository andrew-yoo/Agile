using Downloads, SHA

const EXTENSION = ".agile"

@inline function sha256_hex(x)
    return bytes2hex(sha256(x))
end

function main()
    name, hash = eachline("net.txt")
    path = "$name$EXTENSION"

    try
        if sha256_hex(read(path)) == hash
            println("Net already downloaded")
        end
        # return
    catch
    end

    println("Downloading $name")

    url = "https://github.com/andrew-yoo/AgileNets/releases/download/$name/$path"
    net = read(Downloads.download(url))

    if sha256_hex(net) ≠ hash
        println("Hash invalid")
        exit(1)
    end

    open(path, "w") do file
        write(file, net)
    end
end

main()
