import re

import pytest
from fastapi.testclient import TestClient

from loja import carga
from loja.principal import criar_app

SENHA_DEMO = "Senha-de-teste-123"
EMAIL_DEMO = "demo1@loja.exemplo"


@pytest.fixture()
def app():
    aplicacao = criar_app("sqlite+pysqlite:///:memory:", "chave-de-teste-com-tamanho-suficiente")
    with aplicacao.state.sessoes() as sessao:
        carga.popular(
            sessao,
            clientes=carga.gerar_clientes_locais(20, semente=1),
            contas_demo=[(EMAIL_DEMO, SENHA_DEMO)],
            quantidade_pedidos=10,
            semente=1,
        )
    return aplicacao


@pytest.fixture()
def cliente(app):
    return TestClient(app, follow_redirects=False)


def token_csrf(cliente, caminho="/"):
    resposta = cliente.get(caminho)
    achado = re.search(r'name="csrf" value="([^"]+)"', resposta.text)
    assert achado, f"formulario sem token csrf em {caminho}"
    return achado.group(1)


def entrar(cliente, email=EMAIL_DEMO, senha=SENHA_DEMO, proximo="/"):
    token = token_csrf(cliente, "/entrar")
    return cliente.post("/entrar", data={"email": email, "senha": senha, "csrf": token, "proximo": proximo})
