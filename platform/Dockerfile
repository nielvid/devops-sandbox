FROM python:3.12-slim
WORKDIR /app
COPY app.py .
RUN python -m pip install --no-cache-dir fastapi uvicorn
EXPOSE 5000
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "5000"]
