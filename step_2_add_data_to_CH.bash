cd ~/analytics-lab
# перейти в папку проекта (все пути ниже считаются от неё)

sudo docker cp data/. clickhouse:/var/lib/clickhouse/user_files/olist/
# docker cp копирует файлы с ноутбука внутрь контейнера
# data/. значит «всё содержимое папки data»
# clickhouse: это имя контейнера, дальше путь внутри него
# в user_files ClickHouse разрешает читать файлы функцией file(); папку olist docker cp создаст сам

sudo docker exec clickhouse clickhouse-client -u analyst --password analyst \
  -q "CREATE DATABASE IF NOT EXISTS raw"
# docker exec выполняет команду внутри работающего контейнера
# clickhouse-client это консольный клиент, -u и --password задают логин и пароль
# -q "..." выполнить один запрос и выйти
# CREATE DATABASE IF NOT EXISTS raw: создать базу raw, если её ещё нет
# (в raw лягут исходные таблицы как есть, а то, что соберёт dbt, пойдёт в базу olist)
# обратный слэш в конце строки значит «команда продолжается на следующей строке»

for f in data/*.csv; do
  # цикл: по очереди берём каждый csv-файл из папки data
  # на каждом проходе в переменной f лежит путь, например data/olist_orders_dataset.csv

  file=$(basename "$f")
  # basename отрезает путь, остаётся только имя: olist_orders_dataset.csv
  # $(...) подставляет результат команды внутри скобок

  table=${file%.csv}
  # из имени убираем .csv с конца: olist_orders_dataset
  # конструкция ${переменная%шаблон} отрезает шаблон справа

  table=${table#olist_}
  # убираем olist_ с начала: orders_dataset
  # ${переменная#шаблон} отрезает шаблон слева

  table=${table%_dataset}
  # убираем _dataset с конца: orders
  # у файла product_category_name_translation.csv ничего не отрежется, так и задумано

  echo "Загружаю $file в raw.$table"
  # печатает сообщение в терминал, чтобы было видно прогресс

  sudo docker exec clickhouse clickhouse-client -u analyst --password analyst -q "
    CREATE OR REPLACE TABLE raw.$table
    # создать таблицу raw.orders (имя берётся из $table); OR REPLACE пересоздаст её, если запустишь цикл второй раз

    ENGINE = MergeTree
    # движок таблицы; MergeTree это основной движок ClickHouse, на нём хранятся почти все таблицы

    ORDER BY tuple()
    # у MergeTree ключ сортировки обязателен; tuple() значит «пустой ключ»,
    # для учебных сырых таблиц этого достаточно

    AS SELECT * FROM file('olist/$file', CSVWithNames)
    # заполнить таблицу результатом запроса: взять все колонки из CSV-файла
    # file(...) читает файл из user_files (путь olist/имя_файла.csv)
    # CSVWithNames: формат CSV, где первая строка содержит названия колонок;
    # типы колонок ClickHouse определит сам по содержимому
  "
done
# конец цикла: переходим к следующему файлу

sudo docker exec clickhouse clickhouse-client -u analyst --password analyst -q "
  SELECT table, total_rows FROM system.tables WHERE database = 'raw' ORDER BY table
"
# system.tables: служебная таблица ClickHouse со списком всех таблиц
# WHERE database = 'raw': только таблицы из базы raw
# total_rows: число строк в таблице
# ORDER BY table: отсортировать по названию