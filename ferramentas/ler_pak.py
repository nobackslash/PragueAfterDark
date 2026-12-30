"""Lista e lê arquivos dentro dos .pak do jogo (UE4, versão 11). Só leitura.

Uso: python ler_pak.py <pasta Paks> [expressão regular]
Oodle precisa de uma DLL oo2core já existente no PC, indicada em OODLE_DLL.
"""
import ctypes
import os
import re
import struct
import sys
import zlib
from pathlib import Path

MAGIA = struct.pack("<I", 0x5A6F12E1)
_oodle = None


class Leitor:
    def __init__(self, dados):
        self.d, self.p = dados, 0

    def num(self, fmt):
        v = struct.unpack_from("<" + fmt, self.d, self.p)[0]
        self.p += struct.calcsize("<" + fmt)
        return v

    def texto(self):
        n = self.num("i")
        tam = n if n >= 0 else -2 * n
        b = self.d[self.p:self.p + tam]
        self.p += tam
        return b.decode("utf-8" if n >= 0 else "utf-16le").rstrip("\0")


def descomprimir(metodo, dados, tamanho):
    global _oodle
    if metodo == "Zlib":
        return zlib.decompress(dados)
    if metodo != "Oodle":
        raise ValueError(f"compressão desconhecida: {metodo}")
    if _oodle is None:
        _oodle = ctypes.WinDLL(os.environ["OODLE_DLL"]).OodleLZ_Decompress
        _oodle.restype = ctypes.c_ssize_t
        _oodle.argtypes = ([ctypes.c_char_p, ctypes.c_ssize_t, ctypes.c_void_p, ctypes.c_ssize_t]
                           + [ctypes.c_int] * 3 + [ctypes.c_void_p, ctypes.c_ssize_t]
                           + [ctypes.c_void_p] * 3 + [ctypes.c_ssize_t, ctypes.c_int])
    saida = ctypes.create_string_buffer(tamanho + 64)
    n = _oodle(dados, len(dados), saida, tamanho, 1, 0, 0, None, 0, None, None, None, 0, 3)
    if n != tamanho:
        raise ValueError("falha ao descomprimir Oodle")
    return saida.raw[:tamanho]


class Pak:
    def __init__(self, caminho):
        self.caminho = Path(caminho)
        with open(caminho, "rb") as f:
            f.seek(-300, 2)
            rodape = f.read()
            k = rodape.rfind(MAGIA)
            versao, pos, tam = struct.unpack_from("<IQQ", rodape, k + 4)
            if k < 0 or versao != 11 or rodape[k - 1]:
                raise ValueError(f"{caminho}: versão não suportada ou índice cifrado")
            nomes = rodape[k + 44:]
            self.metodos = [None] + [nomes[i:i + 32].rstrip(b"\0").decode()
                                     for i in range(0, len(nomes) - 31, 32)]
            f.seek(pos)
            r = Leitor(f.read(tam))
            self.raiz = r.texto()
            r.num("i"), r.num("Q")
            if r.num("i"):
                r.p += 36
            if not r.num("i"):
                raise ValueError("sem índice de pastas")
            pos_dir, tam_dir = r.num("q"), r.num("q")
            r.p += 20
            n = r.num("i")
            self.codificadas = r.d[r.p:r.p + n]
            f.seek(pos_dir)
            r = Leitor(f.read(tam_dir))
        base = self.raiz.replace("../../../", "", 1)
        self.arquivos = {}
        for _ in range(r.num("i")):
            pasta = r.texto()
            for _ in range(r.num("i")):
                nome = r.texto()
                self.arquivos[(base + pasta).replace("//", "/").lstrip("/") + nome] = r.num("i")

    def _entrada(self, nome):
        r = Leitor(self.codificadas)
        r.p = self.arquivos[nome]
        if r.p < 0:
            raise ValueError("entrada não codificada")
        bits = r.num("I")
        bloco = r.num("I") if bits & 0x3F == 0x3F else (bits & 0x3F) << 11
        nblocos, metodo = bits >> 6 & 0xFFFF, self.metodos[bits >> 23 & 0x3F]
        pos = r.num("I" if bits >> 31 & 1 else "Q")
        total = r.num("I" if bits >> 30 & 1 else "Q")
        tam = r.num("I" if bits >> 29 & 1 else "Q") if metodo else total
        if bits >> 22 & 1:
            raise ValueError("arquivo cifrado")
        blocos = [tam] if nblocos == 1 else [r.num("I") for _ in range(nblocos)]
        return pos, total, tam, metodo, bloco, blocos

    def tamanho(self, nome):
        return self._entrada(nome)[1]

    def ler(self, nome):
        pos, total, tam, metodo, bloco, blocos = self._entrada(nome)
        with open(self.caminho, "rb") as f:
            f.seek(pos + 53 + (4 + 16 * len(blocos) if metodo else 0))
            if not metodo:
                return f.read(total)
            partes, falta = [], total
            for b in blocos:
                n = min(falta, bloco or total)
                partes.append(descomprimir(metodo, f.read(b), n))
                falta -= n
        return b"".join(partes)


def abrir_todos(pasta):
    return [Pak(p) for p in sorted(Path(pasta).glob("*.pak"))]


if __name__ == "__main__":
    filtro = re.compile(sys.argv[2] if len(sys.argv) > 2 else ".", re.I)
    for pak in abrir_todos(sys.argv[1]):
        for nome in sorted(pak.arquivos):
            if filtro.search(nome):
                print(pak.tamanho(nome), nome)
