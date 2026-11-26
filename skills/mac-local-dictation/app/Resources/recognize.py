"""Persistent local recognizer. One request and one reply per line over private pipes."""
import base64
import json
import sys

import numpy as np
from mlx_qwen3_asr import Session


def reply(**fields):
    print(json.dumps(fields, ensure_ascii=False), flush=True)


try:
    session = Session(sys.argv[1])
    # Initialize the Metal kernels before the first hotkey.
    session.transcribe(np.zeros(16000, dtype=np.float32), language="Chinese", max_new_tokens=4)
    reply(ready=True)
    for line in sys.stdin.buffer:
        request = json.loads(line)
        samples = np.frombuffer(base64.b64decode(request["pcm"], validate=True), dtype="<f4")
        result = session.transcribe(samples, language="Chinese", context=request["terms"],
                                    max_new_tokens=min(448, 32 + len(samples) // 800))
        reply(text=result.text.strip())
except Exception as error:
    reply(error=str(error))
