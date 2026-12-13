"""Verifica contagem HTTP com uma origem local, sem credenciais ou dados do app."""
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess
import sys
import threading


class Origem(BaseHTTPRequestHandler):
    def do_GET(self):
        corpo = b"A" * 65536
        if self.path == "/redirecionar":
            self.send_response(302)
            self.send_header("Location", "/compacto")
            corpo = b""
        elif self.path == "/compacto":
            self.send_response(200)
            self.send_header("Content-Encoding", "gzip")
            corpo = gzip.compress(corpo, mtime=0)
        elif self.path == "/modelo":
            if self.headers.get("Range") == "bytes=32768-":
                self.send_response(206)
                self.send_header("Content-Range", "bytes 32768-65535/65536")
                corpo = corpo[32768:]
            else:
                self.send_response(200)
        else:
            self.send_error(404)
            return
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), Origem) as servidor:
        threading.Thread(target=servidor.serve_forever, daemon=True).start()
        try:
            resultado = subprocess.run(
                ["swift", "test", "--filter", "medirHTTPRealEmLoopback", *sys.argv[1:]],
                cwd=Path(__file__).resolve().parents[2] / "PapagaioCore",
                env=dict(os.environ, OMU_ABR_HTTP="1", OMU_ABR_PORTA=str(servidor.server_port)),
            )
        finally:
            servidor.shutdown()
    sys.exit(resultado.returncode)
