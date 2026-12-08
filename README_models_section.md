## 5. dbt: staging-слой

Staging это «причёсанные» версии сырых таблиц из базы `raw`: переименованные колонки, исправленные опечатки, никакой бизнес-логики. Строим их как представления (view): данные не копируются, view просто окно поверх сырой таблицы.

Все команды выполняются в папке `~/study_lightdash/olist_dbt` при включённом окружении (`source ../.venv/bin/activate`).

### 5.1. Чистим заготовки и создаём папку

```bash
rm -rf models/example
# dbt init создаёт демонстрационные модели, они не нужны

mkdir -p models/staging
# здесь будут staging-модели
```

### 5.2. Настройка в dbt_project.yml

Блок `models:` в конце файла `dbt_project.yml` заменяем на такой:

```yaml
models:
  olist_dbt:            # имя проекта (строка name: в начале файла)
    staging:            # настройки для всех моделей в папке models/staging
      +materialized: view   # строить как представления, а не как таблицы
```

### 5.3. Источники (sources)

Файл `models/staging/sources.yml` объявляет, что в базе `raw` лежат такие-то таблицы. В моделях мы ссылаемся на них через `source('raw', '<таблица>')`, а dbt по этим ссылкам строит граф зависимостей.

```yaml
version: 2

sources:
  - name: raw              # имя источника, его пишем в source('raw', ...)
    schema: raw            # в ClickHouse «схема» это база данных
    tables:
      - name: customers
      - name: geolocation
      - name: order_items
      - name: order_payments
      - name: order_reviews
      - name: orders
      - name: products
      - name: sellers
      - name: product_category_name_translation
```

### 5.4. Типы данных

Перед написанием моделей смотрим, какие типы ClickHouse определил при загрузке из CSV:

```bash
sudo docker exec clickhouse clickhouse-client -u analyst --password analyst -q "DESCRIBE TABLE raw.orders"
# колонки и типы одной таблицы

sudo docker exec clickhouse clickhouse-client -u analyst --password analyst -q "
  SELECT table, name, type
  FROM system.columns
  WHERE database = 'raw'
  ORDER BY table, position
"
# колонки и типы всех таблиц базы raw
```

В нашем случае даты распознались как `DateTime`, почтовые индексы остались строками (ведущие нули не потеряны). Все колонки `Nullable`: ClickHouse так помечает колонки, где допустимы пустые значения.

### 5.5. Модели

Суффикс `_at` у моментов времени это общепринятая договорённость в аналитике.

`models/staging/stg_orders.sql`:

```sql
select
    order_id,
    customer_id,
    order_status,
    order_purchase_timestamp       as purchased_at,
    order_approved_at              as approved_at,
    order_delivered_carrier_date   as delivered_to_carrier_at,
    order_delivered_customer_date  as delivered_to_customer_at,
    order_estimated_delivery_date  as estimated_delivery_at
from {{ source('raw', 'orders') }}
```

`models/staging/stg_customers.sql`:

```sql
select
    customer_id,                          -- ключ клиента в рамках заказа
    customer_unique_id,                   -- настоящий идентификатор человека (у одного человека может быть много customer_id)
    customer_zip_code_prefix as zip_code_prefix,
    customer_city            as city,
    customer_state           as state
from {{ source('raw', 'customers') }}
```

`models/staging/stg_geolocation.sql`:

```sql
select
    geolocation_zip_code_prefix as zip_code_prefix,
    geolocation_lat             as lat,
    geolocation_lng             as lng,
    geolocation_city            as city,
    geolocation_state           as state
from {{ source('raw', 'geolocation') }}
```

`models/staging/stg_order_items.sql`:

```sql
select
    order_id,
    order_item_id        as item_number,        -- номер позиции внутри заказа
    product_id,
    seller_id,
    shipping_limit_date  as shipping_limit_at,  -- крайний срок передачи товара в доставку
    price,
    freight_value
from {{ source('raw', 'order_items') }}
```

`models/staging/stg_order_payments.sql`:

```sql
select
    order_id,
    payment_sequential,                         -- номер платежа внутри заказа
    payment_type,
    payment_installments,                       -- число платежей при рассрочке
    payment_value
from {{ source('raw', 'order_payments') }}
```

`models/staging/stg_order_reviews.sql`:

```sql
select
    review_id,
    order_id,
    review_score,
    review_comment_title    as comment_title,
    review_comment_message  as comment_message,
    review_creation_date    as review_created_at,
    review_answer_timestamp as review_answered_at
from {{ source('raw', 'order_reviews') }}
```

`models/staging/stg_products.sql`:

```sql
select
    product_id,
    product_category_name        as category_name,
    product_name_lenght          as name_length,         -- опечатка lenght из исходных данных исправлена
    product_description_lenght   as description_length,
    product_photos_qty           as photos_qty,
    product_weight_g             as weight_g,
    product_length_cm            as length_cm,
    product_height_cm            as height_cm,
    product_width_cm             as width_cm
from {{ source('raw', 'products') }}
```

`models/staging/stg_sellers.sql`:

```sql
select
    seller_id,
    seller_zip_code_prefix as zip_code_prefix,
    seller_city            as city,
    seller_state           as state
from {{ source('raw', 'sellers') }}
```

`models/staging/stg_product_category_translation.sql`:

```sql
select
    product_category_name         as category_name,
    product_category_name_english as category_name_english
from {{ source('raw', 'product_category_name_translation') }}
```

Запуск:

```bash
dbt run
# построить все модели (9 view в базе olist)
```

## 6. Тесты

Тесты проверяют, что данные устроены так, как мы ожидаем: ключи не пустые и не дублируются, а ссылки между таблицами не висят в воздухе. Каждый тест это SQL-запрос, который ищет нарушения; нашёл ни одной строки, значит, тест пройден.

### 6.1. Описания и generic-тесты

`models/staging/schema.yml` (для `stg_orders`):

```yaml
version: 2

models:
  - name: stg_orders
    description: "Заказы Olist: одна строка на заказ, колонки переименованы."
    columns:
      - name: order_id
        description: "Уникальный идентификатор заказа."
        tests:
          - unique        # в колонке нет дубликатов
          - not_null      # в колонке нет пустых значений
      - name: customer_id
        description: "Идентификатор клиента для этого заказа."
        tests:
          - not_null
```

`models/staging/schema_other.yml` (остальные таблицы, кроме `stg_order_items`):

```yaml
version: 2

models:
  - name: stg_customers
    description: "Клиенты. Одна строка на customer_id (то есть на заказ, а не на человека)."
    columns:
      - name: customer_id
        tests: [unique, not_null]
      - name: customer_unique_id
        tests: [not_null]

  - name: stg_geolocation
    description: "Координаты по префиксам индексов. Одному индексу соответствует много строк, ключа нет."

  - name: stg_order_payments
    description: "Платежи по заказам. Ключ: пара order_id + payment_sequential."
    columns:
      - name: order_id
        tests: [not_null]
      - name: payment_sequential
        tests: [not_null]

  - name: stg_order_reviews
    description: "Отзывы на заказы."
    columns:
      - name: review_id
        tests: [not_null]
      - name: order_id
        tests: [not_null]

  - name: stg_products
    description: "Товары. Одна строка на product_id."
    columns:
      - name: product_id
        tests: [unique, not_null]

  - name: stg_sellers
    description: "Продавцы. Одна строка на seller_id."
    columns:
      - name: seller_id
        tests: [unique, not_null]

  - name: stg_product_category_translation
    description: "Перевод названий категорий товаров на английский."
    columns:
      - name: category_name
        tests: [unique, not_null]
```

`models/staging/schema_order_items.yml`. Параметры теста `relationships` вложены в блок `arguments`: так требуют новые версии dbt (без этого появляется предупреждение о deprecated-синтаксисе).

```yaml
version: 2

models:
  - name: stg_order_items
    description: "Позиции заказов. Ключ: пара order_id + item_number."
    columns:
      - name: order_id
        tests:
          - not_null
          - relationships:         # каждый order_id должен существовать в stg_orders
              arguments:
                to: ref('stg_orders')
                field: order_id
      - name: item_number
        tests: [not_null]
      - name: product_id
        tests:
          - not_null
          - relationships:
              arguments:
                to: ref('stg_products')
                field: product_id
      - name: seller_id
        tests:
          - not_null
          - relationships:
              arguments:
                to: ref('stg_sellers')
                field: seller_id
```

### 6.2. Находка: review_id не уникален

Тест `unique` на `review_id` написать нельзя. Проверка показала, что `review_id` повторяется, а вот пара `review_id + order_id` уникальна:

```bash
sudo docker exec clickhouse clickhouse-client -u analyst --password analyst -q "
  SELECT
    count() AS total_rows,
    uniqExact(review_id) AS unique_review_ids,
    uniqExact(review_id, order_id) AS unique_review_order_pairs
  FROM olist.stg_order_reviews
"
# uniqExact считает точно; обычная uniq в ClickHouse приблизительная
```

Результат: 99224 строки, 98410 уникальных `review_id` и 99224 уникальные пары. Один отзыв может быть привязан сразу к нескольким заказам (я предполагаю, что это один человек, оставивший общий отзыв, но по данным это не проверить). Поэтому ключом отзыва считаем пару `review_id + order_id`.

### 6.3. Singular-тесты для составных ключей

Singular-тест это обычный SQL-файл в папке `tests/`, который возвращает строки-нарушения. Для составных ключей так проще, чем подключать пакет `dbt_utils`.

```bash
mkdir -p tests
```

`tests/unique_key_order_reviews.sql`:

```sql
-- Ключ отзыва: пара review_id + order_id. Тест возвращает пары, которые повторяются.
select review_id, order_id, count() as n
from {{ ref('stg_order_reviews') }}
group by review_id, order_id
having n > 1
```

`tests/unique_key_order_items.sql`:

```sql
-- Ключ позиции: пара order_id + item_number.
select order_id, item_number, count() as n
from {{ ref('stg_order_items') }}
group by order_id, item_number
having n > 1
```

`tests/unique_key_order_payments.sql`:

```sql
-- Ключ платежа: пара order_id + payment_sequential.
select order_id, payment_sequential, count() as n
from {{ ref('stg_order_payments') }}
group by order_id, payment_sequential
having n > 1
```

Запуск:

```bash
dbt test
# на этом этапе: 26 тестов, все PASS
```

## 7. Витрина fct_orders

Витрина (mart) это таблица, готовая к анализу: одна строка на заказ, к которой присоединены клиент, суммы по позициям и платежам, срок доставки и оценка отзыва. Из неё в Lightdash будут расти метрики.

Главная ловушка: «задвоение» (fan-out). У заказа может быть несколько позиций, несколько платежей и несколько связанных отзывов. Если присоединить их к заказу напрямую, строк станет больше, чем заказов, и суммы раздуются. Поэтому каждую таблицу сначала сворачиваем до уровня «один заказ, одна строка» (блоки `with`) и только потом соединяем.

### 7.1. Настройка

Витрины строим как таблицы, а не как view, поэтому данные считаются один раз при `dbt run`. Это задано прямо в модели через `config`.

```bash
mkdir -p models/marts
```

### 7.2. Модель

`models/marts/fct_orders.sql`:

```sql
{{ config(materialized='table') }}

with items as (
    -- позиции, свёрнутые до одной строки на заказ
    select
        order_id,
        count()            as items_count,    -- сколько позиций в заказе
        sum(price)         as items_revenue,  -- сумма цен товаров (без доставки)
        sum(freight_value) as freight_total   -- сумма стоимости доставки
    from {{ ref('stg_order_items') }}
    group by order_id
),

payments as (
    -- платежи, свёрнутые до одной строки на заказ
    select
        order_id,
        sum(payment_value) as payment_total   -- сколько клиент заплатил в сумме
    from {{ ref('stg_order_payments') }}
    group by order_id
),

reviews as (
    -- отзывы, свёрнутые до одной строки на заказ
    select
        order_id,
        avg(review_score) as avg_review_score,
        count()           as reviews_count
    from {{ ref('stg_order_reviews') }}
    group by order_id
)

select
    o.order_id,
    o.customer_id,
    c.customer_unique_id,
    c.city  as customer_city,
    c.state as customer_state,
    o.order_status,
    o.purchased_at,
    toStartOfMonth(o.purchased_at) as purchase_month,
    o.delivered_to_customer_at,
    o.estimated_delivery_at,
    dateDiff('day', o.purchased_at, o.delivered_to_customer_at) as delivery_days,  -- NULL, если не доставлен
    o.delivered_to_customer_at > o.estimated_delivery_at        as is_late,        -- NULL, если не доставлен
    i.items_count,
    i.items_revenue,
    i.freight_total,
    p.payment_total,
    r.avg_review_score,
    r.reviews_count
from {{ ref('stg_orders') }} as o
left join {{ ref('stg_customers') }} as c on o.customer_id = c.customer_id
left join items    as i on o.order_id = i.order_id
left join payments as p on o.order_id = p.order_id
left join reviews  as r on o.order_id = r.order_id
-- left join: заказы без позиций, платежей или отзывов (например, отменённые) не теряются
```

Отмены и недоставленные заказы в витрине намеренно не отфильтрованы: что считать выручкой (все заказы или только доставленные), это бизнес-решение, и его место в определении метрики, а не в данных.

### 7.3. Тесты витрины

`models/marts/schema.yml`:

```yaml
version: 2

models:
  - name: fct_orders
    description: "Витрина заказов: одна строка на заказ, с клиентом, суммами и оценкой."
    columns:
      - name: order_id
        description: "Идентификатор заказа."
        tests: [unique, not_null]
```

`tests/fct_orders_no_fanout.sql`:

```sql
-- В витрине должно быть ровно столько строк, сколько заказов в staging.
-- Если соединения задвоили строки, тест вернёт строку с расхождением.
select f.n as fct_rows, s.n as stg_rows
from (select count() as n from {{ ref('fct_orders') }}) as f
cross join (select count() as n from {{ ref('stg_orders') }}) as s
where f.n != s.n
```

### 7.4. Запуск и сверка

```bash
dbt run --select fct_orders
dbt test
```

Сверка суммы по позициям между витриной и staging (при отсутствии задвоения числа совпадают):

```bash
sudo docker exec clickhouse clickhouse-client -u analyst --password analyst -q "
  SELECT
    (SELECT round(sum(items_revenue)) FROM olist.fct_orders) AS in_mart,
    (SELECT round(sum(price)) FROM olist.stg_order_items)    AS in_staging
"
```

## Статус (обновление чек-листа)

- [x] dbt (dbt-core + dbt-clickhouse) в виртуальном окружении
- [x] `dbt init`, staging-модели для всех 9 таблиц, тесты
- [x] Витрина `fct_orders`
- [ ] Метрики и измерения в YAML (семантический слой)
- [ ] Lightdash через docker compose, подключение ClickHouse и dbt-проекта
- [ ] Дашборд и деплой через Lightdash CLI

## Заметки

- Окружение нужно включать в каждом новом терминале: `source .venv/bin/activate` (из папки `~/study_lightdash`). Если ClickHouse не запущен: `sudo docker compose up -d`.
- В `.gitignore` должны быть `.venv/`, `target/` и `logs/`, чтобы служебные папки не попадали в репозиторий.
- Сообщение «dbt v2 is available» это просто уведомление о новой мажорной версии, мы остаёмся на v1.
