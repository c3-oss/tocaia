import Foundation

public enum SampleScenarios {
    public static func ptBRPricing() -> Scenario {
        Scenario(
            id: "pricing-architecture-review-pt-br",
            language: "pt-BR",
            description: "Reunião técnica sobre arquitetura de cobrança, riscos de latência e plano de rollout.",
            script: SampleMeetingScripts.ptBR(),
            expected: .init(
                transcriptContains: ["cobrança", "rollout", "latência"],
                suggestionsShouldInclude: ["rollout", "latência"],
                minSuggestions: 1
            ),
            stubSuggestionTriggers: [
                .init(
                    matches: ["rollout"],
                    title: "Plano de rollout",
                    body: "Definir critérios objetivos para o canário (limites de erro, p99 e métricas de p50/p99).",
                    reason: "trigger:rollout"
                ),
                .init(
                    matches: ["latência"],
                    title: "Orçamento de latência",
                    body: "Documentar o orçamento de latência por endpoint e alertas associados antes do rollout.",
                    reason: "trigger:latência"
                ),
                .init(
                    matches: ["idempotência", "idempotency"],
                    title: "Chaves de idempotência",
                    body: "Validar a estratégia de outbox e como as chaves de idempotência são propagadas entre serviços.",
                    reason: "trigger:idempotência"
                ),
            ]
        )
    }

    public static func enUSPostmortem() -> Scenario {
        Scenario(
            id: "incident-postmortem-en-us",
            language: "en-US",
            description: "Payments outage postmortem with follow-up reliability actions.",
            script: SampleMeetingScripts.enUS(),
            expected: .init(
                transcriptContains: ["retry", "cache", "circuit breaker"],
                suggestionsShouldInclude: ["retry budget", "synthetic"],
                minSuggestions: 1
            ),
            stubSuggestionTriggers: [
                .init(
                    matches: ["retry budget", "retry"],
                    title: "Retry budget contract test",
                    body: "Add a contract test that pins the retry budget per tier and gates deploys on it.",
                    reason: "trigger:retry"
                ),
                .init(
                    matches: ["cache", "stale"],
                    title: "Synthetic cache check",
                    body: "Add a synthetic comparison between cache and source-of-truth values every minute during rollouts.",
                    reason: "trigger:cache"
                ),
                .init(
                    matches: ["circuit breaker"],
                    title: "Circuit breaker regression coverage",
                    body: "Add an integration test that exercises the breaker's open/half-open transitions and verifies the retry budget interaction.",
                    reason: "trigger:circuit"
                ),
            ]
        )
    }
}
