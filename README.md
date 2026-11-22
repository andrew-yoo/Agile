# Agile

[![lichess-bullet](https://lichess-shield.vercel.app/api?username=AgileBot&format=bullet)](https://lichess.org/@/AgileBot/perf/bullet)
[![lichess-blitz](https://lichess-shield.vercel.app/api?username=AgileBot&format=blitz)](https://lichess.org/@/AgileBot/perf/blitz)

Agile is a UCI chess engine written in Julia.
Like most engines, Agile is best paired with a UCI-compliant interface such as [En Croissant](https://encroissant.org/).

## NNUE

Agile uses an NNUE (efficiently updateable neural network) trained from zero-knowledge through self-play games.

- [Nets](https://github.com/andrew-yoo/agilenets)
- [Data](https://www.kaggle.com/datasets/andrewyoo1/agile-data)

## Building

As with all Julia projects, Agile can be run using the Julia JIT compiler. A convenient entry is `sh bin/agile.sh`. However, it is recommended to compile AOT to decrease startup latency. This can be done with `julia aot/build.jl`.
