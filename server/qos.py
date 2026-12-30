"""Answers the game's ping measurements (Multiplay QoS, UDP).

Request:  0x59, version/flow control, title length (counts itself), title, data.
Response: 0x95, version, data.
"""
import socket
import threading

REQUEST, RESPONSE = 0x59, 0x95


def answer(packet):
    """Return the response, or None if the packet is not a valid request."""
    if len(packet) < 3 or packet[0] != REQUEST:
        return None
    title = packet[2]
    if not 1 <= title <= len(packet) - 2:
        return None
    return bytes((RESPONSE, packet[1] & 0xF0)) + packet[2 + title:]


def start(port, log):
    """Serve in the background. Return the socket, or None if the port is taken."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind(("127.0.0.1", port))
    except OSError as e:
        sock.close()
        log(f"[qos] disabled, UDP port {port} unavailable: {e}")
        return None

    def serve():
        while True:
            try:
                packet, sender = sock.recvfrom(2048)
                response = answer(packet)
                if response:
                    sock.sendto(response, sender)
            except ConnectionResetError:
                continue  # on Windows: the sender closed before our answer arrived
            except OSError:
                return  # socket closed

    threading.Thread(target=serve, daemon=True).start()
    return sock
