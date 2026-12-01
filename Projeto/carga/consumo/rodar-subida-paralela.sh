#!/usr/bin/env bash
# Série da etapa 13: rep 0 (aquecimento, descartada na análise) + reps 1..5, alternando as fases (S, M, S, M...).
# O passo "vazio" só na rep 1 de cada fase. Rep que falha vai para descartados/ (pelo medir-subida-paralela.sh) e é refeita
# (até TENTATIVAS vezes). Rodar de Projeto/, com MONO_DIR exportado:
#   MONO_DIR=E:/TCC/wt/mono-2980675/Projeto carga/consumo/rodar-subida-paralela.sh carga/results/13-subida-paralela/brutos
set -euo pipefail
SAIDA=${1:?pasta de saída} REPS=${REPS:-"0 1 2 3 4 5"} FASES=${FASES:-"servicos monolito"} PAUSA=${PAUSA:-60} TENTATIVAS=${TENTATIVAS:-3}
: "${MONO_DIR:?MONO_DIR = pasta Projeto do worktree em 2980675}"
export MONO_DIR
AQUI=$(dirname "$0")
for r in $REPS; do
  for f in $FASES; do
    for ((t = 1; t <= TENTATIVAS; t++)); do
      MEDIR_VAZIO=$([ "$r" = 1 ] && echo 1 || echo 0) "$AQUI/medir-subida-paralela.sh" "$f" "$r" "$SAIDA" && break
      [ "$t" = "$TENTATIVAS" ] && { echo "[$(date +%T)] $f rep $r falhou $TENTATIVAS vezes; série interrompida" >&2; exit 1; }
      echo "[$(date +%T)] $f rep $r falhou (tentativa $t); refazendo depois de ${PAUSA}s"
      sleep "$PAUSA"
    done
    sleep "$PAUSA"
  done
done
echo "[$(date +%T)] série completa em $SAIDA"
