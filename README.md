# 选品台 — AI 商城导购助手

面向家电选购场景的 AI 导购助手：按预算与安装条件筛选机型、生成搭配清单，支持多轮追问配送、安装与退换售后条款。

## 核心特性

- **多 Agent 意图路由**：基于 LangGraph 设计编排架构，意图路由节点（闲聊 / 商品推荐 / 售后咨询 / 转人工）分发到独立子工作流，State 跨工作流共享消息历史。
- **Agentic RAG**：售后条款检索封装为 Tool，由大模型自主判断检索时机，避免闲聊场景的无效检索。
- **父子块混合检索**：父块按条款标题结构切分存 PostgreSQL（保证语义完整），子块递归切分存 Milvus（保证检索精度），通过 parent_id 关联完整上下文；Milvus 2.6 稠密 + BM25 稀疏混合检索，子块带 `product_id` 元数据按商品过滤。
- **复杂文档解析**：MinerU 解析多栏、复杂表格、含 OCR 的条款 PDF，输出结构化 Markdown。
- **会话记忆持久化**：LangGraph PostgreSQL Checkpointer + psycopg 异步连接池，服务重启不丢失上下文。
- **流式对话**：FastAPI SSE + LangChain `astream_events` v3，回复逐字输出。
- **推荐闭环**：用户画像采集 → 候选商品查询（工具调用） → AI 组合方案生成 → 方案入库，Context 机制传递用户 ID 防止越权。

## 技术栈

| 层 | 技术 |
|---|---|
| Agent 编排 | Python 3.10+ / LangGraph / LangChain / DeepSeek API |
| 后端 | FastAPI（异步 / SSE / 依赖注入）/ SQLAlchemy 2.0 异步 ORM |
| 检索 | Milvus 2.6（稠密 + BM25 稀疏混合检索）/ PostgreSQL（父子块） |
| 文档解析 | MinerU |
| 存储 | PostgreSQL / Docker Compose |
| 前端 | Vue 3 风格组件化页面（React + TS 实现）/ Vite |

## 目录结构

```
├── agent-service          # FastAPI 后端 + LangGraph 多 Agent + RAG
│   ├── app
│   │   ├── agents         # 意图路由 / 导购 / 闲聊等工作流
│   │   ├── modules        # product 等业务模块（Router/Service/Repository）
│   │   ├── rag            # 条款解析、父子块切分、向量检索
│   │   ├── infra          # 数据库、连接池
│   │   └── core           # 配置、日志
│   ├── scripts            # ingest_rag.py 知识库构建脚本
│   └── data/raw           # 原始 PDF（不入库）：kb 售后条款 / price_tables 价目表
├── frontend               # React + TS 前端（SSE 流式对话）
└── deploy                 # docker-compose（PostgreSQL / Milvus）与初始化 SQL
```

## 快速开始

### 1. 启动基础设施

```bash
cd deploy
docker compose up -d
```

PostgreSQL 会自动执行 `postgres/init` 下的初始化 SQL（演示商品、价目表、质保凭证等）。

### 2. 配置环境

```bash
cd agent-service
cp .env.example .env
# 编辑 .env，填写 DEEPSEEK_API_KEY、MINERU_TOKEN、数据库与 Milvus 连接信息
```

### 3. 安装依赖并构建知识库

将售后条款 PDF 放入 `agent-service/data/raw/kb/`，价目表 PDF 放入 `agent-service/data/raw/price_tables/`，然后：

```bash
uv sync
uv run python scripts/ingest_rag.py
```

### 4. 启动服务

```bash
uv run uvicorn src.main:app --host 0.0.0.0 --port 8000
# 或后台运行：systemd / docker，见 deploy/docker-compose.yml
```

### 5. 启动前端

```bash
cd frontend
npm install
npm run dev
```

## 接口

启动后访问 `http://localhost:8000/docs` 查看自动生成的 API 文档（注册 / 登录 / 会话 / 商品 / 聊天）。
