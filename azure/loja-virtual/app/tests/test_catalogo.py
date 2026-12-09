from loja import catalogo, ilustracoes


def test_catalogo_tem_8_categorias():
    assert len(catalogo.CATEGORIAS) == 8


def test_catalogo_tem_cerca_de_60_produtos_com_dados_completos():
    produtos = catalogo.produtos()
    assert 55 <= len(produtos) <= 70
    slugs = {c["slug"] for c in catalogo.CATEGORIAS}
    for produto in produtos:
        assert produto["categoria"] in slugs
        assert produto["preco"] > 0
        assert produto["nome"] and produto["descricao"]


def test_catalogo_e_deterministico():
    assert catalogo.produtos() == catalogo.produtos()


def test_ilustracao_e_svg_sem_referencia_externa():
    svg = ilustracoes.svg_produto("frigideira", "#b0b7bf")
    assert svg.startswith("<svg")
    assert "http://www.w3.org/2000/svg" in svg
    assert "href" not in svg
