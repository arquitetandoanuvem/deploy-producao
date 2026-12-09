from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError, VerifyMismatchError
from argon2.low_level import Type

HASHER = PasswordHasher(time_cost=2, memory_cost=19456, parallelism=1, hash_len=32, salt_len=16, type=Type.ID)

_HASH_FICTICIO = HASHER.hash("senha-que-ninguem-usa")


def gerar_hash(senha: str) -> str:
    return HASHER.hash(senha)


def verificar_senha(hash_senha: str, senha: str) -> bool:
    try:
        return HASHER.verify(hash_senha, senha)
    except (VerifyMismatchError, VerificationError, InvalidHashError):
        return False


def gastar_tempo_de_verificacao(senha: str) -> None:
    verificar_senha(_HASH_FICTICIO, senha)


def precisa_refazer_hash(hash_senha: str) -> bool:
    return HASHER.check_needs_rehash(hash_senha)
