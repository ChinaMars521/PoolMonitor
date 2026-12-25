FROM python:3.13-slim
WORKDIR /opt/poolmonitor
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY Server/poolmonitor.py Server/metrics.py Server/pool_recovery.py ./Server/
COPY Server/web/index.html Server/web/dashboard.js Server/web/dashboard.css ./Server/web/
COPY docs/examples/summary.json ./docs/examples/
# Source checkouts can inherit umask 077. Only these public files belong to the image.
RUN chmod 0444 Server/*.py Server/web/* docs/examples/summary.json
USER 10001:10001
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 CMD ["python3", "-B", "-c", "import os, urllib.request as u; u.build_opener(u.ProxyHandler({})).open('http://127.0.0.1:'+os.getenv('PM_PORT','8318')+'/health',timeout=3).close()"]
ENTRYPOINT ["python3", "-B", "Server/poolmonitor.py"]
