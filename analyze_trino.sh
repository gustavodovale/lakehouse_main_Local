#!/usr/bin/env bash
# Coleta de estatisticas (ANALYZE) das 49 tabelas do Gold no Trino.
# Uso: ./analyze_trino.sh   (rodar apos a carga, em cada escala, antes das consultas)
# Registra o tempo total em analyze_trino_tempo.txt (descritivo; o ANALYZE nao e contado como etapa).
set -euo pipefail
CONTAINER="${CONTAINER:-trino-demo}"
trino() { docker exec "$CONTAINER" trino --catalog iceberg --schema enem_gold "$@" 2>/dev/null; }

TABELAS=$(trino --output-format CSV_UNQUOTED --execute "SHOW TABLES")
N=$(echo "$TABELAS" | wc -l)
echo "Tabelas encontradas: $N (esperado: 49)"
[ "$N" -eq 49 ] || { echo "ERRO: numero de tabelas diferente de 49."; exit 1; }

INICIO=$(date +%s.%N)
for T in $TABELAS; do
  echo "ANALYZE $T"
  trino --execute "ANALYZE $T" > /dev/null
done
FIM=$(date +%s.%N)

printf "tabelas=%s segundos=%.1f\n" "$N" "$(echo "$FIM - $INICIO" | bc)" | tee -a analyze_trino_tempo.txt