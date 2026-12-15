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

This is Jason Perez's structural arithmetic project, packaged with an executable
GHDL build and continuous-input verification. The arithmetic is deliberately
simplified; its limits are part of the interface.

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

## Source and release changes

Eight RTL files retain the original register, shift-and-add multiplier, and
structural tree decomposition; the ninth original file is the four-example testbench.
For this release, filenames were normalized, the testbench now terminates,
subnormal/underflow behavior was made explicitly flush-to-zero, and the multiplier's
exception flags were aligned with its registered output. The new scoreboard tests
latency at every cycle rather than waiting an extra cycle after each example.

The HDL originated in Jason Perez's CSC 342 project and reuses components from his
FP8-adder exercise. The textbook-style alignment/add/normalize structure is not
claimed as a novel floating-point algorithm. Packaging, targeted fixes, and the
additional tests were prepared with OpenAI Codex assistance. No hardware timing,
resource utilization, or power result is claimed from this simulator run.
