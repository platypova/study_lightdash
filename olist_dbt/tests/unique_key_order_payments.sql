-- Ключ платежа: пара order_id + payment_sequential.
select order_id, payment_sequential, count() as n
from {{ ref('stg_order_payments') }}
group by order_id, payment_sequential
having n > 1
