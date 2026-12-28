# Agile

![Lichess Bullet](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Flichess.org%2Fapi%2Fuser%2FAgileBot&query=%24.perfs.bullet.rating&logo=lichess&label=Bullet)
![Lichess Blitz](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Flichess.org%2Fapi%2Fuser%2FAgileBot&query=%24.perfs.blitz.rating&logo=lichess&label=Blitz)

Agile is a UCI chess engine written in Julia.
Like most engines, Agile is best paired with a UCI-compliant interface such as [En Croissant](https://encroissant.org/).

## NNUE

Agile uses an NNUE (efficiently updateable neural network) trained from zero-knowledge through self-play games.

- [Nets](https://github.com/andrew-yoo/agilenets)
- [Data](https://www.kaggle.com/datasets/andrewyoo1/agile-data)

## Building

As with all Julia projects, Agile can be run using the Julia JIT compiler. 
A convenient entry is `sh bin/agile.sh`. 
However, it is recommended to compile AOT to decrease startup latency. This can be done with `julia aot/build.jl`.

Because of its use of PEXT operations, Agile requires the BMI2 instruction set.
This means that Agile will either not run or have terrible performance on some hardware.
This includes Apple M-series and other ARM chips, as well as AMD chips prior to Zen 3.
