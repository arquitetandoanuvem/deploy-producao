from decimal import Decimal

FRETE_GRATIS_ACIMA = Decimal("299.00")

_SUDESTE = {"são paulo", "sp", "rio de janeiro", "rj", "minas gerais", "mg", "espírito santo", "es"}
_SUL = {"paraná", "pr", "santa catarina", "sc", "rio grande do sul", "rs"}


def calcular_frete(estado: str, subtotal: Decimal) -> Decimal:
    if subtotal >= FRETE_GRATIS_ACIMA:
        return Decimal("0.00")
    regiao = estado.strip().lower()
    if regiao in _SUDESTE:
        return Decimal("19.90")
    if regiao in _SUL:
        return Decimal("24.90")
    return Decimal("34.90")
