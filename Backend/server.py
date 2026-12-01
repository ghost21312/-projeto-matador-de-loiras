"""Servidor pessoal para análise opcional. Publique atrás de um proxy HTTPS."""
import hmac
import json
import os
import sqlite3
import urllib.request
from datetime import date
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

AREAS = ["Felicidade", "Saúde física e mental", "Propósito", "Caráter e disciplina", "Relacionamentos", "Financeiro"]
TOKEN = os.environ["MDL_ACCESS_TOKEN"]
KEY = os.environ["OPENAI_API_KEY"]
if len(TOKEN) < 32:
    raise ValueError("Configure um token aleatório com pelo menos 32 caracteres.")
SCHEMA = {"type": "object", "additionalProperties": False, "properties": {
    "areas": {"type": "array", "items": {"type": "string", "enum": AREAS}},
    **{k: {"type": "array", "items": {"type": "string"}} for k in ("benefits", "risks", "records")}
}, "required": ["areas", "benefits", "risks", "records"]}


def reserve():
    with sqlite3.connect(os.environ.get("MDL_QUOTA_DB", "quota.sqlite3")) as db:
        db.execute("create table if not exists usage(day text primary key, n integer not null)")
        db.execute("begin immediate")
        today = date.today().isoformat()
        row = db.execute("select n from usage where day=?", (today,)).fetchone()
        if row and row[0] >= 20:
            return False
        db.execute("insert into usage values(?,1) on conflict(day) do update set n=n+1", (today,))
        return True


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, obj):
        data = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        if self.path != "/experience":
            return self.reply(404, {})
        if not hmac.compare_digest(self.headers.get("Authorization", ""), "Bearer " + TOKEN):
            return self.reply(401, {})
        try:
            size = int(self.headers.get("Content-Length", 0))
            if not 0 < size <= 24000:
                return self.reply(413, {})
            text = json.loads(self.rfile.read(size))["text"]
            if not isinstance(text, str) or not 1 <= len(text.strip()) <= 4000:
                return self.reply(400, {})
        except (TypeError, ValueError, KeyError):
            return self.reply(400, {})
        if not reserve():
            return self.reply(429, {})
        try:
            body = {"model": os.environ.get("OPENAI_MODEL", "gpt-4.1-mini"), "store": False,
                    "messages": [{"role": "system", "content": "Organize apenas o relato em português. Sugira registros para revisão. Indique possibilidades com linguagem cautelosa. Evite diagnósticos, alegações científicas, conselhos médicos e notas. Não infira conquistas românticas. Deixe listas vazias quando faltar evidência."},
                                 {"role": "user", "content": text}],
                    "response_format": {"type": "json_schema", "json_schema": {"name": "experiencia", "strict": True, "schema": SCHEMA}}}
            request = urllib.request.Request("https://api.openai.com/v1/chat/completions", data=json.dumps(body).encode(), headers={"Authorization": "Bearer " + KEY, "Content-Type": "application/json"})
            with urllib.request.urlopen(request, timeout=35) as response:
                result = json.loads(json.load(response)["choices"][0]["message"]["content"])
            if set(result) != set(SCHEMA["required"]) or any(not isinstance(v, list) or len(v)>20 or any(not isinstance(s,str) or len(s)>1000 for s in v) for v in result.values()) or not set(result["areas"]) <= set(AREAS):
                raise ValueError("schema")
            self.reply(200, result)
        except Exception:
            self.reply(502, {"error": "Análise indisponível."})


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(os.environ.get("PORT", "8080"))), Handler).serve_forever()
