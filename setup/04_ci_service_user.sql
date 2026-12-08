-- Run only when you set up GitHub Actions (needs your generated public key).
use role accountadmin;

-- ---------------------------------------------------------------- 5. CI service user (key-pair)
--   openssl genrsa 2048 | openssl pkcs8 -topk8 -inform PEM -out sg_rsa_key.p8 -nocrypt
--   openssl rsa -in sg_rsa_key.p8 -pubout -out sg_rsa_key.pub
create user if not exists sg_dbt_ci
  type = service
  default_role = sg_transformer
  default_warehouse = sg_transform_wh
  rsa_public_key = '<PASTE_PUBLIC_KEY_BODY>'
  comment = 'GitHub Actions dbt runner';
grant role sg_transformer to user sg_dbt_ci;
