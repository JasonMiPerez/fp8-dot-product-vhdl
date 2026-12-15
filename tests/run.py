"""Build real RTL and check exact representable arithmetic, timing and exceptions."""
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GHDL = os.environ.get('GHDL', 'ghdl')

def fp8(value):
    if value == 0:
        return 0
    for code in range(256):
        exponent, fraction = (code >> 3) & 15, code & 7
        if 1 <= exponent <= 14:
            decoded = (-1 if code & 128 else 1) * (1 + fraction / 8) * 2**(exponent - 7)
            if decoded == value:
                return code
    raise ValueError(value)

def pack(values):
    return sum(fp8(value) << (8 * index) for index, value in enumerate(values))

def half(value):
    return int.from_bytes(struct.pack('>e', value), 'big')

def vectors():
    samples = [([1, 2, 3, 4], [1, 2, 3, 4]), ([2]*4, [2]*4),
               ([-1, 2, -3, 4], [1]*4), ([1]*4, [-1]*4),
               ([1, -1, 2, -2], [1]*4), ([0]*4, [4]*4)]
    rng = random.Random(42)
    choices = [i / 4 for i in range(-16, 17)]
    samples += [(rng.choices(choices, k=4), rng.choices(choices, k=4)) for _ in range(1000)]
    for x, y in samples:
        # All products and pair sums in this bounded grid fit exactly in binary16.
        expected = sum(a*b for a, b in zip(x, y))
        yield pack(x), pack(y), half(expected)
    # Explicit format-specific vectors: zeros, FTZ subnormals, infinities/NaNs,
    # overflow, and underflow after cancellation. This E4M3 reserves E=15.
    yield 0x77777777, 0x77777777, 0x7C00
    yield 0xF7F7F7F7, 0x77777777, 0xFC00
    yield 0x00000078, 0x00000038, 0x7C00
    yield 0x000000F8, 0x00000038, 0xFC00
    yield 0x00000079, 0x00000038, 0x7FFF
    yield 0x00000078, 0x00000000, 0x7FFF
    yield 0x0000F878, 0x00003838, 0x7FFF
    yield 0x00000001, 0x00000038, 0x0000
    yield 0x00008809, 0x00000808, 0x0000  # 2^-15 result flushes to zero
    yield 0x00000008, 0x00000008, 0x0C00  # 2^-12 normal result
    # Cancellation at the boundary: (1.25 - 1) * 2^-12 is the
    # minimum normal binary16 result. Neither sign should flush here.
    yield 0x0000880A, 0x00000808, 0x0400  # +2^-14
    yield 0x0000088A, 0x00000808, 0x8400  # -2^-14
    # 1 + 3*2^-12 lies above the halfway point to the next binary16
    # value. This design truncates to 1 rather than rounding up.
    yield 0x00001438, 0x00000838, 0x3C00
    yield 0x000094B8, 0x00000838, 0xBC00

def main():
    order = ['input_register', 'output_register_16', 'significand_adder',
             'mantissa_multiplier', 'flag_detector_16', 'fp8_multiplier',
             'fp16_adder', 'dot_product']
    with tempfile.TemporaryDirectory(prefix='fp8-ghdl-') as folder:
        temp = Path(folder)
        rows = list(vectors())
        (temp / 'vectors.txt').write_text(''.join(f'{x:08X} {y:08X} {r:04X}\n' for x,y,r in rows))
        def run(*args):
            subprocess.run([GHDL, *args], cwd=temp, check=True)
        run('-a', '--std=08', *[str(ROOT / 'rtl' / (name + '.vhd')) for name in order],
            str(ROOT / 'tests/dot_product_tb.vhd'), str(ROOT / 'tests/stream_tb.vhd'))
        for test in ['dot_product_tb', 'stream_tb']:
            run('-e', '--std=08', test)
            # Suppress only numeric_std warnings caused by uninitialized delta cycles at time zero.
            run('-r', '--std=08', test, '--assert-level=error', '--ieee-asserts=disable-at-0', '--stop-time=1ms')
        print(f'PASS: original four examples plus {len(rows)} streaming vectors, reset, and exception flags.')

if __name__ == '__main__':
    main()
