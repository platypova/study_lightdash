-- Staging-модель: аккуратная версия сырой таблицы raw.orders.
-- Здесь только переименование колонок, без бизнес-логики.

select
    order_id,                                                  -- ключ заказа
    customer_id,                                               -- ключ клиента (для связи с customers)
    order_status,                                              -- статус заказа
    order_purchase_timestamp       as purchased_at,            -- когда сделан заказ
    order_approved_at              as approved_at,             -- когда заказ подтверждён
    order_delivered_carrier_date   as delivered_to_carrier_at, -- когда передан службе доставки
    order_delivered_customer_date  as delivered_to_customer_at,-- когда доставлен клиенту
    order_estimated_delivery_date  as estimated_delivery_at    -- обещанная дата доставки
from {{ source('raw', 'orders') }}
-- source('raw', 'orders') ссылается на таблицу raw.orders, объявленную в sources.yml;
-- благодаря этому dbt знает, откуда берутся данные, и строит граф зависимостей
