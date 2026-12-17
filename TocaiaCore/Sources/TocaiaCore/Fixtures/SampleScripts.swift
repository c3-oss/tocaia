import Foundation

public enum SampleMeetingScripts {
    public static func ptBR() -> MeetingScript {
        MeetingScript(
            id: "pricing-architecture-review-pt-br",
            language: "pt-BR",
            topic: "Revisão da arquitetura de cobrança e do rollout do novo serviço",
            participants: [
                .init(name: "Ana", role: "tech lead", voice: "nova"),
                .init(name: "Bruno", role: "backend engineer", voice: "onyx"),
                .init(name: "Carla", role: "SRE", voice: "shimmer"),
            ],
            turns: [
                .init(speaker: "Ana", text: "Bom dia. Hoje precisamos fechar a arquitetura do serviço de cobrança e definir o rollout."),
                .init(speaker: "Bruno", text: "Pelo lado do backend, o desenho atual já cobre as integrações com o Stripe e com o banco interno."),
                .init(speaker: "Carla", text: "Do lado de SRE, a maior preocupação é o orçamento de latência durante o rollout."),
                .init(speaker: "Ana", text: "Bruno, como você está pensando em mitigar o risco de cobrança duplicada?"),
                .init(speaker: "Bruno", text: "Usaremos chaves de idempotência por transação e uma tabela de outbox para garantir entrega única."),
                .init(speaker: "Carla", text: "Sugiro fazermos um rollout canário com 5 por cento do tráfego e métricas de p99 por endpoint."),
                .init(speaker: "Ana", text: "Combinado. Vamos abrir o ticket técnico e marcar a próxima revisão para sexta-feira."),
            ],
            targetDurationSeconds: 60,
            seed: 42
        )
    }

    public static func enUS() -> MeetingScript {
        MeetingScript(
            id: "incident-postmortem-en-us",
            language: "en-US",
            topic: "Postmortem for the payments outage and follow-up actions",
            participants: [
                .init(name: "Alex", role: "incident commander", voice: "alloy"),
                .init(name: "Priya", role: "backend lead", voice: "shimmer"),
                .init(name: "Diego", role: "platform engineer", voice: "echo"),
            ],
            turns: [
                .init(speaker: "Alex", text: "Let's walk through the payments outage from last Thursday and align on follow-up actions."),
                .init(speaker: "Priya", text: "The root cause was a regression in the retry budget after we deployed the new circuit breaker."),
                .init(speaker: "Diego", text: "We also saw the cache layer return stale values for about three minutes during the rollback."),
                .init(speaker: "Alex", text: "Priya, what is the plan to prevent the retry budget regression in the next release?"),
                .init(speaker: "Priya", text: "We will add a contract test that asserts the budget for each tier and gate the deploy on it."),
                .init(speaker: "Diego", text: "I will add a synthetic check that compares cache and source-of-truth values every minute."),
                .init(speaker: "Alex", text: "Great. Let's track these as P1 tickets and review them in next week's reliability sync."),
            ],
            targetDurationSeconds: 60,
            seed: 7
        )
    }
}
