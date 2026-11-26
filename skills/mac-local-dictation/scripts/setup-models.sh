#!/bin/bash
set -eu
root=${1:-"$HOME/Library/Application Support/LocalDictation"}
if [ "$(uname -sm)" != "Darwin arm64" ]; then
    echo "请在 Apple 芯片 Mac 上使用原生 arm64 终端运行。" >&2
    exit 1
fi
mkdir -p "$root"
for env in asr-env text-env; do
    if [ ! -x "$root/$env/bin/python" ]; then uv venv --python 3.12 "$root/$env"; fi
done
uv pip install --python "$root/asr-env/bin/python" 'mlx-qwen3-asr==0.4.4'
uv pip install --python "$root/text-env/bin/python" 'mlx-lm==0.32.2'
"$root/asr-env/bin/python" "$(dirname "$0")/fetch-models.py" "$root"
