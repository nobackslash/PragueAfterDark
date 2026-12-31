![PragueAfterDark: lua vermelha sobre os telhados de Praga](assets/brand/github-banner.png)

[English](README.md) | **Português**

# PragueAfterDark

Projeto de fã para jogar **Vampire: The Masquerade - Bloodhunt** offline, com progressão de verdade: começar do zero, ganhar XP, subir de nível e completar as conquistas jogando.

Os servidores oficiais fecharam em 28/04/2026. A ideia é um servidor local que assuma o papel deles.

> **Em desenvolvimento.** Já dá para jogar partidas em Praga do começo ao fim contra bots. Cada partida dá XP e níveis que ficam salvos; o passe de batalha e os desafios ainda não estão ligados.

## Situação

✅ funciona, visto no jogo · 🧪 pronto, testado só fora do jogo · 🚧 em desenvolvimento · 📋 planejado

### O que já funciona

| Parte | Situação | Detalhes |
|---|:---:|---|
| O jogo abre offline | ✅ | Com o próprio login, sem anti-cheat e sem internet |
| Instalador (`pad.py`) | ✅ | Instala com backup; desfazer só foi testado numa instalação sem jogar |
| Tutorial, Elysium e arena | ✅ | Os três carregam |
| Cosméticos | ✅ | O visual fica salvo e aparece na partida; as peças são limitadas por clã e tipo de corpo, como no original |
| Tela de modos | ✅ | Caçada de Sangue (solo, um ressurgimento) e Ranqueado (solo, sem ressurgimento e sem guardar classificação) |
| Contagem de partida encontrada | ✅ | O Q anuncia a partida e conta 3, 2, 1; Q de novo desiste |
| Praga com 40 jogadores | ✅ | Você e 39 bots de níveis variados, civis para se alimentar e soldados |
| Gás vermelho | ✅ | O original fecha a cidade em cinco ondas, com relógio e avisos |
| Poderes de clã | ✅ | Liberados para você; cada bot sorteia clã, arquétipo e roupa |
| Luta dos bots | ✅ | Atiram, diablerizam e respondem à caçada de sangue; sem balas, usam os punhos (dano dos punhos ainda não confirmado) |
| Vitória, derrota e volta | ✅ | As telas originais e depois o Elysium |
| Menu de pausa na partida | ✅ | Abre com ESC; sair da partida por ele ainda não foi testado |
| Contador de abates | 🧪 | Testado só fora do jogo |
| Resumo da partida | ✅ | As cartas originais com seus números reais, médias e novos recordes, e a tecla para ir direto à próxima partida. Visto depois de derrotas; ainda não depois de uma vitória |
| XP e níveis no fim da partida | ✅ | Do jogador e do arquétipo, salvos no servidor local; a curva de XP é uma aproximação |
| Seu nome da Steam no jogo | ✅ | |

### Roadmap

| Parte | Situação | Detalhes |
|---|:---:|---|
| Progressão do arquétipo | 🚧 | As vantagens e recompensas de cada nível, travadas até você chegar nele |
| Launcher | 🚧 | Ainda não lançado: um programa só para instalar, jogar e desinstalar, sem precisar de Python |
| Abertura da partida | 📋 | Escolher a área no mapa e o arquétipo, depois a entrada e a contagem originais |
| Passes de batalha | 📋 | Um por vez, do primeiro ao último, liberando cosméticos ao jogar |
| Desafios e recompensas | 📋 | O painel do Elysium e a tela de novas recompensas |
| Personagens do Elysium | 📋 | Gente para conversar e suas missões |
| Tela de espectador | 📋 | Assistir ao resto da partida |
| Bots que fogem do gás | 📋 | Hoje continuam lutando dentro dele |
| HUD completo da partida | 📋 | Feed de abates, ressonância do sangue, baús e o mais procurado |
| Conquistas da Steam | 📋 | Conferir se as 35 podem ser ganhas jogando offline |
| Trios, duplas e mata-mata em equipe | 📋 | Aparecem bloqueados, como em breve |
| Jogar com amigos | 📋 | Por rede local, bem mais adiante |

O plano e as descobertas estão em [docs/PLAN.md](docs/PLAN.md) (em inglês).

## Requisitos

- Windows 10 ou 11
- Python 3.9 ou mais novo, sem pacotes extras
- Bloodhunt instalado pela Steam e fechado durante a instalação

## Como usar

1. Baixe este repositório:

   ```powershell
   git clone https://github.com/nobackslash/PragueAfterDark
   ```

2. Na pasta do projeto, instale no jogo:

   ```powershell
   python pad.py install
   ```

3. Dê dois cliques em `play.bat`. No Elysium, aperte E para escolher o modo e Q para jogar.

O progresso fica em `server/data/progress.db`. Para recomeçar do zero, pare o servidor e apague esse arquivo. Apague também depois de simular partidas: não use nível simulado com o jogo e a Steam abertos, porque isso pode liberar conquistas de verdade.

Para levar o progresso a outro computador, pare o servidor e copie esse mesmo arquivo.

`server/data/requests.log` registra os pedidos do jogo e pode conter dados da conta. Revise antes de compartilhar.

### Instalador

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
