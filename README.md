# t-tool-runner

Self-hosted runner-image voor de GitHub Actions van RakeshChotkan/t-tool (privé-repo).
Bevat Python 3.6 en 3.9 (conda-forge, `/opt/conda/envs/py3.6` en `py3.9`), het harnas
(`/opt/conda/envs/harnas`: 3.12 + pyte, vermin, flake8), svn en less.
Gebouwd door GitHub Actions naar `ghcr.io/rakeshchotkan/t-tool-runner:latest`;
draait op de Synology via de Portainer-stack in `stack.yml`.

Elke container blijft draaien: `lus.sh` start telkens een ephemeral runner (één job) en maakt
daarna `/_work` en `/tmp` leeg. Zo stuurt Synology Container Manager niet na elke job
"container stopped unexpectedly"; komt die melding nu, dan is er echt iets mis (de runner
stopte met een foutcode). Een schone container per dag komt van de stack `t-tool-onderhoud`
(`onderhoud.yml`, `onderhoud/onderhoud.sh`): elke nacht om 04:30 rolt die via de Portainer-API
de stack `t-tool-runners` opnieuw uit met het nieuwste image, maar niet zolang er een job loopt.

## Onderhoud (stack t-tool-onderhoud)

Eigen klein image `ghcr.io/rakeshchotkan/t-tool-onderhoud:latest` (Alpine met bash, curl en
jq; `onderhoud/`), los van het runner-image en door dezelfde workflow gebouwd. Elke dienst
in `onderhoud.yml` vernieuwt één stack; alle instellingen staan bovenaan
`onderhoud/onderhoud.sh`.

| Dienst | Stack | Wanneer | Bezig = |
| --- | --- | --- | --- |
| `t-tool-onderhoud` | `t-tool-runners` | elke dag 04:30 | er loopt een job (tot 2 uur opnieuw kijken) |
| `code-server-onderhoud` | `code-server` | maandag 05:00, alleen bij een nieuw image | transcript van Claude Code of Codex < 10 min oud (tot 3 uur opnieuw kijken) |

Na het uitrollen ruimt hij oude images zonder naam op. Bij twijfel (een API-aanroep die
mislukt, een map die niet te lezen is) telt de stack als bezig. Testen zonder iets uit te rollen
of op te ruimen: `NU=1 DROOG=1` (met `ALLEEN_NIEUW=1` wordt het image wel binnengehaald; de
draaiende container blijft ongemoeid) (met de andere instellingen van de dienst) in de container of lokaal met
`PORTAINER_URL` en `PORTAINER_TOKEN` gezet.
