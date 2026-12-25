#!/usr/bin/env python3
"""A stand-in for OpenAI, to try “Continue with ChatGPT” in the simulator without anyone's account.

    python3 fake_openai.py [port]
    xcrun simctl spawn "$SIM_UDID" defaults write com.mai.agent MAI_CHATGPT_SERVER http://127.0.0.1:18444

Open /next/limit, /next/busy, /next/ineligible, /next/ended or /next/cut to spoil the next answer.
Only debug builds look at MAI_CHATGPT_SERVER. Nothing here talks to the internet.
"""
import base64, hashlib, html, json, os, secrets, subprocess, sys, tempfile, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlencode, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18444
ISSUER = f"http://127.0.0.1:{PORT}"
PLAN = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
KEY = os.path.join(tempfile.mkdtemp(prefix="fake-openai-"), "key.pem")
subprocess.run(["openssl", "genrsa", "-out", KEY, "2048"], check=True, capture_output=True)
MODULUS = bytes.fromhex(subprocess.run(["openssl", "rsa", "-in", KEY, "-noout", "-modulus"], check=True, capture_output=True, text=True).stdout.strip().split("=")[1])
codes, refresh_tokens, spoil = {}, {}, []


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def id_token(client, nonce):
    claims = {"iss": ISSUER, "aud": client, "sub": "user-1", "exp": int(time.time()) + 600, "nonce": nonce, "name": "Robin Example", "email": "robin@example.com"}
    content = ".".join(b64(json.dumps(part).encode()) for part in ({"alg": "RS256", "kid": "one"}, claims))
    return content + "." + b64(subprocess.run(["openssl", "dgst", "-sha256", "-sign", KEY], input=content.encode(), check=True, capture_output=True).stdout)


def answer(question):
    """The words, and the page they lean on."""
    q = question.lower()
    if "hvor" in q or "hvem" in q or "hvad" in q:
        return "Den går i mol og bevæger sig næsten ikke, så den føles som en, der tænker højt.", None
    if "mean" in q:
        return ("It’s about someone looking back at what they’ve lost and whom they’ve hurt, and finding little left to hold on to. "
                "When an old man sings it, the same words sound like a farewell, which is why so many people think of this version first."), None
    if "wine" in q:
        return "Something light and red with a bit of bite, like a Chianti. It holds its own against tomato without shouting.", None
    if "tour" in q or "festival" in q or "this year" in q:
        return "Yes, there are dates this summer, though I can’t tell how many tickets are left. ([example.com](https://www.example.com/tour))", ("https://www.example.com/tour", "Tour dates")
    if "drum" in q:
        return "I’m not sure who’s on drums here, and I’d rather not guess. The credits on the album should say.", None
    if "dad" in q or "navy" in q:
        return '{"action":"play","track_ids":[%s],"spoken_line":"One for the old sailor.","mood":"golden"}', None
    return "It’s in a minor key and hardly moves, so it feels like someone thinking out loud. The words are about losing someone, and nobody hurries them.", None


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        print(time.strftime("%H:%M:%S"), self.command, urlparse(self.path).path, flush=True)

    def reply(self, status, body=b"", kind="application/json", **headers):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        for name, value in {"Content-Type": kind, "Content-Length": len(body), "x-request-id": "req_fake", **headers}.items():
            self.send_header(name, str(value))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        url, q = urlparse(self.path), {k: v[0] for k, v in parse_qs(urlparse(self.path).query).items()}
        if url.path == "/.well-known/openid-configuration":
            self.reply(200, {"issuer": ISSUER, "jwks_uri": ISSUER + "/jwks", "revocation_endpoint": ISSUER + "/revoke"})
        elif url.path == "/jwks":
            self.reply(200, {"keys": [{"kty": "RSA", "kid": "one", "alg": "RS256", "use": "sig", "n": b64(MODULUS), "e": "AQAB"}]})
        elif url.path == "/v1/models":
            self.reply(200, {"models": [{"slug": s, "display_name": s, "visibility": "list"} for s in ("gpt-6.2-sol", "gpt-6-luna", "gpt-6.1-terra")]})
        elif url.path.startswith("/next/"):
            spoil.append(url.path[6:])
            self.reply(200, {"next": spoil})
        elif url.path == "/api/accounts/authorize":
            client = "oaiapp_" + secrets.token_hex(6) if q["client_id"] == "dynamic_agent_client" else q["client_id"]
            def link(label, **extra):
                return f'<p><a href="{html.escape(q["redirect_uri"] + "?" + urlencode({"state": q["state"], **extra}))}">{label}</a>'
            def allow(scope):
                code = secrets.token_hex(8)
                codes[code] = (client, q, scope)
                return {"code": code, "scope": scope, "client_id": client}
            page = (f'<!doctype html><meta name=viewport content="width=device-width"><style>body{{font:20px system-ui;margin:2em}}a{{font-size:22px}}</style>'
                    f'<h2>Fake sign-in</h2><p>{html.escape(q.get("agent_name_hint", "A known app"))} wants to use your plan.'
                    + link("Allow", **allow(PLAN)) + link("Allow without the plan", **allow("openid profile email")) + link("Turn down", error="access_denied"))
            self.reply(200, page.encode(), "text/html; charset=utf-8")
        else:
            self.reply(404)

    def do_POST(self):
        path, body = urlparse(self.path).path, self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        if path == "/v1/responses":
            return self.stream(json.loads(body))
        form = {k: v[0] for k, v in parse_qs(body).items()}
        if path == "/revoke":
            refresh_tokens.pop(form.get("token"), None)
            return self.reply(200)
        if path != "/api/accounts/oauth/token":
            return self.reply(404)
        if form["grant_type"] == "refresh_token":
            known = refresh_tokens.pop(form["refresh_token"], None)
            if not known:
                return self.reply(400, {"error": "refresh_token_reused"})
            client, nonce, scope = known
        else:
            client, q, scope = codes.pop(form["code"], (None, {}, ""))
            nonce = q.get("nonce", "")
            if client != form["client_id"] or b64(hashlib.sha256(form["code_verifier"].encode()).digest()) != q["code_challenge"] or form["redirect_uri"] != q["redirect_uri"]:
                return self.reply(400, {"error": "invalid_grant"})
        token = secrets.token_hex(16)
        refresh_tokens[token] = (client, nonce, scope)
        self.reply(200, {"access_token": secrets.token_hex(16), "refresh_token": token, "id_token": id_token(client, nonce), "token_type": "Bearer", "expires_in": 3600, "scope": scope})

    def stream(self, body):
        trouble = spoil.pop(0) if spoil else None
        failures = {"limit": (429, "subscription_sharing_usage_limit_exceeded"), "busy": (503, "subscription_sharing_usage_unavailable"),
                    "ineligible": (403, "subscription_sharing_user_not_eligible"), "ended": (401, "subscription_sharing_invalid_user")}
        if trouble in failures:
            if trouble == "ended":
                refresh_tokens.clear()
            return self.reply(failures[trouble][0], {"error": {"code": failures[trouble][1], "message": trouble}})
        found = [item["output"] for item in body["input"] if item.get("type") == "function_call_output"]
        question = body["input"][0]["content"].rsplit("Listener: ", 1)[-1]
        text, source = answer(question)
        if text.startswith("{") and not found:
            items = [{"type": "function_call", "call_id": "call_1", "namespace": "music", "name": "search_catalog", "arguments": json.dumps({"query": "sea shanty"})}]
        else:
            if text.startswith("{"):
                text %= ",".join(json.dumps(line.split(" | ")[0][3:]) for line in found[0].splitlines()[:4])
            notes = [{"type": "url_citation", "url": source[0], "title": source[1], "start_index": 0, "end_index": 1}] if source else []
            items = [{"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": text, "annotations": notes}]}]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Connection", "close")
        self.end_headers()
        def event(value):
            self.wfile.write(f'event: {value["type"]}\ndata: {json.dumps(value)}\n\n'.encode())
            self.wfile.flush()
        time.sleep(0.5)
        event({"type": "response.created"})
        for word in text.split(" ")[:4 if trouble == "cut" else None]:
            event({"type": "response.output_text.delta", "delta": word + " "})
            time.sleep(0.02)
        if trouble != "cut":
            for item in items:
                event({"type": "response.output_item.done", "item": item})
            event({"type": "response.completed", "response": {"status": "completed"}})
        self.close_connection = True


if __name__ == "__main__":
    print("Fake OpenAI at", ISSUER, flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
