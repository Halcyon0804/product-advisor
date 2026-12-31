-- Initializes product_biz tables and demo data.
-- 选品台（AI 商城导购助手）业务库初始化脚本：商品、价目表、质保凭证、服务工单与演示数据。

-- ==== V1__baseline.sql ====
CREATE TABLE IF NOT EXISTS app_metadata (
    key VARCHAR(100) PRIMARY KEY,
    value TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO app_metadata(key, value)
VALUES ('schema', 'product-service-baseline')
ON CONFLICT (key) DO NOTHING;


-- ==== V2__core_schema.sql ====
CREATE TABLE IF NOT EXISTS users (
    id BIGSERIAL PRIMARY KEY,
    username VARCHAR(80) NOT NULL UNIQUE,
    email VARCHAR(160) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    display_name VARCHAR(100),
    status VARCHAR(30) NOT NULL DEFAULT 'active',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS products (
    id BIGSERIAL PRIMARY KEY,
    name VARCHAR(200) NOT NULL,
    clause_name VARCHAR(300) NOT NULL,
    category VARCHAR(50) NOT NULL,
    brand VARCHAR(120) NOT NULL,
    image_url TEXT,
    description TEXT,
    min_price DECIMAL(14,2),
    max_price DECIMAL(14,2),
    target_group VARCHAR(300),
    highlights TEXT[],
    status VARCHAR(30) NOT NULL DEFAULT 'active',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_products_category CHECK (category IN ('ac', 'fridge', 'washer', 'tv'))
);

CREATE TABLE IF NOT EXISTS price_table_files (
    id UUID PRIMARY KEY,
    product_id BIGINT NOT NULL REFERENCES products(id),
    file_name VARCHAR(300) NOT NULL,
    file_path VARCHAR(500) NOT NULL,
    file_hash VARCHAR(64),
    parser_version VARCHAR(50),
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    validation_report JSONB,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    activated_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT chk_price_table_files_status CHECK (status IN ('pending', 'parsed', 'validated', 'active', 'failed'))
);

CREATE TABLE IF NOT EXISTS price_plans (
    id UUID PRIMARY KEY,
    product_id BIGINT NOT NULL REFERENCES products(id),
    plan_code VARCHAR(80) NOT NULL,
    plan_name VARCHAR(200) NOT NULL,
    price_type VARCHAR(50) NOT NULL,
    currency VARCHAR(10) NOT NULL DEFAULT 'CNY',
    required_params JSONB NOT NULL DEFAULT '[]'::jsonb,
    optional_params JSONB NOT NULL DEFAULT '[]'::jsonb,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uk_price_plans_product_code UNIQUE (product_id, plan_code),
    CONSTRAINT chk_price_plans_status CHECK (status IN ('active', 'inactive')),
    CONSTRAINT chk_price_plans_type CHECK (price_type IN (
        'fixed_plan_price',
        'spec_band_price',
        'quantity_matrix',
        'addon_price'
    ))
);

CREATE TABLE IF NOT EXISTS price_table_items (
    id UUID PRIMARY KEY,
    price_file_id UUID REFERENCES price_table_files(id),
    product_id BIGINT NOT NULL REFERENCES products(id),
    plan_code VARCHAR(80) NOT NULL,
    price_type VARCHAR(50) NOT NULL,
    spec_min INT,
    spec_max INT,
    variant VARCHAR(20) NOT NULL DEFAULT 'all',
    install_type VARCHAR(20) NOT NULL DEFAULT 'all',
    energy_grade VARCHAR(20) NOT NULL DEFAULT 'all',
    payment_type VARCHAR(50),
    warranty_period VARCHAR(50),
    plan_amount DECIMAL(14,2),
    discount DECIMAL(14,2),
    dimensions JSONB NOT NULL DEFAULT '{}'::jsonb,
    price_value DECIMAL(18,6),
    price DECIMAL(14,2),
    source_page INT,
    source_table VARCHAR(200),
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_price_table_items_status CHECK (status IN ('active', 'inactive')),
    CONSTRAINT chk_price_table_items_variant CHECK (variant IN ('white', 'grey', 'black', 'all')),
    CONSTRAINT chk_price_table_items_energy CHECK (energy_grade IN ('grade1', 'grade2', 'grade3', 'all')),
    CONSTRAINT chk_price_table_items_non_negative CHECK (
        (price_value IS NULL OR price_value >= 0)
        AND (price IS NULL OR price >= 0)
    )
);

CREATE TABLE IF NOT EXISTS price_quotes (
    id UUID PRIMARY KEY,
    user_id BIGINT REFERENCES users(id),
    product_id BIGINT NOT NULL REFERENCES products(id),
    request_params JSONB NOT NULL,
    result JSONB NOT NULL,
    total_price DECIMAL(14,2) NOT NULL,
    pricing_mode VARCHAR(30) NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_price_quotes_pricing_mode CHECK (pricing_mode IN ('table', 'demo_formula'))
);

CREATE TABLE IF NOT EXISTS orders (
    id UUID PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id),
    thread_id UUID,
    order_number VARCHAR(40) NOT NULL UNIQUE,
    confirmation_id VARCHAR(60) UNIQUE,
    idempotency_key VARCHAR(160) UNIQUE,
    items JSONB NOT NULL,
    quote_ids UUID[] NOT NULL DEFAULT '{}',
    total_price DECIMAL(14,2) NOT NULL,
    recommendation_snapshot JSONB,
    status VARCHAR(30) NOT NULL DEFAULT 'pending_payment',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_orders_status CHECK (status IN ('pending_payment', 'pending_service', 'paid', 'completed', 'cancelled'))
);

CREATE TABLE IF NOT EXISTS service_orders (
    id UUID PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id),
    product_id BIGINT REFERENCES products(id),
    service_type VARCHAR(50) NOT NULL,
    amount DECIMAL(14,2),
    description TEXT,
    status VARCHAR(30) NOT NULL DEFAULT 'submitted',
    submitted_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_service_orders_type CHECK (service_type IN ('install', 'repair', 'exchange', 'return')),
    CONSTRAINT chk_service_orders_status CHECK (status IN ('submitted', 'reviewing', 'approved', 'rejected', 'done'))
);

CREATE INDEX IF NOT EXISTS idx_products_category ON products(category);
CREATE INDEX IF NOT EXISTS idx_products_status ON products(status);
CREATE INDEX IF NOT EXISTS idx_price_items_lookup
    ON price_table_items(product_id, plan_code, spec_min, spec_max, variant, payment_type, warranty_period, status);
CREATE INDEX IF NOT EXISTS idx_price_items_dimensions ON price_table_items USING GIN(dimensions);
CREATE INDEX IF NOT EXISTS idx_price_quotes_user ON price_quotes(user_id);
CREATE INDEX IF NOT EXISTS idx_orders_user ON orders(user_id);
CREATE INDEX IF NOT EXISTS idx_orders_idempotency ON orders(idempotency_key);
CREATE INDEX IF NOT EXISTS idx_service_orders_user ON service_orders(user_id);

-- ==== V3__seed_products.sql ====
INSERT INTO products (id, name, clause_name, category, brand, image_url, description, min_price, max_price, target_group, highlights)
VALUES
(1, '海尔劲爽大1.5匹新一级变频空调挂机', '海尔家用空调售后服务条款.pdf', 'ac', '海尔', 'https://dummyimage.com/480x480/e8f1f8/2e7bb5.png&text=AC+1', '新一级能效变频冷暖，适用15-22㎡卧室，支持自清洁。', 2199.00, 3299.00, '15-22㎡ 卧室/书房', ARRAY['新一级能效','变频冷暖','自清洁']),
(2, '美的酷省电Pro 1.5匹空调挂机', '美的家用空调售后服务条款.pdf', 'ac', '美的', 'https://dummyimage.com/480x480/e8f1f8/2e7bb5.png&text=AC+2', 'ECO节能模式，夜间静音运行，适用14-20㎡。', 2399.00, 3499.00, '14-20㎡ 卧室', ARRAY['ECO节能','低噪静音','智能控温']),
(3, '格力云锦三代 1.5匹空调挂机', '格力家用空调售后服务条款.pdf', 'ac', '格力', 'https://dummyimage.com/480x480/e8f1f8/2e7bb5.png&text=AC+3', '分区送风，宽电压启动，适用16-22㎡。', 2599.00, 3799.00, '16-22㎡ 卧室/客厅', ARRAY['分区送风','宽电压启动','十年包修']),
(4, '海尔502L全空间保鲜冰箱', '海尔冰箱售后服务条款.pdf', 'fridge', '海尔', 'https://dummyimage.com/480x480/e8f1fa/2e7bb5.png&text=FRIDGE+1', '全空间保鲜，干湿分储，一级双变频。', 3499.00, 5499.00, '三口之家', ARRAY['全空间保鲜','干湿分储','双变频']),
(5, '美的605L智慧屏冰箱', '美的冰箱售后服务条款.pdf', 'fridge', '美的', 'https://dummyimage.com/480x480/e8f1fa/2e7bb5.png&text=FRIDGE+2', '智慧屏互联，食材管理，风冷无霜。', 3999.00, 5999.00, '四口及以上家庭', ARRAY['智慧屏','食材管理','风冷无霜']),
(6, '容声536L双净冰箱', '容声冰箱售后服务条款.pdf', 'fridge', '容声', 'https://dummyimage.com/480x480/e8f1fa/2e7bb5.png&text=FRIDGE+3', '离子净味，双制冷系统，大容量分储。', 2999.00, 4599.00, '三口之家', ARRAY['离子净味','双系统','大容量']),
(7, '海尔精华洗洗烘一体机 10kg', '海尔洗烘一体机售后服务条款.pdf', 'washer', '海尔', 'https://dummyimage.com/480x480/f3e8fa/2e7bb5.png&text=WASHER+1', '精华洗直驱，洗烘一体，微蒸空气洗。', 3299.00, 4999.00, '三口之家', ARRAY['精华洗','洗烘一体','空气洗']),
(8, '小米米家滚筒洗烘一体机 10kg', '米家洗烘一体机售后服务条款.pdf', 'washer', '小米', 'https://dummyimage.com/480x480/f3e8fa/2e7bb5.png&text=WASHER+2', '接入米家生态，智烘烘干，除菌洗。', 2499.00, 3699.00, '租房/小家庭', ARRAY['米家生态','除菌洗','高性价比']),
(9, '小天鹅水魔方护色洗滚筒 10kg', '小天鹅滚筒洗衣机售后服务条款.pdf', 'washer', '小天鹅', 'https://dummyimage.com/480x480/f3e8fa/2e7bb5.png&text=WASHER+3', '水魔方护色洗，智能投放，超微净泡。', 3699.00, 5299.00, '注重护色洗护', ARRAY['水魔方','智能投放','超微净泡']),
(10, '海信E8N Pro 85英寸 MiniLED电视', '海信电视售后服务条款.pdf', 'tv', '海信', 'https://dummyimage.com/480x480/faf3e8/2e7bb5.png&text=TV+1', 'MiniLED分区控光，144Hz高刷，信芯AI画质芯片。', 7999.00, 10999.00, '客厅观影/游戏', ARRAY['MiniLED','144Hz','AI画质']),
(11, '小米电视S Pro 85英寸 MiniLED', '小米电视售后服务条款.pdf', 'tv', '小米', 'https://dummyimage.com/480x480/faf3e8/2e7bb5.png&text=TV+2', '千级分区背光，4K 144Hz，澎湃OS生态。', 6999.00, 9999.00, '客厅观影/游戏', ARRAY['千级分区','4K 144Hz','澎湃OS']),
(12, 'TCL 98英寸Q10K电视', 'TCL电视售后服务条款.pdf', 'tv', 'TCL', 'https://dummyimage.com/480x480/faf3e8/2e7bb5.png&text=TV+3', '98英寸巨幕，量子点Pro，安桥音响。', 14999.00, 19999.00, '大客厅家庭影院', ARRAY['98英寸巨幕','量子点Pro','安桥音响'])
ON CONFLICT (id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('products', 'id'), 12, true);

INSERT INTO price_table_files (id, product_id, file_name, file_path, status)
VALUES
('10000000-0000-0000-0000-000000000001', 1, '海尔家用空调价目表.pdf', 'data/raw/price_tables/海尔家用空调价目表.pdf', 'pending'),
('10000000-0000-0000-0000-000000000002', 4, '海尔冰箱价目表.pdf', 'data/raw/price_tables/海尔冰箱价目表.pdf', 'pending'),
('10000000-0000-0000-0000-000000000003', 7, '海尔洗烘一体机价目表.pdf', 'data/raw/price_tables/海尔洗烘一体机价目表.pdf', 'pending'),
('10000000-0000-0000-0000-000000000004', 10, '海信电视价目表.pdf', 'data/raw/price_tables/海信电视价目表.pdf', 'pending')
ON CONFLICT (id) DO NOTHING;

-- ==== V4__order_idempotency_and_demo_user.sql ====
ALTER TABLE orders
    ADD COLUMN IF NOT EXISTS idempotency_fingerprint VARCHAR(64);

INSERT INTO users (id, username, email, password_hash, display_name, status)
VALUES (
    1,
    'demo',
    'demo@example.com',
    '$2a$12$demo.password.hash.placeholder',
    '演示用户',
    'active'
)
ON CONFLICT (id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('users', 'id'), 1, true);


-- ==== V5__seed_structured_price_tables.sql ====
UPDATE price_table_files
SET status = 'active',
    parser_version = COALESCE(parser_version, 'manual_seed_v1'),
    activated_at = COALESCE(activated_at, CURRENT_TIMESTAMP)
WHERE id IN (
    '10000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000003',
    '10000000-0000-0000-0000-000000000004'
);

INSERT INTO price_plans (
    id, product_id, plan_code, plan_name, price_type,
    required_params, optional_params, status
)
VALUES
('20000000-0000-0000-0000-000000000001', 1, 'standard', '标准套餐（基础安装）', 'fixed_plan_price',
 '["quantity","warranty_years"]'::jsonb,
 '["install_type"]'::jsonb, 'active'),
('20000000-0000-0000-0000-000000000002', 4, 'standard', '标准计划（按容量区间定价）', 'spec_band_price',
 '["spec_capacity","quantity"]'::jsonb,
 '["energy_grade"]'::jsonb, 'active'),
('20000000-0000-0000-0000-000000000003', 10, 'standard', '标准套餐（挂架安装）', 'fixed_plan_price',
 '["quantity","warranty_years"]'::jsonb,
 '["install_type"]'::jsonb, 'active')
ON CONFLICT (product_id, plan_code) DO UPDATE
SET plan_name = EXCLUDED.plan_name,
    price_type = EXCLUDED.price_type,
    required_params = EXCLUDED.required_params,
    optional_params = EXCLUDED.optional_params,
    status = EXCLUDED.status,
    updated_at = CURRENT_TIMESTAMP;

INSERT INTO price_table_items (
    id, price_file_id, product_id, plan_code, price_type,
    spec_min, spec_max, variant, install_type, energy_grade,
    payment_type, warranty_period, plan_amount, discount,
    dimensions, price_value, price, source_page, source_table, status
)
VALUES
('30000000-0000-0000-0000-000000000001',
 '10000000-0000-0000-0000-000000000001', 1, 'standard', 'fixed_plan_price',
 NULL, NULL, 'all', 'all', 'grade1',
 'online', '1y', 2199.00, NULL,
 '{"note":"manual sample from structured price table pipeline"}'::jsonb, NULL, 2199.00, 1, '1.5匹新一级挂机整机价格样例', 'active'),
('30000000-0000-0000-0000-000000000002',
 '10000000-0000-0000-0000-000000000001', 1, 'standard', 'fixed_plan_price',
 NULL, NULL, 'all', 'all', 'grade1',
 'online', '3y', 2699.00, 100.00,
 '{"note":"manual sample from structured price table pipeline"}'::jsonb, NULL, 2599.00, 1, '1.5匹挂机延保3年套餐样例', 'active'),
('30000000-0000-0000-0000-000000000003',
 '10000000-0000-0000-0000-000000000002', 4, 'standard', 'spec_band_price',
 400, 500, 'all', 'all', 'grade1',
 'online', '1y', NULL, NULL,
 '{"note":"manual sample from structured price table pipeline"}'::jsonb, 3499.000000, NULL, 2, '400-500L容量区间价格样例', 'active'),
('30000000-0000-0000-0000-000000000004',
 '10000000-0000-0000-0000-000000000002', 4, 'standard', 'spec_band_price',
 501, 650, 'all', 'all', 'grade1',
 'online', '1y', NULL, NULL,
 '{"note":"manual sample from structured price table pipeline"}'::jsonb, 4999.000000, NULL, 2, '501-650L容量区间价格样例', 'active'),
('30000000-0000-0000-0000-000000000005',
 '10000000-0000-0000-0000-000000000004', 10, 'standard', 'fixed_plan_price',
 NULL, NULL, 'all', 'wall_mount', 'all',
 'online', '1y', 7999.00, NULL,
 '{"note":"manual sample from structured price table pipeline"}'::jsonb, NULL, 7999.00, 1, '85英寸MiniLED整机价格样例', 'active')
ON CONFLICT (id) DO NOTHING;

-- ==== V6__pricing_schema_mock_adapter.sql ====
CREATE TABLE IF NOT EXISTS product_pricing_schemas (
    id UUID PRIMARY KEY,
    product_id BIGINT NOT NULL REFERENCES products(id),
    scenario VARCHAR(80) NOT NULL DEFAULT 'price_by_config',
    schema_version VARCHAR(80) NOT NULL,
    schema_json JSONB NOT NULL,
    schema_hash VARCHAR(64),
    status VARCHAR(20) NOT NULL DEFAULT 'draft',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    activated_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT uk_product_pricing_schema_version UNIQUE (product_id, scenario, schema_version),
    CONSTRAINT chk_product_pricing_schemas_status CHECK (status IN ('draft', 'active', 'inactive'))
);

CREATE TABLE IF NOT EXISTS brand_api_adapters (
    id UUID PRIMARY KEY,
    brand_code VARCHAR(80) NOT NULL UNIQUE,
    adapter_type VARCHAR(40) NOT NULL,
    adapter_name VARCHAR(120) NOT NULL,
    base_url VARCHAR(500),
    auth_type VARCHAR(40) NOT NULL DEFAULT 'none',
    config JSONB NOT NULL DEFAULT '{}'::jsonb,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_brand_api_adapters_type CHECK (adapter_type IN ('mock', 'http')),
    CONSTRAINT chk_brand_api_adapters_status CHECK (status IN ('active', 'inactive'))
);

CREATE TABLE IF NOT EXISTS product_pricing_bindings (
    id UUID PRIMARY KEY,
    product_id BIGINT NOT NULL REFERENCES products(id),
    pricing_schema_id UUID NOT NULL REFERENCES product_pricing_schemas(id),
    adapter_id UUID NOT NULL REFERENCES brand_api_adapters(id),
    external_product_code VARCHAR(120) NOT NULL,
    api_code VARCHAR(120) NOT NULL,
    field_mapping JSONB NOT NULL DEFAULT '{}'::jsonb,
    response_mapping JSONB NOT NULL DEFAULT '{}'::jsonb,
    mock_config JSONB NOT NULL DEFAULT '{}'::jsonb,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_product_pricing_bindings_status CHECK (status IN ('active', 'inactive'))
);

ALTER TABLE price_quotes
    ADD COLUMN IF NOT EXISTS pricing_schema_id UUID REFERENCES product_pricing_schemas(id),
    ADD COLUMN IF NOT EXISTS schema_version VARCHAR(80),
    ADD COLUMN IF NOT EXISTS adapter_id UUID REFERENCES brand_api_adapters(id),
    ADD COLUMN IF NOT EXISTS answers JSONB,
    ADD COLUMN IF NOT EXISTS external_request JSONB,
    ADD COLUMN IF NOT EXISTS external_response JSONB;

ALTER TABLE price_quotes DROP CONSTRAINT IF EXISTS chk_price_quotes_pricing_mode;

ALTER TABLE price_quotes
    ADD CONSTRAINT chk_price_quotes_pricing_mode CHECK (
        pricing_mode IN ('table', 'demo_formula', 'mock_adapter', 'brand_api', 'local_fallback')
    );

CREATE INDEX IF NOT EXISTS idx_product_pricing_schemas_product
    ON product_pricing_schemas(product_id, scenario, status);

CREATE INDEX IF NOT EXISTS idx_product_pricing_bindings_product
    ON product_pricing_bindings(product_id, status);

INSERT INTO brand_api_adapters (
    id, brand_code, adapter_type, adapter_name, config, status
)
VALUES
('41000000-0000-0000-0000-000000000001', 'mock_haier', 'mock', '海尔商城 mock 试算适配器', '{}'::jsonb, 'active'),
('41000000-0000-0000-0000-000000000002', 'mock_midea', 'mock', '美的商城 mock 试算适配器', '{}'::jsonb, 'active'),
('41000000-0000-0000-0000-000000000003', 'mock_hisense', 'mock', '海信商城 mock 试算适配器', '{}'::jsonb, 'active')
ON CONFLICT (brand_code) DO UPDATE
SET adapter_type = EXCLUDED.adapter_type,
    adapter_name = EXCLUDED.adapter_name,
    config = EXCLUDED.config,
    status = EXCLUDED.status,
    updated_at = CURRENT_TIMESTAMP;

INSERT INTO product_pricing_schemas (
    id, product_id, scenario, schema_version, schema_json, schema_hash, status, activated_at
)
VALUES
('40000000-0000-0000-0000-000000000001', 1, 'price_by_config', '2026-06-09.v1',
 '{
   "title": "海尔劲爽1.5匹空调价格试算",
   "fields": [
     {"key": "plan_code", "label": "服务套餐", "type": "plan_select", "required": true, "options_ref": "plan_options"},
     {"key": "spec.capacity", "label": "匹数", "type": "select", "required": true, "options": [{"value": "1p", "label": "1匹"}, {"value": "1.5p", "label": "1.5匹"}]},
     {"key": "buyer.quantity", "label": "购买数量", "type": "integer", "required": true, "min": 1, "max": 5},
     {"key": "warranty.years", "label": "延保年限", "type": "select", "required": true, "options": [{"value": "1y", "label": "1年"}, {"value": "3y", "label": "3年"}]},
     {"key": "install.type", "label": "安装方式", "type": "select", "required": true, "options": [{"value": "wall_mount", "label": "挂墙安装"}, {"value": "floor_stand", "label": "落地支架"}]}
   ],
   "plan_options": [
     {"value": "basic", "label": "基础套餐"},
     {"value": "plus", "label": "含安装套餐"},
     {"value": "deluxe", "label": "含延保套餐"}
   ],
   "rules": []
 }'::jsonb, NULL, 'active', CURRENT_TIMESTAMP),
('40000000-0000-0000-0000-000000000002', 7, 'price_by_config', '2026-06-09.v1',
 '{
   "title": "海尔精华洗洗烘一体机价格试算",
   "fields": [
     {"key": "plan_code", "label": "服务套餐", "type": "plan_select", "required": true, "options_ref": "plan_options"},
     {"key": "spec.capacity", "label": "洗涤容量", "type": "select", "required": true, "options": [{"value": "8kg", "label": "8公斤"}, {"value": "10kg", "label": "10公斤"}]},
     {"key": "buyer.quantity", "label": "购买数量", "type": "integer", "required": true, "min": 1, "max": 5},
     {"key": "warranty.years", "label": "延保年限", "type": "select", "required": true, "options": [{"value": "1y", "label": "1年"}, {"value": "3y", "label": "3年"}]}
   ],
   "plan_options": [
     {"value": "standard", "label": "标准版"},
     {"value": "plus", "label": "含拆旧版"}
   ],
   "rules": []
 }'::jsonb, NULL, 'active', CURRENT_TIMESTAMP),
('40000000-0000-0000-0000-000000000003', 10, 'price_by_config', '2026-06-09.v1',
 '{
   "title": "海信E8N Pro 85英寸电视价格试算",
   "fields": [
     {"key": "plan_code", "label": "服务套餐", "type": "plan_select", "required": true, "options_ref": "plan_options"},
     {"key": "install.type", "label": "安装方式", "type": "select", "required": true, "options": [{"value": "wall_mount", "label": "挂墙安装"}, {"value": "floor_stand", "label": "底座安装"}]},
     {"key": "buyer.quantity", "label": "购买数量", "type": "integer", "required": true, "min": 1, "max": 3},
     {"key": "warranty.years", "label": "延保年限", "type": "select", "required": true, "options": [{"value": "1y", "label": "1年"}, {"value": "3y", "label": "3年"}]}
   ],
   "plan_options": [
     {"value": "basic", "label": "基础版", "description": "不含安装"},
     {"value": "classic", "label": "含挂架版", "description": "含挂架与上门安装"},
     {"value": "deluxe", "label": "含延保版", "description": "含挂架安装与3年延保"}
   ],
   "rules": []
 }'::jsonb, NULL, 'active', CURRENT_TIMESTAMP)
ON CONFLICT (product_id, scenario, schema_version) DO UPDATE
SET schema_json = EXCLUDED.schema_json,
    schema_hash = EXCLUDED.schema_hash,
    status = EXCLUDED.status,
    activated_at = EXCLUDED.activated_at;

INSERT INTO product_pricing_bindings (
    id, product_id, pricing_schema_id, adapter_id,
    external_product_code, api_code, field_mapping, response_mapping, mock_config, status
)
VALUES
('42000000-0000-0000-0000-000000000001', 1, '40000000-0000-0000-0000-000000000001', '41000000-0000-0000-0000-000000000001',
 'HAIER_AC_KS15', 'mock_price_trial_v1',
 '{"plan_code":"packageCode","spec.capacity":"capacity","buyer.quantity":"quantity","warranty.years":"warrantyYears","install.type":"installType"}'::jsonb,
 '{}'::jsonb,
 '{"base_price_by_plan":{"basic":2199,"plus":2499,"deluxe":2699},"qty_factor":[{"min":1,"max":1,"factor":1.0},{"min":2,"max":5,"factor":0.95}],"warranty_factor":{"1y":1.0,"3y":1.12},"price_unit":1,"price_factor_enabled":true}'::jsonb,
 'active'),
('42000000-0000-0000-0000-000000000002', 7, '40000000-0000-0000-0000-000000000002', '41000000-0000-0000-0000-000000000001',
 'HAIER_WD_JH10', 'mock_price_trial_v1',
 '{"plan_code":"packageCode","spec.capacity":"capacity","buyer.quantity":"quantity","warranty.years":"warrantyYears"}'::jsonb,
 '{}'::jsonb,
 '{"base_price_by_plan":{"standard":3299,"plus":3699},"qty_factor":[{"min":1,"max":1,"factor":1.0},{"min":2,"max":5,"factor":0.96}],"warranty_factor":{"1y":1.0,"3y":1.1},"price_unit":1,"price_factor_enabled":true}'::jsonb,
 'active'),
('42000000-0000-0000-0000-000000000003', 10, '40000000-0000-0000-0000-000000000003', '41000000-0000-0000-0000-000000000003',
 'HISENSE_TV_E8N85', 'mock_price_trial_v1',
 '{"plan_code":"packageCode","install.type":"installType","buyer.quantity":"quantity","warranty.years":"warrantyYears"}'::jsonb,
 '{}'::jsonb,
 '{"base_price_by_plan":{"basic":7999,"classic":8499,"deluxe":9299},"qty_factor":[{"min":1,"max":1,"factor":1.0},{"min":2,"max":3,"factor":0.97}],"warranty_factor":{"1y":1.0,"3y":1.15},"price_unit":1,"price_factor_enabled":true}'::jsonb,
 'active')
ON CONFLICT (id) DO UPDATE
SET pricing_schema_id = EXCLUDED.pricing_schema_id,
    adapter_id = EXCLUDED.adapter_id,
    external_product_code = EXCLUDED.external_product_code,
    api_code = EXCLUDED.api_code,
    field_mapping = EXCLUDED.field_mapping,
    response_mapping = EXCLUDED.response_mapping,
    mock_config = EXCLUDED.mock_config,
    status = EXCLUDED.status,
    updated_at = CURRENT_TIMESTAMP;

-- ==== V7__service_plans.sql ====
CREATE TABLE IF NOT EXISTS service_plans (
    id UUID PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id),
    plan_name VARCHAR(120) NOT NULL,
    summary TEXT,
    buyer_profile JSONB NOT NULL DEFAULT '{}'::jsonb,
    annual_budget DECIMAL(14, 2),
    status VARCHAR(30) NOT NULL DEFAULT 'draft',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_service_plans_budget
        CHECK (annual_budget IS NULL OR annual_budget >= 0),
    CONSTRAINT chk_service_plans_status
        CHECK (status IN ('draft', 'applying', 'completed'))
);

CREATE TABLE IF NOT EXISTS service_plan_items (
    id UUID PRIMARY KEY,
    plan_id UUID NOT NULL REFERENCES service_plans(id) ON DELETE CASCADE,
    product_id BIGINT NOT NULL REFERENCES products(id),
    priority INT NOT NULL DEFAULT 1 CHECK (priority >= 1),
    recommendation_reason TEXT,
    annual_budget DECIMAL(14, 2),
    status VARCHAR(30) NOT NULL DEFAULT 'draft',
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_service_plan_items_budget
        CHECK (annual_budget IS NULL OR annual_budget >= 0),
    CONSTRAINT chk_service_plan_items_status
        CHECK (status IN ('draft', 'completed')),
    CONSTRAINT uk_service_plan_items_plan_product
        UNIQUE (plan_id, product_id)
);

CREATE INDEX IF NOT EXISTS idx_service_plans_user
    ON service_plans(user_id, status);

CREATE INDEX IF NOT EXISTS idx_service_plan_items_plan
    ON service_plan_items(plan_id, status);

-- ==== V12__warranty_and_service_tracking.sql ====
CREATE TABLE IF NOT EXISTS warranty_cards (
    id UUID PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id),
    product_id BIGINT NOT NULL REFERENCES products(id),
    warranty_no VARCHAR(60) NOT NULL UNIQUE,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    effective_at TIMESTAMP WITH TIME ZONE NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_warranty_cards_status
        CHECK (status IN ('pending', 'active', 'expired', 'terminated'))
);

ALTER TABLE service_orders
    ADD COLUMN IF NOT EXISTS warranty_card_id UUID REFERENCES warranty_cards(id),
    ADD COLUMN IF NOT EXISTS ticket_no VARCHAR(60);

CREATE UNIQUE INDEX IF NOT EXISTS uk_service_orders_ticket_no
    ON service_orders(ticket_no)
    WHERE ticket_no IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_warranty_cards_user_status_effective
    ON warranty_cards(user_id, status, effective_at DESC);

CREATE INDEX IF NOT EXISTS idx_service_orders_user_warranty_updated
    ON service_orders(user_id, warranty_card_id, updated_at DESC);

INSERT INTO warranty_cards (
    id, user_id, product_id, warranty_no, status, effective_at, expires_at
)
VALUES
(
    '10000000-0000-0000-0000-000000000001',
    1,
    6,
    'WTY-DEMO-2026-0001',
    'active',
    CURRENT_TIMESTAMP - INTERVAL '120 days',
    CURRENT_TIMESTAMP + INTERVAL '245 days'
),
(
    '10000000-0000-0000-0000-000000000002',
    1,
    10,
    'WTY-DEMO-2024-0002',
    'expired',
    CURRENT_TIMESTAMP - INTERVAL '730 days',
    CURRENT_TIMESTAMP - INTERVAL '365 days'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO service_orders (
    id, user_id, warranty_card_id, product_id, ticket_no, service_type,
    amount, description, status, submitted_at, updated_at
)
VALUES
(
    '20000000-0000-0000-0000-000000000001',
    1,
    '10000000-0000-0000-0000-000000000001',
    6,
    'SVC-DEMO-2026-0001',
    'repair',
    NULL,
    '冷藏室制冷异常，工程师上门检测中',
    'reviewing',
    CURRENT_TIMESTAMP - INTERVAL '5 days',
    CURRENT_TIMESTAMP - INTERVAL '1 day'
),
(
    '20000000-0000-0000-0000-000000000002',
    1,
    '10000000-0000-0000-0000-000000000002',
    10,
    'SVC-DEMO-2025-0002',
    'install',
    200.00,
    '壁挂架安装服务已完成',
    'done',
    CURRENT_TIMESTAMP - INTERVAL '400 days',
    CURRENT_TIMESTAMP - INTERVAL '390 days'
)
ON CONFLICT (id) DO NOTHING;

COMMENT ON TABLE app_metadata IS '业务服务的数据库元数据与初始化标记';
COMMENT ON TABLE users IS '商城用户账户';
COMMENT ON TABLE products IS '家电商品（含售后条款文件名、品牌、价格区间）';
COMMENT ON TABLE price_table_files IS '价目表解析文件';
COMMENT ON TABLE price_plans IS '商品价格套餐定义';
COMMENT ON TABLE price_table_items IS '价目表明细（结构化解析结果）';
COMMENT ON TABLE price_quotes IS '价格试算记录';
COMMENT ON TABLE orders IS '商城订单';
COMMENT ON TABLE service_orders IS '售后维修/安装工单';
COMMENT ON TABLE brand_api_adapters IS '品牌价格试算适配器';
COMMENT ON TABLE product_pricing_schemas IS '商品价格试算表单 Schema';
COMMENT ON TABLE product_pricing_bindings IS '商品价格试算绑定关系';
COMMENT ON TABLE service_plans IS '用户选购方案（多商品组合）';
COMMENT ON TABLE service_plan_items IS '方案中的候选商品';
COMMENT ON TABLE warranty_cards IS '用户质保凭证';
