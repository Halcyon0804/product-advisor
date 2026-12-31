FROM node:22-alpine AS ui
WORKDIR /ui
COPY frontend/package*.json ./
RUN npm ci --no-audit --no-fund --registry=https://registry.npmjs.org --replace-registry-host=always
COPY frontend/ ./
RUN npm run build

FROM python:3.11-slim
WORKDIR /app
COPY agent-service/requirements-guide.txt .
RUN pip install --no-cache-dir -r requirements-guide.txt && useradd -m shop && mkdir /data && chown shop /data
COPY --from=ui /ui/dist ./frontend/dist
COPY frontend/src/catalog.json ./frontend/src/
COPY agent-service/guide.py ./agent-service/
USER shop
ENV GUIDE_DB=sqlite:////data/guide.sqlite3
EXPOSE 8001
CMD ["uvicorn", "guide:app", "--app-dir", "agent-service", "--host", "0.0.0.0", "--port", "8001"]
