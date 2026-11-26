"""Install the two public, pinned MLX model snapshots in the app's data folder."""
import hashlib
from pathlib import Path
import sys

from huggingface_hub import hf_hub_download, snapshot_download


def install(root, repo, revision, folder, digest, metadata):
    path = root / folder
    weight = path / "model.safetensors"

    def valid_weight():
        if not weight.is_file():
            return False
        with weight.open("rb") as stream:
            return hashlib.file_digest(stream, "sha256").hexdigest() == digest

    files = [*metadata, weight.name]
    if not all((path / name).is_file() for name in files):
        snapshot_download(repo, revision=revision, local_dir=path, allow_patterns=files, token=False)
    if not valid_weight():
        hf_hub_download(repo, weight.name, revision=revision, local_dir=path, force_download=True, token=False)
        if not valid_weight():
            raise RuntimeError(f"{repo} 权重校验失败，请重试下载")
    for name in metadata:
        if not (path / name).is_file():
            raise FileNotFoundError(path / name)
    print(f"{repo} 权重就绪")


if __name__ == "__main__":
    root = Path(sys.argv[1])
    common = ["config.json", "generation_config.json", "merges.txt", "tokenizer_config.json",
              "vocab.json", "model.safetensors.index.json"]
    install(root, "mlx-community/Qwen3-ASR-0.6B-4bit", "313d850181767edf09f00a9c289becca70e58cd0",
            "qwen3-asr-0.6b-4bit", "70c7e67e588062adce4f10796e47ad42ead51c6671eda61a0987eae38ca95ddf",
            common + ["preprocessor_config.json", "chat_template.json"])
    install(root, "mlx-community/Qwen3-4B-Instruct-2507-4bit", "50d427756c6b1b2fe0c0a10f67fbda1fc8e82c1b",
            "text-trial/Qwen3-4B-Instruct-2507-4bit", "2a73c6c248601ab904e035548abd8e6abb65ea27dcb5f342fb0a8910eb44173f",
            common + ["added_tokens.json", "chat_template.jinja", "special_tokens_map.json", "tokenizer.json"])
