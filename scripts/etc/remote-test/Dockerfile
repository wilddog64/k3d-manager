FROM ubuntu:24.04@sha256:b70dd3c4c01054b2d52f59986b17a9b070612a0a8eee1bc8a8dde885bd120e18
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv git ca-certificates && rm -rf /var/lib/apt/lists/* \
 && python3 -m venv /opt/remote-test/venv && /opt/remote-test/venv/bin/pip install --no-cache-dir pytest==9.1.1
COPY entry.py /opt/remote-test/entry.py
RUN chown -R root:root /opt/remote-test && chmod -R a+rX,go-w /opt/remote-test
USER 10001:10001
ENV PATH=/opt/remote-test/venv/bin:$PATH
ENTRYPOINT ["/opt/remote-test/venv/bin/python", "-I", "/opt/remote-test/entry.py"]
