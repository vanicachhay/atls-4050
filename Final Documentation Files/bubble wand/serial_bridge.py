"""USB serial <-> local Godot UDP. Run: python serial_bridge.py COM3"""
import argparse
import socket
import time

GAME = ('127.0.0.1', 4210)
HAPTICS = ('127.0.0.1', 4211)


def send_motor_command(controller, command):
    controller.write((command + '\n').encode('ascii'))
    print('Motor ->', command, flush=True)


def drain_serial(controller, seconds):
    """Keep reading wand telemetry while waiting between test commands."""
    deadline = time.monotonic() + seconds
    recent = b''
    saw_telemetry = False
    while time.monotonic() < deadline:
        chunk = controller.read(min(controller.in_waiting, 4096))
        if chunk:
            recent += chunk
            if b'ROTATIONS:' in recent and b',RPS:' in recent:
                saw_telemetry = True
            recent = recent[-128:]
        time.sleep(0.01)
    return saw_telemetry


def test_vibration(controller):
    try:
        if drain_serial(controller, 2.0):
            print('Receiving wand telemetry.', flush=True)
        else:
            print('No wand telemetry received. Check the COM port and firmware.', flush=True)

        for _ in range(3):
            send_motor_command(controller, 'VIB:255,200')
            drain_serial(controller, 0.7)
    finally:
        controller.write(b'VIB:0,0\n')
    print('Sent three pulses. Feel the wand to confirm the motor ran.', flush=True)


def forward(controller, game, commands):
    buffer = bytearray()
    last_received = time.monotonic()
    last_preview = 0.0
    total = 0
    stopped = False
    while True:
        for _ in range(32):
            try:
                packet, _ = commands.recvfrom(256)
            except BlockingIOError:
                break
            command = packet.decode('ascii', errors='ignore').strip()
            if command.startswith('VIB:') and '\n' not in command and '\r' not in command:
                send_motor_command(controller, command)
        chunk = controller.read(min(controller.in_waiting, 8192))
        buffer.extend(chunk)
        while b'\n' in buffer:
            raw, _, remaining = buffer.partition(b'\n')
            buffer = bytearray(remaining)
            line = raw.strip()
            if not line:
                continue
            if line.startswith(b'ROTATIONS:'):
                try:
                    total = int(line.split(b',', 1)[0].split(b':', 1)[1])
                except ValueError:
                    continue
            # Also preserve the original four-field controller protocol.
            game.sendto(line, GAME)
            last_received = time.monotonic()
            stopped = False
            if last_received - last_preview >= 0.5:
                print(line.decode(errors='replace'), flush=True)
                last_preview = last_received
        if len(buffer) > 8192:
            buffer.clear()
        if time.monotonic() - last_received > 0.5 and not stopped:
            game.sendto(f'ROTATIONS:{total},RPS:0.0'.encode(), GAME)
            stopped = True
        time.sleep(0.002)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('port', nargs='?')
    parser.add_argument('--baud', type=int, default=115200)
    parser.add_argument('--test-vibration', action='store_true', help='Send three pulses over USB without Godot')
    parser.add_argument('--demo', action='store_true')
    args = parser.parse_args()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as game:
        if args.demo:
            count = 0
            while True:
                for _ in range(9):
                    count += 1
                    game.sendto(f'ROTATIONS:{count},RPS:3.0'.encode(), GAME)
                    time.sleep(1 / 3)
                for _ in range(20):
                    game.sendto(f'ROTATIONS:{count},RPS:0.0'.encode(), GAME)
                    time.sleep(0.1)
        try:
            import serial
            from serial.tools import list_ports
        except ImportError:
            parser.exit(1, 'Install serial support: python -m pip install pyserial\n')
        if not args.port:
            for port in list_ports.comports():
                print(port.device, port.description)
            return
        if args.test_vibration:
            with serial.Serial(args.port, args.baud, timeout=0, write_timeout=0.2) as controller:
                print(f'Connected to {args.port} for the vibration test.', flush=True)
                test_vibration(controller)
            return
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as commands:
            commands.bind(HAPTICS)
            commands.setblocking(False)
            with serial.Serial(args.port, args.baud, timeout=0, write_timeout=0.2) as controller:
                print(f'Connected to {args.port}; listening for vibrations on 4211.', flush=True)
                try:
                    forward(controller, game, commands)
                finally:
                    controller.write(b'VIB:0,0\n')


if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        print('\nBridge stopped.')
    except Exception as error:
        print(f'Bridge error: {error}')
        print('Check the COM port. Close Serial Monitor and other bridge windows.')
        raise SystemExit(1)
