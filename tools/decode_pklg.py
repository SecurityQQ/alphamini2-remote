#!/usr/bin/env python3
"""Prints the robot's BLE exchange out of an iPhone HCI log.

The Bluetooth logging profile makes iOS keep the HCI trace in the sysdiagnose at
logs/Bluetooth/bluetoothd-hci-latest.pklg. This reads that file and shows every
frame the app and the robot sent each other, decoded down to the JSON payload.

    python3 tools/decode_pklg.py ~/Downloads/sysdiagnose_…/logs/Bluetooth/bluetoothd-hci-latest.pklg
"""

import datetime
import struct
import sys

ATT_WRITE = (0x12, 0x52)
ATT_NOTIFY = (0x1b, 0x1d)


def records(path):
    """(type, payload, timestamp) for every PacketLogger record in the file."""
    data = open(path, 'rb').read()
    i = 0
    while i + 13 <= len(data):
        size = struct.unpack('>I', data[i:i + 4])[0]
        total = 4 + size
        if total < 13 or i + total > len(data):
            return
        sec = struct.unpack('>I', data[i + 4:i + 8])[0]
        usec = struct.unpack('>I', data[i + 8:i + 12])[0]
        yield data[i + 12], data[i + 13:i + total], sec + usec / 1e6
        i += total


def att_value(packet):
    """The ATT payload of one ACL packet, or None when it carries something else."""
    length = struct.unpack('<H', packet[2:4])[0]
    l2cap = packet[4:4 + length]
    if len(l2cap) < 4:
        return None
    channel_length, channel = struct.unpack('<HH', l2cap[0:4])
    if channel != 4:  # ATT is always L2CAP channel 4
        return None
    pdu = l2cap[4:4 + channel_length]
    return pdu[3:] if pdu and pdu[0] in ATT_WRITE + ATT_NOTIFY else None


def varint(data, i):
    value = shift = 0
    while True:
        byte = data[i]
        i += 1
        value |= (byte & 0x7F) << shift
        shift += 7
        if not byte & 0x80:
            return value, i


def fields(data):
    out, i = {}, 0
    while i < len(data):
        try:
            key, i = varint(data, i)
            number, kind = key >> 3, key & 7
            if kind == 0:
                value, i = varint(data, i)
            elif kind == 2:
                length, i = varint(data, i)
                value = data[i:i + length]
                i += length
            else:
                return out
        except IndexError:
            return out
        out.setdefault(number, []).append(value)
    return out


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)

    chunks = []
    for kind, payload, stamp in records(sys.argv[1]):
        if kind in (2, 3) and payload:
            value = att_value(payload)
            if value:
                chunks.append(('OUT' if kind == 2 else 'IN', value, stamp))
    if not chunks:
        sys.exit("No ATT traffic in this log: the app never talked to the robot over Bluetooth.")

    print(f"{len(chunks)} chunks, "
          f"{datetime.datetime.fromtimestamp(chunks[0][2]):%H:%M:%S} – "
          f"{datetime.datetime.fromtimestamp(chunks[-1][2]):%H:%M:%S}")

    frames, current = [], None
    for direction, value, stamp in chunks:
        # The last two bytes of a chunk are its number, which restarts at 1 per message.
        if struct.unpack('>H', value[-2:])[0] == 1 or current is None or current['direction'] != direction:
            current = {'direction': direction, 'chunks': [], 'stamp': stamp}
            frames.append(current)
        current['chunks'].append(value)

    for index, frame in enumerate(frames):
        body = b"".join(chunk[:-4] for chunk in frame['chunks'])  # drop the 2-byte tag and the number
        stamp = datetime.datetime.fromtimestamp(frame['stamp']).strftime('%H:%M:%S')
        if not body.startswith(b'\xfb\xbf'):
            print(f"{index:3} {stamp} {frame['direction']:3} (fragment) {body.hex()[:60]}")
            continue
        length = struct.unpack('>H', body[3:5])[0]
        message = fields(body[5:5 + length - 2])  # without the trailing checksum byte and 0xED
        header = fields(message.get(1, [b''])[0])
        payload = message.get(2, [b''])[0]
        text = ''.join(chr(byte) if 32 <= byte < 127 else '.' for byte in payload)
        print(f"{index:3} {stamp} {frame['direction']:3} "
              f"id={header.get(1, [0])[0]:<5} target={header.get(2, [0])[0]:<3} "
              f"command={header.get(3, [0])[0]}  {text[:110]}")


if __name__ == '__main__':
    main()
