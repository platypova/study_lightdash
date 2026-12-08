select
    product_id,
    product_category_name        as category_name,
    product_name_lenght          as name_length,         -- опечатка lenght из исходных данных исправлена
    product_description_lenght   as description_length,  -- здесь тоже
    product_photos_qty           as photos_qty,
    product_weight_g             as weight_g,
    product_length_cm            as length_cm,
    product_height_cm            as height_cm,
    product_width_cm             as width_cm
from {{ source('raw', 'products') }}
