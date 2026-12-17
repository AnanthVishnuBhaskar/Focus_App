FROM python:3.12-slim

WORKDIR /app

COPY web/requirements.txt web/requirements.txt
RUN pip install --no-cache-dir -r web/requirements.txt gunicorn

# The analysis logic is the reference implementation, shared with the tests and
# the Swift vectors. The web app is a front end over it, not a second copy.
COPY tools/reference tools/reference
COPY web web

ENV PORT=8080
EXPOSE 8080

# Single worker: every request is CPU-bound and short, and there is no state to
# share. Scale with replicas rather than threads.
CMD ["sh", "-c", "gunicorn --chdir web --bind 0.0.0.0:${PORT} --workers 1 --timeout 120 app:app"]
