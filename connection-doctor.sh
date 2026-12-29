#!/usr/bin/env bash
set -euo pipefail
exec python3 - "$0" "$@" <<'PY'
import argparse
import configparser
import io
import json
import os
from pathlib import Path
import re
import shlex
import sys
import tempfile
from datetime import datetime, timezone
from urllib.parse import urlsplit

AGENTS = ("opencode", "copilot", "codex", "claude-code", "hermes", "pi", "ohmypi")
ROOT = Path(sys.argv[1]).resolve().parents[1]
HOME = Path.home()
LOCAL = "http://127.0.0.1"
GLIMMER_URL = LOCAL + ":8000/v1"
GLIMMER_RESPONSES_URL = LOCAL + ":8001/v1"
MODEL_ALIASES = {"llm-asm": "llm.asm", "llm.asm-qwen4": "llm.asm", "ninfer-qwen38": "ninfer-qwen38-27b", "ninfer-qwen4": "ninfer-qwen4-moe", "qwen4-moe": "ninfer-qwen4-moe",
                 "llama-server-qwen4": "qwen4-35b-a3b", "muse-inference": "glimmer", "glimmer_1_5": "glimmer"}
STAMP = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")


def directory(variable, default):
    return Path(os.environ.get(variable) or default).expanduser()


def yaml_parser():
    try:
        from ruamel.yaml import YAML
    except ImportError:
        import yaml

        class PyYaml:
            @staticmethod
            def load(source):
                return yaml.safe_load(source)

            @staticmethod
            def dump(config, output):
                return yaml.safe_dump(config, output, sort_keys=False)

        return PyYaml()
    parser = YAML()
    parser.preserve_quotes = True
    return parser


def toml_parser():
    try:
        import tomlkit
    except ImportError:
        import toml
        return toml
    return tomlkit


def catalog(include_proxy):
    qwen4_host = "http://orin2" if os.uname().nodename.split(".")[0] == "orin1" else LOCAL
    result = {
        "ista-daslab-q38-27b": (LOCAL + ":8080/v1", "ista-daslab-q38-27b", 4096, None),
        "nari-llama": (LOCAL + ":8080/v1", "nari-llama", 4096, None),
        "ninfer-qwen38-27b": (LOCAL + ":8080/v1", "qwen3.8-27b", 32768, None),
        "ninfer-qwen36-35b-a3b": (LOCAL + ":8080/v1", "qwen3.6-35b-a3b", 32768, None),
        "ninfer-qwen4-moe": ("http://orin2:8081/v1", "qwen4-moe", 131072, None),
        "qwen4-35b-a3b": (qwen4_host + ":1701/v1", "qwen4-35b-a3b", 65536, None),
    }
    tess_dir = directory("TESS_MODEL_DIR", ROOT / "Tess-4.5-26B-A3B-GGUF")
    tess_quant = os.environ.get("TESS_QUANT") or "NVFP4"
    tess_port = int(os.environ.get("TESS_PORT") or "8787")
    if not 1 <= tess_port <= 65535:
        raise ValueError("TESS_PORT must be between 1 and 65535")
    tess_model = tess_dir / f"Tess-4.5-Inkling-2-Mini-{tess_quant}.gguf"
    result["tess-4.5-26b-a3b"] = (f"{LOCAL}:{tess_port}/v1", str(tess_model), 32768, None)
    router = configparser.ConfigParser(interpolation=None)
    router_path = ROOT / "llama-server.ini"
    if router_path.exists():
        router.read_string("[preset]\n" + router_path.read_text(), source=str(router_path))
    for section in router.sections():
        model = router[section]
        if model.get("model"):
            result[section] = (LOCAL + ":1701/v1", model.get("alias", section),
                               model.getint("ctx-size", 32768), None)
    asm_settings = HOME / ".config/llm.asm/settings.json"
    asm_context = json.loads(asm_settings.read_text())["context"] if asm_settings.exists() else 32768
    result["llm.asm"] = (LOCAL + ":8083/v1", "qwen4-35b-a3b", asm_context, None)
    result["strata"] = ("http://orin2:8082/v1", "strata", 32768, None)
    settings = HOME / ".config/vllm/settings.json"
    cfg = json.loads(settings.read_text()) if settings.exists() else {}
    port = int(os.getenv("VLLM_PORT") or cfg.get("port", 8083))
    context = int(os.getenv("VLLM_CONTEXT") or cfg.get("context", 4096))
    if not 1 <= port <= 65535 or context < 1:
        raise ValueError("Invalid VLLM_PORT or VLLM_CONTEXT")
    result["vllm"] = (f"{LOCAL}:{port}/v1", "vllm", context, None)
    result["glimmer"] = (GLIMMER_URL, "glimmer_1_5", 16384, None)
    result["magnitude-qwen4-35b-a3b"] = (
        LOCAL + ":10100/inference/v1", "local:qwen4-35b-a3b-q4_k_m:d5a8fa3058a8", 393216, None)
    if include_proxy:
        with (ROOT / "litellm/config.yaml").open() as source:
            proxy = yaml_parser().load(source)
        for entry in proxy.get("model_list", []):
            name = entry["model_name"]
            if name in result:
                result["litellm-" + name] = (LOCAL + ":4000/v1", name, result[name][2],
                                             os.getenv("LITELLM_API_KEY"))
    return result


def selection(given, choices, label):
    if not given:
        if not sys.stderr.isatty():
            raise ValueError(f"Pass --{label} for noninteractive use")
        for i, name in enumerate(choices, 1):
            print(f"  {i:2}  {name}", file=sys.stderr)
        print(f"Select {label}s (comma or space separated, or all): ", end="", file=sys.stderr, flush=True)
        with open("/dev/tty") as terminal:
            given = [terminal.readline()]
    selected = []
    for item in re.split(r"[,\s]+", " ".join(given).strip()):
        if label == "model":
            item = MODEL_ALIASES.get(item, item)
        elif label == "agent" and item == "opencode2":
            item = "opencode"
        if item == "all":
            selected.extend(choices)
        elif item in choices:
            selected.append(item)
        elif item.isdecimal() and 1 <= int(item) <= len(choices):
            selected.append(choices[int(item) - 1])
        else:
            raise ValueError(f"Unknown {label}: {item!r}")
    return list(dict.fromkeys(selected))


def jsonc(text):
    pattern = r'"(?:\\.|[^"\\])*"|//[^\r\n]*|/\*[\s\S]*?\*/'
    text = re.sub(pattern, lambda m: m[0] if m[0].startswith('"') else " ", text)
    return re.sub(r'"(?:\\.|[^"\\])*"|,(?=\s*[}\]])',
                  lambda m: m[0] if m[0].startswith('"') else "", text)


def read_config(path, kind):
    old = path.read_text() if path.exists() else None
    if kind == "yaml":
        parsed = yaml_parser().load(old) if old else {}
    elif kind == "toml":
        parsed = toml_parser().loads(old or "")
    else:
        parsed = json.loads(jsonc(old) if kind == "jsonc" else old) if old else {}
    if parsed is None and kind == "yaml":
        parsed = {}
    if not isinstance(parsed, dict):
        raise ValueError(f"Expected an object in {path}")
    return old, parsed


def render(config, kind):
    if kind == "yaml":
        output = io.StringIO()
        yaml_parser().dump(config, output)
        return output.getvalue()
    if kind == "toml":
        return toml_parser().dumps(config)
    return json.dumps(config, indent=2, ensure_ascii=False) + "\n"


def upsert(entries, identity, values):
    for current in entries:
        if all(current.get(key) == value for key, value in identity.items()):
            current.update(values)
            return
    entries.append(values)


def one_file(agent, routes):
    if agent == "opencode":
        directory_path = directory("OPENCODE_CONFIG_DIR", directory("XDG_CONFIG_HOME", HOME / ".config") / "opencode")
        default = directory_path / "opencode.json"
        if (directory_path / "opencode.jsonc").exists():
            default = directory_path / "opencode.jsonc"
        path = directory("OPENCODE_CONFIG", default)
        kind = "jsonc" if path.suffix == ".jsonc" else "json"
    elif agent == "copilot":
        path = directory("COPILOT_PROVIDERS_CONFIG", directory("COPILOT_HOME", HOME / ".copilot") / "providers.json")
        kind = "json"
    elif agent == "hermes":
        path = directory("HERMES_HOME", HOME / ".hermes") / "config.yaml"
        kind = "yaml"
    elif agent == "pi":
        path = directory("PI_CODING_AGENT_DIR", HOME / ".pi/agent") / "models.json"
        kind = "json"
    else:
        folder = directory("PI_CODING_AGENT_DIR", HOME / ".omp/agent")
        path = folder / ("models.yaml" if (folder / "models.yaml").exists() and not (folder / "models.yml").exists() else "models.yml")
        kind = "yaml"
    path = path.resolve()
    old, config = read_config(path, kind)
    before = render(config, kind)
    for key, (base, wire, context, secret) in routes.items():
        provider = "orin-" + key
        output = min(4096, context // 4)
        if agent == "opencode":
            entry = config.setdefault("provider", {}).setdefault(provider, {})
            entry.update(npm="@ai-sdk/openai-compatible", name=provider)
            entry.setdefault("options", {}).update(baseURL=base, apiKey=secret or "local")
            if key == "qwen4-35b-a3b":
                # NVMe prefill can take several minutes before the first token.
                for option in ("timeout", "headerTimeout", "chunkTimeout"):
                    entry["options"].setdefault(option, 30 * 60 * 1000)
            entry.setdefault("models", {}).setdefault(wire, {}).update(
                name=key, limit={"context": context, "output": output})
        elif agent == "copilot":
            values = dict(name=provider, type="openai", baseUrl=base)
            if secret:
                values["apiKey"] = secret
            upsert(config.setdefault("providers", []), {"name": provider}, values)
            upsert(config.setdefault("models", []), {"id": provider},
                   dict(id=provider, provider=provider, wireModel=wire,
                        maxPromptTokens=context-output, maxOutputTokens=output))
        elif agent == "hermes":
            entry = config.setdefault("providers", {}).setdefault(provider, {})
            entry.update(api=base, transport="openai_chat", api_key=secret or "local", discover_models=False)
            entry.setdefault("models", {}).setdefault(wire, {}).update(context_length=context)
        else:
            entry = config.setdefault("providers", {}).setdefault(provider, {})
            entry.update(baseUrl=base, api="openai-completions")
            if agent == "pi" or secret:
                entry.update(apiKey=secret or "local")
                if agent == "ohmypi":
                    entry.pop("auth", None)
            else:
                entry.update(auth="none")
                entry.pop("apiKey", None)
            upsert(entry.setdefault("models", []), {"id": wire},
                   dict(id=wire, name=key, contextWindow=context, maxTokens=output))
    return path, old, render(config, kind), before


def profile(agent, key, route):
    base, wire, context, secret = route
    name = "orin-" + key
    if agent == "codex":
        folder = directory("CODEX_HOME", HOME / ".codex")
        path = (folder / (name + ".config.toml")).resolve()
        kind = "toml"
        command = ["codex", "--profile", name]
    else:
        folder = directory("CLAUDE_CONFIG_DIR", HOME / ".claude")
        path = (folder / "connection-doctor" / (name + ".json")).resolve()
        kind = "json"
        command = ["claude", "--settings", str(path), "--model", wire]
    old, config = read_config(path, kind)
    before = render(config, kind)
    if agent == "codex":
        config.update(model=wire, model_provider=name, model_context_window=context)
        provider = config.setdefault("model_providers", {}).setdefault(name, {})
        provider.update(name=name, base_url=base, wire_api="responses")
        if secret:
            env_key = {"strata": "STRATA_API_KEY", "vllm": "VLLM_API_KEY"}.get(key, "LITELLM_API_KEY")
            provider["env_key"] = env_key
            if key in ("strata", "vllm"):
                print(f"Export {env_key} before launching Codex.")
    else:
        anthropic_base = base.removesuffix("/v1")
        if key == "magnitude-qwen4-35b-a3b" and anthropic_base.endswith("/inference"):
            anthropic_base += "/anthropic"
        config.setdefault("env", {}).update(ANTHROPIC_BASE_URL=anthropic_base,
                                            ANTHROPIC_AUTH_TOKEN=secret or "local")
    return (path, old, render(config, kind), before), shlex.join(command)


def private_write(path, contents):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as handle:
        temp = Path(handle.name)
        try:
            handle.write(contents)
            handle.flush()
            os.fsync(handle.fileno())
            temp.replace(path)
        finally:
            temp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(prog=Path(sys.argv[1]).name, description="Register local chat models in agent config files.")
    parser.add_argument("--agent", action="append", help="Agent IDs, comma-separated or repeated, or all (opencode2 selects opencode)")
    parser.add_argument("--model", action="append", help="Model IDs, comma-separated or repeated, or all (llama-server-qwen4 selects qwen4-35b-a3b, ninfer-qwen38 selects ninfer-qwen38-27b, ninfer-qwen4 or qwen4-moe selects ninfer-qwen4-moe, glimmer also accepts muse-inference and glimmer_1_5)")
    parser.add_argument("--list", action="store_true", help="List agents and model routes")
    parser.add_argument("--apply", action="store_true", help="Write config files with backups; default is a preview")
    parser.add_argument("--via-litellm", action="store_true", help="Also offer matching LiteLLM aliases; uses LITELLM_API_KEY if exported")
    parser.add_argument("--base-url", action="append", default=[], metavar="MODEL=URL", help="Override a model's /v1 endpoint")
    parser.add_argument("--model-id", action="append", default=[], metavar="MODEL=ID", help="Override the wire ID for a selected endpoint")
    args = parser.parse_args(sys.argv[2:])
    models = catalog(args.via_litellm)
    if args.list:
        print("Agents:", ", ".join(AGENTS))
        print("opencode2 uses the OpenCode config. On orin1, llama-server-qwen4 connects to orin2.")
        for key, (url, wire, _, _) in models.items():
            print(f"  {key}: {url} ({wire})")
        print("llama-server-qwen4 selects qwen4-35b-a3b for all llama-server-qwen4-start.sh variants.")
        print("llm.asm (also llm-asm) targets llm.asm-svc Qwen4 MoE. Run llm.asm-svc check before serving.")
        print("ninfer-qwen38-svc starts ninfer-qwen38-27b (Qwen3.8-27B).")
        print("ninfer-qwen4-svc targets ninfer-qwen4-moe (Qwen4-35B-A3B, requires a Qwen4Moe-capable build).")
        print(f"Glimmer (muse-inference) uses {GLIMMER_RESPONSES_URL} for Codex. Claude Code requires a Messages API proxy.")
        print("Qwen3 embedding and reranker launchers are task-specific and have no chat route.")
        return
    agents = selection(args.agent, AGENTS, "agent")
    routes = {key: models[key] for key in selection(args.model, tuple(models), "model")}
    if "vllm" in routes:
        token = os.getenv("VLLM_API_KEY", "").strip()
        if not token:
            if any(item.startswith("vllm=") for item in args.base_url):
                raise ValueError("Set VLLM_API_KEY explicitly for a vllm URL override")
            token = (HOME / ".config/vllm/api-key").read_text().strip()
        if not token:
            raise ValueError("Set VLLM_API_KEY or run vllm-svc service install")
        routes["vllm"] = (*routes["vllm"][:3], token)
    if "strata" in routes:
        secret = os.getenv("STRATA_API_KEY", "").strip()
        if not secret:
            key_file = HOME / ".config/strata/api-key"
            key_file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            try:
                key_file.touch(mode=0o600, exist_ok=False)
            except FileExistsError:
                pass
            secret = key_file.read_text().strip()
            if not secret:
                raise ValueError(f"{key_file} is empty. Add the Strata API key from orin2 or set STRATA_API_KEY, then rerun.")
        routes["strata"] = (*routes["strata"][:3], secret)
    for override in args.base_url:
        key, sep, url = override.partition("=")
        key = MODEL_ALIASES.get(key, key)
        parsed = urlsplit(url)
        if (not sep or key not in routes or parsed.scheme not in ("http", "https")
                or not parsed.hostname or parsed.username or parsed.query or parsed.fragment
                or not parsed.path.rstrip("/").endswith("/v1")):
            raise ValueError("--base-url requires a selected MODEL=http(s)://host/.../v1 without credentials")
        routes[key] = (url.rstrip("/"), *routes[key][1:])
    for override in args.model_id:
        key, sep, wire = override.partition("=")
        key = MODEL_ALIASES.get(key, key)
        if not sep or key not in routes or not wire.strip():
            raise ValueError("--model-id requires a selected MODEL and a nonempty wire ID")
        base, _, context, secret = routes[key]
        routes[key] = (base, wire, context, secret)
    if sum(route[0] == LOCAL + ":8080/v1" for route in routes.values()) > 1:
        print("The standalone launchers share port 8080. Run one at a time or map separately configured endpoints using --base-url.")
    changes, commands = [], []
    for agent in agents:
        if agent in ("codex", "claude-code"):
            for key, route in routes.items():
                if key == "llm.asm" and route[0] == LOCAL + ":8083/v1":
                    print(f"Skipping {agent} for llm.asm. Use --base-url llm.asm=URL with a compatible API proxy.", file=sys.stderr)
                    continue
                if key == "glimmer" and route[0] == GLIMMER_URL:
                    if agent == "claude-code":
                        print("Skipping claude-code for glimmer: use --base-url glimmer=URL with a Messages API proxy.", file=sys.stderr)
                        continue
                    route = (GLIMMER_RESPONSES_URL, *route[1:])
                    print(f"Codex uses the local Glimmer Responses adapter at {route[0]}")
                change, command = profile(agent, key, route)
                changes.append(change)
                commands.append(command)
        else:
            changes.append(one_file(agent, routes))
    if not changes:
        raise ValueError("No compatible agent/model pairs selected")
    if len({change[0] for change in changes}) != len(changes):
        raise ValueError("Selected configs resolve to the same file")
    for path, old, new, before in changes:
        changed = old is None or new != before
        verb = ("Update" if old is not None else "Create") if changed else "Unchanged"
        print(f"{verb}: {path}")
        if changed and path.suffix == ".jsonc" and old is not None:
            print("  JSONC will be normalized to JSON; the backup preserves comments.")
        if args.apply and changed:
            current = path.read_text() if path.exists() else None
            if current != old:
                raise ValueError(f"Config changed while preparing the update: {path}")
            if old is not None:
                backup = path.with_name(path.name + ".connection-doctor-" + STAMP + ".bak")
                private_write(backup, old)
                print(f"  Backup: {backup}")
            private_write(path, new)
    for command in commands:
        print(f"Select model: {command}")
    if not args.apply:
        print("Preview only. Add --apply to write the selected configurations.")


try:
    main()
except (OSError, ValueError, TypeError, AttributeError, ImportError, configparser.Error) as exc:
    print(f"connection-doctor: {exc}", file=sys.stderr)
    sys.exit(1)
PY
