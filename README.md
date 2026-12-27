# ARTEX no Kali Linux — instalação + laboratório OWASP Juice Shop

Kit de instalação do [ARTEX](https://github.com/BaaRai/ARTEX) no **Kali Linux** (Docker, com sandbox)
e roteiro de laboratório com o **OWASP Juice Shop** local.

> **Este repositório não contém o código do ARTEX.** Ele contém apenas o guia, o overlay do
> laboratório e um script de instalação. O ARTEX é clonado direto do repositório oficial
> (`BaaRai/ARTEX`, licença AGPL-3.0).

---

## Arquivos

| Arquivo | Para que serve |
|---|---|
| `README.md` | Este guia: instalação passo a passo no Kali. |
| `instalar-kali.sh` | Script que prepara `.env`, copia o overlay do laboratório, faz o build e sobe o stack. |
| `docker-compose.lab.yml` | Sobe o Juice Shop na rede `egress-net` (o worker do sandbox o alcança como `juice-shop:3000`). |
| `.env.lab.example` | Modelo de `.env` com orçamentos e variáveis do laboratório. |
| `ROTEIRO-LABORATORIO.md` | Roteiro dos 5 testes + controle negativo, orçamento e como validar achados. |
| `GUIA-USO-ARTEX.md` | Como acessar o ARTEX pela VM VirtualBox e aprender a usá-lo (missões guiadas, tour da UI, roteiro de estudo). |
| `docker-compose.lab-off.yml` | Opcional, **só Docker Desktop (Windows/macOS)**: liga `ARTEX_SANDBOX=off`. Não use no Kali. |

Repositório remoto: <https://github.com/Pablo-Luiz-Vieira/artex-kali-lab>

---

## Aviso

O ARTEX é uma ferramenta **ofensiva autônoma**. Use **somente** contra sistemas que você possui ou
tem autorização escrita para testar. Este kit assume o **OWASP Juice Shop local** (aplicação feita
para ser vulnerável) como alvo. Rode em VM isolada, com chave de LLM descartável.

---

## 1. Pré-requisitos (no Kali)

Entre na VM do Kali e, como `root`:

```bash
apt update
apt install -y git openssl curl docker.io docker-compose docker-buildx
systemctl enable --now docker

docker --version
docker compose version
docker buildx version
```

Se `docker-compose` ou `docker-buildx` não existirem no repositório do Kali, instale o Docker pelo
repositório oficial: <https://docs.docker.com/engine/install/debian/> (o plugin Compose v2 é
obrigatório; o antigo `docker-compose` v1 em Python não serve).

Recursos recomendados:

```bash
free -h; nproc; df -h /
```

- **8 GB de RAM** livres: confortável. Com **4 GB**, use `concurrent workers = 1`.
- **20 GB de disco** livres (build + imagens + Juice Shop + dados).

> **Atenção ao `~` como root:** no Kali como `root`, `~` é `/root`. O projeto fica em
> **`/home/kali/ARTEX`**. Use sempre o caminho absoluto.

---

## 2. Baixar o ARTEX em `/home/kali/ARTEX`

Se ainda não clonou:

```bash
cd /home/kali
git clone https://github.com/BaaRai/ARTEX.git /home/kali/ARTEX
cd /home/kali/ARTEX
```

Se já existe, só atualize:

```bash
git -C /home/kali/ARTEX pull --ff-only
```

> **Neste laboratório** o clone em `/home/kali/ARTEX` usa como `origin` o fork
> <https://github.com/Pablo-Luiz-Vieira/ARTEX> (fork completo do `BaaRai/ARTEX`, no mesmo commit do
> upstream) e mantém o repositório oficial como `upstream`:
>
> ```bash
> git -C /home/kali/ARTEX remote -v
> # origin    https://github.com/Pablo-Luiz-Vieira/ARTEX.git
> # upstream  https://github.com/BaaRai/ARTEX.git
> ```
>
> Para atualizar a partir do upstream oficial:
> `git -C /home/kali/ARTEX fetch upstream && git -C /home/kali/ARTEX merge upstream/main`.

Confira que está no lugar certo:

```bash
cd /home/kali/ARTEX
pwd                      # /home/kali/ARTEX
ls docker-compose.yml    # deve existir
```

---

## 3. Baixar este kit e rodar o instalador

Clone este repositório no Kali (público, não pede login):

```bash
git clone https://github.com/Pablo-Luiz-Vieira/artex-kali-lab.git /home/kali/artex-kali-lab
chmod +x /home/kali/artex-kali-lab/instalar-kali.sh
```

Rode como root, apontando para o checkout do ARTEX:

```bash
sudo /home/kali/artex-kali-lab/instalar-kali.sh /home/kali/ARTEX
```

O script é **idempotente** (pode rodar de novo sem apagar dados) e faz:

1. Confere Docker, Compose v2, buildx, openssl, curl.
2. Cria `/home/kali/ARTEX/.env` a partir do modelo e gera `POSTGRES_PASSWORD` e
   `ARTEX_RUNNER_TOKEN` aleatórios (só substitui placeholders; não mexe em segredo já definido).
3. Copia `docker-compose.lab.yml` para `/home/kali/ARTEX/`.
4. Faz o build de `artex`, `artex-runner`, `artex-worker` e `artex-egress-proxy`.
5. Sobe `postgres`, `artex`, `artex-runner` e `juice-shop`.
6. Espera `/api/ready` responder `200`, mostra o **token de setup** e a **sub-rede da `egress-net`**.

A primeira execução demora (build do frontend Next.js + imagens Go; 10–25 min depende da VM).
No fim, ele imprime os próximos passos.

---

## 4. O que o instalador faz (passo a passo manual)

Caso prefira fazer na mão, ou entender cada comando. Tudo a partir de `/home/kali/ARTEX`.

### 4.1 Criar o `.env`

```bash
cd /home/kali/ARTEX
cp /home/kali/artex-kali-lab/.env.lab.example .env
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(openssl rand -hex 24)|" .env
sed -i "s|^ARTEX_RUNNER_TOKEN=.*|ARTEX_RUNNER_TOKEN=$(openssl rand -hex 32)|" .env
chmod 600 .env
```

> Só faça o `cp`/`sed` acima se o `.env` ainda não existe ou está com os placeholders
> (`troque-...`). Trocar `POSTGRES_PASSWORD` de um banco já inicializado quebra a conexão do painel
> com o Postgres.

Variáveis importantes (as demais estão comentadas no modelo):

```dotenv
POSTGRES_PASSWORD=<gerado>
ARTEX_RUNNER_TOKEN=<gerado>
ARTEX_BIND_ADDR=127.0.0.1
ARTEX_TASK_BUDGET_TOKENS=150000
ARTEX_TASK_BUDGET_TURNS=100
ARTEX_INTENT_BUDGET_TOKENS=60000
ARTEX_INTENT_BUDGET_TURNS=12
ARTEX_NOISE_PROFILE=quiet
ARTEX_UPDATE_CHECK=0
```

A chave de LLM pode ficar vazia no `.env` e ser configurada pela interface (System → LLM). Se
quiser deixar no arquivo: `ANTHROPIC_API_KEY=...` ou `OPENAI_API_KEY=...`.

**Nunca comite o `.env`.** O `.gitignore` deste kit já o exclui.

### 4.2 Copiar o overlay do laboratório

```bash
cp /home/kali/artex-kali-lab/docker-compose.lab.yml /home/kali/ARTEX/
mkdir -p /home/kali/ARTEX/data/tasks /home/kali/ARTEX/data/egress-audit
```

O `docker-compose.lab.yml` adiciona o serviço `juice-shop` na rede `egress-net`.

### 4.3 Build das imagens

```bash
cd /home/kali/ARTEX
docker compose -f docker-compose.yml -f docker-compose.lab.yml build artex artex-runner
docker compose -f docker-compose.yml -f docker-compose.lab.yml --profile build-only build artex-worker artex-egress-proxy
```

Os dois builds são necessários: `artex-worker` e `artex-egress-proxy` são serviços `build-only` que o
runner instancia a cada tarefa. Sem eles a primeira tarefa falha com
`No such image: artex-egress-proxy:local`.

> Desde a versão 0.7.1 o **sandbox já faz parte do `docker-compose.yml`** (serviços `artex-runner`,
> `artex-worker`, `artex-egress-proxy` e redes `runner-net`/`egress-net`/`capture-net`). O antigo
> `docker-compose.sandbox.yml` continua existindo só por compatibilidade e **não é mais necessário**.

### 4.4 Subir o stack

```bash
cd /home/kali/ARTEX
docker compose -f docker-compose.yml -f docker-compose.lab.yml up -d
docker compose -f docker-compose.yml -f docker-compose.lab.yml ps
```

O que você deve ver:

| Serviço | Estado esperado |
|---|---|
| `postgres` | `Up (healthy)` |
| `artex` | `Up` |
| `artex-runner` | `Up (healthy)` |
| `juice-shop` | `Up` |

### 4.5 Validar

```bash
curl -s http://127.0.0.1:8787/api/health; echo
curl -s -o /dev/null -w 'ready=%{http_code}\n' http://127.0.0.1:8787/api/ready
```

- `/api/health` → `{"ok":true,...}`
- `/api/ready` → `ready=200`

Pegue o **token de setup** (só aparece na primeira subida):

```bash
docker compose -f docker-compose.yml -f docker-compose.lab.yml logs artex | grep -i "setup token"
```

---

## 5. Primeiro acesso

1. No navegador do Kali: **http://localhost:8787/setup** → informe o setup token → crie o usuário admin.
2. **System → LLM** → crie o perfil do provedor e clique em **Test**:
   - Anthropic: base URL `https://api.anthropic.com` (**sem** `/v1`).
   - OpenAI: `https://api.openai.com/v1`.
   - DeepSeek / OpenAI-compatible: `https://api.deepseek.com/v1` (ou o `/v1` do seu gateway).
   - Ollama local: `http://host.docker.internal:11434/v1` e `ARTEX_LLM_PRIVATE_ENDPOINTS=host.docker.internal:11434` no `.env`.
3. **System → Settings** → **concurrent workers** ≥ 2 (ou 1 se a VM tiver 4 GB).

Se preferir acessar pelo navegador do Windows (host), crie um túnel SSH sem alterar o bind:

```powershell
ssh -L 8787:127.0.0.1:8787 kali@<IP-DA-VM>
```

E abra `http://localhost:8787` no Windows.

---

## 6. Escopo aprovado para o Juice Shop

O Juice Shop já está de pé (o overlay o publica em `http://127.0.0.1:3000` no Kali, e o worker o
alcança em `http://juice-shop:3000`). Descubra a sub-rede da rede de egresso:

```bash
docker network inspect egress-net --format '{{(index .IPAM.Config 0).Subnet}}'
# exemplo: 172.20.0.0/16
```

Em **Function → Tasks → New task**:

- **Alvo/objetivo:** `http://juice-shop:3000` (não use `localhost` nem `127.0.0.1`: dentro do worker
  isso é o próprio worker).
- **Task Scope** — adicione **duas** linhas e **aprove como operador**:

```text
juice-shop
172.20.0.0/16     # <- a sub-rede que você descobriu
```

> Só o domínio `juice-shop` **não basta**: ele resolve para um IP privado, que o proxy de egresso
> nega por padrão (HTTP 403). O log da decisão fica em
> `data/egress-audit/<task-id>/egress.jsonl`. Escopo adicionado pelo agente é só cobertura e não
> libera egresso.

Os 5 testes (SQLi no login, IDOR no carrinho, `/ftp`, XSS, mass assignment no feedback), o controle
negativo e os orçamentos estão em [`ROTEIRO-LABORATORIO.md`](ROTEIRO-LABORATORIO.md). Para acessar o
ARTEX pela VM VirtualBox (túnel SSH / navegador) e seguir um roteiro de estudo progressivo, veja
[`GUIA-USO-ARTEX.md`](GUIA-USO-ARTEX.md).

---

## 7. Comandos do dia a dia

Para encurtar, defina na sessão do shell:

```bash
cd /home/kali/ARTEX
export COMPOSE_FILE="docker-compose.yml:docker-compose.lab.yml"
```

Depois disso, `docker compose ...` já usa os dois arquivos:

```bash
docker compose ps                                  # status
docker compose logs -f artex                       # logs do painel
docker compose logs --tail=100 artex-runner        # logs do runner
docker compose stop                                # para tudo (mantém dados)
docker compose up -d                               # sobe de novo
docker compose down                                # remove containers (mantém volumes e dados)
docker compose down -v                             # CUIDADO: apaga o banco (pgdata)
```

Atualizar o ARTEX (preserva banco, `data/`, `keys/` e `skills/`):

```bash
cd /home/kali/ARTEX
git pull
docker compose -f docker-compose.yml -f docker-compose.lab.yml build artex artex-runner
docker compose -f docker-compose.yml -f docker-compose.lab.yml --profile build-only build artex-worker artex-egress-proxy
docker compose -f docker-compose.yml -f docker-compose.lab.yml up -d artex artex-runner
```

Reset completo do laboratório (perde tarefas, achados e banco):

```bash
cd /home/kali/ARTEX
docker compose -f docker-compose.yml -f docker-compose.lab.yml down -v
sudo rm -rf data keys
```

---

## 8. Troubleshooting

| Sintoma | Causa provável | Correção |
|---|---|---|
| `cd: no such file or directory: /root/ARTEX` | Rodou `cd ~/ARTEX` como root | Use `cd /home/kali/ARTEX` |
| `ready=000` / conexão recusada na 8787 | Nada rodando, ou compose executado na pasta errada | `cd /home/kali/ARTEX` e `docker compose ... ps` |
| `Please set POSTGRES_PASSWORD in .env` / `Please set ARTEX_RUNNER_TOKEN in .env` | `.env` ausente ou sem a variável | Rode o instalador, ou gere e preencha o `.env` (seção 4.1) |
| `No such image: artex-egress-proxy:local` (ou `artex-worker:local`) | Faltou o build `--profile build-only` | `docker compose ... --profile build-only build artex-worker artex-egress-proxy` |
| `failed to parse platform` / erro de buildx | Plugin buildx ausente | `apt install -y docker-buildx` (ou repo oficial do Docker) |
| `artex-runner` unhealthy | Token inválido, Docker socket inacessível ou build incompleto | `docker compose ... logs --tail=100 artex-runner`; confira `ARTEX_RUNNER_TOKEN` no `.env` e `ls -l /var/run/docker.sock` |
| Tarefa recusada: `sandbox runner unavailable` | Runner parado/unhealthy | `docker compose ... ps`; suba o runner e veja os logs |
| Tarefa recusada: `cannot start task` / `sandbox` | `ARTEX_SANDBOX=off` definido sem querer | No Kali mantenha `ARTEX_SANDBOX=required` (ou remova a linha do `.env`) |
| `Egress denied` / 403 no Juice Shop | Falta o CIDR da `egress-net` no Task Scope aprovado | Adicione a sub-rede (seção 6) e aprove como operador; veja `data/egress-audit/<task>/egress.jsonl` |
| Teste de LLM falha | Base URL com `/v1` errado | Anthropic sem `/v1`; OpenAI/DeepSeek com `/v1` |
| Agente não chama ferramentas | Modelo sem tool calling | Troque o modelo no perfil e clique em **Test** |
| `artex` em crash-loop com `self-test failed ... /app/data` | Bind mount com permissões estranhas (comum em Docker Desktop/pasta sincronizada) | Use o repo em `/home/kali/ARTEX` (ext4), não em `/mnt/c` nem em pasta sincronizada |
| UI abre mas tarefas ficam pendentes de aprovação | Regras de interceptação | Aprove no painel ou crie uma regra `allow` para o laboratório |
| `apt install docker-compose` não acha o pacote | Nome do pacote mudou na sua versão | Instale pelo repo oficial do Docker (Compose v2) |

Diagnóstico completo para colar em um chamado:

```bash
cd /home/kali/ARTEX
docker compose -f docker-compose.yml -f docker-compose.lab.yml ps
curl -s http://127.0.0.1:8787/api/health; echo
curl -s -o /dev/null -w 'ready=%{http_code}\n' http://127.0.0.1:8787/api/ready
docker compose -f docker-compose.yml -f docker-compose.lab.yml logs --tail=80 artex | grep -Ei "setup token|sandbox|self-test|error"
docker compose -f docker-compose.yml -f docker-compose.lab.yml logs --tail=80 artex-runner
```

---

## 9. Como este kit foi testado (escopo)

- Os comandos e nomes de variáveis foram conferidos contra o `docker-compose.yml`, o `.env.example`
  e o `README.md` do ARTEX upstream (branch `main`, versão 0.7.1+).
- O script `instalar-kali.sh` faz validação de sintaxe (`bash -n`) e checagens de pré-requisito;
  **não foi executado numa VM Kali real** por este repositório — rode e, se algo falhar, use a
  seção 8 e o diagnóstico acima.
- O laboratório foi desenhado para o Juice Shop local. Não aponte para alvos de terceiros.

---

## 10. Repositório remoto e atualizações

O repositório já está publicado em:

**<https://github.com/Pablo-Luiz-Vieira/artex-kali-lab>** (público)

No Kali, clone direto (sem login):

```bash
git clone https://github.com/Pablo-Luiz-Vieira/artex-kali-lab.git /home/kali/artex-kali-lab
```

Para atualizar o kit depois de mudanças feitas no Windows:

```powershell
cd "C:\Users\pablo\OneDrive\Documentos\Default Project\ARTEX-LAB"
git add -A
git commit -m "descrição da mudança"
git push
```

E no Kali:

```bash
git -C /home/kali/artex-kali-lab pull --ff-only
```

Para deixar o repositório privado, use **Settings → General → Danger Zone → Change visibility**
no GitHub (depois disso o clone no Kali vai pedir login/token).

---

## Licença e créditos

- O ARTEX é distribuído sob **AGPL-3.0** por BaaRai e contribuidores:
  <https://github.com/BaaRai/ARTEX>.
- Este kit contém apenas documentação, um overlay de Compose e um script de instalação.
