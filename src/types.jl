const BB = UInt64

# Colors
# Can find the opposing color with `3 - color`
const WHITE::Int8 = 1
const BLACK::Int8 = 2

# Bitboards (6+2)
const PAWN::Int8 = 1
const KNIGHT::Int8 = 2
const BISHOP::Int8 = 3
const ROOK::Int8 = 4
const QUEEN::Int8 = 5
const KING::Int8 = 6
const WHITE_OCCUPANCY = 7
const BLACK_OCCUPANCY = 8

# Move flags
module flag
    const QUIET = 0x00
    const PROMO_N = 0x02
    const PROMO_B = 0x03
    const PROMO_R = 0x04
    const PROMO_Q = 0x05
    const EP = 0x06
    const CASTLE = 0x07
end

const EMPTY = 0x00
const CASTLE_WK = 0x01
const CASTLE_WQ = 0x02
const CASTLE_BK = 0x04
const CASTLE_BQ = 0x08
const NO_SQUARE = 0xFF

const CASTLE_RIGHTS = (CASTLE_WK, CASTLE_WQ, CASTLE_BK, CASTLE_BQ)

const MATE = 32000
const MAX_PLY = 64
# TODO: increase to 128

struct Move
    from::UInt8
    to::UInt8
    flag::UInt8
    score::Int32
end

const NO_MOVE = Move(NO_SQUARE, NO_SQUARE, flag.QUIET, Int32(0))

struct Position
    bitboards::SVector{8, BB}
    side::UInt8
    castling::UInt8
    castle_rook_squares::Tuple{UInt8, UInt8, UInt8, UInt8}
    ep::UInt8
    halfmove::UInt16
    fullmove::UInt16
    mailbox::SVector{64, UInt8}
    hash::UInt64
end
