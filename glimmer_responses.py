"""Loopback Responses API for Codex, backed only by the local Glimmer server."""
import litellm
from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
MODEL = "glimmer_1_5"
litellm.drop_params = True
litellm.turn_off_message_logging = True


@app.get("/v1/models")
async def models():
    return {"object": "list", "data": [{"id": MODEL, "object": "model"}]}


async def events(stream):
    async for event in stream:
        yield f"data: {event.model_dump_json()}\n\n"
    yield "data: [DONE]\n\n"


@app.post("/v1/responses")
async def responses(body: dict):
    if body.get("model") != MODEL or "input" not in body:
        raise HTTPException(400, "Expected glimmer_1_5 and input")
    # Codex sends client metadata that Chat Completions doesn't accept.
    # Keep the destination and credentials fixed regardless of request fields.
    params = {k: body[k] for k in ("input", "instructions", "stream", "temperature",
              "max_output_tokens", "top_p", "tool_choice") if k in body}
    tools = [t for t in body.get("tools", []) if t.get("type") == "function"]
    if tools:
        params["tools"] = tools
    try:
        result = await litellm.aresponses(
            model="custom_openai/" + MODEL, api_base="http://127.0.0.1:8000/v1",
            api_key="local", num_retries=0, **params)
    except litellm.APIError as exc:
        raise HTTPException(exc.status_code or 502, str(exc)) from exc
    if params.get("stream"):
        return StreamingResponse(events(result), media_type="text/event-stream")
    return result
