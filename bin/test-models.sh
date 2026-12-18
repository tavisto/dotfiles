#!/usr/bin/env bash
# Test all local Ollama models for autocomplete performance.
# Simulates the chat-completion request minuet-ai sends when completing code.
set -uo pipefail

OLLAMA_URL="${OLLAMA_URL:-http://localhost:11434}"
MAX_TOKENS="${MAX_TOKENS:-80}"

# Short code snippet with a clear completion point — close to real autocomplete usage
SYSTEM='You are an AI code completion engine. Complete the code at <cursorPosition>. Return only the completion text, no explanation, no markdown fences.'
USER='# language: python
def fibonacci(n):
    if n <= 1:
        return n
    <cursorPosition>'

# ── helpers ──────────────────────────────────────────────────────────────────

require_cmd() { command -v "$1" &>/dev/null || { echo "Error: '$1' not found"; exit 1; }; }
require_cmd curl
require_cmd jq
require_cmd awk

# ── model list ────────────────────────────────────────────────────────────────

# Skip the header line and any cloud/missing models (size == "-")
MODELS=$(ollama list 2>/dev/null | awk 'NR>1 && $3 != "-" {print $1}')

if [[ -z "$MODELS" ]]; then
    echo "No local models found. Run 'ollama pull <model>' first."
    exit 1
fi

# ── run tests ────────────────────────────────────────────────────────────────

echo ""
echo "  Ollama autocomplete speed test  •  $(date '+%Y-%m-%d %H:%M')"
echo "  Prompt : fibonacci python completion"
echo "  Limit  : ${MAX_TOKENS} tokens"
echo ""
printf "  %-42s  %9s  %9s  %s\n" "MODEL" "TIME(ms)" "TOKENS/S" "COMPLETION PREVIEW"
printf "  %-42s  %9s  %9s  %s\n" "$(printf '%0.s-' {1..42})" "---------" "---------" "-------------------"

for model in $MODELS; do
    # Unload all models first so each test starts from a clean slate
    curl -s -X POST "${OLLAMA_URL}/api/generate" \
        -d "{\"model\":\"$model\",\"keep_alive\":0}" &>/dev/null || true

    # Warmup request — loads the model into memory before timing
    printf "  %-42s  %9s\r" "$model" "(warming…)"
    curl -s -X POST "${OLLAMA_URL}/v1/chat/completions" \
        -H "Content-Type: application/json" \
        -d "$(jq -n --arg m "$model" --arg u "$USER" \
            '{model:$m,messages:[{role:"user",content:$u}],max_tokens:5,stream:false}')" \
        -o /dev/null 2>/dev/null || true

    TMPFILE=$(mktemp)

    PAYLOAD=$(jq -n \
        --arg model  "$model" \
        --argjson max "$MAX_TOKENS" \
        --arg sys    "$SYSTEM" \
        --arg usr    "$USER" \
        '{
            model: $model,
            messages: [
                {role: "system", content: $sys},
                {role: "user",   content: $usr}
            ],
            max_tokens:  $max,
            temperature: 0.1,
            stream:      false
        }')

    # curl writes body to $TMPFILE; -w captures time_total in seconds
    TIME_S=$(curl -s \
        -X POST "${OLLAMA_URL}/v1/chat/completions" \
        -H "Content-Type: application/json" \
        -d "$PAYLOAD" \
        -o "$TMPFILE" \
        -w "%{time_total}" 2>/dev/null)

    TIME_MS=$(awk "BEGIN {printf \"%.0f\", $TIME_S * 1000}")

    CONTENT=$(jq -r '.choices[0].message.content // empty' "$TMPFILE" 2>/dev/null)
    ERR=$(jq -r '.error.message // empty' "$TMPFILE" 2>/dev/null)
    COMPLETION_TOKENS=$(jq -r '.usage.completion_tokens // 0' "$TMPFILE" 2>/dev/null)

    rm -f "$TMPFILE"

    if [[ -n "$ERR" ]]; then
        printf "  %-42s  %9s  %9s  \033[31m%s\033[0m\n" "$model" "${TIME_MS}ms" "—" "ERROR: ${ERR:0:50}"
        continue
    fi

    if [[ "$COMPLETION_TOKENS" -gt 0 && "$TIME_MS" -gt 0 ]]; then
        TOKENS_PER_SEC=$(awk "BEGIN {printf \"%.1f\", $COMPLETION_TOKENS * 1000 / $TIME_MS}")
    else
        TOKENS_PER_SEC="N/A"
    fi

    # First non-empty line of completion, truncated to 50 chars
    PREVIEW=$(echo "$CONTENT" | grep -m1 . | cut -c1-50)

    printf "  %-42s  %9s  %9s  %s\n" \
        "$model" "${TIME_MS}ms" "${TOKENS_PER_SEC} t/s" "$PREVIEW"
done

echo ""
