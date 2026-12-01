# Estado do MDL
## Funcionalidades no código
- Cinco abas em SwiftUI, cartões de Hoje, conclusão animada, histórico por dia, volumes por evento e limite de café. Onboarding de perfil, objetivos, avaliação, rotina, seleção de hábitos/porções e acesso contextual às permissões.
- Agenda diária, semanal e mensal, dias específicos, recorrência, conflitos, antecedência configurável, exportação individual ao Calendário e alarmes explícitos em iOS 26.
- Consistência ponderada, evolução por área, radar, relatório por período, revisão semanal e progressão consentida condicionada a energia, disponibilidade, descanso, dificuldade e desempenho.
- Nutrição com rótulos manuais, consulta de código Open Food Facts, scanner VisionKit, histórico, favoritos, repetição de refeição, macros, estimativa de manutenção e meta manual.
- Registro financeiro com saldo inicial, receitas, despesas, reserva e meta; registros comerciais independentes do saldo. Treinamentos sociais com áudio local e avaliação pessoal.
- Rotina de cabelo e cuidados, fotos locais, medidas, comparação e consulta opcional do peso via HealthKit. Backup com mídias e exportação local.
- Foco com histórico, Live Activity, App Intent de consulta e cinco widgets. Controle digital com seleção de apps/categorias/domínios, monitor de horários, limites separados para jogos e redes, shield, filtro adulto e relatório DeviceActivity. Diário privado com autenticação biométrica.
- Relatos locais e servidor opcional de IA com autorização pessoal, consentimento, cota e schema. O histórico de avaliações é independente do histórico de tarefas.

## Verificação e condições externas
O workflow Verificar iOS executa XCTest, UI test no iPhone 14 Pro simulado e gera capturas reais e xcresult. O teste de interface configura o app, registra café, relança o processo, verifica a quantidade e navega pelas cinco abas. Consulte a execução do commit em uso para verificar seu resultado. O workflow também gera um archive para dispositivo e empacota um IPA sem assinatura. A distribuição exige perfis reais compatíveis.

Permanecem pendentes testes no aparelho para Face ID, microfone, scanner, widgets, Dynamic Island, limites do Tempo de Uso, alarmes com tela bloqueada e notificações. O servidor de IA precisa de hospedagem HTTPS e credenciais. Ainda faltam cobertura ampla de acessibilidade/performance, conferência visual em dispositivo, estimativa de tempo digital recuperado e ajustes completos de todas as metas do plano de 90 dias. Exportação ao Calendário é por atividade. As permissões de sistema são opcionais. O armazenamento principal é JSON versionado.

## Ajuste visual após revisão das capturas
Fundo off-white e cards de raio contínuo com sombra aplicada apenas à superfície. Os tons pastel distinguem categorias e conclusão. O contorno acompanha a preferência de contraste aumentado. A referência da revisão foi a captura real do fluxo XCTest no simulador de iPhone 14 Pro.
