import SwiftUI

/// One plain sentence or two for each card, behind the small "?" next to its title.
enum CardHelp {
    /// French title, English title, then what the card says in each language. A title ending in a
    /// space is a prefix: it matches the cards whose title starts with it ("Compte Claude", "Compte Codex").
    private static let entries: [(fr: String, en: String, helpFr: String, helpEn: String)] = [
        ("À regarder", "Worth a look",
         "Les alertes en cours d'abord, puis ce qui ferait économiser le plus. Le montant en haut est l'économie possible si tu suis tous les conseils.",
         "Current alerts first, then what would save the most. The amount at the top is what you could save by following every tip."),
        ("Limites des abonnements", "Subscription limits",
         "La part du quota de chaque abonnement encore disponible, et quand il repart à zéro. La courbe pointillée prévoit où tu en seras au rythme actuel.",
         "How much of each subscription's quota is left, and when it resets. The dotted line predicts where you will be at the current pace."),
        ("Rentabilité de l'abonnement Claude", "Claude subscription value",
         "Ce qu'aurait coûté ton usage de Claude payé au token, comparé au prix de ton abonnement. Au-dessus, l'abonnement est rentable.",
         "What your Claude usage would have cost paid per token, next to your subscription's price. Above it, the subscription pays off."),
        ("Objectif du mois", "Monthly goal",
         "Ta dépense du mois comparée au mois dernier, moins le pourcentage que tu t'es fixé. La barre montre où tu en es aujourd'hui.",
         "This month's spend next to last month's, minus the percentage you set. The bar shows where you are today."),
        ("Jours sans IA et badges", "Days without AI and badges",
         "Les jours où tu n'as utilisé aucune IA : chaque point est un jour du mois. En dessous, les badges gagnés pour tes séries, et le prochain à décrocher.",
         "The days you used no AI at all: each dot is a day of the month. Below, the badges won for your streaks, and the next one to get."),
        ("Budgets par projet", "Project budgets",
         "Ce que chaque projet a dépensé ce mois-ci, comparé au budget que tu lui as donné. Orange dès 80 %, rouge au-delà de 100 %.",
         "What each project spent this month, next to the budget you gave it. Orange from 80%, red above 100%."),
        ("Budgets par IA", "AI budgets",
         "Ce que chaque IA a dépensé ce mois-ci, comparé au budget que tu lui as donné. Orange dès 80 %, rouge au-delà de 100 %.",
         "What each AI spent this month, next to the budget you gave it. Orange from 80%, red above 100%."),
        ("Où part l'argent", "Where the money goes",
         "La dépense jour par jour, puis les modèles et les projets qui coûtent le plus. Un clic sur une ligne filtre toute la page.",
         "Spend day by day, then the models and projects that cost the most. Clicking a row filters the whole page."),
        ("Dépense", "Spend",
         "Ce qu'aurait coûté chaque jour payé au token. Chaque couleur est une IA. Survole une barre pour le détail du jour.",
         "What each day would have cost paid per token. Each color is an AI. Hover a bar for the day's detail."),
        ("Par modèle", "By model",
         "Les modèles d'IA classés par dépense sur la période. Un clic filtre la page sur ce modèle.",
         "AI models ranked by spend over the period. Clicking one filters the page on it."),
        ("Modèles", "Models",
         "Les modèles de cette IA classés par dépense sur la période. Un clic filtre la page sur ce modèle.",
         "This AI's models ranked by spend over the period. Clicking one filters the page on it."),
        ("Par projet", "By project",
         "Tes projets (les dossiers où l'IA a travaillé) classés par dépense. Un clic filtre la page sur ce projet. Le temps à droite est celui passé avec l'IA, sans les pauses de 10 min ou plus ; deux conversations en même temps comptent une fois. Kiro et Cursor ne le donnent pas.",
         "Your projects (the folders the AI worked in) ranked by spend. Clicking one filters the page on it. The time on the right is spent with the AI, without breaks of 10 min or more; two conversations at once count once. Kiro and Cursor do not give it."),
        ("Projets", "Projects",
         "Les projets où cette IA a travaillé, classés par dépense. Un clic filtre la page sur ce projet. Le temps à droite est celui passé avec l'IA, sans les pauses de 10 min ou plus ; deux conversations en même temps comptent une fois. Kiro et Cursor ne le donnent pas.",
         "The projects this AI worked in, ranked by spend. Clicking one filters the page on it. The time on the right is spent with the AI, without breaks of 10 min or more; two conversations at once count once. Kiro and Cursor do not give it."),
        ("Répartition des tokens", "Token breakdown",
         "Les tokens sont des morceaux de texte. Entrée : ce que tu envoies. Sortie : ce que l'IA écrit. Cache : du texte déjà envoyé, relu pour bien moins cher.",
         "Tokens are pieces of text. Input: what you send. Output: what the AI writes. Cache: text already sent, read again for far less."),
        ("Heures chères", "Costly hours",
         "La dépense selon le jour de la semaine et l'heure. Plus une case est foncée, plus ce moment coûte.",
         "Spend by day of the week and hour. The darker a square, the more that moment costs."),
        ("Coût moyen par message", "Average cost per message",
         "Ce que coûte en moyenne un message envoyé à chaque IA, semaine après semaine. Une hausse vient souvent de conversations trop longues.",
         "What one message to each AI costs on average, week by week. A rise often comes from conversations that run too long."),
        ("Économies du cache", "Cache savings",
         "Le cache évite de payer plein tarif le texte déjà envoyé. Ici : ce qu'il t'a fait économiser, et les projets qui en profitent le moins.",
         "The cache avoids paying full price for text already sent. Here: what it saved you, and the projects that benefit least."),
        ("Projets, semaine après semaine", "Projects, week by week",
         "Tes cinq plus gros projets sur les huit dernières semaines, pour voir lesquels montent ou descendent.",
         "Your five biggest projects over the last eight weeks, to see which are rising or falling."),
        ("Historique des prix", "Price history",
         "Les changements de prix des modèles que tu utilises, et ce qu'ils ont changé pour ta dépense.",
         "Price changes of the models you use, and what they changed for your spend."),
        ("Par groupe de projets", "By project group",
         "La dépense de chaque groupe de projets que tu as créé dans Réglages › Données.",
         "The spend of each project group you made in Settings › Data."),
        ("Sessions", "Sessions",
         "Chaque conversation avec une IA : quand, dans quel projet, combien elle a coûté. Un clic montre la courbe du prix de chaque message.",
         "Each conversation with an AI: when, in which project, what it cost. Clicking one shows the price curve of each message."),
        ("Coût par outil", "Cost by tool",
         "Ce que pèsent la lecture de fichiers, le terminal, le web ou les connecteurs dans tes conversations Claude Code. La réponse d'un outil reste dans la conversation : chaque message suivant paie pour la relire. C'est une estimation.",
         "What reading files, the terminal, the web or connectors weigh in your Claude Code conversations. A tool's answer stays in the conversation: each following message pays to read it again. This is an estimate."),
        ("Ensemble", "Overall",
         "Les totaux des deux périodes côte à côte, et l'écart entre elles.",
         "Both periods' totals side by side, and the gap between them."),
        ("Compte ", "Account ",
         "L'abonnement relié à cette IA et ce qu'Ember en lit sur ce Mac.",
         "The subscription tied to this AI and what Ember reads of it on this Mac."),
        ("Suivi", "Tracking",
         "Ce qu'Ember peut lire de cette IA sur ton Mac.",
         "What Ember can read of this AI on your Mac."),
        ("Dépense équiv. API", "Spend, API equiv.",
         "Ce qu'aurait coûté ton usage payé au token, au prix public des modèles, même si tu as un abonnement. La courbe montre chaque jour de la période.",
         "What your usage would have cost paid per token, at the models' public price, even with a subscription. The curve shows each day of the period."),
        ("Conseil de modèle", "Model advice",
         "Ce qu'un modèle moins cher aurait changé pour les mêmes messages : du quota épargné si tu as un abonnement, de l'argent sinon. C'est indicatif : il ne convient pas à toutes les tâches.",
         "What a cheaper model would have changed for the same messages: quota spared if you have a subscription, money otherwise. It is a rough guide: it does not suit every task."),
    ]

    /// The help of the card titled `title`, in the app's language, or nil when it has none.
    static func text(for title: String) -> String? {
        let t = title.trimmingCharacters(in: .whitespaces)
        for e in entries {
            let prefix = e.fr.hasSuffix(" ")
            let hit = prefix ? (title.hasPrefix(e.fr) || title.hasPrefix(e.en)) : (t == e.fr || t == e.en || t.hasPrefix(e.fr + " ·") || t.hasPrefix(e.en + " ·"))
            if hit { return tr(e.helpFr, e.helpEn) }
        }
        return nil
    }

    /// Every title that has a help, for the tests.
    static var titles: [String] { entries.flatMap { [$0.fr, $0.en] } }
}

final class HelpShown: ObservableObject { @Published var on = false }

/// The small "?" next to a card's title: a click opens the help in a bubble.
struct HelpButton: View {
    let text: String
    @StateObject private var shown = HelpShown()

    var body: some View {
        Button { shown.on.toggle() } label: {
            Image(systemName: "questionmark.circle").font(.callout).foregroundStyle(EmberTokens.Colors.faint)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tr("Qu'est-ce que c'est ?", "What is this?"))
        .accessibilityLabel(tr("Aide", "Help"))
        .accessibilityHint(text)
        .popover(isPresented: $shown.on, arrowEdge: .bottom) {
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading).padding(14).emberSheet()
        }
    }
}

extension View {
    /// Adds the card's "?" after this title, when `CardHelp` has a text for it.
    @ViewBuilder func withHelp(_ title: String, _ help: String? = nil) -> some View {
        if let text = help ?? CardHelp.text(for: title) {
            HStack(spacing: 5) { self; HelpButton(text: text) }
        } else {
            self
        }
    }
}
