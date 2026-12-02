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

## Rodada Claude — 1 dez 2026
### Feito
- **Visual mais leve** (pedido do usuário): fundo `#F5F5F8` levemente acinzentado para os cards brancos se destacarem; sombra dupla difusa (sem contorno escuro, contorno só com "Aumentar contraste"); verde de destaque claro (`accent`) no lugar do verde-escuro; `IconBadge` (ícone SF Symbol em quadrado pastel) em Hoje, Evolução, Controle e onboarding; botões em cápsula leves (`SoftButtonStyle`) com microanimação; barras de abas/navegação translúcidas claras.
- **Hoje**: cabeçalho com anel maior + "Progresso do dia" + porcentagem animada; cards com ícone pastel, horário · progresso, botão "+" em círculo pastel; card concluído fica verde-claro com check e desliza para "Concluídos" (`matchedGeometryEffect`), feedback tátil leve a cada registro.
- **Evolução**: radar com meta tracejada e notas por área.
- **Rotina de fim de semana** própria (sábado e domingo completos, sem sobreposição) + teste.
- **Teste de interface corrigido**: falhava porque o app exibe `de 2.400 kcal` (pt-BR) e o teste procurava `2400`.
- **CI**: capturas exportadas mesmo com falha; IPA sem assinatura publicado na Release `ipa-latest`. Guia em `INSTALAR.md`.

### Próximas etapas
- Revisar no aparelho (iPhone 14 Pro) a aparência e animações.
- Aplicar o mesmo tratamento visual nas telas secundárias (Finanças, Comunicação, Autocuidado).
- Prioridade 2/3 pendentes listadas acima.
- **Scarlet**: o CI gera também `MDL-Scarlet.ipa`, sem a pasta PlugIns (extensões dependem de App Groups/Family Controls, que o certificado do Scarlet não fornece). Conferido que o app principal não força acesso a HealthKit, Family Controls ou ActivityKit (todos os erros são tratados), então roda sem esses entitlements.
- **Atualizações no app**: `UpdateCenter` lê `version.json`/`config.json` do repositório `mdl-updates` (raw do GitHub, sem cache) ao abrir o app; card em Hoje (adiável, ou fixo quando o commit tem `[obrigatória]`); botão tenta `scarlet://install=` e cai para o download no Safari; tela Configurações → Atualizações. CI numera o build com `run_number` (`CURRENT_PROJECT_VERSION`) e publica release `bN` + `version.json` no `mdl-updates` (mantém 5). Versão de marketing 1.0. Pendente: tornar `mdl-updates` público e criar o segredo `UPDATES_TOKEN`; esquema do Scarlet não confirmado em documentação oficial (há fallback).
- **Liga (competição em grupo)**: motor de pontuação em `Core/League.swift` com testes (`Tests/LeagueTests.swift`); desenho completo em `COMPETICAO.md`. Ainda sem telas nem servidor.

## Rodada Claude — onboarding personalizado
- **Onboarding por perguntas** (`App/Onboarding.swift`): sobre você, sono (com fim de semana), refeições, atividades (presets + personalizadas, horário/duração/dias), metas por área (texto + sugestões + nota atual/meta), hábitos sugeridos a partir das respostas, fotos, permissões e revisão do plano. `PlanBuilder` (Core) gera agenda sem sobreposição; refeições dividem atividades longas; o que não cabe aparece como conflito. Testes em `Tests/LifePlanTests.swift`.
- **Conversa com IA** (`App/OnboardingChat.swift`, `App/Gemini.swift`): Gemini com a chave da própria pessoa (Keychain), consentimento explícito, respostas em JSON validado, opções rápidas em chips; o resultado passa pela revisão antes de salvar. Modelo padrão `gemini-flash-lite-latest`, trocável por `aiModel` no `config.json` do mdl-updates.
- **Permissões nativas** (`App/Permissions.swift`): cards Ativar → alerta do iOS; negado → botão Ajustes.
- **Notificações** (`App/NotificationPlanner.swift`): janela móvel das próximas ocorrências (limite de 64 do iOS), renovada ao abrir o app e a cada alteração; ações Feito/Adiar 10 min; aviso de limite; fotos pendentes; alarme de acordar recorrente (AlarmKit, iOS 26); notificação de teste; bloqueio do app por Face ID.
- **Fotos obrigatórias** (`App/PhotoCheckIn.swift`, `App/PhotoKit.swift`): rosto e corpo no onboarding e a cada 15 dias (configurável), tela que só fecha após enviar, comparação com as anteriores, análise opcional pelo Gemini com aviso de privacidade.
- Pendente de teste no aparelho: câmera, Face ID, AlarmKit, ações das notificações, chamadas reais ao Gemini (o CI não tem chave).

## Versão 1.0.1 (build 36) — publicada no mdl-updates
- Onboarding conversacional (uma pergunta por tela, seções, TMB/TDEE/macros com fontes, divisão de treino, IA para respostas abertas com campos editáveis como alternativa).
- Treino: base free-exercise-db (876, domínio público, 134 nomes em PT), ABC/PPL/Upper-Lower, treino ao vivo, timer de descanso com notificação, kcal (Compendium 2024), mapa muscular frente/costas.
- Pontuação diária 0–100 contra o próprio plano; horário rígido (acordar/dormir) com janela de 30/90 min e bloqueio; horário real do registro (`loggedAt`) contra edição.
- Grupo (Supabase): ranking diário/semanal, vitórias, feed com fotos. Esquema em `Backend/supabase.sql`. Aguarda projeto Supabase (URL + chave pública em `config.json` do mdl-updates).
- Notificações: aviso antes + "Agora:" no horário; alarme por atividade (AlarmKit); calendário MDL no app Calendário e compromissos do iPhone na Agenda.
- Cinco fotos obrigatórias; reset único da configuração antiga com cópia `mdl-v1-antes-da-1.0.1.json`.
- Atualizador: card na frente da tela com download e barra de progresso e entrega ao Scarlet (Compartilhar). O iOS não permite reinstalar e reabrir sozinho.
- CI publica no mdl-updates por git quando houver o segredo UPDATES_TOKEN; a 1.0.1 foi publicada manualmente.
- Bug corrigido: cards do Hoje invisíveis (opacidade 0, sem toque) após o onboarding.
- Roteiro para o aparelho: `ROTEIRO-DE-TESTE.md`.

## 1.0.5 a 1.0.7
- 1.0.5 (publicada): busca de alimentos TACO + medidas caseiras + Open Food Facts; mapa muscular anatômico; excluir treino; permissões com motivo e atalho para Ajustes.
- 1.0.7: perfil no grupo (foto/banner com GIF, bio, status do dia, treino, postagens; `daily_status` no Supabase); "Treinar agora" × "Registrar feito"; arrastar para excluir treino; atividades da agenda viram cards em Hoje (migração única); ranking no topo de Hoje; corrida com GPS em segundo plano (`Core/Run.swift`, `App/RunTracker.swift`): mapa do percurso, distância, tempo em movimento, ritmo atual/médio, parciais por km, subida, kcal (ACSM), rascunho em disco; correções: notificação fechando o app (delegate com completionHandler), foto do feed passando da borda, atualizações obrigatórias.
- Limites: sem Live Activity no IPA do Scarlet (extensões removidas); o aviso de corrida em andamento é a barra azul de localização do iOS.
