import re
from pathlib import Path

import pytest
import yaml

RAIZ = Path(__file__).resolve().parents[2]
DOCKERFILE = (RAIZ / "app" / "Dockerfile").read_text()
PASTAS = {
    "azure": RAIZ / "k8s",
    "aws": RAIZ.parents[1] / "aws" / "loja-virtual" / "k8s",
}


def documentos(nuvem="azure"):
    for arquivo in sorted(PASTAS[nuvem].glob("*.yaml")):
        for documento in yaml.safe_load_all(arquivo.read_text()):
            if documento:
                yield documento


def recurso(tipo, nome, nuvem="azure"):
    return next(d for d in documentos(nuvem) if d["kind"] == tipo and d["metadata"]["name"] == nome)


def cargas():
    return [
        pytest.param(d, id=f"{nuvem}-{d['metadata']['name']}")
        for nuvem in PASTAS
        for d in documentos(nuvem)
        if d["kind"] in ("Deployment", "Job")
    ]


nuvens = pytest.mark.parametrize("nuvem", list(PASTAS))


def test_imagem_em_dois_estagios_com_usuario_numerico():
    estagios = DOCKERFILE.split("\nFROM ")
    assert DOCKERFILE.count("FROM ") >= 2
    final = estagios[-1]
    assert re.search(r"^USER 10001:10001$", final, re.M)
    assert "pip install" not in final


def test_imagem_final_sem_pip_e_sem_cabecalho_de_servidor():
    final = DOCKERFILE.split("\nFROM ")[-1]
    assert "pip uninstall" in final
    assert "--no-server-header" in final


@nuvens
def test_namespace_da_loja_exige_pod_security_restricted(nuvem):
    rotulos = recurso("Namespace", "loja", nuvem)["metadata"]["labels"]
    assert rotulos["pod-security.kubernetes.io/enforce"] == "restricted"


@nuvens
def test_gateway_fica_em_namespace_proprio(nuvem):
    assert recurso("Gateway", "loja", nuvem)["metadata"]["namespace"] == "loja-gateway"
    assert recurso("Namespace", "loja-gateway", nuvem)
    rota = recurso("HTTPRoute", "loja", nuvem)
    assert rota["metadata"]["namespace"] == "loja"
    assert all(p["namespace"] == "loja-gateway" for p in rota["spec"]["parentRefs"])


@pytest.mark.parametrize("carga", cargas())
def test_pods_rodam_com_o_menor_privilegio(carga):
    pod = carga["spec"]["template"]["spec"]
    assert pod["automountServiceAccountToken"] is False
    assert pod["enableServiceLinks"] is False
    assert pod["securityContext"]["runAsNonRoot"] is True
    assert pod["securityContext"]["seccompProfile"]["type"] == "RuntimeDefault"
    for proibido in ("hostNetwork", "hostPID", "hostIPC"):
        assert not pod.get(proibido)
    assert not any("hostPath" in volume for volume in pod.get("volumes", []))
    for conteiner in pod["containers"]:
        seguranca = conteiner["securityContext"]
        assert seguranca["allowPrivilegeEscalation"] is False
        assert seguranca["privileged"] is False
        assert seguranca["readOnlyRootFilesystem"] is True
        assert seguranca["capabilities"]["drop"] == ["ALL"]
        assert "add" not in seguranca["capabilities"]
        for chave in ("requests", "limits"):
            assert {"cpu", "memory", "ephemeral-storage"} <= set(conteiner["resources"][chave])
        assert conteiner["image"] == "__IMAGEM__"


@nuvens
def test_service_account_da_loja_nao_tem_token_montado(nuvem):
    conta = recurso("ServiceAccount", "loja", nuvem)
    assert conta["automountServiceAccountToken"] is False
    assert not [d for d in documentos(nuvem) if d["kind"] in ("RoleBinding", "ClusterRoleBinding")]


@nuvens
def test_loja_tem_orcamento_de_interrupcao(nuvem):
    pdb = recurso("PodDisruptionBudget", "loja", nuvem)
    assert pdb["spec"]["minAvailable"] == 1
    assert pdb["spec"]["selector"]["matchLabels"] == {"app": "loja"}


def test_loja_so_recebe_trafego_do_namespace_do_gateway():
    politica = recurso("NetworkPolicy", "loja-so-fala-com-gateway-dns-banco-e-entra-id")
    origens = politica["spec"]["ingress"][0]["from"]
    assert any(o.get("namespaceSelector", {}).get("matchLabels") == {"kubernetes.io/metadata.name": "loja-gateway"} for o in origens)


@nuvens
def test_loja_recebe_a_identificacao_do_pod(nuvem):
    conteiner = recurso("Deployment", "loja", nuvem)["spec"]["template"]["spec"]["containers"][0]
    campos = {e["name"]: e["valueFrom"]["fieldRef"]["fieldPath"] for e in conteiner.get("env", []) if "valueFrom" in e}
    assert campos == {"LOJA_POD_NOME": "metadata.name", "LOJA_POD_ID": "metadata.uid", "LOJA_NO": "spec.nodeName"}
