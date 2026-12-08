select
    order_id,
    order_item_id        as item_number,        -- номер позиции внутри заказа (1, 2, 3...)
    product_id,
    seller_id,
    shipping_limit_date  as shipping_limit_at,  -- крайний срок передачи товара в доставку
    price,
    freight_value
from {{ source('raw', 'order_items') }}
