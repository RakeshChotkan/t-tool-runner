#!/bin/bash
# Rolt een Portainer-stack opnieuw uit met het nieuwste image (nieuwe containers), op een
# vaste tijd, maar niet zolang er iets bezig is. Draait als eigen stack "t-tool-onderhoud"
# (onderhoud.yml), zodat het zichzelf niet meeneemt; één dienst per stack die vernieuwd wordt.
#
# Nodig: PORTAINER_URL, PORTAINER_TOKEN. Optioneel:
#   STACK         de stack die vernieuwd wordt (t-tool-runners)
#   ENDPOINT      Portainer-endpoint (2)
#   TIJD          tijdstip, tijdzone uit TZ (04:30)
#   DAGEN         weekdagen, 1 = maandag … 7 = zondag, bv. "1" of "1,4" (leeg: elke dag)
#   BEZIG         hoe "bezig" bepaald wordt:
#                   runner  er loopt een GitHub Actions-job (logboek van de containers)
#                   claude  een transcript van Claude Code of Codex (*.jsonl in ACTIEF_MAPPEN)
#                           is in de laatste ACTIEF_MIN minuten gewijzigd
#   ACTIEF_MAPPEN mappen voor BEZIG=claude, gescheiden door spaties
#                 (/claude-projects /codex-sessions);
#                 bestaat geen enkele of geeft zoeken een fout: dan telt het als bezig
#   ACTIEF_MIN    minuten (10)
#   ALLEEN_NIEUW  1 = eerst het image binnenhalen en alleen vernieuwen als het nieuwer is dan
#                 dat van de draaiende container (0)
#   POGINGEN      zo vaak kijken, om de 10 minuten, als het bezig is (13 = 2 uur)
#   NU=1          meteen één ronde (voor een test; DAGEN telt dan niet); exit 1 als die
#                 mislukte of oversloeg
#   DROOG=1       niets uitrollen of opruimen, alleen loggen wat er zou gebeuren (het image
#                 wordt bij ALLEEN_NIEUW=1 wel binnengehaald; de draaiende container blijft)
#
# Bij elke twijfel (een API-aanroep die mislukt, een map die niet te lezen is) telt de stack
# als bezig: liever een keer overslaan dan iets afbreken.
set -u -o pipefail
STACK="${STACK:-t-tool-runners}"
ENDPOINT="${ENDPOINT:-2}"
TIJD="${TIJD:-04:30}"
DAGEN="${DAGEN:-}"
BEZIG="${BEZIG:-runner}"
ACTIEF_MAPPEN="${ACTIEF_MAPPEN:-/claude-projects /codex-sessions}"
ACTIEF_MIN="${ACTIEF_MIN:-10}"
ALLEEN_NIEUW="${ALLEEN_NIEUW:-0}"
POGINGEN="${POGINGEN:-13}"
DROOG="${DROOG:-0}"
WACHT=600
API="${PORTAINER_URL%/}/api"
DOCKER="$API/endpoints/$ENDPOINT/docker"

log() { echo "$(date '+%F %T') onderhoud[$STACK]: $*"; }
pa() { curl -sf -m 300 -H "X-API-Key: $PORTAINER_TOKEN" "$@"; }
uri() { jq -rn --arg s "$1" '$s | @uri'; }

# De draaiende containers van de stack; exit ≠ 0 als de lijst niet op te vragen is.
containers() {
    pa "$DOCKER/containers/json?filters=$(jq -rn --arg s "$STACK" \
        '{label: ["com.docker.compose.project=\($s)"], status: ["running"]} | @uri')" \
        | jq -er 'if type == "array" then .[].Id else error("geen lijst") end'
}

# Bezig = in het logboek van een runner staat "Running job" na de laatste
# "Listening for Jobs" / "completed with result".
runner_bezig() {
    local c ids logboek laatste
    ids=$(containers) || { log "containers niet op te vragen: voor de zekerheid bezig"; return 0; }
    for c in $ids; do
        logboek=$(pa "$DOCKER/containers/$c/logs?stdout=1&stderr=1&tail=200" | tr -d '\000-\010') \
            || { log "logboek van $c niet op te vragen: voor de zekerheid bezig"; return 0; }
        laatste=$(grep -aE 'Running job|completed with result|Listening for Jobs' <<< "$logboek" | tail -1)
        case "$laatste" in *"Running job"*) return 0 ;; esac
    done
    return 1
}

# Bezig = een recent gewijzigd transcript. Bij twijfel (geen map te vinden, een leesfout)
# telt het als bezig: liever een week overslaan dan een sessie afbreken.
claude_bezig() {
    local map mappen=() uit
    for map in $ACTIEF_MAPPEN; do
        [ -d "$map" ] && mappen+=("$map")
    done
    [ ${#mappen[@]} -eq 0 ] && { log "geen van de mappen ($ACTIEF_MAPPEN) gevonden: voor de zekerheid bezig"; return 0; }
    if ! uit=$(find "${mappen[@]}" -type f -name '*.jsonl' -mmin "-$ACTIEF_MIN" -print -quit 2>&1); then
        log "zoeken mislukt (${uit:0:200}): voor de zekerheid bezig"
        return 0
    fi
    case "$uit" in
        "") return 1 ;;
        *"find:"*) log "zoeken gaf een fout (${uit:0:200}): voor de zekerheid bezig" ;;
    esac
    return 0
}

bezig() {
    case "$BEZIG" in
        runner) runner_bezig ;;
        claude) claude_bezig ;;
        *) log "onbekende BEZIG=$BEZIG: voor de zekerheid bezig"; return 0 ;;
    esac
}

# 0 = een nieuwer image (of geen containers: dan maakt uitrollen ze aan), 1 = alles al het
# nieuwste, 2 = binnenhalen mislukt. Docker meldt een fout tijdens het binnenhalen in de
# gestreamde JSON (de HTTP-status is dan toch 200), dus die wordt doorzocht.
nieuw_image() {
    local c ids img draait nieuw uit nieuwer=1
    ids=$(containers) || { log "containers niet op te vragen"; return 2; }
    [ -z "$ids" ] && { log "geen containers gevonden"; return 0; }
    for c in $ids; do
        read -r img draait < <(pa "$DOCKER/containers/$c/json" | jq -r '"\(.Config.Image) \(.Image)"')
        [ -z "${img:-}" ] && { log "container $c niet op te vragen"; return 2; }
        uit=$(curl -sf -m 1800 -X POST -H "X-API-Key: $PORTAINER_TOKEN" \
            "$DOCKER/images/create?fromImage=$(uri "$img")") \
            || { log "image $img binnenhalen mislukt"; return 2; }
        if grep -q '"error"' <<< "$uit"; then
            log "image $img binnenhalen mislukt: $(grep -m1 '"error"' <<< "$uit" | cut -c1-200)"
            return 2
        fi
        # De naam niet coderen: Portainer weigert %2F in het pad (403)
        nieuw=$(pa "$DOCKER/images/$img/json" | jq -er '.Id | strings') \
            || { log "image $img niet te controleren"; return 2; }
        if [ "$nieuw" != "$draait" ]; then
            log "nieuw image voor $img"
            nieuwer=0
        fi
    done
    return $nieuwer
}

vernieuw() {
    local stack id env bestand
    if [ "$DROOG" = 1 ]; then log "DROOG: zou nu de stack opnieuw uitrollen"; return 0; fi
    stack=$(pa "$API/stacks" | jq -ec --arg s "$STACK" --argjson e "$ENDPOINT" \
        '[.[] | select(.Name == $s and .EndpointId == $e)] | if length == 1 then .[0] else error end') \
        || { log "stack niet (of meer dan één keer) gevonden op endpoint $ENDPOINT"; return 1; }
    id=$(jq -r .Id <<< "$stack")
    env=$(jq -c '.Env // []' <<< "$stack")
    bestand=$(pa "$API/stacks/$id/file" | jq -er '.StackFileContent | strings | select(length > 0)') \
        || { log "stackbestand niet op te halen of leeg: niet uitgerold"; return 1; }
    jq -n --arg f "$bestand" --argjson e "$env" \
        '{stackFileContent: $f, env: $e, prune: true, pullImage: true}' \
        | curl -sf -m 1800 -H "X-API-Key: $PORTAINER_TOKEN" -X PUT \
            -H "Content-Type: application/json" -d @- \
            "$API/stacks/$id?endpointId=$ENDPOINT" > /dev/null \
        && log "opnieuw uitgerold (nieuwste image)" \
        || { log "opnieuw uitrollen mislukt"; return 1; }
}

# Oude images zonder naam ("dangling", bv. het vorige image na het uitrollen) opruimen.
opruimen() {
    [ "$DROOG" = 1 ] && return 0
    local uit
    uit=$(pa -X POST "$DOCKER/images/prune?filters=$(uri '{"dangling":["true"]}')") \
        && log "oude images opgeruimd: $(jq -r '((.SpaceReclaimed // 0) / 1048576 | floor | tostring) + " MB"' <<< "$uit")" \
        || log "oude images opruimen mislukt"
}

# exit 0 = uitgerold of niets te doen, 1 = mislukt of overgeslagen
ronde() {
    local poging
    if [ "$ALLEEN_NIEUW" = 1 ]; then
        nieuw_image
        case $? in
            1) log "geen nieuw image, niets te doen"; return 0 ;;
            2) log "deze keer overgeslagen"; return 1 ;;
        esac
    fi
    for ((poging = 1; poging <= POGINGEN; poging++)); do
        if ! bezig; then
            vernieuw || return 1
            opruimen
            return 0
        fi
        if [ "$poging" -lt "$POGINGEN" ]; then
            log "bezig, over $((WACHT / 60)) minuten opnieuw ($poging/$POGINGEN)"
            sleep "$WACHT"
        fi
    done
    log "na $POGINGEN pogingen nog steeds bezig, deze keer overgeslagen"
    return 1
}

vandaag() {
    [ -z "$DAGEN" ] && return 0
    case ",${DAGEN// /}," in *",$(date +%u),"*) return 0 ;; esac
    return 1
}

[ "${NU:-0}" = 1 ] && { ronde; exit; }
if ! [[ "$TIJD" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || ! date -d "today $TIJD" +%s > /dev/null; then
    log "ongeldige TIJD '$TIJD' (verwacht UU:MM)"; exit 2
fi
if ! [[ "$POGINGEN" =~ ^[1-9][0-9]*$ ]]; then
    log "ongeldige POGINGEN '$POGINGEN'"; exit 2
fi
log "gestart: om $TIJD ($(date +%Z)), dagen: ${DAGEN:-elke dag}"
while true; do
    nu=$(date +%s)
    doel=$(date -d "today $TIJD" +%s)
    [ "$doel" -le "$nu" ] && doel=$(date -d "tomorrow $TIJD" +%s)
    sleep $((doel - nu)) || sleep 3600     # nooit zonder wachten opnieuw
    if vandaag; then ronde; fi
done
