FROM python:3.11-slim

# Debian security fixes land between two releases of the base image
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*

WORKDIR /docs

# Install MkDocs and dependencies
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt \
 && pip uninstall -y setuptools   # comes with python:slim, mkdocs does not use it; its bundled copies carry findings

# Copy documentation
COPY mkdocs.yml .
COPY docs/ docs/

# Expose MkDocs default port
EXPOSE 8000

# Serve documentation
CMD ["mkdocs", "serve", "--dev-addr=0.0.0.0:8000"]
