#!/bin/bash
# Require a device link SDK that supports the expanded layout.
set -euo pipefail
exec bash "$(dirname "$0")/package-ios.sh" --duo "$@"
