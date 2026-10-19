#!/bin/bash
# lake.sh: controla as fases do experimento (Lakehouse).
#
# Uso:
#   ./lake.sh etl          fase 1: MinIO + PostgreSQL do catálogo + Spark (sem Trino e sem Superset)
#   ./lake.sh consulta     fase 2: MinIO + PostgreSQL do catálogo + Trino (sem Spark)
#   ./lake.sh superset     acrescenta o Superset (só para visualizar; deixe desligado nas medições)
#   ./lake.sh frio         partida fria: reinicia os contêineres de consulta e limpa o cache do sistema
#   ./lake.sh reiniciar [etl|consulta]   derruba tudo SEM apagar dados e sobe a fase pedida (padrão: etl)
#   ./lake.sh limpar       APAGA OS DADOS (volumes) e sobe a fase etl do zero (pede confirmação)
#   ./lake.sh subir        sobe TODOS os serviços de uma vez (Spark, Trino e Superset), só para desenvolver
#   ./lake.sh derrubar     derruba TODOS os serviços, sem apagar os dados
#   ./lake.sh status       mostra os contêineres ativos
#
# Rode na raiz do projeto (onde está o docker-compose.yml).

set -euo pipefail

# ---- Configuração (ajuste os nomes se for usar no repositório do legado) ----
PERFIS="--profile infra --profile etl --profile trino"
SERVICOS_ETL="minio postgres-catalog minio-init spark"
SERVICOS_CONSULTA="minio postgres-catalog minio-init trino"
SERVICOS_SO_CONSULTA="trino superset"            # serviços que não podem ficar ligados na fase etl
SERVICO_SPARK="spark"                            # serviço que não pode ficar ligado na fase consulta
SAUDE_BASE="minio-storage postgres-catalog"      # contêineres com healthcheck na base
SAUDE_CONSULTA="trino-demo"                      # contêiner de consulta com healthcheck
FRIO_SERVICOS="trino postgres-catalog"           # reiniciados na partida fria
# contêineres do OUTRO ambiente (legado) que usam as mesmas portas/memória.
# Use só nomes que existam apenas no outro ambiente (não use "spark" nem "superset").
OUTRO_AMBIENTE="minio-storage-legado postgres-dw-legado"
PORTAS="9002 9020 8888 4050 8088 8091 5436"      # portas publicadas por este ambiente (separadas por espaço)
# -----------------------------------------------------------------------------

DC="docker compose $PERFIS"

checar_conflito() {
  # para se o outro ambiente estiver ligado (mesmas portas e memória)
  local c
  for c in $OUTRO_AMBIENTE; do
    # sem "grep -q": com pipefail, o grep sair cedo pode dar falso resultado
    if docker ps --format '{{.Names}}' | grep -x "$c" >/dev/null; then
      echo "ERRO: o outro ambiente está ligado (contêiner $c)."
      echo "      Vá à pasta dele e rode: ./lake.sh derrubar   (não apaga dados)"
      exit 1
    fi
  done
}

liberar_portas() {
  # se algum programa fora do Docker ocupa uma porta deste ambiente, mostra quem é e pergunta
  local p pid cmd r
  if ! command -v lsof >/dev/null 2>&1; then
    echo "AVISO: 'lsof' não instalado; não vou checar portas ocupadas (sudo apt install lsof)."
    return 0
  fi
  for p in $PORTAS; do
    pid=$(sudo lsof -t -i :"$p" -sTCP:LISTEN 2>/dev/null | head -n1 || true)
    [ -z "$pid" ] && continue
    cmd=$(ps -p "$pid" -o comm= 2>/dev/null || echo "?")
    case "$cmd" in docker-proxy|dockerd) continue ;; esac   # portas de contêiner ficam com o Docker
    echo "Porta $p ocupada pelo PID $pid ($cmd): $(ps -p "$pid" -o args= | cut -c1-100)"
    read -r -p "Encerrar este processo? [s/N] " r
    if [ "$r" = "s" ]; then kill "$pid"; fi
  done
}

esperar() {
  # espera o contêiner ficar "healthy" (até 3 minutos)
  local c=$1 t=0
  printf "Aguardando %s ficar saudável" "$c"
  until [ "$(docker inspect -f '{{.State.Health.Status}}' "$c" 2>/dev/null || echo ausente)" = "healthy" ]; do
    sleep 2; t=$((t + 2)); printf "."
    if [ "$t" -ge 180 ]; then
      echo; echo "ERRO: $c não ficou saudável em 3 minutos. Veja: docker logs $c"; exit 1
    fi
  done
  echo " ok"
}

esperar_todos() { for c in "$@"; do esperar "$c"; done; }

fase_etl() {
  checar_conflito
  liberar_portas
  echo ">> Fase ETL: parando Trino e Superset (se estiverem ligados)..."
  $DC rm -sf $SERVICOS_SO_CONSULTA >/dev/null 2>&1 || true
  echo ">> Subindo MinIO, PostgreSQL do catálogo e Spark..."
  $DC up -d --build $SERVICOS_ETL
  esperar_todos $SAUDE_BASE
  echo ">> Pronto. Jupyter: http://localhost:8888  |  Spark UI: http://localhost:4050  |  MinIO: http://localhost:9002"
}

fase_consulta() {
  checar_conflito
  liberar_portas
  echo ">> Fase consulta: parando o Spark e o Superset (se estiverem ligados)..."
  $DC rm -sf $SERVICO_SPARK superset >/dev/null 2>&1 || true
  echo ">> Subindo MinIO, PostgreSQL do catálogo e Trino..."
  $DC up -d $SERVICOS_CONSULTA
  esperar_todos $SAUDE_BASE $SAUDE_CONSULTA
  echo ">> Pronto. Trino: http://localhost:8091"
}

cmd=${1:-}
case "$cmd" in
  etl)
    fase_etl
    ;;
  consulta)
    fase_consulta
    ;;
  superset)
    checar_conflito
    $DC up -d superset
    echo ">> Superset: http://localhost:8088 (desligue antes de medir: ./lake.sh consulta)"
    ;;
  frio)
    echo ">> Partida fria: reiniciando $FRIO_SERVICOS..."
    $DC restart $FRIO_SERVICOS
    echo ">> Limpando o cache de arquivos do sistema (pede senha de administrador)..."
    sync
    echo 3 | sudo tee /proc/sys/vm/drop_caches >/dev/null
    esperar_todos $SAUDE_BASE $SAUDE_CONSULTA
    echo ">> Partida fria pronta. Rode a consulta agora."
    ;;
  reiniciar)
    fase=${2:-etl}
    echo ">> Derrubando contêineres (os dados NÃO são apagados)..."
    $DC down
    if [ "$fase" = "consulta" ]; then fase_consulta; else fase_etl; fi
    ;;
  limpar)
    echo "ATENÇÃO: isto APAGA os dados do MinIO e o catálogo do PostgreSQL."
    echo "Será preciso refazer o ETL do zero (Landing, Bronze, Silver, Gold)."
    read -r -p "Digite APAGAR para confirmar: " resp
    [ "$resp" = "APAGAR" ] || { echo "Cancelado."; exit 1; }
    $DC down -v
    fase_etl
    ;;
  subir)
    checar_conflito
    liberar_portas
    echo "AVISO: Spark e Trino juntos passam do limite de 8 GB do WSL2. Use só para desenvolver;"
    echo "       nas medições, use as fases separadas (etl e consulta)."
    $DC up -d --build
    esperar_todos $SAUDE_BASE $SAUDE_CONSULTA
    echo ">> Tudo no ar. Jupyter: 8888 | Spark UI: 4050 | Trino: 8091 | Superset: 8088 | MinIO: 9002"
    ;;
  derrubar)
    echo ">> Derrubando todos os serviços (os dados NÃO são apagados)..."
    $DC down
    echo ">> Pronto."
    ;;
  status)
    docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
    ;;
  *)
    sed -n '2,15p' "$0"
    exit 1
    ;;
esac