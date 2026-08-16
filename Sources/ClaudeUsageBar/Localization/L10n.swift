import Foundation

/// Hand-rolled string catalog for the app's two supported languages. This is
/// a plain executable (no `.app` bundle), so it sidesteps `.strings` files
/// and `Bundle.module` lookup in favor of a dictionary keyed by
/// `AppLanguage.current` — every string the UI shows lives here, nowhere
/// else in the codebase.
enum L10n {
    // MARK: Account / plan

    static var accountUnknownTitle: String { pick(pt: "Conta não identificada", en: "Unknown account") }
    static var accountUnknownDetail: String { pick(pt: "(sem ~/.claude.json legível)", en: "(~/.claude.json not readable)") }
    static var accountFallbackName: String { pick(pt: "Conta Claude", en: "Claude account") }
    static var planUnknown: String { pick(pt: "Desconhecido", en: "Unknown") }
    static func org(_ name: String) -> String { pick(pt: "Org: \(name)", en: "Org: \(name)") }
    static func plan(_ label: String) -> String { pick(pt: "Plano: \(label)", en: "Plan: \(label)") }

    // MARK: Usage

    static var loadingUsage: String { pick(pt: "Carregando uso…", en: "Loading usage…") }
    static var noUsageData: String { pick(pt: "Sem dados de uso.", en: "No usage data.") }
    static var sessionLabel: String { pick(pt: "Sessão (5h)", en: "Session (5h)") }
    static var weeklyLabel: String { pick(pt: "Semana (7d)", en: "Weekly (7d)") }
    static func resetsLine(_ description: String) -> String {
        pick(pt: "  reseta \(description)", en: "  resets \(description)")
    }
    static func updatedAt(_ time: String) -> String {
        pick(pt: "Atualizado às \(time)", en: "Updated at \(time)")
    }

    // MARK: Local usage (from ~/.claude/projects logs)

    static var modelUnknown: String { pick(pt: "Desconhecido", en: "Unknown") }
    static var byModelTitle: String { pick(pt: "Por modelo · 7 dias", en: "By model · 7 days") }
    static var noLocalUsageData: String { pick(pt: "Sem dados locais de uso.", en: "No local usage data.") }
    static var last30DaysTitle: String { pick(pt: "Últimos 30 dias", en: "Last 30 days") }
    static var heatmapLegendLow: String { pick(pt: "leve", en: "light") }
    static var heatmapLegendHigh: String { pick(pt: "pesado", en: "heavy") }
    static func todayMonthLine(today: String, month: String) -> String {
        pick(pt: "Hoje: \(today) · Mês: \(month) tok", en: "Today: \(today) · Month: \(month) tok")
    }
    static func throughputLine(_ rate: String) -> String {
        pick(pt: "\(rate) tok/min", en: "\(rate) tok/min")
    }
    static func activityLabel(_ activity: ClaudeActivity) -> String {
        switch activity {
        case .editing: return pick(pt: "editando", en: "editing")
        case .reading: return pick(pt: "lendo", en: "reading")
        case .running: return pick(pt: "rodando", en: "running")
        case .researching: return pick(pt: "pesquisando", en: "researching")
        case .delegating: return pick(pt: "delegando", en: "delegating")
        case .planning: return pick(pt: "planejando", en: "planning")
        case .waiting: return pick(pt: "aguardando", en: "waiting")
        case .working: return pick(pt: "trabalhando", en: "working")
        }
    }
    static func statusLine(_ activity: String) -> String { "● \(activity)" }
    static func statusLabel(_ status: LocalUsageSnapshot.ActivityStatus) -> String {
        switch status {
        case .active(let activity): return activityLabel(activity)
        case .idle: return pick(pt: "parado", en: "idle")
        case .sleeping: return pick(pt: "dormindo", en: "sleeping")
        }
    }

    // MARK: Reset countdown (used by UsageFormatter)

    static var resetNow: String { pick(pt: "agora", en: "now") }
    static var resetUnknown: String { "—" }
    static func resetInDays(_ days: Int) -> String { pick(pt: "em \(days)d", en: "in \(days)d") }
    static func resetInHoursMinutes(_ hours: Int, _ minutes: Int) -> String {
        pick(pt: "em \(hours)h\(minutes)m", en: "in \(hours)h\(minutes)m")
    }
    static func resetInMinutes(_ minutes: Int) -> String { pick(pt: "em \(minutes)m", en: "in \(minutes)m") }
    static func resetAt(relative: String, clock: String) -> String {
        pick(pt: "\(relative) (às \(clock))", en: "\(relative) (at \(clock))")
    }

    // MARK: Menu chrome

    static var refreshNow: String { pick(pt: "Atualizar agora", en: "Refresh now") }
    static var quit: String { pick(pt: "Sair", en: "Quit") }
    static var languageMenuTitle: String { pick(pt: "Idioma", en: "Language") }

    // MARK: Alerts

    static var alertsMenuTitle: String { pick(pt: "Alertas (80% / 95%)", en: "Alerts (80% / 95%)") }
    static var heatmapMenuTitle: String { pick(pt: "Mapa de 30 dias", en: "30-day heatmap") }

    /// One template per scope, not a shared "Your \(scope) is over..." with
    /// an interpolated noun — pt-BR needs a different possessive per scope
    /// ("Sua sessão" is feminine, "Seu uso semanal" is masculine), which a
    /// single generic template can't express correctly.
    static func alertBody(scope: AlertScope, threshold: Int, pct: Int) -> String {
        switch scope {
        case .session:
            return pick(
                pt: "Sua sessão passou de \(threshold)% — está em \(pct)% agora",
                en: "Your session is over \(threshold)% — now at \(pct)%"
            )
        case .weekly:
            return pick(
                pt: "Seu uso semanal passou de \(threshold)% — está em \(pct)% agora",
                en: "Your weekly usage is over \(threshold)% — now at \(pct)%"
            )
        }
    }

    // MARK: Errors

    static var errorNoKeychain: String {
        pick(
            pt: "Não foi possível ler as credenciais no Keychain. Rode `claude` no Terminal para entrar.",
            en: "Couldn't read credentials from the Keychain. Run `claude` in Terminal to log in."
        )
    }
    static var errorSessionExpired: String {
        pick(
            pt: "Sessão expirada. Rode `claude` no Terminal para reautenticar.",
            en: "Session expired. Run `claude` in Terminal to re-authenticate."
        )
    }
    static var errorFetchFailed: String {
        pick(
            pt: "Falha ao consultar o uso (rede ou API indisponível). Tentando novamente em breve.",
            en: "Couldn't fetch usage (network or API unavailable). Retrying shortly."
        )
    }

    // MARK: Accessibility

    static var iconAccessibilityUsage: String { pick(pt: "Uso Claude", en: "Claude usage") }
    static var iconAccessibilityWarning: String { pick(pt: "Aviso", en: "Warning") }

    private static func pick(pt: String, en: String) -> String {
        AppLanguage.current == .ptBR ? pt : en
    }
}
