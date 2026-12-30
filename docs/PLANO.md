# Plano e descobertas

## Objetivo

Jogar Bloodhunt offline com progressão de verdade: conta nova começa sem nada, e tudo o que for ganho fica salvo no servidor local. Uma conquista só pode sair quando a condição dela for cumprida no jogo.

**Primeira versão:** jogar numa arena com bots, ganhar XP, subir de nível, fechar tudo, reabrir e o nível continuar lá.

## Etapas

- [x] Servidor com conta nova, XP, nível e gravação em SQLite
- [x] Curva de XP aproximada
- [x] Respostas ao jogo e mod com código próprio
- [ ] Instalador próprio (UE4SS, mod e configuração do jogo)
- [x] Ler os arquivos `.pak` (nomes e configurações)
- [ ] Ler os mapas e blueprints que usam compressão Oodle
- [ ] Backup do jogo e primeiro teste, guardando os pedidos que ele faz
- [ ] Testar se as conquistas saem sozinhas
- [ ] Informar o fim da partida ao servidor
- [ ] Itens, personagens, arquétipos e temporada
- [ ] Praga e battle royale com bots (pode não ser viável)

## Descobertas

Vêm dos textos internos do executável e do esquema local da Steam. Mostram o que existe, não que funciona. **Nada foi testado com o jogo.**

- **Conquistas:** são 35, cada uma ligada a uma estatística `STAT_ACH_*`. O executável tem os nomes e as funções para gravá-las. Nenhuma traz marca de permissão no esquema, o que sugere que o cliente pode liberá-las.
- **Conquistas de nível (5, 25, 50):** parecem ligadas aos dados do jogador recebidos do servidor. Nunca informar nível falso com a Steam aberta.
- **Bots:** há código de bots que jogam como jogadores, com quantidade e dificuldade configuráveis.
- **Battle royale:** as regras da partida (`ATigerMatchGameMode`) estão no executável.
- **XP de nível:** as fontes são eliminações, diableries, assistências, dano e colocação, com multiplicador e limite. Os valores vinham do servidor oficial e não foram encontrados.
- **Validade do login:** o Arena Revival envia uma validade fixa que venceu em 28/11/2026. Talvez já falhe no login. O nosso renova a cada pedido.
- **Seleção de personagem:** o Arena Revival diz que ela está quebrada e que por isso o battle royale não abre. Ele envia o arquétipo `Ventrue`, mas o jogo só conhece `Ventrue01` e `Ventrue02`, e responde a `/playerdata/player/characters` com os dados do jogador em vez da lista. O nosso corrige os dois. **Hipótese:** isso pode destravar a seleção.

**Arquivos `.pak`** (lidos com `ferramentas/ler_pak.py`; nada testado no jogo)
- Não estão cifrados. São 236.537 arquivos. As configurações abrem direto; muitos mapas e blueprints usam compressão Oodle e ainda não foram lidos.
- **Praga completa está no jogo:** `/Game/Generated/WorldStreaming/ML_Prague_Streamed`. O tutorial usa esse mesmo mapa.
- **Battle royale:** `TBP_MatchGameMode` é o modo padrão do jogo. Pela configuração, abrir Praga sem `?game=Tutorial` deve usar o modo de partida.
- **Partida sem outros jogadores:** o mínimo para começar é zero (`MinPlayersToStartMatch=0`). A condição de vitória vem desligada (`bEnableWinningCondition=False`) e o renascimento, ligado (`bRespawnPlayerOnDeath=True`). Talvez dê para mudar isso na configuração do usuário, sem tocar no jogo.
- **Bots:** há configurações de dificuldade, mira (20% a 85%), cura e uso de poderes, além de nomes e aparências próprios.
- **Outros modos:** existe um mapa de arena PvP (`ML_PvPArena_2`), 14 áreas de Praga para modos menores e as regras do mata-mata em equipe.
- **Conquistas:** as 35 estão configuradas para a Steam no próprio jogo, com as metas. O registro de gravação (`LogTigerAchievementWrite`) vem desligado; ligá-lo ajudaria no teste.
- **XP:** nenhuma tabela de XP de nível apareceu nos nomes dos arquivos. Provavelmente só existia no servidor oficial.
- **Rotas:** a configuração confirma `/playerdata` como base dos dados do jogador. Isso reforça o defeito da lista de personagens descrito acima.

## Curva de XP

Aproximação calibrada com relatos de jogadores em um [tópico do PSNProfiles](https://forum.psnprofiles.com/topic/125728-level-50-trophy/):

- nível 50 com cerca de 420 partidas e 40 horas em partida;
- partidas curtas para subir um nível: cerca de 8 no nível 23, 10 no 25 e 20 no 38.

O XP por abate está em zero e deve ser revisto, já que o executável indica que eliminações davam XP.

## Regras

- Nunca alterar arquivos do jogo sem backup.
- Usar só offline, contra o servidor local.
- Não versionar arquivos do jogo.
- Separar o que foi testado do que é hipótese.
