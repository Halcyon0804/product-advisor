# 选品台前端

应用入口为 `index.html` → `src/entry.tsx` → `src/Studio.tsx`。界面、条件解析和商品数据分别位于 `Studio.tsx`、`guide.ts` 和 `catalog.json`。

按[根目录说明](../README.md)运行 FastAPI 后，在本目录执行 `npm.cmd run dev` 进行前端开发，或运行 `npm.cmd run build` 生成由后端直接托管的 `dist`。执行 `node test.mjs` 检查目录、筛选和条款引用。

浏览器只访问同源接口。公开体验以 `/advisor/` 为挂载路径，通过 [Netlify 函数](../netlify/functions/consult.mts) 调用大模型，服务端按目录核对商品与条款，方案仅保留在本浏览器。
