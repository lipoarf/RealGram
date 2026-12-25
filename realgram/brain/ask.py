"""Asks the phone's model the same questions the probe app does, on a computer: python ask.py <model.litertlm>."""
import json
import pathlib
import sys
import time

import litert_lm

QUESTIONS = json.loads((pathlib.Path(__file__).parent / "questions.json").read_text(encoding="utf-8"))
SAMPLER = litert_lm.SamplerConfig(top_k=1, top_p=1.0, temperature=0.0, seed=0)


class Tool(litert_lm.Tool):
    def __init__(self, description):
        self.description = description

    def get_tool_description(self):
        return {"type": "function", "function": self.description}

    def execute(self, param):
        raise NotImplementedError("the calls are only looked at")


TOOLS = [Tool(description) for description in QUESTIONS["tools"]]


def text_of(response):
    return "".join(part.get("text", "") for part in response.get("content") or [] if part.get("type") == "text").strip()


def holds(expected, found):
    if isinstance(expected, bool):
        return found is expected or str(found).lower() == str(expected).lower()
    return any(part in str(found).lower().replace("ё", "е") for part in expected.split("|"))


def ask(engine, system, message, tools=None):
    with engine.create_conversation(
        messages=[litert_lm.Message.system(system)] if system else None,
        tools=tools,
        automatic_tool_calling=False,
        sampler_config=SAMPLER,
    ) as conversation:
        return conversation.send_message(message)


def main():
    started = time.time()
    with litert_lm.Engine(sys.argv[1], backend=litert_lm.Backend.CPU(), max_num_tokens=4096) as engine:
        print(f"loaded in {time.time() - started:.1f} s", flush=True)
        right = 0
        for command in QUESTIONS["commands"]:
            started = time.time()
            response = ask(engine, QUESTIONS["system"], command["say"], TOOLS)
            calls = [call["function"] for call in response.get("tool_calls") or []]
            text = text_of(response)
            if command["tool"] is None:
                good = not calls and bool(text) and holds(command["args"].get("answer", ""), text)
            else:
                good = len(calls) == 1 and calls[0]["name"] == command["tool"] and all(
                    holds(expected, (calls[0].get("arguments") or {}).get(name, "")) for name, expected in command["args"].items()
                )
            right += good
            shown = "; ".join(f"{call['name']} {json.dumps(call.get('arguments'), ensure_ascii=False)}" for call in calls) or text
            print(f"{'  ok ' if good else 'WRONG'} {time.time() - started:4.1f} s  {command['say']}  ->  {shown}", flush=True)
        print(f"Команды: {right} из {len(QUESTIONS['commands'])}\n", flush=True)
        for judge in QUESTIONS["judges"]:
            right = 0
            for message, expected in judge["messages"]:
                answer = text_of(ask(engine, judge["system"], message))
                good = answer.lower().startswith("да" if expected else "нет")
                right += good
                print(f"{'  ok ' if good else 'WRONG'} {message}  ->  {answer}", flush=True)
            print(f"{judge['title']}: {right} из {len(judge['messages'])}\n", flush=True)
        print("Пересказ:", text_of(ask(engine, QUESTIONS["retell"]["system"], QUESTIONS["retell"]["chat"])), "\n", flush=True)
        started = time.time()
        story = text_of(ask(engine, None, QUESTIONS["story"]))
        print(f"Рассказ ({time.time() - started:.1f} s):", story, flush=True)


main()
