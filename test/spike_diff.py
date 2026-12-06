#!/usr/bin/env python3

import argparse
import re
import subprocess
from pathlib import Path


COMMIT_REGISTER = re.compile(r"\bx(\d+)\s+0x([0-9a-fA-F]+)")


def read_hex_words(path: Path) -> list[int]:
    return [
        int(line.strip(), 16)
        for line in path.read_text(encoding="ascii").splitlines()
        if line.strip()
    ]


def write_assembly(
    destination: Path,
    program: list[int],
    initial_data: list[int],
) -> None:
    lines = [
        ".section .text",
        ".globl _start",
        "_start:",
    ]
    lines.extend(f".word 0x{word:08x}" for word in program)
    lines.extend(
        [
            ".org 0x2000",
            *(
                f".byte 0x{byte:02x}"
                for word in initial_data
                for byte in word.to_bytes(4, "little")
            ),
        ]
    )
    destination.write_text("\n".join(lines) + "\n", encoding="ascii")


def final_registers(log: str) -> dict[int, int]:
    registers: dict[int, int] = {0: 0}
    for line in log.splitlines():
        for register, value in COMMIT_REGISTER.findall(line):
            index = int(register)
            if index < 16:
                registers[index] = int(value, 16)
    return registers


def run_seed(
    seed_dir: Path,
    spike: Path,
    compiler: str,
    march: str,
    abi: str,
) -> None:
    program = read_hex_words(seed_dir / "program.hex")
    initial_data = read_hex_words(seed_dir / "initial_data.hex")
    expected = read_hex_words(seed_dir / "expected_regs.hex")
    trace_count = int(
        (seed_dir / "trace_count.txt").read_text(encoding="ascii").strip()
    )

    assembly = seed_dir / "spike.S"
    elf = seed_dir / "spike.elf"
    write_assembly(assembly, program, initial_data)
    subprocess.run(
        [
            compiler,
            f"-march={march}",
            f"-mabi={abi}",
            "-nostdlib",
            "-Wl,--build-id=none",
            "-Wl,-Ttext=0",
            "-Wl,-e,_start",
            "-o",
            str(elf),
            str(assembly),
        ],
        check=True,
        capture_output=True,
        text=True,
    )

    completed = subprocess.run(
        [
            str(spike),
            "--isa=rv32e",
            "--priv=m",
            "--disable-dtb",
            "--no-dm",
            "-m0:0x4000",
            "--log-commits",
            f"--instructions={trace_count}",
            str(elf),
        ],
        check=False,
        capture_output=True,
        text=True,
    )
    if completed.returncode != 0:
        raise RuntimeError(
            f"Spike failed for {seed_dir.name}:\n"
            f"{completed.stdout}\n{completed.stderr}"
        )

    registers = final_registers(completed.stdout + completed.stderr)
    missing = [index for index in range(16) if index not in registers]
    if missing:
        raise RuntimeError(
            f"Spike commit log for {seed_dir.name} is missing registers {missing}"
        )
    for index, wanted in enumerate(expected):
        actual = registers[index]
        if actual != wanted:
            raise RuntimeError(
                f"{seed_dir.name}: Spike x{index}={actual:08x}, "
                f"RTL reference={wanted:08x}"
            )

    print(
        f"{seed_dir.name}: Spike/RTL register trace PASS "
        f"({trace_count} instructions)"
    )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--random-dir", type=Path, required=True)
    parser.add_argument("--spike", type=Path, required=True)
    parser.add_argument(
        "--compiler",
        default="riscv64-unknown-elf-gcc",
    )
    parser.add_argument("--march", default="rv32e")
    parser.add_argument("--abi", default="ilp32e")
    parser.add_argument("--count", type=int, default=4)
    args = parser.parse_args()

    for index in range(args.count):
        run_seed(
            args.random_dir / f"seed-{index}",
            args.spike,
            args.compiler,
            args.march,
            args.abi,
        )


if __name__ == "__main__":
    main()
