select
    customer_id,                          -- ключ клиента в рамках заказа (уникален для каждого заказа)
    customer_unique_id,                   -- настоящий идентификатор человека (один человек может иметь много customer_id)
    customer_zip_code_prefix as zip_code_prefix,
    customer_city            as city,
    customer_state           as state
from {{ source('raw', 'customers') }}
