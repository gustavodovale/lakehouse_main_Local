# Pipeline Lakehouse

# O que é um Lakehouse?

Um **lakehouse** é uma arquitetura de dados que combina as vantagens dos data lakes e data warehouses, permitindo armazenar dados brutos e estruturados de forma eficiente, com governança, performance e flexibilidade para análises avançadas.

## Ferramentas Utilizadas

- **MinIO**: Armazenamento de objetos compatível com S3, utilizado como data lake.
- **PostgreSQL**: Catálogo JDBC para o Iceberg.
- **Apache Spark**: Processamento distribuído de dados.
- **Apache Iceberg**: Gerenciamento de tabelas e dados transacionais no lakehouse.
- **Trino**: Motor de consulta SQL distribuído para análise de dados.
- **Docker & Docker Compose**: Orquestração e execução dos serviços em containers.

## Serviços e Perfis do Compose

- **minio** (`infra`): Serviço de armazenamento de objetos (MinIO).
- **minio-init** (`infra`): Inicialização e criação do bucket no MinIO.
- **postgres-catalog** (`infra`): Banco de dados PostgreSQL para catálogo do Iceberg.
- **spark-iceberg** (`backend`): Spark com Jupyter Notebook, configurado para acessar MinIO e PostgreSQL.
- **trino** (`trino`): Motor de consulta SQL distribuído, acessando dados via Iceberg.

## Estrutura de Pastas

- **jars/**: JARs necessários para extensões do Spark ou Trino.
- **notebooks/**: Notebooks para testes e experimentos (ex: Teste-Configuracao.ipynb).
- **spark/**: Configurações específicas do Spark, como spark-defaults.conf.
- **trino/**: Configurações do Trino, incluindo iceberg.properties.

## Arquivos Principais

- **docker-compose.yaml**: Orquestração dos serviços Docker do projeto.
- **Dockerfile.spark-iceberg**: Dockerfile para construir a imagem do Spark com suporte ao Iceberg e Jupyter Notebook.

## Bibliotecas Python (Ambiente Virtual) se for sem a imagem spark_iceberg
As seguintes bibliotecas foram instaladas no `.venv` via `pip`:

* **`pyspark==3.5.3`**: Motor de processamento de dados e API do Apache Spark.
* **`boto3`**: SDK da AWS para Python (usado para interagir com APIs compatíveis com S3, como o MinIO).
* **`botocore`**: Biblioteca base de baixo nível que o Boto3 usa para as conexões.
* **`jupyter`** e **`notebook`**: Interface interativa via navegador para escrever e testar os scripts em blocos.

## Configuração de acesso no superset
```sh
sudo docker exec -it superset superset fab create-admin --username admin --firstname Gustavo --lastname doVale --email gustavo@teste.com --password admin

sudo docker exec -it superset superset db upgrade

sudo docker exec -it superset superset init
```
## criação do ambinete virtual e baixar as bibliotecas necessarias
```sh
python3 -m venv .venv

source .venv/bin/activate

pip install pyspark==3.5.3 boto3 botocore jupyter notebook
```

## Principais Comandos

Subir os serviços:

```sh
docker compose up -d
```

Subir apenas os serviços de infraestrutura (MinIO, PostgreSQL):

```sh
docker compose --profile infra up -d
```

Subir apenas o Spark e Jupyter:

```sh
docker compose --profile backend --profile infra up -d
```

Subir apenas o Trino:

```sh
docker compose --profile trino --profile infra up -d
```

Derrubar os serviços:

```sh
docker compose down
```

Limpar imagens não utilizadas:

```sh
docker image prune -a
```

Limpar volumes não utilizados:

```sh
docker volume prune
```

Subir todo o ambiente:

```sh
docker compose --profile infra --profile backend --profile trino up -d 
```

Parar os containers (mantendo os dados):

```sh
docker compose --profile infra --profile backend --profile trino down
```

Parar os containers e apagar os dados:

```sh
docker compose --profile infra --profile backend --profile trino down -v
```

Configuração de variáveis de ambiente

Carregue as variáveis do arquivo .env no shell:

```sh
export $(grep -v '^#' .env | xargs)
```

Gere o arquivo de configuração do Spark:

```sh
envsubst < spark/spark-defaults.conf.template > spark/spark-defaults.conf
```

Gere o arquivo de configuração do Trino:

```sh
envsubst < trino/iceberg.properties.template > trino/iceberg.properties
```

Baixando JARs diretamente na pasta

AWS-Java:

```sh
wget -P jars/ https://repo1.maven.org/maven2/com/amazonaws/aws-java-sdk-bundle/1.12.262/aws-java-sdk-bundle-1.12.262.jar
```

Hadoop AWS:

```sh
wget -P jars/ https://repo1.maven.org/maven2/org/apache/hadoop/hadoop-aws/3.3.4/hadoop-aws-3.3.4.jar
```

iceberg-spark:

```sh
wget -P jars/ https://repo1.maven.org/maven2/org/apache/iceberg/iceberg-spark-runtime-3.5_2.12/1.6.0/iceberg-spark-runtime-3.5_2.12-1.6.0.jar
```

Trino:

```sh
wget -P jars/ https://repo1.maven.org/maven2/io/trino/trino-jdbc/420/trino-jdbc-420.jar
```

JDBC do PostgreSQL:

```sh
wget -P jars/ https://repo1.maven.org/maven2/org/postgresql/postgresql/42.6.0/postgresql-42.6.0.jar
```

Conectar com trino URL com SuperSet

trino://admin@trino:8080/iceberg

Arrumar as portas que dão defeito
```sh
sudo lsof -i :{Sua porta}
sudo kill -9 {id_processo}
```

Script para restart lake
```sh
./restart_lake.sh
```