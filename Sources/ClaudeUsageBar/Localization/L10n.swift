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
    static var cancelButton: String { pick(pt: "Cancelar", en: "Cancel") }
    static var continueButton: String { pick(pt: "Continuar", en: "Continue") }

    // MARK: Accounts / profiles

    static var accountsMenuTitle: String { pick(pt: "Contas", en: "Accounts") }
    static var defaultProfileLabel: String { pick(pt: "Padrão (CLI)", en: "Default (CLI)") }
    static var duplicateAccountWarning: String {
        pick(
            pt: "⚠️ Duas contas com o mesmo login (rodou `claude` sem CLAUDE_CONFIG_DIR?)",
            en: "⚠️ Two accounts share the same login (ran bare `claude` without CLAUDE_CONFIG_DIR?)"
        )
    }
    static var addAccountTitle: String { pick(pt: "Adicionar conta…", en: "Add account…") }
    static var addAccountNicknameTitle: String { pick(pt: "Nome da conta", en: "Account nickname") }
    static var addAccountNicknameBody: String {
        pick(pt: "Como você quer chamar essa conta? (ex: Pessoal)", en: "What should this account be called? (e.g. Personal)")
    }
    static var addAccountNicknamePlaceholder: String { pick(pt: "Pessoal", en: "Personal") }
    static var addAccountInstructionsTitle: String { pick(pt: "Faça login no Terminal", en: "Log in from Terminal") }
    static func addAccountInstructionsBody(name: String) -> String {
        pick(
            pt: "Rode esse comando no Terminal e faça login com a conta \"\(name)\". Depois volte aqui e clique em Verificar login.",
            en: "Run this command in Terminal and log in with the \"\(name)\" account. Then come back here and click Verify login."
        )
    }
    static var verifyLoginButton: String { pick(pt: "Verificar login", en: "Verify login") }
    static var copyCommandButton: String { pick(pt: "Copiar comando", en: "Copy command") }
    static var addAccountNotFoundTitle: String { pick(pt: "Login não encontrado", en: "Login not found") }
    static var addAccountNotFoundBody: String {
        pick(
            pt: "Ainda não detectei uma conta logada nessa pasta. Confirme que rodou o comando e concluiu o login, depois tente de novo.",
            en: "No logged-in account found in that folder yet. Make sure you ran the command and finished logging in, then try again."
        )
    }
    static var tryAgainButton: String { pick(pt: "Tentar de novo", en: "Try again") }
    static var okButton: String { "OK" }

    static var installShellHookTitle: String { pick(pt: "Instalar atalhos no terminal", en: "Install terminal shortcuts") }
    static var shellHookAddedTitle: String { pick(pt: "Atalhos instalados", en: "Shortcuts installed") }
    static var shellHookAddedBody: String {
        pick(
            pt: "Abra um terminal novo (ou rode `source ~/.zshrc`) e use `claudep <apelido>` ou `claude-<apelido>` pra qualquer conta.",
            en: "Open a new terminal (or run `source ~/.zshrc`) and use `claudep <nickname>` or `claude-<nickname>` for any account."
        )
    }
    static var shellHookAlreadyPresentTitle: String { pick(pt: "Já estava instalado", en: "Already installed") }
    static var shellHookAlreadyPresentBody: String {
        pick(
            pt: "Os atalhos já estão configurados no seu shell — se acabou de adicionar uma conta, abra um terminal novo pra ela aparecer.",
            en: "Shortcuts are already set up in your shell — if you just added an account, open a new terminal for it to show up."
        )
    }
    static var shellHookNoRCFileTitle: String { pick(pt: "Shell não reconhecido", en: "Shell not recognized") }
    static var shellHookNoRCFileBody: String {
        pick(
            pt: "Só sei configurar zsh e bash automaticamente. Adicione isso ao arquivo de start do seu shell: source ~/.claude-usagebar/aliases.sh",
            en: "I can only auto-configure zsh and bash. Add this to your shell's startup file: source ~/.claude-usagebar/aliases.sh"
        )
    }
    static var shellHookWriteFailedTitle: String { pick(pt: "Não consegui escrever", en: "Couldn't write") }
    static var shellHookWriteFailedBody: String {
        pick(pt: "Verifique as permissões do arquivo do seu shell e tente de novo.", en: "Check your shell rc file's permissions and try again.")
    }

    static var profileSyncTitle: String { pick(pt: "Plugins configurados", en: "Plugins configured") }
    static func profileSyncBody(merged: [String]) -> String {
        guard !merged.isEmpty else {
            return pick(pt: "Plugins e skills copiados da conta padrão.",
                        en: "Plugins and skills copied from the default account.")
        }
        return pick(
            pt: "Copiado da conta padrão: \(merged.joined(separator: ", ")).",
            en: "Copied from the default account: \(merged.joined(separator: ", "))."
        )
    }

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
