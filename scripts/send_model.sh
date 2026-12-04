#!/usr/bin/env bash

(
    classifier_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../classifier" && pwd) || exit
    "$classifier_dir/.venv/bin/python" "$classifier_dir/send_model.py" /dev/ttyUSB0 "$@"
)
