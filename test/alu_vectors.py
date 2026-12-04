"""Generate deterministic RV32E ALU instructions and independent expected results."""

import random
import sys
from pathlib import Path


MASK = 0xFFFFFFFF
EDGES = (0, 1, 31, 32, 0x7FFFFFFF, 0x80000000, 0x80000001, MASK)


def signed(value):
    return value - 2**32 if value & 0x80000000 else value


def load(rd, value):
    upper = ((value + 0x800) >> 12) & 0xFFFFF
    return [(upper << 12) | (rd << 7) | 0x37,
            ((value & 0xFFF) << 20) | (rd << 15) | (rd << 7) | 0x13]


def main(directory):
    random_source = random.Random(20261205)
    cases = [(a, b) for a in EDGES for b in EDGES]
    cases += [(random_source.getrandbits(32), random_source.getrandbits(32))
              for _ in range(64)]
    program = load(4, 0x10000000)
    expected = []
    for a, b in cases:
        program += load(1, a) + load(2, b)
        shift = b & 31
        for funct3, funct7, value in [
            (0, 0, a + b), (0, 32, a - b), (1, 0, a << shift),
            (2, 0, int(signed(a) < signed(b))), (3, 0, int(a < b)),
            (4, 0, a ^ b), (5, 0, a >> shift), (5, 32, signed(a) >> shift),
            (6, 0, a | b), (7, 0, a & b),
        ]:
            program.append((funct7 << 25) | (2 << 20) | (1 << 15) |
                           (funct3 << 12) | (3 << 7) | 0x33)
            program.append(0x00322023)  # sw x3, 0(x4)
            expected.append(value & MASK)
    program.append(0x00100073)  # ebreak
    directory.mkdir(parents=True, exist_ok=True)
    for name, words in (("alu-program.hex", program), ("alu-expected.hex", expected)):
        (directory / name).write_text("".join(f"{word:08x}\n" for word in words), encoding="ascii")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
