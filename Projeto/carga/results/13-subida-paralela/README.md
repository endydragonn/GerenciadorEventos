# 13 — Subida em paralelo: microsserviços × monólito

O mesmo bloco da etapa 12 sobe de uma vez (`up -d --wait`), e depois sobe mais uma réplica de cada serviço Java ao mesmo tempo. Foi medido em 2026-11-30 e 2026-12-01, sem carga. Há dois braços:

- **Base:** o compose como estava. São 2 reps válidas por fase; a série foi interrompida na rep 3 para aplicar a otimização (`brutos/descartados/`).
- **Otimizado:** com `start_interval: 1s` nos healthchecks e sem os 5 `depends_on` que não são dependências de boot:
  - backend → reservation, catalog e identity;
  - reservation → stock;
  - admission → reservation.

  São 5 reps por fase (`otimizado/`). O monólito histórico (2980675) recebeu só o `start_interval` (`carga/consumo/docker-compose.paralelo-mono.yml`).

Os números são mediana (mín–máx), sem a rep 0 de aquecimento. O detalhe por braço está em [`resumo-base.md`](resumo-base.md) e [`resumo-otimizado.md`](resumo-otimizado.md), geradas por `carga/consumo/analisar-paralelo.py`. As curvas de CPU e as linhas do tempo em CSV ficam em `brutos/` e `otimizado/`.

## Resultado

### Tempo até pronto (T_pronto, s)

| etapa | fase | sequencial (etapa 12) | paralelo base | paralelo otimizado | ganho do otimizado |
|---|---|---:|---:|---:|---:|
| bloco | microsserviços | 62,6 | 28,9 | **18,9** (18,0–19,5) | −35% |
| bloco | monólito | 24,5 | 16,2 | **11,2** (11,0–11,3) | −31% |
| bloco | razão M ÷ mono | 2,56× | 1,79× | **1,69×** | |
| +1 de cada | microsserviços | 26,1 | 17,0 | **11,4** (10,5–11,9) | −33% |
| +1 de cada | monólito | 4,7 | 4,5 | **4,5** (4,4–4,5) | 0% |
| +1 de cada | razão M ÷ mono | 5,55× | 3,79× | **2,56×** | |

No braço otimizado, o `--wait` do compose fica perto do T_pronto: 21,2 s nos microsserviços e 7,8 s no monólito. No base eram 34,6 s e 12,8 s.

### Custo de CPU (CPU-s dos containers até pronto)

| etapa | fase | etapa 12 | base | otimizado | pico otimizado (núcleos) |
|---|---|---:|---:|---:|---:|
| bloco | microsserviços | 103,3 | 136,3 | 150,4 | 14,9 |
| bloco | monólito | 29,1 | 30,5 | 29,8 | 5,2 |
| +1 de cada | microsserviços | 74,4 | 99,6 | 113,5 | 14,2 |
| +1 de cada | monólito | 16,8 | 18,1 | 17,8 | 5,3 |

Os microsserviços gastam cerca de **5×** a CPU do monólito para subir o bloco e **6,4×** no +1. O tempo encurtou, mas o trabalho não diminuiu: subir em paralelo custa mais CPU-s que em sequência (+46% no bloco otimizado), porque as JVMs disputam os núcleos.

## Por que ainda leva ~19 s

A linha do tempo da rep típica (`otimizado/servicos-rep4`) mostra onde o tempo vai:

1. **Infra até ~8 s.** O db, o redpanda, o redis e o rabbitmq ficam healthy em 2–4,5 s. O supabase-pooler espera o db e só fica healthy em 8,3 s. Os 4 Java que dependem do pooler só começam depois disso.
2. **JVMs sob disputa de CPU, ~9 s.** Os 6 Java restantes sobem juntos, entre 8,7 e 9,5 s, e chegam a ~15 núcleos de pico. O JVM start de cada um fica **2,4–3,0× mais lento** que na etapa 12, sozinho: o backend vai de 3,5 s para 8,4 s, o catalog de 2,1 s para 6,2 s. No monólito o fator é 1,0×, porque só há uma JVM.

No base, o gargalo era a cadeia de dependências: 5 degraus com healthcheck quantizado em ~5 s. A otimização removeu essa cadeia, e o gargalo passou a ser **CPU**. Encurtar mais exigiria menos JVMs, uma JVM mais leve (CDS/AppCDS, CRaC, native image) ou mais núcleos. O pooler ainda espera o db de propósito.

## Sanidade

- RestartCount somado nas reps válidas: 0 nos dois braços.
- Memória anon em repouso contra a etapa 12, dentro de ±10% (H4):
  - microsserviços: −7,1% no otimizado, −3,1% no base;
  - monólito: +0,7% no otimizado, +2,0% no base.
- Nenhuma rep do braço otimizado foi descartada.

## Método

- **Script.**
  - O `carga/consumo/medir-subida-paralela.sh` mede uma rep, e o `carga/consumo/rodar-subida-paralela.sh` roda a série. A série tem a rep 0 de aquecimento e as reps 1..5, alternando as fases (S, M, S, M...), com pausa entre elas.
  - Tudo roda nos mesmos projects isolados da etapa 12 (`gerenciador-consumo*`, sem porta no host, `down -v` no começo e no fim), com as mesmas imagens. O script confere o ID de cada imagem contra o manifesto da 12.
- **Passos de cada rep.**
  1. **Bloco:** `up -d --wait` com todos os containers da etapa 12 de uma vez.
  2. **+1 de cada:** `up -d --wait --no-deps --no-recreate --scale <svc>=2`.
     - Nos microsserviços, para identity, catalog, reservation, admission, notification e backend (o `stock` é fixo, #231).
     - No monólito, para o backend.
  3. Depois de cada passo, 60 s de assentamento e 30 s de repouso medido.
- **Medidas.**
  - **T_wait:** quanto o `--wait` do compose levou.
  - **T_pronto:** o último "pronto" do bloco, contado desde o `up`. A infra conta pelo evento `health_status: healthy` do Docker. O Java conta pelo `healthy` ou, sem healthcheck (o backend do monólito), pelo "Started" do log.
  - **CPU:** curva de CPU (`cpu.stat` do cgroup v2 a cada 0,5 s, por um amostrador de vida longa); pico em média móvel de 1 s e CPU-s até pronto.
  - **Totais:** o mailpit, o frontend e os `*-seek` ficam fora de todo total, como na etapa 12.
- **Stack nova.**
  - O `notification-seek` do compose falha numa stack sem o tópico `identity.notification`.
  - O kit contorna isso só no override `carga/consumo/docker-compose.paralelo.yml`, que cria o tópico antes do seek.
  - O compose base não foi corrigido (follow-up).
- **Host.** O mesmo da etapa 12: PC host, Docker Desktop 29.8.2 (WSL2, 16 vCPU), sem nada mais rodando.
- **Rastreabilidade.** Commits, imagens e sha256 dos scripts e do compose de cada braço estão no [`manifesto.txt`](manifesto.txt).

## Ressalvas

- **O braço base tem só 2 reps por fase.** A série foi interrompida para aplicar a otimização. O mín–máx dele é estreito, mas é amostra pequena.
- **"Sequencial (etapa 12)" não é a mesma medida.** Na etapa 12, é a soma dos "pronto" de cada container subido sozinho. Serve de referência, não de controle.
- **O monólito é histórico (2980675).** Ele não ganhou o corte de `depends_on`, porque não tinha os serviços. Ganhou só o `start_interval`, por override do kit, sem mudar o compose dele.

## Reproduzir

Em `Projeto/`, com as imagens do manifesto da etapa 12 e um worktree em 2980675 (com os dois `.env`):

```
MONO_DIR=<worktree em 2980675, formato C:/…>/Projeto ./carga/consumo/rodar-subida-paralela.sh carga/results/13-subida-paralela/otimizado
python carga/consumo/analisar-paralelo.py carga/results/13-subida-paralela/otimizado carga/results/12-consumo-subida/brutos > carga/results/13-subida-paralela/resumo-otimizado.md
```

O braço base precisa do compose de antes da etapa 13 (o `09ff615`). Uma série completa (6 pares) leva ~65 min.

## Arquivos

- `brutos/` e `otimizado/`: uma pasta por fase e rep, cada uma com:
  - `repouso.csv`, `eventos.csv`, `serie-*.csv`, `tempos.csv`, `containers.csv`, `logs/`;
  - os CSVs de curva e de linha do tempo gerados pela análise.
- `brutos/descartados/`: a rep interrompida do braço base.
- `resumo-base.md` e `resumo-otimizado.md`: as tabelas completas, geradas pelo `analisar-paralelo.py`.
- `manifesto.txt`: imagens, commits e hashes.
