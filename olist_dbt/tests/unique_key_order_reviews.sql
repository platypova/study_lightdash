-- Ключ отзыва: пара review_id + order_id. Тест возвращает пары, которые повторяются.
select review_id, order_id, count() as n
from {{ ref('stg_order_reviews') }}
group by review_id, order_id
having n > 1
