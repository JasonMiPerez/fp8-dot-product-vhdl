# FP8 Parallel Dot Product in VHDL

Four parallel FP8 multipliers feed an FP16 adder tree to compute
`x1*y1 + x2*y2 + x3*y3 + x4*y4`. The design accepts one packed pair of
four-element vectors per clock and registers the answer on the **fourth capture edge**.

```mermaid
flowchart LR
    I[Two packed 32-bit vectors] --> R[Operand registers]
    R --> M[Four pipelined E4M3 multipliers]
    M --> A[Two FP16 pair adders]
    A --> B[Final FP16 adder]
    B --> O[Output register and exception flags]
```

I built this structural arithmetic design for CSC 342 and added a GHDL build and
continuous-input tests. The arithmetic is deliberately simplified; its limits
are part of the interface.

## Run the simulation

Install [GHDL](https://github.com/ghdl/ghdl) and Python 3.10+, then run:

```sh
python3 tests/run.py
```

Set `GHDL=/path/to/ghdl` if it is not on your PATH. The runner builds in a temporary
directory and requires VHDL-2008. No FPGA board or proprietary simulator is needed.

Verified with GHDL 6.1.0 on Apple Silicon: the original four examples and **1,020
back-to-back vectors** passed. The streaming scoreboard checks the fourth-edge
result, throughput, reset, and positive-infinity/negative-infinity/NaN flags.
Its seeded arithmetic cases use a bounded quarter-step grid with independently
computed, exactly representable results. Explicit cases cover cancellation,
overflow, NaN, infinity times zero, the minimum-normal boundary, truncation,
and flush-to-zero behavior. This is selected
simulation coverage, not a proof over every floating-point input.

| Example | FP16 result |
| --- | --- |
| `[1,2,3,4] · [1,2,3,4]` | 30 (`0x4F80`) |
| `[2,2,2,2] · [2,2,2,2]` | 16 (`0x4C00`) |
| `[-1,2,-3,4] · [1,1,1,1]` | 2 (`0x4000`) |
| `[1,1,1,1] · [-1,-1,-1,-1]` | −4 (`0xC400`) |

## Interface and numerical contract

- `r1_in` and `r2_in`: four E4M3 operands, element 1 in bits 7:0.
- `dotpr_out`: binary16-style E5M10 encoding. The adder tree groups `(p1+p2)+(p3+p4)`.
- Active-high synchronous reset clears every register. There is no valid/ready
  handshake; callers track pipeline validity. If input is captured at edge `n`,
  its output appears at edge `n+3` after combinational settling.
- FP8 uses bias 7 and reserves exponent 15 for infinity/NaN. **This is not
  E4M3FN**, whose exceptional encodings differ.
- Exponent-zero inputs and underflowed results flush to zero. Signed zero is not
  preserved. Normal FP8 products fit the FP16 significand exactly; adders use six
  alignment guard bits and truncate instead of round-to-nearest-even.
- Overflow produces infinity; conflicting infinities and infinity times zero
  produce a canonical NaN. The design does not implement full IEEE-754 arithmetic,
  gradual underflow, fused accumulation, or configurable rounding.

## Implementation history

Eight RTL files retain the original register, shift-and-add multiplier, and
structural tree decomposition; the ninth original file is the four-example testbench.
I normalized filenames, made the testbench terminate, defined subnormal/underflow
behavior as flush-to-zero, and aligned the multiplier's exception flags with its
registered output. The streaming scoreboard tests latency at every cycle; the
original examples waited an extra cycle after each result.

I reused components from my FP8-adder exercise and followed the standard
alignment/add/normalize structure. I used OpenAI Codex to help with build setup,
targeted fixes, and additional tests. The simulator results do not measure hardware
timing, resource utilization, or power.
