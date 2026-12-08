{{ config(materialized='table') }}
-- витрины строим как таблицы (не view): данные считаются один раз при dbt run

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
        avg(review_score) as avg_review_score,  -- средняя оценка (обычно отзыв один)
        count()           as reviews_count
    from {{ ref('stg_order_reviews') }}
    group by order_id
)

select
    o.order_id,
    o.customer_id,
    c.customer_unique_id,                       -- настоящий идентификатор человека
    c.city  as customer_city,
    c.state as customer_state,
    o.order_status,
    o.purchased_at,
    toStartOfMonth(o.purchased_at) as purchase_month,   -- месяц заказа, удобно для графиков
    o.delivered_to_customer_at,
    o.estimated_delivery_at,
    dateDiff('day', o.purchased_at, o.delivered_to_customer_at) as delivery_days,  -- дней от заказа до доставки; NULL, если не доставлен
    o.delivered_to_customer_at > o.estimated_delivery_at        as is_late,        -- опоздала ли доставка; NULL, если не доставлен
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
