import os
import random
import secrets
import sys
import unicodedata
from decimal import Decimal

import httpx
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from loja import catalogo, config, seguranca
from loja.banco import criar_motor, criar_sessoes
from loja.frete import calcular_frete
from loja.modelos import Base, Categoria, Cliente, ItemPedido, Pedido, Produto

URL_RANDOMUSER = "https://randomuser.me/api/"

_NOMES = ["Ana", "Bruno", "Carla", "Diego", "Eduarda", "Felipe", "Gabriela", "Heitor", "Isabela", "João", "Larissa", "Marcos", "Natália", "Otávio", "Paula", "Rafael", "Sofia", "Thiago", "Vitória", "Yuri"]
_SOBRENOMES = ["Almeida", "Barbosa", "Cardoso", "Dias", "Esteves", "Ferreira", "Gomes", "Lima", "Martins", "Nogueira", "Oliveira", "Pereira", "Queiroz", "Ribeiro", "Santos", "Teixeira", "Vieira"]
_CIDADES = [
    ("São Paulo", "São Paulo"),
    ("Campinas", "São Paulo"),
    ("Rio de Janeiro", "Rio de Janeiro"),
    ("Belo Horizonte", "Minas Gerais"),
    ("Curitiba", "Paraná"),
    ("Porto Alegre", "Rio Grande do Sul"),
    ("Florianópolis", "Santa Catarina"),
    ("Salvador", "Bahia"),
    ("Recife", "Pernambuco"),
    ("Fortaleza", "Ceará"),
    ("Goiânia", "Goiás"),
    ("Belém", "Pará"),
    ("Manaus", "Amazonas"),
]


def _sem_acento(texto: str) -> str:
    return unicodedata.normalize("NFKD", texto).encode("ascii", "ignore").decode().lower()


def gerar_clientes_locais(quantidade: int, semente: int | None = None) -> list[dict]:
    sorteio = random.Random(semente)
    clientes = []
    for numero in range(1, quantidade + 1):
        nome = sorteio.choice(_NOMES)
        sobrenome = sorteio.choice(_SOBRENOMES)
        cidade, estado = sorteio.choice(_CIDADES)
        clientes.append(
            {
                "nome": f"{nome} {sobrenome}",
                "email": f"{_sem_acento(nome)}.{_sem_acento(sobrenome)}.{numero}@exemplo.com.br",
                "cidade": cidade,
                "estado": estado,
            }
        )
    return clientes


def converter_randomuser(resposta: dict) -> list[dict]:
    return [
        {
            "nome": f"{pessoa['name']['first']} {pessoa['name']['last']}",
            "email": pessoa["email"].lower(),
            "cidade": pessoa["location"]["city"],
            "estado": pessoa["location"]["state"],
        }
        for pessoa in resposta["results"]
    ]


def buscar_clientes(quantidade: int) -> tuple[list[dict], str]:
    try:
        resposta = httpx.get(
            URL_RANDOMUSER,
            params={"results": quantidade, "nat": "br", "inc": "name,email,location", "noinfo": ""},
            timeout=30,
        )
        resposta.raise_for_status()
        recebidos = converter_randomuser(resposta.json())
    except (httpx.HTTPError, ValueError, KeyError, TypeError):
        return gerar_clientes_locais(quantidade), "gerador local"

    unicos = list({c["email"]: c for c in recebidos}.values())
    if len(unicos) < quantidade:
        unicos.extend(gerar_clientes_locais(quantidade - len(unicos)))
    return unicos[:quantidade], URL_RANDOMUSER


def _criar_catalogo(sessao: Session) -> None:
    if sessao.scalar(select(func.count(Produto.id))):
        return
    categorias = {}
    for dados in catalogo.CATEGORIAS:
        categoria = Categoria(**dados)
        sessao.add(categoria)
        categorias[dados["slug"]] = categoria
    for dados in catalogo.produtos():
        campos = {chave: valor for chave, valor in dados.items() if chave != "categoria"}
        sessao.add(Produto(categoria=categorias[dados["categoria"]], **campos))
    sessao.flush()


def _criar_pedidos(sessao: Session, clientes: list[Cliente], quantidade: int, sorteio: random.Random) -> None:
    produtos = sessao.scalars(select(Produto)).all()
    for _ in range(quantidade):
        cliente = sorteio.choice(clientes)
        escolhidos = sorteio.sample(produtos, k=sorteio.randint(1, 3))
        itens = [ItemPedido(produto=p, quantidade=sorteio.randint(1, 2), preco_unitario=p.preco_final) for p in escolhidos]
        subtotal = sum((item.preco_unitario * item.quantidade for item in itens), Decimal("0"))
        frete = calcular_frete(cliente.estado, subtotal)
        sessao.add(Pedido(cliente=cliente, itens=itens, frete=frete, total=subtotal + frete, status="entregue"))


def popular(sessao: Session, clientes: list[dict], contas_demo: list[tuple[str, str]], quantidade_pedidos: int, semente: int | None = None) -> bool:
    _criar_catalogo(sessao)
    if sessao.scalar(select(func.count(Cliente.id))):
        sessao.commit()
        return False

    sorteio = random.Random(semente)
    registros = []
    for dados in clientes:
        registros.append(Cliente(senha_hash=seguranca.gerar_hash(secrets.token_urlsafe(18)), **dados))
    for numero, (email, senha) in enumerate(contas_demo, start=1):
        cidade, estado = _CIDADES[numero % len(_CIDADES)]
        registros.append(Cliente(nome=f"Cliente Demonstração {numero}", email=email.lower(), senha_hash=seguranca.gerar_hash(senha), cidade=cidade, estado=estado))
    sessao.add_all(registros)
    sessao.flush()
    if registros and quantidade_pedidos:
        _criar_pedidos(sessao, registros, quantidade_pedidos, sorteio)
    sessao.commit()
    return True


def _contas_demo_do_ambiente() -> list[tuple[str, str]]:
    contas = []
    for par in filter(None, os.environ.get("LOJA_CONTAS_DEMO", "").split(";")):
        email, _, senha = par.partition(":")
        if email and len(senha) >= 10:
            contas.append((email.strip(), senha))
    return contas


def main() -> int:
    motor = criar_motor(config.url_banco())
    Base.metadata.create_all(motor)
    sessoes = criar_sessoes(motor)
    quantidade = int(os.environ.get("LOJA_QUANTIDADE_CLIENTES", "1000"))
    with sessoes() as sessao:
        if sessao.scalar(select(func.count(Cliente.id))):
            print("A base ja tem clientes; nada a fazer.")
            return 0
        clientes, origem = buscar_clientes(quantidade)
        print(f"{len(clientes)} clientes obtidos de {origem}.")
        popular(sessao, clientes, _contas_demo_do_ambiente(), int(os.environ.get("LOJA_QUANTIDADE_PEDIDOS", "2000")))
        total = sessao.scalar(select(func.count(Cliente.id)))
        pedidos = sessao.scalar(select(func.count(Pedido.id)))
    print(f"Carga concluida: {total} clientes e {pedidos} pedidos. Senhas guardadas so como hash Argon2id.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
