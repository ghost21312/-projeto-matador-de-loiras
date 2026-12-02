"""Gera o version.json lido pelo app. Uso: MESSAGE=... VERSION=... BUILD=... python3 Scripts/manifest.py ipa/arquivo.ipa
Notas: linhas da mensagem do commit que começam com "- ". "[obrigatória]" marca a atualização como obrigatória."""
import json, os, sys, datetime
path = sys.argv[1].split("/", 1)[1] if sys.argv[1].startswith("updates/") else sys.argv[1]
msg = os.environ.get("MESSAGE", "")
mandatory = True  # toda versão nova é obrigatória (pedido do dono)
msg = msg.replace("[obrigatória]", "").replace("[obrigatoria]", "")
lines = [l.strip() for l in msg.splitlines() if l.strip() and not l.startswith(("Co-Authored-By", "Claude-Session"))]
notes = [l[2:].strip() for l in lines if l.startswith("- ")][:6] or lines[:1]
base = "https://raw.githubusercontent.com/ghost21312/mdl-updates/main/"
print(json.dumps({
    "build": int(os.environ["BUILD"]), "version": os.environ["VERSION"], "ipa": base + path,
    **({"ipaFull": base + os.environ["FULL"]} if os.environ.get("FULL") else {}),
    # Completa só pela chave nova: apps antigos do Scarlet leem ipaFull e entravam em loop com a extensão.
    **({"ipaSide": base + os.environ["SIDE"]} if os.environ.get("SIDE") else {}),
    **({"ipaPush": base + os.environ["PUSH"]} if os.environ.get("PUSH") else {}),
    **({"ipaPlain": base + os.environ["PLAIN"].split("/", 1)[1] if os.environ["PLAIN"].startswith("updates/") else base + os.environ["PLAIN"]} if os.environ.get("PLAIN") else {}),
    **({"ipaLive": base + os.environ["LIVE"].split("/", 1)[1] if os.environ["LIVE"].startswith("updates/") else base + os.environ["LIVE"]} if os.environ.get("LIVE") else {}),
    "page": "https://github.com/ghost21312/mdl-updates", "notes": notes, "mandatory": mandatory,
    "published": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}, ensure_ascii=False, indent=2))
