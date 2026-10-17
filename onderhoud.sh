#!/bin/bash
# Elke nacht een schone runner: rolt de stack t-tool-runners opnieuw uit via de
# Portainer-API, met het nieuwste image (nieuwe containers, niets van gisteren).
# Draait als eigen stack "t-tool-onderhoud" (onderhoud.yml), zodat het zichzelf niet
# meeneemt. Loopt er nog een job, dan elke 10 minuten opnieuw kijken (max. 2 uur).
#
# Nodig: PORTAINER_URL, PORTAINER_TOKEN. Optioneel: STACK (t-tool-runners),
# ENDPOINT (2), TIJD (04:30, tijdzone uit TZ), NU=1 (meteen, voor een test).
set -u
STACK="${STACK:-t-tool-runners}"
ENDPOINT="${ENDPOINT:-2}"
TIJD="${TIJD:-04:30}"
API="${PORTAINER_URL%/}/api"

log() { echo "$(date '+%F %T') onderhoud: $*"; }
pa() { curl -sf -m 300 -H "X-API-Key: $PORTAINER_TOKEN" "$@"; }

# Bezig = in het logboek van een runner staat "Running job" na de laatste
# "Listening for Jobs" / "completed with result".
bezig() {
    local c laatste
    for c in $(pa "$API/endpoints/$ENDPOINT/docker/containers/json?filters=$(jq -rn --arg s "$STACK" \
            '{label: ["com.docker.compose.project=\($s)"]} | @uri')" | jq -r '.[].Id'); do
        laatste=$(pa "$API/endpoints/$ENDPOINT/docker/containers/$c/logs?stdout=1&stderr=1&tail=200" \
            | tr -d '\000-\010' | grep -aE 'Running job|completed with result|Listening for Jobs' | tail -1)
        case "$laatste" in *"Running job"*) return 0 ;; esac
    done
    return 1
}

vernieuw() {
    local stack id env bestand
    stack=$(pa "$API/stacks" | jq -c --arg s "$STACK" '.[] | select(.Name == $s)')
    [ -z "$stack" ] && { log "stack $STACK niet gevonden"; return 1; }
    id=$(jq -r .Id <<< "$stack")
    env=$(jq -c '.Env // []' <<< "$stack")
    bestand=$(pa "$API/stacks/$id/file" | jq -r .StackFileContent) || { log "stackbestand niet op te halen"; return 1; }
    jq -n --arg f "$bestand" --argjson e "$env" \
        '{stackFileContent: $f, env: $e, prune: true, pullImage: true}' \
        | pa -X PUT -H "Content-Type: application/json" -d @- \
            "$API/stacks/$id?endpointId=$ENDPOINT" > /dev/null \
        && log "stack $STACK opnieuw uitgerold (nieuwste image)" \
        || { log "opnieuw uitrollen mislukt"; return 1; }
}

ronde() {
    local poging
    for poging in $(seq 13); do
        if ! bezig; then vernieuw; return; fi
        log "er loopt een job, over 10 minuten opnieuw ($poging/13)"
        sleep 600
    done
    log "na 2 uur nog steeds bezig, vandaag overgeslagen"
}

[ "${NU:-0}" = 1 ] && { ronde; exit; }
log "gestart, elke dag om $TIJD ($(date +%Z))"
while true; do
    nu=$(date +%s)
    doel=$(date -d "today $TIJD" +%s)
    [ "$doel" -le "$nu" ] && doel=$(date -d "tomorrow $TIJD" +%s)
    sleep $((doel - nu))
    ronde
done
