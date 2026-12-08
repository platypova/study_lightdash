# analytics-lab: ClickHouse + Olist (локально)

Учебный стенд: ClickHouse в Docker и датасет Olist. Дальше на нём будут dbt и Lightdash.
Здесь записано то, что уже сделано, в том виде, в котором оно сработало.

Окружение: Ubuntu 26.04, Docker Compose 2.40.

## Статус

- [x] Docker и Docker Compose установлены
- [x] ClickHouse 25.8 запущен в контейнере
- [x] Датасет Olist загружен в базу `raw` (9 таблиц)
- [ ] dbt (dbt-core + dbt-clickhouse) в виртуальном окружении
- [ ] `dbt init`, staging-модели, тесты
- [ ] Витрины и метрики в YAML
- [ ] Lightdash через docker compose, подключение ClickHouse и dbt-проекта
- [ ] Дашборд и деплой через Lightdash CLI

## 1. Docker

```bash
sudo apt update
# обновить список пакетов

sudo apt install -y docker.io docker-compose-v2 curl jq git
# docker.io: сам Docker; docker-compose-v2: команда `docker compose`; остальное пригодится дальше

sudo usermod -aG docker $USER
# добавить себя в группу docker, чтобы не писать sudo (после этого нужен перелогин)

docker run --rm hello-world
docker compose version
# проверка, что всё работает
```

## 2. Папка проекта и ClickHouse

```bash
mkdir -p ~/analytics-lab/data && cd ~/analytics-lab
# папка проекта; в data лягут CSV

git init
# репозиторий для будущего GitHub
```

Файл `docker-compose.yml`:

```yaml
services:
  clickhouse:
    image: clickhouse/clickhouse-server:25.8
    container_name: clickhouse
    environment:
      CLICKHOUSE_DB: olist                  # база по умолчанию (в неё потом будет писать dbt)
      CLICKHOUSE_USER: analyst
      CLICKHOUSE_PASSWORD: analyst          # только для учёбы
      CLICKHOUSE_DEFAULT_ACCESS_MANAGEMENT: 1   # разрешает управлять правами через SQL
    ports:
      - "8123:8123"                         # HTTP: порт для dbt и Lightdash
      - "9000:9000"                         # native-протокол: порт для clickhouse-client
    volumes:
      - clickhouse_data:/var/lib/clickhouse # данные базы переживают перезапуск контейнера
    ulimits:
      nofile:                               # ClickHouse открывает много файлов
        soft: 262144
        hard: 262144

volumes:
  clickhouse_data:
```

Запуск и проверка:

```bash
docker compose up -d
# поднять контейнер в фоне

docker exec -it clickhouse clickhouse-client -u analyst --password analyst -q "select version()"
# должна вернуться версия (у меня 25.8.33.6)
```

> Важно: не монтировать папку с CSV в `/var/lib/clickhouse/user_files/...` с флагом `:ro`.
> Образ при старте делает `chown` этой папки, на read-only файловой системе контейнер падает
> с ошибкой `chown: ... Read-only file system`. Файлы мы копируем внутрь через `docker cp`.

Если после перезагрузки ноутбука контейнер не поднялся: `docker compose up -d` в папке проекта.

## 3. Данные Olist

Датасет: Kaggle, «Brazilian E-Commerce Public Dataset by Olist»
(https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce). Нужна регистрация на Kaggle.

```bash
cd ~/analytics-lab
unzip ~/Downloads/archive.zip -d data/
# распаковать архив в data/; ожидаем 9 файлов .csv
ls data/
```

Копируем файлы в контейнер, в папку, откуда ClickHouse умеет читать файлы функцией `file()`:

```bash
docker exec clickhouse mkdir -p /var/lib/clickhouse/user_files/olist
docker cp data/. clickhouse:/var/lib/clickhouse/user_files/olist/
```

Создаём базу для сырых данных. Исходные таблицы лежат в `raw`, а то, что соберёт dbt, пойдёт в `olist`:

```bash
docker exec clickhouse clickhouse-client -u analyst --password analyst \
  -q "CREATE DATABASE IF NOT EXISTS raw"
```

Загрузка всех CSV в таблицы `raw.<имя>`:

```bash
cd ~/analytics-lab

for f in data/*.csv; do
  file=$(basename "$f")          # имя файла без пути
  table=${file%.csv}             # убрать .csv
  table=${table#olist_}          # убрать префикс olist_
  table=${table%_dataset}        # убрать суффикс _dataset
  echo "Загружаю $file в raw.$table"
  docker exec clickhouse clickhouse-client -u analyst --password analyst -q "
    CREATE OR REPLACE TABLE raw.$table
    ENGINE = MergeTree
    ORDER BY tuple()
    AS SELECT * FROM file('olist/$file', CSVWithNames)
  "
done
```

Пояснения к SQL:
- `MergeTree` это основной движок таблиц ClickHouse;
- `ORDER BY tuple()` значит «пустой ключ сортировки» (для учебных сырых таблиц достаточно);
- `file('olist/...', CSVWithNames)` читает CSV, в первой строке которого названия колонок; типы ClickHouse определяет сам.

Не вставляй комментарии `#` внутрь строки в кавычках с SQL: они попадут в запрос и сломают его.

Проверка:

```bash
docker exec clickhouse clickhouse-client -u analyst --password analyst -q "
  SELECT table, total_rows FROM system.tables WHERE database = 'raw' ORDER BY table
"
```

Должно быть 9 таблиц. Ориентиры: `orders` 99441 строка, `order_items` около 112 тысяч, `geolocation` около миллиона.

## Если что-то не работает

- Контейнер «not running»: `docker logs clickhouse --tail 50`, причина будет в последних строках.
- Таблицы не создаются, а ошибок не видно: запусти загрузку одного файла вручную, чтобы увидеть ошибку, и проверь `SHOW DATABASES` и `SHOW TABLES FROM raw`.
- Файлы не читаются: `docker exec clickhouse ls /var/lib/clickhouse/user_files/olist/` должен показать 9 CSV.

## Что дальше

1. Установить dbt в виртуальное окружение (`python3 -m venv .venv`, затем `pip install dbt-core dbt-clickhouse`; если Python слишком новый и пакеты не ставятся, взять `uv` с Python 3.12).
2. `dbt init`, настроить профиль на ClickHouse (HTTP, порт 8123, пользователь `analyst`).
3. Написать staging-модели поверх `raw.*`, добавить тесты.
4. Поднять Lightdash через docker compose, подключить ClickHouse и dbt-проект, собрать дашборд.

4. dbt: установка и подключение к ClickHouse

Окружение: Python 3.14.4, dbt-core 1.12.8, dbt-clickhouse 1.10.4. Папка проекта у меня ~/study_lightdash.

4.1. Проверка, что ClickHouse жив
bash
cd ~/study_lightdash
# папка проекта (там лежит docker-compose.yml)

sudo docker compose up -d
# поднимет контейнер, если он остановлен; если уже работает, ничего не изменится

sudo docker exec clickhouse clickhouse-client -u analyst --password analyst -q "select count() from raw.orders"
# должно вернуться 99441
4.2. Виртуальное окружение и установка dbt
bash
sudo apt install -y python3-venv
# в Ubuntu создание виртуальных окружений вынесено в отдельный пакет

cd ~/study_lightdash

python3 -m venv .venv
# создать окружение в скрытой папке .venv внутри проекта

source .venv/bin/activate
# активировать: python и pip теперь берутся из .venv, слева в строке терминала появится (.venv)
# в каждом новом терминале эту команду нужно повторять

pip install --upgrade pip
# обновить pip

pip install dbt-core dbt-clickhouse
# dbt-core это сам dbt, dbt-clickhouse это адаптер для ClickHouse

dbt --version
# проверка: в выводе должны быть Core и плагин clickhouse

Заметки:

На Python 3.14 всё поставилось без проблем, запасной вариант с uv и Python 3.12 не понадобился.
Сообщение «dbt v2 is available» это просто уведомление о новой мажорной версии. Для учёбы остаюсь на v1.
Папку .venv и ключи в git не коммитим: добавить .venv/ в .gitignore.
4.3. Создание dbt-проекта
bash
cd ~/study_lightdash

dbt init olist_dbt
# создаёт папку olist_dbt с заготовкой проекта

В моём случае dbt init создал проект, но файл ~/.dbt/profiles.yml с подключением не записал, поэтому dbt debug ругался на отсутствие профиля. Файл делается руками (ниже).

4.4. Подключение к ClickHouse (profiles.yml)

Имя профиля в profiles.yml должно совпадать со строкой profile: в dbt_project.yml:

bash
cd ~/study_lightdash/olist_dbt

grep -n "^profile" dbt_project.yml
# покажет строку вида profile: 'olist_dbt'

Создаём файл:

bash
mkdir -p ~/.dbt
# папка для настроек dbt

cat > ~/.dbt/profiles.yml <<'EOF'
olist_dbt:                  # имя профиля, должно совпадать со строкой profile: в dbt_project.yml
  target: dev               # какое из подключений ниже использовать по умолчанию
  outputs:
    dev:                    # название подключения (можно завести ещё prod и так далее)
      type: clickhouse      # какой адаптер использовать
      schema: olist         # в ClickHouse это база данных: сюда dbt будет класть свои модели
      host: localhost       # ClickHouse проброшен на порт ноутбука
      port: 8123            # HTTP-порт (открыт в docker-compose)
      user: analyst         # логин из docker-compose
      password: analyst     # пароль оттуда же (только для учёбы)
      secure: false         # без TLS: локально он не нужен
      threads: 4            # сколько моделей dbt может строить одновременно
EOF

Файл лежит в ~/.dbt/, то есть вне проекта и вне git. Пароли в репозиторий не кладут.

4.5. Проверка
bash
cd ~/study_lightdash/olist_dbt

dbt debug
# проверяет конфиги и подключение к ClickHouse; в конце должно быть: All checks passed!

Если подключение не проходит, первым делом проверить, что контейнер запущен (sudo docker ps), и порт 8123.

Что дальше
Staging-модели поверх raw.* (приведение типов, понятные названия) и тесты.
Витрины (marts) и метрики в YAML.
Lightdash через docker compose, подключение ClickHouse и dbt-проекта.
