# Estado da primeira versão
## Implementado em código
- Onboarding editável de perfil, objetivo, avaliação inicial, hábitos e porções. Altura e peso começam vazios.
- Hoje com calendário, próxima atividade, anel, metas, modo reduzido, histórico, edição de horário, exclusão por gesto e consumo de café acima do limite.
- Agenda recorrente por dia da semana, modelos distintos para sábado e domingo, criação, edição, exclusão, ordenação por horário e verificação de conflito. Notificações semanais solicitadas ao ativar um lembrete.
- Evolução com consistência de 7/30/60/90 dias, radar, metas, avaliação por semana, evidências e gráfico das respostas.
- Diário alimentar manual offline por refeição e quantidade, totais derivados do rótulo, histórico e meta energética manual.
- Autocuidado diário/semanal selecionável, ciclo de cabelo dias 1/15/30 recalculado pela realização, intervalos editáveis, agenda e lembrete opcional.
- Configurações e exportação JSON. Projeto Xcode, pacote de testes e workflow macOS incluídos.

## Verificação executada
Linux x86_64, Swift 6.0.3. Sete testes XCTest aprovados: pontuação ponderada/parcial, limite e modo reduzido, descanso e serialização, suavização e validação, datas civis, conflitos do cronograma, ciclo de cabelo e janelas de consistência (alguns testes cobrem mais de um caso). A análise sintática do frontend Swift passou nos arquivos App e Core. Não foi executada compilação com o SDK iOS.

## Problemas e próximos passos
- Validar o primeiro build Xcode/Actions, navegação e relançamento, Dynamic Type, VoiceOver, mudanças de fuso, concorrência e reprogramação de lembretes no aparelho. Falhas parciais de agendamento e o limite de notificações pendentes ainda precisam de reconciliação. Rever o histórico de volumes após alterações de porção.
- Concluir sugestões adaptativas, relatórios, edição avançada de recorrências, agenda semanal/mensal, alarmes, widgets e Live Activities.
- Expandir nutrição com busca licenciada, favoritos e scanner; completar comunicação com gravação, financeiro/carreira, fotos e medidas, seção privada, HealthKit, Screen Time e IA com consentimento.
- Restaurar backup, testar migrações futuras e validar instalação assinada. A versão inicial usa JSON local. Não há IPA gerado nem validação de desempenho em aparelho.
- GitHub recusou createRepository para a integração. Falta destino autorizado para push e execução do workflow.
