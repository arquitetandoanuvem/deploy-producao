from sqlalchemy import func, select

from conftest import EMAIL_DEMO, entrar, token_csrf
from loja.modelos import Cliente, Pedido


def primeiro_produto(app):
    from loja.modelos import Produto

    with app.state.sessoes() as sessao:
        return sessao.scalars(select(Produto).order_by(Produto.id)).first()


def adicionar(cliente, produto_id, quantidade=1):
    token = token_csrf(cliente, f"/produto/{produto_id}")
    return cliente.post("/carrinho/adicionar", data={"produto_id": produto_id, "quantidade": quantidade, "csrf": token})


def test_vitrine_abre_sem_login(cliente, app):
    resposta = cliente.get("/")
    assert resposta.status_code == 200
    assert primeiro_produto(app).nome in resposta.text or "Destaques" in resposta.text


def test_categoria_lista_seus_produtos(cliente):
    resposta = cliente.get("/categoria/frigideiras")
    assert resposta.status_code == 200
    assert "Frigideira" in resposta.text


def test_busca_encontra_produto(cliente):
    resposta = cliente.get("/busca", params={"q": "pressão"})
    assert resposta.status_code == 200
    assert "Panela de pressão" in resposta.text


def test_pagina_do_produto_e_ilustracao(cliente, app):
    produto = primeiro_produto(app)
    assert cliente.get(f"/produto/{produto.id}").status_code == 200
    ilustracao = cliente.get(f"/ilustracao/{produto.id}.svg")
    assert ilustracao.status_code == 200
    assert ilustracao.headers["content-type"].startswith("image/svg+xml")


def test_produto_inexistente_responde_404(cliente):
    assert cliente.get("/produto/999999").status_code == 404


def test_carrinho_funciona_sem_login(cliente, app):
    produto = primeiro_produto(app)
    resposta = adicionar(cliente, produto.id, 2)
    assert resposta.status_code == 303
    carrinho = cliente.get("/carrinho")
    assert produto.nome in carrinho.text


def test_formulario_sem_csrf_e_rejeitado(cliente, app):
    cliente.get("/")
    resposta = cliente.post("/carrinho/adicionar", data={"produto_id": primeiro_produto(app).id, "quantidade": 1})
    assert resposta.status_code == 403


def test_finalizar_compra_exige_login(cliente, app):
    adicionar(cliente, primeiro_produto(app).id)
    resposta = cliente.get("/finalizar")
    assert resposta.status_code == 303
    assert resposta.headers["location"] == "/entrar?proximo=/finalizar"


def test_login_com_senha_errada_falha(cliente):
    resposta = entrar(cliente, senha="senha-errada")
    assert resposta.status_code == 401
    assert cliente.get("/conta").status_code == 303


def test_pedido_e_gravado_depois_do_login(cliente, app):
    adicionar(cliente, primeiro_produto(app).id, 2)
    resposta = entrar(cliente, proximo="/finalizar")
    assert resposta.headers["location"] == "/finalizar"
    with app.state.sessoes() as sessao:
        antes = sessao.scalar(select(func.count(Pedido.id)))
    token = token_csrf(cliente, "/finalizar")
    resposta = cliente.post("/finalizar", data={"csrf": token})
    assert resposta.status_code == 303
    assert resposta.headers["location"].startswith("/pedido/")
    with app.state.sessoes() as sessao:
        assert sessao.scalar(select(func.count(Pedido.id))) == antes + 1
        cliente_demo = sessao.scalars(select(Cliente).where(Cliente.email == EMAIL_DEMO)).one()
        pedido = sessao.scalars(select(Pedido).order_by(Pedido.id.desc())).first()
        assert pedido.cliente_id == cliente_demo.id
    assert "vazio" in cliente.get("/carrinho").text


def test_pedido_de_outro_cliente_nao_aparece(cliente, app):
    entrar(cliente)
    with app.state.sessoes() as sessao:
        cliente_demo = sessao.scalars(select(Cliente).where(Cliente.email == EMAIL_DEMO)).one()
        alheio = sessao.scalars(select(Pedido).where(Pedido.cliente_id != cliente_demo.id)).first()
    assert cliente.get(f"/pedido/{alheio.id}").status_code == 404


def test_redirecionamento_externo_e_ignorado(cliente):
    resposta = entrar(cliente, proximo="//site-malicioso.exemplo")
    assert resposta.headers["location"] == "/"


def test_cadastro_cria_cliente_com_hash(cliente, app):
    token = token_csrf(cliente, "/cadastro")
    resposta = cliente.post(
        "/cadastro",
        data={"nome": "Cliente Novo", "email": "novo@loja.exemplo", "senha": "uma-senha-boa-123", "cidade": "Natal", "estado": "RN", "csrf": token},
    )
    assert resposta.status_code == 303
    with app.state.sessoes() as sessao:
        novo = sessao.scalars(select(Cliente).where(Cliente.email == "novo@loja.exemplo")).one()
    assert novo.senha_hash.startswith("$argon2id$")


def test_cadastro_recusa_senha_curta(cliente):
    token = token_csrf(cliente, "/cadastro")
    resposta = cliente.post(
        "/cadastro",
        data={"nome": "X", "email": "curta@loja.exemplo", "senha": "123", "cidade": "Natal", "estado": "RN", "csrf": token},
    )
    assert resposta.status_code == 400


def test_cookie_de_sessao_e_httponly_e_samesite(cliente):
    resposta = cliente.get("/")
    cookie = resposta.headers.get("set-cookie", "").lower()
    assert "httponly" in cookie
    assert "samesite=lax" in cookie


def test_cabecalhos_de_seguranca(cliente):
    resposta = cliente.get("/")
    assert resposta.headers["x-content-type-options"] == "nosniff"
    assert resposta.headers["x-frame-options"] == "DENY"
    assert "default-src 'self'" in resposta.headers["content-security-policy"]


def test_saude_verifica_o_banco(cliente):
    resposta = cliente.get("/saude")
    assert resposta.status_code == 200
    assert resposta.json() == {"status": "ok"}


def test_cookie_seguro_quando_atras_do_https():
    from fastapi.testclient import TestClient

    from loja.principal import criar_app

    aplicacao = criar_app("sqlite+pysqlite:///:memory:", "chave-de-teste-com-tamanho-suficiente", cookie_seguro=True)
    resposta = TestClient(aplicacao, base_url="https://testserver").get("/")
    assert "secure" in resposta.headers.get("set-cookie", "").lower()


def test_cookie_seguro_e_o_padrao_do_ambiente(monkeypatch):
    from loja import config

    monkeypatch.delenv("LOJA_COOKIE_SEGURO", raising=False)
    assert config.cookie_seguro() is True
    monkeypatch.setenv("LOJA_COOKIE_SEGURO", "0")
    assert config.cookie_seguro() is False
