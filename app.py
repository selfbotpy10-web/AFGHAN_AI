import os
from flask import Flask, request, jsonify
from flask_cors import CORS
from openai import OpenAI

app = Flask(__name__)
CORS(app)

MODEL = os.getenv("AI_MODEL", "gpt-6.2-sol")

def get_client():
    key = os.getenv("OPENAI_API_KEY")
    if not key:
        raise RuntimeError("AI API key is not configured")
    return OpenAI(api_key=key)

@app.get("/")
def home():
    return jsonify({
        "name": "AFGHAN AI",
        "status": "online",
        "version": "1.0"
    })

@app.get("/health")
def health():
    return jsonify({"status": "ok"})

@app.post("/chat")
def chat():
    data = request.get_json(silent=True) or {}
    messages = data.get("messages", [])

    if not isinstance(messages, list) or not messages:
        return jsonify({"error": "پیام خالی است"}), 400

    if len(messages) > 20:
        return jsonify({"error": "تعداد پیام‌ها بیش از حد است"}), 400

    conversation = []

    for msg in messages:
        if not isinstance(msg, dict):
            continue

        role = msg.get("role")
        content = msg.get("content")

        if role not in ("user", "assistant"):
            continue

        if not isinstance(content, str) or not content.strip():
            continue

        conversation.append({
            "role": role,
            "content": content[:12000]
        })

    if not conversation or conversation[-1]["role"] != "user":
        return jsonify({"error": "آخرین پیام باید از کاربر باشد"}), 400

    try:
        client = get_client()

        response = client.responses.create(
            model=MODEL,
            instructions=(
                "You are AFGHAN AI, a powerful and helpful AI assistant. "
                "You understand Dari, Persian, Pashto and English. "
                "Reply in the user's language. "
                "Be accurate, friendly and clear."
            ),
            input=conversation
        )

        return jsonify({
            "reply": response.output_text,
            "model": MODEL
        })

    except Exception:
        app.logger.exception("AI request failed")
        return jsonify({
            "error": "ارتباط با هوش مصنوعی ناموفق بود. دوباره تلاش کن."
        }), 502


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", 8000)))
