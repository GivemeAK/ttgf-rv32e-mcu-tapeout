#!/usr/bin/env python3
"""Capture raw UART bytes from the Tang Primer debugging interface."""

from __future__ import annotations

import argparse
import pathlib
import time

import serial


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", default="COM10")
    parser.add_argument("--baud", type=int, default=115_200)
    parser.add_argument("--seconds", type=float, default=20.0)
    parser.add_argument("--output", type=pathlib.Path, default=pathlib.Path("build/uart-capture.bin"))
    parser.add_argument("--send-hex")
    parser.add_argument("--trigger", type=pathlib.Path)
    args = parser.parse_args()

    with serial.Serial(args.port, args.baud, timeout=0.1) as port:
        port.reset_input_buffer()
        deadline = time.monotonic() + args.seconds
        data = bytearray()
        send_bytes = bytes.fromhex(args.send_hex) if args.send_hex else None
        sent = False
        print("CAPTURE_READY", flush=True)
        while time.monotonic() < deadline:
            if send_bytes and not sent and (
                args.trigger is None or args.trigger.exists()
            ):
                port.write(send_bytes)
                port.flush()
                sent = True
                print(f"SENT {send_bytes.hex()}", flush=True)
            chunk = port.read(256)
            if chunk:
                data.extend(chunk)
                print(chunk.decode("ascii", "backslashreplace"), end="", flush=True)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(data)
    print(f"\nCAPTURE_DONE bytes={len(data)}", flush=True)


if __name__ == "__main__":
    main()
