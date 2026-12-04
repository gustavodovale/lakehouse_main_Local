# Lakehouse local (MinIO + Spark + Iceberg + Trino)

Ambiente do **Lakehouse** do TCC que compara a arquitetura de duas camadas (*Data Lake* + *Data Warehouse*) com um *Lakehouse* de código aberto, usando os microdados do ENEM 2023 (3.933.955 registros). Este repositório contém o lado do **Lakehouse**: as camadas Bronze, Silver e Gold ficam apenas no MinIO, como tabelas Apache Iceberg, e o Gold (49 tabelas: 1 fato e 48 dimensões) é consultado pelo Trino.

O ambiente da arquitetura de duas camadas está no repositório [legado_main_Local](https://github.com/gustavodovale/legado_main_Local).

## Ferramentas

| Ferramenta | Versão | Papel |
|---|---|---|
| MinIO | `RELEASE.2025-09-07T16-13-09Z` (imagem fixada por *digest*) | Armazenamento de objetos compatível com S3 (*buckets* `landing`, `bronze`, `silver`, `gold`) |
| MinIO Client (`mc`) | `RELEASE.2025-08-13T08-35-41Z` | Cria os *buckets* na subida do ambiente |
| PostgreSQL | 15.17 (`postgres:15.17-alpine`) | Banco de apoio do catálogo JDBC do Iceberg (guarda só o endereço das tabelas) |
| Apache Spark (PySpark) | 3.5.3 (Java 17, Python 3.12) | ETL em notebooks Jupyter (Landing, Bronze, Silver e Gold) |
| Apache Iceberg | 1.6.0 (`iceberg-spark-runtime-3.5_2.12`) | Formato de tabela |
| Trino | 480 | Motor de consultas SQL sobre o Gold |
| Apache Superset | 3.1.1 | Visualização (só para explorar; fica desligado nas medições) |
| DBeaver | 25.3.3 (driver JDBC do Trino 479) | Cliente usado para executar as consultas medidas |

Os Parquet são gravados com o Spark; o catálogo se chama `lakehouse` no Spark e `iceberg` no Trino.

> **Aviso sobre o MinIO:** o repositório da edição comunitária do MinIO foi arquivado em abril de 2026. A versão usada aqui é anterior e funcionou sem problemas, mas, para reproduzir o experimento, pode-se usar outro armazenamento compatível com S3 sem mudar o restante da pilha.

## Requisitos

- Docker e Docker Compose (testado com WSL2 no Windows 11).
- Memória do WSL2 de **8 GB** e 8 processadores lógicos, com *swap* desligado (`.wslconfig`). Spark e Trino juntos passam desse limite; por isso o ambiente roda em duas fases separadas (ETL e consulta).
- `envsubst` (pacote `gettext`) e `lsof` (usado pelo `lake.sh` para avisar de portas ocupadas).

## Serviços, perfis e limites

| Serviço (contêiner) | Perfil | Limites | Portas no host |
|---|---|---|---|
| `minio` (`minio-storage`) | `infra` | 2 CPUs, 1,5 GiB | 9030 (API S3), 9002 (console) |
| `minio-init` | `infra` | — | — |
| `postgres-catalog` | `infra` | 0,5 CPU, 512 MiB | 5436 |
| `spark` | `etl` | 4 CPUs, 5 GiB | 8888 (Jupyter), 4050 (Spark UI) |
| `trino` (`trino-demo`) | `trino` | 4 CPUs, 5 GiB (JVM `-Xmx3500m`) | 8091 |
| `superset` | `trino` | — | 8088 |

## Fases do experimento

O ambiente roda em duas fases, controladas pelo `lake.sh`:

- **ETL** (`./lake.sh etl`): MinIO, catálogo e Spark. Trino e Superset ficam desligados.
- **Consulta** (`./lake.sh consulta`): MinIO, catálogo e Trino. Spark e Superset ficam desligados.

Nas medições de consulta, use **somente** `./lake.sh consulta`.

## Estrutura de pastas

```
.
├── docker-compose.yml           # serviços, perfis e limites de recursos
├── Dockerfile.spark             # Spark + Jupyter Lab + JARs do Iceberg, S3A e PostgreSQL
├── Dockerfile.superset          # Superset com o driver do Trino
├── lake.sh                      # controla as fases (etl, consulta, frio, limpar...)
├── .env.example                 # modelo das variáveis de ambiente
├── spark/spark-defaults.conf.template
├── trino/iceberg.properties.template
├── notebooks/
│   ├── comandos/Schema_Star.ipynb   # ETL completo (Landing -> Bronze -> Silver -> Gold)
│   └── data/                        # CSV do ENEM (não versionado) e replicar_csv.sh
└── jars/                        # JARs baixados (não versionado)
```

Não vão para o Git: `.env`, `jars/`, `spark/spark-defaults.conf`, `trino/iceberg.properties` e os CSV em `notebooks/data/`.

## Passo a passo

### 1. Variáveis de ambiente

```sh
cp .env.example .env
```

Preencha o `.env` com usuário e senha **próprios** (MinIO, PostgreSQL e as chaves `AWS_*`, que devem ser iguais às do MinIO) e a região (por exemplo `us-east-1`). Nunca coloque senhas no `docker-compose.yml`, nos notebooks ou neste README.

Gere os arquivos de configuração a partir dos modelos:

```sh
set -a; source .env; set +a
envsubst < spark/spark-defaults.conf.template > spark/spark-defaults.conf
envsubst < trino/iceberg.properties.template > trino/iceberg.properties
```

### 2. JARs do Spark

Baixe os JARs na pasta `jars/` (o `Dockerfile.spark` os copia para a imagem):

```sh
mkdir -p jars
wget -P jars/ https://repo1.maven.org/maven2/com/amazonaws/aws-java-sdk-bundle/1.12.262/aws-java-sdk-bundle-1.12.262.jar
wget -P jars/ https://repo1.maven.org/maven2/org/apache/hadoop/hadoop-aws/3.3.4/hadoop-aws-3.3.4.jar
wget -P jars/ https://repo1.maven.org/maven2/org/apache/iceberg/iceberg-spark-runtime-3.5_2.12/1.6.0/iceberg-spark-runtime-3.5_2.12-1.6.0.jar
wget -P jars/ https://repo1.maven.org/maven2/org/postgresql/postgresql/42.6.0/postgresql-42.6.0.jar
```

### 3. Dados do ENEM

Baixe os microdados do ENEM 2023 no portal do INEP e coloque o arquivo em `notebooks/data/MICRODADOS_ENEM_2023.csv`. Dentro do contêiner, essa pasta aparece como `/workspace/notebooks/data`, e o notebook a lê como `../data/MICRODADOS_ENEM_2023.csv`.

O experimento usa duas escalas: **1x** (o arquivo original) e **2x**. Para gerar a 2x, use o script de replicação. A primeira cópia mantém os `nu_inscricao` originais e as demais recebem o número da cópia como prefixo, então não há identificadores repetidos:

```sh
cd notebooks/data
./replicar_csv.sh MICRODADOS_ENEM_2023.csv 2 MICRODADOS_ENEM_2023_2x.csv
```

O notebook lê um nome fixo de arquivo. Para carregar a escala 2x, ajuste `csv_local` e a chave do arquivo na célula da Landing e `csv_path` na célula da Bronze (ou renomeie o arquivo da escala desejada).

### 4. ETL (fase 1)

```sh
./lake.sh etl
```

Abra o Jupyter em http://localhost:8888 (sem *token*, só para uso local), abra `notebooks/comandos/Schema_Star.ipynb` e execute as células em ordem:

1. Envio do CSV para a Landing (`s3a://landing`)
2. Conversão da Landing para a Bronze (tabela Iceberg)
3. Dimensões derivadas da Bronze e dimensões estáticas
4. Tratamento da Silver (`tp_sexo`: M = 0, F = 1)
5. Criação da tabela fato no Gold

Ao final, o `gold` deve ter 49 tabelas, e a fato, 3.933.955 linhas na escala 1x e 7.867.910 na escala 2x.

### 5. Consulta (fase 2)

```sh
./lake.sh consulta
```

- Trino: http://localhost:8091 (catálogo `iceberg`, esquema `enem_gold`)
- Cliente SQL (DBeaver): driver Trino, host `localhost`, porta `8091`, catálogo `iceberg`
- Console do MinIO: http://localhost:9002 (não deixe aberto durante as medições)

Depois de cada carga e antes das consultas, colete as estatísticas das 49 tabelas (`ANALYZE`) e confira os dados:

```sql
SHOW TABLES FROM iceberg.enem_gold;                               -- 49 tabelas
SELECT count(*) FROM iceberg.enem_gold.fato_2023;                 -- 3.933.955 x escala
SELECT count(*) FROM iceberg.enem_gold."fato_2023$snapshots";     -- deve ser 1
SELECT sum(file_size_in_bytes) FROM iceberg.enem_gold."fato_2023$files";
```

Se `$snapshots` for maior que 1, há versões antigas no *bucket*; rode `./lake.sh limpar` e refaça o ETL antes de medir o espaço.

Nas medições, cada consulta é executada em 5 ciclos, cada um com uma execução fria (depois de `./lake.sh frio`) e uma execução quente, em seguida.

### 6. Superset (opcional, só para visualizar)

```sh
./lake.sh superset
```

Acesse http://localhost:8088. O primeiro usuário administrador é criado na subida do contêiner; **altere a senha logo no primeiro acesso** e não use credenciais padrão fora do seu computador. Para conectar ao Trino, use a URI:

```
trino://admin@trino:8080/iceberg
```

Desligue o Superset antes de medir: `./lake.sh consulta`.

## Comandos do `lake.sh`

| Comando | O que faz |
|---|---|
| `./lake.sh etl` | Fase 1: MinIO + catálogo + Spark (sem Trino e Superset) |
| `./lake.sh consulta` | Fase 2: MinIO + catálogo + Trino (sem Spark e Superset) |
| `./lake.sh superset` | Acrescenta o Superset (só para visualizar) |
| `./lake.sh frio` | Partida fria: reinicia o Trino e o catálogo e limpa o cache do sistema |
| `./lake.sh reiniciar [etl\|consulta]` | Derruba tudo **sem apagar dados** e sobe a fase pedida |
| `./lake.sh limpar` | **Apaga os dados** (volumes) e sobe a fase ETL do zero; pede confirmação |
| `./lake.sh subir` | Sobe todos os serviços (só para desenvolvimento) |
| `./lake.sh derrubar` | Derruba todos os serviços, sem apagar dados |
| `./lake.sh status` | Mostra os contêineres ativos |

O `lake.sh` impede que este ambiente suba junto com o do outro lado da comparação (lista `OUTRO_AMBIENTE` no início do script) e avisa quando uma porta está ocupada fora do Docker.

## Verificar o tamanho do Gold

O console do MinIO atualiza o tamanho e a contagem de objetos de forma tardia depois de uma carga grande. Para o tamanho do *bucket*, use o cliente `mc`:

```sh
docker run --rm --network container:minio-storage --entrypoint /bin/sh minio/mc -c \
  "mc alias set local http://localhost:9000 \$USUARIO \$SENHA >/dev/null && mc du --recursive local/gold"
```

(substitua `$USUARIO` e `$SENHA` pelos valores do `.env`, sem salvá-los em arquivos versionados.) Esse valor deve ser próximo da soma de `file_size_in_bytes` do `$files` das tabelas, mais os metadados.

## Apagar o ambiente

```sh
./lake.sh derrubar                          # derruba os serviços, mantém os dados
docker compose --profile infra --profile etl --profile trino down -v   # derruba e APAGA os dados
```

Os dados ficam em volumes do Docker (`minio_data`, `postgres_data`) e o CSV em `notebooks/data/`. Para liberar espaço de imagens sem uso: `docker image prune -a`.