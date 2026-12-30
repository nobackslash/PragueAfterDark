"""Texts of our own that the game shows: legal screens and the welcome popup.

The game asks for one text per language. Portuguese gets pt-BR; the others get English.
"""
LANGUAGES = ("en", "en-GB", "de-DE", "es-419", "es-ES", "fr-FR", "it-IT", "ja-JP", "ko-KR",
             "pl-PL", "pt-BR", "ru-RU", "zh-Hans", "zh-Hant")
LEGAL_DOCUMENTS = ("Eula", "ExportGate", "ExportGateDenied", "PrivacyPolicy", "Newsletter",
                   "NewsletterKorea", *(f"KoreaSpecial{n}" for n in range(1, 6)))
LEGAL_VERSION = "2"  # raise it when the texts change
POPUP_VERSION = 1    # same, for the welcome popup

LEGAL = {
    "en": {
        "Eula": """PragueAfterDark

You are playing offline. This text comes from the server running on your own computer.

PragueAfterDark is an unofficial fan project that keeps Bloodhunt playable after its servers closed. It is not made or endorsed by the game's developer or publisher.

How it works
- The game talks to a small server on this computer instead of the official one.
- You start from zero. Your level is saved on this computer.
- Matches are against bots.
- It is a work in progress: some screens may be empty or fail.

This text does not replace the game's original agreement, which is still in the game folder, under Tiger/Content/Legal.
""",
        "PrivacyPolicy": """Privacy

PragueAfterDark has no online service and sends no data to its authors.

Your progress and a log of the game's requests stay on this computer, in the server/data folder. The log may contain account data, so review it before sharing.

The game itself and Steam are separate programs with their own policies.
""",
        "other": """PragueAfterDark

This screen belonged to the official online service, which has closed. In this offline project it has no effect.
""",
    },
    "pt-BR": {
        "Eula": """PragueAfterDark

Você está jogando offline. Este texto vem do servidor que roda no seu próprio computador.

O PragueAfterDark é um projeto de fãs, não oficial, para continuar jogando Bloodhunt depois do fim dos servidores. Ele não é feito nem aprovado pela desenvolvedora ou pela distribuidora do jogo.

Como funciona
- O jogo conversa com um pequeno servidor neste computador, no lugar do oficial.
- Você começa do zero. Seu nível fica salvo neste computador.
- As partidas são contra bots.
- O projeto está em construção: algumas telas podem ficar vazias ou falhar.

Este texto não substitui o contrato original do jogo, que continua na pasta do jogo, em Tiger/Content/Legal.
""",
        "PrivacyPolicy": """Privacidade

O PragueAfterDark não tem serviço online e não envia dados aos autores.

Seu progresso e um registro dos pedidos do jogo ficam neste computador, na pasta server/data. O registro pode conter dados da conta; revise antes de compartilhar.

O jogo em si e a Steam são programas separados, com políticas próprias.
""",
        "other": """PragueAfterDark

Esta tela era do serviço online oficial, que foi encerrado. Neste projeto offline ela não tem efeito.
""",
    },
}

POPUP = {
    "en": ("Welcome to PragueAfterDark",
           "Prague is open again, offline. The game now talks to a server on your own computer: "
           "you start from zero, face bots, and your level stays saved here. "
           "This is an unofficial fan project, still in progress. "
           "F1 opens the arena, F2 adds bots and F4 returns to the hub."),
    "pt-BR": ("Bem-vindo ao PragueAfterDark",
              "Praga está aberta de novo, offline. O jogo agora conversa com um servidor no seu "
              "próprio computador: você começa do zero, enfrenta bots e seu nível fica salvo aqui. "
              "É um projeto de fãs, não oficial, ainda em construção. "
              "F1 abre a arena, F2 adiciona bots e F4 volta ao hub."),
}

# Name and description of each mode of the game, which only shows what the server says.
MODES = {
    "en": {
        "br_solo": ("Blood Hunt", "Solo. Forty vampires in Prague and nobody on your side: be the last one standing. "
                                  "You come back once, until the fourth wave of the gas."),
        "br_solo_ranked": ("Ranked", "Solo, with no way back: whoever falls is out. No ranking is kept."),
        "br_trio": ("Blood Hunt", "Coming soon. Three vampires per team, hunting together."),
        "br_duo": ("Blood Hunt", "Coming soon. The hunt in pairs."),
        "tdm": ("Team Deathmatch", "Coming soon. Two teams, and death is not the end."),
    },
    "pt-BR": {
        "br_solo": ("Caçada de Sangue", "Solo. Quarenta vampiros em Praga e ninguém do seu lado: seja o último de pé. "
                                        "Você ressurge uma vez, até a quarta onda do gás."),
        "br_solo_ranked": ("Ranqueado", "Solo e sem ressurgimento: quem cai está fora. Nenhuma classificação é guardada."),
        "br_trio": ("Caçada de Sangue", "Em breve. Três vampiros por equipe, caçando juntos."),
        "br_duo": ("Caçada de Sangue", "Em breve. A caçada em pares."),
        "tdm": ("Mata-mata em Equipe", "Em breve. Duas equipes, e a morte não é o fim."),
    },
}


def _own(language):
    return "pt-BR" if language.lower().startswith("pt") else "en"


def legal(document, language):
    texts = LEGAL[_own(language)]
    return texts.get(document, texts["other"])


def mode_texts(name):
    """The title and the description, each by language."""
    return [{language: MODES[_own(language)][name][part] for language in LANGUAGES} for part in (0, 1)]


def popup():
    return {
        "PromoPopup_BgImage": dict.fromkeys(LANGUAGES, "/promo/welcome.png"),
        "PromoPopup_Title": {name: POPUP[_own(name)][0] for name in LANGUAGES},
        "PromoPopup_Paragraph": {name: POPUP[_own(name)][1] for name in LANGUAGES},
        "PopupTriggerInterval": 1,  # unit unknown
        "PopupVersion": POPUP_VERSION,
    }
