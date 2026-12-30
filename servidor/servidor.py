"""Servidor local do PragueAfterDark, com progressão salva.

Uso: python servidor.py [porta]

Responde ao jogo no lugar dos servidores oficiais (respostas.py) e guarda o
progresso em banco (perfis.py).
Rotas próprias, para o mod e para testes:
    GET  /local/perfil
    POST /local/partida   {"id": "...", "segundos": 600, "abates": 3}
"""
import json
import sys
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import qos
from perfis import Perfis
from respostas import JOGADOR, PORTA_QOS, responder

PASTA = Path(__file__).resolve().parent
LOG_MAXIMO = 20 * 1024 * 1024
SEGREDOS = {"authorization", "cookie"}


class Registro:
    """Log em arquivo. Ao passar do limite, guarda um arquivo anterior (.1)."""

    def __init__(self, arquivo):
        self.arquivo = Path(arquivo)
        self.trava = threading.Lock()
        if self.arquivo.exists() and self.arquivo.stat().st_size > LOG_MAXIMO:
            self.arquivo.replace(self.arquivo.with_name(self.arquivo.name + ".1"))

    def __call__(self, texto):
        with self.trava, open(self.arquivo, "a", encoding="utf-8") as f:
            f.write(texto + "\n")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def rotear(self, caminho, query, corpo):
        perfis = self.server.perfis
        if caminho == "/local/perfil" and self.command == "GET":
            return 200, perfis.obter(JOGADOR)
        if caminho == "/local/partida" and self.command == "POST":
            # Exigir JSON impede que uma página web qualquer some XP pelo navegador.
            if self.headers.get_content_type() != "application/json":
                return 415, {"erro": "use Content-Type: application/json"}
            try:
                return 200, perfis.registrar_partida(JOGADOR, json.loads(corpo))
            except ValueError as e:
                return 400, {"erro": str(e)}
        if caminho.startswith("/local/"):
            return 404, {"erro": "rota desconhecida"}
        resposta, conhecida = responder(caminho, query, perfis.obter(JOGADOR))
        if not conhecida:
            self.server.log(f"SEM REGRA: {self.command} {caminho}")
        return 200, resposta

    def atender(self):
        corpo = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        caminho, _, query = self.path.partition("?")
        try:
            status, resposta = self.rotear(caminho, query, corpo)
        except Exception:
            self.server.log(traceback.format_exc())
            status, resposta = 500, {"Ok": False, "Retryable": False, "Error": "erro interno"}
        if isinstance(resposta, str):
            tipo, dados = "text/plain; charset=utf-8", resposta.encode()
        else:
            tipo, dados = "application/json", json.dumps(resposta, ensure_ascii=False).encode()
        cab = {k: "(oculto)" if k.lower() in SEGREDOS else v for k, v in self.headers.items()}
        self.server.log(
            f"\n=== {time.strftime('%Y-%m-%d %H:%M:%S')} {self.command} {self.path}\n"
            f"    cabeçalhos: {json.dumps(cab)}\n"
            f"    corpo: {corpo.decode('utf-8', 'replace')}\n"
            f"    <- {status} {dados.decode('utf-8', 'replace')}")
        self.send_response(status)
        self.send_header("Content-Type", tipo)
        self.send_header("Content-Length", str(len(dados)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(dados)

    do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = atender

    def log_message(self, *_):
        pass


class Servidor(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = False  # no Windows, True deixaria dois servidores na mesma porta

    def __init__(self, porta, pasta_dados):
        pasta_dados = Path(pasta_dados)
        pasta_dados.mkdir(parents=True, exist_ok=True)
        self.log = Registro(pasta_dados / "requests.log")
        self.perfis = Perfis(pasta_dados / "progresso.db")
        super().__init__(("127.0.0.1", porta), Handler)


def main():
    porta = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    srv = Servidor(porta, PASTA / "dados")
    qos.iniciar(PORTA_QOS, srv.log)
    print(f"Servidor em http://127.0.0.1:{porta} (Ctrl+C para parar)", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()


if __name__ == "__main__":
    main()
