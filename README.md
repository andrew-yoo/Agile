# Agile

[![lichess-bullet](https://lichess-shield.vercel.app/api?username=AgileBot&format=bullet)](https://lichess.org/@/AgileBot/perf/bullet)
[![lichess-blitz](https://lichess-shield.vercel.app/api?username=AgileBot&format=blitz)](https://lichess.org/@/AgileBot/perf/blitz)

A chess engine written in Julia.

## Building

As with all Julia projects, Agile can be run using the Julia JIT compiler. A convenient entry is `sh bin/agile.sh`. However, it is recommended to compile AOT to decrease startup latency. This can be done with `julia aot/build.jl`.
