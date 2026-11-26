"""Pick spellings from the local dictionary. Never insert generated text."""
import json
import re
import sys
import time
from difflib import SequenceMatcher

from mlx_lm import generate, load
from mlx_lm.sample_utils import make_sampler

WORD = re.compile(r"(?<![A-Za-z0-9_./@+#-])[A-Za-z]+(?![A-Za-z0-9_/@+#-]|\.[A-Za-z0-9])")
TERM = re.compile(r"[A-Za-z][A-Za-z0-9_.+-]{1,39}")
INSTRUCTION = ("根据语境选择最可能的听写文本。0是原文，其他是程序怀疑某个词错拼的备选。"
               "只有原词明显不合语境且候选解释更合理时才改。若原意已通顺、确实是专名或证据不足，一律选0。只输出一个选项编号。")


def candidates(text, terms):
    words = list(WORD.finditer(text))
    known = {term.casefold() for term in terms}
    i = 0
    while i < len(words):
        word = words[i]
        i += 1
        start, end = word.span()
        if word.group().casefold() in known:
            continue
        if i < len(words) and text[end:words[i].start()] == " ":
            following = words[i]
            combined = (word.group() + following.group()).casefold()
            matches = [term for term in terms if term.casefold() == combined]
            if matches:
                i += 1
                # Two title-case words may be an intentional name, e.g. Read Me.
                if not (word.group().istitle() and following.group().istitle()):
                    yield start, following.end(), matches
                continue
        key = word.group().casefold()
        matches = [term for term in terms
                   if min(len(key), len(term)) / max(len(key), len(term)) >= .65
                   and SequenceMatcher(None, key, term.casefold()).ratio() >= .68]
        if matches:
            yield start, end, matches[:8]


def choose(model, tokenizer, text, start, end, options):
    before, after = text[max(0, start-90):start], text[end:end+90]
    spellings = [text[start:end], *options]
    numbered = "\n".join(f"{i}. {before}{word}{after}" for i, word in enumerate(spellings))
    messages = [{"role": "system", "content": INSTRUCTION}, {"role": "user", "content": numbered}]
    prompt = tokenizer.apply_chat_template(messages, add_generation_prompt=True, tokenize=False)
    answer = generate(model, tokenizer, prompt=prompt, max_tokens=4,
                      sampler=make_sampler(temp=0), verbose=False).strip()
    return spellings[int(answer)] if answer in {str(i) for i in range(len(spellings))} else spellings[0]


def correct(model, tokenizer, text, hints):
    deadline = time.monotonic() + .75
    terms = list(dict.fromkeys(term for term in hints.split() if TERM.fullmatch(term)))
    edits = []
    for start, end, options in candidates(text, terms):
        if time.monotonic() >= deadline:
            break
        edits.append((start, end, choose(model, tokenizer, text, start, end, options)))
    for start, end, spelling in reversed(edits):
        text = text[:start] + spelling + text[end:]
    return text


if __name__ == "__main__":
    try:
        model, tokenizer = load(sys.argv[1])
        choose(model, tokenizer, "修复READM", 2, 7, ["README"])
        print('{"ready":true}', flush=True)
        for line in sys.stdin.buffer:
            request = json.loads(line)
            text = correct(model, tokenizer, request["text"], request["terms"])
            print(json.dumps({"text": text}, ensure_ascii=False), flush=True)
    except Exception as error:
        print(json.dumps({"error": str(error)}), flush=True)
