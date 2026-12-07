#!/usr/bin/env python3
"""Convert an RV32E firmware binary into a synthesisable Gowin ROM."""

from __future__ import annotations

import argparse
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    payload = args.binary.read_bytes()
    payload += bytes((-len(payload)) % 4)
    words = [
        int.from_bytes(payload[offset : offset + 4], "little")
        for offset in range(0, len(payload), 4)
    ]
    if len(words) > 1 << 14:
        raise SystemExit("Firmware exceeds the 64 KiB FPGA ROM")

    lines = [
        "`default_nettype none",
        "",
        "module boot_rom (",
        "    input wire [13:0] address,",
        "    output reg [31:0] data",
        ");",
        "    always @* begin",
        "        case (address)",
    ]
    for index, word in enumerate(words):
        lines.append(f"            14'd{index}: data = 32'h{word:08x};")
    lines.extend(
        [
            "            default: data = 32'hffffffff;",
            "        endcase",
            "    end",
            "endmodule",
            "",
        ]
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n".join(lines), encoding="ascii")
    print(f"Generated {args.output} from {len(payload)} bytes")


if __name__ == "__main__":
    main()
