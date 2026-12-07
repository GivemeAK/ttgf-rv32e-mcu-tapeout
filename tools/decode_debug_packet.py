#!/usr/bin/env python3
"""Decode Rivulet's 16-byte TX-only post-mortem UART records."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path


MAGIC = b"\xA5\x5A\x01"
PACKET_SIZE = 16
FAULT_NAMES = {
    1: "illegal-instruction",
    2: "misaligned-access",
    3: "bus-error",
    4: "unhandled-ecall",
    5: "breakpoint",
}


@dataclass(frozen=True)
class DebugRecord:
    offset: int
    fault: int
    pc: int
    instruction: int
    memory_address: int
    core_state: int


def decode_at(data: bytes, offset: int) -> DebugRecord | None:
    if offset + PACKET_SIZE > len(data) or data[offset : offset + 3] != MAGIC:
        return None

    packet = data[offset : offset + PACKET_SIZE]
    checksum = 0
    for value in packet[:-1]:
        checksum ^= value
    if checksum != packet[-1]:
        return None

    return DebugRecord(
        offset=offset,
        fault=packet[3],
        pc=int.from_bytes(packet[4:7], "little"),
        instruction=int.from_bytes(packet[7:11], "little"),
        memory_address=int.from_bytes(packet[11:14], "little"),
        core_state=packet[14],
    )


def find_records(data: bytes) -> list[DebugRecord]:
    records = []
    offset = 0
    while True:
        offset = data.find(MAGIC, offset)
        if offset < 0:
            return records
        record = decode_at(data, offset)
        if record is not None:
            records.append(record)
        offset += 1


def format_record(record: DebugRecord) -> str:
    fault = FAULT_NAMES.get(record.fault, "unknown")
    return (
        f"offset={record.offset} fault={record.fault}({fault}) "
        f"pc=0x{record.pc:06x} instruction=0x{record.instruction:08x} "
        f"memory=0x{record.memory_address:06x} state={record.core_state}"
    )


def self_test() -> None:
    packet = bytearray(
        [
            0xA5,
            0x5A,
            0x01,
            0x03,
            0x34,
            0x12,
            0x00,
            0x78,
            0x56,
            0x34,
            0x12,
            0x78,
            0x56,
            0x34,
            0x04,
        ]
    )
    checksum = 0
    for value in packet:
        checksum ^= value
    packet.append(checksum)

    record = find_records(b"hello" + bytes(packet) + b"tail")
    if record != [
        DebugRecord(
            offset=5,
            fault=3,
            pc=0x001234,
            instruction=0x12345678,
            memory_address=0x345678,
            core_state=4,
        )
    ]:
        raise SystemExit("decoder self-test failed")
    print("Debug packet decoder self-test PASS")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("capture", nargs="?", type=Path)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        self_test()
        return
    if args.capture is None:
        parser.error("capture file is required unless --self-test is used")

    records = find_records(args.capture.read_bytes())
    if not records:
        raise SystemExit("no valid Rivulet debug packet found")
    for record in records:
        print(format_record(record))


if __name__ == "__main__":
    main()
