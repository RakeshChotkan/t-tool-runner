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
(`onderhoud.yml`, `onderhoud.sh`): elke nacht om 04:30 rolt die via de Portainer-API de stack
`t-tool-runners` opnieuw uit met het nieuwste image, maar niet zolang er een job loopt.
