"""Responde às medições de ping do jogo (Multiplay QoS, UDP).

Pedido:   0x59, versão/controle, tamanho do título (conta a si mesmo), título, dados.
Resposta: 0x95, versão, dados.
"""
import socket
import threading

PEDIDO, RESPOSTA = 0x59, 0x95


def responder(pacote):
    """Devolve a resposta, ou None se o pacote não for um pedido válido."""
    if len(pacote) < 3 or pacote[0] != PEDIDO:
        return None
    titulo = pacote[2]
    if not 1 <= titulo <= len(pacote) - 2:
        return None
    return bytes((RESPOSTA, pacote[1] & 0xF0)) + pacote[2 + titulo:]


def iniciar(porta, log):
    """Atende em segundo plano. Devolve o socket, ou None se a porta estiver ocupada."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind(("127.0.0.1", porta))
    except OSError as e:
        sock.close()
        log(f"[qos] desligado, porta UDP {porta} indisponível: {e}")
        return None

    def atender():
        while True:
            try:
                pacote, origem = sock.recvfrom(2048)
                resposta = responder(pacote)
                if resposta:
                    sock.sendto(resposta, origem)
            except ConnectionResetError:
                continue  # no Windows, quem perguntou fechou antes da resposta
            except OSError:
                return  # socket fechado

    threading.Thread(target=atender, daemon=True).start()
    return sock
