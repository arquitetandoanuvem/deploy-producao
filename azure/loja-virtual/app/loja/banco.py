from sqlalchemy import create_engine
from sqlalchemy.engine import URL, Engine, make_url
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool


def criar_motor(url: str | URL) -> Engine:
    endereco = make_url(url)
    if endereco.get_backend_name() == "sqlite":
        em_memoria = endereco.database in (None, "", ":memory:")
        return create_engine(endereco, connect_args={"check_same_thread": False}, poolclass=StaticPool if em_memoria else None)
    return create_engine(endereco, pool_size=3, max_overflow=2, pool_pre_ping=True, pool_recycle=1800)


def criar_sessoes(motor: Engine) -> sessionmaker:
    return sessionmaker(bind=motor, expire_on_commit=False)
