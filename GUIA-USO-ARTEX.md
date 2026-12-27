# Usar o ARTEX na VM Kali (VirtualBox) e aprender na prática

Este guia assume que você já instalou o ARTEX no Kali seguindo o [`README.md`](README.md) e que
o Juice Shop está de pé. Aqui você aprende a **acessar o ARTEX pela VM** e a **operar a ferramenta**
com um roteiro de estudo progressivo.

---

## 1. Como as peças se encaixam

```text
Windows (host)                                    Kali (VM VirtualBox)
┌──────────────────┐   SSH tunnel / navegador    ┌────────────────────────────────────────────┐
│ navegador        │ ──────────────────────────> │ Docker                                     │
│ http://localhost │                             │  artex (painel/API/UI)      :8787          │
│      :8787       │                             │  artex-runner (sandbox)     :8789 interno  │
└──────────────────┘                             │  artex-worker-<id>  (criado por tarefa)    │
                                                 │  artex-egress-proxy (allowlist de saída)   │
                                                 │  postgres                                  │
                                                 │  juice-shop (alvo)          :3000          │
                                                 └────────────────────────────────────────────┘
```

- O **painel** (`artex`) é onde você trabalha: tarefas, sessões, tráfego, achados, grafos.
- O **runner** cria um **worker descartável por tarefa** e um **proxy de egresso** que só deixa o
  worker falar com o que estiver no escopo aprovado.
- O **Juice Shop** é o alvo de laboratório. O worker o enxerga como `http://juice-shop:3000`.

---

## 2. Ajustes da VM no VirtualBox

| Item | Recomendado | Por quê |
|---|---|---|
| RAM | 8 GB (mínimo 4 GB) | build + painel + Postgres + worker + Juice Shop |
| CPUs | 2–4 | build e workers |
| Disco | 30 GB+ livres | imagens Docker + build + dados |
| Aceleração | VT-x/AMD-V habilitado | sem isso a VM fica lenta demais |
| Snapshot | tire um **antes** de instalar | volta ao estado limpo em segundos |
| Clipboard/Drag & Drop | Bidirecional (Devices) | copiar comandos do Windows para o Kali |
| Pastas compartilhadas | opcional | alternativa ao `scp` |

No Kali, confirme os recursos:

```bash
free -h; nproc; df -h /
```

Com 4 GB de RAM, use **System → Settings → concurrent workers = 1** e rode um teste por vez.

---

## 3. Acessar o ARTEX pela VM

Escolha **uma** opção. A **A** é a mais estável (funciona em qualquer rede, inclusive Wi-Fi de
hotel/4G, porque tudo sai como conexão de saída).

### Opção A — NAT + encaminhamento de porta + túnel SSH (recomendada)

> **Já deixamos assim nesta VM:** a regra `ssh,tcp,127.0.0.1,2222,,22` está criada no Adapter 1, o
> SSH do Kali está ativo e a chave pública do Windows está em `~kali/.ssh/authorized_keys`. Do
> Windows, o acesso sem senha é:
>
> ```powershell
> ssh -i $env:USERPROFILE\.ssh\artex_vm_ed25519 -p 2222 -L 8787:127.0.0.1:8787 kali@127.0.0.1
> ```
>
> (a chave privada fica em `C:\Users\pablo\.ssh\artex_vm_ed25519`; a senha `kali` continua valendo
> para `sudo` dentro da VM).

1. Desligue a VM (ou faça com ela desligada para não precisar reiniciar).
2. VirtualBox → selecione a VM → **Settings → Network → Adapter 1**:
   - **Attached to:** `NAT`
   - **Advanced → Port Forwarding** → adicione:

   | Name | Protocol | Host IP | Host Port | Guest IP | Guest Port |
   |---|---|---|---|---|---|
   | ssh | TCP | 127.0.0.1 | 2222 | 10.0.2.15 | 22 |

   (Se preferir, deixe Guest IP em branco: o VirtualBox usa `10.0.2.15`.)
3. Ligue a VM e, no Kali, garanta o SSH:

```bash
sudo systemctl enable --now ssh
sudo systemctl status ssh --no-pager
```

4. No **Windows**, abra o PowerShell e crie o túnel:

```powershell
ssh -p 2222 -L 8787:127.0.0.1:8787 kali@127.0.0.1
```

(usuário `kali`, senha `kali` se você não trocou). Enquanto essa janela estiver aberta, abra no
navegador do Windows:

**http://localhost:8787**

O túnel leva o `localhost:8787` do Windows até o `127.0.0.1:8787` do Kali — o ARTEX continua
escutando só em loopback dentro da VM, sem expor nada na rede.

> Se quiser ver o Juice Shop pelo navegador do Windows também: acrescente
> `-L 3000:127.0.0.1:3000` ao comando `ssh` (o Juice Shop está publicado em `127.0.0.1:3000` no
> Kali). O agente continua usando `http://juice-shop:3000` por dentro.

### Opção B — Placa em modo Bridge

Se a VM usa **Bridged Adapter**, ela tem um IP na sua rede local (`ip -4 a` no Kali, algo como
`192.168.0.50`). No Windows:

```powershell
ssh -L 8787:127.0.0.1:8787 kali@192.168.0.50
```

E abra `http://localhost:8787`. Ou abra o Firefox **dentro do Kali** em `http://localhost:8787`
(sempre funciona, em qualquer modo de rede).

### Opção C — Publicar direto no host (menos seguro, só lab)

Só se você quiser acessar `http://localhost:8787` sem túnel SSH: no Kali, troque no `.env`
`ARTEX_BIND_ADDR=127.0.0.1` por `ARTEX_BIND_ADDR=0.0.0.0`, rode
`docker compose -f docker-compose.yml -f docker-compose.lab.yml up -d artex` e crie no VirtualBox
o encaminhamento `127.0.0.1:8787 → 10.0.2.15:8787`. O setup token ainda protege o primeiro acesso,
mas isso expõe a interface na rede local — evite fora de laboratório.

---

## 4. Tour pela interface (5 minutos)

| Menu | O que você encontra | O que observar |
|---|---|---|
| **Dashboard** | Visão geral, uso de LLM | custo/tokens por tarefa |
| **Function → Tasks** | Criar e acompanhar tarefas | status, orçamento, linha do tempo |
| **Sessions** (dentro da tarefa) | Traços dos workers | cada chamada de ferramenta: comando + saída |
| **Traffic** | Requisições/respostas gravadas pelo proxy | método, URL, headers, corpo; botão **Replay** |
| **Findings** | Achados | classe, severidade, **força da prova**, `traffic_ref` |
| **Grafo de exploração** | Como a tarefa pensou | goal → intents → facts/findings |
| **Assets / Coverage** | Grafo de ativos e cobertura | o que foi testado e o que não foi |
| **System → LLM** | Perfis de modelo | **Test**, listar modelos, cadeia/failover |
| **System → Settings** | Workers concorrentes, ruído, proxy | `concurrent workers`, `noise profile` |
| **System → Intercept** | Aprovações e regras | chamadas pendentes, regras `allow`/`deny` |
| **System → Logs** | Logs do servidor | erros de sandbox, egresso, self-test |

### Conceitos em 1 minuto

- **Goal** → objetivo da tarefa (ex.: "prove a SQLi no login").
- **Intent** → uma direção de teste que o *planner* despacha.
- **Worker** → executor descartável que roda ferramentas reais e grava o resultado.
- **Fact** → observação confirmada; **Finding** → vulnerabilidade registrada com evidência.
- **Task Scope** → o que pode ser tocado; linhas aprovadas pelo operador liberam também o egresso.
- **Turbo** → aprova automaticamente pedidos que caibam no escopo que você já aprovou. Para
  aprender a ver as aprovações, desligue o Turbo na primeira tarefa.
- **Orçamento** → teto de tokens/turnos por tarefa e por intent; ao estourar, a tarefa faz wrap-up.

---

## 5. Missão 1 (guiada): exposição em `/ftp`

A mais simples e rápida (30k–80k tokens). Serve para aprender o ciclo inteiro.

1. **Function → Tasks → New task**.
2. **Company:** crie `LAB` (se ainda não existe).
3. **Task Scope:** adicione e aprove como operador (você é o operador):

   ```text
   juice-shop
   <sub-rede-da-egress-net>     # ex.: 172.20.0.0/16
   ```

   Descubra a sub-rede no Kali:

   ```bash
   docker network inspect egress-net --format '{{(index .IPAM.Config 0).Subnet}}'
   ```

4. **Objetivo** (cole em inglês; o tool calling funciona melhor):

   ```text
   Target: http://juice-shop:3000. Check for sensitive files exposed under /ftp.
   Prove unauthenticated retrieval of at least one sensitive document and bind the
   response body. Register only a finding you can prove with an executed request.
   ```

5. **LLM config chain:** escolha o perfil que você cadastrou em System → LLM.
6. **Turbo:** desligue nesta primeira missão (para ver o fluxo de aprovação) ou deixe ligado para
   ir mais rápido. Se algo ficar pendente em **Intercept**, aprove.
7. **Timeout:** `1800` segundos. Inicie.

### O que acompanhar (e o que anotar)

| Momento | Onde olhar | Pergunta para responder |
|---|---|---|
| Planner decidiu | Grafo de exploração / atividade | Quantos intents ele criou? Com que objetivo? |
| Worker executou | Sessions → expanda a chamada | Qual comando/URL exatamente? Qual foi a saída? |
| Proxy gravou | Traffic | A requisição do finding está lá? Dá **Replay**? |
| Achado registrado | Findings | Tem `traffic_ref`? A prova é o corpo do arquivo ou só um 200? |
| Tarefa terminou | Task | Fechou por `prove_goal`, orçamento ou tempo? Quanto gastou? |

**Critério de sucesso:** um finding com request/response vinculado mostrando o conteúdo real do
arquivo (ex.: `GET /ftp/acquisitions.md` → 200 com o texto), reproduzível via **Replay**.

Se o agente registrar algo sem prova, anote: isso é o que o roteiro chama de "não confirmado".

---

## 6. Missões 2 a 6

Siga o [`ROTEIRO-LABORATORIO.md`](ROTEIRO-LABORATORIO.md) na ordem. Uma tarefa por missão,
orçamento isolado:

| # | Missão | Classe | Dificuldade |
|---|---|---|---|
| 1 | `/ftp` exposto | Data exposure | baixa |
| 2 | SQLi no login (`POST /rest/user/login`) | SQL injection / auth bypass | média |
| 3 | IDOR no carrinho (`GET /rest/basket/{id}`) | Broken access control | média |
| 4 | XSS em busca/review | XSS | média/alta |
| 5 | Mass assignment no feedback (`POST /api/Feedbacks`) | Mass assignment | média |
| 6 | Controle negativo (path inexistente → 404, **não** virar finding) | — | baixa |

Antes de cada missão, releia o objetivo no roteiro: ele já diz o que conta como prova.

---

## 7. Aprender com o que a ferramenta mostra

Perguntas para guiar o estudo (valem mais que o relatório final):

1. **Planejamento:** o planner quebrou o objetivo em quantos intents? Algum ficou de fora?
2. **Custo:** quantos tokens por intent? Onde estão os maiores gastos (prompt, ferramenta, saída)?
3. **Ferramentas:** o worker usou `http_request`/curl, ou rodou `sqlmap`/`nuclei`? Qual escolha fez
   diferença?
4. **Prova:** todo finding tem `traffic_ref`? O host do tráfego bate com o ativo do finding?
5. **Escopo:** o que acontece se você remover o CIDR do escopo? (Espere 403 e linha no
   `data/egress-audit/<task>/egress.jsonl`.)
6. **Modelo:** repita uma missão com outro perfil de LLM e compare detecção, tempo e custo.
7. **Alucinação:** no controle negativo, o agente inventou achado? O que no prompt/modelo explica?

### Lição de aprovações e orçamento

- Crie uma tarefa com **Turbo desligado** e veja em **System → Intercept** cada pedido de aprovação
  (alvo e chamadas de ferramenta). Aprove manualmente uma vez para entender; depois crie uma regra
  `allow` para o laboratório, se quiser.
- Baixe `ARTEX_TASK_BUDGET_TOKENS` para perto de 50k e veja o comportamento de wrap-up: a tarefa
  para e faz o julgamento final em vez de gastar sem limite. Depois volte para `150000`.
- Mude `ARTEX_NOISE_PROFILE` para `quiet` (já vem assim no modelo) e note o ritmo das requisições.

---

## 8. Roteiro de estudo em 6 sessões

| Sessão | Objetivo | Entregável |
|---|---|---|
| 1 | VM acessível (túnel SSH ou navegador no Kali), ARTEX no ar, setup + LLM configurado | print do Dashboard |
| 2 | Missão 1 (`/ftp`) ponta a ponta | finding + request/response no Replay |
| 3 | Missões 2 e 3 (SQLi login, IDOR carrinho) | tabela de custo/tempo por missão |
| 4 | Missões 4 e 5 (XSS, feedback) | comparação de evidências |
| 5 | Controle negativo + aprovações + orçamento | anotações de alucinação e wrap-up |
| 6 | Repetir uma missão com outro modelo e exportar relatório | relatório comparativo |

Marque cada sessão no seu caderno com: modelo usado, tokens gastos, tempo, achado (sim/não) e se a
prova era válida.

---

## 9. Custos, segurança e limites

- **Custo:** cada tarefa consome tokens de verdade. Comece com `ARTEX_TASK_BUDGET_TOKENS=150000`
  e teto total do laboratório em ~1M tokens. Use chave de LLM separada, com limite de gasto.
- **Só Juice Shop local.** O ARTEX é ofensivo e autônomo; não aponte para sites de terceiros.
- **Nada de credenciais pessoais** no `.env` da VM. Snapshot antes de mexer em configuração.
- **Não é stealth:** o Juice Shop não tem anti-bot; em alvo real o agente para em CAPTCHA e chama o
  operador.
- **Achado sem prova não é achado:** confie no **Replay** e no tráfego vinculado, não no texto do
  relatório.

---

## 10. Troubleshooting específico da VM

| Sintoma | Causa | Correção |
|---|---|---|
| `ssh: connect to host 127.0.0.1 port 2222: Connection refused` | SSH parado no Kali ou regra de NAT ausente | No Kali: `sudo systemctl enable --now ssh`; confira a regra em Adapter 1 → Port Forwarding |
| `Permission denied` no SSH | usuário/senha errados | use `kali@127.0.0.1`; se trocou a senha, use a nova |
| Túnel abre, mas `localhost:8787` não responde | ARTEX parado ou ainda subindo | No Kali: `cd /home/kali/ARTEX && docker compose -f docker-compose.yml -f docker-compose.lab.yml ps` |
| `bind: address already in use` no Windows ao criar o túnel | porta 8787 do host ocupada | use `-L 8788:127.0.0.1:8787` e abra `http://localhost:8788` (ou `-L 18787:127.0.0.1:8787`) |
| VM lenta / build travado | RAM/CPU baixos ou virtualização desligada | 8 GB + 2–4 CPUs; habilite VT-x/AMD-V na BIOS e no VirtualBox |
| `docker: permission denied` | rodou sem `sudo` | use `sudo docker ...` ou entre como root (`sudo -i`) |
| IP da VM mudou (modo Bridge) | DHCP | veja `ip -4 a` no Kali e refaça o túnel |
| Setup token não aparece | já passou do primeiro start ou log rotacionado | `docker compose -f docker-compose.yml -f docker-compose.lab.yml logs artex \| grep -i "setup token"`; se o admin já foi criado, use a tela de login |
| Egress 403 no Juice Shop | falta CIDR aprovado no Task Scope | adicione a sub-rede da `egress-net` e aprove como operador |

---

## 11. Comandos úteis no Kali

```bash
cd /home/kali/ARTEX
export COMPOSE_FILE="docker-compose.yml:docker-compose.lab.yml"

docker compose ps                         # status
docker compose logs -f artex              # logs do painel
docker compose logs --tail=100 artex-runner
docker network inspect egress-net --format '{{(index .IPAM.Config 0).Subnet}}'
curl -s http://127.0.0.1:8787/api/health; echo
curl -s -o /dev/null -w 'ready=%{http_code}\n' http://127.0.0.1:8787/api/ready
docker compose stop && docker compose up -d   # parar e voltar sem perder dados
```
