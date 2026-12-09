import socket

from fastapi.testclient import TestClient

from loja import instancia
from loja.principal import criar_app


def test_identificacao_vem_do_downward_api(monkeypatch):
    monkeypatch.setenv("LOJA_POD_NOME", "loja-7c9f8d-abcde")
    monkeypatch.setenv("LOJA_POD_ID", "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0")
    monkeypatch.setenv("LOJA_NO", "aks-sistema-000000")
    assert instancia.identificacao() == {
        "nome": "loja-7c9f8d-abcde",
        "id": "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0",
        "no": "aks-sistema-000000",
    }


def test_sem_downward_api_usa_o_hostname(monkeypatch):
    for variavel in ("LOJA_POD_NOME", "LOJA_POD_ID", "LOJA_NO"):
        monkeypatch.delenv(variavel, raising=False)
    dados = instancia.identificacao()
    assert dados["nome"] == socket.gethostname()
    assert dados["id"] == "-"
    assert dados["no"] == "-"


def test_rodape_mostra_nome_e_id_do_conteiner(monkeypatch):
    monkeypatch.setenv("LOJA_POD_NOME", "loja-7c9f8d-abcde")
    monkeypatch.setenv("LOJA_POD_ID", "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0")
    monkeypatch.setenv("LOJA_NO", "aks-sistema-000000")
    app = criar_app("sqlite+pysqlite:///:memory:", "chave-de-teste-com-tamanho-suficiente")
    pagina = TestClient(app).get("/").text
    assert "loja-7c9f8d-abcde" in pagina
    assert "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0" in pagina
    assert "aks-sistema-000000" in pagina
