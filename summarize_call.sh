#!/bin/bash

# Check if call ID is provided
if [ -z "$1" ]; then
    echo "Usage: $0 <call_id>"
    echo "Example: $0 45d53d86-6f74-40d2-b9d8-99a24e436717"
    exit 1
fi

CALL_ID="$1"

# Load environment variables from .env file
if [ ! -f .env ]; then
    echo "Error: .env file not found"
    exit 1
fi

# Source the .env file
set -a
source .env
set +a

# Check required variables
if [ -z "$SIGNALWIRE_SPACE" ] || [ -z "$SIGNALWIRE_PROJECT_ID" ] || [ -z "$SIGNALWIRE_API_TOKEN" ]; then
    echo "Error: Missing required SignalWire credentials in .env"
    echo "Required: SIGNALWIRE_SPACE, SIGNALWIRE_PROJECT_ID, SIGNALWIRE_API_TOKEN"
    exit 1
fi

# Get the webhook URL from environment or use default
WEBHOOK_URL="${WEBHOOK_URL:-https://briankwest.ngrok.io/api/webhooks/summary}"

# Create the JSON payload
JSON_PAYLOAD=$(cat <<EOF
{
  "id": "${CALL_ID}",
  "command": "calling.live_transcribe",
  "params": {
    "action": {
      "summarize": {
        "webhook": "${WEBHOOK_URL}",
        "prompt": "Summarize the key points of this conversation."
      }
    }
  }
}
EOF
)

# Create Basic auth header
AUTH=$(echo -n "${SIGNALWIRE_PROJECT_ID}:${SIGNALWIRE_API_TOKEN}" | base64)

# API URL
API_URL="https://${SIGNALWIRE_SPACE}/api/calling/calls"

echo "Sending summarize command for call: ${CALL_ID}"
echo "Webhook URL: ${WEBHOOK_URL}"
echo "API URL: ${API_URL}"
echo ""
echo "JSON Payload:"
echo "${JSON_PAYLOAD}" | jq '.' 2>/dev/null || echo "${JSON_PAYLOAD}"
echo ""

# Send the request
response=$(curl -X POST "${API_URL}" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json" \
  -H "Authorization: Basic ${AUTH}" \
  -d "${JSON_PAYLOAD}" \
  -s -w "\nHTTP_STATUS:%{http_code}" 2>&1)

# Extract HTTP status code
http_status=$(echo "$response" | grep "HTTP_STATUS:" | cut -d':' -f2)
response_body=$(echo "$response" | sed '/HTTP_STATUS:/d')

echo "Response Status: ${http_status}"
echo "Response Body:"
echo "${response_body}" | jq '.' 2>/dev/null || echo "${response_body}"

# Check if request was successful
if [ "$http_status" -ge 200 ] && [ "$http_status" -lt 300 ]; then
    echo ""
    echo "✓ Successfully sent summarize command for call ${CALL_ID}"
else
    echo ""
    echo "✗ Failed to send summarize command. Status: ${http_status}"
    exit 1
fi