def _escurecer(cor: str, fator: float = 0.7) -> str:
    r, g, b = (int(cor[i : i + 2], 16) for i in (1, 3, 5))
    return "#{:02x}{:02x}{:02x}".format(int(r * fator), int(g * fator), int(b * fator))


def _corpo_panela(cor: str, sombra: str, largura: int, altura: int, topo: int = 70) -> str:
    x = 120 - largura // 2
    return (
        f'<rect x="{x}" y="{topo}" width="{largura}" height="{altura}" rx="10" fill="{cor}" stroke="{sombra}" stroke-width="3"/>'
        f'<ellipse cx="120" cy="{topo}" rx="{largura // 2}" ry="10" fill="{sombra}"/>'
    )


def _tampa(sombra: str, largura: int, topo: int = 70) -> str:
    return (
        f'<path d="M{120 - largura // 2 - 4} {topo - 2} Q120 {topo - 34} {120 + largura // 2 + 4} {topo - 2} Z" fill="{sombra}"/>'
        f'<rect x="110" y="{topo - 34}" width="20" height="10" rx="4" fill="#2b2b2b"/>'
    )


def _alcas(sombra: str, largura: int, y: int = 90) -> str:
    esquerda = 120 - largura // 2
    direita = 120 + largura // 2
    return (
        f'<rect x="{esquerda - 22}" y="{y}" width="24" height="10" rx="5" fill="#2b2b2b"/>'
        f'<rect x="{direita - 2}" y="{y}" width="24" height="10" rx="5" fill="#2b2b2b"/>'
    )


def _desenho(tipo: str, cor: str) -> str:
    sombra = _escurecer(cor)
    if tipo == "frigideira":
        return (
            f'<ellipse cx="100" cy="110" rx="70" ry="22" fill="{sombra}"/>'
            f'<ellipse cx="100" cy="104" rx="66" ry="18" fill="{cor}"/>'
            '<rect x="166" y="98" width="62" height="12" rx="6" fill="#2b2b2b"/>'
        )
    if tipo == "pressao":
        return _corpo_panela(cor, sombra, 120, 70) + _tampa(sombra, 120) + '<rect x="40" y="58" width="160" height="8" rx="4" fill="#2b2b2b"/>' + '<circle cx="120" cy="34" r="6" fill="#2b2b2b"/>'
    if tipo == "caldeirao":
        return _corpo_panela(cor, sombra, 130, 90, 60) + _tampa(sombra, 130, 60) + _alcas(sombra, 130, 80)
    if tipo == "pipoqueira":
        return (
            _corpo_panela(cor, sombra, 120, 60, 80)
            + f'<ellipse cx="120" cy="78" rx="62" ry="12" fill="{sombra}"/>'
            + '<rect x="116" y="40" width="8" height="38" fill="#2b2b2b"/><rect x="116" y="40" width="40" height="8" rx="4" fill="#2b2b2b"/>'
            + '<rect x="180" y="96" width="44" height="10" rx="5" fill="#2b2b2b"/>'
        )
    if tipo == "chaleira":
        return (
            f'<path d="M70 140 Q66 70 120 64 Q174 70 170 140 Z" fill="{cor}" stroke="{sombra}" stroke-width="3"/>'
            f'<path d="M168 110 L206 82 L200 96 L172 124 Z" fill="{sombra}"/>'
            '<path d="M86 66 Q120 20 154 66" fill="none" stroke="#2b2b2b" stroke-width="8"/>'
        )
    if tipo == "leiteira":
        return _corpo_panela(cor, sombra, 80, 70, 80) + f'<path d="M80 80 L68 70 L82 76 Z" fill="{sombra}"/>' + '<rect x="160" y="96" width="60" height="10" rx="5" fill="#2b2b2b"/>'
    if tipo == "escorredor":
        furos = "".join(f'<circle cx="{x}" cy="{y}" r="3" fill="{sombra}"/>' for x in range(78, 170, 16) for y in (96, 112, 128))
        return f'<path d="M60 84 L180 84 L164 146 L76 146 Z" fill="{cor}" stroke="{sombra}" stroke-width="3"/>' + furos + _alcas(sombra, 120, 84)
    if tipo == "assadeira":
        return f'<rect x="40" y="96" width="160" height="44" rx="6" fill="{cor}" stroke="{sombra}" stroke-width="3"/><rect x="48" y="90" width="144" height="10" rx="3" fill="{sombra}"/>'
    if tipo == "conjunto":
        return (
            f'<rect x="20" y="96" width="70" height="50" rx="8" fill="{cor}" stroke="{sombra}" stroke-width="3"/>'
            f'<rect x="96" y="80" width="80" height="66" rx="8" fill="{cor}" stroke="{sombra}" stroke-width="3"/>'
            f'<ellipse cx="200" cy="138" rx="34" ry="10" fill="{sombra}"/><ellipse cx="200" cy="134" rx="30" ry="8" fill="{cor}"/>'
            f'<path d="M92 78 Q136 52 180 78 Z" fill="{sombra}"/>'
        )
    return _corpo_panela(cor, sombra, 120, 70) + _tampa(sombra, 120) + _alcas(sombra, 120)


def svg_produto(tipo: str, cor: str) -> str:
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 180" role="img">'
        '<rect width="240" height="180" fill="#f4f1ec"/>'
        '<ellipse cx="120" cy="158" rx="90" ry="8" fill="#e2ddd5"/>'
        f"{_desenho(tipo, cor)}"
        "</svg>"
    )
