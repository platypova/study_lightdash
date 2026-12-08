-- Ключ позиции: пара order_id + item_number.
select order_id, item_number, count() as n
from {{ ref('stg_order_items') }}
group by order_id, item_number
having n > 1
