# 选品台 · 家电选购助手

[![Storefront checks](https://github.com/Halcyon0804/product-advisor/actions/workflows/checks.yml/badge.svg)](https://github.com/Halcyon0804/product-advisor/actions/workflows/checks.yml)　[在线体验](https://halcyon0804-ai.netlify.app/advisor/)　·　[项目作品集](https://halcyon0804-ai.netlify.app/)　·　[下载作品集 PDF](https://halcyon0804-ai.netlify.app/portfolio.pdf)

预算 4,000 元、阳台预留 60 cm，能买哪款洗烘一体机？比较到手成本时，除了售价，还要核对标准安装费和额外材料费。选品台把对话、商品对比和分机型服务手册放在同一页。

![按尺寸和预算筛选洗烘一体机，追问第二款的安装费用并定位原文](docs/selection.png)

## 试一轮选购

1. 打开体验页，示例需求已筛出 3 款洗烘一体机。输入「第二款包安装吗？」。云杉 10 的标准安装免费，额外排水管按米收费。
2. 追问「那第一款呢？」。系统保留安装主题，切换到轻澜 9 的服务手册，标准安装费变为 80 元。点击来源可核对[条款原文](docs/manual.png)。
3. 点击机型旁的加号，再问「预算 5000 元，想选宽度不超过 60 cm 的冰箱」。可跨品类保存商品、核算商品总价并导出清单。

4 个品类、13 款虚构商品、52 项演示条款。总价只计商品，材料和服务费单独展示。体验页无需登录，不涉及交易。

## 运行架构

| 模块 | 实现 | 关键约束 |
| --- | --- | --- |
| 选购工作台 | React 18、TypeScript、Vite | 将中文输入转换成结构化条件，保留候选顺序与追问主题 |
| 本地接口 | FastAPI、Pydantic、LangGraph、SSE | 校验筛选条件，重新查目录，区分导购、条款、澄清与人工咨询，推送节点名及最终结果 |
| 方案存储 | SQLAlchemy、SQLite | 按 HttpOnly Cookie 标识隔离清单，拒绝重复或不存在的型号，在服务端重新计价 |
| 公开体验 | Netlify Functions、GPT-4.1 mini、TypeScript | 模型解析口语和多轮指代，服务端按商品库重新筛选，模型根据候选和条款生成答复 |
| 质量保障 | unittest、Node.js、GitHub Actions、Docker | 覆盖价格边界、无结果、越界指代、跨机型引用和方案隔离 |

**在线与本地运行**　[公开版](netlify/advisor.mts) 使用 OpenAI SDK 和 Netlify AI Gateway 进行两阶段推理，先提取筛选条件，再结合真实查询结果生成答复。浏览器只发送最近四轮对话与当前条件，选购清单保留在本机。请使用虚构信息。模型不可用时页面会明确提示。运行 Python 版可查看 LangGraph 工作流并对接私有模型服务。两者都按型号和主题精确取条款，价格和收费标准均来自[商品目录](frontend/src/catalog.json)。

```mermaid
flowchart LR
  A[用户需求] --> B[条件与上下文]
  B --> C{意图路由}
  C -->|选购| D[按条件重算候选]
  C -->|追问| E[解析序号与主题]
  E --> F[型号与条款核对]
  C -->|无法判断| G[可选模型分类或澄清]
  D --> H[机型对比]
  F --> H
  H --> I[保存与导出]
```

## 快速启动

在仓库根目录运行，默认无需密钥。使用 Docker 时数据保存在命名卷。

```sh
docker build -t product-advisor .
docker run --rm -p 127.0.0.1:8001:8001 -v advisor-data:/data product-advisor
```

也可以使用 Python 3.11 和 Node.js 22 运行。以下为 Windows PowerShell 命令。

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r agent-service/requirements-guide.txt
npm.cmd --prefix frontend ci --registry=https://registry.npmjs.org --replace-registry-host=always
npm.cmd --prefix frontend run build
.\.venv\Scripts\python.exe -m uvicorn guide:app --app-dir agent-service --port 8001
```

打开 [选品台](http://127.0.0.1:8001/) 或 [接口文档](http://127.0.0.1:8001/docs)。健康检查为 `GET /api/health`。本地 `POST /api/consult` 返回 SSE，`step` 记录执行节点，`result` 携带候选、状态、答复和来源。通过 `GET /api/plan` 和 `PUT /api/plan` 读取与替换当前方案。

### 可选模型和文档检索

- [导购工作流](agent-service/guide.py) 支持通过服务端环境变量 `GUIDE_CHAT_API` 和 `GUIDE_CHAT_TOKEN` 连接会话网关。前者为包含 `/api` 的基址，需提供 `POST /conversations` 与 `POST /chat` 流式接口。仅在规则无法判断时请求分类，只接受安装、配送、退换、保修四个主题。超时或结果不匹配时提示补充条件。
- [独立文档服务](agent-service/app/) 保留 LangChain 工具调用、PostgreSQL Checkpointer 和 [Milvus 混合检索](agent-service/app/rag/) 实现。该服务需要另行配置数据库、模型与索引，默认镜像和公开体验均不启动该服务。

## 在线函数

公开站点把前端挂载在 `/advisor/`，由同源 `POST /api/consult` 提供对话。函数默认使用 Netlify 在运行时注入的凭据，不在浏览器保存密钥。请求设有长度、频率及生成长度限制。可在 `netlify` 目录用 Node.js 22 执行 `npm.cmd ci` 和 `node test-advisor.mjs`，离线验证跨轮指代、筛选和越界处理。

## 回归测试

```powershell
node frontend/test.mjs
.\.venv\Scripts\python.exe -m unittest discover -s agent-service -p test_guide.py -v
```

测试使用固定目录和模拟网关，便于复现，不消耗模型额度。持续集成还会构建容器，检查首页及健康接口。
