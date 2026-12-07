"""Non-destructive QSPI Pmod preflight for the Tiny Tapeout ETR board.

Paste this file into the Tiny Tapeout Commander MicroPython REPL while the QSPI
Pmod is installed on the BIDIR header. The script selects the chip ROM so the
ASIC releases the shared QSPI pins, verifies Flash identity and Quad Enable,
resets PSRAM A, runs deterministic write/read patterns and prints the start of
the installed firmware image.
"""

import random
import time

import machine
import rp2
from machine import Pin


# Tiny Tapeout ETR demoboard, RP2350B.
QSPI_BASE = 25
FLASH_CS_PIN = QSPI_BASE + 0
MOSI_PIN = QSPI_BASE + 1
MISO_PIN = QSPI_BASE + 2
SCK_PIN = QSPI_BASE + 3
SD2_PIN = QSPI_BASE + 4
SD3_PIN = QSPI_BASE + 5
RAM_A_CS_PIN = QSPI_BASE + 6
RAM_B_CS_PIN = QSPI_BASE + 7

FLASH_CMD_READ_STATUS1 = 0x05
FLASH_CMD_READ_STATUS2 = 0x35
FLASH_CMD_READ_DATA = 0x03
FLASH_CMD_READ_ID = 0x90
FLASH_CMD_JEDEC_ID = 0x9F

PSRAM_CMD_RESET_ENABLE = 0x66
PSRAM_CMD_RESET = 0x99
PSRAM_CMD_WRITE = 0x02
PSRAM_CMD_READ = 0x03


@rp2.asm_pio(
    out_shiftdir=0,
    autopull=True,
    pull_thresh=8,
    autopush=True,
    push_thresh=8,
    sideset_init=(rp2.PIO.OUT_LOW,),
    out_init=rp2.PIO.OUT_LOW,
)
def spi_cpha0():
    out(pins, 1).side(0)
    in_(pins, 1).side(1)


class PIOSPI:
    def __init__(self, state_machine_id, mosi_pin, miso_pin, sck_pin, frequency):
        self.state_machine = rp2.StateMachine(
            state_machine_id,
            spi_cpha0,
            freq=2 * frequency,
            sideset_base=Pin(sck_pin),
            out_base=Pin(mosi_pin),
            in_base=Pin(miso_pin),
        )
        self.state_machine.active(1)

    def write(self, payload):
        first = True
        for value in payload:
            self.state_machine.put(value, 24)
            if not first:
                self.state_machine.get()
            else:
                first = False
        self.state_machine.get()

    def read(self, count):
        return self.write_read_blocking([0] * count)

    def readinto(self, destination):
        self.state_machine.put(0)
        for index in range(len(destination) - 1):
            self.state_machine.put(0)
            destination[index] = self.state_machine.get()
        destination[-1] = self.state_machine.get()

    @micropython.native
    def write_read_blocking(self, payload):
        result = bytearray(len(payload))
        index = -1
        for value in payload:
            self.state_machine.put(value, 24)
            if index >= 0:
                result[index] = self.state_machine.get()
            index += 1
        result[index] = self.state_machine.get()
        return result

    def deinit(self):
        self.state_machine.active(0)


def select_rom_backend():
    from ttboard.demoboard import DemoBoard

    board = DemoBoard()
    board.shuttle.tt_um_chip_rom.enable()
    print("ASIC deselected, QSPI bus owned by the host")


def command(spi, chip_select, payload, dummy_bytes=0, read_bytes=0):
    dummy = bytearray(dummy_bytes)
    result = bytearray(read_bytes)
    chip_select.value(0)
    spi.write(bytearray(payload))
    if dummy_bytes:
        spi.readinto(dummy)
    if read_bytes:
        spi.readinto(result)
    chip_select.value(1)
    return result


def check_flash(spi, flash_cs):
    electronic_id = command(spi, flash_cs, [FLASH_CMD_READ_ID], 2, 3)
    jedec_id = command(spi, flash_cs, [FLASH_CMD_JEDEC_ID], 0, 3)
    status1 = command(spi, flash_cs, [FLASH_CMD_READ_STATUS1], 0, 1)
    status2 = command(spi, flash_cs, [FLASH_CMD_READ_STATUS2], 0, 1)
    header = command(spi, flash_cs, [FLASH_CMD_READ_DATA, 0, 0, 0], 0, 32)

    print("Flash electronic ID:", electronic_id.hex())
    print("Flash JEDEC ID:", jedec_id.hex())
    print("Flash status1:", status1.hex())
    print("Flash status2:", status2.hex())
    print("Firmware header:", header.hex())

    if electronic_id[1] != 0xEF or electronic_id[2] not in (0x17, 0x18):
        raise RuntimeError("unexpected Flash electronic ID")
    if len(jedec_id) != 3 or jedec_id[0] != 0xEF or jedec_id[2] != 0x18:
        raise RuntimeError("unexpected Flash JEDEC ID")
    if not status2[0] & 0x02:
        raise RuntimeError("Flash Quad Enable is not set")
    if status1[0] & 0x01:
        raise RuntimeError("Flash is busy")
    if header == b"\xff" * len(header):
        raise RuntimeError("Flash address zero is blank")

    print("FLASH PREFLIGHT PASS")


def reset_psram(spi, ram_cs):
    command(spi, ram_cs, [PSRAM_CMD_RESET_ENABLE])
    time.sleep_us(1)
    command(spi, ram_cs, [PSRAM_CMD_RESET])
    time.sleep_ms(1)


def psram_write(spi, ram_cs, address, payload):
    command(
        spi,
        ram_cs,
        [
            PSRAM_CMD_WRITE,
            (address >> 16) & 0xFF,
            (address >> 8) & 0xFF,
            address & 0xFF,
            *payload,
        ],
    )


def psram_read(spi, ram_cs, address, count):
    return command(
        spi,
        ram_cs,
        [
            PSRAM_CMD_READ,
            (address >> 16) & 0xFF,
            (address >> 8) & 0xFF,
            address & 0xFF,
        ],
        0,
        count,
    )


def check_psram(spi, ram_cs):
    reset_psram(spi, ram_cs)
    random.seed(0x52563645)

    addresses = (0, 0x000010, 0x3FFFF8, 0x7FFFF8)
    for address in addresses:
        payload = bytearray(8)
        for index in range(len(payload)):
            payload[index] = random.getrandbits(8)
        psram_write(spi, ram_cs, address, payload)
        observed = psram_read(spi, ram_cs, address, len(payload))
        if observed != payload:
            raise RuntimeError(
                "PSRAM mismatch at 0x%06x: %s != %s"
                % (address, observed.hex(), payload.hex())
            )
        print("PSRAM address 0x%06x OK" % address)

    print("PSRAM A PREFLIGHT PASS")


def main():
    machine.freq(150_000_000)
    select_rom_backend()

    flash_cs = Pin(FLASH_CS_PIN, Pin.OUT, value=1)
    ram_a_cs = Pin(RAM_A_CS_PIN, Pin.OUT, value=1)
    ram_b_cs = Pin(RAM_B_CS_PIN, Pin.OUT, value=1)
    Pin(SD2_PIN, Pin.OUT, value=1)
    Pin(SD3_PIN, Pin.OUT, value=1)

    spi = PIOSPI(1, MOSI_PIN, MISO_PIN, SCK_PIN, 2_000_000)
    try:
        check_flash(spi, flash_cs)
        check_psram(spi, ram_a_cs)
    finally:
        spi.deinit()
        for pin_number in (
            FLASH_CS_PIN,
            MOSI_PIN,
            MISO_PIN,
            SCK_PIN,
            SD2_PIN,
            SD3_PIN,
            RAM_A_CS_PIN,
            RAM_B_CS_PIN,
        ):
            Pin(pin_number, Pin.IN)

    print("QSPI PMOD PREFLIGHT PASS")


if __name__ == "__main__":
    main()
