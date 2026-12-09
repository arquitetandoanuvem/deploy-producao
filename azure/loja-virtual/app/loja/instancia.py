import os
import socket


def identificacao() -> dict:
    return {
        "nome": os.environ.get("LOJA_POD_NOME") or socket.gethostname(),
        "id": os.environ.get("LOJA_POD_ID") or "-",
        "no": os.environ.get("LOJA_NO") or "-",
    }
