[English](README.md) | **Português**

# PragueAfterDark

Projeto de fã para jogar **Vampire: The Masquerade - Bloodhunt** offline, com progressão de verdade: começar do zero, ganhar XP, subir de nível e completar as conquistas jogando.

Os servidores oficiais fecharam em 28/04/2026. A ideia é um servidor local que assuma o papel deles.

> **Em desenvolvimento.** O servidor local passa nos próprios testes, mas ainda não foi testado com o jogo. Ainda não dá para jogar com este projeto.

## Situação

| Parte | Situação |
|---|---|
| Conta nova, XP, nível e gravação | Pronto, sem teste no jogo |
| Curva de XP | Aproximação baseada em relatos de jogadores |
| Respostas ao jogo (login, configurações, personagens) | Pronto, sem teste no jogo |
| Mod que leva ao hub e à arena com bots | Pronto, testado só em simulação |
| Instalador (UE4SS e configuração do jogo) | A fazer |
| Aviso de fim de partida (mod) | A fazer |
| Itens, personagens e temporada | A fazer |
| Conquistas da Steam | Em investigação |
| Praga e battle royale com bots | Em investigação |

O plano e as descobertas estão em [docs/PLAN.md](docs/PLAN.md) (em inglês).

## Requisitos

- Windows 10 ou 11
- Python 3.9 ou mais novo, sem pacotes extras
- Bloodhunt instalado pela Steam (só será necessário quando houver integração com o jogo)

## Como usar

Por enquanto, dá para rodar e testar o servidor sozinho.

1. Baixe este repositório:

   ```powershell
   git clone https://github.com/nobackslash/PragueAfterDark
   ```

2. Na pasta do projeto, inicie o servidor. Ele só aceita conexões deste computador:

   ```powershell
   python server/server.py
   ```

3. Em outro terminal, simule uma partida e veja o perfil:

   ```powershell
   Invoke-RestMethod http://127.0.0.1:8080/local/match -Method Post -ContentType application/json -Body '{"id":"teste-1","seconds":600,"kills":3}'
   ```
   ```powershell
   Invoke-RestMethod http://127.0.0.1:8080/local/profile
   ```

O progresso fica em `server/data/progress.db`. Para recomeçar do zero, pare o servidor e apague esse arquivo. Apague também depois de simular partidas: não use nível simulado com o jogo e a Steam abertos, porque isso pode liberar conquistas de verdade.

Para levar o progresso a outro computador, pare o servidor e copie esse mesmo arquivo.

`server/data/requests.log` registra os pedidos do jogo e pode conter dados da conta. Revise antes de compartilhar.

### Testes

```powershell
python -m unittest discover -s server
```

O teste do mod simula o jogo e precisa do Lua instalado:

```powershell
lua mod/test.lua
```

## Pastas

| Caminho | O que é |
|---|---|
| `server/` | Servidor local e testes. As regras de XP ficam em `progression.json` |
| `mod/` | Mod em Lua, para o [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) |
| `tools/` | Leitores dos arquivos `.pak` e do esquema de conquistas da Steam (só leitura) |
| `docs/` | Plano e descobertas |

## Créditos

Agradecemos ao **[Bloodhunt Arena Revival](https://github.com/dimaxp4/bloodhunt-arena-revival)**, de [dimaxp4](https://github.com/dimaxp4). Estudar esse projeto nos mostrou que dava para abrir o jogo offline e ajudou a entender o que ele espera de um servidor. O código deste repositório é próprio.

## Licença e direitos

O código deste repositório usa a [licença MIT](LICENSE).

A licença não cobre o jogo. Bloodhunt pertence aos seus donos, e este repositório não inclui arquivos dele. Projeto não oficial, sem vínculo com a Sharkmob, a Paradox Interactive ou o autor do Arena Revival.
