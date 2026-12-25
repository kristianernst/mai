"""A stand-in for OpenAI's Responses API, on this Mac only. `./verify talk` starts it and stops it.

The app sends what it would send to OpenAI. The relay asks a model the same through `codex exec`, the command line
that's signed in here, and hands the answer back as OpenAI would. README.md says how close that is to the real thing.
"""
import json, secrets, subprocess, tempfile, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

AT_ONCE = threading.Semaphore(4)

# What Codex brings along for coding, or from the owner's own setup. Juju's model has none of it.
OFF = """apps auth_elicitation browser_annotation_api browser_use browser_use_external browser_use_full_cdp_access chronicle
code_mode_host command_sessions_world_state computer_use deferred_tool_world_state goals guardian_approval hooks image_generation
in_app_browser in_app_chat incremental_tools memories mentions_v2 model_catalog_in_context model_catalog_lookup multi_agent
multi_agent_v2 plugins remote_plugin shell_snapshot shell_tool skill_mcp_dependency_install sleep_tool tool_suggest unified_exec
view_image workspace_dependencies""".split()
SETTINGS = ["approval_policy=\"never\"", "include_permissions_instructions=false", "include_apps_instructions=false", "project_doc_max_bytes=0",
            "include_collaboration_mode_instructions=false", "include_environment_context=false", "skills.include_instructions=false",
            # Left on, the model asks questions through it that nobody here can answer, for up to nine rounds.
            "tools.experimental_request_user_input={enabled=false}"]

ANSWERING = """

# How you answer
These are your tools, as JSON. The app runs them for you, so don't try to call them yourself:
{tools}

Write one JSON object. To use tools, give `calls`, in the order they should run. You get their results next, and can use more. When there is nothing left to do, give `message` instead: the words for the listener, or an empty string for none."""


def strict(schema):
    """The same schema the way structured output wants it: every field is there, and one that may be left out can be null."""
    if schema.get("type") == "object":
        needed, fields = schema.get("required", []), schema.get("properties", {})
        return {"type": "object", "additionalProperties": False, "required": list(fields),
                "properties": {k: strict(v) if k in needed else {"anyOf": [strict(v), {"type": "null"}]} for k, v in fields.items()}}
    return {**schema, "items": strict(schema["items"])} if "items" in schema else schema


def shape(tools):
    """Either calls to these tools or a message, and nothing else."""
    def one(**fields):
        return {"type": "object", "additionalProperties": False, "required": list(fields), "properties": fields}
    call = {"anyOf": [one(name={"type": "string", "enum": [t["name"]]}, arguments=strict(t["parameters"])) for t in tools]}
    ways = [one(calls={"type": "array", "minItems": 1, "items": call})] if tools else []
    return one(answer={"anyOf": [*ways, one(message={"type": "string"})]})


def words(content):
    return content if isinstance(content, str) else "".join(part.get("text", "") for part in content or [])


def transcript(items):
    """The input as text. A single sentence stays as it is, so the first request reads exactly like the real one."""
    if len(items) == 1:
        return words(items[0].get("content"))
    lines = []
    for item in items:
        match item.get("type", "message"):
            case "message": lines.append(f"<{item['role']}>\n{words(item.get('content'))}\n</{item['role']}>")
            case "function_call": lines.append(f"<your_call id=\"{item['call_id']}\">{item['name']} {item['arguments']}</your_call>")
            case "function_call_output": lines.append(f"<result id=\"{item['call_id']}\">\n{words(item['output'])}\n</result>")
    return "\n".join(lines)


def brief(value, limit=170):
    text = " / ".join(line.strip() for line in str(value).splitlines() if line.strip())
    return text if len(text) <= limit else text[:limit] + f"… ({len(str(value).splitlines())} lines)"


class Relay:
    def __init__(self, model, log):
        self.model, self.log, self.folder = model, log, tempfile.TemporaryDirectory(prefix="juju-talk-")
        self.lock, self.steps, self.asked = threading.Lock(), {}, []  # steps by conversation, asked: (seconds, tokens in, tokens out)
        # Codex's own list of models, without the tools it would give each of them.
        listed = json.loads(subprocess.run(["codex", "debug", "models"], capture_output=True, text=True, timeout=60).stdout)["models"]
        if model not in [m["slug"] for m in listed]:
            raise SystemExit(f"Codex has no model called {model}. It has {', '.join(m['slug'] for m in listed if m['visibility'] == 'list')}")
        for m in listed:
            m.update(tool_mode="direct", multi_agent_version=None, experimental_supported_tools=[], shell_type="disabled", apply_patch_tool_type=None,
                     supports_search_tool=False, model_messages=None, base_instructions="")
            m.pop("multi_agent_reasoning_effort", None)
        self.models = Path(self.folder.name, "models.json")
        self.models.write_text(json.dumps({"models": listed}))
        # Whoever doesn't know the address can't use the owner's plan through it.
        self.key, relay = secrets.token_hex(12), self
        class Door(BaseHTTPRequestHandler):
            def do_GET(self): relay.get(self)
            def do_POST(self): relay.post(self)
            def log_message(self, *_): pass
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Door)  # 0 is any free port, always above 49151
        self.server.daemon_threads = True
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.url = f"http://127.0.0.1:{self.server.server_port}/{self.key}"

    def stop(self):
        self.server.shutdown()
        self.folder.cleanup()

    def place(self, door):
        """/key/conversation/what"""
        parts = door.path.strip("/").split("/")
        if len(parts) == 3 and secrets.compare_digest(parts[0], self.key):
            return parts[1], parts[2]
        door.send_error(404)
        return None, None

    def get(self, door):
        talk, what = self.place(door)
        if not talk:
            return
        if what == "models":
            body = {"models": [{"slug": self.model, "display_name": self.model, "visibility": "list"}]}
        else:  # steps: what the model did since somebody last asked
            with self.lock:
                body = [step["text"] + (f" → {step['result']}" if step.get("result") is not None else "") for step in self.steps.pop(talk, [])]
        data = json.dumps(body).encode()
        door.send_response(200)
        door.send_header("Content-Type", "application/json")
        door.send_header("Content-Length", str(len(data)))
        door.end_headers()
        door.wfile.write(data)

    def post(self, door):
        talk, what = self.place(door)
        if not talk:
            return
        body = json.loads(door.rfile.read(int(door.headers["Content-Length"])))
        self.note_results(talk, body["input"])
        door.send_response(200)
        door.send_header("Content-Type", "text/event-stream")
        door.end_headers()
        def send(event):
            door.wfile.write(f"data: {json.dumps(event)}\n\n".encode())
            door.wfile.flush()
        found, began = {}, time.time()
        asking = threading.Thread(target=lambda: found.update(self.ask(body)))
        try:
            send({"type": "response.created"})
            asking.start()
            while asking.is_alive():
                asking.join(3)
                door.wfile.write(b": still thinking\n\n")
                door.wfile.flush()
            if error := found.get("error"):
                self.add(talk, f"NO ANSWER after {time.time() - began:.0f} s: {brief(error)}")
                return send({"type": "response.failed", "response": {"error": {"code": "relay"}}})
            for item in found["items"]:
                send({"type": "response.output_item.done", "item": item})
            send({"type": "response.completed", "response": {"status": "completed"}})
        except OSError:
            self.add(talk, f"THE APP STOPPED WAITING after {time.time() - began:.0f} s")
        else:
            for item in found["items"]:
                if item["type"] == "message":
                    self.add(talk, f"says “{brief(item['content'][0]['text'], 600)}”")
                else:
                    given = ", ".join(f"{k}: {json.dumps(v, ensure_ascii=False)}" for k, v in json.loads(item["arguments"]).items())
                    self.add(talk, f"{item['name']}({brief(given, 400)})", item["call_id"])

    def add(self, talk, text, call=None):
        with self.lock:
            self.steps.setdefault(talk, []).append({"text": text, "call": call})

    def note_results(self, talk, items):
        results = {i["call_id"]: words(i["output"]) for i in items if i.get("type") == "function_call_output"}
        with self.lock:
            for step in self.steps.get(talk, []):
                if step["call"] in results:
                    step["result"] = brief(results[step["call"]])

    def ask(self, body):
        """One answer from the model, as items of the Responses API."""
        tools = [t for group in body.get("tools", []) for t in group.get("tools", [group]) if t["type"] == "function"]
        record = {"at": time.time(), "instructions": body["instructions"], "input": body["input"]}
        try:
            with AT_ONCE, tempfile.TemporaryDirectory(dir=self.folder.name) as folder:
                rules, form = Path(folder, "instructions.md"), Path(folder, "shape.json")
                rules.write_text(body["instructions"] + (ANSWERING.format(tools=json.dumps(tools, ensure_ascii=False, indent=1)) if tools else ""))
                form.write_text(json.dumps(shape(tools)))
                settings = [*SETTINGS, f"model_instructions_file={json.dumps(str(rules))}", f"model_catalog_json={json.dumps(str(self.models))}"]
                began = time.time()
                done = subprocess.run(["codex", "exec", "--strict-config", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check", "--sandbox", "read-only",
                                       "--no-subagents", "--no-read-memories", "--web-search", "disabled", "--model", body["model"],
                                       "--effort", body.get("reasoning", {}).get("effort", "low"), "--output-schema", str(form), "--json",
                                       *(word for name in OFF for word in ("--disable", name)), *(word for s in settings for word in ("-c", s)), "-"],
                                      input=transcript(body["input"]), cwd=folder, capture_output=True, text=True, timeout=25)
            events = [json.loads(line) for line in done.stdout.splitlines() if line.startswith("{")]
            said = [e["item"]["text"] for e in events if e["type"] == "item.completed" and e["item"]["type"] == "agent_message"]
            used = next((e["usage"] for e in events if e["type"] == "turn.completed"), None)
            if not said or not used:
                return {"error": next((str(e.get("message") or e.get("error")) for e in events if e["type"] in ("error", "turn.failed")), done.stderr[-300:])}
            self.asked.append((time.time() - began, used["input_tokens"], used["output_tokens"]))
            answer = json.loads(said[-1])["answer"]
            record.update(answer=answer, seconds=round(time.time() - began, 1), tokens=used)
            return {"items": self.items(answer)}
        except (subprocess.TimeoutExpired, ValueError, KeyError) as problem:
            return {"error": repr(problem)[:300]}
        finally:
            with self.lock, open(self.log, "a") as log:
                log.write(json.dumps(record, ensure_ascii=False) + "\n")

    def items(self, answer):
        if "message" in answer:
            return [{"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": answer["message"], "annotations": []}]}]
        return [{"type": "function_call", "call_id": f"call_{secrets.token_hex(8)}", "namespace": "music", "name": call["name"],
                 "arguments": json.dumps({k: v for k, v in call["arguments"].items() if v is not None}, ensure_ascii=False)} for call in answer["calls"]]
