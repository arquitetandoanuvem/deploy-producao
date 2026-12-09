from test_conteineres import documentos, recurso

NUVEM = "aws"


def test_aws_tem_a_loja_e_a_carga_de_dados():
    assert recurso("Deployment", "loja", NUVEM)
    assert recurso("Job", "carga-dados", NUVEM)
    assert recurso("HorizontalPodAutoscaler", "loja", NUVEM)


def test_gateway_usa_o_alb_do_load_balancer_controller():
    classe = recurso("GatewayClass", "aws-alb", NUVEM)
    assert classe["spec"]["controllerName"] == "gateway.k8s.aws/alb"
    gateway = recurso("Gateway", "loja", NUVEM)
    assert gateway["spec"]["gatewayClassName"] == "aws-alb"
    referencia = gateway["spec"]["infrastructure"]["parametersRef"]
    assert referencia == {"group": "gateway.k8s.aws", "kind": "LoadBalancerConfiguration", "name": "loja-alb"}


def test_alb_publico_so_para_os_ips_liberados_com_certificado_do_acm():
    configuracao = recurso("LoadBalancerConfiguration", "loja-alb", NUVEM)
    assert configuracao["metadata"]["namespace"] == "loja-gateway"
    spec = configuracao["spec"]
    assert spec["scheme"] == "internet-facing"
    assert spec["sourceRanges"] == ["__FONTE_LIBERADA__"]
    https = [l for l in spec["listenerConfigurations"] if l["protocolPort"] == "HTTPS:443"]
    assert https and https[0]["defaultCertificate"] == "__CERTIFICADO_ACM__"
    assert https[0]["sslPolicy"].startswith("ELBSecurityPolicy-TLS13")


def test_http_redireciona_para_https():
    rota = recurso("HTTPRoute", "loja-redireciona-para-https", NUVEM)
    assert rota["spec"]["parentRefs"][0]["sectionName"] == "http"
    filtro = rota["spec"]["rules"][0]["filters"][0]
    assert filtro["requestRedirect"]["scheme"] == "https"
    assert filtro["requestRedirect"]["statusCode"] == 301


def test_alb_entrega_direto_nos_ips_dos_pods():
    alvo = recurso("TargetGroupConfiguration", "loja", NUVEM)
    assert alvo["spec"]["targetReference"]["name"] == "loja"
    assert alvo["spec"]["defaultConfiguration"]["targetType"] == "ip"
    assert alvo["spec"]["defaultConfiguration"]["healthCheckConfig"]["healthCheckPath"] == "/saude"


def test_sem_nada_especifico_da_azure():
    texto = "\n".join(str(d) for d in documentos(NUVEM))
    assert "azure" not in texto.lower()
    assert "istio" not in texto.lower()


def test_loja_recebe_trafego_so_do_alb_e_do_gerador_de_carga():
    politica = recurso("NetworkPolicy", "loja-so-fala-com-alb-dns-banco-e-aws", NUVEM)
    origens = politica["spec"]["ingress"][0]["from"]
    assert {"ipBlock": {"cidr": "__FAIXA_PUBLICA_1__"}} in origens
    assert {"ipBlock": {"cidr": "__FAIXA_PUBLICA_2__"}} in origens
    assert {"podSelector": {"matchLabels": {"papel": "gerador-carga"}}} in origens


def test_pods_alcancam_o_agente_do_pod_identity():
    for nome in ("loja-so-fala-com-alb-dns-banco-e-aws", "carga-fala-com-dns-banco-e-randomuser"):
        saidas = recurso("NetworkPolicy", nome, NUVEM)["spec"]["egress"]
        assert any(
            {"ipBlock": {"cidr": "169.254.170.23/32"}} in s.get("to", []) and {"protocol": "TCP", "port": 80} in s["ports"]
            for s in saidas
        )


def test_aplicacao_le_a_senha_pelo_secrets_manager():
    for tipo, nome in (("Deployment", "loja"), ("Job", "carga-dados")):
        pod = recurso(tipo, nome, NUVEM)["spec"]["template"]["spec"]
        assert pod["serviceAccountName"] == "loja"
    conta = recurso("ServiceAccount", "loja", NUVEM)
    assert "annotations" not in conta["metadata"]
