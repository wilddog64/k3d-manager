# M2 remote test runner

The remote test runner uses a dedicated clean clone at `~/.k3dm/remote-test-src`. After promoting code, move that clone to the promoted commit in detached mode. The key installer refuses a branch checkout or local changes.

On the M2, build the pinned test image with `make remote-test-image`, then install a dedicated Ed25519 public key with `make remote-test-key-install PUB=<file> [REPO=<path>] [FROM=<address>]`. The key is restricted to the forced command and cannot open a shell or forward connections. Keep the private key on the M4.

`make remote-test-off` disables new work. `make remote-test-off STOP=1` also stops the current job. `make remote-test-on` removes both switches. Jobs are refused while the Mac is on battery, free memory is below 25%, the E2E runner lock exists, Docker is unavailable, the pinned image is missing or mismatched, or another job holds the lock. The job runs in a sealed container with no network or host mounts, as user 10001, with a read-only root and bounded CPU, memory, process, input, output, and time limits.

The M2 does not unpack or inspect submitted jobs; the container validates the bundle and patch, then runs only the listed pytest files.
