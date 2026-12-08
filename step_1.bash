mkdir -p ~/analytics-lab/data && cd ~/analytics-lab
# mkdir создаёт папку; -p значит «создай и родительские, и не ругайся, если уже есть»
# && cd ... это «и если получилось, перейди в неё»; в data потом лягут CSV

git init
# превращает папку в git-репозиторий; пригодится, когда будешь выкладывать проект на GitHub

cat > docker-compose.yml <<'EOF'
...содержимое файла...
EOF
# cat > файл записывает всё, что между <<'EOF' и EOF, в этот файл;
# кавычки вокруг EOF нужны, чтобы shell ничего внутри не подставлял

docker compose up -d
# up: поднять сервисы из docker-compose.yml; -d: в фоне, терминал остаётся свободным

docker exec -it clickhouse clickhouse-client -u analyst --password analyst -q "select version()"
# docker exec: выполнить команду внутри работающего контейнера
# -it: интерактивный режим с терминалом
# clickhouse (первое): имя контейнера
# clickhouse-client: консольный клиент ClickHouse, он уже есть внутри образа
# -u analyst --password analyst: логин и пароль из environment
# -q "select version()": выполнить один запрос и выйти; ответом будет номер версии