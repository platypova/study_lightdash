select
    order_id,
    payment_sequential,                         -- номер платежа внутри заказа
    payment_type,
    payment_installments,                       -- число платежей при рассрочке
    payment_value
from {{ source('raw', 'order_payments') }}
