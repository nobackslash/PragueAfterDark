"""The channel the game keeps open for live notices: a small WebSocket server.

The game registers, then sends a heartbeat now and then. If the channel cannot
be opened, it gives up on the login with the error SRV:00000000.
"""
import base64
import hashlib
import json
import struct

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"  # fixed by the WebSocket standard
TEXT, BINARY, CLOSE, PING, PONG = 1, 2, 8, 9, 10
MAX_MESSAGE = 1 << 20
REPLIES = {"GameClientRegisterReq": "RegisterRsp", "GameClientHeartbeatReq": "Heartbeat"}


def accept_key(key):
    return base64.b64encode(hashlib.sha1((key.strip() + GUID).encode()).digest()).decode()


def read_exactly(stream, size):
    data = stream.read(size)
    if len(data) < size:
        raise ConnectionError("channel closed")
    return data


def read_frame(stream):
    first, second = read_exactly(stream, 2)
    size = second & 0x7F
    if size == 126:
        size = struct.unpack(">H", read_exactly(stream, 2))[0]
    elif size == 127:
        size = struct.unpack(">Q", read_exactly(stream, 8))[0]
    if size > MAX_MESSAGE or not second & 0x80:  # clients must mask what they send
        raise ConnectionError("invalid frame")
    mask = read_exactly(stream, 4)
    data = bytes(b ^ mask[i % 4] for i, b in enumerate(read_exactly(stream, size)))
    return bool(first & 0x80), first & 0x0F, data


def frame(kind, data):
    size = len(data)
    head = bytes((0x80 | kind, size)) if size < 126 else struct.pack(">BBH", 0x80 | kind, 126, size)
    return head + data


def message_type(data):
    try:
        message = json.loads(data)
    except ValueError:
        return None
    if not isinstance(message, dict):
        return None
    return next((v for k, v in message.items() if k.lower() == "msgtype"), None)  # the game sends "msgType"


def serve(read, write, log):
    """Talk to the game until it closes the channel."""
    def send(name):
        write(frame(TEXT, json.dumps({"MsgType": name}).encode()))

    send("Hello")
    pending = b""
    while True:
        last, kind, data = read_frame(read)
        if kind == CLOSE:
            write(frame(CLOSE, data[:2]))
            return
        if kind == PING:
            write(frame(PONG, data[:125]))
        elif kind in (0, TEXT, BINARY):
            pending = data if kind else pending + data
            if len(pending) > MAX_MESSAGE:
                raise ConnectionError("message too long")
            if last:
                name = message_type(pending)
                log(f"PUSH: {name or pending[:200]!r} -> {REPLIES.get(name)}")
                if name in REPLIES:
                    send(REPLIES[name])
