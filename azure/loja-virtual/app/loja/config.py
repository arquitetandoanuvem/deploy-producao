import json
import os

from sqlalchemy.engine import URL

SEGREDO_SENHA_BANCO = "senha-banco"


def _credencial():
    from azure.identity import WorkloadIdentityCredential

    return WorkloadIdentityCredential()


def _cliente_segredos(vault_url, credential):
    from azure.keyvault.secrets import SecretClient

    return SecretClient(vault_url=vault_url, credential=credential)


def ler_segredo(url_cofre: str, nome: str) -> str:
    return _cliente_segredos(url_cofre, _credencial()).get_secret(nome).value


def _cliente_aws(servico, region_name=None):
    import boto3

    return boto3.client(servico, region_name=region_name)


def ler_segredo_aws(arn: str) -> str:
    regiao = os.environ.get("AWS_REGION") or os.environ.get("AWS_DEFAULT_REGION")
    resposta = _cliente_aws("secretsmanager", region_name=regiao).get_secret_value(SecretId=arn)
    return resposta["SecretString"]


def senha_banco() -> str:
    if os.environ.get("LOJA_BANCO_SENHA"):
        return os.environ["LOJA_BANCO_SENHA"]
    if os.environ.get("LOJA_KEY_VAULT_URL"):
        return ler_segredo(os.environ["LOJA_KEY_VAULT_URL"], SEGREDO_SENHA_BANCO)
    if os.environ.get("LOJA_SEGREDO_AWS"):
        return json.loads(ler_segredo_aws(os.environ["LOJA_SEGREDO_AWS"]))["password"]
    raise RuntimeError("Informe LOJA_KEY_VAULT_URL (Azure), LOJA_SEGREDO_AWS (AWS) ou LOJA_BANCO_SENHA.")


def url_banco() -> str | URL:
    if os.environ.get("LOJA_BANCO_URL"):
        return os.environ["LOJA_BANCO_URL"]
    return URL.create(
        "postgresql+psycopg",
        username=os.environ["LOJA_BANCO_USUARIO"],
        password=senha_banco(),
        host=os.environ["LOJA_BANCO_HOST"],
        port=5432,
        database=os.environ.get("LOJA_BANCO_NOME", "loja"),
        query={"sslmode": "require"},
    )


def chave_sessao() -> str:
    chave = os.environ["LOJA_CHAVE_SESSAO"]
    if len(chave) < 32:
        raise RuntimeError("LOJA_CHAVE_SESSAO precisa ter pelo menos 32 caracteres.")
    return chave


def cookie_seguro() -> bool:
    return os.environ.get("LOJA_COOKIE_SEGURO", "1") != "0"
