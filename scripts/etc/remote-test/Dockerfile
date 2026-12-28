FROM ubuntu:24.04@sha256:b70dd3c4c01054b2d52f59986b17a9b070612a0a8eee1bc8a8dde885bd120e18
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv git ca-certificates jq make shellcheck ripgrep gettext-base openssl curl zsh procps file \
 && rm -rf /var/lib/apt/lists/* \
 && curl -fsSLo /tmp/bats.tar.gz https://github.com/bats-core/bats-core/archive/refs/tags/v1.14.0.tar.gz \
 && echo 'bb537b70b15b732f6d8827dd6578e3d8ce166636ce1f18ea9a074184fcce9177  /tmp/bats.tar.gz' | sha256sum -c - \
 && tar -xzf /tmp/bats.tar.gz -C /tmp \
 && /tmp/bats-core-1.14.0/install.sh /usr/local \
 && curl -fsSLo /tmp/yq https://github.com/mikefarah/yq/releases/download/v4.55.1/yq_linux_arm64 \
 && echo '69d0349df0e6b6bcedc7261d4672c09169505fbbbce277e4a20dcec8ee7580e9  /tmp/yq' | sha256sum -c - \
 && install -m 755 /tmp/yq /usr/local/bin/yq \
 && rm -rf /tmp/bats.tar.gz /tmp/bats-core-1.14.0 /tmp/yq \
 && python3 -m venv /opt/remote-test/venv && /opt/remote-test/venv/bin/pip install --no-cache-dir pytest==9.1.1 PyYAML==6.0.2
COPY entry.py /opt/remote-test/entry.py
COPY faults.py /opt/remote-test/faults.py
RUN useradd --uid 10001 --no-create-home --home-dir /tmp/home --shell /usr/sbin/nologin runner \
 && chown -R root:root /opt/remote-test && chmod -R a+rX,go-w /opt/remote-test
USER 10001:10001
ENV PATH=/opt/remote-test/venv/bin:$PATH
ENTRYPOINT ["/opt/remote-test/venv/bin/python", "-I", "/opt/remote-test/entry.py"]
