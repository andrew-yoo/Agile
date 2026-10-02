struct Move
    from::UInt8
    to::UInt8
    promotion::UInt8
    score::UInt32
end

struct Position
    bitboards::SVector{12, UInt64}
    side::UInt8
    castling::UInt8
    ep::UInt8
    halfmove::UInt16
    fullmove::UInt16
    mailbox::SVector{64, UInt8}
    hash::UInt64
    white_acc::Vector{Int32}
    black_acc::Vector{Int32}
end