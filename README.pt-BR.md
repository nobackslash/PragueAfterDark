![PragueAfterDark: lua vermelha sobre os telhados de Praga](assets/brand/github-banner.png)

[English](README.md) | **Português**

# PragueAfterDark

Projeto de fã para jogar **Vampire: The Masquerade - Bloodhunt** offline, com progressão de verdade: começar do zero, ganhar XP, subir de nível e completar as conquistas jogando.

Os servidores oficiais fecharam em 28/04/2026. A ideia é um servidor local que assuma o papel deles.

> **Em desenvolvimento.** O jogo abre offline, e o tutorial, o hub e a arena carregam, e a arena e Praga têm bots que lutam. O hub tem os menus originais, e o botão de jogar abre uma partida em Praga. XP e gravação ainda não funcionam no jogo.

## Situação

| Parte | Situação |
|---|---|
| Conta nova, XP, nível e gravação | Pronto, sem teste no jogo |
| Curva de XP | Aproximação baseada em relatos de jogadores |
| Respostas ao jogo (login, configurações, personagens) | Testado em parte: o jogo aceita as primeiras |
| Mod que leva ao tutorial, ao hub e à arena | Funciona no jogo |
| Bots na arena | Funcionam: andam, correm e atiram entre si e em você |
| Menus do hub | Os originais abrem; vários ainda sem conteúdo (loja, temporada, desafios) |
| Botão de matchmaking | Funciona: o Q do hub abre Praga com bots |
| Tela de modos de jogo | Dá para jogar a Caçada de Sangue (solo, com um ressurgimento) e o Ranqueado (solo, sem ressurgimento e sem guardar classificação); trios, duplas e mata-mata em equipe aparecem bloqueados, como em breve |
| Instalador (UE4SS e configuração do jogo) | Funciona; desfazer testado só numa instalação sem jogar |
| Aviso de fim de partida (mod) | A fazer |
| Cosméticos | O servidor libera todos os 2.031 (roupas, cabelos, tatuagens, emotes, cartões) e o jogo aceita; o visual fica salvo, volta ao reabrir o jogo e aparece na partida (no guarda-roupa, clique duas vezes na peça para equipar). As peças são limitadas por clã e tipo de corpo, como no original |
| Temporada, passe de batalha e loja | A fazer |
| Conquistas da Steam | Em investigação |
| Praga com bots | Abre numa rua aleatória com 39 bots de níveis variados, 40 jogadores como nas partidas reais, que lutam e finalizam quem cai, civis para se alimentar e soldados. O gás vermelho original fecha a cidade em cinco ondas. Vence o último de pé; depois vêm o resumo da partida e o hub. |
| Regras de battle royale | Em investigação |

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

### Instalador (experimental)

Feche o jogo antes de usar.

| Comando | O que faz |
|---|---|
| `python pad.py status` | Mostra o que foi encontrado; não altera nada |
| `python pad.py install` | Baixa o UE4SS 4.0.0 do repositório oficial e adiciona ele, o mod e os endereços locais |
| `python pad.py play` | Inicia o servidor e abre o jogo direto, sem o anti-cheat. Dois cliques em `play.bat` fazem o mesmo |
| `python pad.py uninstall` | Desfaz tudo o que o `install` fez e mantém o seu progresso |

O jogo pula o cadastro, usando a opção dele mesmo `-DisableSharkmobAccounts`. Na tela "Login de desenvolvimento", clique em Entrar (ainda falta confirmar que o login se completa).

Se o jogo pedir uma conta, não use uma senha de verdade: nada confere a senha.

### Teclas no jogo

| Tecla | O que faz |
|---|---|
| F1 | Abre a arena; 5 bots devem aparecer após alguns segundos |
| F2 | Adiciona mais 5 bots |
| F3 | Abre Praga numa rua aleatória; 39 bots chegam no primeiro meio minuto. No hub, o F3 é o menu de amigos do jogo: use o Q lá |
| F4 | Abre o hub |
| F5 | Inicia o tutorial |
| F6 | Muda o nível dos bots: misto (padrão: cada bot sorteia um nível), fácil, médio ou o nível original do jogo. Nada aparece na tela, e volta ao misto ao fechar o jogo |

### Testes

```powershell
python -m unittest discover -s server
```
```powershell
python -m unittest test_pad
```

O teste do mod simula o jogo e precisa do Lua instalado:

```powershell
lua mod/test.lua
```

## Pastas

| Caminho | O que é |
|---|---|
| `pad.py` | Instala, executa e remove o projeto |
| `server/` | Servidor local e testes. As regras de XP ficam em `progression.json` |
| `mod/` | Mod em Lua, para o [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) |
| `tools/` | Leitores dos arquivos `.pak` e do esquema de conquistas da Steam (só leitura) |
| `docs/` | Plano e descobertas |

## Créditos

Agradecemos ao **[Bloodhunt Arena Revival](https://github.com/dimaxp4/bloodhunt-arena-revival)**, de [dimaxp4](https://github.com/dimaxp4). Estudar esse projeto nos mostrou que dava para abrir o jogo offline e ajudou a entender o que ele espera de um servidor. O código deste repositório é próprio.

## Licença e direitos

O código deste repositório usa a [licença MIT](LICENSE).

A licença não cobre o jogo. Bloodhunt pertence aos seus donos, e este repositório não inclui arquivos dele. Projeto não oficial, sem vínculo com a Sharkmob, a Paradox Interactive ou o autor do Arena Revival.
