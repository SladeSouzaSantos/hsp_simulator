# MiniMac — HSP

A publicação é manual via Docker Compose em `/opt/projects`, com ingresso exclusivamente por `nginx-proxy`. Não usar os stacks Swarm antigos. A pipeline publica imagem linux/amd64 no GHCR por digest e SHA, sem SSH/Tailscale para o Raspberry Pi.

| Ambiente | Branch | Checkout | Domínio |
| --- | --- | --- | --- |
| DEV | dev | /opt/projects/hsp-simulator-dev | hsp-dev.greencity.net.br |
| PROD | main | /opt/projects/hsp-simulator | hsp.greencity.net.br |

- Confirmar que a rede externa `nginx_default` está ligada ao proxy (se diferente, definir NGINX_EDGE_NETWORK explicitamente) e que ele inclui `/opt/projects/*/nginx.conf`.
- Clonar a branch revisada; manter checkout limpo. Verificar que os nomes de domínio não estão duplicados.
- Não publicar portas de host; os aliases Docker de DEV/PROD são distintos.
- O HSP usa um worker Uvicorn por ambiente inicialmente, para limitar o consumo de memória no MiniMac. Streamlit mantém CORS e XSRF padrão; testar sessão e WebSocket pelo navegador. O cálculo e as bases existentes não são alterados.

- Aguardar os testes e o resumo da release da branch correspondente; executar plano sem --apply e só depois ativar.

```bash
bash deploy/minimac-deploy.sh development ghcr.io/sladesouzasantos/hsp_simulator@sha256:DIGEST GIT_SHA
```

Use digest e SHA completos. Para PROD, `production`. Com `--apply`, o script valida rede, branch, revisão, imagem, saúde dos serviços e Nginx, e testa o contrato pelo cabeçalho Host. Se falhar, tenta restaurar a imagem anterior usando o Compose atual; na primeira instalação remove apenas os containers do próprio projeto. Não remove volumes, altera DNS ou reinicia o proxy central. Configuração alterada manualmente requer revisão. Homologação pública e funcional no aplicativo são necessárias antes da produção.
