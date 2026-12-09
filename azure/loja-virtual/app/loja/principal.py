import re
import secrets
from decimal import Decimal
from pathlib import Path

from fastapi import Depends, FastAPI, Form, HTTPException, Request
from fastapi.responses import HTMLResponse, JSONResponse, RedirectResponse, Response
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
from sqlalchemy import or_, select, text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, selectinload
from starlette.middleware.sessions import SessionMiddleware

from loja import config, ilustracoes, seguranca
from loja.banco import criar_motor, criar_sessoes
from loja.frete import FRETE_GRATIS_ACIMA, calcular_frete
from loja.instancia import identificacao
from loja.modelos import Base, Categoria, Cliente, ItemPedido, Pedido, Produto

PASTA = Path(__file__).parent
EMAIL_VALIDO = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
TAMANHO_MINIMO_SENHA = 10
CABECALHOS_SEGURANCA = {
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "same-origin",
    "Content-Security-Policy": "default-src 'self'; img-src 'self' data:; style-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
}


def moeda(valor) -> str:
    texto = f"{Decimal(valor):,.2f}"
    return "R$ " + texto.replace(",", "_").replace(".", ",").replace("_", ".")


def destino_seguro(proximo: str | None) -> str:
    if proximo and proximo.startswith("/") and not proximo.startswith("//") and "\\" not in proximo:
        return proximo
    return "/"


def criar_app(url_banco, chave_sessao: str, criar_tabelas: bool = True, cookie_seguro: bool = False) -> FastAPI:
    motor = criar_motor(url_banco)
    if criar_tabelas:
        Base.metadata.create_all(motor)
    sessoes = criar_sessoes(motor)

    app = FastAPI(title="Arquitetando Utilidades", docs_url=None, redoc_url=None, openapi_url=None)
    app.state.motor = motor
    app.state.sessoes = sessoes
    app.add_middleware(SessionMiddleware, secret_key=chave_sessao, session_cookie="loja_sessao", max_age=8 * 3600, same_site="lax", https_only=cookie_seguro)
    app.mount("/static", StaticFiles(directory=PASTA / "static"), name="static")

    modelos = Jinja2Templates(directory=PASTA / "templates")
    modelos.env.globals["instancia"] = identificacao()
    modelos.env.filters["moeda"] = moeda

    @app.middleware("http")
    async def cabecalhos(request: Request, call_next):
        resposta = await call_next(request)
        for nome, valor in CABECALHOS_SEGURANCA.items():
            resposta.headers.setdefault(nome, valor)
        return resposta

    def banco():
        with sessoes() as sessao:
            yield sessao

    def token(request: Request) -> str:
        if "csrf" not in request.session:
            request.session["csrf"] = secrets.token_urlsafe(32)
        return request.session["csrf"]

    async def conferir_csrf(request: Request) -> None:
        formulario = await request.form()
        enviado = str(formulario.get("csrf", ""))
        esperado = request.session.get("csrf", "")
        if not esperado or not secrets.compare_digest(enviado, esperado):
            raise HTTPException(status_code=403, detail="Formulário expirado. Recarregue a página e tente de novo.")

    def carrinho(request: Request) -> dict[str, int]:
        return dict(request.session.get("carrinho", {}))

    def cliente_logado(request: Request, sessao: Session) -> Cliente | None:
        cliente_id = request.session.get("cliente_id")
        return sessao.get(Cliente, cliente_id) if cliente_id else None

    def pagina(request: Request, sessao: Session, nome: str, status_code: int = 200, **contexto) -> HTMLResponse:
        contexto.update(
            csrf=token(request),
            cliente=cliente_logado(request, sessao),
            itens_no_carrinho=sum(carrinho(request).values()),
            categorias=sessao.scalars(select(Categoria).order_by(Categoria.id)).all(),
        )
        return modelos.TemplateResponse(request, nome, contexto, status_code=status_code)

    def linhas_do_carrinho(request: Request, sessao: Session):
        conteudo = carrinho(request)
        if not conteudo:
            return [], Decimal("0")
        produtos = sessao.scalars(select(Produto).where(Produto.id.in_([int(i) for i in conteudo]))).all()
        linhas = [(p, conteudo[str(p.id)], p.preco_final * conteudo[str(p.id)]) for p in produtos]
        return linhas, sum((linha[2] for linha in linhas), Decimal("0"))

    def exigir_login(request: Request, caminho: str):
        if not request.session.get("cliente_id"):
            return RedirectResponse(f"/entrar?proximo={caminho}", status_code=303)
        return None

    def iniciar_sessao(request: Request, cliente: Cliente) -> None:
        conteudo = carrinho(request)
        request.session.clear()
        request.session["carrinho"] = conteudo
        request.session["cliente_id"] = cliente.id
        request.session["csrf"] = secrets.token_urlsafe(32)

    @app.get("/vivo")
    def vivo():
        return {"status": "ok"}

    @app.get("/saude")
    def saude(sessao: Session = Depends(banco)):
        try:
            sessao.execute(text("SELECT 1 FROM produtos LIMIT 1"))
        except SQLAlchemyError:
            return JSONResponse({"status": "indisponivel"}, status_code=503)
        return {"status": "ok"}

    @app.get("/", response_class=HTMLResponse)
    def vitrine(request: Request, sessao: Session = Depends(banco)):
        destaques = sessao.scalars(select(Produto).where(Produto.destaque.is_(True)).order_by(Produto.id).limit(8)).all()
        promocoes = sessao.scalars(select(Produto).where(Produto.preco_promocional.is_not(None)).order_by(Produto.id).limit(4)).all()
        return pagina(request, sessao, "vitrine.html", destaques=destaques, promocoes=promocoes)

    @app.get("/categoria/{slug}", response_class=HTMLResponse)
    def categoria(request: Request, slug: str, ordem: str = "nome", sessao: Session = Depends(banco)):
        atual = sessao.scalars(select(Categoria).where(Categoria.slug == slug)).first()
        if not atual:
            raise HTTPException(status_code=404)
        ordenacao = {"menor-preco": Produto.preco, "maior-preco": Produto.preco.desc()}.get(ordem, Produto.nome)
        produtos = sessao.scalars(select(Produto).where(Produto.categoria_id == atual.id).order_by(ordenacao)).all()
        return pagina(request, sessao, "lista.html", titulo=atual.nome, subtitulo=atual.descricao, produtos=produtos, ordem=ordem, base=f"/categoria/{slug}")

    @app.get("/busca", response_class=HTMLResponse)
    def busca(request: Request, q: str = "", sessao: Session = Depends(banco)):
        termo = q.strip()[:60]
        produtos = []
        if termo:
            padrao = f"%{termo}%"
            produtos = sessao.scalars(select(Produto).where(or_(Produto.nome.ilike(padrao), Produto.descricao.ilike(padrao))).order_by(Produto.nome)).all()
        return pagina(request, sessao, "lista.html", titulo=f"Busca: {termo}" if termo else "Busca", subtitulo=f"{len(produtos)} produto(s) encontrado(s)", produtos=produtos, termo=termo, ordem=None, base=None)

    @app.get("/produto/{produto_id}", response_class=HTMLResponse)
    def produto(request: Request, produto_id: int, sessao: Session = Depends(banco)):
        item = sessao.get(Produto, produto_id)
        if not item:
            raise HTTPException(status_code=404)
        return pagina(request, sessao, "produto.html", produto=item)

    @app.get("/ilustracao/{produto_id}.svg")
    def ilustracao(produto_id: int, sessao: Session = Depends(banco)):
        item = sessao.get(Produto, produto_id)
        if not item:
            raise HTTPException(status_code=404)
        return Response(ilustracoes.svg_produto(item.tipo, item.cor), media_type="image/svg+xml", headers={"Cache-Control": "public, max-age=86400"})

    @app.get("/carrinho", response_class=HTMLResponse)
    def ver_carrinho(request: Request, sessao: Session = Depends(banco)):
        linhas, subtotal = linhas_do_carrinho(request, sessao)
        return pagina(request, sessao, "carrinho.html", linhas=linhas, subtotal=subtotal, frete_gratis=FRETE_GRATIS_ACIMA)

    @app.post("/carrinho/adicionar", dependencies=[Depends(conferir_csrf)])
    def adicionar(request: Request, produto_id: int = Form(...), quantidade: int = Form(1), sessao: Session = Depends(banco)):
        if not sessao.get(Produto, produto_id):
            raise HTTPException(status_code=404)
        conteudo = carrinho(request)
        conteudo[str(produto_id)] = max(1, min(20, conteudo.get(str(produto_id), 0) + quantidade))
        request.session["carrinho"] = conteudo
        return RedirectResponse("/carrinho", status_code=303)

    @app.post("/carrinho/atualizar", dependencies=[Depends(conferir_csrf)])
    def atualizar(request: Request, produto_id: int = Form(...), quantidade: int = Form(...)):
        conteudo = carrinho(request)
        if quantidade <= 0:
            conteudo.pop(str(produto_id), None)
        else:
            conteudo[str(produto_id)] = min(20, quantidade)
        request.session["carrinho"] = conteudo
        return RedirectResponse("/carrinho", status_code=303)

    @app.get("/entrar", response_class=HTMLResponse)
    def tela_entrar(request: Request, proximo: str = "/", sessao: Session = Depends(banco)):
        return pagina(request, sessao, "entrar.html", proximo=destino_seguro(proximo), erro=None)

    @app.post("/entrar", dependencies=[Depends(conferir_csrf)])
    def entrar(request: Request, email: str = Form(...), senha: str = Form(...), proximo: str = Form("/"), sessao: Session = Depends(banco)):
        cliente = sessao.scalars(select(Cliente).where(Cliente.email == email.strip().lower())).first()
        if not cliente:
            seguranca.gastar_tempo_de_verificacao(senha)
        if not cliente or not seguranca.verificar_senha(cliente.senha_hash, senha):
            return pagina(request, sessao, "entrar.html", status_code=401, proximo=destino_seguro(proximo), erro="E-mail ou senha inválidos.")
        if seguranca.precisa_refazer_hash(cliente.senha_hash):
            cliente.senha_hash = seguranca.gerar_hash(senha)
            sessao.commit()
        iniciar_sessao(request, cliente)
        return RedirectResponse(destino_seguro(proximo), status_code=303)

    @app.post("/sair", dependencies=[Depends(conferir_csrf)])
    def sair(request: Request):
        request.session.clear()
        return RedirectResponse("/", status_code=303)

    @app.get("/cadastro", response_class=HTMLResponse)
    def tela_cadastro(request: Request, proximo: str = "/", sessao: Session = Depends(banco)):
        return pagina(request, sessao, "cadastro.html", proximo=destino_seguro(proximo), erro=None)

    @app.post("/cadastro", dependencies=[Depends(conferir_csrf)])
    def cadastrar(
        request: Request,
        nome: str = Form(...),
        email: str = Form(...),
        senha: str = Form(...),
        cidade: str = Form(...),
        estado: str = Form(...),
        proximo: str = Form("/"),
        sessao: Session = Depends(banco),
    ):
        email = email.strip().lower()
        erro = None
        if not EMAIL_VALIDO.match(email):
            erro = "Informe um e-mail válido."
        elif len(senha) < TAMANHO_MINIMO_SENHA:
            erro = f"A senha precisa ter pelo menos {TAMANHO_MINIMO_SENHA} caracteres."
        elif sessao.scalars(select(Cliente.id).where(Cliente.email == email)).first():
            erro = "Este e-mail já está cadastrado."
        if erro:
            return pagina(request, sessao, "cadastro.html", status_code=400, proximo=destino_seguro(proximo), erro=erro)
        cliente = Cliente(nome=nome.strip()[:120], email=email, senha_hash=seguranca.gerar_hash(senha), cidade=cidade.strip()[:80], estado=estado.strip()[:40])
        sessao.add(cliente)
        sessao.commit()
        iniciar_sessao(request, cliente)
        return RedirectResponse(destino_seguro(proximo), status_code=303)

    @app.get("/finalizar", response_class=HTMLResponse)
    def tela_finalizar(request: Request, sessao: Session = Depends(banco)):
        if desvio := exigir_login(request, "/finalizar"):
            return desvio
        linhas, subtotal = linhas_do_carrinho(request, sessao)
        if not linhas:
            return RedirectResponse("/carrinho", status_code=303)
        cliente = cliente_logado(request, sessao)
        frete = calcular_frete(cliente.estado, subtotal)
        return pagina(request, sessao, "finalizar.html", linhas=linhas, subtotal=subtotal, frete=frete, total=subtotal + frete)

    @app.post("/finalizar", dependencies=[Depends(conferir_csrf)])
    def finalizar(request: Request, sessao: Session = Depends(banco)):
        if desvio := exigir_login(request, "/finalizar"):
            return desvio
        linhas, subtotal = linhas_do_carrinho(request, sessao)
        if not linhas:
            return RedirectResponse("/carrinho", status_code=303)
        cliente = cliente_logado(request, sessao)
        for item, quantidade, _ in linhas:
            if item.estoque < quantidade:
                raise HTTPException(status_code=409, detail=f"Estoque insuficiente de {item.nome}.")
            item.estoque -= quantidade
        frete = calcular_frete(cliente.estado, subtotal)
        pedido = Pedido(
            cliente=cliente,
            frete=frete,
            total=subtotal + frete,
            status="pago (simulado)",
            itens=[ItemPedido(produto=item, quantidade=quantidade, preco_unitario=item.preco_final) for item, quantidade, _ in linhas],
        )
        sessao.add(pedido)
        sessao.commit()
        request.session["carrinho"] = {}
        return RedirectResponse(f"/pedido/{pedido.id}", status_code=303)

    @app.get("/pedido/{pedido_id}", response_class=HTMLResponse)
    def ver_pedido(request: Request, pedido_id: int, sessao: Session = Depends(banco)):
        if desvio := exigir_login(request, f"/pedido/{pedido_id}"):
            return desvio
        pedido = sessao.scalars(
            select(Pedido).options(selectinload(Pedido.itens).selectinload(ItemPedido.produto)).where(Pedido.id == pedido_id, Pedido.cliente_id == request.session["cliente_id"])
        ).first()
        if not pedido:
            raise HTTPException(status_code=404)
        return pagina(request, sessao, "pedido.html", pedido=pedido)

    @app.get("/conta", response_class=HTMLResponse)
    def conta(request: Request, sessao: Session = Depends(banco)):
        if desvio := exigir_login(request, "/conta"):
            return desvio
        pedidos = sessao.scalars(select(Pedido).where(Pedido.cliente_id == request.session["cliente_id"]).order_by(Pedido.id.desc()).limit(20)).all()
        return pagina(request, sessao, "conta.html", pedidos=pedidos)

    @app.exception_handler(HTTPException)
    async def erro_http(request: Request, erro: HTTPException):
        mensagens = {404: "Página não encontrada.", 403: erro.detail, 409: erro.detail}
        with sessoes() as sessao:
            return pagina(request, sessao, "erro.html", status_code=erro.status_code, mensagem=mensagens.get(erro.status_code, "Algo deu errado."))

    return app


def app_do_ambiente() -> FastAPI:
    return criar_app(config.url_banco(), config.chave_sessao(), criar_tabelas=False, cookie_seguro=config.cookie_seguro())
