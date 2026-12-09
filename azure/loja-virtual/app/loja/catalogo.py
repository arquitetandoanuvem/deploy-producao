from decimal import Decimal

CATEGORIAS = [
    {"slug": "conjuntos", "nome": "Conjuntos de panelas", "descricao": "Jogos completos para montar ou renovar a cozinha."},
    {"slug": "panelas-de-pressao", "nome": "Panelas de pressão", "descricao": "Cozimento rápido com válvulas de segurança."},
    {"slug": "cacarolas", "nome": "Caçarolas", "descricao": "Para ensopados, arroz e molhos do dia a dia."},
    {"slug": "caldeiroes", "nome": "Caldeirões", "descricao": "Grande capacidade para sopas, massas e festas."},
    {"slug": "frigideiras", "nome": "Frigideiras", "descricao": "Para fritar, grelhar e saltear."},
    {"slug": "pipoqueiras", "nome": "Pipoqueiras", "descricao": "Pipoca estourada por igual, com manivela."},
    {"slug": "linha-inducao", "nome": "Linha para indução", "descricao": "Fundo triplo que funciona em fogão de indução."},
    {"slug": "acessorios", "nome": "Acessórios", "descricao": "Chaleiras, leiteiras, escorredores e utensílios."},
]

ACABAMENTOS = {
    "Polido": "#c9ced3",
    "Vermelho": "#b8463b",
    "Grafite": "#4a4f55",
    "Cobre": "#b87333",
    "Azul": "#3d6a9e",
}

_MODELOS = [
    ("conjuntos", "conjunto", "Conjunto de panelas 5 peças", "5 peças", "16 a 24 cm", "4,2 kg", "449.90", ["Polido", "Vermelho", "Grafite"]),
    ("conjuntos", "conjunto", "Conjunto de panelas 7 peças", "7 peças", "14 a 28 cm", "6,1 kg", "629.90", ["Polido", "Cobre"]),
    ("conjuntos", "conjunto", "Conjunto antiaderente 4 peças", "4 peças", "18 a 24 cm", "3,4 kg", "389.90", ["Grafite", "Azul"]),
    ("panelas-de-pressao", "pressao", "Panela de pressão 4,5 litros", "4,5 L", "22 cm", "1,9 kg", "189.90", ["Polido", "Vermelho", "Grafite"]),
    ("panelas-de-pressao", "pressao", "Panela de pressão 7 litros", "7 L", "24 cm", "2,4 kg", "239.90", ["Polido", "Azul"]),
    ("panelas-de-pressao", "pressao", "Panela de pressão 10 litros", "10 L", "26 cm", "3,1 kg", "319.90", ["Polido", "Cobre"]),
    ("cacarolas", "cacarola", "Caçarola 18 cm", "2,2 L", "18 cm", "0,8 kg", "79.90", ["Polido", "Vermelho"]),
    ("cacarolas", "cacarola", "Caçarola 22 cm", "3,5 L", "22 cm", "1,1 kg", "99.90", ["Polido", "Grafite"]),
    ("cacarolas", "cacarola", "Caçarola funda 26 cm", "5,8 L", "26 cm", "1,5 kg", "139.90", ["Polido", "Cobre"]),
    ("caldeiroes", "caldeirao", "Caldeirão 8 litros", "8 L", "26 cm", "1,6 kg", "159.90", ["Polido", "Grafite"]),
    ("caldeiroes", "caldeirao", "Caldeirão 12 litros", "12 L", "30 cm", "2,2 kg", "209.90", ["Polido", "Vermelho"]),
    ("caldeiroes", "caldeirao", "Caldeirão 20 litros", "20 L", "34 cm", "3,0 kg", "289.90", ["Polido"]),
    ("frigideiras", "frigideira", "Frigideira 20 cm", "0,9 L", "20 cm", "0,6 kg", "69.90", ["Polido", "Vermelho", "Grafite"]),
    ("frigideiras", "frigideira", "Frigideira 24 cm", "1,4 L", "24 cm", "0,8 kg", "89.90", ["Grafite", "Azul"]),
    ("frigideiras", "frigideira", "Frigideira funda 28 cm", "2,6 L", "28 cm", "1,1 kg", "119.90", ["Grafite", "Cobre"]),
    ("pipoqueiras", "pipoqueira", "Pipoqueira com manivela 3,5 litros", "3,5 L", "22 cm", "1,0 kg", "99.90", ["Polido", "Vermelho", "Azul"]),
    ("pipoqueiras", "pipoqueira", "Pipoqueira com manivela 6 litros", "6 L", "26 cm", "1,3 kg", "129.90", ["Polido", "Grafite"]),
    ("linha-inducao", "cacarola", "Caçarola para indução 20 cm", "2,8 L", "20 cm", "1,2 kg", "149.90", ["Polido", "Grafite"]),
    ("linha-inducao", "frigideira", "Frigideira para indução 26 cm", "1,8 L", "26 cm", "1,3 kg", "159.90", ["Grafite", "Cobre"]),
    ("linha-inducao", "caldeirao", "Caldeirão para indução 10 litros", "10 L", "28 cm", "2,6 kg", "279.90", ["Polido"]),
    ("panelas-de-pressao", "pressao", "Panela de pressão 3 litros", "3 L", "20 cm", "1,5 kg", "159.90", ["Polido", "Vermelho"]),
    ("cacarolas", "cacarola", "Caçarola rasa 28 cm", "4,5 L", "28 cm", "1,4 kg", "129.90", ["Polido", "Grafite", "Azul"]),
    ("caldeiroes", "caldeirao", "Caldeirão 30 litros", "30 L", "40 cm", "4,1 kg", "389.90", ["Polido"]),
    ("frigideiras", "frigideira", "Frigideira wok 30 cm", "3,5 L", "30 cm", "1,2 kg", "139.90", ["Grafite", "Vermelho", "Cobre"]),
    ("acessorios", "leiteira", "Fervedor 1 litro", "1 L", "12 cm", "0,3 kg", "44.90", ["Polido", "Azul"]),
    ("acessorios", "chaleira", "Chaleira 2 litros", "2 L", "17 cm", "0,7 kg", "89.90", ["Polido", "Vermelho", "Azul"]),
    ("acessorios", "leiteira", "Leiteira 1,5 litro", "1,5 L", "14 cm", "0,4 kg", "59.90", ["Polido", "Vermelho"]),
    ("acessorios", "escorredor", "Escorredor de massa 24 cm", "-", "24 cm", "0,5 kg", "54.90", ["Polido", "Grafite"]),
    ("acessorios", "assadeira", "Assadeira retangular 35 cm", "-", "35 x 24 cm", "0,7 kg", "64.90", ["Polido", "Grafite"]),
]

_TEXTOS = {
    "conjunto": "Jogo de alumínio grosso com tampas e cabos que não esquentam, pensado para o uso diário.",
    "pressao": "Corpo em alumínio com fechamento externo, válvula de segurança e pino indicador de pressão.",
    "cacarola": "Alumínio de boa espessura, que espalha o calor por igual, com tampa e duas alças.",
    "caldeirao": "Paredes altas e fundo reforçado para grandes quantidades, com tampa e alças firmes.",
    "frigideira": "Fundo plano e cabo ergonômico, para fritar, grelhar e saltear com pouco óleo.",
    "pipoqueira": "Manivela com pás que mexem o milho o tempo todo, para a pipoca não queimar.",
    "chaleira": "Bico longo para servir sem respingar e alça que fica fria.",
    "leiteira": "Bico lateral para servir leite, chás e caldas sem derramar.",
    "escorredor": "Furos distribuídos e base estável para escorrer massas e legumes.",
    "assadeira": "Bordas retas para bolos, tortas e assados, fácil de lavar.",
}


def _slug(texto: str) -> str:
    trocas = str.maketrans("áàâãéêíóôõúçÁÀÂÃÉÊÍÓÔÕÚÇ,", "aaaaeeiooouc" "AAAAEEIOOOUC" " ")
    limpo = texto.translate(trocas).lower()
    return "-".join(parte for parte in "".join(c if c.isalnum() else " " for c in limpo).split())


def produtos() -> list[dict]:
    lista = []
    for indice_modelo, (categoria, tipo, nome, capacidade, medidas, peso, preco, acabamentos) in enumerate(_MODELOS):
        for indice_acabamento, acabamento in enumerate(acabamentos):
            nome_completo = f"{nome} {acabamento.lower()}"
            preco_base = Decimal(preco) + Decimal(10 * indice_acabamento)
            promocional = (preco_base * Decimal("0.85")).quantize(Decimal("0.01")) if (indice_modelo + indice_acabamento) % 5 == 0 else None
            lista.append(
                {
                    "slug": _slug(nome_completo),
                    "nome": nome_completo[0].upper() + nome_completo[1:],
                    "categoria": categoria,
                    "tipo": tipo,
                    "cor": ACABAMENTOS[acabamento],
                    "acabamento": acabamento,
                    "capacidade": capacidade,
                    "medidas": medidas,
                    "peso": peso,
                    "preco": preco_base,
                    "preco_promocional": promocional,
                    "estoque": 20 + (indice_modelo * 7 + indice_acabamento * 13) % 80,
                    "destaque": (indice_modelo + 2 * indice_acabamento) % 6 == 0,
                    "descricao": f"{_TEXTOS[tipo]} Acabamento {acabamento.lower()}. Produto fictício da loja de demonstração.",
                }
            )
    return lista
