import pytest

from loja import config


@pytest.fixture()
def ambiente_banco(monkeypatch):
    monkeypatch.delenv("LOJA_BANCO_URL", raising=False)
    monkeypatch.setenv("LOJA_BANCO_HOST", "psql.exemplo")
    monkeypatch.setenv("LOJA_BANCO_USUARIO", "lojaadmin")
    monkeypatch.setenv("LOJA_BANCO_NOME", "loja")


def test_senha_do_banco_vem_do_key_vault_pela_workload_identity(ambiente_banco, monkeypatch):
    lidos = []

    def ler_segredo(url_cofre, nome):
        lidos.append((url_cofre, nome))
        return "senha-do-cofre"

    monkeypatch.delenv("LOJA_BANCO_SENHA", raising=False)
    monkeypatch.setenv("LOJA_KEY_VAULT_URL", "https://kv-exemplo.vault.azure.net/")
    monkeypatch.setattr(config, "ler_segredo", ler_segredo)
    url = config.url_banco()
    assert lidos == [("https://kv-exemplo.vault.azure.net/", "senha-banco")]
    assert url.password == "senha-do-cofre"
    assert url.query["sslmode"] == "require"


def test_sem_senha_e_sem_key_vault_a_aplicacao_nao_sobe(ambiente_banco, monkeypatch):
    monkeypatch.delenv("LOJA_BANCO_SENHA", raising=False)
    monkeypatch.delenv("LOJA_KEY_VAULT_URL", raising=False)
    with pytest.raises(RuntimeError):
        config.url_banco()


def test_leitura_do_key_vault_usa_a_credencial_da_workload_identity(monkeypatch):
    usados = {}

    class Credencial:
        pass

    class Cliente:
        def __init__(self, vault_url, credential):
            usados["url"] = vault_url
            usados["credencial"] = credential

        def get_secret(self, nome):
            usados["nome"] = nome
            return type("Segredo", (), {"value": "valor"})()

    monkeypatch.setattr(config, "_credencial", lambda: Credencial())
    monkeypatch.setattr(config, "_cliente_segredos", Cliente)
    assert config.ler_segredo("https://kv.vault.azure.net/", "senha-banco") == "valor"
    assert usados["nome"] == "senha-banco"
    assert isinstance(usados["credencial"], Credencial)


def test_senha_do_banco_vem_do_secrets_manager_pelo_pod_identity(ambiente_banco, monkeypatch):
    lidos = []

    def ler_segredo_aws(arn):
        lidos.append(arn)
        return '{"username": "lojaadmin", "password": "senha-do-secrets-manager"}'

    monkeypatch.delenv("LOJA_BANCO_SENHA", raising=False)
    monkeypatch.delenv("LOJA_KEY_VAULT_URL", raising=False)
    monkeypatch.setenv("LOJA_SEGREDO_AWS", "arn:aws:secretsmanager:sa-east-1:111122223333:secret:rds!cluster-abc")
    monkeypatch.setattr(config, "ler_segredo_aws", ler_segredo_aws)
    url = config.url_banco()
    assert lidos == ["arn:aws:secretsmanager:sa-east-1:111122223333:secret:rds!cluster-abc"]
    assert url.password == "senha-do-secrets-manager"
    assert url.query["sslmode"] == "require"


def test_leitura_do_secrets_manager_usa_a_cadeia_padrao_de_credenciais(monkeypatch):
    usados = {}

    class Cliente:
        def get_secret_value(self, SecretId):
            usados["arn"] = SecretId
            return {"SecretString": '{"password": "x"}'}

    def cliente(servico, region_name=None):
        usados["servico"] = servico
        usados["regiao"] = region_name
        return Cliente()

    monkeypatch.setenv("AWS_REGION", "sa-east-1")
    monkeypatch.setattr(config, "_cliente_aws", cliente)
    assert config.ler_segredo_aws("arn:segredo") == '{"password": "x"}'
    assert usados == {"servico": "secretsmanager", "regiao": "sa-east-1", "arn": "arn:segredo"}
