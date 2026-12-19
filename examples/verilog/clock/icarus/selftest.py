#!/usr/bin/env python3
"""Headless-проверка Icarus через общие FIFO (часы + будильник)."""

import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
COMMON = os.path.dirname(HERE)
VVP = os.path.join(HERE, "clock.vvp")
CMD = os.path.join(COMMON, "icarus_test_cmd.fifo")
DISP = os.path.join(COMMON, "icarus_test_disp.fifo")
SRCS = ["interface.sv", "bcd_alu.sv", "seg7_enc.sv",
        "clock_core.sv", "tb_clock.sv"]

SEG = {0: 0x3F, 1: 0x06, 2: 0x5B, 3: 0x4F, 4: 0x66,
       5: 0x6D, 6: 0x7D, 7: 0x07, 8: 0x7F, 9: 0x6F}


def expected(hh, mm, ss):
    vals = [hh // 10, hh % 10, mm // 10, mm % 10, ss // 10, ss % 10]
    return [SEG[v] for v in vals]


def main():
    subprocess.run(
        ["iverilog", "-g2012", "-s", "tb_clock", "-o", VVP] + SRCS,
        cwd=HERE, check=True)

    for path in (CMD, DISP):
        if os.path.exists(path):
            os.unlink(path)
        os.mkfifo(path)

    sim = subprocess.Popen(
        ["vvp", VVP, "+CMD=" + CMD, "+DISP=" + DISP],
        cwd=HERE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    cmd_fd = os.open(CMD, os.O_WRONLY)
    disp_fd = os.open(DISP, os.O_RDWR | os.O_NONBLOCK)
    buffer = ""

    def send(code):
        os.write(cmd_fd, (code + "\n").encode("ascii"))

    def wait_frame(hh, mm, ss, buzzer, timeout=3.0):
        nonlocal buffer
        want = expected(hh, mm, ss)
        deadline = time.monotonic() + timeout
        seen = []
        while time.monotonic() < deadline:
            try:
                data = os.read(disp_fd, 65536)
            except BlockingIOError:
                data = b""
            if data:
                buffer += data.decode("ascii", "replace")
                while "\n" in buffer:
                    line, buffer = buffer.split("\n", 1)
                    parts = line.split()
                    if len(parts) != 9 or parts[0] != "S" or parts[7] != "B":
                        continue
                    if any("x" in p.lower() for p in parts[1:7]):
                        continue
                    try:
                        frame = [int(x, 16) for x in parts[1:7]]
                        b = int(parts[8], 10)
                    except ValueError:
                        continue
                    if frame == want and b == buzzer:
                        return
                    seen.append(line)
            time.sleep(0.005)
        raise AssertionError(
            "ожидалось %02d:%02d:%02d B=%d, кадры: %s" %
            (hh, mm, ss, buzzer, seen[-4:]))

    try:
        # 1. Сброс -> 00:00:00, будильник выключен
        send("R")
        wait_frame(0, 0, 0, 0)

        # 2. Ставим будильник на 00:01 и включаем
        send("N")          # минута будильника +1 -> 00:01
        wait_frame(0, 0, 0, 0)
        send("A")          # включить будильник
        wait_frame(0, 0, 0, 0)

        # 3. Проходим 59 секунд -> 00:00:59, не звенит
        for _ in range(59):
            send("T")
        wait_frame(0, 0, 59, 0)

        # 4. Ещё один такт -> 00:01:00, будильник звенит
        send("T")
        wait_frame(0, 1, 0, 1)

        # 5. Выключаем будильник -> звон прекращается
        send("A")
        wait_frame(0, 1, 0, 0)

        # 6. Проверка полного оборота: будильник 23:01, время 23:01:00
        send("R")
        wait_frame(0, 0, 0, 0)
        for _ in range(23):
            send("U")      # часы будильника -> 23
        send("N")          # минута будильника -> 01
        send("A")          # включить
        for _ in range(23):
            send("H")      # часы времени -> 23
        send("M")          # минута времени -> 01
        wait_frame(23, 1, 0, 1)

        # 7. Проверка переноса 23 -> 00 у будильника
        send("R")
        wait_frame(0, 0, 0, 0)
        for _ in range(23):
            send("U")
        send("U")          # 23 -> 00
        send("N")          # 00:01
        send("A")
        send("M")          # время 00:01:00
        wait_frame(0, 1, 0, 1)

        print("icarus selftest: OK (reset / carry / alarm / wrap / buzzer)")
    finally:
        send("Q")
        try:
            out, _ = sim.communicate(timeout=3)
        except subprocess.TimeoutExpired:
            sim.kill()
            out, _ = sim.communicate()
        os.close(cmd_fd)
        os.close(disp_fd)
        for path in (CMD, DISP):
            if os.path.exists(path):
                os.unlink(path)
        if sim.returncode != 0:
            print("simulator output:\n" + out, file=sys.stderr)
            sys.exit(1)


if __name__ == "__main__":
    main()