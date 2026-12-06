#!/usr/bin/env python3

import argparse
import random
from pathlib import Path


MASK = 0xFFFFFFFF
DATA_BASE = 0x2000
DATA_BYTES = 2048


def signed(value):
    value &= MASK
    return value - (1 << 32) if value & (1 << 31) else value


def encode_r(funct7, rs2, rs1, funct3, rd):
    return (
        (funct7 << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (funct3 << 12)
        | (rd << 7)
        | 0x33
    )


def encode_i(immediate, rs1, funct3, rd, opcode=0x13):
    return (
        ((immediate & 0xFFF) << 20)
        | (rs1 << 15)
        | (funct3 << 12)
        | (rd << 7)
        | opcode
    )


def encode_s(immediate, rs2, rs1, funct3):
    immediate &= 0xFFF
    return (
        (((immediate >> 5) & 0x7F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (funct3 << 12)
        | ((immediate & 0x1F) << 7)
        | 0x23
    )


def encode_lui(rd, immediate):
    return ((immediate & 0xFFFFF) << 12) | (rd << 7) | 0x37


def write_hex(path, words):
    path.write_text("".join(f"{word & MASK:08x}\n" for word in words), encoding="ascii")


def generate(seed, instruction_count, output_dir):
    rng = random.Random(seed)
    registers = [0] * 16
    program = []
    trace = []

    def emit(word):
        program.append(word)
        trace.append(tuple(registers))

    for register in range(1, 14):
        value = rng.randrange(-2048, 2048)
        registers[register] = value & MASK
        emit(encode_i(value, 0, 0, register))

    registers[14] = DATA_BASE
    registers[15] = 0
    emit(encode_lui(14, DATA_BASE >> 12))
    emit(encode_i(0, 0, 0, 15))

    initial_data = bytearray()
    for index in range(DATA_BYTES):
        initial_data.append(
            (index * 0x5D + seed * 0x31 + (index >> 2) * 0xA7) & 0xFF
        )
    data = bytearray(initial_data)

    alu_r_ops = {
        "add": (0x00, 0x0),
        "sub": (0x20, 0x0),
        "sll": (0x00, 0x1),
        "slt": (0x00, 0x2),
        "sltu": (0x00, 0x3),
        "xor": (0x00, 0x4),
        "srl": (0x00, 0x5),
        "sra": (0x20, 0x5),
        "or": (0x00, 0x6),
        "and": (0x00, 0x7),
    }
    alu_i_ops = {
        "addi": 0x0,
        "slti": 0x2,
        "sltiu": 0x3,
        "xori": 0x4,
        "ori": 0x6,
        "andi": 0x7,
    }
    load_ops = {
        "lb": (0x0, True),
        "lh": (0x1, True),
        "lw": (0x2, False),
        "lbu": (0x4, False),
        "lhu": (0x5, False),
    }
    store_ops = {"sb": 0x0, "sh": 0x1, "sw": 0x2}

    for _ in range(instruction_count):
        category = rng.choices(
            ("r", "i", "shift_i", "memory"), weights=(42, 25, 15, 18), k=1
        )[0]
        if category == "r":
            name = rng.choice(tuple(alu_r_ops))
            funct7, funct3 = alu_r_ops[name]
            rs1 = rng.randrange(1, 14)
            rs2 = rng.randrange(1, 14)
            rd = rng.randrange(1, 14)
            a = registers[rs1]
            b = registers[rs2]
            if name == "add":
                result = a + b
            elif name == "sub":
                result = a - b
            elif name == "sll":
                result = a << (b & 0x1F)
            elif name == "slt":
                result = int(signed(a) < signed(b))
            elif name == "sltu":
                result = int(a < b)
            elif name == "xor":
                result = a ^ b
            elif name == "srl":
                result = a >> (b & 0x1F)
            elif name == "sra":
                result = signed(a) >> (b & 0x1F)
            elif name == "or":
                result = a | b
            else:
                result = a & b
            registers[rd] = result & MASK
            emit(encode_r(funct7, rs2, rs1, funct3, rd))
        elif category == "i":
            name = rng.choice(tuple(alu_i_ops))
            funct3 = alu_i_ops[name]
            rs1 = rng.randrange(1, 14)
            rd = rng.randrange(1, 14)
            immediate = rng.randrange(-2048, 2048)
            a = registers[rs1]
            if name == "addi":
                result = a + immediate
            elif name == "slti":
                result = int(signed(a) < immediate)
            elif name == "sltiu":
                result = int(a < (immediate & MASK))
            elif name == "xori":
                result = a ^ (immediate & MASK)
            elif name == "ori":
                result = a | (immediate & MASK)
            else:
                result = a & (immediate & MASK)
            registers[rd] = result & MASK
            emit(encode_i(immediate, rs1, funct3, rd))
        elif category == "shift_i":
            name = rng.choice(("slli", "srli", "srai"))
            rs1 = rng.randrange(1, 14)
            rd = rng.randrange(1, 14)
            shift = rng.randrange(32)
            immediate = shift | (0x400 if name == "srai" else 0)
            if name == "slli":
                result = registers[rs1] << shift
                funct3 = 0x1
            elif name == "srli":
                result = registers[rs1] >> shift
                funct3 = 0x5
            else:
                result = signed(registers[rs1]) >> shift
                funct3 = 0x5
            registers[rd] = result & MASK
            emit(encode_i(immediate, rs1, funct3, rd))
        else:
            width = rng.choice(("sb", "sh", "sw"))
            size = {"sb": 1, "sh": 2, "sw": 4}[width]
            offset = rng.randrange(0, DATA_BYTES - size + 1)
            offset -= offset % size
            rs2 = rng.randrange(1, 14)
            value = registers[rs2]
            data[offset : offset + size] = value.to_bytes(4, "little")[:size]
            emit(encode_s(offset, rs2, 14, store_ops[width]))

            load = rng.choice(tuple(load_ops))
            funct3, sign_extend = load_ops[load]
            load_size = 1 if load in ("lb", "lbu") else 2 if load in ("lh", "lhu") else 4
            load_offset = offset - (offset % load_size)
            raw = int.from_bytes(
                data[load_offset : load_offset + load_size], "little"
            )
            if sign_extend and raw & (1 << (load_size * 8 - 1)):
                raw -= 1 << (load_size * 8)
            rd = rng.randrange(1, 14)
            registers[rd] = raw & MASK
            emit(encode_i(load_offset, 14, funct3, rd, opcode=0x03))

    for register in range(1, 14):
        offset = (register - 1) * 4
        value = registers[register].to_bytes(4, "little")
        data[offset : offset + 4] = value
        emit(encode_s(offset, register, 14, 0x2))

    program.append(0x00100073)

    expected_data = [
        int.from_bytes(data[offset : offset + 4], "little")
        for offset in range(0, DATA_BYTES, 4)
    ]
    initial_words = [
        int.from_bytes(initial_data[offset : offset + 4], "little")
        for offset in range(0, DATA_BYTES, 4)
    ]

    output_dir.mkdir(parents=True, exist_ok=True)
    write_hex(output_dir / "program.hex", program)
    write_hex(output_dir / "initial_data.hex", initial_words)
    write_hex(output_dir / "expected_data.hex", expected_data)
    write_hex(output_dir / "expected_regs.hex", registers)
    write_hex(output_dir / "expected_trace.hex", [value for snap in trace for value in snap])
    (output_dir / "trace_count.txt").write_text(f"{len(trace)}\n", encoding="ascii")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--count", type=int, default=4)
    parser.add_argument("--instructions", type=int, default=500)
    parser.add_argument("--seed-base", type=int, default=20261206)
    args = parser.parse_args()

    for index in range(args.count):
        seed = args.seed_base + index
        generate(seed, args.instructions, args.output / f"seed-{index}")


if __name__ == "__main__":
    main()
