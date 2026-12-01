#!/usr/bin/env bash
# Etapa 13: mede a subida EM PARALELO do bloco inteiro (um `up -d --wait`, o compose decide a ordem pelo depends_on) e depois
# o +1 de cada serviço de uma vez (`--scale`), num project isolado e com volumes novos. Irmão do medir-consumo.sh (etapa 12),
# que fica intocado (hash congelado no manifesto da etapa 12).
#
#   carga/consumo/medir-subida-paralela.sh servicos <rep> <saida>
#   MONO_DIR=<worktree em 2980675, formato E:/...>/Projeto carga/consumo/medir-subida-paralela.sh monolito <rep> <saida>
#   MEDIR_VAZIO=1 ...   mede também o passo "vazio" (só a VM e os amostradores), uma vez por fase
#
# Rodar de Projeto/. Saída em <saida>/<fase>-rep<rep>/ (numa falha, vai para <saida>/descartados/<fase>-rep<rep>-<hora>/ com motivo.txt):
#   repouso.csv       formato longo da etapa 12 (passos vazio?/bloco/mais1; novo=1 = container criado naquele passo)
#   eventos.csv       docker events (TimeNano do daemon, nome, ação): start, die, health_status
#   serie-bloco.csv, serie-mais1.csv   t_vm,id,usage_usec de cada cgroup /docker/<id> e da raiz (id=ROOT), a cada SERIE s
#   tempos.csv        relógio de parede do host em volta de cada `up --wait` + offset VM−host (para levar t0 ao relógio da VM)
#   containers.csv    id, nome, serviço, imagem, RestartCount, exit code de todos os containers do project
#   logs/<nome>.log   docker logs -t (timestamps do daemon; o "Started X in N seconds" dá o JVM start e o pronto dos Java)
# A análise (pico, CPU-s, pronto por container, caminho crítico) é do analisar-paralelo.py.
#
# Amostradores (fora do project): o mesmo alpine da etapa 12 para o repouso (cgroup v2, mediana de JANELA s a cada AMOSTRA s,
# depois de ASSENTAR s) e um bash da imagem do redpanda (tem $EPOCHREALTIME; o date do busybox não tem fração de segundo) para a
# série, num único `docker exec` que varre /sys/fs/cgroup/docker/*/ a cada tick (os containers ainda não existem no t0).
set -euo pipefail
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
FASE=${1:?fase: servicos|monolito} REP=${2:?rep} SAIDA=${3:?pasta de saída}
ASSENTAR=${ASSENTAR:-60} JANELA=${JANELA:-30} AMOSTRA=${AMOSTRA:-2} ESPERA=${ESPERA:-300} SERIE=${SERIE:-0.5} POS=${POS:-10}
MEDIR_VAZIO=${MEDIR_VAZIO:-0}
AQUI=$(cd "$(dirname "$0")" && { pwd -W 2>/dev/null || pwd; })
MANIFESTO=${MANIFESTO:-carga/results/12-consumo-subida/manifesto.txt}
DIR="$SAIDA/$FASE-rep$REP"
AMOSTRADOR=consumo-amostrador SERIADOR=consumo-seriador
JAVA=" identity catalog stock reservation admission notification backend "
aleatorio() { head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n'; }

case $FASE in
  servicos)
    PROJ=gerenciador-consumo
    ARQS=(-f docker-compose.yml -f "$AQUI/docker-compose.consumo.yml" -f "$AQUI/docker-compose.paralelo.yml")
    BLOCO=(db supabase-pooler redpanda redis rabbitmq mailpit identity catalog stock reservation admission notification backend frontend)
    MAIS1=(identity catalog reservation admission notification backend) # stock é 1 réplica fixa (#231)
    export INTERNAL_API_TOKEN=consumo-token-de-teste REDIS_PASSWORD=$(aleatorio) RABBITMQ_USER=consumo RABBITMQ_PASSWORD=$(aleatorio)
    export SLIM_TAG=${SLIM_TAG:-consumo}
    ;;
  monolito)
    : "${MONO_DIR:?MONO_DIR = pasta Projeto do worktree em 2980675}"
    PROJ=gerenciador-consumo-mono
    ARQS=(-f "$MONO_DIR/docker-compose.yml" -f "$AQUI/docker-compose.consumo-mono.yml" -f "$AQUI/docker-compose.paralelo-mono.yml")
    BLOCO=(db supabase-pooler redpanda backend)
    MAIS1=(backend)
    ;;
  *) echo "fase inválida: $FASE" >&2; exit 2 ;;
esac
dc() { docker compose -p "$PROJ" "${ARQS[@]}" "$@"; }
agora() { date +%s.%N; }
dif() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.3f", b-a}'; } # printf: o print do awk usa %.6g e arredonda o epoch
log() { echo "[$(date +%T)] $*"; }

# --- conferências antes de tocar em qualquer coisa ---
[ -e "$DIR" ] && { echo "$DIR já existe; apague ou use outro rep" >&2; exit 1; }
outros=$(docker ps -q | wc -l)
[ "$outros" = 0 ] || { echo "há $outros container(s) rodando; o host precisa estar vazio" >&2; docker ps --format '{{.Names}}' >&2; exit 1; }
for img in $(dc config --images "${BLOCO[@]}"); do # mesmas imagens da etapa 12 (IDs do manifesto)
  esperado=$(awk -v i="$img" '$1 == i && $2 == "->" {print $3}' "$MANIFESTO")
  [ -z "$esperado" ] && esperado=$(awk -v i="${img%:latest}" '$1 == i && $2 == "->" {print $3}' "$MANIFESTO")
  atual=$(docker image inspect -f '{{.Id}}' "$img" 2>/dev/null || echo ausente)
  [ "$atual" = "$esperado" ] || { echo "imagem $img: $atual, esperado ${esperado:-<fora do manifesto>}" >&2; exit 1; }
done

derrubar() {
  docker ps -aq --filter "label=com.docker.compose.project=$PROJ" | xargs -r docker rm -f >/dev/null
  dc down -v --remove-orphans >/dev/null 2>&1 || true
}
EV_PID="" OK=0 CRIADO=0
coletar() { # containers.csv + logs; roda antes do down, no sucesso e na falha
  mkdir -p "$DIR/logs"
  echo "id,nome,servico,imagem,restarts,exit_code,status" >"$DIR/containers.csv"
  docker ps -aq --no-trunc --filter "label=com.docker.compose.project=$PROJ" | while read -r c; do
    docker inspect -f '{{.Id}},{{.Name}},{{index .Config.Labels "com.docker.compose.service"}},{{.Image}},{{.RestartCount}},{{.State.ExitCode}},{{.State.Status}}' "$c" | sed 's#,/#,#' >>"$DIR/containers.csv"
    docker logs -t "$c" >"$DIR/logs/$(docker inspect -f '{{.Name}}' "$c" | tr -d /).log" 2>&1 || true
  done
}
encerrar() {
  local rc=$?
  [ -n "$EV_PID" ] && kill "$EV_PID" 2>/dev/null || true
  if [ "$OK" != 1 ] && [ "$CRIADO" = 1 ]; then
    coletar || true
    echo "rc=$rc ${MOTIVO:-erro inesperado (ver o log da execução)}" >"$DIR/motivo.txt"
    mkdir -p "$SAIDA/descartados"; mv "$DIR" "$SAIDA/descartados/$FASE-rep$REP-$(date +%H%M%S)"
    log "rep DESCARTADA: ${MOTIVO:-rc=$rc}"
  fi
  derrubar; docker rm -f "$AMOSTRADOR" "$SERIADOR" >/dev/null 2>&1 || true
}
trap encerrar EXIT
falhar() { MOTIVO=$1; echo "$1" >&2; exit 1; }

# --- repouso: copiado do medir-consumo.sh (etapa 12), com "novo" = conjunto de containers ---
declare -A CG NOME NOVO
CIDS=()
cgroup_de() { docker exec "$AMOSTRADOR" sh -c "find /cg -maxdepth 6 -type d -name '*$1*' 2>/dev/null | awk '{print length, \$0}' | sort -n | head -1 | cut -d' ' -f2-"; }
acompanhar_project() { # passa a acompanhar todo container do project rodando ainda não acompanhado; marca-os como novos
  local c d; NOVO=()
  for c in $(docker ps -q --no-trunc --filter "label=com.docker.compose.project=$PROJ"); do
    [ -n "${CG[$c]:-}" ] && continue
    d=$(cgroup_de "$c"); [ -n "$d" ] || falhar "cgroup do container $c não encontrado"
    CG[$c]=$d; NOME[$c]=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' "$c"); NOVO[$c]=1; CIDS+=("$c")
  done
}
ler_todos() {
  local args="" c
  for c in "${CIDS[@]}"; do args+="$c=${CG[$c]} "; done
  docker exec "$AMOSTRADOR" sh -c 'for p in '"$args"'; do c=${p%%=*}; d=${p#*=}; [ -f $d/cpu.stat ] || continue
    u=$(awk "/^usage_usec/{print \$2}" $d/cpu.stat); m=$(cat $d/memory.current); a=$(awk "/^anon /{print \$2}" $d/memory.stat)
    echo "$c $u $m $a"; done
    awk "/^MemTotal/{t=\$2} /^MemAvailable/{a=\$2} END{print \"VM\", 0, (t-a)*1024, 0}" /proc/meminfo'
}
PASSO=0
registrar() { # $1 rótulo
  local rot=$1 tmp ini fim t_ini t_fim i nomes="" novos="" c
  log "  assentando ${ASSENTAR}s e medindo ${JANELA}s ($rot)"
  sleep "$ASSENTAR"
  tmp=$(mktemp)
  t_ini=$(agora); ini=$(ler_todos)
  for ((i = 0; i < JANELA / AMOSTRA; i++)); do ler_todos >>"$tmp"; sleep "$AMOSTRA"; done
  t_fim=$(agora); fim=$(ler_todos)
  for c in "${CIDS[@]}"; do nomes+="$c=${NOME[$c]} "; [ -n "${NOVO[$c]:-}" ] && novos+="$c "; done
  awk -v rep="$REP" -v passo="$PASSO" -v rot="$rot" -v novos="$novos" -v dt="$(dif "$t_ini" "$t_fim")" -v nomes="$nomes" -v ini="$ini" -v fim="$fim" '
    function mediana(s,   v, n) { n = split(s, v, " "); asort(v); return n % 2 ? v[(n + 1) / 2] : (v[n / 2] + v[n / 2 + 1]) / 2 }
    BEGIN {
      n = split(nomes, p, " "); for (i = 1; i <= n; i++) { split(p[i], q, "="); svc[q[1]] = q[2] }; svc["VM"] = "VM"
      n = split(novos, p, " "); for (i = 1; i <= n; i++) novo[p[i]] = 1
      n = split(ini, l, "\n"); for (i = 1; i <= n; i++) { split(l[i], f, " "); u0[f[1]] = f[2] }
      n = split(fim, l, "\n"); for (i = 1; i <= n; i++) { split(l[i], f, " "); u1[f[1]] = f[2] }
    }
    { mem[$1] = mem[$1] " " $3; anon[$1] = anon[$1] " " $4 }
    END {
      for (c in mem) {
        cpu = (c == "VM" || !(c in u0) || !(c in u1)) ? "" : sprintf("%.2f", (u1[c] - u0[c]) / (dt * 1e6) * 100)
        printf "%s,%s,%s,%s,%s,%d,,,,%s,%.1f,%.1f\n", rep, passo, rot, svc[c], substr(c, 1, 12), (c in novo), cpu, mediana(mem[c]) / 1048576, mediana(anon[c]) / 1048576
      }
    }' "$tmp" | sort -t, -k4,4 >>"$DIR/repouso.csv"
  rm -f "$tmp"; NOVO=()
  PASSO=$((PASSO + 1))
}

# --- série de CPU (um exec só, varre os cgroups a cada tick; para com um arquivo-sinal) ---
SER_PID=""
serie_iniciar() { # $1 arquivo
  docker exec "$SERIADOR" rm -f /tmp/parar
  docker exec "$SERIADOR" bash -c 'while [ ! -e /tmp/parar ]; do t=$EPOCHREALTIME
      read -r k u </cg/cpu.stat; echo "$t,ROOT,$u"
      for d in /cg/docker/*/; do [ -f ${d}cpu.stat ] || continue; read -r k u <${d}cpu.stat; i=${d%/}; echo "$t,${i##*/},$u"; done
      sleep '"$SERIE"'; done' >"$1" &
  SER_PID=$!
}
serie_parar() { docker exec "$SERIADOR" touch /tmp/parar; wait "$SER_PID"; }
offset_vm() { # relógio da VM − relógio do host, em s (ponto médio de um exec)
  local h1 v h2; h1=$(agora); v=$(docker exec "$SERIADOR" bash -c 'echo $EPOCHREALTIME'); h2=$(agora)
  awk -v a="$h1" -v v="$v" -v b="$h2" 'BEGIN{printf "%.6f", v - (a + b) / 2}'
}
esperar_java() { # $1 t0 host: espera o "Started X in N seconds" de todo container Java do project (o monólito não tem healthcheck)
  local t0=$1 c svc falta
  while :; do
    falta=0
    for c in $(docker ps -aq --no-trunc --filter "label=com.docker.compose.project=$PROJ"); do
      svc=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' "$c")
      [[ $JAVA == *" $svc "* ]] || continue
      docker logs "$c" 2>&1 | grep -qE 'Started [A-Za-z0-9]+ in [0-9.]+ seconds' || falta=1
    done
    [ $falta = 0 ] && break
    awk -v a="$t0" -v n="$(agora)" -v e="$ESPERA" 'BEGIN{exit !(n - a > e)}' && falhar "algum Java sem 'Started' em ${ESPERA}s"
    sleep 1
  done
}
etapa() { # $1 rótulo, $2.. argumentos do `up`
  local rot=$1 t0 t1 off rc; shift
  serie_iniciar "$DIR/serie-$rot.csv"
  off=$(offset_vm); sleep 1
  log "$rot: up -d --wait $*"
  t0=$(agora); rc=0
  dc up -d --wait --wait-timeout "$ESPERA" --no-build --pull never "$@" >"$DIR/up-$rot.log" 2>&1 || rc=$?
  t1=$(agora)
  [ $rc = 0 ] || { serie_parar; falhar "$rot: up --wait saiu com $rc ($(tail -1 "$DIR/up-$rot.log"))"; }
  esperar_java "$t0"
  local tj; tj=$(agora)
  sleep "$POS"; serie_parar
  echo "$FASE,$REP,$rot,$t0,$off,$(dif "$t0" "$t1"),$(dif "$t0" "$tj")" >>"$DIR/tempos.csv"
  log "  $rot: --wait em $(dif "$t0" "$t1") s; todos os Java com Started em $(dif "$t0" "$tj") s"
}

# --- execução ---
log "fase=$FASE rep=$REP project=$PROJ saída=$DIR"
derrubar
docker rm -f "$AMOSTRADOR" "$SERIADOR" >/dev/null 2>&1 || true
mkdir -p "$DIR"; CRIADO=1
docker run -d --name "$AMOSTRADOR" --cgroupns host -v /sys/fs/cgroup:/cg:ro alpine:3.20 sleep infinity >/dev/null
docker run -d --name "$SERIADOR" --cgroupns host -v /sys/fs/cgroup:/cg:ro --entrypoint sleep docker.redpanda.com/redpandadata/redpanda:v26.2.4 infinity >/dev/null
docker events --filter type=container --filter "label=com.docker.compose.project=$PROJ" \
  --filter event=start --filter event=die --filter event=health_status \
  --format '{{.TimeNano}},{{.Actor.Attributes.name}},{{.Action}}' >"$DIR/eventos.csv" &
EV_PID=$!
echo "rep,passo,rotulo,servico,container,novo,t_pronto_s,jvm_start_s,cpu_boot_s,cpu_ocioso_pct,mem_mb,anon_mb" >"$DIR/repouso.csv"
echo "fase,rep,etapa,t0_host,offset_vm_s,t_wait_s,t_java_s" >"$DIR/tempos.csv"
[ "$MEDIR_VAZIO" = 1 ] && { log "passo vazio"; registrar vazio; }
etapa bloco "${BLOCO[@]}"
acompanhar_project; registrar bloco
args=(); for s in "${MAIS1[@]}"; do args+=(--scale "$s=2"); done
etapa mais1 --no-deps --no-recreate "${args[@]}" "${MAIS1[@]}"
acompanhar_project; registrar mais1
kill "$EV_PID" 2>/dev/null || true; EV_PID=""
coletar
ruins=$(awk -F, 'NR > 1 && $5 != 0' "$DIR/containers.csv")
[ -z "$ruins" ] || falhar "RestartCount > 0: $(cut -d, -f2 <<<"$ruins" | tr '\n' ' ')"
falhos=$(awk -F, 'NR > 1 && $7 == "exited" && $6 != 0' "$DIR/containers.csv")
[ -z "$falhos" ] || falhar "container saiu com erro: $(cut -d, -f2 <<<"$falhos" | tr '\n' ' ')"
OK=1
log "fim: $DIR"
