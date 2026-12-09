from loja import seguranca


def test_hash_usa_argon2id():
    assert seguranca.gerar_hash("uma senha").startswith("$argon2id$")


def test_mesma_senha_gera_salts_diferentes():
    assert seguranca.gerar_hash("repetida") != seguranca.gerar_hash("repetida")


def test_verifica_senha_correta_e_rejeita_errada():
    hash_senha = seguranca.gerar_hash("correta")
    assert seguranca.verificar_senha(hash_senha, "correta")
    assert not seguranca.verificar_senha(hash_senha, "errada")


def test_hash_invalido_nao_derruba_a_verificacao():
    assert not seguranca.verificar_senha("nao-e-um-hash", "qualquer")


def test_parametros_respeitam_o_minimo_da_owasp():
    assert seguranca.HASHER.memory_cost >= 19456
    assert seguranca.HASHER.time_cost >= 2
    assert seguranca.HASHER.salt_len >= 16
