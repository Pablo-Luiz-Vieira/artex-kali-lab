#!/usr/bin/env bash
# =============================================================================
# ARTEX no Kali Linux — instalação com sandbox + laboratório OWASP Juice Shop
#
# Uso (como root):
#   sudo ./instalar-kali.sh [DIRETORIO_DO_ARTEX]
#
# Padrão: /home/kali/ARTEX
# O script é idempotente: pode ser rodado de novo sem apagar dados.
# =============================================================================
set -euo pipefail

ARTEX_DIR="${1:-/home/kali/ARTEX}"
KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

COMPOSE_FILES=(-f docker-compose.yml -f docker-compose.lab.yml)

info() { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

# --- 0. pré-condições -------------------------------------------------------
[ "$(id -u)" -eq 0 ] || die "Rode como root: sudo $0 ${ARTEX_DIR}"
command -v docker >/dev/null 2>&1 || die "Docker não encontrado. Instale: apt update && apt install -y docker.io docker-compose docker-buildx"
docker compose version >/dev/null 2>&1 || die "Plugin 'docker compose' (v2) não encontrado. Veja o README, seção 1."
docker buildx version >/dev/null 2>&1 || die "Plugin docker buildx não encontrado. Instale: apt install -y docker-buildx (ou use o repo oficial do Docker)."
command -v openssl >/dev/null 2>&1 || die "openssl não encontrado: apt install -y openssl"
command -v curl >/dev/null 2>&1 || die "curl não encontrado: apt install -y curl"

if [ ! -f "$ARTEX_DIR/docker-compose.yml" ]; then
  cat >&2 <<EOF
[x] Checkout do ARTEX não encontrado em: $ARTEX_DIR

    Clone primeiro:
      git clone https://github.com/BaaRai/ARTEX.git "$ARTEX_DIR"

    E rode de novo:
      sudo $0 "$ARTEX_DIR"
EOF
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  info "Docker daemon parado; tentando iniciar..."
  systemctl enable --now docker || die "Não foi possível iniciar o Docker."
fi

cd "$ARTEX_DIR"
info "Usando o ARTEX em: $ARTEX_DIR"

# --- 1. .env ----------------------------------------------------------------
if [ ! -f .env ]; then
  cp "$KIT_DIR/.env.lab.example" .env
  info "Criado .env a partir de .env.lab.example."
fi
chmod 600 .env

# Gera um segredo apenas se a variável estiver ausente, vazia ou com placeholder.
# Nunca rotaciona um segredo já definido (trocar POSTGRES_PASSWORD quebraria um
# banco já inicializado).
ensure_secret() {
  local key="$1" bytes="$2" current value
  current="$(grep -E "^${key}=" .env | tail -n1 | cut -d= -f2- || true)"
  case "$current" in
    ""|troque*|change-me*)
      value="$(openssl rand -hex "$bytes")"
      if grep -qE "^${key}=" .env; then
        sed -i "s|^${key}=.*|${key}=${value}|" .env
      else
        printf '%s=%s\n' "$key" "$value" >> .env
      fi
      info "Gerado ${key} em .env."
      ;;
  esac
}
ensure_secret POSTGRES_PASSWORD 24
ensure_secret ARTEX_RUNNER_TOKEN 32
grep -q '^ARTEX_BIND_ADDR=' .env || echo 'ARTEX_BIND_ADDR=127.0.0.1' >> .env

# --- 2. overlay do laboratório ----------------------------------------------
if [ "$KIT_DIR" != "$ARTEX_DIR" ]; then
  cp "$KIT_DIR/docker-compose.lab.yml" "$ARTEX_DIR/docker-compose.lab.yml"
fi
mkdir -p data/tasks data/egress-audit
info "docker-compose.lab.yml pronto (Juice Shop na rede egress-net)."

# --- 3. build ---------------------------------------------------------------
info "Build das imagens (a primeira vez demora: frontend + 4 imagens Go)..."
docker compose "${COMPOSE_FILES[@]}" build artex artex-runner
docker compose "${COMPOSE_FILES[@]}" --profile build-only build artex-worker artex-egress-proxy

# --- 4. subir ---------------------------------------------------------------
info "Subindo o stack..."
docker compose "${COMPOSE_FILES[@]}" up -d

# --- 5. validação -----------------------------------------------------------
info "Status dos containers:"
docker compose "${COMPOSE_FILES[@]}" ps

info "Aguardando a API responder em http://127.0.0.1:8787 ..."
ready=0
for _ in $(seq 1 60); do
  code="$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8787/api/ready || true)"
  if [ "$code" = "200" ]; then ready=1; break; fi
  sleep 2
done
if [ "$ready" = "1" ]; then
  info "ARTEX pronto: /api/ready = 200"
else
  warn "/api/ready ainda não respondeu 200. Veja: docker compose ${COMPOSE_FILES[*]} logs --tail=80 artex"
fi

echo
curl -s http://127.0.0.1:8787/api/health || true
echo

echo
info "Token de setup (use em http://localhost:8787/setup):"
docker compose "${COMPOSE_FILES[@]}" logs artex 2>/dev/null | grep -i "setup token" | tail -n 2 \
  || warn "Ainda não apareceu nos logs; tente: docker compose ${COMPOSE_FILES[*]} logs artex | grep -i 'setup token'"

SUBNET="$(docker network inspect egress-net --format '{{(index .IPAM.Config 0).Subnet}}' 2>/dev/null || true)"
cat <<EOF

=============================================================================
 PRÓXIMOS PASSOS
=============================================================================
 1. Abra http://localhost:8787/setup e informe o token de setup acima.
 2. System -> LLM: cadastre o provedor e clique em Test.
 3. System -> Settings: concurrent workers >= 2 (1 se a VM tiver 4 GB).
 4. Crie a tarefa apontando para: http://juice-shop:3000
 5. Em Task Scope, adicione e APROVE como operador:
      juice-shop
      ${SUBNET:-<subnet-da-egress-net>}
 6. Roteiro dos 5 testes: ROTEIRO-LABORATORIO.md
=============================================================================
EOF
