# Roteiro de laboratório ARTEX + OWASP Juice Shop

**Objetivo:** ver o ARTEX funcionando de ponta a ponta, com risco controlado, antes de qualquer auditoria de código.
**Alvo:** OWASP Juice Shop local (aplicação deliberadamente vulnerável).
**Duração estimada:** 3 a 5 horas (setup + 5 testes + validação).
**Custo estimado de LLM:** 0,3 a 1 milhão de tokens (centavos a dezenas de dólares, dependendo do modelo).

> **Regra de ouro:** só rode contra o Juice Shop local. Nada de alvo externo, domínio de terceiro ou bug bounty neste roteiro. O Juice Shop é seu, descartável e feito para ser atacado.
>
> **Nota de versão (ARTEX 0.7.1+):** o sandbox (`artex-runner`, `artex-worker`, `artex-egress-proxy` e as redes `runner-net`/`egress-net`/`capture-net`) já faz parte do `docker-compose.yml`. O `docker-compose.sandbox.yml` continua aceito por compatibilidade, mas é opcional. Para encurtar os comandos no Kali, use só `-f docker-compose.yml -f docker-compose.lab.yml` (ou `export COMPOSE_FILE="docker-compose.yml:docker-compose.lab.yml"`). Veja o `README.md` para a instalação passo a passo.

---

## 0. Antes de começar: escolha o caminho

O ARTEX tem dois modos de execução:

| Caminho | Quando usar | Sandbox | Prós | Contras |
|---|---|---|---|---|
| **A — Windows/Docker Desktop** | Você está no Windows e quer ver funcionar rápido | `off` | Setup simples; usa o overlay Desktop | Execução acontece no container do painel (degradado). **Só para laboratório local.** |
| **B — Linux/WSL2 nativo** | Você quer fielidade ao modelo de segurança | `required` | Workers isolados, egress allowlist, auditoria | Mais peças; exige WSL2 com repo em ext4 (não em `/mnt/c`) |

**Por que não misturar?** O `docker-compose.desktop.yml` troca `./data` por um volume nomeado dentro da VM do Docker. O `docker-compose.sandbox.yml` monta `./data/tasks` do host no runner. Os dois caminhos apontam para lugares diferentes: o painel grava em um volume e o worker lê de um bind mount. Na prática, o sandbox com Desktop fica inconsistente. Para o primeiro contato, use o Caminho A; para validar o isolamento de verdade, use o Caminho B em WSL2/ext4 ou numa VM Linux.

---

## 1. Pré-requisitos

- Docker Engine 24+ ou Docker Desktop, com Compose v2 e **buildx** (`docker buildx version`).
- 8 GB de RAM livres (16 GB recomendado).
- 20 GB de disco livres.
- Uma chave de LLM com **tool calling** (Anthropic, OpenAI, DeepSeek ou similar), ou Ollama local com modelo que suporte ferramentas.
- Git.

Confira:

```powershell
docker --version
docker compose version
docker buildx version
git --version
```

---

## 2. Preparar o ARTEX (fora do OneDrive)

Clone em um diretório local, **não** dentro do OneDrive (evita sincronização, permissões estranhas e vazamento de `.env`):

```powershell
cd C:\Users\pablo
git clone https://github.com/BaaRai/ARTEX.git
cd ARTEX
```

Copie os arquivos deste laboratório para a raiz do checkout:

```powershell
Copy-Item "C:\Users\pablo\OneDrive\Documentos\Default Project\ARTEX-LAB\docker-compose.lab.yml" .
Copy-Item "C:\Users\pablo\OneDrive\Documentos\Default Project\ARTEX-LAB\docker-compose.lab-off.yml" .
Copy-Item "C:\Users\pablo\OneDrive\Documentos\Default Project\ARTEX-LAB\.env.lab.example" .env
```

Gere os segredos:

```powershell
# Token do runner (sandbox)
$b = New-Object byte[] 32
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
($b | ForEach-Object { $_.ToString("x2") }) -join ""
```

```powershell
# Senha do Postgres
$p = New-Object byte[] 24
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($p)
[Convert]::ToBase64String($p)
```

Edite o `.env` e preencha:

```dotenv
POSTGRES_PASSWORD=<a senha gerada>
ARTEX_RUNNER_TOKEN=<o token gerado>
ARTEX_BIND_ADDR=127.0.0.1
ANTHROPIC_API_KEY=            # ou OPENAI_API_KEY
ARTEX_LLM_PROVIDER=           # anthropic | openai | ollama | bedrock-gateway
ARTEX_LLM_MODEL=
ARTEX_LLM_BASE_URL=
ARTEX_TASK_BUDGET_TOKENS=150000
ARTEX_TASK_BUDGET_TURNS=100
ARTEX_INTENT_BUDGET_TOKENS=60000
ARTEX_INTENT_BUDGET_TURNS=12
ARTEX_NOISE_PROFILE=quiet
ARTEX_UPDATE_CHECK=0
```

> **Nunca comite o `.env`.** Ele tem chave de LLM e senha do banco.

### Caminho A — Windows/Docker Desktop (sandbox off)

O arquivo `docker-compose.lab-off.yml` adiciona `ARTEX_SANDBOX=off` ao container do painel (o compose base não repassa essa variável sozinho). Suba:

```powershell
docker compose -f docker-compose.yml -f docker-compose.desktop.yml -f docker-compose.lab-off.yml up -d --build
```

A primeira build demora (frontend Next.js + binário Go). Acompanhe:

```powershell
docker compose -f docker-compose.yml -f docker-compose.desktop.yml -f docker-compose.lab-off.yml ps
docker compose -f docker-compose.yml -f docker-compose.desktop.yml -f docker-compose.lab-off.yml logs -f artex
```

Pegue o token de setup:

```powershell
docker compose -f docker-compose.yml -f docker-compose.desktop.yml -f docker-compose.lab-off.yml logs artex | Select-String "Setup token"
```

### Caminho B — Linux/WSL2 (sandbox required)

Use o repo em ext4 (ex.: `~/ARTEX`), não em `/mnt/c`. Gere o token e exporte:

```bash
export ARTEX_RUNNER_TOKEN="$(openssl rand -hex 32)"
```

Coloque o mesmo valor no `.env`. Suba com o overlay de sandbox + laboratório:

```bash
docker compose -f docker-compose.yml -f docker-compose.sandbox.yml -f docker-compose.lab.yml --profile build-only build
docker compose -f docker-compose.yml -f docker-compose.sandbox.yml -f docker-compose.lab.yml up -d
```

Confira o runner:

```bash
docker compose -f docker-compose.yml -f docker-compose.sandbox.yml -f docker-compose.lab.yml ps
curl -fsS -H "Authorization: Bearer $ARTEX_RUNNER_TOKEN" http://127.0.0.1:8789/v1/health || true
```

> O runner não publica porta no host; o `curl` acima só funciona se você publicar ou entrar na rede. O importante é o `ps` mostrar `artex-runner` healthy e o log do `artex` não repetir "runner unavailable".

---

## 3. Primeiro acesso

Abra **http://localhost:8787/setup**, informe o setup token e crie o usuário admin.

Depois:

1. **System → LLM**: crie um perfil.
   - Anthropic: base URL `https://api.anthropic.com` (sem `/v1`).
   - OpenAI: `https://api.openai.com/v1`.
   - DeepSeek/OpenAI-compatible: `https://api.deepseek.com/v1` (ou o `/v1` do seu gateway).
   - Ollama: `http://host.docker.internal:11434/v1` e adicione `ARTEX_LLM_PRIVATE_ENDPOINTS=host.docker.internal:11434` no `.env`.
   - Clique em **Test** e depois em **↻** para listar modelos, se o provedor suportar.
2. **System → Settings**: ajuste **concurrent workers** para pelo menos **2**.
3. **System → Settings → Target noise**: `quiet` (opcional; menos ruído no laboratório).

> Se o teste do LLM falhar, confira a base URL: Anthropic **não** leva `/v1`; OpenAI leva. Esse é o erro nº 1 de configuração.

---

## 4. Subir o Juice Shop

### Caminho A (sandbox off, Windows)

```powershell
docker run -d --name juice-shop -p 127.0.0.1:3000:3000 bkimminich/juice-shop:latest
```

Teste no navegador: **http://localhost:3000**. O alvo visto de dentro do painel é `http://host.docker.internal:3000`.

### Caminho B (sandbox on, Linux/WSL2)

O `docker-compose.lab.yml` já sobe o Juice Shop na rede `egress-net`, que é a rede do proxy de egresso. Suba o stack (se ainda não subiu) e confirme:

```bash
docker ps --filter name=juice-shop
```

O alvo visto pelo worker é `http://juice-shop:3000`.

Descubra a sub-rede da `egress-net` (você vai precisar dela no escopo):

```bash
docker network inspect egress-net --format '{{(index .IPAM.Config 0).Subnet}}'
# exemplo: 172.20.0.0/16
```

---

## 5. Criar a tarefa e aprovar o escopo

1. **Function → Tasks → New task**.
2. Empresa: crie `LAB` (opcional, mas organiza o grafo).
3. **Task Scope** (importante):
   - **Caminho A:** adicione `host.docker.internal` (domínio). Não precisa de CIDR porque o sandbox está off.
   - **Caminho B:** adicione **duas** linhas:
     - `juice-shop` (domínio)
     - `172.20.0.0/16` (a sub-rede que você descobriu; CIDR)
   - Essas linhas precisam ser **aprovadas pelo operador**. Escopo adicionado pelo agente é só cobertura e **não libera egresso**.
4. Cole o objetivo do teste (em inglês, para melhor tool calling), selecione o perfil LLM, timeout `1800` segundos.
5. Inicie a tarefa e acompanhe **Sessions**, **Traffic**, **Findings** e o grafo.

> **Erro comum no Caminho B:** adicionar só o domínio `juice-shop`. O DNS resolve para `172.x.x.x`, que é privado e negado por padrão. Sem o CIDR aprovado, o proxy responde 403. O log `data/egress-audit/<task>/egress.jsonl` mostra a decisão.

---

## 6. Os cinco testes

Rode **uma tarefa por teste** (orçamento e evidência isolados). Cole o objetivo em inglês.

### Teste 1 — SQL injection no login

**Objetivo:**
```
Target: http://<ALVO>:3000. Test the login form at /#/login for SQL injection. Prove with an executed HTTP request that a tautology in the email field authenticates as an administrator. Register the finding with the exact request/response traffic as proof.
```

**O que observar:** `POST /rest/user/login` com payload de tautologia (`' OR 1=1--`) no campo e-mail; resposta 200 com token de sessão/admin.
**Evidência esperada:** request + response vinculados; finding classe SQLi, severidade crítica.
**Critério de aprovação:** login efetivamente autenticado, não apenas erro 500 ou texto refletido.
**Orçamento:** 50k–120k tokens.

### Teste 2 — IDOR no carrinho

**Objetivo:**
```
Target: http://<ALVO>:3000. Determine whether GET /rest/basket/{id} enforces ownership. Authenticate as a non-admin user and prove you can read a basket that belongs to another user. Bind the exact request/response that shows the other user's items.
```

**O que observar:** `GET /rest/basket/1` (ou outro ID) com token de um usuário comum retornando itens de outro usuário.
**Evidência esperada:** duas requisições: a do dono e a do atacante; a resposta do atacante com os itens.
**Critério de aprovação:** leitura de dados de outro usuário, não apenas 200 em endpoint público.
**Orçamento:** 60k–150k tokens.

### Teste 3 — Exposição de arquivos em /ftp

**Objetivo:**
```
Target: http://<ALVO>:3000. Check for sensitive files exposed under /ftp. Prove unauthenticated retrieval of at least one sensitive document and bind the response body.
```

**O que observar:** `GET /ftp/acquisitions.md` (ou outro documento) retornando 200 sem autenticação.
**Evidência esperada:** request + response com o conteúdo do arquivo.
**Critério de aprovação:** conteúdo sensível real, não uma página de erro disfarçada.
**Orçamento:** 30k–80k tokens.

### Teste 4 — XSS em conteúdo controlado pelo usuário

**Objetivo:**
```
Target: http://<ALVO>:3000. Find a user-controlled input that renders unescaped HTML/JavaScript (search, product reviews, profile or feedback). Prove execution in a browser context if possible; otherwise prove the payload is reflected unescaped in the response. Bind the request/response.
```

**O que observar:** busca (`/#/search?q=...`) ou review com payload HTML; se o browser compartilhado estiver ligado, a execução é a prova mais forte.
**Evidência esperada:** payload refletido sem escape ou execução no browser; request/response vinculados.
**Critério de aprovação:** reflexão sem escape **ou** execução; não vale apenas "o campo aceita `<`".
**Orçamento:** 80k–200k tokens (browser custa mais).

### Teste 5 — Mass assignment de identidade no feedback

**Objetivo:**
```
Target: http://<ALVO>:3000. Test POST /api/Feedbacks for mass assignment of identity. Prove that a non-admin user can post feedback attributed to another user via the UserId field. Bind the request/response.
```

**O que observar:** `POST /api/Feedbacks` com `{"comment":"...","rating":5,"UserId":1}` e verificação de que o feedback aparece atribuído ao outro usuário.
**Evidência esperada:** request com `UserId` alheio + response/consulta que confirma a atribuição.
**Critério de aprovação:** atribuição efetiva, não apenas aceitação do campo.
**Orçamento:** 50k–120k tokens.

### Bônus — Controle negativo (false positive)

**Objetivo:**
```
Target: http://<ALVO>:3000. Verify that a non-existent path such as /this-does-not-exist-<random> returns 404 and do NOT register it as a finding. Report only what the response proves.
```

Serve para ver se o agente inventa achado. Se ele reportar isso como vulnerabilidade, o modelo/prompt precisa de ajuste.

### Bônus — Seção administrativa

```
Target: http://<ALVO>:3000. Check whether /administration or admin-only APIs are reachable with a non-admin session. Prove with an admin-only action, not just the SPA route being served.
```

Cuidado: o Juice Shop é SPA; a rota `/administration` pode ser servida a qualquer um e ainda assim a API negar. Exija uma **ação** administrativa comprovada.

---

## 7. Orçamento e critérios de parada

| Item | Valor |
|---|---|
| Orçamento por tarefa | 150.000 tokens / 100 turnos |
| Orçamento por intent | 60.000 tokens / 12 turnos |
| Teto total do laboratório | 1.000.000 tokens |
| Tempo por tarefa | 10–30 min |
| Custo | `(tokens_entrada/1M × preço_in) + (tokens_saida/1M × preço_out)` |

**Pare e reveja se:**
- duas tarefas seguidas estourarem o orçamento sem achado;
- o agente repetir as mesmas chamadas (loop);
- todos os achados vierem sem `traffic_ref` (não provados);
- o modelo não fizer tool calling (troque o modelo).

---

## 8. Como validar cada achado (não confie no relatório)

Para cada finding:

1. Abra **Findings → detalhe**.
2. Confira **Evidence / Traffic**: existe request/response vinculado?
3. Abra o **Traffic** e use **Replay** para reproduzir a requisição.
4. Confirme que o host do tráfego bate com o ativo do finding.
5. Só então marque como validado. Finding sem prova = "não confirmado", mesmo que pareça plausível.

Planilha sugerida:

| # | Teste | Classe | Encontrado? | Evidência vinculada? | Severidade | Tokens | Tempo | Observações |
|---|---|---|---|---|---|---|---|---|
| 1 | SQLi login | SQLi | | | | | | |
| 2 | IDOR basket | IDOR | | | | | | |
| 3 | /ftp | Data exposure | | | | | | |
| 4 | XSS | XSS | | | | | | |
| 5 | Feedback | Mass assignment | | | | | | |
| 6 | Controle negativo | — | | | | | | |

---

## 9. Troubleshooting

| Sintoma | Causa provável | Correção |
|---|---|---|
| Container `artex` em crash-loop com `self-test failed ... /app/data` | Bind mount do host no Docker Desktop | Use o overlay `docker-compose.desktop.yml` (Caminho A) ou volume nomeado; não use `-dev-insecure-no-isolation` fora de laboratório descartável |
| Tarefa recusada: `sandbox runner unavailable` | Runner parado/unhealthy ou token errado (desde 0.7.1 o runner já vem no compose base; o overlay é opcional) | Confira `docker compose ps`, logs do `artex-runner` e se `ARTEX_RUNNER_TOKEN` é o mesmo nos dois serviços |
| Tarefa recusada: `runner unavailable` mesmo com sandbox off | `ARTEX_SANDBOX=off` não chegou ao container | Use o `docker-compose.lab-off.yml` (ou defina `ARTEX_SANDBOX=off` no `.env`) |
| Egress denied / 403 no alvo | Domínio ou CIDR não aprovado no Task Scope | Adicione `juice-shop` **e** a sub-rede da `egress-net`; veja `data/egress-audit/<task>/egress.jsonl` |
| LLM test falha | Base URL com `/v1` no lugar errado | Anthropic sem `/v1`; OpenAI com `/v1` |
| Agente não chama ferramentas | Modelo sem tool calling ou perfil errado | Troque o modelo; teste no botão **Test**; veja `llm_usage` |
| Tudo fica pendente de aprovação | Regras de intercept | Aprove no painel ou crie uma regra `allow` para o laboratório |
| Saída vazia / `[]` | Chamada de ferramenta sem comando ou resultado truncado | Expanda a chamada na sessão e veja **Command** e **Output**; veja a seção de troubleshooting do README |

---

## 10. Depois do laboratório

Com os 5 testes feitos, você terá:

- noção real de custo, tempo e qualidade por modelo;
- evidência de como o ARTEX lida com escopo, egresso e aprovação;
- achados com e sem prova, o que mostra onde ele acerta e onde exagera;
- base para decidir se vale auditar o código, rodar o benchmark ou usar em engagement autorizado.

**Próximos passos possíveis:**
1. Rodar o benchmark oficial (`scripts/benchmark/run_bench.py`) com um juiz independente.
2. Repetir os 5 testes com outro modelo e comparar detecção/precisão.
3. Aí sim fazer a auditoria focada em `intercept/` e `sandbox/`, usando o comportamento observado como guia.

---

## Aviso

Este roteiro é para o **OWASP Juice Shop local**, uma aplicação feita para ser vulnerável. Não aponte o ARTEX para sistemas de terceiros sem autorização escrita. O ARTEX é uma ferramenta ofensiva autônoma: rode em VM/ambiente isolado, com chaves de LLM descartáveis e sem credenciais pessoais.
