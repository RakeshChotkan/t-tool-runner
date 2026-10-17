#!/bin/bash
# Houdt de container in de lucht: telkens een ephemeral runner (aanmelden, één job,
# afmelden), daarna /_work en /tmp leegmaken. Zo stopt de container niet na elke job
# (Synology Container Manager meldt dan "container stopped unexpectedly"), en begint
# toch elke job schoon. Een schone container per dag komt van de onderhoud-stack.
#
# Stopt de runner met een foutcode, dan stopt de container ook: restart: always start
# hem opnieuw en de melding van Container Manager betekent dan echt iets.
set -u
KIND=""
stop() {
    # docker stop: het signaal aan de hele procesgroep (ook Runner.Listener) doorgeven,
    # zodat de runner stopt en entrypoint.sh hem afmeldt
    trap '' TERM INT QUIT
    kill -TERM 0 2>/dev/null
    [ -n "$KIND" ] && wait "$KIND"
    exit 0
}
trap stop TERM INT QUIT

while true; do
    /entrypoint.sh "$@" &
    KIND=$!
    wait "$KIND"
    RC=$?
    KIND=""
    if [ "$RC" -ne 0 ]; then
        echo "lus: runner stopte met code $RC, container stopt"
        exit "$RC"
    fi
    echo "lus: job klaar, /_work en /tmp leegmaken"
    find /_work /tmp -mindepth 1 -delete 2>/dev/null
    mkdir -p /_work && chown runner /_work
    sleep 2
done
