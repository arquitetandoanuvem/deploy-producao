import httpx
from sqlalchemy import func, select

from loja import carga
from loja.modelos import Cliente, Pedido

RESPOSTA_RANDOMUSER = {
    "results": [
        {
            "name": {"first": "Ana", "last": "Souza"},
            "email": "ana.souza@example.com",
            "location": {"city": "Recife", "state": "Pernambuco"},
        },
        {
            "name": {"first": "Bruno", "last": "Lima"},
            "email": "bruno.lima@example.com",
            "location": {"city": "Curitiba", "state": "Paraná"},
        },
    ]
}


def test_gera_clientes_locais_com_emails_unicos():
    clientes = carga.gerar_clientes_locais(300, semente=7)
    assert len(clientes) == 300
    assert len({c["email"] for c in clientes}) == 300


def test_converte_resposta_da_randomuser():
    clientes = carga.converter_randomuser(RESPOSTA_RANDOMUSER)
    assert clientes[0] == {"nome": "Ana Souza", "email": "ana.souza@example.com", "cidade": "Recife", "estado": "Pernambuco"}


def test_usa_gerador_local_quando_a_api_falha(monkeypatch):
    def falha(*args, **kwargs):
        raise httpx.ConnectError("sem rede")

    monkeypatch.setattr(carga.httpx, "get", falha)
    clientes, origem = carga.buscar_clientes(50)
    assert origem == "gerador local"
    assert len(clientes) == 50


def test_senhas_ficam_so_como_hash_argon2id(app):
    with app.state.sessoes() as sessao:
        hashes = sessao.scalars(select(Cliente.senha_hash)).all()
    assert len(hashes) == 21
    assert all(h.startswith("$argon2id$") for h in hashes)
    assert not hasattr(Cliente, "senha")


def test_carga_cria_pedidos_historicos(app):
    with app.state.sessoes() as sessao:
        assert sessao.scalar(select(func.count(Pedido.id))) == 10


def test_carga_nao_repete_se_a_base_ja_tem_clientes(app):
    with app.state.sessoes() as sessao:
        resultado = carga.popular(sessao, clientes=carga.gerar_clientes_locais(5, semente=2), contas_demo=[], quantidade_pedidos=3, semente=2)
        assert resultado is False
        assert sessao.scalar(select(func.count(Cliente.id))) == 21
