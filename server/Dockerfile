FROM python:3.13-slim
WORKDIR /app
COPY server/requirements.txt /app/server/requirements.txt
RUN pip install --no-cache-dir -r /app/server/requirements.txt && useradd --uid 10001 --create-home dwellio
COPY server/main.py /app/server/main.py
COPY server/ai.py /app/server/ai.py
COPY server/offers.py /app/server/offers.py
COPY server/realtime.py /app/server/realtime.py
COPY server/recommendations.py /app/server/recommendations.py
COPY assets/catalog.json /app/assets/catalog.json
USER dwellio
EXPOSE 8877
CMD ["uvicorn", "server.main:app", "--host", "0.0.0.0", "--port", "8877", "--no-access-log", "--workers", "1"]
