FROM python:3.14-slim


ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1


WORKDIR /app


# Apply the latest Debian security patches, then clean the package lists
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*


RUN useradd --create-home --uid 1000 appuser


COPY requirements.txt .
# Install app dependencies, then remove the installers: the app never needs pip at runtime
RUN pip install --no-cache-dir -r requirements.txt \
    && pip uninstall -y pip setuptools wheel


COPY --chown=appuser:appuser . .


USER appuser


EXPOSE 8000


CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
