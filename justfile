set shell := ["bash", "-euo", "pipefail", "-c"]

# Sync VERSION and the pinned install instructions to the given version.
# Defaults to the current VERSION value.
release version="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -n "{{version}}" ]]; then
        ruby tools/release/set_version.rb "{{version}}"
    else
        ruby tools/release/set_version.rb "$(cat VERSION)"
    fi
    ruby tools/release/release.rb prepare
