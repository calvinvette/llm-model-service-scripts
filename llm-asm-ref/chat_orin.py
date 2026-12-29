"""Single-request loopback Chat Completions for the streaming Qwen4 backend."""
import codecs
import ctypes as C
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
import time
import uuid

import numpy as np
from jinja2.sandbox import ImmutableSandboxedEnvironment

MODEL = 'qwen4-35b-a3b'


class Text:
    def __init__(self, lib, path, metadata):
        self.lib = lib
        lib.vocabulary.restype = lib.llama_model_get_vocab.restype = C.c_void_p
        lib.llama_vocab_is_eog.restype = C.c_bool
        self.owner = C.c_void_p(lib.vocabulary(os.fsencode(path)))
        if not self.owner:
            raise ValueError('failed to open GGUF vocabulary')
        self.vocab = C.c_void_p(lib.llama_model_get_vocab(self.owner))
        env = ImmutableSandboxedEnvironment(trim_blocks=True, lstrip_blocks=True)
        def fail(message):
            raise ValueError(message)
        env.globals['raise_exception'] = fail
        # HF generation markers only annotate the assistant mask for training.
        import re
        source = re.sub(r'{%(-?)\s*(?:end)?generation\s*(-?)%}', r'{#\1 mask \2#}', metadata['tokenizer.chat_template'])
        self.template = env.from_string(source)

    def encode(self, prompt):
        data = prompt.encode()
        buf = (C.c_int32 * (len(data)+8))()
        n = self.lib.llama_tokenize(self.vocab, data, len(data), buf, len(buf), False, True)
        if n <= 0:
            raise ValueError('empty or invalid prompt')
        return buf[:n]

    def piece(self, token):
        buf = C.create_string_buffer(1024)
        n = self.lib.llama_token_to_piece(self.vocab, token, buf, len(buf), 0, False)
        if n < 0:
            raise ValueError('oversized token')
        return buf.raw[:n]

    def chat(self, messages):
        if not isinstance(messages, list) or not messages or any(
                not isinstance(m, dict) or m.get('role') not in ('user','assistant','system')
                or not isinstance(m.get('content'), str) for m in messages):
            raise ValueError('expected text messages')
        return self.template.render(messages=messages, add_generation_prompt=True, enable_thinking=False)


def generate(engine, text, ids, limit, context):
    if not 0 < limit <= context - len(ids):
        raise ValueError('request exceeds context')
    for state in ('toks', 'kv', 'conv', 'ssm', 'ple_hist', 'ikr', 'ikp', 'cache'):
        getattr(engine, state).clear()
    decoder = codecs.getincrementaldecoder('utf8')('replace')
    for token in ids:
        logits = engine.step(token)
    reason = 'length'
    for i in range(limit):
        if i:
            logits = engine.step(token)
        if not np.isfinite(logits).all():
            raise RuntimeError('non-finite logits')
        token = int(np.argmax(logits))
        if text.lib.llama_vocab_is_eog(text.vocab, token):
            reason = 'stop'
            break
        yield decoder.decode(text.piece(token)), None
    yield decoder.decode(b'', final=True), reason


def handler_for(engine, text, context):
    class Handler(BaseHTTPRequestHandler):
        def reply(self, obj, status=200):
            data = json.dumps(obj).encode()
            self.send_response(status)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if self.path == '/health':
                self.reply({'status':'ok', 'context':context})
            elif self.path == '/v1/models':
                self.reply({'object':'list','data':[{'id':MODEL,'object':'model'}]})
            else:
                self.send_error(404)

        def do_POST(self):
            if self.path != '/v1/chat/completions':
                return self.send_error(404)
            started = False
            try:
                size = int(self.headers.get('Content-Length', 0))
                if not 0 < size <= 1 << 20:
                    raise ValueError('invalid body length')
                req = json.loads(self.rfile.read(size))
                if not isinstance(req, dict) or req.get('model', MODEL) != MODEL or req.get('tools'):
                    raise ValueError('expected Qwen4 text chat without tools')
                ids = text.encode(text.chat(req['messages']))
                limit = int(req.get('max_completion_tokens', req.get('max_tokens', min(128,context-len(ids)))))
                stream = bool(req.get('stream'))
                base = dict(id='chatcmpl-'+uuid.uuid4().hex, created=int(time.time()), model=MODEL,
                            object='chat.completion.chunk' if stream else 'chat.completion')
                parts = []
                for content, reason in generate(engine, text, ids, limit, context):
                    if not stream:
                        parts.append(content)
                        continue
                    delta = {'content':content}
                    if not started:
                        self.send_response(200)
                        self.send_header('Content-Type', 'text/event-stream')
                        self.end_headers()
                        started = True
                        delta['role'] = 'assistant'
                    event = dict(base, choices=[dict(index=0, delta=delta, finish_reason=reason)])
                    self.wfile.write(b'data: '+json.dumps(event).encode()+b'\n\n')
                if stream:
                    self.wfile.write(b'data: [DONE]\n\n')
                else:
                    msg = dict(role='assistant', content=''.join(parts))
                    self.reply(dict(base, choices=[dict(index=0, message=msg, finish_reason=reason)]))
            except (KeyError, TypeError, ValueError) as exc:
                if not started:
                    self.reply({'error':{'message':str(exc)}},400)
            except (BrokenPipeError, ConnectionResetError):
                pass

    return Handler


def serve(engine, text, port, context):
    with HTTPServer(('127.0.0.1', port), handler_for(engine, text, context)) as server:
        server.serve_forever()
