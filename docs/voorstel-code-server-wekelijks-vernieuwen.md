# Voorstel: code-server elke maandag automatisch op het nieuwste image

## Doel
De container `Code-Server` (stack `code-server`, id 9) krijgt elke week vanzelf het nieuwste
image: nieuwe versies van Codex, agy en code-server. Lopende Claude-sessies mogen daarbij
niet zomaar worden afgebroken.

## Nu
- Het image `ghcr.io/rakeshchotkan/code-server-custom` wordt elke maandag om 05:00 UTC
  gebouwd (dat is 06:00 of 07:00 Nederlandse tijd), zonder cache. Eén build duurt ~12 min.
- `onderhoud.sh` in de stack `t-tool-onderhoud` rolt elke nacht om 04:30 de stack
  `t-tool-runners` opnieuw uit via de Portainer-API. Loopt er een job, dan probeert hij het
  elke 10 minuten opnieuw, hooguit 2 uur lang.

## Aanpak
1. **De build eerder:** de cron van code-server-custom wordt `0 1 * * 1` (maandag 01:00 UTC,
   02:00 of 03:00 Nederlandse tijd), zodat het image ruim vóór het vernieuwen klaarstaat.
2. **`onderhoud.sh` algemener maken**, met nieuwe omgevingsvariabelen (de standaardwaarden
   veranderen niets aan de runners):
   - `DAGEN`: de weekdagen waarop hij draait, 1 = maandag (`date +%u`). Standaard elke dag.
   - `BEZIG`: `runner` (standaard, zoals nu) of `claude`. Bij `claude` is er iemand bezig
     als een transcript van Claude Code (`*.jsonl` onder de gekoppelde map
     `/claude-projects`, alleen lezen) in de laatste 10 minuten is gewijzigd.
   - `ALLEEN_NIEUW=1`: eerst het image binnenhalen via de Docker-API van Portainer
     (`POST /endpoints/2/docker/images/create?fromImage=…&tag=latest`) en het image-id
     vergelijken met dat van de draaiende container. Gelijk: niets doen en dat loggen.
     Zo wordt er nooit voor niets herstart, en duurt de herstart zelf korter.
   - `POGINGEN`: hoe vaak hij het om de 10 minuten opnieuw probeert. Standaard 13 (2 uur).
3. **Een tweede dienst in `onderhoud.yml`**, `onderhoud-code-server` (hetzelfde image):
   `STACK=code-server`, `TIJD=05:00`, `DAGEN=1`, `BEZIG=claude`, `ALLEEN_NIEUW=1`,
   `POGINGEN=18` (3 uur, tot 08:00). Plus de koppeling
   `/volume1/docker/code/.claude/projects:/claude-projects:ro`.
4. Is er na 3 uur nog steeds iemand bezig (bijvoorbeeld bij een lange nachtronde), dan slaat
   hij die week over en logt dat. De week erna probeert hij het weer.
5. Uitrollen: het runner-image opnieuw bouwen (push naar main) en daarna de stack
   `t-tool-onderhoud` bijwerken met de nieuwe yml via de Portainer-API. Daarbij blijft de
   env `PORTAINER_TOKEN` bewaard. De runners zelf merken er niets van.
6. De README's van t-tool-runner en code-server-custom bijwerken.

## Testen
- `NU=1` met `ALLEEN_NIEUW=1` op een moment dat er niets nieuws is: dan moet hij "geen nieuw
  image" loggen en niets herstarten.
- De bezig-controle draaien terwijl deze sessie loopt: dan moet hij "bezig" geven.
- De wachttijd en de berekening van de dag bekijken met `date`.

## Open punten / risico's
- De Claude-sessies die via remote control lopen, komen na de herstart vanzelf terug
  (svc-claude-rc), maar werk dat op dat moment midden in een stap zit, gaat verloren. Daarom
  de bezig-controle.
- Een sessie die al uren openstaat maar niets doet, telt niet als bezig: dan wordt het
  transcript niet bijgewerkt.
