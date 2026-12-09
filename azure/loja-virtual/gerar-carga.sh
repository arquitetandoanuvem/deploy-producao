#!/usr/bin/env bash
set -euo pipefail

DURACAO="${1:-180}"
GERADORES="${GERADORES:-3}"

echo "Disparando ${GERADORES} geradores de carga por ${DURACAO}s contra o servico interno da loja."
for n in $(seq 1 "$GERADORES"); do
  kubectl apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: gerador-carga-${n}
  namespace: loja
  labels:
    papel: gerador-carga
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  enableServiceLinks: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 65534
    runAsGroup: 65534
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: gerador
      image: busybox:1.37
      command: ["sh", "-c", "fim=\$((\$(date +%s)+${DURACAO})); while [ \$(date +%s) -lt \$fim ]; do wget -q -O /dev/null http://loja:8000/; done"]
      resources:
        requests:
          cpu: 50m
          memory: 16Mi
        limits:
          cpu: 200m
          memory: 32Mi
      securityContext:
        privileged: false
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: ["ALL"]
YAML
done
trap 'kubectl -n loja delete pod -l papel=gerador-carga --ignore-not-found --wait=false >/dev/null' EXIT

echo "Acompanhe as replicas subindo (Ctrl+C para sair):"
kubectl -n loja get hpa loja -w
